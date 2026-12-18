-- Bloodboard keeps each guild's boards apart.
--
-- BloodboardDB is saved per account, so before 2.3 a character in one guild
-- carried every other guild's boards around and shared them with its own guild
-- on request. Now the guild data (the fields in FIELDS) lives in
-- BloodboardDB.guilds["Guild-Realm"], and BB.db is a thin proxy: those fields
-- read and write the current guild's store, everything else (settings, my own
-- kill log, lifetime totals, streaks, rivals...) the account-wide table as before.
--
-- Upgrading: the old boards belong to the guild of the first character that logs
-- in with a guild. Until the game says which guild that is (a few seconds after
-- login), the old data stays where it was and is used as is.
--
-- Clean-up: entries from other guilds that already spread into this guild's
-- boards are dropped. A name is kept if it has ever been on this guild's roster
-- or sent this guild Bloodboard sync. Pruning only runs once the roster is
-- trustworthy: complete (offline members listed), with me on it, and written
-- the same way sync writes names (some roster name has also sent us sync).

local _, ns = ...
local BB = ns.BB
local G = {}
BB.Guilds = G

local issecret = BB.IsSecret

local FIELDS = {
    days = true, archive = true, archiveSeeded = true, alltime = true, allTimeFloor = true,
    feed = true, bounties = true, bountyGone = true, bountyClaims = true,
    leadDay = true, recapShown = true, weekRecapShown = true,
    members = true, senders = true,
}
-- Fields cleaned of players from other guilds (keyed by player name)
local NAME_KEYED = { "archive", "alltime", "allTimeFloor" }
local NO_SEED = "(per-guild store)"   -- marks a new store so the all-time seed from lifetime totals skips it

local raw          -- BloodboardDB
local store        -- the current guild's data
local storeKey     -- its key, "" with no guild, nil until the game says
local temporary    -- store is memory-only, made before the guild was known
local trusted      -- this session's roster passed the checks above
local lastPrune    -- GetTime() of the last prune this session
local whyNot       -- why the last roster wasn't trusted, for /bboard purge
local waiting = {} -- functions to run once the guild is known
local loginTime

local function Realm()
    local r = GetNormalizedRealmName and GetNormalizedRealmName()
    if type(r) == "string" and r ~= "" and not issecret(r) then return r end
    return ((GetRealmName and GetRealmName()) or ""):gsub("[%s%-]", "")
end

local function CharKey()
    return (UnitName("player") or "?") .. "-" .. Realm()
end

local function Fresh()
    return { archiveSeeded = { [NO_SEED] = true } }
end

local function Fill(s)
    s.days = s.days or {}
    s.feed = s.feed or {}
    s.archive = s.archive or {}
    s.alltime = s.alltime or {}
    s.archiveSeeded = s.archiveSeeded or {}
    s.members = s.members or {}
    s.senders = s.senders or {}
end

local function HasLegacy(t)
    for k in pairs(FIELDS) do
        if t[k] ~= nil and k ~= "members" and k ~= "senders" then return true end
    end
    return false
end

-- Kills and sync that arrived before the guild was known go into the guild's store.
local function MergeInto(from, to)
    for day, board in pairs(from.days or {}) do
        local b = to.days[day] or {}
        to.days[day] = b
        for name, e in pairs(board) do
            local t = b[name] or {}
            for k, v in pairs(e) do
                if type(v) == "number" then t[k] = math.max(t[k] or 0, v) else t[k] = t[k] or v end
            end
            b[name] = t
        end
    end
    for name, e in pairs(from.alltime or {}) do
        local t = to.alltime[name] or {}
        for k, v in pairs(e) do
            if type(v) == "number" then t[k] = math.max(t[k] or 0, v) else t[k] = t[k] or v end
        end
        to.alltime[name] = t
    end
    for i = #(from.feed or {}), 1, -1 do table.insert(to.feed, 1, from.feed[i]) end
    while #to.feed > (BB.MAX_FEED or 200) do table.remove(to.feed) end
end

local mt = {
    __index = function(_, k)
        if FIELDS[k] then return store[k] end
        return raw[k]
    end,
    __newindex = function(_, k, v)
        if FIELDS[k] then store[k] = v else raw[k] = v end
    end,
}

