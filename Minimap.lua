-- Minimap button: left-click opens the board, right-click opens Settings,
-- drag to move it around the minimap edge.

local _, ns = ...
local BB = ns.BB
local M = {}
BB.Minimap = M

local button

local function Place()
    if not button then return end
    local angle = math.rad(BB.db.settings.minimapAngle or 220)
    local r = (Minimap:GetWidth() / 2) + 6
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

local function OnDragUpdate()
    local mx, my = Minimap:GetCenter()
    local scale = Minimap:GetEffectiveScale()
    local cx, cy = GetCursorPosition()
    cx, cy = cx / scale, cy / scale
    BB.db.settings.minimapAngle = math.deg(math.atan2(cy - my, cx - mx)) % 360
    Place()
end

local function Build()
    if button then return end
    local b = CreateFrame("Button", "BloodboardMinimapButton", Minimap)
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("TOPLEFT", 7, -5)
    bg:SetVertexColor(0.08, 0.06, 0.05, 1)

    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\AddOns\\Bloodboard\\Media\\icon")
    icon:SetSize(18, 18)
    icon:SetPoint("TOPLEFT", 7, -6)
    b.icon = icon

    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT")

    b:SetScript("OnClick", function(_, mouse)
        if mouse == "RightButton" then
            BB.UI:Build()
            BB.UI.page = "settings"
            if BB.UI.frame:IsShown() then BB.UI:ShowPage("settings") else BB.UI.frame:Show() end
        else
            Bloodboard_Toggle()
        end
    end)
    b:SetScript("OnDragStart", function(self)
        self:LockHighlight()
        self:SetScript("OnUpdate", OnDragUpdate)
    end)
    b:SetScript("OnDragStop", function(self)
        self:UnlockHighlight()
        self:SetScript("OnUpdate", nil)
    end)
    b:SetScript("OnEnter", function(self)
        Bloodboard_CompartmentEnter(nil, self)
        GameTooltip:AddLine("Right-click for settings. Drag to move.", 0.5, 0.5, 0.5)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button = b
    Place()
end

function M:Update()
    if BB.db.settings.minimap == false then
        if button then button:Hide() end
        return
    end
    Build()
    button:Show()
    Place()
end

function M:SetShown(on)
    BB.db.settings.minimap = on and true or false
    self:Update()
    BB:Print("Minimap button: %s", on and "|cff00ff00shown|r" or "|cffff0000hidden|r (/bboard minimap brings it back)")
end

-- /bboard minimap [on|off|reset]
function M:Command(arg)
    if arg == "reset" then
        BB.db.settings.minimapAngle = 220
        self:SetShown(true)
    elseif arg == "on" or arg == "off" then
        self:SetShown(arg == "on")
    else
        self:SetShown(BB.db.settings.minimap == false)
    end
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_LOGIN")
f:SetScript("OnEvent", function()
    if BB.db then M:Update() end
end)
