-- Bloodboard achievements: voice-over and on-screen callouts for multi-kills,
-- kill streaks, first blood, revenge and taking the lead on the guild board.
--
-- Voice: if Interface\AddOns\Bloodboard\Sounds\<key>.ogg (or .mp3) exists it is
-- played; otherwise WoW's built-in text-to-speech reads the line.

local ADDON, ns = ...
local BB = ns.BB
local Ach = {}
BB.Ach = Ach

local issecret = BB.IsSecret
local SOUND_DIR = "Interface\\AddOns\\" .. ADDON .. "\\Sounds\\"

local MULTI_WINDOW = 10   -- seconds between killing blows to chain a multi-kill

-- Orc battle cries built into the game (sound kit IDs, played with PlaySound).
-- These are the original vanilla orc voice lines, which Forever's client has;
-- newer-expansion orc sounds aren't present there and play nothing.
-- Each entry: male ID, female ID (nil = use the male one), label for auditions.
local CRY = {
    charge   = { 2694, 2706, "Charge!" },
    cheer    = { 2701, 2713, "Cheer" },
    attack   = { 2696, 2708, "Attack my target!" },
    openfire = { 2702, 2714, "Open fire!" },
    taunt    = { 2703, 2715, "Raspberry taunt" },
    incoming = { 2693, 2705, "Incoming!" },
    congrats = { 6366, 6357, "Congratulations!" },
    laugh    = { 6943, 6938, "Laugh" },
    aggro    = { 1345, nil,  "Battle shout (NPC orc spotting an enemy)" },
    grunt    = { 1341, nil,  "Attack grunt" },
    roar     = { 9110, nil,  "Roar emote (may not exist on Forever)" },
}
Ach.CRY = CRY
local CRY_ORDER = { "charge", "cheer", "attack", "openfire", "taunt", "incoming", "congrats", "laugh", "aggro", "grunt", "roar" }

-- key = sound file name and saved counter; text = what's spoken and shown;
-- cry = orc battle cry played first
local MULTI = {
    [2] = { key = "doublekill", text = "Double Kill!", cry = "cheer" },
    [3] = { key = "triplekill", text = "Triple Kill!", cry = "taunt" },
    [4] = { key = "quadkill",   text = "Quad Kill!",   cry = "openfire" },
    [5] = { key = "massacre",   text = "Massacre!",    cry = "charge" },     -- 5 or more
}
local STREAKS = {
    { n = 3,  key = "killingspree", text = "Killing Spree!", cry = "cheer" },
    { n = 5,  key = "rampage",      text = "Rampage!",       cry = "attack" },
    { n = 8,  key = "dominating",   text = "Dominating!",    cry = "taunt" },
    { n = 12, key = "unstoppable",  text = "Unstoppable!",   cry = "charge" },
    { n = 20, key = "godlike",      text = "Godlike!",       cry = "aggro" },
    { n = 30, key = "legendary",    text = "Legendary!",     cry = "charge" },
}
local SPECIAL = {
    firstblood = { key = "firstblood", text = "First Blood!",           cry = "aggro" },
    revenge    = { key = "revenge",    text = "Revenge!",               cry = "laugh" },
    lead       = { key = "takenlead",  text = "You've taken the lead!", cry = "congrats" },
    nemesis    = { key = "nemesis",    text = "Nemesis Slain!",         cry = "aggro" },
    bounty     = { key = "bountyhunter", text = "Bounty Hunter!",       cry = "cheer" },
}
Ach.SPECIAL = SPECIAL
-- Killing the same player again and again on one day
local REPEATS = {
    { n = 5,  key = "bully",       text = "Bully!",        cry = "taunt" },
    { n = 10, key = "spawncamper", text = "Spawn Camper!", cry = "laugh" },
    { n = 20, key = "landlord",    text = "Landlord!",     cry = "cheer" },
}

