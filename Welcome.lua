-- Welcome back the champ: when yesterday's top killer logs in for the first
-- time on a server day, one guildmate's Bloodboard posts a line in guild chat
-- ("Look who it is...").
--
-- How it stays to one post:
-- 1. Everyone's client sends HI^proto^day^first after logging in, with
--    first = 1 only on the first real login of that server day (not a /reload).
-- 2. Guildmates who see a first-login HI from yesterday's top killer wait a
--    random few seconds, then send WC^proto^day^name to claim the welcome.
-- 3. Anyone who hears a claim stands down. If two claims cross, the
--    alphabetically lower sender wins and the other doesn't post.

local _, ns = ...
local BB = ns.BB
local W = {}
BB.Welcome = W

local DEFAULTS = {
    "Look who it is: {name}, yesterday's big killer with {n} killing blows.",
    "Everyone hide. {name} just logged on, and yesterday they racked up {n} kills.",
    "All rise for {name}, yesterday's top killer ({n} killing blows).",
    "Heads up, {name} is back. {n} kills yesterday and probably still hungry.",
    "The reigning champ has arrived: {name}, {n} killing blows yesterday.",
    "Welcome back, {name}. Yesterday's leaderboard is still recovering from your {n} kills.",
    "Lock the doors. {name}, yesterday's top killer, just logged on.",
    "{name} is online. The other faction has been warned: {n} killing blows yesterday.",
}
BB.Lines:Register("welcome", {
    title = "Welcome back the champ",
    vars = "{name} (yesterday's top killer) {n} (their killing blows)",
    defaults = DEFAULTS,
    sample = { name = "Extraspare Parts", n = 6 },
})

local pending        -- { day, name, claimedAt } while we're trying to welcome someone
local lostRace
local helloSent      -- once per session

local function Line(name, n)
    return BB.Lines:Pick("welcome", { name = name, n = n })
end

local function Enabled()
    local s = BB.db.settings
    return s.welcomeTop ~= false and s.guildChat ~= false and IsInGuild()
end

-- Yesterday's top killer, as this client sees it
local function Champion()
    local top = BB:Ranked(BB.Today(-1))[1]
    if top and top.kb > 0 then return top end
end

-- My login: tell the guild whether this is my first login of the server day
function W:OnEnterWorld(isInitialLogin, isReloadingUi)
    if helloSent or isReloadingUi or isInitialLogin == false then return end
    helloSent = true
    C_Timer.After(10, function()
        if not (BB.db and IsInGuild()) then return end
        local today = BB.Today()
        local first = BB.db.lastLoginDay ~= today
        BB.db.lastLoginDay = today
        BB:SafeSync(BB.Comm.SendHello, first)
    end)
end

-- Returns true if something on screen should refresh (never, for these)
function W:OnMessage(kind, f, sender)
    local day = f[3]
    if day ~= BB.Today() then return false end
    if kind == "HI" then
        if f[4] ~= "1" or BB.db.welcomed == day or pending then return false end
        local champ = Champion()
        if not champ or champ.name ~= sender or not Enabled() then return false end
        pending, lostRace = { day = day, name = sender, n = champ.kb }, false
        C_Timer.After(3 + math.random() * 7, function()
            if not pending or BB.db.welcomed == day then pending = nil return end
            BB:SafeSync(BB.Comm.SendWelcomeClaim, day, sender)
            pending.claimedAt = GetTime()
            C_Timer.After(2, function()
                local p = pending
                pending = nil
                if not p or lostRace or BB.db.welcomed == day then return end
                BB.db.welcomed = day
                local line = Line(p.name, p.n)
                if line then BB:AnnounceExtra(line, true) end
            end)
        end)
    elseif kind == "WC" then
        if pending and pending.claimedAt then
            -- Both of us claimed: the lower name posts
            if sender < BB.Me() then lostRace = true else return false end
        end
        BB.db.welcomed = day
        if pending and not pending.claimedAt then pending = nil end
    end
    return false
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:SetScript("OnEvent", function(_, _, isInitialLogin, isReloadingUi)
    local ok, err = pcall(W.OnEnterWorld, W, isInitialLogin, isReloadingUi)
    if not ok and BB.db then BB:Log("ERROR in welcome: %s", tostring(err)) end
end)
