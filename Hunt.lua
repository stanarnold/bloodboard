-- Bounties, nemesis alerts and head-to-head tooltips.
--
-- Bounties: anyone can mark an enemy player. The mark syncs to the guild, the
-- target gets a marker over their nameplate and an alert when they're nearby,
-- and the first guildmate to land the killing blow collects it.
-- Nemesis: the enemy who has killed you most (at least 3 times). You get an
-- alert when they're nearby and a callout when you kill them.
-- Tooltips: hovering an enemy player shows your record against them.

local _, ns = ...
local BB = ns.BB
local Hunt = {}
BB.Hunt = Hunt

local issecret = BB.IsSecret
local function safe(v) if issecret(v) then return nil end return v end

local EXPIRE      = 7 * 86400   -- open bounties lapse after a week
local ALERT_GAP   = 300         -- seconds before the same target alerts again
local MAX_CLAIMS  = 20
local ICON        = "Interface\\AddOns\\Bloodboard\\Media\\icon"
local SKULL       = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8"
local WARN_SOUND  = (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959

local alerted = {}     -- name -> GetTime() of the last nearby alert
local marks = {}       -- nameplate frame -> marker texture

-------------------------------------------------------------------------------
-- Helpers
-------------------------------------------------------------------------------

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
    if not UnitExists(unit) then return false end
    return safe(UnitIsPlayer(unit)) and safe(UnitCanAttack("player", unit)) and true or false
end

local function DB()
    BB.db.bounties = BB.db.bounties or {}
    BB.db.bountyGone = BB.db.bountyGone or {}     -- victim -> time of the last claim/removal
    BB.db.bountyClaims = BB.db.bountyClaims or {}
    return BB.db.bounties
end

local function Prune()
    local b, now = DB(), GetServerTime()
    for victim, e in pairs(b) do
        if now - (e.t or 0) > EXPIRE then b[victim] = nil end
    end
end

-- "ma luchona" -> "Ma Luchona", or the spelling we already know for that name
local function ProperName(raw)
    raw = (raw or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if raw == "" then return nil end
    local lower = raw:lower()
    for _, list in ipairs({ BB.db.rivals or {}, DB() }) do
        for name in pairs(list) do if name:lower() == lower then return name end end
    end
    return (lower:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end

local function Ago(t)
    local d = GetServerTime() - (t or 0)
    if d < 3600 then return math.max(1, math.floor(d / 60)) .. " min ago" end
    if d < 86400 then return math.floor(d / 3600) .. " h ago" end
    return math.floor(d / 86400) .. " d ago"
end
Hunt.Ago = Ago

local function Alert(text)
    if BB.db.settings.huntAlerts == false then return end
    if RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, text, { r = 1, g = 0.82, b = 0 })
    else
        UIErrorsFrame:AddMessage(text, 1, 0.82, 0)
    end
    pcall(PlaySound, WARN_SOUND, "Master")
end

-------------------------------------------------------------------------------
-- Bounties
-------------------------------------------------------------------------------

function Hunt:Active()
    Prune()
    local list = {}
    for victim, e in pairs(DB()) do
        list[#list + 1] = { victim = victim, by = e.by, t = e.t, class = e.class }
    end
    table.sort(list, function(a, b) return (a.t or 0) > (b.t or 0) end)
    return list
end

function Hunt:Get(name) Prune(); return name and DB()[name] end

function Hunt:Claims() DB(); return BB.db.bountyClaims end

function Hunt:Place(victim, classFile)
    if not victim then return end
    if BB:IsMyName(victim) then BB:Print("You can't put a bounty on yourself.") return end
    local b = DB()
    if b[victim] then
        BB:Print("%s already has a bounty on them (placed by %s).", BB.Colorize(victim, b[victim].class), b[victim].by or "?")
        return
    end
    local t = GetServerTime()
    b[victim] = { by = BB.Me(), t = t, class = classFile or (BB.db.rivals and BB.db.rivals[victim] and BB.db.rivals[victim].class) }
    BB:Print("Bounty placed on %s. The first guildmate to kill them collects.", BB.Colorize(victim, b[victim].class))
    BB:SafeSync(BB.Comm.SendBounty, victim, BB.Me(), t, b[victim].class)
    BB:AnnounceExtra(string.format("%s put a bounty on %s. First %s to kill them collects!", BB.Me(), victim,
        BB.GUILD == "Team Guys" and "Team Guy" or "guildmate"), true)
    BB:Refresh()
end

function Hunt:Remove(victim)
    local b = DB()
    if not (victim and b[victim]) then BB:Print("There's no open bounty on %s.", tostring(victim)) return end
    local t = GetServerTime()
    b[victim] = nil
    BB.db.bountyGone[victim] = t
    BB:Print("Bounty on %s taken down.", victim)
    BB:SafeSync(BB.Comm.SendBountyRemoved, victim, t)
    BB:Refresh()
end

local function RecordClaim(victim, killer, by, t)
    local claims = BB.db.bountyClaims
    for _, c in ipairs(claims) do
        if c.victim == victim and math.abs((c.t or 0) - t) < 120 then return false end
    end
    table.insert(claims, 1, { victim = victim, killer = killer, by = by, t = t })
    while #claims > MAX_CLAIMS do table.remove(claims) end
    return true
end

-- My killing blow on an enemy: collect their bounty if there is one
function Hunt:OnMyKill(victim)
    local e = self:Get(victim)
    if not e then return end
    local t, me = GetServerTime(), BB.Me()
    DB()[victim] = nil
    BB.db.bountyGone[victim] = t
    RecordClaim(victim, me, e.by, t)
    BB:SafeSync(BB.Comm.SendBountyClaim, victim, me, t)
    if BB.Ach then pcall(BB.Ach.Trigger, BB.Ach, BB.Ach.SPECIAL.bounty, "on " .. victim) end
    local placer = e.by and e.by ~= me and (" (placed by " .. e.by .. ")") or ""
    BB:AnnounceExtra(string.format("%s collected the bounty on %s%s!", me, victim, placer), true)
end

local replyTimer, lastBountySeen = nil, 0

-- Returns true when the board/bounty list changed
function Hunt:OnMessage(kind, f, sender)
    local b = DB()
    if kind == "BN" then
        local victim, by, t, cls = f[4], f[5], tonumber(f[6]) or 0, f[7] ~= "" and f[7] or nil
        lastBountySeen = GetTime()
        if not victim or victim == "" or GetServerTime() - t > EXPIRE then return false end
        if (BB.db.bountyGone[victim] or 0) >= t then return false end
        local cur = b[victim]
        if cur and (cur.t or 0) <= t then return false end   -- the earlier bounty stands
        b[victim] = { by = by ~= "" and by or sender, t = t, class = cls }
        if not cur and GetServerTime() - t < 3600 then
            BB:Print("%s put a bounty on %s.", BB.Colorize(b[victim].by, BB:ClassOf(b[victim].by)), BB.Colorize(victim, cls))
        end
        return true
    elseif kind == "BC" then
        local victim, killer, t = f[4], f[5], tonumber(f[6]) or GetServerTime()
        if not victim or victim == "" then return false end
        local cur = b[victim]
        if cur and (cur.t or 0) <= t then b[victim] = nil end
        BB.db.bountyGone[victim] = math.max(BB.db.bountyGone[victim] or 0, t)
        if RecordClaim(victim, killer, cur and cur.by, t) then
            BB:Print("%s collected the bounty on %s!", BB.Colorize(killer, BB:ClassOf(killer)), BB.Colorize(victim, cur and cur.class))
        end
        return true
    elseif kind == "BR" then
        local victim, t = f[4], tonumber(f[5]) or GetServerTime()
        local cur = victim and b[victim]
        BB.db.bountyGone[victim or ""] = math.max(BB.db.bountyGone[victim or ""] or 0, t)
        if cur and (cur.t or 0) <= t then b[victim] = nil; return true end
        return false
    elseif kind == "BQ" then
        -- Someone just logged in: one guildmate answers with the open bounties
        if replyTimer or not next(self:Active()) then return false end
        local asked = GetTime()
        replyTimer = C_Timer.NewTimer(2 + math.random() * 8, function()
            replyTimer = nil
            if lastBountySeen >= asked then return end
            for _, e in ipairs(Hunt:Active()) do
                BB:SafeSync(BB.Comm.SendBounty, e.victim, e.by, e.t, e.class)
            end
        end)
    end
    return false
end

-- Place a bounty on a typed name (from the Bounties tab)
function Hunt:PlaceName(raw)
    self:Place(ProperName(raw))
end

-- /bboard bounty [name | list | remove <name>]
function Hunt:Command(arg, rawArg)
    local sub, rest = (arg or ""):match("^(%S*)%s*(.-)$")
    local rawRest = (rawArg or ""):match("^%S*%s*(.-)$") or ""
    if sub == "" then
        if EnemyPlayer("target") then
            local _, cls = UnitClass("target")
            return self:Place(FullName("target"), safe(cls))
        end
        sub = "list"
    end
    if sub == "list" then
        local list = self:Active()
        if #list == 0 then
            BB:Print("No open bounties. Target an enemy and type /bboard bounty, or /bboard bounty <name>.")
        else
            BB:Print("Open bounties:")
            for _, e in ipairs(list) do
                print(string.format("  %s  |cff808080placed by %s, %s|r", BB.Colorize(e.victim, e.class), e.by or "?", Ago(e.t)))
            end
        end
    elseif sub == "remove" or sub == "clear" or sub == "cancel" then
        self:Remove(ProperName(rawRest))
    elseif sub == "help" then
        BB:Print("Bounties:")
        print("  /bboard bounty              - put a bounty on your target (or list them)")
        print("  /bboard bounty <name>       - put a bounty on an enemy player by name")
        print("  /bboard bounty list         - show open bounties")
        print("  /bboard bounty remove <name>- take a bounty down")
    else
        self:Place(ProperName(rawArg))
    end
end

-------------------------------------------------------------------------------
-- Nearby alerts, nameplate markers, last-seen
-------------------------------------------------------------------------------

local function Mark(plate, kind)
    if not plate or (plate.IsForbidden and plate:IsForbidden()) then return end
    local m = marks[plate]
    if not kind then if m then m:Hide() end return end
    if not m then
        local ok, tex = pcall(plate.CreateTexture, plate, nil, "OVERLAY")
        if not ok or not tex then return end
        m = tex
        m:SetSize(22, 22)
        m:SetPoint("BOTTOM", plate, "TOP", 0, 4)
        marks[plate] = m
    end
    m:SetTexture(kind == "bounty" and ICON or SKULL)
    m:Show()
end

local function Check(unit, plate)
    if not EnemyPlayer(unit) then Mark(plate, nil) return end
    local name = FullName(unit)
    if not name then Mark(plate, nil) return end
    local bounty = DB()[name]
    local nemesis = BB:Nemesis() == name
    Mark(plate, bounty and "bounty" or nemesis and "nemesis" or nil)

    local dead = safe(UnitIsDeadOrGhost(unit))
    if dead ~= false then return end
    local now = GetTime()
    if (bounty or nemesis) and now - (alerted[name] or -ALERT_GAP) >= ALERT_GAP then
        alerted[name] = now
        if bounty then
            Alert(string.format("Bounty target nearby: %s", name))
            BB:Print("|cffffd100Bounty target nearby:|r %s (placed by %s).", BB.Colorize(name, bounty.class), bounty.by or "?")
        else
            Alert(string.format("Your nemesis %s is nearby!", name))
            BB:Print("|cffff4040Your nemesis is nearby:|r %s.", BB.Colorize(name, select(2, UnitClass(unit))))
        end
    end
    -- Last time I met someone I have a record with (at most once a minute)
    local r = BB.db.rivals and BB.db.rivals[name]
    if r and GetServerTime() - (r.seen or 0) > 60 then
        r.seen, r.zone = GetServerTime(), BB:Zone()
    end
end

function Hunt:Scan()
    if not BB.db then return end
    if not BB:InWorldPvP() then
        for _, m in pairs(marks) do m:Hide() end
        return
    end
    for _, u in ipairs({ "target", "focus", "mouseover" }) do Check(u, nil) end
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local u = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        if u then Check(u, plate) else Mark(plate, nil) end
    end
end

C_Timer.NewTicker(1, function()
    local ok, err = pcall(Hunt.Scan, Hunt)
    if not ok and BB.db then BB:Log("ERROR in hunt scan: %s", tostring(err)) end
end)

-------------------------------------------------------------------------------
-- Tooltips on enemy players
-------------------------------------------------------------------------------

local function OnUnitTooltip(tt)
    if tt ~= GameTooltip or not BB.db then return end
    local _, unit = tt:GetUnit()
    if not unit or issecret(unit) or not EnemyPlayer(unit) then return end
    local name = FullName(unit)
    if not name then return end
    local r = BB.db.rivals and BB.db.rivals[name]
    local bounty = DB()[name]
    local nemesis = BB:Nemesis() == name
    if not (r or bounty) then return end
    if nemesis then tt:AddLine("Bloodboard: YOUR NEMESIS", 1, 0.25, 0.25) end
    if bounty then tt:AddLine("Bounty open \226\128\148 placed by " .. (bounty.by or "?"), 1, 0.82, 0) end
    if r then
        tt:AddLine(string.format("You killed them %d \194\183 they killed you %d", r.k or 0, r.d or 0), 0.9, 0.55, 0.5)
        if r.seen and r.zone then
            tt:AddLine(string.format("Last met: %s, %s", r.zone, Ago(r.seen)), 0.6, 0.6, 0.6)
        end
    end
    tt:Show()
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt)
        pcall(OnUnitTooltip, tt)
    end)
elseif GameTooltip:HasScript("OnTooltipSetUnit") then
    GameTooltip:HookScript("OnTooltipSetUnit", function(tt) pcall(OnUnitTooltip, tt) end)
end

-- Ask the guild for open bounties shortly after login
local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
    C_Timer.After(12, function()
        if BB.db and IsInGuild() then BB:SafeSync(BB.Comm.RequestBounties) end
    end)
end)
