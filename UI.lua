-- Bloodboard window: daily top killers, your stats, and the guild kill feed

local _, ns = ...
local BB = ns.BB
local UI = {}
BB.UI = UI

local ROWS, FEED_ROWS = 10, 8
local viewOffset = 0   -- 0 = today, -1 = yesterday, ...

local function Ago(t)
    local d = GetServerTime() - (t or 0)
    if d < 60 then return "now" end
    if d < 3600 then return math.floor(d / 60) .. "m" end
    if d < 86400 then return math.floor(d / 3600) .. "h" end
    return math.floor(d / 86400) .. "d"
end

local function Line(parent, size, x, y, w, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", size or "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetWidth(w)
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

function UI:Build()
    if self.frame then return end
    local f = CreateFrame("Frame", "BloodboardFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(360, 624)
    f:SetPoint("CENTER")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    f:Hide()
    tinsert(UISpecialFrames, "BloodboardFrame")   -- Escape closes it
    f.TitleText:SetText("Bloodboard |cffc41e3a·|r " .. BB.GUILD)
    local credit = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    credit:SetPoint("BOTTOMRIGHT", -16, 174)   -- gap between recent kills and the options
    credit:SetText("by " .. BB.AUTHOR)
    self.frame = f

    -- Day header with prev/next
    local prev = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    prev:SetSize(24, 20); prev:SetPoint("TOPLEFT", 12, -30); prev:SetText("<")
    prev:SetScript("OnClick", function() viewOffset = math.max(viewOffset - 1, -(BB.db.settings.keepDays - 1)); UI:Refresh() end)
    local nxt = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    nxt:SetSize(24, 20); nxt:SetPoint("TOPRIGHT", -12, -30); nxt:SetText(">")
    nxt:SetScript("OnClick", function() viewOffset = math.min(viewOffset + 1, 0); UI:Refresh() end)
    self.dayText = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    self.dayText:SetPoint("TOP", 0, -33)

    -- Board tabs: All kills / Honor
    self.tab = BB.db.settings.honorOnly and "honor" or "all"
    local function Tab(key, label, x)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(110, 20); b:SetPoint("TOP", x, -52)
        b.label = label
        b:SetScript("OnClick", function() UI.tab = key; UI:Refresh() end)
        return b
    end
    self.tabAll = Tab("all", "All kills", -58)
    self.tabHonor = Tab("honor", "Honor", 58)

    -- Column headers (their text depends on the tab)
    local h1 = Line(f, "GameFontNormalSmall", 18, -76, 200); h1:SetText("#   Killer")
    self.h2 = Line(f, "GameFontNormalSmall", 200, -76, 45, "RIGHT")
    self.h3 = Line(f, "GameFontNormalSmall", 245, -76, 45, "RIGHT")
    self.h4 = Line(f, "GameFontNormalSmall", 290, -76, 45, "RIGHT")

    self.rows = {}
    for i = 1, ROWS do
        local y = -92 - (i - 1) * 16
        self.rows[i] = {
            name = Line(f, i <= 3 and "GameFontHighlight" or "GameFontHighlightSmall", 18, y, 180),
            kb   = Line(f, "GameFontHighlightSmall", 200, y, 45, "RIGHT"),
            hk   = Line(f, "GameFontHighlightSmall", 245, y, 45, "RIGHT"),
            as   = Line(f, "GameFontHighlightSmall", 290, y, 45, "RIGHT"),
        }
    end
    self.empty = Line(f, "GameFontDisableSmall", 18, -92, 320, "CENTER")

    -- My stats
    self.mine = Line(f, "GameFontNormalSmall", 18, -262, 320)

    -- Guild feed
    local fh = Line(f, "GameFontNormal", 18, -288, 320); fh:SetText("Recent kills")
    self.feed = {}
    for i = 1, FEED_ROWS do
        self.feed[i] = Line(f, "GameFontHighlightSmall", 18, -308 - (i - 1) * 15, 320)
    end

    -- Honor mode
    local hcb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    hcb:SetSize(22, 22)
    hcb:SetPoint("BOTTOMLEFT", 12, 148)
    hcb.label = hcb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hcb.label:SetPoint("LEFT", hcb, "RIGHT", 2, 0)
    hcb.label:SetText("Honor mode: only announce kills that give honor")
    hcb:SetScript("OnClick", function(btn) BB:SetHonorOnly(btn:GetChecked()) end)
    self.honorToggle = hcb

    -- Targeted warning
    local tcb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    tcb:SetSize(22, 22)
    tcb:SetPoint("BOTTOMLEFT", 12, 126)
    tcb.label = tcb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tcb.label:SetPoint("LEFT", tcb, "RIGHT", 2, 0)
    tcb.label:SetText("Show an eye when enemies target me")
    tcb:SetScript("OnClick", function(btn) BB.Targeted:SetEnabled(btn:GetChecked()) end)
    self.targetToggle = tcb
    local mv = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    mv:SetSize(48, 20)
    mv:SetPoint("BOTTOMRIGHT", -14, 127)
    mv:SetText("Move")
    mv:SetScript("OnClick", function()
        BB.Targeted:Command(BB.db.settings.eyeUnlocked and "lock" or "move")
    end)

    -- Achievement voice-over
    local vcb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    vcb:SetSize(22, 22)
    vcb:SetPoint("BOTTOMLEFT", 12, 104)
    vcb.label = vcb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    vcb.label:SetPoint("LEFT", vcb, "RIGHT", 2, 0)
    vcb.label:SetText("Voice-over for multi-kills, streaks and more")
    vcb:SetScript("OnClick", function(btn)
        BB.db.settings.achVoice = btn:GetChecked() and true or false
        BB:Print("Achievement voice-over: %s", BB.db.settings.achVoice and "|cff00ff00on|r" or "|cffff0000off|r")
    end)
    self.voiceToggle = vcb
    local vt = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    vt:SetSize(48, 20)
    vt:SetPoint("BOTTOMRIGHT", -14, 105)
    vt:SetText("Test")
    vt:SetScript("OnClick", function() BB.Ach:Test() end)

    -- Killing blows only
    local kcb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    kcb:SetSize(22, 22)
    kcb:SetPoint("BOTTOMLEFT", 12, 82)
    kcb.label = kcb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    kcb.label:SetPoint("LEFT", kcb, "RIGHT", 2, 0)
    kcb.label:SetText("Only announce my killing blows")
    kcb:SetScript("OnClick", function(btn) BB:SetKBOnly(btn:GetChecked()) end)
    self.kbOnlyToggle = kcb

    -- Party/raid chat opt-in
    local gcb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    gcb:SetSize(22, 22)
    gcb:SetPoint("BOTTOMLEFT", 12, 60)
    gcb.label = gcb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    gcb.label:SetPoint("LEFT", gcb, "RIGHT", 2, 0)
    gcb.label:SetText("Announce kills in party/raid chat")
    gcb:SetScript("OnClick", function(btn) BB:SetGroupChat(btn:GetChecked()) end)
    self.groupToggle = gcb

    -- Guild chat opt-in
    local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    cb:SetPoint("BOTTOMLEFT", 12, 38)
    cb.label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    cb.label:SetText("Announce kills in guild chat")
    cb:SetScript("OnClick", function(btn) BB:SetGuildChat(btn:GetChecked()) end)
    self.chatToggle = cb

    local test = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    test:SetSize(48, 20)
    test:SetPoint("BOTTOMRIGHT", -14, 39)
    test:SetText("Test")
    test:SetScript("OnClick", function() SlashCmdList.BLOODBOARD("testchat") end)

    -- Buttons
    local post = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    post:SetSize(106, 22); post:SetPoint("BOTTOMLEFT", 14, 12); post:SetText("Post to guild")
    local stats = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    stats:SetSize(106, 22); stats:SetPoint("BOTTOM", 0, 12); stats:SetText("My stats")
    stats:SetScript("OnClick", function() UI:ToggleStats() end)
    post:SetScript("OnClick", function() BB:PostToGuild(5, UI.tab) end)
    local sync = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    sync:SetSize(106, 22); sync:SetPoint("BOTTOMRIGHT", -14, 12); sync:SetText("Sync")
    sync:SetScript("OnClick", function()
        BB.Comm:RequestBoard(BB.Today(viewOffset), true)
        BB:Print("Requested the board from the guild.")
    end)

    f:SetScript("OnShow", function() UI:Refresh() end)
end

function UI:Refresh()
    if not (self.frame and self.frame:IsShown()) then return end
    local day = BB.Today(viewOffset)
    self.chatToggle:SetChecked(BB.db.settings.guildChat)
    local rate = BB.db.settings.guildRate or 30
    self.chatToggle.label:SetText(rate > 0 and string.format("Announce kills in guild chat (max 1 per %ds)", rate)
        or "Announce kills in guild chat (once per fight)")
    self.groupToggle:SetChecked(BB.db.settings.groupChat)
    self.kbOnlyToggle:SetChecked(BB.db.settings.kbOnly)
    self.voiceToggle:SetChecked(BB.db.settings.achVoice ~= false)
    self.targetToggle:SetChecked(BB.db.settings.targetWarn ~= false)
    self.honorToggle:SetChecked(BB.db.settings.honorOnly == true)
    self:RefreshStats()
    self.dayText:SetText((viewOffset == 0 and "Today" or viewOffset == -1 and "Yesterday" or day) .. "  |cff808080(" .. day .. " server time)|r")

    local honorTab = self.tab == "honor"
    self.tabAll:SetText(honorTab and self.tabAll.label or ("|cffffd100" .. self.tabAll.label .. "|r"))
    self.tabHonor:SetText(honorTab and ("|cffffd100" .. self.tabHonor.label .. "|r") or self.tabHonor.label)
    if honorTab then
        self.h2:SetText("Honor"); self.h3:SetText("H.KBs"); self.h4:SetText("HKs")
    else
        self.h2:SetText("KBs"); self.h3:SetText("HKs"); self.h4:SetText("Asst")
    end

    local list = honorTab and BB:RankedHonor(day) or BB:Ranked(day)
    local me = BB.Me()
    for i = 1, ROWS do
        local r, e = self.rows[i], list[i]
        if e then
            local medal = i == 1 and "|cffffd100" or i == 2 and "|cffc0c0c0" or i == 3 and "|cffcd7f32" or "|cffffffff"
            local name = BB.Colorize(e.name, BB:ClassOf(e.name))
            if e.name == me then name = name .. " |cff808080(you)|r" end
            r.name:SetText(medal .. i .. ".|r  " .. name)
            if honorTab then
                r.kb:SetText(e.hn); r.hk:SetText(e.hkb); r.as:SetText(e.hk)
            else
                r.kb:SetText(e.kb); r.hk:SetText(e.hk); r.as:SetText(e.as)
            end
        else
            r.name:SetText(""); r.kb:SetText(""); r.hk:SetText(""); r.as:SetText("")
        end
    end
    self.empty:SetText(#list == 0 and (honorTab and "No kill honor recorded for this day yet."
        or "No kills recorded for this day yet.") or "")

    -- Rank of me today
    local kb, hk, as = BB:MyToday()
    local myRank
    for i, e in ipairs(BB:Ranked()) do if e.name == me then myRank = i break end end
    self.mine:SetText(string.format("You today: %d KBs, %d HKs, %d asst, %d honor%s%s",
        kb, hk, as, (BB.db.honor or {})[BB.Today()] or 0, myRank and ("  (#" .. myRank .. ")") or "",
        BB.db.settings.honorOnly and "  |cffc9a24a[honor]|r" or ""))

    for i = 1, FEED_ROWS do
        local e = BB.db.feed[i]
        if e then
            self.feed[i]:SetText(string.format("|cff808080%s|r  %s > %s  |cff808080%s|r",
                Ago(e.t), BB.Colorize(e.killer, BB:ClassOf(e.killer)), BB.Colorize(e.victim, e.class), e.zone or ""))
        else
            self.feed[i]:SetText(i == 1 and "|cff808080Nothing yet.|r" or "")
        end
    end
end

-------------------------------------------------------------------------------
-- Stats panel (opens beside the board)
-------------------------------------------------------------------------------

local TOP_N, RECENT_N = 5, 5

function UI:BuildStats()
    if self.stats then return end
    self:Build()
    local p = CreateFrame("Frame", "BloodboardStatsFrame", self.frame, "BasicFrameTemplateWithInset")
    p:SetSize(300, 624)
    p:SetPoint("TOPLEFT", self.frame, "TOPRIGHT", 4, 0)
    p:Hide()
    p.TitleText:SetText("My PvP stats")
    self.stats = p

    local y = -32
    local function Header(text)
        local h = Line(p, "GameFontNormal", 16, y, 270); h:SetText(text); y = y - 18
        return h
    end

    -- Today / lifetime table
    local c1 = Line(p, "GameFontNormalSmall", 140, y, 60, "RIGHT"); c1:SetText("Today")
    local c2 = Line(p, "GameFontNormalSmall", 205, y, 75, "RIGHT"); c2:SetText("Lifetime")
    y = y - 16
    self.statRows = {}
    for _, key in ipairs({ "Killing blows", "Honorable kills", "Assists", "Honor", "Deaths", "K/D (KBs / deaths)",
                           "Kill streak (now / best)", "Multi-kills" }) do
        local label = Line(p, "GameFontHighlightSmall", 16, y, 130); label:SetText(key)
        self.statRows[key] = { today = Line(p, "GameFontHighlightSmall", 140, y, 60, "RIGHT"),
                               life = Line(p, "GameFontHighlightSmall", 205, y, 75, "RIGHT") }
        y = y - 15
    end

    y = y - 10
    Header("Players you killed most")
    self.topVictims = {}
    for i = 1, TOP_N do self.topVictims[i] = Line(p, "GameFontHighlightSmall", 16, y, 265); y = y - 15 end

    y = y - 10
    Header("Players who killed you most")
    self.topKillers = {}
    for i = 1, TOP_N do self.topKillers[i] = Line(p, "GameFontHighlightSmall", 16, y, 265); y = y - 15 end

    y = y - 10
    Header("Recent deaths")
    self.recentDeaths = {}
    for i = 1, RECENT_N do self.recentDeaths[i] = Line(p, "GameFontHighlightSmall", 16, y, 265); y = y - 15 end

    p:SetScript("OnShow", function() UI:RefreshStats() end)
end

local function Top(list, field, classField, filter)
    local counts, classes = {}, {}
    for _, e in ipairs(list or {}) do
        local n = e[field]
        if n and (not filter or filter(e)) then
            counts[n] = (counts[n] or 0) + 1
            classes[n] = classes[n] or e[classField]
        end
    end
    local out = {}
    for n, c in pairs(counts) do out[#out + 1] = { name = n, count = c, class = classes[n] } end
    table.sort(out, function(a, b) if a.count ~= b.count then return a.count > b.count end return a.name < b.name end)
    return out
end

function UI:RefreshStats()
    if not (self.stats and self.stats:IsShown()) then return end
    local db, L = BB.db, BB.db.lifetime
    local kb, hk, as = BB:MyToday()
    local honor = (db.honor or {})[BB.Today()] or 0
    local deaths = BB:DeathsToday()
    local function kd(k, d) if d == 0 then return k > 0 and (k .. ".00") or "-" end return string.format("%.2f", k / d) end
    local vals = {
        ["Killing blows"]      = { kb, L.kb or 0 },
        ["Honorable kills"]    = { hk, L.hk or 0 },
        ["Assists"]            = { as, L.as or 0 },
        ["Honor"]              = { honor, L.honor or 0 },
        ["Deaths"]             = { deaths, L.deaths or 0 },
        ["K/D (KBs / deaths)"] = { kd(kb, deaths), kd(L.kb or 0, L.deaths or 0) },
        ["Kill streak (now / best)"] = { db.streak or 0, db.bestStreak or 0 },
        ["Multi-kills"]        = { "", (function()
            local c, n = db.achCounts or {}, 0
            for _, k in ipairs({ "doublekill", "triplekill", "quadkill", "massacre" }) do n = n + (c[k] or 0) end
            return n
        end)() },
    }
    for key, row in pairs(self.statRows) do
        row.today:SetText(tostring(vals[key][1])); row.life:SetText(tostring(vals[key][2]))
    end

    local victims = Top(db.log, "victim", "class", function(e) return not e.assist end)
    for i = 1, TOP_N do
        local e = victims[i]
        self.topVictims[i]:SetText(e and string.format("%d. %s  |cffffd100x%d|r", i, BB.Colorize(e.name, e.class), e.count)
            or (i == 1 and "|cff808080No killing blows yet.|r" or ""))
    end
    local killers = Top(db.deaths, "killer", "class")
    for i = 1, TOP_N do
        local e = killers[i]
        self.topKillers[i]:SetText(e and string.format("%d. %s  |cffff4040x%d|r", i, BB.Colorize(e.name, e.class), e.count)
            or (i == 1 and "|cff808080No PvP deaths recorded.|r" or ""))
    end
    for i = 1, RECENT_N do
        local d = (db.deaths or {})[i]
        self.recentDeaths[i]:SetText(d and string.format("|cff808080%s|r  %s  |cff808080%s|r",
            Ago(d.t), BB.Colorize(d.killer, d.class), d.zone or "") or (i == 1 and "|cff808080None yet.|r" or ""))
    end
end

function UI:ToggleStats()
    self:BuildStats()
    if not self.frame:IsShown() then self.frame:Show() end
    if self.stats:IsShown() then self.stats:Hide() else self.stats:Show() end
end

function Bloodboard_Toggle()
    UI:Build()
    if UI.frame:IsShown() then UI.frame:Hide() else UI.frame:Show() end
end

function Bloodboard_CompartmentEnter(_, button)
    GameTooltip:SetOwner(button or UIParent, "ANCHOR_LEFT")
    GameTooltip:SetText("Bloodboard |cff808080- " .. BB.GUILD .. "|r")
    local kb, hk, as = BB:MyToday()
    GameTooltip:AddLine(string.format("Today: %d killing blows, %d HKs, %d assists", kb, hk, as), 1, 1, 1)
    local top = BB:Ranked()[1]
    if top then GameTooltip:AddLine("Leader: " .. top.name .. " (" .. top.kb .. ")", 1, 0.82, 0) end
    GameTooltip:AddLine("Click to open", 0.5, 0.5, 0.5)
    GameTooltip:Show()
end

function Bloodboard_CompartmentLeave()
    GameTooltip:Hide()
end