-- Called from BB:InitDB with BloodboardDB; returns what BB.db should be.
function G:Attach(db)
    raw = db
    raw.guilds = raw.guilds or {}
    raw.charGuild = raw.charGuild or {}
    local key = raw.charGuild[CharKey()]
    if key ~= nil and raw.guilds[key] then
        store = raw.guilds[key]          -- this character's guild last time; checked again at login
    elseif HasLegacy(raw) then
        store = raw                      -- pre-2.3 data, until the guild is known
    else
        store = Fresh()                  -- held in memory until the guild is known
        temporary = true
    end
    Fill(store)
    return setmetatable({}, mt)
end

function G:Key() return storeKey end
function G:Known() return storeKey ~= nil end

-- Run fn now if the guild is known, or once it is.
function G:WhenKnown(fn)
    if storeKey ~= nil then fn() else waiting[#waiting + 1] = fn end
end

local function Use(key)
    if storeKey == key then return false end
    local target = raw.guilds[key]
    if not target then
        if store == raw and key ~= "" then
            -- Upgrade: the old boards go to this guild
            target = {}
            for k in pairs(FIELDS) do target[k] = raw[k]; raw[k] = nil end
            BB:Log("Moved the existing boards to guild %s", key)
        else
            target = Fresh()
        end
        raw.guilds[key] = target
    end
    Fill(target)
    -- A memory-only store from before the guild was known: keep what it gathered
    if temporary then MergeInto(store, target); temporary = false end
    local previous = storeKey
    store, storeKey = target, key
    trusted = false
    raw.charGuild[CharKey()] = key
    BB:Log("Guild store: %s", key == "" and "(no guild)" or key)
    if previous == nil then
        local list = waiting
        waiting = {}
        for _, fn in ipairs(list) do pcall(fn) end
    end
    return true, previous
end

-- Work out the current guild. Unguilded counts only from 10 seconds after
-- login: right at login the game can report no guild before it has loaded it.
function G:Check()
    local key
    if IsInGuild() then
        local name, _, _, realm = GetGuildInfo("player")
        if type(name) ~= "string" or name == "" or issecret(name) then return end   -- not loaded yet
        if type(realm) ~= "string" or realm == "" or issecret(realm) then realm = Realm() end
        key = name .. "-" .. realm
    else
        if not loginTime or GetTime() - loginTime < 10 then return end
        key = ""
    end
    local changed, previous = Use(key)
    if changed then
        BB:Refresh()
        -- Joined or left a guild while playing: fetch the new guild's boards
        if previous ~= nil and key ~= "" and BB.Comm then
            C_Timer.After(3, function()
                BB:SafeSync(BB.Comm.RequestBoard, BB.Today())
                BB:SafeSync(BB.Comm.RequestBoard, "ALL")
            end)
        end
    end
end

-------------------------------------------------------------------------------
-- Members, and dropping players from other guilds
-------------------------------------------------------------------------------

local function Member(name)
    return name and (store.members[name] or BB:IsMyName(name))
end

-- Someone sent Bloodboard sync on the guild channel: a guildmate.
function G:NoteSender(name)
    if not name or not storeKey or storeKey == "" then return end
    store.members[name] = true
    store.senders[name] = true
end

-- Sync about a third player (board slices): take it unless the roster says
-- they aren't one of ours.
function G:Accepts(name)
    if not trusted then return true end
    return Member(BB.Norm(name) or name) and true or false
end

-- names: everyone the roster lists, normalized. online: how many are online.
function G:OnRoster(names, online)
    if not storeKey or storeKey == "" then return end
    local meListed, sameSpelling = false, false
    for _, n in ipairs(names) do
        store.members[n] = true
        if BB:IsMyName(n) then meListed = true
        elseif store.senders[n] then sameSpelling = true end
    end
    -- Only a roster that lists offline members too, includes me, and spells
    -- names the way sync does is good enough to drop anyone.
    if not meListed then
        whyNot = "you aren't on the guild roster the game gave Bloodboard"
    elseif #names <= (online or 0) then
        whyNot = "the roster lists only online members. Tick \"Show Offline Members\" in the guild window, then try again"
    elseif not sameSpelling then
        whyNot = "no guildmate on the roster has synced with you yet. Someone else in the guild needs Bloodboard 2.3 or later and to be online"
    else
        whyNot = nil
    end
    if whyNot then return end
    trusted = true
    if not lastPrune or GetTime() - lastPrune > 300 then
        lastPrune = GetTime()
        self:Prune()
    end
end

-- Everyone on this guild's boards who isn't a member. With apply, remove them.
-- Returns a sorted list of { name = , days = , total = , feed = } and the count.
local function Outsiders(apply)
    local found, list = {}, {}
    local function out(name) return type(name) == "string" and not Member(name) end
    local function note(name, what)
        local e = found[name]
        if not e then e = { name = name, days = 0, total = false, feed = 0 }; found[name] = e; list[#list + 1] = e end
        if what == "day" then e.days = e.days + 1
        elseif what == "feed" then e.feed = e.feed + 1
        else e.total = true end
    end
    for _, board in pairs(store.days) do
        for name in pairs(board) do
            if out(name) then note(name, "day"); if apply then board[name] = nil end end
        end
    end
    for _, field in ipairs(NAME_KEYED) do
        for name in pairs(store[field] or {}) do
            if out(name) then note(name, "total"); if apply then store[field][name] = nil end end
        end
    end
    for i = #store.feed, 1, -1 do
        local k = store.feed[i].killer
        if out(k) then note(k, "feed"); if apply then table.remove(store.feed, i) end end
    end
    table.sort(list, function(a, b) return a.name < b.name end)
    return list, #list
end

function G:Prune()
    if not trusted then return 0 end
    local list, n = Outsiders(true)
    for _, e in ipairs(list) do BB:Log("Dropped %s from the boards: not in this guild", e.name) end
    if n > 0 then
        BB:Print("Removed %d player%s from other guilds from your boards.", n, n == 1 and "" or "s")
        BB:Refresh()
    end
    return n
end

-- /bboard purge [confirm]: show who isn't in the guild, or remove them now.
function G:PurgeCommand(arg)
    if not storeKey then
        BB:Print("Still loading your guild. Try again in a few seconds.")
        return
    end
    if storeKey == "" then
        BB:Print("You're not in a guild, so there's nothing to purge.")
        return
    end
    if not trusted then
        -- Ask for a fresh roster so the next try has one
        if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() end
        BB:Print("Can't purge yet: %s.", whyNot or "the guild roster hasn't loaded")
        BB:Print("This check stops Bloodboard from removing real guildmates.")
        return
    end
    if arg == "confirm" then
        lastPrune = GetTime()
        if self:Prune() == 0 then BB:Print("Nothing to remove: everyone on your boards is in the guild.") end
        return
    end
    local list, n = Outsiders(false)
    if n == 0 then
        BB:Print("Nothing to remove: everyone on your boards is in the guild.")
        return
    end
    BB:Print("%d player%s on your boards %s not in the guild:", n, n == 1 and "" or "s", n == 1 and "is" or "are")
    local SHOW = 25
    for i = 1, math.min(n, SHOW) do
        local e = list[i]
        local parts = {}
        if e.days > 0 then parts[#parts + 1] = e.days .. (e.days == 1 and " day" or " days") end
        if e.total then parts[#parts + 1] = "all-time" end
        if e.feed > 0 then parts[#parts + 1] = e.feed .. (e.feed == 1 and " feed line" or " feed lines") end
        print(("  %s (%s)"):format(e.name, table.concat(parts, ", ")))
    end
    if n > SHOW then print(("  ...and %d more"):format(n - SHOW)) end
    BB:Print("Type /bboard purge confirm to remove them. Your own stats aren't touched.")
end

-------------------------------------------------------------------------------
-- Events
-------------------------------------------------------------------------------

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_GUILD_UPDATE")
f:RegisterEvent("GUILD_ROSTER_UPDATE")
f:SetScript("OnEvent", function(_, event)
    if not raw then return end
    if event == "PLAYER_LOGIN" then
        loginTime = GetTime()
        C_Timer.After(11, function() pcall(G.Check, G) end)   -- settles "no guild"
    end
    local ok, err = pcall(G.Check, G)
    if not ok then BB:Log("ERROR in guild check: %s", tostring(err)) end
end)
