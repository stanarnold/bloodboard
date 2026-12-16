-- Week and all-time boards.
--
-- Week: the daily boards since the last weekly server reset (Tuesday on US
-- realms; the game says which day), added up.
-- All time: for each player, the days already folded into db.archive (when old
-- days are pruned) plus the days still kept. Guildmates also send their own
-- totals (L messages), and the higher figure wins, so the board fills in days
-- you weren't online for.

local _, ns = ...
local BB = ns.BB
local Boards = {}
BB.Boards = Boards

local FIELDS = { "kb", "hk", "as", "hn", "hkb" }

local DAY_NAMES = { [0] = "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
local resetWeekday

-- Server weekday of the weekly reset (0 = Sunday ... 6 = Saturday). Asks the
-- game once; Tuesday if it can't tell.
function Boards:ResetWeekday()
    if resetWeekday then return resetWeekday end
    local wd = 2
    local fn = C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset
    if fn then
        local ok, secs = pcall(fn)
        if ok and type(secs) == "number" and not BB.IsSecret(secs) and secs > 0 and secs <= 7 * 86400 then
            wd = BB.Weekday(secs / 86400)
            resetWeekday = wd
        end
    end
    return wd
end

function Boards:ResetDayName() return DAY_NAMES[self:ResetWeekday()] end

-- Server days of a board week, reset day first: n = 0 this week, -1 last week, ...
-- Days still in the future are left out. Also returns the first and last day.
function Boards:WeekDays(n)
    local back = (BB.Weekday() - self:ResetWeekday() + 7) % 7      -- days since the reset day
    local start = -back + 7 * (n or 0)
    local days = {}
    for i = 0, 6 do
        if start + i <= 0 then days[#days + 1] = BB.Today(start + i) end
    end
    return days, BB.Today(start), BB.Today(start + 6)
end

local function Add(map, name, e)
    local m = map[name]
    if not m then m = { kb = 0, hk = 0, as = 0, hn = 0, hkb = 0 }; map[name] = m end
    for _, k in ipairs(FIELDS) do m[k] = m[k] + (tonumber(e[k]) or 0) end
end

function Boards:WeekMap(n)
    local map = {}
    for _, day in ipairs((self:WeekDays(n))) do
        for name, e in pairs(BB.db.days[day] or {}) do Add(map, name, e) end
    end
    return map
end

-- A guildmate's own lifetime totals, highest wins
function Boards:MergeAllTime(name, kb, hk, as, hn, hkb, best)
    if not name or name == "" then return false end
    BB.db.alltime = BB.db.alltime or {}
    local vals = { kb = tonumber(kb) or 0, hk = tonumber(hk) or 0, as = tonumber(as) or 0,
                   hn = tonumber(hn) or 0, hkb = tonumber(hkb) or 0, best = tonumber(best) or 0 }
    local e = BB.db.alltime[name]
    if not e then
        if vals.kb == 0 and vals.hk == 0 and vals.as == 0 and vals.hn == 0 then return false end
        e = {}
        BB.db.alltime[name] = e
    end
    local changed = false
    for k, v in pairs(vals) do
        if v > (e[k] or 0) then e[k] = v; changed = true end
    end
    return changed
end

-- First 2.0 login on a character that has kills on the kept boards: carry its
-- older lifetime totals (from before the all-time board existed) into the archive
function Boards:SeedArchive()
    local db, me = BB.db, BB.Me()
    db.archive = db.archive or {}
    db.archiveSeeded = db.archiveSeeded or {}
    if db.archiveSeeded[me] or next(db.archiveSeeded) then return end   -- one character per account
    local sum = { kb = 0, hk = 0, as = 0, hn = 0, hkb = 0 }
    for _, board in pairs(db.days) do
        local e = board[me]
        if e then for k in pairs(sum) do sum[k] = sum[k] + (e[k] or 0) end end
    end
    if sum.kb == 0 then return end   -- not this character's kills; try the next one that logs in
    local L = db.lifetime
    local life = { kb = L.kb or 0, hk = L.hk or 0, as = L.as or 0, hn = L.honor or 0, hkb = L.hkb or 0 }
    local a = db.archive[me] or {}
    for k, v in pairs(life) do
        local extra = v - sum[k] - (a[k] or 0)
        if extra > 0 then a[k] = (a[k] or 0) + extra end
    end
    db.archive[me] = a
    db.archiveSeeded[me] = true
    BB:Log("All-time board seeded for %s from lifetime totals", me)
end

function Boards:AllTimeMap()
    local map = {}
    for name, e in pairs(BB.db.archive or {}) do Add(map, name, e) end
    for _, board in pairs(BB.db.days) do
        for name, e in pairs(board) do Add(map, name, e) end
    end
    local me = BB.Me()
    for name, e in pairs(BB.db.alltime or {}) do
        if name ~= me then
            local m = map[name] or { kb = 0, hk = 0, as = 0, hn = 0, hkb = 0 }
            for _, k in ipairs(FIELDS) do m[k] = math.max(m[k], e[k] or 0) end
            m.best = e.best
            map[name] = m
        end
    end
    local floor = BB.db.allTimeFloor and BB.db.allTimeFloor[me]
    if floor then
        local m = map[me] or { kb = 0, hk = 0, as = 0, hn = 0, hkb = 0 }
        for _, k in ipairs(FIELDS) do m[k] = math.max(m[k], floor[k] or 0) end
        map[me] = m
    end
    if map[me] then map[me].best = BB.db.bestStreak or 0 end
    return map
end

-- Playing one character on more than one computer: each computer only adds up
-- the kills it saw, but the guild remembers the all-time totals I sent from the
-- other one. When the all-time board comes back with my row ahead of what this
-- computer has, keep the guild's figure as a floor for my all-time row.
-- New kills here raise the floor (RaiseMyFloor); my day boards catching up from
-- the guild don't, so a kill is never counted twice.
-- Returns true if anything changed.
function Boards:CatchUpMine(kb, hk, as, hn, hkb, best)
    local db, me = BB.db, BB.Me()
    if not me then return false end
    local vals = { kb = tonumber(kb) or 0, hk = tonumber(hk) or 0, as = tonumber(as) or 0,
                   hn = tonumber(hn) or 0, hkb = tonumber(hkb) or 0 }
    local cur = self:AllTimeMap()[me] or {}
    db.allTimeFloor = db.allTimeFloor or {}
    local floor = db.allTimeFloor[me] or {}
    local changed = false
    for _, k in ipairs(FIELDS) do
        if vals[k] > (cur[k] or 0) then floor[k] = vals[k]; changed = true end
    end
    if changed then
        db.allTimeFloor[me] = floor
        BB:Log("All-time totals caught up from the guild: %d KBs (this computer had %d)", vals.kb, cur.kb or 0)
        if vals.kb > (cur.kb or 0) then
            BB:Print("Caught up your all-time totals from the guild: %d killing blows (this computer had %d).",
                vals.kb, cur.kb or 0)
        end
    end
    best = tonumber(best) or 0
    if best > (db.bestStreak or 0) then db.bestStreak = best; changed = true end
    return changed
end

-- A kill or honor counted on this computer also raises the caught-up floor,
-- so it shows on top of the totals from my other computer.
function Boards:RaiseMyFloor(field, delta)
    local floors = BB.db.allTimeFloor
    local floor = floors and floors[BB.Me()]
    if not floor or not floor[field] or not delta or delta == 0 then return end
    floor[field] = math.max(0, floor[field] + delta)
end

-- "Dec 7" from "2026-12-07"
function Boards.Short(day)
    local y, m, d = tostring(day):match("^(%d+)-(%d+)-(%d+)$")
    if not y then return day end
    local s = date("%b %d", time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })):gsub(" 0", " ")
    return s
