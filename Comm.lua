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

function Comm:SendKill(day, kb, hk, as, victim, classFile, zone)
    Send(table.concat({ "K", BB.PROTO, day, kb, hk, clean(victim), clean(classFile), clean(zone), as or 0 }, SEP))
end

function Comm:SendHonor(day, hn, hkb)
    Send(table.concat({ "H", BB.PROTO, day, hn or 0, hkb or 0 }, SEP))
end

function Comm:SendTotals(day, kb, hk, as)
    Send(table.concat({ "T", BB.PROTO, day, kb, hk, as or 0 }, SEP))
end

function Comm:RequestBoard(day, force)
    local now = GetTime()
    if not force and lastRequest[day] and now - lastRequest[day] < 60 then return end
    lastRequest[day] = now
    Send(table.concat({ "Q", BB.PROTO, day }, SEP))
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

    local f = split(msg)
    local kind, proto, day = f[1], tonumber(f[2]), f[3]
    if not proto or proto > BB.PROTO + 5 or not day then return end

    local changed = false
    if kind == "K" then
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
            if name and BB:MergeHonor(day, name, hn, hkb) then changed = true end
        end
    elseif kind == "B" then
        lastBoardSeen[day] = GetTime()
        for entry in (f[4] or ""):gmatch("[^,]+") do
            local name, kb, hk, as = entry:match("^([^:]+):(%d+):(%d+):?(%d*)$")
            if name then
                if BB:Merge(day, name, kb, hk, as) then changed = true end
            end
        end
    end
    if changed then BB:Refresh() end
end

-- When someone asks for the board, one guildmate should answer, not all of them.
-- Everyone waits a random 2-10 seconds; if a board shows up meanwhile, they stay quiet.
function Comm:ScheduleReply(day)
    if pendingReply[day] or not BB.db.days[day] or not next(BB.db.days[day]) then return end
    local asked = GetTime()
    pendingReply[day] = C_Timer.NewTimer(2 + math.random() * 8, function()
        pendingReply[day] = nil
        if lastBoardSeen[day] and lastBoardSeen[day] >= asked then return end
        Comm:SendBoard(day)
    end)
end
