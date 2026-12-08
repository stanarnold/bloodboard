-- Discord export: the board you're looking at as Discord-ready text, in a box
-- you can copy from (Ctrl+C). Emoji are written as :shortcodes:, which Discord
-- turns into emoji when the message is sent.

local _, ns = ...
local BB = ns.BB
local Export = {}
BB.Export = Export

local LIMIT = 1900   -- Discord allows 2000 characters per message
local MEDALS = { ":first_place:", ":second_place:", ":third_place:" }
local frame

local function N(n)
    n = tonumber(n) or 0
    return BreakUpLargeNumbers and BreakUpLargeNumbers(n) or tostring(n)
end

-- The text for a board view (defaults to whatever the window shows)
function Export:Text(range, offset, honor)
    if not range and BB.UI and BB.UI.CurrentView then range, offset, honor = BB.UI:CurrentView() end
    range, offset = range or "day", offset or 0
    local list, title, sub = BB.Boards:View(range, offset, honor)
    local when
    if range == "day" then
        local day = BB.Today(offset)
        when = (offset == 0 and "Today" or offset == -1 and "Yesterday" or day) .. " (" .. BB.Boards.Short(day) .. ")"
    else
        when = title .. (range == "week" and (" (" .. sub:gsub(" \194\183.*$", "") .. ")") or "")
    end

    local lines = {}
    lines[1] = string.format(":drop_of_blood: **Bloodboard \226\128\148 %s** \194\183 %s \194\183 %s",
        BB.GUILD, honor and "Honor board" or "Top killers", when)
    if #list == 0 then
        lines[#lines + 1] = "_No kills recorded yet._"
    end
    for i = 1, math.min(#list, 10) do
        local e = list[i]
        local stats = honor and string.format("%s honor \194\183 %d honor KBs \194\183 %d HKs", N(e.hn), e.hkb, e.hk)
            or string.format("%d KB%s \194\183 %d HK%s \194\183 %d assist%s", e.kb, e.kb == 1 and "" or "s",
                e.hk, e.hk == 1 and "" or "s", e.as, e.as == 1 and "" or "s")
        local rank = MEDALS[i] or (i .. ".")
        lines[#lines + 1] = string.format("%s **%s** \226\128\148 %s", rank, e.name, stats)
    end

    -- The Ultimate Team Guy: most assists in this view
    local best
    for _, e in ipairs(list) do
        if e.as > 0 and (not best or e.as > best.as or (e.as == best.as and e.hk > best.hk)) then best = e end
    end
    if best and not honor then
        lines[#lines + 1] = ""
        lines[#lines + 1] = string.format(":handshake: The Ultimate Team Guy: **%s** (%d assist%s)", best.name, best.as,
            best.as == 1 and "" or "s")
    end
    if range == "day" then
        local zone, n = BB.Boards:HotZone(BB.Today(offset))
        if zone then lines[#lines + 1] = string.format(":fire: Hot zone: **%s** (%d kill%s)", zone, n, n == 1 and "" or "s") end
    end
    local bounties = BB.Hunt and BB.Hunt:Active() or {}
    if #bounties > 0 then
        local names = {}
        for i = 1, math.min(#bounties, 5) do names[i] = bounties[i].victim end
        lines[#lines + 1] = ":dart: Open bounties: " .. table.concat(names, ", ")
    end

    local text = table.concat(lines, "\n")
    if #text > LIMIT then text = text:sub(1, LIMIT) end
    return text
end

local function Build()
    if frame then return end
    frame = CreateFrame("Frame", "BloodboardExportFrame", UIParent, "BackdropTemplate")
    frame:SetSize(480, 320)
    frame:SetPoint("CENTER")
    frame:SetFrameStrata("DIALOG")
    frame:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2 })
    frame:SetBackdropColor(0.075, 0.058, 0.050, 0.98)
    frame:SetBackdropBorderColor(0.353, 0.275, 0.188, 1)
    frame:EnableMouse(true)
    frame:SetMovable(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    tinsert(UISpecialFrames, "BloodboardExportFrame")

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 14, -12)
    title:SetText("Copy for Discord")
    local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    hint:SetPoint("TOPRIGHT", -40, -14)
    hint:SetText("Ctrl+C to copy, then paste in Discord")

    local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)

    local scroll = CreateFrame("ScrollFrame", "BloodboardExportScroll", frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 14, -36)
    scroll:SetPoint("BOTTOMRIGHT", -32, 14)
    local edit = CreateFrame("EditBox", nil, scroll)
    edit:SetMultiLine(true)
    edit:SetAutoFocus(false)
    edit:SetFontObject(ChatFontNormal)
    edit:SetWidth(420)
    edit:SetScript("OnEscapePressed", function() frame:Hide() end)
    -- Keep the text as generated: typing can't change it
    edit:SetScript("OnTextChanged", function(self, user) if user then self:SetText(frame.text or ""); self:HighlightText() end end)
    edit:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    scroll:SetScrollChild(edit)
    frame.edit = edit
end

function Export:Show(range, offset, honor)
    Build()
    frame.text = self:Text(range, offset, honor)
    frame.edit:SetText(frame.text)
    frame:Show()
    frame.edit:SetFocus()
    frame.edit:HighlightText()
end