end

-- The ranked list and a title for a board view.
-- range: "day" | "week" | "all"; offset: days or weeks back (0 = now); honor: Honor board
function Boards:View(range, offset, honor)
    if range == "week" then
        local map = self:WeekMap(offset)
        local _, first, last = self:WeekDays(offset)
        local title = offset == 0 and "This week" or offset == -1 and "Last week" or ("Week of " .. Boards.Short(first))
        local sub = Boards.Short(first) .. " \226\128\147 " .. Boards.Short(last)
        if offset == 0 then sub = sub .. " \194\183 resets " .. self:ResetDayName() end
        return honor and BB:RankedHonor(nil, map) or BB:RankMap(map), title, sub, map
    elseif range == "all" then
        local map = self:AllTimeMap()
        return honor and BB:RankedHonor(nil, map) or BB:RankMap(map), "All time", "everything Bloodboard has seen", map
    end
    local day = BB.Today(offset)
    local map = BB.db.days[day] or {}
    return honor and BB:RankedHonor(day) or BB:Ranked(day), nil, day, map
end

-- Zone with the most guild kills in the feed for a day (or nil)
function Boards:HotZone(day)
    local counts, best, bestN = {}, nil, 0
    for _, e in ipairs(BB.db.feed) do
        if BB.DayOf(e.t) == day and e.zone and e.zone ~= "" then
            counts[e.zone] = (counts[e.zone] or 0) + 1
            if counts[e.zone] > bestN then best, bestN = e.zone, counts[e.zone] end
        end
    end
    return best, bestN
end
