-- Bloodboard "targeted" warning: a small eye icon on screen while enemy
-- players have you targeted, a count when there are several, a tooltip listing
-- them, and a soft ping when someone new targets you.
--
-- Only enemies the client can see are checked: your target, focus, mouseover
-- and every visible nameplate. Anyone out of nameplate range can't be seen.

local _, ns = ...
local BB = ns.BB
local T = {}
BB.Targeted = T

local issecret = BB.IsSecret
local function safe(v) if issecret(v) then return nil end return v end

local SCAN_EVERY  = 0.25  -- seconds between scans
local PING_GAP    = 6     -- at most one ping this often
local FORGET_SAME = 20    -- the same enemy re-targeting within this many seconds doesn't ping again
local ICON = "Interface\\Icons\\Spell_Shadow_EvilEye"
local PING = (SOUNDKIT and (SOUNDKIT.MAP_PING or SOUNDKIT.IG_MINIMAP_ZOOM_IN)) or 3175

local watchers = {}    -- guid -> { name, class, level }
local lastSeen = {}    -- guid -> GetTime() they last started targeting me
local lastPing = 0
local frame

-------------------------------------------------------------------------------
-- The icon
-------------------------------------------------------------------------------

local function SavePosition()
    local point, _, _, x, y = frame:GetPoint()
    BB.db.settings.eyePos = { point = point, x = x, y = y }
end

local function ShowTooltip(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Targeting you", 1, 0.3, 0.3)
    local any = false
    for _, w in pairs(watchers) do
        any = true
        local lvl = w.level and (w.level > 0 and (" " .. w.level) or " ??") or ""
        local cls = w.class and LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[w.class] or ""
        GameTooltip:AddLine(BB.Colorize(w.name or "?", w.class) .. "|cffaaaaaa" .. lvl .. " " .. cls .. "|r")
    end
    if not any then GameTooltip:AddLine("Nobody right now", 0.6, 0.6, 0.6) end
    GameTooltip:AddLine(BB.db.settings.eyeUnlocked and "Drag to move. /bboard eye lock when done." or "/bboard eye move to reposition", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

local function Build()
    if frame then return end
    frame = CreateFrame("Frame", "BloodboardTargetedFrame", UIParent)
    frame:SetSize(40, 40)
    frame:SetFrameStrata("HIGH")
    frame:SetClampedToScreen(true)
    local pos = BB.db.settings.eyePos
    if pos then frame:SetPoint(pos.point or "CENTER", UIParent, pos.point or "CENTER", pos.x or 0, pos.y or 0)
    else frame:SetPoint("CENTER", UIParent, "CENTER", 0, 220) end

    local icon = frame:CreateTexture(nil, "ARTWORK")
    icon:SetAllPoints()
    icon:SetTexture(ICON)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    frame.icon = icon

    local border = frame:CreateTexture(nil, "OVERLAY")
    border:SetPoint("TOPLEFT", -2, 2)
    border:SetPoint("BOTTOMRIGHT", 2, -2)
    border:SetColorTexture(0.75, 0.1, 0.15, 0.9)
    border:SetDrawLayer("BACKGROUND")

    local count = frame:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
    count:SetPoint("BOTTOMRIGHT", 4, -4)
    frame.count = count

    -- Gentle pulse when someone new starts targeting
    local ag = frame:CreateAnimationGroup()
    local a1 = ag:CreateAnimation("Alpha"); a1:SetFromAlpha(1); a1:SetToAlpha(0.35); a1:SetDuration(0.25); a1:SetOrder(1)
    local a2 = ag:CreateAnimation("Alpha"); a2:SetFromAlpha(0.35); a2:SetToAlpha(1); a2:SetDuration(0.25); a2:SetOrder(2)
    if ag.SetLooping then ag:SetLooping("NONE") end
    frame.pulse = ag

    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self) if BB.db.settings.eyeUnlocked then self:StartMoving() end end)
    frame:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); SavePosition() end)
    frame:SetScript("OnEnter", ShowTooltip)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
    frame:Hide()
end

local function Refresh(newcomer)
    Build()
    local n = 0
    for _ in pairs(watchers) do n = n + 1 end
    local unlocked = BB.db.settings.eyeUnlocked
    if n == 0 and not unlocked then frame:Hide() return end
    frame.count:SetText(n > 1 and n or "")
    frame.icon:SetDesaturated(n == 0)   -- grey while you're positioning it with nobody targeting
    frame:Show()
    if newcomer then frame.pulse:Play() end
