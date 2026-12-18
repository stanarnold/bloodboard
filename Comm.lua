-- Bloodboard guild sync
--
-- Message formats (fields separated by "^"), all sent on the GUILD channel:
--   K^proto^day^kb^hk^victim^class^zone^as   my killing blow + my totals for the day
--   T^proto^day^kb^hk^as                     my totals changed (HK credit or trivial assist)
--   Q^proto^day                           "please send me the board for this day"
--   B^proto^day^name:kb:hk:as,...           a slice of the board (one or more messages)
--   H^proto^day^hn^hkb                       my kill honor and honor killing blows for the day
--   BH^proto^day^name:hn:hkb,...             a slice of the Honor board
-- H and BH are separate kinds so older versions, which don't know them, ignore
-- them instead of misreading the B format.
--
-- Added in 2.0 (older versions ignore unknown kinds and extra trailing fields):
--   K, T, Q and H carry the sender's add-on version as an extra last field
--   L^proto^ALL^kb^hk^as^hn^hkb^best^version    my lifetime totals (all-time board)
--   Q^proto^ALL                                  "please send me the all-time board"
--   BL^proto^ALL^name:kb:hk:as:hn:hkb:best,...   a slice of the all-time board
--   BN^proto^day^victim^by^t^class               a bounty was placed
--   BC^proto^day^victim^killer^t                 a bounty was collected
--   BR^proto^day^victim^t                        a bounty was taken down
--   BQ^proto^day                                 "please send me the open bounties"
--   HI^proto^day^first                           I just logged in (first = 1: first login of the server day)
--   WC^proto^day^name                            I'm posting the welcome for yesterday's top killer
--
-- Every count is merged with "highest wins", so messages can arrive in any order,
-- twice, or from several people without double counting.

local _, ns = ...
local BB = ns.BB
local Comm = {}
BB.Comm = Comm

local SEP = "^"
local MAX_LEN = 250

local queue, ticker = {}, nil
local pendingReply = {}   -- day -> timer handle
local lastBoardSeen = {}  -- day -> GetTime() a B message was last heard
local lastRequest = {}    -- day -> GetTime() of my last Q

local function clean(s)
    s = tostring(s or "")
    return (s:gsub("[%^:,|]", ""))
end

function Comm:Init()
    C_ChatInfo.RegisterAddonMessagePrefix(BB.PREFIX)
end

-------------------------------------------------------------------------------
-- Throttled sender (1 message per second, retries when the client throttles)
-------------------------------------------------------------------------------

local recentSent = {}   -- msg -> GetTime(), to recognise my own messages echoed back

local function Pump()
    local now = GetTime()
    for m, t in pairs(recentSent) do if now - t > 120 then recentSent[m] = nil end end
    local msg = queue[1]
    if not msg then
        if ticker then ticker:Cancel(); ticker = nil end
        return
    end
    if not IsInGuild() then wipe(queue); return end
    local result = C_ChatInfo.SendAddonMessage(BB.PREFIX, msg, "GUILD")
    local R = Enum and Enum.SendAddonMessageResult
    if R and (result == R.AddonMessageThrottle or result == R.ChannelThrottle) then
        return -- keep it at the front, try again next tick
    end
    table.remove(queue, 1)
end