Ach.ALL = { MULTI[2], MULTI[3], MULTI[4], MULTI[5] }
for _, s in ipairs(STREAKS) do Ach.ALL[#Ach.ALL + 1] = s end
for _, k in ipairs({ "firstblood", "revenge", "lead", "nemesis", "bounty" }) do Ach.ALL[#Ach.ALL + 1] = SPECIAL[k] end
for _, r in ipairs(REPEATS) do Ach.ALL[#Ach.ALL + 1] = r end

local multiCount, lastKBTime = 0, 0

-------------------------------------------------------------------------------
-- Playback: one callout at a time, spaced so they don't talk over each other
-------------------------------------------------------------------------------

local queue, playing = {}, false

local function TTSVoice()
    local voices = C_VoiceChat and C_VoiceChat.GetTtsVoices and C_VoiceChat.GetTtsVoices()
    if type(voices) ~= "table" or #voices == 0 then return nil end
    local want = BB.db.settings.voiceID
    for _, v in ipairs(voices) do
        if v.voiceID == want then return want end
    end
    return voices[1].voiceID
end

local function Speak(entry)
    local s = BB.db.settings
    -- Custom sound file first
    for _, ext in ipairs({ ".ogg", ".mp3" }) do
        local ok, willPlay = pcall(PlaySoundFile, SOUND_DIR .. entry.key .. ext, "Master")
        if ok and willPlay then return "file" end
    end
    -- Built-in text-to-speech
    local voice = TTSVoice()
    if voice and C_VoiceChat.SpeakText then
        local ok = pcall(C_VoiceChat.SpeakText, voice, (entry.text:gsub("!", "")), s.voiceRate or 0, s.voiceVolume or 100, true)
        if ok then return "tts" end
    end
    return nil
end

local function Show(entry)
    local text = entry.detail and (entry.text .. " " .. entry.detail) or entry.text
    if RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, text, { r = 0.9, g = 0.15, b = 0.2 })
    else
        UIErrorsFrame:AddMessage(text, 0.9, 0.15, 0.2)
    end
end

-- Sound kit ID for a cry name, honoring the male/female orc voice setting
local function CryID(name)
    local c = CRY[name]
    if not c then return tonumber(name) end
    if BB.db.settings.cryVoice == "female" and c[2] then return c[2] end
    return c[1]
end

local function TryPlay(id)
    if not id then return false end
    local ok, willPlay = pcall(PlaySound, id, "Master")
    return ok and willPlay and true or false
end

-- Plays the callout's cry (or the player's override); falls back to the charge
-- shout, which is known to exist on Forever. Returns true if something played.
function Ach:PlayCry(entry)
    local override = BB.db.settings.cryOverride and BB.db.settings.cryOverride[entry.key]
    if override == 0 then return false end   -- cry turned off for this callout
    if TryPlay(CryID(override or entry.cry)) then return true end
    BB:Log("Cry %s for %s didn't play; using the charge shout", tostring(override or entry.cry), entry.key)
    return TryPlay(CryID("charge"))
end

-- Orc battle cry first, then the spoken line once the cry has had a moment
local CRY_LEAD = 1.0

local function PlayNext()
    local entry = table.remove(queue, 1)
    if not entry then playing = false return end
    playing = true
    local s = BB.db.settings
    if s.achScreen ~= false then Show(entry) end
    if s.achVoice == false then
        BB:Log("Achievement: %s (muted)", entry.text)
        C_Timer.After(1.6, PlayNext)
        return
    end
    local cried = false
    if s.achCry ~= false then cried = Ach:PlayCry(entry) end
    local function Line()
        local how = Speak(entry)
        BB:Log("Achievement: %s (cry=%s, voice=%s)", entry.text, tostring(cried), tostring(how))
    end
    if cried then C_Timer.After(CRY_LEAD, Line) else Line() end
    C_Timer.After(cried and 2.6 or 1.6, PlayNext)
end

-- detail: optional extra text shown after the callout (not spoken), e.g. who
function Ach:Trigger(entry, detail)
    if BB.db.settings.achievements == false then return end
    BB.db.achCounts = BB.db.achCounts or {}
    BB.db.achCounts[entry.key] = (BB.db.achCounts[entry.key] or 0) + 1
    -- today's callouts, for the Stats tab
    local today = BB.Today()
    if not (BB.db.achToday and BB.db.achToday.day == today) then BB.db.achToday = { day = today, list = {} } end
    local list, label = BB.db.achToday.list, entry.text .. (detail and (" " .. detail) or "")
    local found
    for _, a in ipairs(list) do if a.label == label then a.n = a.n + 1; found = true break end end
    if not found then list[#list + 1] = { key = entry.key, text = entry.text, detail = detail, label = label, n = 1 } end
    BB:Print("|cffff3030%s|r%s", entry.text, detail and (" " .. detail) or "")
    if detail then
        local copy = {}
        for k, v in pairs(entry) do copy[k] = v end
        copy.detail = detail
        entry = copy
    end
    queue[#queue + 1] = entry
    if not playing then PlayNext() end
end

-------------------------------------------------------------------------------
-- Hooks called from Core
-------------------------------------------------------------------------------

-- Called after a killing blow has been counted (kbToday already includes it)
function Ach:OnKillingBlow(victim, kbToday)
    local db = BB.db
    local now = GetTime()

    -- First blood: first killing blow of the day (server time)
    if kbToday == 1 then self:Trigger(SPECIAL.firstblood) end

    -- Revenge on whoever killed me last
    if db.revengeTarget and victim == db.revengeTarget then
        db.revengeTarget = nil
        self:Trigger(SPECIAL.revenge)
    end

    -- Killing the enemy who has killed me most
    local nemesis = BB:Nemesis()
    if nemesis and victim == nemesis then self:Trigger(SPECIAL.nemesis, victim) end

    -- Multi-kill chain
    if now - lastKBTime <= MULTI_WINDOW then multiCount = multiCount + 1 else multiCount = 1 end
    lastKBTime = now
    if multiCount >= 2 then self:Trigger(MULTI[math.min(multiCount, 5)]) end

    -- Kill streak (survives reloads, ends when I die)
    db.streak = (db.streak or 0) + 1
    if db.streak > (db.bestStreak or 0) then db.bestStreak = db.streak end
    for _, s in ipairs(STREAKS) do
        if db.streak == s.n then self:Trigger(s) break end
    end

    -- Same player again today: Bully (5), Spawn Camper (10), Landlord (20)
    -- Each fires once per player per day, on the first celebrated kill at or past
    -- its count (in honor mode a kill with no honor isn't celebrated).
    local times, today = BB:KillsOnToday(victim), BB.Today()
    db.repeatDone = db.repeatDone or {}
    if db.repeatDone.day ~= today then db.repeatDone = { day = today } end
    local reached
    for _, r in ipairs(REPEATS) do
        if times >= r.n and not db.repeatDone[victim .. "|" .. r.key] then reached = r end
    end
    if reached then
        for _, r in ipairs(REPEATS) do
            if r.n <= reached.n then db.repeatDone[victim .. "|" .. r.key] = true end
        end
        self:Trigger(reached, string.format("%d kills on %s today", times, victim))
        BB:AnnounceRoast(reached.key, victim, times)   -- and a roast of me in guild/party chat
    end

    -- Took first place on today's guild board
    local list = BB:Ranked()
    local me = BB.Me()
    if list[1] and list[1].name == me and #list > 1 and db.leadDay ~= BB.Today() then
        db.leadDay = BB.Today()
        self:Trigger(SPECIAL.lead)
    end
end

-- Any death ends the streak; a PvP death sets up a revenge target
function Ach:OnDeath(killerName)
    local db = BB.db
    if (db.streak or 0) >= 3 then
        BB:Print("Kill streak ended at |cffffd100%d|r.", db.streak)
    end
    db.streak = 0
    multiCount = 0
    if killerName then db.revengeTarget = killerName end
end

-------------------------------------------------------------------------------
-- Commands
-------------------------------------------------------------------------------

-- Play every available cry, one every 2.5 seconds, with its name in chat
function Ach:Audition()
    BB:Print("Playing each orc cry. Note the names you like, then use /bboard voice set <callout> <cry>.")
    for i, name in ipairs(CRY_ORDER) do
        C_Timer.After((i - 1) * 2.5, function()
            local id = CryID(name)
            local played = TryPlay(id)
            print(string.format("  |cffffd100%s|r - %s%s", name, CRY[name][3], played and "" or "  |cffff4040(no sound on this client)|r"))
        end)
    end
end

-- /bboard voice set <callout> <cry name | sound ID | off | default>
function Ach:SetCry(callout, cry)
    local entry
    for _, e in ipairs(Ach.ALL) do if e.key == callout then entry = e end end
    if not entry then
        BB:Print("Unknown callout %q. Callouts: %s", tostring(callout), (function()
            local t = {} for _, e in ipairs(Ach.ALL) do t[#t + 1] = e.key end return table.concat(t, ", ") end)())
        return
    end
    local s = BB.db.settings
    s.cryOverride = s.cryOverride or {}
    if cry == "default" or cry == "" then
        s.cryOverride[entry.key] = nil
        BB:Print("%s uses its default cry (%s).", entry.key, entry.cry)
    elseif cry == "off" then
        s.cryOverride[entry.key] = 0
        BB:Print("%s plays no cry.", entry.key)
    elseif CRY[cry] or tonumber(cry) then
        s.cryOverride[entry.key] = CRY[cry] and cry or tonumber(cry)
        BB:Print("%s now uses cry %s.", entry.key, cry)
        self:Test(entry.key)
    else
        BB:Print("Unknown cry %q. Cries: %s (or a sound ID number).", cry, table.concat(CRY_ORDER, ", "))
    end
end

function Ach:ListVoices()
    local voices = C_VoiceChat and C_VoiceChat.GetTtsVoices and C_VoiceChat.GetTtsVoices()
    if type(voices) ~= "table" or #voices == 0 then
        BB:Print("No text-to-speech voices available yet. Try again in a moment.")
        return
    end
    local current = TTSVoice()
    BB:Print("Text-to-speech voices (use /bboard voice <number>):")
    for _, v in ipairs(voices) do
        print(string.format("  %d. %s%s", v.voiceID, v.name or "?", v.voiceID == current and "  |cff00ff00(current)|r" or ""))
    end
end

function Ach:Test(which)
    if which == "all" then
        for _, e in ipairs(Ach.ALL) do queue[#queue + 1] = e end
        if not playing then PlayNext() end
        return
    end
    local entry
    if which and which ~= "" then
        for _, e in ipairs(Ach.ALL) do if e.key == which then entry = e end end
    end
    entry = entry or MULTI[3]
    queue[#queue + 1] = entry
    if not playing then PlayNext() end
end