end

-------------------------------------------------------------------------------
-- Scanning
-------------------------------------------------------------------------------

local function Check(unit, seen)
    if not UnitExists(unit) then return end
    if not safe(UnitIsPlayer(unit)) or not safe(UnitCanAttack("player", unit)) then return end
    if safe(UnitIsDeadOrGhost(unit)) ~= false then return end
    local guid = safe(UnitGUID(unit))
    if type(guid) ~= "string" or seen[guid] then return end
    if not safe(UnitIsUnit(unit .. "target", "player")) then return end
    local _, classFile = UnitClass(unit)
    local name = safe(UnitName(unit))
    local g = guid
    if GetPlayerInfoByGUID then
        local _, _, _, _, _, full = GetPlayerInfoByGUID(guid)
        full = safe(full)
        if type(full) == "string" and full ~= "" then name = full end
    end
    seen[g] = { name = BB.Norm(name) or name, class = safe(classFile), level = safe(UnitLevel(unit)) }
end

local scanUnits = { "target", "focus", "mouseover" }

function T:Scan()
    local s = BB.db and BB.db.settings
    if not s or s.targetWarn == false then
        if frame and frame:IsShown() and not (s and s.eyeUnlocked) then wipe(watchers); frame:Hide() end
        return
    end
    local seen = {}
    for _, u in ipairs(scanUnits) do Check(u, seen) end
    for _, plate in ipairs(C_NamePlate.GetNamePlates() or {}) do
        local u = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
        if u then Check(u, seen) end
    end

    local now, newcomer = GetTime(), false
    for guid, w in pairs(seen) do
        if not watchers[guid] then
            if not lastSeen[guid] or now - lastSeen[guid] > FORGET_SAME then
                newcomer = true
                BB:Log("Targeted by %s", tostring(w.name))
            end
            lastSeen[guid] = now
        end
    end
    local changed = newcomer
    for guid in pairs(watchers) do if not seen[guid] then changed = true end end
    for guid in pairs(seen) do if not watchers[guid] then changed = true end end
    watchers = seen

    if newcomer and s.targetSound ~= false and now - lastPing >= PING_GAP then
        lastPing = now
        pcall(PlaySound, PING, "SFX")
    end
    if changed or (frame and frame:IsShown() ~= (next(watchers) ~= nil or s.eyeUnlocked == true)) then
        Refresh(newcomer)
    end
end

C_Timer.NewTicker(SCAN_EVERY, function()
    local ok, err = pcall(T.Scan, T)
    if not ok and not T.errorShown then
        T.errorShown = true
        BB:Log("ERROR in targeted warning: %s", tostring(err))
    end
end)

-------------------------------------------------------------------------------
-- Settings
-------------------------------------------------------------------------------

function T:SetEnabled(on)
    BB.db.settings.targetWarn = on and true or false
    if not on then wipe(watchers) end
    if frame then Refresh(false) end
    BB:Print("Targeted warning: %s", on and "|cff00ff00on|r" or "|cffff0000off|r")
    BB:Refresh()
end

function T:Command(arg)
    local s = BB.db.settings
    if arg == "" then
        self:SetEnabled(s.targetWarn == false)
    elseif arg == "on" or arg == "off" then
        self:SetEnabled(arg == "on")
    elseif arg == "sound" then
        s.targetSound = (s.targetSound == false)
        BB:Print("Targeted warning sound: %s", s.targetSound and "|cff00ff00on|r" or "|cffff0000off|r")
        if s.targetSound then pcall(PlaySound, PING, "SFX") end
    elseif arg == "move" or arg == "unlock" then
        s.eyeUnlocked = true
        Refresh(false)
        BB:Print("Drag the eye where you want it, then type |cffffd100/bboard eye lock|r.")
    elseif arg == "lock" then
        s.eyeUnlocked = false
        Refresh(false)
        BB:Print("Eye position locked.")
    elseif arg == "reset" then
        s.eyePos = nil
        Build()
        frame:ClearAllPoints()
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 220)
        BB:Print("Eye moved back to its default spot.")
    else
        BB:Print("/bboard eye [on|off|sound|move|lock|reset]")
    end
end
