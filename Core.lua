-- Bloodboard: world PvP kill tracker + guild daily leaderboard for WoW: Forever
--
-- Forever runs on the Midnight client, where addons cannot read the combat log.
-- Kills are detected from two events that are still open to addons:
--   PARTY_KILL                 -> your (or your pet's) killing blow, with the victim's GUID
--   CHAT_MSG_COMBAT_HONOR_GAIN -> an honorable kill credit, naming the victim
-- Anything inside a battleground or arena is ignored.

local ADDON, ns = ...
local BB = {}
ns.BB = BB
_G.Bloodboard = BB

BB.PREFIX   = "BLDBRD"
BB.AUTHOR   = "Sadboize"
BB.GUILD    = "Team Guys"
BB.PROTO    = 2
BB.MAX_FEED = 200
BB.MAX_LOG  = 500

local issecret = issecretvalue or function() return false end
BB.IsSecret = issecret

local DEFAULTS = {
    shareKills   = true,  -- broadcast my kills to the guild (addon channel)
    guildChat    = true,  -- also post my killing blows in guild chat (max 1 message per minute)
    groupChat    = true,  -- also post my killing blows in party/raid chat when grouped
    kbOnly       = true,  -- announce only my killing blows (off = also HKs and assists)
    achievements = true,  -- multi-kill / streak / first blood / revenge callouts
    achVoice     = true,  -- speak them (the chosen voice pack, else text-to-speech)
    achScreen    = true,  -- show them in big text mid-screen
    honorOnly    = false, -- honor mode: count only kills that give honor
    roast        = true,  -- post a roast of myself at Bully / Spawn Camper / Landlord
    targetWarn   = true,  -- eye icon while enemy players have me targeted
    targetSound  = true,  -- soft ping when a new enemy targets me
    achCry       = true,  -- play an orc battle cry before each callout
    voiceRate    = 0,     -- text-to-speech speed, -10 to 10
    voiceVolume  = 100,   -- text-to-speech volume, 0 to 100
    guildRate    = 30,    -- minimum seconds between guild chat announcements (0 = every fight)
    showGuild    = true,  -- print guildmates' kills in chat
    keepDays     = 30,    -- how many days of boards to keep
    dailyRecap   = true,  -- show yesterday's winner on login
    minimap      = true,  -- show the minimap button
    minimapAngle = 220,   -- where the minimap button sits, degrees around the edge
    killFlash    = true,  -- red pulse at the screen edges on a killing blow
    huntAlerts   = true,  -- on-screen alert when a bounty target or my nemesis is nearby
    welcomeTop   = true,  -- greet yesterday's top killer in guild chat when they first log in
}

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------

-- Days follow the SERVER's clock (the in-game calendar), so the board resets at
-- server midnight and every guild member on the server agrees on the date.
-- The server's offset from UTC is worked out from the calendar time against
-- GetServerTime() (which is UTC), rounded to the nearest 15 minutes.
local serverOffset   -- seconds to add to UTC to get server time; nil until known

local function CalendarNow()
    local c = C_DateAndTime and C_DateAndTime.GetCurrentCalendarTime and C_DateAndTime.GetCurrentCalendarTime()
    if type(c) ~= "table" or issecret(c) then return nil end
    local y, m, d, hh, mm = c.year, c.month, c.monthDay, c.hour, c.minute
    if issecret(y) or type(y) ~= "number" or y < 2000 or not (m and d and hh and mm) then return nil end
    return y, m, d, hh, mm
end

local function ComputeServerOffset()
    local y, m, d, hh, mm = CalendarNow()
    if not y then return nil end
    local u = date("!*t", GetServerTime())
    local diff = (hh * 60 + mm) - (u.hour * 60 + u.min)
    if d ~= u.day then
        -- Calendar date is a day ahead of or behind UTC
        local ahead = y > u.year or (y == u.year and (m > u.month or (m == u.month and d > u.day)))
        diff = diff + (ahead and 1440 or -1440)
    end
    return math.floor(diff / 15 + 0.5) * 15 * 60
end

function BB.RefreshServerOffset()
    local off = ComputeServerOffset()
    if off then
        if BB.db then BB.db.serverOffset = off end
        if off ~= serverOffset and BB.Log and BB.db then BB:Log("Server time is UTC%+.2g", off / 3600) end
        serverOffset = off
    end
    return serverOffset
end

function BB.Today(offsetDays)
    -- Until the calendar is ready, use the last known offset (UTC if none yet)
    local off = serverOffset or BB.RefreshServerOffset() or (BB.db and BB.db.serverOffset) or 0
    return date("!%Y-%m-%d", GetServerTime() + off + (offsetDays or 0) * 86400)
end

-- Server-time day and clock for a GetServerTime() timestamp
function BB.DayOf(t)
    local off = serverOffset or (BB.db and BB.db.serverOffset) or 0
    return date("!%Y-%m-%d", (t or 0) + off)
end
-- Day of the week on the server's clock: 0 = Sunday ... 6 = Saturday
function BB.Weekday(offsetDays)
    local off = serverOffset or (BB.db and BB.db.serverOffset) or 0
    return tonumber(date("!%w", GetServerTime() + off + (offsetDays or 0) * 86400))
end

-- This add-on's version from the TOC ("dev" for an unpackaged copy)
function BB.Version()
    local getMeta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
    local v = getMeta and getMeta(ADDON, "Version") or "?"
    if v:find("^@") then v = "dev" end
    return v
end

-- "2.1.3" -> 20103 (nil for dev builds and anything unparsable), for comparing versions
function BB.VersionNumber(v)
    local a, b, c = tostring(v or ""):match("^(%d+)%.(%d+)%.?(%d*)")
    if not a then return nil end
    return tonumber(a) * 10000 + tonumber(b) * 100 + (tonumber(c) or 0)
end

function BB.ClockOf(t)
    local off = serverOffset or (BB.db and BB.db.serverOffset) or 0
    return date("!%H:%M", (t or 0) + off)
end

function BB.Norm(name)
    if not name or name == "" then return nil end
    return Ambiguate(name, "none")
end

-- My full name ("First Last"). On Forever, UnitName("player") drops the last
-- name when "hide my last name" is on, but the GUID lookup and chat use both.
local myName
function BB.Me()
    if myName then return myName end
    local guid = UnitGUID("player")
    if guid and not issecret(guid) then
        local _, _, _, _, _, name = GetPlayerInfoByGUID(guid)
        if type(name) == "string" and not issecret(name) and name:find(" ") then
            myName = BB.Norm(name)
            return myName
        end
    end
    if BB.db and BB.db.myFullName then
        myName = BB.db.myFullName
        return myName
    end
    return (UnitName("player"))
end

-- Learned from my own chat echo, when the GUID lookup didn't give a full name
function BB:SetFullName(name)
    if not name or name == myName or not name:find(" ") then return end
    local short = UnitName("player")
    if short and name:sub(1, #short + 1) ~= short .. " " then return end
    self.db.myFullName = name
    myName = name
    self:Log("Using full name %q", name)
    self:MigrateSelfName()
end

-- Move anything recorded under my first name only onto my full name
function BB:MigrateSelfName()
    local short, full = UnitName("player"), BB.Me()
    if not short or not full or short == full then return end
    local moved = 0
    for _, board in pairs(self.db.days) do
        local e = board[short]
        if e then
            local t = board[full]
            if not t then
                board[full] = e
            else
                t.kb = math.max(t.kb or 0, e.kb or 0)
                t.hk = math.max(t.hk or 0, e.hk or 0)
                t.as = math.max(t.as or 0, e.as or 0)
            end
            board[short] = nil
            moved = moved + 1
        end
    end
    for _, e in ipairs(self.db.feed) do
        if e.killer == short then e.killer = full end
    end
    self.db.selfAliases[short] = true
    if moved > 0 then self:Log("Moved %d day(s) of stats from %q to %q", moved, short, full) end
    self:Refresh()
end

-- Diagnostic log: always recorded (last 300 lines) and saved with BloodboardDB,
-- so problems can be read back from the SavedVariables file after a /reload.
local LOG_MAX = 300
function BB:Log(msg, ...)
    local ok, text = pcall(string.format, msg, ...)
    text = ok and text or tostring(msg)
    if self.db then
        local zone = GetRealZoneText and GetRealZoneText() or "?"
        if issecret(zone) then zone = "<secret>" end
        local line = date("%H:%M:%S") .. " [" .. tostring(zone) .. "] " .. text
        local log = self.db.debugLog
        log[#log + 1] = line
        while #log > LOG_MAX do table.remove(log, 1) end
    end
    if self.debug then
        DEFAULT_CHAT_FRAME:AddMessage("|cff808080[BB debug]|r " .. text)
    end
end
BB.Debug = BB.Log

-- Tag at the start of every chat post; "HM" marks honor mode
function BB.ChatTag()
    return (BB.db and BB.db.settings.honorOnly) and "[Bloodboard HM]" or "[Bloodboard]"
end

function BB:Print(msg, ...)
    DEFAULT_CHAT_FRAME:AddMessage("|cffc41e3a[Bloodboard]|r " .. string.format(msg, ...))
end

function BB.ClassColor(classFile)
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if c then return c.colorStr and ("|c" .. c.colorStr) or string.format("|cff%02x%02x%02x", c.r * 255, c.g * 255, c.b * 255) end
    return "|cffffffff"
end

function BB.Colorize(name, classFile)
    return BB.ClassColor(classFile) .. (name or "?") .. "|r"
end

-- Returns true when kills here should count, or false plus the reason.
function BB:InWorldPvP()
    local _, instanceType = IsInInstance()
    if instanceType == "pvp" then return false, "battleground instance" end
    if instanceType == "arena" then return false, "arena instance" end
    if C_PvP and C_PvP.IsBattleground and C_PvP.IsBattleground() then return false, "C_PvP.IsBattleground" end
    if C_PvP and C_PvP.IsArena and C_PvP.IsArena() then return false, "C_PvP.IsArena" end
    return true
end

function BB:Status()
    local inInst, instanceType = IsInInstance()
    local ok, why = self:InWorldPvP()
    self:Print("Zone: %s | instance: %s (%s) | IsBattleground: %s | counting kills: %s",
        self:Zone(), tostring(inInst), tostring(instanceType),
        tostring(C_PvP and C_PvP.IsBattleground and C_PvP.IsBattleground()),
        ok and "|cff00ff00yes|r" or ("|cffff0000no|r (" .. tostring(why) .. ")"))
end

function BB:Zone()
    local z = GetRealZoneText and GetRealZoneText() or GetZoneText()
    if issecret(z) or not z or z == "" then return "Unknown" end
    return z
end

-------------------------------------------------------------------------------
-- Saved data
-------------------------------------------------------------------------------
-- BloodboardDB = {
--   settings = {...},
--   days     = { ["2026-11-27"] = { ["Name"] = { kb = n, hk = n } } },
--   log      = { {t, victim, class, level, zone, honor} ... }   -- my kills, newest first
--   feed     = { {t, killer, victim, class, zone} ... }        -- guild feed, newest first
--   lifetime = { kb = n, hk = n },
--   classes  = { ["Name"] = "WARRIOR" }                        -- guildmate class cache
-- }

function BB:InitDB()
    BloodboardDB = BloodboardDB or {}
    local db = BloodboardDB
    db.settings = db.settings or {}
    for k, v in pairs(DEFAULTS) do
        if db.settings[k] == nil then db.settings[k] = v end
    end
    -- v2 settings: guild chat announcements became on by default
    if (db.settingsVersion or 1) < 2 then
        db.settings.guildChat = true
        db.settingsVersion = 2
    end
    db.log      = db.log or {}
    db.lifetime = db.lifetime or { kb = 0, hk = 0 }
    db.classes  = db.classes or {}
    db.debugLog = db.debugLog or {}
    db.selfAliases = db.selfAliases or {}
    -- Boards, feed and bounties are kept per guild (Guilds.lua); BB.db reads them
    -- from the current guild and everything else from BloodboardDB.
    self.db = BB.Guilds:Attach(db)
    if not db.rivals then
        -- First run with head-to-head records: build them from the kill and death logs
        db.rivals = {}
        for i = #db.log, 1, -1 do
            local e = db.log[i]
            if e.victim and not e.assist then
                local r = db.rivals[e.victim] or { k = 0, d = 0 }
                r.k = r.k + 1; r.class = e.class or r.class; r.seen = e.t; r.zone = e.zone or r.zone
                db.rivals[e.victim] = r
            end
        end
        for i = #(db.deaths or {}), 1, -1 do
            local e = db.deaths[i]
            if e.killer then
                local r = db.rivals[e.killer] or { k = 0, d = 0 }
                r.d = r.d + 1; r.class = e.class or r.class
                if (e.t or 0) > (r.seen or 0) then r.seen = e.t; r.zone = e.zone or r.zone end
                db.rivals[e.killer] = r
            end
        end
    end
    self:Prune()
    -- Name migration runs at PLAYER_LOGIN, once the player's GUID is available
    self:DedupeDeaths()
end

function BB:Prune()
    local cutoff = BB.Today(-(self.db.settings.keepDays or 30))
    self.db.archive = self.db.archive or {}
    for day, board in pairs(self.db.days) do
        if day < cutoff then
            -- Fold the day into the all-time totals before it's dropped
            if type(board) == "table" then
                for name, e in pairs(board) do
                    local a = self.db.archive[name] or {}
                    for _, k in ipairs({ "kb", "hk", "as", "hn", "hkb" }) do a[k] = (a[k] or 0) + (e[k] or 0) end
                    self.db.archive[name] = a
                end
            end
            self.db.days[day] = nil
        end
    end
    for day in pairs(self.db.honor or {}) do
        if day < cutoff then self.db.honor[day] = nil end
    end
    for day in pairs(self.db.deathDays or {}) do
        if day < cutoff then self.db.deathDays[day] = nil end
    end
    for day in pairs(self.db.victimDays or {}) do
        if day < cutoff then self.db.victimDays[day] = nil end
    end
end

-- One-time cleanup for versions that recorded one death twice (PLAYER_DEAD fired
-- twice): drop a death with the same killer within 10s of the one before it,
-- and take it back off the daily and lifetime death counts.
function BB:DedupeDeaths()
    local db = self.db
    if db.deathsDeduped or not db.deaths then return end
    local removed = 0
    local i = 1
    while i < #db.deaths do
        local a, b = db.deaths[i], db.deaths[i + 1]   -- newest first
        if a.killer == b.killer and math.abs((a.t or 0) - (b.t or 0)) <= 10 then
            table.remove(db.deaths, i + 1)
            removed = removed + 1
            local day = date("!%Y-%m-%d", (b.t or 0) + (db.serverOffset or 0))
            local alt = date("!%Y-%m-%d", b.t or 0)   -- days saved before the server-time switch
            local dd = db.deathDays or {}
            if (dd[day] or 0) > 0 then dd[day] = dd[day] - 1
            elseif (dd[alt] or 0) > 0 then dd[alt] = dd[alt] - 1 end
            if (db.lifetime.deaths or 0) > 0 then db.lifetime.deaths = db.lifetime.deaths - 1 end
        else
            i = i + 1
        end
    end
    db.deathsDeduped = true
    if removed > 0 then self:Log("Removed %d duplicate death(s) from history", removed) end
end

-- Is this name me? My full name, my first name alone (Forever can hide the last
-- name), or my full name with a realm suffix. Never just "starts with my first
-- name": "Team Other" is a different player from "Team Guy".
function BB:IsMyName(name)
    local n = BB.Norm(name)
    if not n then return false end
    local me, short = BB.Me(), UnitName("player")
    if n == me or n == short then return true end
    if me:sub(1, #n + 1) == n .. " " then return true end   -- first word of my full name
    -- Full name not known yet: a two-word name starting with my first name is me
    if not me:find(" ") and short and n:sub(1, #short + 1) == short .. " " then return true end
    return false
end

-- Earlier versions could mark a guildmate as "me" when they sent the same sync
-- text (e.g. a board request) right after I did, then ignore and delete their
-- kills. Drop every alias that isn't really my name and ask the guild for the
-- boards again so their kills come back.
function BB:RepairSelfAliases()
    local aliases = self.db.selfAliases or {}
    local removed = {}
    for name in pairs(aliases) do
        if not self:IsMyName(name) then
            aliases[name] = nil
            removed[#removed + 1] = name
        end
    end
    if #removed > 0 then
        table.sort(removed)
        self:Log("Stopped treating %s as me; re-syncing boards", table.concat(removed, ", "))
        self:Print("Fixed: %s's kills were being ignored. Re-syncing today's board from the guild.", table.concat(removed, ", "))
        C_Timer.After(10, function()
            self.Comm:RequestBoard(BB.Today(), true)
            C_Timer.After(15, function() self.Comm:RequestBoard(BB.Today(-1), true) end)
        end)
    end
end

-- Remove entries recorded under another spelling of my own name
function BB:RemoveAlias(alias)
    if not alias or alias == BB.Me() then return end
    for _, board in pairs(self.db.days) do board[alias] = nil end
    for i = #self.db.feed, 1, -1 do
        if self.db.feed[i].killer == alias then table.remove(self.db.feed, i) end
    end
end

function BB:Board(day)
    day = day or BB.Today()
    local b = self.db.days[day]
    if not b then b = {}; self.db.days[day] = b end
    return b
end

-- Conflict-free merge: within a day counts only go up, so the highest value wins.
-- Returns true if anything changed.
function BB:Merge(day, name, kb, hk, as)
    if not (day and name) or not day:match("^%d%d%d%d%-%d%d%-%d%d$") then return false end
    if day < BB.Today(-(self.db.settings.keepDays or 30)) then return false end
    kb, hk, as = tonumber(kb) or 0, tonumber(hk) or 0, tonumber(as) or 0
    local board = self:Board(day)
    local e = board[name]
    if not e then
        if kb == 0 and hk == 0 and as == 0 then return false end
        board[name] = { kb = kb, hk = hk, as = as }
        return true
    end
    local changed = false
    if kb > (e.kb or 0) then e.kb = kb; changed = true end
    if hk > (e.hk or 0) then e.hk = hk; changed = true end
    if as > (e.as or 0) then e.as = as; changed = true end
    return changed
end

-- My counts for today: killing blows, honorable kills, trivial (no-honor) assists
function BB:MyToday()
    local e = self:Board()[BB.Me()]
    return e and e.kb or 0, e and e.hk or 0, e and e.as or 0
end

function BB:SetMyToday(kb, hk, as)
    local board = self:Board()
    local e = board[BB.Me()] or {}
    BB.Boards:RaiseMyFloor("kb", kb - (e.kb or 0))
    BB.Boards:RaiseMyFloor("hk", hk - (e.hk or 0))
    BB.Boards:RaiseMyFloor("as", (as or 0) - (e.as or 0))
    e.kb, e.hk, e.as = kb, hk, as          -- keep the honor fields (hn, hkb) as they are
    board[BB.Me()] = e
end

-- Honor board: kill honor earned today (hn) and killing blows that gave honor (hkb)
function BB:MyHonor()
    local e = self:Board()[BB.Me()]
    return e and e.hn or 0, e and e.hkb or 0
end

function BB:AddMyHonor(honor, honorKB)
    local board = self:Board()
    local e = board[BB.Me()] or { kb = 0, hk = 0, as = 0 }
    e.hn = (e.hn or 0) + (honor or 0)
    e.hkb = (e.hkb or 0) + (honorKB or 0)
    board[BB.Me()] = e
    BB.Boards:RaiseMyFloor("hn", honor or 0)
    BB.Boards:RaiseMyFloor("hkb", honorKB or 0)
    self.db.lifetime.hkb = (self.db.lifetime.hkb or 0) + (honorKB or 0)
    return e.hn, e.hkb
end

-- Highest-wins merge for the honor fields, like Merge for the others
function BB:MergeHonor(day, name, hn, hkb)
    if not (day and name) or not day:match("^%d%d%d%d%-%d%d%-%d%d$") then return false end
    if day < BB.Today(-(self.db.settings.keepDays or 30)) then return false end
    hn, hkb = tonumber(hn) or 0, tonumber(hkb) or 0
    if hn == 0 and hkb == 0 then return false end
    local board = self:Board(day)
    local e = board[name]
    if not e then e = { kb = 0, hk = 0, as = 0 }; board[name] = e end
    local changed = false
    if hn > (e.hn or 0) then e.hn = hn; changed = true end
    if hkb > (e.hkb or 0) then e.hkb = hkb; changed = true end
    return changed
end

-- Sorted leaderboard from a { name = {kb, hk, as, hn, hkb} } table:
-- killing blows, then honorable kills, then assists.
function BB:RankMap(map)
    local list = {}
    for name, e in pairs(map or {}) do
        local row = { name = name, kb = e.kb or 0, hk = e.hk or 0, as = e.as or 0, hn = e.hn or 0, hkb = e.hkb or 0 }
        if row.kb > 0 or row.hk > 0 or row.as > 0 or row.hn > 0 then list[#list + 1] = row end
    end
    table.sort(list, function(a, b)
        if a.kb ~= b.kb then return a.kb > b.kb end
        if a.hk ~= b.hk then return a.hk > b.hk end
        if a.as ~= b.as then return a.as > b.as end
        return a.name < b.name
    end)
    return list
end

-- Sorted leaderboard for a day
function BB:Ranked(day)
    return self:RankMap(self.db.days[day or BB.Today()])
end

-- The Honor board: ranked by kill honor earned, then honor killing blows, then HKs.
-- Players with no kill honor aren't listed. map: as for RankMap (default: that day).
function BB:RankedHonor(day, map)
    local list = {}
    for _, e in ipairs(map and self:RankMap(map) or self:Ranked(day)) do
        if e.hn > 0 or e.hkb > 0 then list[#list + 1] = e end
    end
    table.sort(list, function(a, b)
        if a.hn ~= b.hn then return a.hn > b.hn end
        if a.hkb ~= b.hkb then return a.hkb > b.hkb end
        if a.hk ~= b.hk then return a.hk > b.hk end
        return a.name < b.name
    end)
    return list
end

function BB:AddFeed(killer, victim, class, zone, level)
    table.insert(self.db.feed, 1, { t = GetServerTime(), killer = killer, victim = victim, class = class, zone = zone,
        level = type(level) == "number" and level or nil })
    while #self.db.feed > BB.MAX_FEED do table.remove(self.db.feed) end
end

-------------------------------------------------------------------------------
-- Kill detection
-------------------------------------------------------------------------------

local recentKB = {}       -- victim name -> GetTime() of my killing blow, to pair with honor messages
local recentCredit = {}   -- victim name -> GetTime() I got any credit (KB or HK) for them
local engaged = {}        -- guid -> { t = GetTime(), name, class } enemy players I was fighting
-- Enemy levels seen while they were alive. By the time someone dies their
-- nameplate and unit token are usually gone, so the level is read from here.
local levelByName = {}    -- name -> { level, t }
local lastPlayerDeath     -- { name, class, t, mine, used } from the latest PARTY_KILL of a player

-- Forever's honor message doesn't name the victim ("You have been awarded 4 Honor."),
-- so the amount is read from it and the victim comes from the PARTY_KILL just before.
local awardPatterns
local function BuildAwardPatterns()
    awardPatterns = {}
    for _, key in ipairs({ "COMBATLOG_HONORAWARD", "COMBATLOG_HONOR_AWARD" }) do
        local s = _G[key]
        if type(s) == "string" and not issecret(s) then
            local p = s:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
            p = p:gsub("%%d", "(%%d+)"):gsub("%%s", ".-")
            awardPatterns[#awardPatterns + 1] = p
        end
    end
    -- Fallback for the English text seen on Forever
    awardPatterns[#awardPatterns + 1] = "[Aa]warded (%d+) [Hh]onor"
end

local honorPatterns
local function BuildHonorPatterns()
    honorPatterns = {}
    for _, key in ipairs({ "COMBATLOG_HONORGAIN", "COMBATLOG_HONORGAIN_NO_RANK", "COMBATLOG_HONORGAIN_EXHAUSTION1" }) do
        local s = _G[key]
        if type(s) == "string" and not issecret(s) then
            local p = s:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
            p = p:gsub("%%s", "(.-)"):gsub("%%d", "(%%d+)")
            honorPatterns[#honorPatterns + 1] = "^" .. p
        end
    end
end

local function VictimInfo(guid)
    local _, classFile, _, _, _, name = GetPlayerInfoByGUID(guid)
    if issecret(name) then name = nil end
    if issecret(classFile) then classFile = nil end
    local level
    if UnitTokenFromGUID then
        local unit = UnitTokenFromGUID(guid)
        if unit then
            local l = UnitLevel(unit)
            if not issecret(l) then level = l end
        end
    end
    return name, classFile, level
end

function BB:OnPartyKill(attackerGUID, targetGUID)
    do
        local sa, st = issecret(attackerGUID), issecret(targetGUID)
        local isPlayerTarget = not st and type(targetGUID) == "string" and targetGUID:find("^Player%-") ~= nil
        -- Only log kills of players, or anything with hidden values (NPC kills would flood the log)
        if st or sa or isPlayerTarget then
            self:Log("PARTY_KILL attacker=%s target=%s me=%s pet=%s combat=%s flagged=%s worldPvP=%s",
                sa and "<secret>" or tostring(attackerGUID), st and "<secret>" or tostring(targetGUID),
                tostring(not sa and attackerGUID == UnitGUID("player")), tostring(not sa and attackerGUID == UnitGUID("pet")),
                tostring(UnitAffectingCombat("player")), tostring(UnitIsPVP("player")), tostring((self:InWorldPvP())))
        end
    end
    if issecret(attackerGUID) or issecret(targetGUID) then
        -- The game hid this kill's details; say so once per zone
        self:Log("  rejected: kill details are secret")
        local zone = self:Zone()
        if self.secretWarnedZone ~= zone then
            self.secretWarnedZone = zone
            self:Print("|cffff8000The game is hiding kill details in %s, so kills here can't be counted.|r", zone)
        end
        return
    end
    if type(targetGUID) ~= "string" or not targetGUID:find("^Player%-") then return end
    local mine = attackerGUID == UnitGUID("player") or attackerGUID == UnitGUID("pet")
    local viaHelper = attackerGUID == UnitGUID("pet")
    local vName, vClass = VictimInfo(targetGUID)
    vName = BB.Norm(vName)
    -- A summoned helper that isn't my pet (a Dragon's Call whelp, a totem, a
    -- trinket guardian): the game names a creature as the killer. PARTY_KILL
    -- only covers me and my group, so if no groupmate's pet did it, it's mine:
    -- always when solo, and in a group when the victim was my own target.
    if not mine and type(attackerGUID) == "string" and attackerGUID:find("^Creature%-") then
        if not self:GroupPetGUIDs()[attackerGUID] then
            local t = self.lastEnemyTarget
            if not IsInGroup() or (vName and t and t.name == vName and GetTime() - t.t < 5) then
                mine, viaHelper = true, true
                self:Log("  killing blow by a summoned helper (%s) - counting as mine", attackerGUID:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)") or "creature")
            end
        end
    end
    lastPlayerDeath = { name = vName or "Unknown", class = vClass, t = GetTime(), mine = mine }
    if not mine then
        self:Log("  not my killing blow (honor may still credit an HK)")
        return
    end
    local ok, why = self:InWorldPvP()
    if not ok then
        self:Log("  rejected: zone reports %s", tostring(why))
        self:Print("|cffff8000Kill not counted: %s reports as %s.|r Type /bboard status for details.", self:Zone(), why)
        return
    end

    local _, classFile, level = VictimInfo(targetGUID)
    self:CountKillingBlow(vName or "Unknown", classFile or vClass, level, viaHelper)
end

-- GUIDs of my groupmates' pets, so their kills are never mistaken for mine
function BB:GroupPetGUIDs()
    local set = {}
    local prefix, n = IsInRaid() and "raid" or "party", IsInRaid() and 40 or 4
    for i = 1, n do
        local g = UnitGUID(prefix .. i .. "pet")
        if g and not issecret(g) then set[g] = true end
    end
    return set
end

-- Is any groupmate's pet attacking this player right now?
function BB:GroupPetOn(name)
    if not name or not IsInGroup() then return false end
    local prefix, n = IsInRaid() and "raid" or "party", IsInRaid() and 40 or 4
    for i = 1, n do
        local u = prefix .. i .. "pettarget"
        if UnitExists(u) then
            local tn = UnitName(u)
            if not issecret(tn) and BB.Norm(tn) == name then return true end
        end
    end
    return false
end

-- Shared by PARTY_KILL and by pet kills (which Forever doesn't send PARTY_KILL for)
-- Honor mode never drops a kill: every killing blow is counted, for both the
-- All kills and the Honor boards. It only holds back the celebration (the chat
-- announcement and the callouts) until honor arrives for that victim, and
-- skips it if none arrives within HONOR_WAIT seconds.
local HONOR_WAIT = 4
local pendingCelebrate = {}   -- victim name -> { class, level, zone, t }

-- Run an optional feature without letting its errors break kill counting
function BB:SafeCall(what, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then self:Log("ERROR in %s: %s", what, tostring(err)) end
    return ok, err
end

-- Head-to-head record with one enemy player: k = my killing blows on them,
-- d = times they killed me, plus when and where I last met them
function BB:NoteRival(name, classFile, field, zone)
    if not name then return end
    self.db.rivals = self.db.rivals or {}
    local r = self.db.rivals[name] or { k = 0, d = 0 }
    r[field] = (r[field] or 0) + 1
    r.class = classFile or r.class
    r.seen, r.zone = GetServerTime(), zone or r.zone
    self.db.rivals[name] = r
end

-- The enemy who has killed me most (at least 3 times); ties go to the most recent
function BB:Nemesis()
    local best, bestName
    for name, r in pairs(self.db.rivals or {}) do
        if (r.d or 0) >= 3 and (not best or r.d > best.d or (r.d == best.d and (r.seen or 0) > (best.seen or 0))) then
            best, bestName = r, name
        end
    end
    return bestName, best
end

function BB:CountKillingBlow(victim, classFile, level, viaPet)
    return self:DoCountKillingBlow(victim, classFile, level, viaPet)
end

-- Chat announcement + achievement callouts for one killing blow
function BB:CelebrateKB(victim, classFile, level, zone)
    if self.Flash then self:SafeCall("kill flash", self.Flash.Play, self.Flash) end
    if self:AnnounceKill("kb", victim, classFile, level, zone) and BB.ChatLocked() then
        self:Print("|cff808080Kill announcement will post when you leave combat.|r")
    end
    if BB.Ach then
        -- In honor mode, "kills today" for First Blood means honor killing blows
        local kb = self:MyToday()
        local count = self.db.settings.honorOnly and select(2, self:MyHonor()) or kb
        local ok, err = pcall(BB.Ach.OnKillingBlow, BB.Ach, victim, count)
        if not ok then self:Log("ERROR in achievements: %s", tostring(err)) end
    end
end

function BB:ReleaseCelebration(victim)
    local p = victim and pendingCelebrate[victim]
    if not p then return end
    pendingCelebrate[victim] = nil
    self:CelebrateKB(victim, p.class, p.level, p.zone)
end

-- My killing blows on each player per day, for the repeat-kill callouts
function BB:KillsOnToday(victim)
    local d = self.db.victimDays and self.db.victimDays[BB.Today()]
    return d and d[victim] or 0
end

function BB:DoCountKillingBlow(victim, classFile, level, viaPet)
    local zone = self:Zone()
    if not level then
        local c = levelByName[victim]
        if c and GetTime() - c.t < 300 then level = c.level end
    end
    recentKB[victim] = GetTime()
    recentCredit[victim] = GetTime()
    self:Log("  COUNTED killing blow on %s%s", victim, viaPet and " (by my pet)" or "")

    local me, day = BB.Me(), BB.Today()
    local kb, hk, as = self:MyToday()
    kb = kb + 1
    self:SetMyToday(kb, hk, as)
    self.db.lifetime.kb = self.db.lifetime.kb + 1

    table.insert(self.db.log, 1, { t = GetServerTime(), victim = victim, class = classFile, level = level, zone = zone })
    while #self.db.log > BB.MAX_LOG do table.remove(self.db.log) end
    self:AddFeed(me, victim, classFile, zone, level)

    self.db.victimDays = self.db.victimDays or {}
    local vd = self.db.victimDays[day] or {}
    self.db.victimDays[day] = vd
    vd[victim] = (vd[victim] or 0) + 1
    self:NoteRival(victim, classFile, "k", zone)
    if self.Hunt then self:SafeCall("bounty", self.Hunt.OnMyKill, self.Hunt, victim, classFile) end
    local again = vd[victim] > 1 and string.format(" |cff808080(x%d today)|r", vd[victim]) or ""

    self:Print("%s on %s%s in %s. Today: |cffffd100%d|r", viaPet and "Pet killing blow" or "Killing blow",
        BB.Colorize(victim, classFile), again, zone, kb)
    if self.db.settings.shareKills then
        self:SafeSync(self.Comm.SendKill, day, kb, hk, as, victim, classFile, zone)
    end
    if not self.db.settings.honorOnly then
        self:CelebrateKB(victim, classFile, level, zone)
    else
        pendingCelebrate[victim] = { class = classFile, level = level, zone = zone, t = GetTime() }
        C_Timer.After(HONOR_WAIT, function()
            local p = pendingCelebrate[victim]
            if p and GetTime() - p.t >= HONOR_WAIT - 0.1 then
                pendingCelebrate[victim] = nil
                BB:Log("  honor mode: no honor for %s - not announced", victim)
            end
        end)
    end
    self:Refresh()
end

-- A death seen by the scanner (killer unknown, e.g. not in my group).
-- Doesn't replace a fresher PARTY_KILL, then retries any honor waiting for a victim.
function BB:NoteSeenDeath(name, classFile)
    local d = lastPlayerDeath
    if not (d and not d.used and GetTime() - d.t < 2 and d.name == name) then
        if not (d and not d.used and GetTime() - d.t < 2) then
            lastPlayerDeath = { name = name, class = classFile, t = GetTime(), mine = false, seen = true }
        end
    end
    if self.pendingHonor and GetTime() - self.pendingHonor.t < 4 then
        local h = self.pendingHonor
        self.pendingHonor = nil
        self:CreditHonor(h.honor, h.msg)
    end
end

function BB:OnHonorGain(msg)
    self:Log("HONOR_GAIN: %s", issecret(msg) and "<secret>" or tostring(msg))
    if issecret(msg) or type(msg) ~= "string" then return end
    if not self:InWorldPvP() then return end
    if not honorPatterns then BuildHonorPatterns() end
    if not awardPatterns then BuildAwardPatterns() end

    -- 1) Old-style message that names the victim
    local victim, honor, classFile
    for _, p in ipairs(honorPatterns) do
        local a, b, c = msg:match(p)
        if a then
            victim = BB.Norm(a)
            honor = tonumber(c) or tonumber(b)
            break
        end
    end

    -- 2) Forever-style "You have been awarded N Honor." paired with a recent player death
    if not victim then
        for _, p in ipairs(awardPatterns) do
            local n = msg:match(p)
            if n then honor = tonumber(n) break end
        end
        if not honor then self:Log("  (not an honor message I recognize)") return end
        local d = lastPlayerDeath
        if d and not d.used and GetTime() - d.t < 5 then
            d.used = true
            if d.seen then
                -- Death seen by the scanner, no PARTY_KILL from anyone in my group
                self:AddHonor(honor)
                self:CreditNoEventKill(d.name, d.class, honor)
                return
            end
            victim, classFile = d.name, d.class
        end
    end

    if not victim then
        -- The death may not have been seen yet (scanner runs every 0.5s): wait briefly
        self.pendingHonor = { honor = honor, t = GetTime(), msg = msg }
        C_Timer.After(2.5, function()
            local h = BB.pendingHonor
            if h and h.msg == msg then
                BB.pendingHonor = nil
                BB:AddHonor(h.honor)
                BB:CreditUnmatchedHonor(h.honor)
            end
        end)
        return
    end
    self:AddHonor(honor)
    self:CreditHK(victim, classFile, honor)
end

-- Retry path: honor that arrived before the scanner saw the death
function BB:CreditHonor(honor, msg)
    local d = lastPlayerDeath
    self:AddHonor(honor)
    if d and not d.used and GetTime() - d.t < 5 then
        d.used = true
        if d.seen then self:CreditNoEventKill(d.name, d.class, honor)
        else self:CreditHK(d.name, d.class, honor) end
    else
        self:CreditUnmatchedHonor(honor)
    end
end

-- Was I fighting recently? (kill honor arrives during or just after combat)
function BB:RecentCombat()
    if UnitAffectingCombat("player") then return true end
    return self.combatEnded and GetTime() - self.combatEnded < 15
end

-- Honor from a kill whose victim Bloodboard never saw: still an HK, victim unknown
-- Honor for a kill the game sent no PARTY_KILL for. Nobody in my group landed
-- a normal killing blow, so decide whether it was most likely mine:
--   * my pet was attacking the victim  -> my (pet's) killing blow
--   * I'm solo and was fighting them   -> my killing blow (DoT, pet, ranged...)
--   * otherwise                        -> an honorable kill only
-- name may be nil when the death itself wasn't seen.
-- A kill the game sent no PARTY_KILL for: was it my killing blow? Checks my
-- pet's target, then my own fight (solo, or my target in a group with no
-- groupmate's pet on them). Returns victim, class, viaPet, reason, or nil.
function BB:ClaimNoEventKill(name, classFile)
    local now = GetTime()
    local p = self.lastPetTarget
    if p and UnitExists("pet") and now - p.t < 10 and now - (p.used or 0) > 30
            and (not name or p.name == name) then
        p.used = now
        if self.lastEnemyTarget and self.lastEnemyTarget.name == p.name then self.lastEnemyTarget.used = now end
        return p.name, p.class or classFile, true, "my pet was attacking " .. p.name
    end
    local t = self.lastEnemyTarget
    local fightingThem = t and now - t.t < 10 and now - (t.used or 0) > 30 and (not name or t.name == name)
    if not fightingThem and name then
        for _, e in pairs(engaged) do
            if e.name == name and now - e.t < 20 then fightingThem = true break end
        end
    end
    -- In a group, only when the victim was my own target and no groupmate's pet
    -- was on them (my pet or a summoned helper like a Dragon's Call whelp).
    local myTarget = t and now - t.t < 5 and (not name or t.name == name)
    if fightingThem and (not IsInGroup() or (myTarget and not self:GroupPetOn(name or t.name))) then
        local victim = name or t.name
        local cls = classFile or (t and t.name == victim and t.class) or nil
        if t and t.name == victim then t.used = now end
        return victim, cls, false, (IsInGroup() and "my target" or "solo") .. " and fighting " .. victim
    end
end

function BB:CreditNoEventKill(name, classFile, honor)
    local now = GetTime()
    local victim, cls, viaPet, why = self:ClaimNoEventKill(name, classFile)
    if victim then
        self:Log("  no PARTY_KILL; %s - counting as my%s killing blow", why, viaPet and " pet's" or "")
        self:CountKillingBlow(victim, cls, nil, viaPet)
        self:CreditHK(victim, cls, honor)
        return
    end
    local t = self.lastEnemyTarget
    if not name and t and now - t.t < 10 and now - (t.used or 0) > 30 then
        t.used = now
        name, classFile = t.name, t.class
        self:Log("  victim taken from my last enemy target: %s", name)
    end
    self:CreditHK(name, classFile, honor)
end

function BB:CreditUnmatchedHonor(honor)
    if self:RecentCombat() then
        self.lastAnonHK = GetTime()
        self:CreditNoEventKill(nil, nil, honor)
    else
        self:Log("  +%d honor out of combat (quest/bonus honor, not counted as an HK)", honor or 0)
        self:Refresh()
    end
end

function BB:AddHonor(honor)
    local day = BB.Today()
    self.db.honor = self.db.honor or {}
    self.db.honor[day] = (self.db.honor[day] or 0) + (honor or 0)
    self.db.lifetime.honor = (self.db.lifetime.honor or 0) + (honor or 0)
end

function BB:CreditHK(victim, classFile, honor)
    local day = BB.Today()

    if victim then recentCredit[victim] = GetTime() end
    local kbAt = victim and recentKB[victim]
    local wasMyKB = kbAt and GetTime() - kbAt < 5
    local kb, hk, as = self:MyToday()
    hk = hk + 1
    self:SetMyToday(kb, hk, as)
    self.db.lifetime.hk = self.db.lifetime.hk + 1
    local hn, hkb = self:AddMyHonor(honor or 0, wasMyKB and 1 or 0)
    if wasMyKB then self.db.lifetime.hkb = (self.db.lifetime.hkb or 0) + 1 end
    self:Log("  COUNTED honorable kill on %s (+%d honor)%s", victim or "<unseen victim>", honor or 0,
        wasMyKB and ", an honor killing blow" or "")

    -- Attach honor to my killing blow, or log the HK as a group kill
    local t = victim and recentKB[victim]
    if t and GetTime() - t < 5 then
        recentKB[victim] = nil
        local entry = self.db.log[1]
        if entry and entry.victim == victim then entry.honor = honor end
    else
        table.insert(self.db.log, 1, { t = GetServerTime(), victim = victim or "Unknown", class = classFile,
            zone = self:Zone(), honor = honor, assist = true })
        while #self.db.log > BB.MAX_LOG do table.remove(self.db.log) end
        if victim then
            self:Print("Honorable kill on %s (+%d honor). HKs today: |cffffd100%d|r",
                BB.Colorize(victim, classFile), honor or 0, hk)
        else
            self:Print("Honorable kill (+%d honor, victim not seen). HKs today: |cffffd100%d|r", honor or 0, hk)
        end
        self:AnnounceKill("hk", victim, classFile, nil, self:Zone())
    end

    if wasMyKB then self:ReleaseCelebration(victim) end
    if self.db.settings.shareKills then
        self:SafeSync(self.Comm.SendTotals, day, kb, hk, as)
        self:SafeSync(self.Comm.SendHonor, day, hn, hkb)
    end
    self:Refresh()
end

-------------------------------------------------------------------------------
-- Trivial assists: enemy players you were fighting who died, where you got
-- neither the killing blow nor an honorable kill (gray targets, someone else's KB).
--
-- Without the combat log there's no way to see who damaged whom, so "fighting"
-- means: while you are in combat, the enemy was your target/focus/mouseover,
-- or was targeting you. Only enemies with a visible nameplate (or targeted)
-- can be seen dying.
-------------------------------------------------------------------------------

local ENGAGE_WINDOW = 20   -- seconds an engagement stays "fresh"
local CONFIRM_DELAY = 3    -- wait for KB/HK messages, and filter Feign Death

local attackers = {}  -- guid -> { t, name, class } enemy players seen targeting me (for death tracking)
local deadSeen = {}   -- guid -> true once handled (cleared when they're alive again)

local function safe(v) if issecret(v) then return nil end return v end

-- Full "First Last" name for a unit. UnitName can return just the first name on
-- Forever (when last names are hidden), but the GUID lookup returns both.
local function FullName(unit)
    local guid = safe(UnitGUID(unit))
    if type(guid) == "string" then
        local _, _, _, _, _, name = GetPlayerInfoByGUID(guid)
        name = safe(name)
        if type(name) == "string" and name ~= "" then return BB.Norm(name) end
    end
    return BB.Norm(safe(UnitName(unit)))
end

local function EnemyPlayer(unit)
    if not UnitExists(unit) then return nil end
    if not safe(UnitIsPlayer(unit)) or not safe(UnitCanAttack("player", unit)) then return nil end
    local guid = safe(UnitGUID(unit))
    if type(guid) ~= "string" or not guid:find("^Player%-") then return nil end
    return guid
end

local function Remember(unit, guid)
    local name = FullName(unit)
    local _, classFile = UnitClass(unit)
    local e = engaged[guid] or {}
    e.t = GetTime()
    e.name = BB.Norm(name) or e.name
    e.class = safe(classFile) or e.class
    engaged[guid] = e
end

function BB:CountAssist(guid)
    local e = engaged[guid]
    engaged[guid] = nil
    if not e or not e.name then return end
    local t = recentCredit[e.name]
    if self.lastAnonHK and GetTime() - self.lastAnonHK < CONFIRM_DELAY + 3 then t = self.lastAnonHK end
    if t and GetTime() - t < CONFIRM_DELAY + 3 then
        self:Debug("Assist check %s: already credited as KB/HK", e.name)
        return
    end
    if not self:InWorldPvP() then return end

    -- A trivial (gray) kill gives no honor, and a pet's killing blow sends no
    -- PARTY_KILL either, so this death is the only sign of it. If it was my
    -- kill (my pet's target, or my own fight), count the killing blow.
    if not self.db.settings.honorOnly then
        local victim, cls, viaPet, why = self:ClaimNoEventKill(e.name, e.class)
        if victim then
            self:Log("  no PARTY_KILL and no honor; %s - counting as my%s killing blow (trivial kill)", why, viaPet and " pet's" or "")
            self:CountKillingBlow(victim, cls, e.level, viaPet)
            return
        end
    end

    local day, zone = BB.Today(), self:Zone()
    local kb, hk, as = self:MyToday()
    as = as + 1
    self:SetMyToday(kb, hk, as)
    self.db.lifetime.as = (self.db.lifetime.as or 0) + 1

    table.insert(self.db.log, 1, { t = GetServerTime(), victim = e.name, class = e.class, zone = zone, assist = true })
    while #self.db.log > BB.MAX_LOG do table.remove(self.db.log) end

    self:Print("Assist on %s in %s (no honor). Assists today: |cffffd100%d|r", BB.Colorize(e.name, e.class), zone, as)
    self:AnnounceKill("assist", e.name, e.class, nil, zone)
    if self.db.settings.shareKills then
        self:SafeSync(self.Comm.SendTotals, day, kb, hk, as)
    end
    self:Refresh()
end

local secretDeathLogged = {}

local function CheckUnit(unit, inCombat)
    local guid = EnemyPlayer(unit)
    if not guid then return end

    if unit == "target" or unit == "pettarget" then
        local _, cf = UnitClass(unit)
        local n = FullName(unit)
        if n then
            local key = unit == "target" and "lastEnemyTarget" or "lastPetTarget"
            local prev = BB[key]
            -- Keep the "used" mark while it's the same enemy
            if prev and prev.name == n then prev.t = GetTime()
            else BB[key] = { name = n, class = safe(cf), t = GetTime() } end
        end
    end

    local dead = safe(UnitIsDeadOrGhost(unit))
    if dead == nil then
        -- The game hid whether this enemy is dead, so their death can't be seen
        if not secretDeathLogged[guid] then
            secretDeathLogged[guid] = true
            BB:Log("Death status hidden by the game for %s", tostring(FullName(unit) or "an enemy"))
        end
        return
    end
    if not dead then
        deadSeen[guid] = nil
        local lvl = safe(UnitLevel(unit))
        local n = FullName(unit)
        if n and type(lvl) == "number" and lvl ~= 0 then levelByName[n] = { level = lvl, t = GetTime() } end
        if safe(UnitIsUnit(unit .. "target", "player")) then
            local _, cf = UnitClass(unit)
            attackers[guid] = { t = GetTime(), name = FullName(unit), class = safe(cf) }
        end
        if inCombat and (unit == "target" or unit == "focus" or unit == "mouseover" or unit == "pettarget"
                or safe(UnitIsUnit(unit .. "target", "player"))) then
            Remember(unit, guid)
        end
        return
    end

    -- Dead: record it once so a nameless honor message can be paired with it
    if deadSeen[guid] then return end
    deadSeen[guid] = true
    do
        local n = FullName(unit)
        local _, cf = UnitClass(unit)
        if n then BB:NoteSeenDeath(n, safe(cf)) end
    end
    local e = engaged[guid]
    if not e or GetTime() - e.t > ENGAGE_WINDOW then
        BB:Log("Saw enemy %s dead (not engaged - no assist)", tostring(FullName(unit)))
        return
    end
    BB:Debug("Saw engaged enemy %s die, confirming in %ds", tostring(e.name), CONFIRM_DELAY)

    C_Timer.After(CONFIRM_DELAY, function()
        -- Feign Death check: if we can still see them and they're up, it wasn't a kill
        local u = UnitTokenFromGUID and UnitTokenFromGUID(guid)
        if u and safe(UnitIsFeignDeath and UnitIsFeignDeath(u)) then deadSeen[guid] = nil return end
        if u and safe(UnitIsDeadOrGhost(u)) == false then deadSeen[guid] = nil return end
        BB:CountAssist(guid)
    end)
end

local scanUnits = { "target", "focus", "mouseover", "pettarget" }
function BB:ScanEnemies()
    if not self.db or not self:InWorldPvP() then return end
    local inCombat = UnitAffectingCombat("player")
    for _, u in ipairs(scanUnits) do CheckUnit(u, inCombat) end
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local u = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        if u then CheckUnit(u, inCombat) end
    end
    -- Forget stale engagements
    local now = GetTime()
    for guid, e in pairs(engaged) do
        if now - e.t > ENGAGE_WINDOW * 3 then engaged[guid] = nil end
    end
    for guid, e in pairs(attackers) do
        if now - e.t > 60 then attackers[guid] = nil end
    end
end

-- pcall so one bad frame can't stop the scanner for the rest of the session
local scanErrorShown = false
C_Timer.NewTicker(0.5, function()
    local ok, err = pcall(BB.ScanEnemies, BB)
    if not ok and not scanErrorShown then
        scanErrorShown = true
        BB:Print("Enemy scan error (assists may be missed): %s", tostring(err))
    end
end)

-------------------------------------------------------------------------------
-- Deaths: when an enemy player kills you
--
-- The killer comes from Blizzard's death recap when the game lets addons read
-- it; otherwise it's the enemy player who was targeting you most recently.
-- Deaths with no enemy player involved (mobs, falling) are not recorded.
-------------------------------------------------------------------------------

local function KillerFromRecap()
    if not (C_DeathRecap and C_DeathRecap.GetRecapEvents) then return nil end
    local ok, events = pcall(C_DeathRecap.GetRecapEvents)
    if not ok or type(events) ~= "table" or issecret(events) then return nil end
    -- The killing blow is the event with overkill, or else the latest one
    local best
    for _, ev in ipairs(events) do
        if type(ev) == "table" then
            local src = safe(ev.sourceGUID)
            if type(src) == "string" and src:find("^Player%-") and src ~= UnitGUID("player") then
                if not best or (safe(ev.overkill) or 0) > 0 or (safe(ev.timestamp) or 0) > (safe(best.timestamp) or 0) then
                    best = ev
                    if (safe(ev.overkill) or 0) > 0 then break end
                end
            end
        end
    end
    if not best then return nil end
    local guid = safe(best.sourceGUID)
    local _, classFile, _, _, _, name = GetPlayerInfoByGUID(guid)
    name = BB.Norm(safe(name)) or BB.Norm(safe(best.sourceName))
    return name and { name = name, class = safe(classFile), spell = safe(best.spellName), source = "recap" } or nil
end

local function KillerFromAttackers()
    local best
    for _, e in pairs(attackers) do
        if e.name and GetTime() - e.t < 15 and (not best or e.t > best.t) then best = e end
    end
    return best and { name = best.name, class = best.class, source = "targeting" } or nil
end

-- The game can send PLAYER_DEAD twice for one death (seen in the same second),
-- so a second event within DEATH_DEBOUNCE seconds is the same death.
local DEATH_DEBOUNCE = 10
local lastDeathEvent = 0

function BB:OnPlayerDead()
    local now = GetTime()
    if now - lastDeathEvent < DEATH_DEBOUNCE then
        self:Log("PLAYER_DEAD repeated within %ds - same death, ignored", DEATH_DEBOUNCE)
        return
    end
    lastDeathEvent = now
    local ok, why = self:InWorldPvP()
    if ok and IsInInstance() then ok, why = false, "instance" end   -- dungeons, raids, scenarios
    -- Only an open-world death ends the kill streak: kills aren't counted in
    -- instances, so dying in one (a dungeon wipe, a battleground) keeps it.
    if not ok then
        if (self.db.streak or 0) > 0 then self:Log("PLAYER_DEAD in %s: kill streak of %d kept", tostring(why), self.db.streak) end
        self:Log("PLAYER_DEAD ignored: %s", tostring(why))
        return
    end
    if BB.Ach then pcall(BB.Ach.OnDeath, BB.Ach, nil) end   -- an open-world death ends the kill streak
    local zone = self:Zone()
    -- Give the death recap a moment to fill in
    C_Timer.After(1, function()
        local k = KillerFromRecap() or KillerFromAttackers()
        if not k then
            BB:Log("PLAYER_DEAD: no enemy player found (not a PvP death)")
            return
        end
        BB:RecordDeath(k, zone)
    end)
end

function BB:RecordDeath(k, zone)
    local day = BB.Today()
    self.db.deaths = self.db.deaths or {}
    self.db.deathDays = self.db.deathDays or {}
    table.insert(self.db.deaths, 1, { t = GetServerTime(), killer = k.name, class = k.class, spell = k.spell, zone = zone })
    while #self.db.deaths > BB.MAX_LOG do table.remove(self.db.deaths) end
    self.db.deathDays[day] = (self.db.deathDays[day] or 0) + 1
    self.db.lifetime.deaths = (self.db.lifetime.deaths or 0) + 1
    wipe(attackers)
    self.db.revengeTarget = k.name
    self:NoteRival(k.name, k.class, "d", zone)
    self:Log("DEATH: killed by %s (%s)%s", k.name, k.source, k.spell and (" with " .. k.spell) or "")
    self:Print("Killed by %s%s in %s. Deaths today: |cffffd100%d|r",
        BB.Colorize(k.name, k.class), k.spell and (" (" .. k.spell .. ")") or "", zone, self.db.deathDays[day])
    self:Refresh()
end

function BB:DeathsToday()
    return (self.db.deathDays or {})[BB.Today()] or 0
end

-------------------------------------------------------------------------------
-- Guild roster class cache (for coloring the board)
-------------------------------------------------------------------------------

function BB:ScanRoster()
    if not IsInGuild() then return end
    local n, online1, online2 = GetNumGuildMembers()
    local names = {}
    for i = 1, n do
        local name, _, _, _, _, _, _, _, _, _, classFile = GetGuildRosterInfo(i)
        if name and not issecret(name) then
            local norm = BB.Norm(name)
            if norm then
                names[#names + 1] = norm
                if classFile then self.db.classes[norm] = classFile end
            end
        end
    end
    local online = math.max(tonumber(online1) or 0, tonumber(online2) or 0)
    if BB.Guilds then
        local ok, err = pcall(BB.Guilds.OnRoster, BB.Guilds, names, online)
        if not ok then BB:Log("ERROR in roster check: %s", tostring(err)) end
    end
    self:Refresh()
end

function BB:ClassOf(name)
    if name == BB.Me() then return select(2, UnitClass("player")) end
    return self.db.classes[name]
end

-------------------------------------------------------------------------------
-- Daily recap and guild chat post
-------------------------------------------------------------------------------

-- First login after the weekly reset: last week's champions
function BB:ShowWeekRecap()
    if not self.Boards then return end
    local _, weekStart = self.Boards:WeekDays(0)
    if self.db.weekRecapShown == weekStart then return end
    self.db.weekRecapShown = weekStart
    local week = self.Boards:WeekMap(-1)
    local wk, wh = self:RankMap(week)[1], self:RankedHonor(nil, week)[1]
    if wk and wk.kb > 0 then
        self:Print("|cffffd100Last week's champion:|r %s with |cffffd100%d|r killing blows. The weekly board has reset.",
            BB.Colorize(wk.name, self:ClassOf(wk.name)), wk.kb)
        if wh and wh.hn > 0 then
            self:Print("Most kill honor last week: %s with |cffffd100%d|r honor.",
                BB.Colorize(wh.name, self:ClassOf(wh.name)), wh.hn)
        end
    end
end

function BB:ShowRecap()
    self:SafeCall("weekly recap", self.ShowWeekRecap, self)
    local yesterday = BB.Today(-1)
    if self.db.recapShown == yesterday then return end
    local list = self:Ranked(yesterday)
    local shown = false

    local top = list[1]
    if top and top.kb > 0 then
        shown = true
        self:Print("Yesterday's top killer: %s with |cffffd100%d|r killing blows (%d HKs).",
            BB.Colorize(top.name, self:ClassOf(top.name)), top.kb, top.hk)
    end

    -- The Ultimate Team Guy: most assists yesterday (a tie goes to more HKs)
    local best
    for _, e in ipairs(list) do
        if e.as > 0 and (not best or e.as > best.as or (e.as == best.as and e.hk > best.hk)) then best = e end
    end
    if best then
        shown = true
        self:Print("The Ultimate Team Guy: %s with |cffffd100%d|r assist%s.",
            BB.Colorize(best.name, self:ClassOf(best.name)), best.as, best.as == 1 and "" or "s")
    end

    if shown then self.db.recapShown = yesterday end
end

-- Kill announcements. Two independent channels:
--   guild  - GUILD chat, at most one message per settings.guildRate seconds
--   group  - PARTY or RAID chat while grouped, no cooldown
-- Midnight-engine clients block addon chat while you're in combat, so each
-- channel holds its kills and posts them together once chat is allowed.

local function ChatLocked()
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local locked = C_ChatInfo.InChatMessagingLockdown()
        if locked and not issecret(locked) then return true end
    end
    return InCombatLockdown() or UnitAffectingCombat("player")
end
BB.ChatLocked = ChatLocked

local warned = {}
local function SendChat(msg, chatType)
    local lock = "n/a"
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
        local ok, v = pcall(C_ChatInfo.InChatMessagingLockdown)
        lock = (not ok and "error") or (issecret(v) and "<secret>") or tostring(v)
    end
    BB:Log("Posting to %s (combat=%s flagged=%s lockdown=%s)", chatType, tostring(UnitAffectingCombat("player")),
        tostring(UnitIsPVP("player")), lock)
    local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
    local ok, err = pcall(send, msg, chatType)
    if not ok then
        if not warned[chatType] then
            warned[chatType] = true
            BB:Print("Couldn't post to %s chat: %s", chatType:lower(), tostring(err))
        end
        return false
    end
    return true
end

-- Delivery check. A blocked SendChatMessage fails silently (ADDON_ACTION_BLOCKED),
-- so after each post we wait for our own message to show up in chat. If it
-- doesn't, it is retried from the player's next click or key press, which
-- counts as a hardware event, and logged either way.
local expected = {}   -- text -> { chatType, t, viaInput }
local inputQueue = {} -- { msg, chatType } waiting for a click/keypress
local blockedNoticeShown, inputFailNoticeShown = false, false

local function Track(msg, chatType, viaInput)
    local key = chatType .. "\001" .. msg
    expected[key] = { chatType = chatType, t = GetTime(), viaInput = viaInput }
    C_Timer.After(4, function()
        local e = expected[key]
        if not e then return end   -- delivered
        expected[key] = nil
        if not viaInput then
            BB:Log("Chat post to %s not seen - game blocked it; will retry on next click/keypress", chatType)
            inputQueue[#inputQueue + 1] = { msg = msg, chatType = chatType }
            if not blockedNoticeShown then
                blockedNoticeShown = true
                BB:Print("|cffff8000The game blocked an automatic chat post.|r It will be sent on your next click or key press.")
            end
        else
            BB:Log("Chat post to %s blocked even from a click/keypress", chatType)
            if not inputFailNoticeShown then
                inputFailNoticeShown = true
                BB:Print("|cffff0000The game blocked the kill announcement.|r Message was: %s", msg)
            end
        end
    end)
end

function BB:OnOwnChat(text, chatType)
    if issecret(text) or type(text) ~= "string" then return end
    local key = chatType .. "\001" .. text
    local e = expected[key]
    if e then
        expected[key] = nil
        self:Log("Chat post to %s delivered%s", e.chatType, e.viaInput and " (from click/keypress)" or "")
    end
end

-- True while an earlier post on this channel is unconfirmed or waiting for a
-- click/keypress retry. Newer posts wait behind it so chat stays in order.
local function EarlierPostPending(chatType)
    for _, item in ipairs(inputQueue) do
        if item.chatType == chatType then return "input" end
    end
    local prefix = chatType .. "\001"
    for key in pairs(expected) do
        if key:sub(1, #prefix) == prefix then return "confirming" end
    end
    return nil
end
BB.EarlierPostPending = EarlierPostPending

-- Send queued posts from inside a hardware event (mouse down / key down)
local function FromInput()
    if #inputQueue == 0 or ChatLocked() then return end
    local q = inputQueue
    inputQueue = {}
    for _, item in ipairs(q) do
        if SendChat(item.msg, item.chatType) then Track(item.msg, item.chatType, true) end
    end
end
function BB:QueueForInput(msg, chatType)
    inputQueue[#inputQueue + 1] = { msg = msg, chatType = chatType }
    self:Log("Queued %s post behind an earlier blocked one", chatType)
end
WorldFrame:HookScript("OnMouseDown", FromInput)
local keyCatcher = CreateFrame("Frame", "BloodboardKeyCatcher", UIParent)
keyCatcher:EnableKeyboard(true)
keyCatcher:SetPropagateKeyboardInput(true)   -- never swallow the key
keyCatcher:SetScript("OnKeyDown", FromInput)

function BB.SendGuild(msg)
    if not IsInGuild() then return true end
    local ok = SendChat(msg, "GUILD")
    if ok then Track(msg, "GUILD", false) end
    return ok
end

local function GroupChannel()
    if IsInRaid(LE_PARTY_CATEGORY_HOME) then return "RAID" end
    if IsInGroup(LE_PARTY_CATEGORY_HOME) then return "PARTY" end
end

local channels = {
    guild = { setting = "guildChat", cooldown = function() return BB.db.settings.guildRate or 30 end, label = "guild",
              target = function() return IsInGuild() and "GUILD" or nil end },
    group = { setting = "groupChat", cooldown = function() return 0 end, label = "party/raid",
              target = GroupChannel },
}
-- pending: kill lines combined into one post; extras: whole messages (like the
-- repeat-kill roasts) sent one by one after it, in order
for _, c in pairs(channels) do c.pending = {}; c.extras = {}; c.lastSent = 0 end
-- Always handled in this order, so a kill's guild and party posts never swap places
local CHANNEL_ORDER = { channels.guild, channels.group }

local Flush
local function Schedule(c, delay)
    if c.timer then return end
    c.timer = C_Timer.NewTimer(delay, function() c.timer = nil; Flush(c) end)
end

local function SendExtra(c, chatType)
    local earlier = BB.EarlierPostPending(chatType)
    if earlier == "confirming" then Schedule(c, 1) return end
    local msg = table.remove(c.extras, 1)
    if earlier == "input" then
        BB:QueueForInput(msg, chatType)
    elseif SendChat(msg, chatType) then
        Track(msg, chatType, false)
    else
        table.insert(c.extras, 1, msg)
        Schedule(c, 10)
        return
    end
    if #c.extras > 0 then Schedule(c, 1.5) end
end

function Flush(c)
    if #c.pending == 0 and #c.extras == 0 then return end
    if not BB.db.settings[c.setting] then wipe(c.pending); wipe(c.extras) return end
    local chatType = c.target()
    if not chatType then wipe(c.pending); wipe(c.extras) return end   -- left the guild/group
    if ChatLocked() then
        c.waiting = true      -- PLAYER_REGEN_ENABLED retries; also poll in case the lock isn't combat
        Schedule(c, 5)
        return
    end
    -- Extra messages go out after any kill post, without the kill-post cooldown
    if #c.pending == 0 then return SendExtra(c, chatType) end
    local wait = c.cooldown() - (GetTime() - c.lastSent)
    if wait > 0 then Schedule(c, wait) return end
    local earlier = BB.EarlierPostPending(chatType)
    if earlier == "confirming" then Schedule(c, 1) return end   -- wait for the delivery check

    local n = #c.pending
    local kb, hk = BB:MyToday()
    local hn = BB:MyHonor()
    local today
    if BB.db.settings.honorOnly then
        today = string.format("%d kill honor today.", hn)
    elseif BB.db.settings.kbOnly then
        today = string.format("%d killing blow%s today.", kb, kb == 1 and "" or "s")
    else
        today = string.format("Today: %d KBs, %d HKs.", kb, hk)
    end
    local msg
    local first = c.pending[1]
    if n == 1 and first.kind == "kb" and first.victim and BB.Lines then
        -- A single killing blow: one of the kill-post lines (built-in or the player's own)
        local vd = BB.db.victimDays and BB.db.victimDays[BB.Today()]
        local line = BB.Lines:Pick("kill", { victim = first.victim, who = first.who, zone = first.zone,
            level = first.level or "", class = first.class or "", today = today, kb = kb, hk = hk, honor = hn,
            times = vd and vd[first.victim] or 1, me = BB.Me() })
        msg = string.format("%s %s", BB.ChatTag(), line or (first.text .. ". " .. today))
        if #msg > 250 then msg = string.format("%s %s. %s", BB.ChatTag(), first.text, today) end
    elseif n == 1 then
        msg = string.format("%s %s. %s", BB.ChatTag(), first.text, today)
    else
        local texts = {}
        for i, item in ipairs(c.pending) do texts[i] = item.text end
        msg = string.format("%s %d kills: %s. %s", BB.ChatTag(), n, table.concat(texts, ", "), today)
        if #msg > 250 then
            msg = string.format("%s %d kills since my last post. %s", BB.ChatTag(), n, today)
        end
    end
    if earlier == "input" then
        -- An older post is waiting for a click/keypress: line up behind it
        BB:QueueForInput(msg, chatType)
        wipe(c.pending)
        c.lastSent = GetTime()
    elseif SendChat(msg, chatType) then
        Track(msg, chatType, false)
        wipe(c.pending)
        c.lastSent = GetTime()
    else
        Schedule(c, 10)
        return
    end
    if #c.extras > 0 then Schedule(c, 1.5) end
end

function BB:OnCombatEnded()
    for _, c in ipairs(CHANNEL_ORDER) do
        if c.waiting then
            c.waiting = false
            if c.timer then c.timer:Cancel(); c.timer = nil end
            C_Timer.After(1, function() Flush(c) end)
        end
    end
end

-- kind: "kb" (my killing blow), "hk" (honor credit), "assist" (no-honor assist)
local KIND_TEXT = { kb = "Killed %s", hk = "Honorable kill on %s", assist = "Assist on %s" }
local KIND_SHORT = { kb = "killed %s", hk = "HK on %s", assist = "assist on %s" }

function BB:AnnounceKill(kind, victim, classFile, level, zone)
    if kind ~= "kb" and self.db.settings.kbOnly then return false end
    local className = classFile and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[classFile]
    local who = victim or "an unseen enemy"
    local lvlText = level and (level > 0 and tostring(level) or (level < 0 and "??")) or nil
    if victim and lvlText and className then who = string.format("%s (%s %s)", victim, lvlText, className)
    elseif victim and className then who = string.format("%s (%s)", victim, className) end
    local whoName = who
    who = who .. " in " .. (zone or self:Zone())
    local queued = false
    for _, c in ipairs(CHANNEL_ORDER) do
        if self.db.settings[c.setting] and c.target() then
            -- First item reads as a sentence; later ones are joined into a list
            local fmt = (#c.pending == 0 and KIND_TEXT or KIND_SHORT)[kind]
            c.pending[#c.pending + 1] = { text = string.format(fmt, who), kind = kind, victim = victim, who = whoName,
                zone = zone or self:Zone(), level = lvlText, class = className }
            queued = true
            Flush(c)
        end
    end
    return queued
end

function BB:SetGuildRate(seconds)
    seconds = math.floor(math.max(0, math.min(600, seconds)))
    self.db.settings.guildRate = seconds
    if seconds == 0 then
        self:Print("Guild announcements: once per fight (no minimum gap).")
    else
        self:Print("Guild announcements: at most one every |cffffd100%d|r seconds.", seconds)
    end
    self:Refresh()
end

-- Repeat-kill roasts posted to guild and party/raid chat. The joke is on the
-- killer (me); the victim is only named. Lines are templates:
--   {me} my name, {victim} the player, {n} kills on them today, {nth} "5th"
-- Players can add their own lines and switch built-in ones off with
-- /bboard roast ...; those edits live in BloodboardDB.roasts.
local ROAST_TIERS = { "bully", "spawncamper", "landlord" }
local ROAST_ALIASES = { bully = "bully", ["5"] = "bully", spawncamper = "spawncamper", camper = "spawncamper",
    spawn = "spawncamper", ["10"] = "spawncamper", landlord = "landlord", ["20"] = "landlord" }
local ROAST_LABEL = { bully = "Bully (5)", spawncamper = "Spawn Camper (10)", landlord = "Landlord (20)" }

local ROASTS = {
    bully = {
        "{me} just killed {victim} for the {nth} time today. Their mother would be so disappointed.",
        "{me} has killed {victim} {n} times today and shows no signs of stopping. What a jerk.",
        "Update: {me} is still picking on {victim}. That's {n} today. Someone take away their weapon.",
        "{me} has killed {victim} {n} times today. Bullying is not a personality, {me}.",
        "{victim} has died to {me} {n} times today. {me} calls this practice. We call it a problem.",
        "{n} kills on {victim} today. {me} definitely peaked in middle school.",
        "{me} has found a favorite punching bag: {victim}. {n} kills and counting.",
        "{me} keeps killing {victim} ({n} today). Somebody explain the words fair fight to {me}.",
        "{me} is {n} kills deep on {victim} today and somehow still proud of it.",
        "Fun fact: {me} has killed {victim} {n} times today. Less fun fact: {me} is enjoying it.",
        "{me} has killed {victim} {n} times today. This is why nobody invites {me} to parties.",
        "{victim} just wanted to quest. {me} has killed them {n} times today anyway.",
        "{n} kills on {victim}. {me} is the reason the graveyard has a waiting list.",
        "{me} has killed {victim} {n} times today. HR has been notified.",
        "Breaking: local menace {me} kills {victim} for the {nth} time today.",
    },
    spawncamper = {
        "{me} has killed {victim} {n} times today. This is officially a hostage situation.",
        "{n} kills on {victim} today. {me} has no mercy and, frankly, no life.",
        "{me} is camping {victim}'s corpse like it's their job. {n} kills today.",
        "{me} has been parked on {victim}'s graveyard so long it's on the map now. {n} kills today.",
        "{n} kills on {victim} today. {me} has brought snacks and a folding chair.",
        "{me} has killed {victim} {n} times today. The Spirit Healer is filing a complaint.",
        "{victim}'s hearthstone is on cooldown and {me} knows it. {n} kills today.",
        "{me} has killed {victim} {n} times today. At this point it's just a hobby.",
        "{n} kills on {victim} today. {me} has set up a tent and a mailbox.",
        "{me} spawn camped {victim} {n} times today and called it world PvP. Sure, {me}.",
        "{me} has killed {victim} {n} times today. The graveyard is now sponsored by {me}.",
        "{victim} has seen the inside of a graveyard {n} times today, all thanks to {me}.",
        "{me} has killed {victim} {n} times today and is still waiting at the graveyard. Unbelievable.",
        "{n} kills on {victim}. {me} has stopped questing entirely to focus on being awful.",
        "{me} has killed {victim} {n} times today. Somebody check if {me} has ever touched grass.",
    },
    landlord = {
        "{me} has killed {victim} {n} times today. {victim} lives here now and pays rent to {me}.",
        "{n} kills on {victim} today. {me} has been reported to the Horde Council for being the worst.",
        "{me} has killed {victim} {n} times today. Somebody please log {me} off.",
        "{me} now owns {victim}'s graveyard. {n} kills today, and rent is due Friday.",
        "{n} kills on {victim} today. {me} has started charging admission.",
        "{me} has killed {victim} {n} times today. {victim} should consider a new server, or a new hobby.",
        "{me} has killed {victim} {n} times today. Historians will study this cruelty.",
        "{n} kills on {victim}. {me} has been banned from three taverns for gloating.",
        "{me} has killed {victim} {n} times today. Even the Scourge thinks this is a bit much.",
        "{victim} has died {n} times today, every one courtesy of {me}. The Warchief would be ashamed.",
        "{n} kills on {victim} today. {me} is now legally required to pay {victim}'s repair bill.",
        "{me} has killed {victim} {n} times today. That's not PvP, that's a lifestyle.",
        "{me} has killed {victim} {n} times today. The guild officially does not know {me}.",
        "{n} kills on {victim}. {me} has made a farm out of a person. Truly villainous.",
        "{me} has killed {victim} {n} times today. Someone get {victim} a hug and {me} a restraining order.",
    },
}
BB.ROASTS = ROASTS

local function Ordinal(n)
    local last2, last = n % 100, n % 10
    if last2 >= 11 and last2 <= 13 then return n .. "th" end
    return n .. (last == 1 and "st" or last == 2 and "nd" or last == 3 and "rd" or "th")
end

-- My edits: custom lines per tier, and built-in lines switched off by number
local function RoastEdits()
    BB.db.roasts = BB.db.roasts or {}
    local r = BB.db.roasts
    r.custom = r.custom or {}
    r.off = r.off or {}
    for _, t in ipairs(ROAST_TIERS) do
        r.custom[t] = r.custom[t] or {}
        r.off[t] = r.off[t] or {}
    end
    return r
end

-- A whole extra message (roast, bounty news) for each enabled chat channel;
-- it waits for combat to end like kill posts do. guildOnly skips party/raid.
function BB:AnnounceExtra(line, guildOnly)
    local msg = BB.ChatTag() .. " " .. line
    if #msg > 250 then msg = msg:sub(1, 250) end
    for _, c in ipairs(CHANNEL_ORDER) do
        if self.db.settings[c.setting] and c.target() and not (guildOnly and c ~= channels.guild) then
            c.extras[#c.extras + 1] = msg
            Flush(c)
        end
    end
end

-- key: "bully", "spawncamper" or "landlord"
function BB:AnnounceRoast(key, victim, times)
    if self.db.settings.roast == false then return end
    if not ROASTS[key] or not victim then return end
    local line = BB.Lines:Pick(key, { me = BB.Me(), victim = victim, n = times, nth = Ordinal(times) })
    if line then self:AnnounceExtra(line) end
end
BB.ROASTS, BB.ROAST_LABEL, BB.RoastEdits, BB.Ordinal = ROASTS, ROAST_LABEL, RoastEdits, Ordinal

-- /bboard roast [on|off|list|add|remove|restore|test] ...
function BB:RoastCommand(arg, rawArg)
    local s = self.db.settings
    local sub, rest = arg:match("^(%S*)%s*(.-)$")
    local rawRest = (rawArg or ""):match("^%S*%s*(.-)$") or ""
    if sub == "" then return self:SetRoast(s.roast == false) end
    if sub == "on" or sub == "off" then return self:SetRoast(sub == "on") end

    -- /bboard roast <list|add|remove|restore|mine|test> <tier> [...]
    local tierWord, after = rest:match("^(%S*)%s*(.-)$")
    local rawAfter = rawRest:match("^%S*%s*(.-)$") or ""
    if not ROAST_ALIASES[tierWord or ""] then
        self:Print("Roasts: /bboard roast on|off, or /bboard roast <list|add|remove|restore|mine|test> <bully|camper|landlord> ...")
        print("  The Lines editor (Settings tab, Edit lines) does all of this with buttons.")
        return
    end
    BB.Lines:Command(tierWord, sub, after, rawAfter, "/bboard roast <sub> " .. tierWord)
end

function BB:SetRoast(on)
    self.db.settings.roast = on and true or false
    self:Print("Repeat-kill roasts in chat: %s", on and "|cff00ff00on|r" or "|cffff0000off|r")
end

function BB:SetHonorOnly(on)
    self.db.settings.honorOnly = on and true or false
    if BB.UI then BB.UI.tab = on and "honor" or "all" end
    self:Print("Honor mode: %s", on and "|cff00ff00on|r - the Honor board, and only kills that give honor are announced" or "|cffff0000off|r")
    self:Refresh()
end

function BB:SetKBOnly(on)
    self.db.settings.kbOnly = on and true or false
    self:Print("Announce only killing blows: %s", on and "|cff00ff00on|r" or "|cffff0000off|r (HKs and assists are announced too)")
    self:Refresh()
end

local function SetChannel(key, on)
    local c = channels[key]
    BB.db.settings[c.setting] = on and true or false
    if not on then wipe(c.pending) end
    BB:Print("Kill announcements in %s chat: %s", c.label,
        on and ("|cff00ff00on|r" .. (c.cooldown() > 0 and string.format(" (at most every %ds)", c.cooldown()) or "")) or "|cffff0000off|r")
    BB:Refresh()
end
function BB:SetGuildChat(on) SetChannel("guild", on) end
function BB:SetGroupChat(on) SetChannel("group", on) end

-- Post today's top killers to guild chat, one line per player like a damage
-- meter report. Lines go out one at a time: each waits until the previous one
-- has shown up in guild chat (and at least LINE_GAP seconds), so the server
-- can't deliver them out of order.
local LINE_GAP = 0.7
local postingBoard = false

-- which: "all" (killing blows) or "honor" (kill honor earned); defaults to the
-- board the window shows, else honor mode's board.
-- range: "week" (default), "day" or "all"; offset: weeks or days back
function BB:PostToGuild(count, which, range, offset)
    if not IsInGuild() then self:Print("You are not in a guild."); return end
    if postingBoard then self:Print("Still posting the last report, one moment."); return end
    which = which or (BB.UI and BB.UI.tab) or (self.db.settings.honorOnly and "honor" or "all")
    local honor = which == "honor"
    range, offset = range or "week", offset or 0
    local list, title = BB.Boards:View(range, offset, honor)
    local when
    if range == "day" then
        when = offset == 0 and "today" or offset == -1 and "yesterday" or ("on " .. BB.Boards.Short(BB.Today(offset)))
    else
        when = (title or "This week"):gsub("^%u", string.lower)
    end
    if #list == 0 then self:Print(honor and "No kill honor recorded %s yet." or "No kills recorded %s yet.", when); return end

    local lines = { string.format(honor and "%s %s top honor %s:" or "%s %s top killers %s:", BB.ChatTag(), BB.GUILD, when) }
    for i = 1, math.min(count or 5, #list) do
        local e = list[i]
        local line
        if honor then
            line = string.format("%d. %s - %d honor", i, e.name, e.hn)
            if e.hkb > 0 then line = line .. string.format(", %d KB", e.hkb) end
            if e.hk > 0 then line = line .. string.format(", %d HK", e.hk) end
        else
            line = string.format("%d. %s - %d KB", i, e.name, e.kb)
            if e.hk > 0 then line = line .. string.format(", %d HK", e.hk) end
            if e.as > 0 then line = line .. string.format(", %d assists", e.as) end
        end
        lines[#lines + 1] = line
    end

    postingBoard = true
    local i, lastSent = 0, 0
    local function SendNext()
        i = i + 1
        local msg = lines[i]
        if not msg then postingBoard = false return end
        if BB.EarlierPostPending("GUILD") == "input" then
            BB:QueueForInput(msg, "GUILD")   -- keep it behind a line the game held back
        else
            BB.SendGuild(msg)
        end
        lastSent = GetTime()
        if not lines[i + 1] then postingBoard = false return end
        local ticker
        ticker = C_Timer.NewTicker(0.1, function()
            local elapsed = GetTime() - lastSent
            -- Next line once this one is confirmed in chat (or after 5s regardless)
            if elapsed >= LINE_GAP and (not BB.EarlierPostPending("GUILD") or elapsed >= 5) then
                ticker:Cancel()
                SendNext()
            end
        end)
    end
    SendNext()
end

-- Guild sync must never stop a kill from being counted or announced
function BB:SafeSync(fn, ...)
    local ok, err = pcall(fn, self.Comm, ...)
    if not ok then self:Log("ERROR in guild sync: %s", tostring(err)) end
end

function BB:Refresh()
    if self.UI and self.UI.Refresh then self.UI:Refresh() end
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

local f = CreateFrame("Frame")
BB.eventFrame = f

local function OnEvent(_, event, ...)
    if event == "ADDON_LOADED" then
        if ... ~= ADDON then return end
        BB:InitDB()
        BB.Comm:Init()
        f:UnregisterEvent("ADDON_LOADED")
    elseif not BB.db then
        return
    elseif event == "PLAYER_LOGIN" then
        BB.RefreshServerOffset()
        BB:MigrateSelfName()
        BB:RepairSelfAliases()
        BB:SafeCall("all-time seed", BB.Boards.SeedArchive, BB.Boards)
        if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
        C_Timer.After(8, function()
            -- wait for the game to say which guild this is, so the right boards are synced
            BB.Guilds:WhenKnown(function()
                BB:SafeSync(BB.Comm.RequestBoard, BB.Today())
                -- the all-time board carries my own totals from any other computer I play on
                BB:SafeSync(BB.Comm.RequestBoard, "ALL")
                BB:SafeSync(BB.Comm.SendLifetime)
                if BB.db.settings.dailyRecap then BB:ShowRecap() end
            end)
        end)
    elseif event == "PARTY_KILL" then
        BB:OnPartyKill(...)
    elseif event == "CHAT_MSG_COMBAT_HONOR_GAIN" then
        BB:OnHonorGain(...)
    elseif event == "PLAYER_ENTERING_WORLD" then
        local isLogin, isReload = ...
        BB:Log("PLAYER_ENTERING_WORLD login=%s reload=%s", tostring(isLogin), tostring(isReload))
        if isLogin or isReload then
            -- Short delay so the line lands after the chat window finishes loading
            C_Timer.After(2, function()
                local version = BB.Version()
                local kb, hk, as = BB:MyToday()
                BB:Print("v%s loaded |cff808080- by %s for %s|r. Today: %d KBs, %d HKs, %d assists. Type |cffffd100/bboard|r to open the board.",
                    version, BB.AUTHOR, BB.GUILD, kb, hk, as)
            end)
        end
    elseif event == "CHAT_MSG_GUILD" or event == "CHAT_MSG_PARTY" or event == "CHAT_MSG_PARTY_LEADER"
        or event == "CHAT_MSG_RAID" or event == "CHAT_MSG_RAID_LEADER" then
        local text, _, _, _, _, _, _, _, _, _, _, guid = ...
        local chatType = (event == "CHAT_MSG_GUILD" and "GUILD")
            or ((event == "CHAT_MSG_RAID" or event == "CHAT_MSG_RAID_LEADER") and "RAID") or "PARTY"
        if not issecret(guid) and guid == UnitGUID("player") then BB:OnOwnChat(text, chatType) end
    elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
        local addon, func = ...
        if addon == ADDON then BB:Log("%s: %s", event, tostring(func)) end
    elseif event == "PLAYER_DEAD" then
        BB:OnPlayerDead()
    elseif event == "PLAYER_REGEN_ENABLED" then
        BB.combatEnded = GetTime()
        BB:OnCombatEnded()
    elseif event == "GUILD_ROSTER_UPDATE" then
        BB:ScanRoster()
    elseif event == "CHAT_MSG_ADDON" then
        BB.Comm:OnMessage(...)
    end
end

f:SetScript("OnEvent", function(self, event, ...)
    local ok, err = pcall(OnEvent, self, event, ...)
    if not ok then
        BB:Log("ERROR in %s: %s", event, tostring(err))
        if not BB.errorShown then
            BB.errorShown = true
            BB:Print("|cffff0000Error handling %s:|r %s", event, tostring(err))
        end
    end
end)

f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PARTY_KILL")
f:RegisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN")
f:RegisterEvent("GUILD_ROSTER_UPDATE")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("PLAYER_DEAD")
for _, e in ipairs({ "CHAT_MSG_GUILD", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID",
        "CHAT_MSG_RAID_LEADER", "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN" }) do
    f:RegisterEvent(e)
end
f:RegisterEvent("CHAT_MSG_ADDON")

-- Day rollover: refresh the board when the server date changes (and pick up
-- daylight-saving shifts in the server's offset)
local lastDay
C_Timer.NewTicker(60, function()
    if BB.db then BB.RefreshServerOffset() end
    if not BB.db then return end
    local d = BB.Today()
    if d ~= lastDay then
        lastDay = d
        BB:Prune()
        BB:Refresh()
    end
end)

-------------------------------------------------------------------------------
-- Slash commands
-------------------------------------------------------------------------------

local function Help()
    BB:Print("Commands:")
    print("  /bboard              - toggle the board")
    print("  /bboard post [n]     - post this week's top n (default 5) to guild chat")
    print("  /bboard sync         - ask guildmates for today's board")
    print("  /bboard share        - toggle sharing your kills with the guild")
    print("  /bboard chat         - toggle posting your kills in guild chat")
    print("  /bboard rate <sec>   - minimum seconds between guild announcements (0-600, default 30)")
    print("  /bboard voice ...    - achievement voice-over: on/off, pack, test, cry, cries, male/female, set, list, volume, speed, screen, sounds")
    print("  /bboard eye ...      - targeted warning: on/off, sound, move, lock, reset")
    print("  /bboard honor        - honor mode: Honor board, announce only kills that give honor")
    print("  /bboard roast ...    - repeat-kill roasts: on/off, list, add, remove, restore, test")
    print("  /bboard bounty <name> - put a bounty on an enemy player (or your target); list, remove <name>")
    print("  /bboard export       - copy the board as Discord-ready text")
    print("  /bboard killmsg      - edit your kill post lines (or: killmsg add <text>, list, test, mine)")
    print("  /bboard lines        - open the chat lines editor (kill posts, roasts, welcome)")
    print("  /bboard minimap      - show or hide the minimap button (reset puts it back in place)")
    print("  /bboard party        - toggle posting your kills in party/raid chat")
    print("  /bboard kbonly       - toggle announcing only killing blows (vs. also HKs and assists)")
    print("  /bboard testchat     - send a test message to guild chat")
    print("  /bboard debug        - show what kill events the game reports")
    print("  /bboard status       - check whether kills count in this zone")
    print("  /bboard log [n]      - show the last n diagnostic log lines (default 20)")
    print("  /bboard feed         - toggle printing guildmates' kills in chat")
    print("  /bboard purge        - list players from other guilds on your boards (purge confirm removes them)")
    print("  /bboard stats        - your kills, deaths and K/D (opens the stats panel)")
end

SLASH_BLOODBOARD1 = "/bboard"
SLASH_BLOODBOARD2 = "/bloodboard"
SlashCmdList.BLOODBOARD = function(input)
    local cmd, arg = (input or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
    local rawArg = (input or ""):match("^%s*%S*%s*(.-)%s*$") or ""   -- original capitals, for custom text
    local s = BB.db.settings
    if cmd == "" then
        Bloodboard_Toggle()
    elseif cmd == "post" then
        BB:PostToGuild(tonumber(arg))
    elseif cmd == "sync" then
        BB.Comm:RequestBoard(BB.Today(), true)
        BB:Print("Requested today's board from the guild.")
    elseif cmd == "minimap" then
        BB.Minimap:Command(arg)
    elseif cmd == "bounty" or cmd == "bounties" then
        BB.Hunt:Command(arg, rawArg)
    elseif cmd == "lines" then
        local pool, sub, rest = arg:match("^(%S*)%s*(%S*)%s*(.-)$")
        local rawRest = rawArg:match("^%S*%s*%S*%s*(.-)$") or ""
        if pool == "" then BB.LinesEditor:Show() else BB.Lines:Command(pool, sub, rest, rawRest) end
    elseif cmd == "killmsg" or cmd == "killpost" then
        local sub, rest = arg:match("^(%S*)%s*(.-)$")
        local rawRest = rawArg:match("^%S*%s*(.-)$") or ""
        if sub == "" then BB.LinesEditor:Show("kill") else BB.Lines:Command("kill", sub, rest, rawRest, "/bboard killmsg") end
    elseif cmd == "export" or cmd == "discord" then
        BB.Export:Show()
    elseif cmd == "share" then
        s.shareKills = not s.shareKills
        BB:Print("Sharing kills with guild: %s", s.shareKills and "|cff00ff00on|r" or "|cffff0000off|r")
    elseif cmd == "log" then
        local log, n = BB.db.debugLog, tonumber(arg) or 20
        BB:Print("Last %d log lines:", math.min(n, #log))
        for i = math.max(1, #log - n + 1), #log do print("  " .. log[i]) end
    elseif cmd == "status" then
        BB:Status()
    elseif cmd == "debug" then
        BB.debug = not BB.debug
        BB:Print("Debug output: %s", BB.debug and "|cff00ff00on|r" or "|cffff0000off|r")
    elseif cmd == "testchat" then
        if BB.ChatLocked() then
            BB:Print("Guild chat is locked right now (in combat or restricted). Try again out of combat.")
        elseif not IsInGuild() then
            BB:Print("You are not in a guild.")
        elseif BB.SendGuild("[Bloodboard] Test message.") then
            BB:Print("Sent a test message to guild chat.")
        end
    elseif cmd == "chat" then
        BB:SetGuildChat(not s.guildChat)
    elseif cmd == "feed" then
        s.showGuild = not s.showGuild
        BB:Print("Guild kill feed in chat: %s", s.showGuild and "|cff00ff00on|r" or "|cffff0000off|r")
    elseif cmd == "stats" then
        local kb, hk, as = BB:MyToday()
        local L = BB.db.lifetime
        local honorToday = (BB.db.honor or {})[BB.Today()] or 0
        BB:Print("Today: %d KBs, %d HKs, %d assists, %d honor, %d deaths. Lifetime: %d KBs, %d HKs, %d assists, %d honor, %d deaths.",
            kb, hk, as, honorToday, BB:DeathsToday(), L.kb, L.hk, L.as or 0, L.honor or 0, L.deaths or 0)
        BB.UI:ToggleStats()
    elseif cmd == "roast" then
        BB:RoastCommand(arg, rawArg)
    elseif cmd == "honor" then
        BB:SetHonorOnly(not s.honorOnly)
    elseif cmd == "eye" or cmd == "targeted" then
        BB.Targeted:Command(arg)
    elseif cmd == "voice" or cmd == "ach" then
        local sub2, rest = arg:match("^(%S*)%s*(.-)$")
        if sub2 == "" or sub2 == "on" or sub2 == "off" then
            if sub2 == "" then s.achVoice = not s.achVoice else s.achVoice = (sub2 == "on") end
            BB:Print("Achievement voice-over: %s", s.achVoice and "|cff00ff00on|r" or "|cffff0000off|r")
        elseif sub2 == "list" then
            BB.Ach:ListVoices()
        elseif sub2 == "test" then
            BB.Ach:Test(rest)
        elseif sub2 == "volume" and tonumber(rest) then
            s.voiceVolume = math.max(0, math.min(100, tonumber(rest)))
            BB:Print("Text-to-speech volume: %d", s.voiceVolume)
        elseif sub2 == "speed" and tonumber(rest) then
            s.voiceRate = math.max(-10, math.min(10, tonumber(rest)))
            BB:Print("Text-to-speech speed: %d", s.voiceRate)
        elseif sub2 == "cry" then
            s.achCry = not s.achCry
            BB:Print("Orc battle cry before callouts: %s", s.achCry and "|cff00ff00on|r" or "|cffff0000off|r")
        elseif sub2 == "cries" then
            BB.Ach:Audition()
        elseif sub2 == "male" or sub2 == "female" then
            s.cryVoice = sub2
            BB:Print("Orc battle cries: %s voice.", sub2)
            BB.Ach:Test()
        elseif sub2 == "set" then
            local callout, cry = rest:match("^(%S+)%s*(%S*)$")
            BB.Ach:SetCry(callout, cry or "")
        elseif sub2 == "screen" then
            s.achScreen = not s.achScreen
            BB:Print("On-screen achievement text: %s", s.achScreen and "|cff00ff00on|r" or "|cffff0000off|r")
        elseif sub2 == "pack" or sub2 == "packs" then
            BB.Voice:Command(rest)
        elseif sub2 == "sounds" then
            BB:Print("Voice pack: %s. Sound file names for a pack (.ogg or .mp3; restart WoW after adding):", BB.Voice:Describe())
            for _, e in ipairs(BB.Ach.ALL) do print("  " .. e.key .. "  -  " .. e.text) end
            print("  Make your own pack: see VOICEPACKS.md on the Bloodboard GitHub page.")
        elseif tonumber(sub2) then
            s.voiceID = tonumber(sub2)
            BB:Print("Text-to-speech voice set to %d.", s.voiceID)
            BB.Ach:Test()
        else
            BB:Print("/bboard voice [on|off|pack [id]|list|<number>|test [name|all]|cry|cries|male|female|set <callout> <cry>|volume 0-100|speed -10-10|screen|sounds]")
        end
        BB:Refresh()
    elseif cmd == "rate" then
        local n = tonumber(arg)
        if n then
            BB:SetGuildRate(n)
        else
            BB:Print("Guild announcement gap is %d seconds. Use /bboard rate <0-600>, e.g. /bboard rate 30.", s.guildRate or 30)
        end
    elseif cmd == "kbonly" then
        BB:SetKBOnly(not s.kbOnly)
    elseif cmd == "party" or cmd == "raid" or cmd == "group" then
        BB:SetGroupChat(not s.groupChat)
    elseif cmd == "purge" then
        BB.Guilds:PurgeCommand(arg)
    else
        Help()
    end
end
