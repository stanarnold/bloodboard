-- Kill flash: a quick red pulse around the edges of the screen when you land a
-- killing blow. Turn it off in Settings (settings.killFlash).

local _, ns = ...
local BB = ns.BB
local Flash = {}
BB.Flash = Flash

local WHITE = "Interface\\Buttons\\WHITE8x8"
local frame

local function Edge(f, side, size)
    local t = f:CreateTexture(nil, "BACKGROUND")
    t:SetTexture(WHITE)
    local r, g, b, a = 0.75, 0.02, 0.08, 0.75
    local solid, clear = CreateColor and CreateColor(r, g, b, a), CreateColor and CreateColor(r, g, b, 0)
    if side == "TOP" then
        t:SetPoint("TOPLEFT"); t:SetPoint("TOPRIGHT"); t:SetHeight(size)
        if solid then t:SetGradient("VERTICAL", clear, solid) end
    elseif side == "BOTTOM" then
        t:SetPoint("BOTTOMLEFT"); t:SetPoint("BOTTOMRIGHT"); t:SetHeight(size)
        if solid then t:SetGradient("VERTICAL", solid, clear) end
    elseif side == "LEFT" then
        t:SetPoint("TOPLEFT"); t:SetPoint("BOTTOMLEFT"); t:SetWidth(size)
        if solid then t:SetGradient("HORIZONTAL", solid, clear) end
    else
        t:SetPoint("TOPRIGHT"); t:SetPoint("BOTTOMRIGHT"); t:SetWidth(size)
        if solid then t:SetGradient("HORIZONTAL", clear, solid) end
    end
    if not solid then t:SetVertexColor(r, g, b, 0.35) end
end

local function Build()
    if frame then return end
    frame = CreateFrame("Frame", "BloodboardKillFlash", UIParent)
    frame:SetAllPoints(UIParent)
    frame:SetFrameStrata("BACKGROUND")
    frame:EnableMouse(false)
    local h, w = 110, 150
    Edge(frame, "TOP", h); Edge(frame, "BOTTOM", h); Edge(frame, "LEFT", w); Edge(frame, "RIGHT", w)
    frame:SetAlpha(0)
    frame:Hide()

    local ag = frame:CreateAnimationGroup()
    local fadeIn = ag:CreateAnimation("Alpha")
    fadeIn:SetFromAlpha(0); fadeIn:SetToAlpha(1); fadeIn:SetDuration(0.08); fadeIn:SetOrder(1)
    local fadeOut = ag:CreateAnimation("Alpha")
    fadeOut:SetFromAlpha(1); fadeOut:SetToAlpha(0); fadeOut:SetDuration(0.55); fadeOut:SetOrder(2)
    ag:SetScript("OnFinished", function() frame:SetAlpha(0); frame:Hide() end)
    frame.anim = ag
end

function Flash:Play()
    if BB.db.settings.killFlash == false then return end
    Build()
    frame.anim:Stop()
    frame:SetAlpha(0)
    frame:Show()
    frame.anim:Play()
end