local function Send(msg)
    if not IsInGuild() then return end
    if #msg > MAX_LEN then msg = msg:sub(1, MAX_LEN) end
    recentSent[msg] = GetTime()
    queue[#queue + 1] = msg
    if not ticker then
        Pump()
        if #queue > 0 then ticker = C_Timer.NewTicker(1, Pump) end
    end
end

-------------------------------------------------------------------------------
-- Outgoing
-------------------------------------------------------------------------------

local function V() return clean(BB.Version()) end

-- Lifetime totals go out at most every 30 seconds, after kills settle
local lifetimeTimer
local function ScheduleLifetime()
    if lifetimeTimer then return end
    lifetimeTimer = C_Timer.NewTimer(30, function() lifetimeTimer = nil; Comm:SendLifetime() end)
end

function Comm:SendKill(day, kb, hk, as, victim, classFile, zone)
    Send(table.concat({ "K", BB.PROTO, day, kb, hk, clean(victim), clean(classFile), clean(zone), as or 0, V() }, SEP))
    ScheduleLifetime()
end

function Comm:SendHonor(day, hn, hkb)
    Send(table.concat({ "H", BB.PROTO, day, hn or 0, hkb or 0, V() }, SEP))
    ScheduleLifetime()
end

function Comm:SendTotals(day, kb, hk, as)
    Send(table.concat({ "T", BB.PROTO, day, kb, hk, as or 0, V() }, SEP))
    ScheduleLifetime()
end

function Comm:RequestBoard(day, force)
    local now = GetTime()
    if not force and lastRequest[day] and now - lastRequest[day] < 60 then return end
    lastRequest[day] = now
    Send(table.concat({ "Q", BB.PROTO, day, V() }, SEP))
end

-- My lifetime totals for the all-time board
function Comm:SendLifetime()
    local e = BB.Boards:AllTimeMap()[BB.Me()] or {}
    Send(table.concat({ "L", BB.PROTO, "ALL", e.kb or 0, e.hk or 0, e.as or 0, e.hn or 0, e.hkb or 0,
        e.best or 0, V() }, SEP))
end

-- Bounties
function Comm:SendBounty(victim, by, t, classFile)
    Send(table.concat({ "BN", BB.PROTO, BB.Today(), clean(victim), clean(by), t or 0, clean(classFile) }, SEP))
end
function Comm:SendBountyClaim(victim, killer, t)
    Send(table.concat({ "BC", BB.PROTO, BB.Today(), clean(victim), clean(killer), t or 0 }, SEP))
end
function Comm:SendBountyRemoved(victim, t)
    Send(table.concat({ "BR", BB.PROTO, BB.Today(), clean(victim), t or 0 }, SEP))
end
function Comm:SendHello(first)
    Send(table.concat({ "HI", BB.PROTO, BB.Today(), first and 1 or 0, V() }, SEP))
end
function Comm:SendWelcomeClaim(day, name)
    Send(table.concat({ "WC", BB.PROTO, day, clean(name) }, SEP))
end
function Comm:RequestBounties()
    Send(table.concat({ "BQ", BB.PROTO, BB.Today() }, SEP))
end

local function SendSlices(kind, day, items)
    local header = table.concat({ kind, BB.PROTO, day }, SEP) .. SEP
    local parts, len = {}, #header
    for _, item in ipairs(items) do
        if len + #item + 1 > MAX_LEN and #parts > 0 then
            Send(header .. table.concat(parts, ","))
            wipe(parts); len = #header
        end
        parts[#parts + 1] = item
        len = len + #item + 1
    end
    if #parts > 0 then Send(header .. table.concat(parts, ",")) end
end

function Comm:SendBoard(day)
    if day == "ALL" then
        local items = {}
        for name, e in pairs(BB.Boards:AllTimeMap()) do
            items[#items + 1] = string.format("%s:%d:%d:%d:%d:%d:%d", clean(name), e.kb or 0, e.hk or 0, e.as or 0,
                e.hn or 0, e.hkb or 0, e.best or 0)
        end
        SendSlices("BL", day, items)
        return
    end
    local board = BB.db.days[day]
    if not board then return end
    local all, honor = {}, {}
    for name, e in pairs(board) do
        all[#all + 1] = string.format("%s:%d:%d:%d", clean(name), e.kb or 0, e.hk or 0, e.as or 0)
        if (e.hn or 0) > 0 or (e.hkb or 0) > 0 then
            honor[#honor + 1] = string.format("%s:%d:%d", clean(name), e.hn or 0, e.hkb or 0)
        end
    end
    SendSlices("B", day, all)
    SendSlices("BH", day, honor)
end

-------------------------------------------------------------------------------
-- Incoming
-------------------------------------------------------------------------------

local function split(msg)
    local t = {}
    for field in (msg .. SEP):gmatch("(.-)%^") do t[#t + 1] = field end
    return t
end

function Comm:OnMessage(prefix, msg, channel, sender)
    if prefix ~= BB.PREFIX or channel ~= "GUILD" then return end
    if BB.IsSecret(msg) or BB.IsSecret(sender) then return end
    -- My own messages come back from the server, sometimes with my name written
    -- differently (Forever names have a first and last name). A message is mine
    -- only if the sender is a spelling of MY name; identical text from someone
    -- else (every client sends the same board request) is theirs, not mine.
    if BB:IsMyName(sender) then
        local n = BB.Norm(sender)
        if n and n:find(" ") then BB:SetFullName(n) end
        return
    end
    sender = BB.Norm(sender)
    if not sender then return end
    -- who else runs Bloodboard, and when we last heard from the guild (status strip)
    Comm.peers = Comm.peers or {}
    Comm.peers[sender] = GetTime()
    Comm.lastRecv = GetServerTime()
    if BB.Guilds then BB.Guilds:NoteSender(sender) end   -- sent on the guild channel: one of ours

    local f = split(msg)
    local kind, proto, day = f[1], tonumber(f[2]), f[3]
    if not proto or proto > BB.PROTO + 5 or not day then return end

    -- Version check: 2.0+ clients add their version to K, T, Q and H messages
    local vField = (kind == "K" and f[10]) or (kind == "T" and f[7]) or (kind == "Q" and f[4]) or (kind == "H" and f[6]) or (kind == "L" and f[10]) or (kind == "HI" and f[5])
    if kind == "K" or kind == "T" or kind == "Q" or kind == "H" or kind == "L" or kind == "HI" then
        self:NoteVersion(sender, vField ~= "" and vField or nil)
    end

    local changed = false
    if kind == "L" then
        changed = BB.Boards:MergeAllTime(sender, f[4], f[5], f[6], f[7], f[8], f[9])
    elseif kind == "BL" then
        lastBoardSeen.ALL = GetTime()
        for entry in (f[4] or ""):gmatch("[^,]+") do
            local name, kb, hk, as, hn, hkb, best = entry:match("^([^:]+):(%d+):(%d+):(%d+):(%d+):(%d+):(%d+)$")
            if name and BB.Norm(name) == BB.Me() then
                -- my own row, as the guild knows it from another computer I play on.
                -- Only an exact match: a loose one once mixed up guildmates with me.
                local ok, res = pcall(BB.Boards.CatchUpMine, BB.Boards, kb, hk, as, hn, hkb, best)
                if ok then changed = res or changed else BB:Log("ERROR in all-time catch-up: %s", tostring(res)) end
            elseif name and not BB:IsMyName(name) and BB.Guilds:Accepts(name)
                and BB.Boards:MergeAllTime(name, kb, hk, as, hn, hkb, best) then
                changed = true
            end
        end
    elseif kind == "HI" or kind == "WC" then
        if BB.Welcome then
            local ok, err = pcall(BB.Welcome.OnMessage, BB.Welcome, kind, f, sender)
            if not ok then BB:Log("ERROR in welcome sync: %s", tostring(err)) end
        end
    elseif kind == "BN" or kind == "BC" or kind == "BR" or kind == "BQ" then
        if BB.Hunt then
            local ok, res = pcall(BB.Hunt.OnMessage, BB.Hunt, kind, f, sender)
            if ok then changed = res and true or false else BB:Log("ERROR in bounty sync: %s", tostring(res)) end
        end
    elseif kind == "K" then
        changed = BB:Merge(day, sender, f[4], f[5], f[9])
        local victim, classFile, zone = f[6], f[7] ~= "" and f[7] or nil, f[8]
        BB:AddFeed(sender, victim, classFile, zone)
        if BB.db.settings.showGuild and day == BB.Today() then
            BB:Print("%s killed %s in %s (%s today)",
                BB.Colorize(sender, BB:ClassOf(sender)), BB.Colorize(victim, classFile),
                zone or "?", f[4] or "?")
        end
        changed = true
    elseif kind == "T" then
        changed = BB:Merge(day, sender, f[4], f[5], f[6])
    elseif kind == "Q" then
        self:ScheduleReply(day)
    elseif kind == "H" then
        changed = BB:MergeHonor(day, sender, f[4], f[5])
    elseif kind == "BH" then
        for entry in (f[4] or ""):gmatch("[^,]+") do
            local name, hn, hkb = entry:match("^([^:]+):(%d+):(%d+)$")
            if name and BB.Guilds:Accepts(name) and BB:MergeHonor(day, name, hn, hkb) then changed = true end
        end
    elseif kind == "B" then
        lastBoardSeen[day] = GetTime()
        for entry in (f[4] or ""):gmatch("[^,]+") do
            local name, kb, hk, as = entry:match("^([^:]+):(%d+):(%d+):?(%d*)$")
            -- players from other guilds, carried in by an older Bloodboard, stay out
            if name and BB.Guilds:Accepts(name) then
                if BB:Merge(day, name, kb, hk, as) then changed = true end
            end
        end
    end
    if changed then BB:Refresh() end
end

-- When someone asks for the board, one guildmate should answer, not all of them.
-- Everyone waits a random 2-10 seconds; if a board shows up meanwhile, they stay quiet.
function Comm:ScheduleReply(day)
    if pendingReply[day] then return end
    if day == "ALL" then
        if not next(BB.db.alltime or {}) then return end
    elseif not BB.db.days[day] or not next(BB.db.days[day]) then return end
    local asked = GetTime()
    pendingReply[day] = C_Timer.NewTimer(2 + math.random() * 8, function()
        pendingReply[day] = nil
        if lastBoardSeen[day] and lastBoardSeen[day] >= asked then return end
        Comm:SendBoard(day)
    end)
end

-------------------------------------------------------------------------------
-- Versions: tell me once when a guildmate runs a newer Bloodboard, and list
-- guildmates still on a version from before 2.0 (they send no version)
-------------------------------------------------------------------------------

Comm.versions = {}       -- name -> version string, or false for "older than 2.0"
local oldWarned = {}

function Comm:NoteVersion(sender, v)
    if v then
        self.versions[sender] = v
        local theirs, mine = BB.VersionNumber(v), BB.VersionNumber(BB.Version())
        BB.db.updateNotified = BB.db.updateNotified or {}
        if theirs and mine and theirs > mine and not BB.db.updateNotified[v] then
            BB.db.updateNotified[v] = true
            BB:Print("|cffffd100Bloodboard %s is out|r (you have %s). Update it from CurseForge to keep the board in sync.",
                v, BB.Version())
        end
    elseif self.versions[sender] == nil then
        self.versions[sender] = false
        if not oldWarned[sender] then
            oldWarned[sender] = true
            BB:Print("%s is running an older Bloodboard (before 2.0). Ask them to update so their kills land on the right day.",
                BB.Colorize(sender, BB:ClassOf(sender)))
        end
    end
end
