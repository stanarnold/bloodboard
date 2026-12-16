-- Bloodboard window: three tabs (Board, Stats, Settings) in one frame.
-- Board: podium for the top 3, the rest of the day's killers, your pinned row
-- and the guild kill feed. Stats: your numbers today and lifetime. Settings:
-- every option, grouped.

local _, ns = ...
local BB = ns.BB
local UI = {}
BB.UI = UI

local W, H = 400, 640          -- window size (tabs hang below it)
local HEADER, STATUS = 46, 26  -- title bar and status strip heights
local LIST_ROWS, FEED_ROWS = 7, 7
local viewOffset = 0           -- day view: 0 = today, -1 = yesterday, ...
local weekOffset = 0           -- week view: 0 = this week, -1 = last week, ...

local MEDIA = "Interface\\AddOns\\Bloodboard\\Media\\"
local WHITE = "Interface\\Buttons\\WHITE8x8"
local FRIZ, NARROW = "Fonts\\FRIZQT__.TTF", "Fonts\\ARIALN.TTF"

-- palette
local C = {
    bg     = { 0.075, 0.058, 0.050, 0.97 },
    panel  = { 0.118, 0.092, 0.080, 1 },
    panel2 = { 0.100, 0.078, 0.068, 1 },
    border = { 0.353, 0.275, 0.188, 1 },
    line   = { 0.239, 0.188, 0.141, 1 },
    blood  = { 0.639, 0.067, 0.165, 1 },
    gold   = { 1.000, 0.820, 0.000 },
    text   = { 0.910, 0.863, 0.769 },
    muted  = { 0.659, 0.612, 0.525 },
    silver = { 0.553, 0.553, 0.600, 1 },
    bronze = { 0.541, 0.353, 0.212, 1 },
    goldB  = { 0.831, 0.647, 0.165, 1 },
}
local MUTED_HEX, GOLD_HEX, BLOODTXT_HEX = "|cffa89c86", "|cffffd100", "|cffff8c5a"

-------------------------------------------------------------------------------
-- Small builders
-------------------------------------------------------------------------------

local fonts = {}
local function Font(face, size, flags)
    local key = face .. size .. (flags or "")
    if not fonts[key] then
        local f = CreateFont("BloodboardFont" .. (#fonts + 1) .. size)
        fonts[#fonts + 1] = f
        f:SetFont(face, size, flags or "")
        fonts[key] = f
    end
    return fonts[key]
end

local function Text(parent, face, size, color, justify, flags)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFontObject(Font(face, size, flags))
    local c = color or C.text
    fs:SetTextColor(c[1], c[2], c[3])
    fs:SetJustifyH(justify or "LEFT")
    fs:SetWordWrap(false)
    return fs
end

local function Skin(f, bg, border, edge)
    if not f.SetBackdrop then Mixin(f, BackdropTemplateMixin) end
    f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = edge or 1 })
    f:SetBackdropColor(unpack(bg or C.panel))
    f:SetBackdropBorderColor(unpack(border or C.border))
end

local function Box(parent, bg, border, edge)
    local f = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    Skin(f, bg, border, edge)
    return f
end

local function Rule(parent, y)
    local t = parent:CreateTexture(nil, "ARTWORK")
    t:SetColorTexture(unpack(C.line))
    t:SetHeight(1)
    t:SetPoint("TOPLEFT", 12, y)
    t:SetPoint("TOPRIGHT", -12, y)
    return t
end

local function Tip(btn, text)
    btn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(type(text) == "function" and text() or text, 1, 1, 1)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- Flat text button, e.g. "Test", "Move", "30 days"
local function SmallButton(parent, label, onClick, width)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    Skin(b, { 0.165, 0.122, 0.098, 1 }, C.border)
    b:SetHeight(20)
    b.text = Text(b, NARROW, 12, C.text, "CENTER")
    b.text:SetPoint("CENTER", 0, 0)
    function b:SetLabel(s)
        self.text:SetText(s)
        self:SetWidth(width or math.max(40, self.text:GetStringWidth() + 18))
    end
    b:SetLabel(label)
    b:SetScript("OnClick", onClick)
    b:HookScript("OnEnter", function(self) self:SetBackdropBorderColor(0.80, 0.62, 0.30, 1) end)
    b:HookScript("OnLeave", function(self) self:SetBackdropBorderColor(unpack(C.border)) end)
    return b
end

-- Square icon button for the title bar and day arrows
local function IconButton(parent, texture, size, tip, onClick)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    Skin(b, { 0.141, 0.110, 0.090, 1 }, C.border)
    b:SetSize(size, size)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 4, -4)
    b.icon:SetPoint("BOTTOMRIGHT", -4, 4)
    if texture then b.icon:SetTexture(texture) end
    b:SetScript("OnClick", onClick)
    if tip then Tip(b, tip) end
    b:HookScript("OnEnter", function(self) self:SetBackdropBorderColor(0.80, 0.62, 0.30, 1) end)
    b:HookScript("OnLeave", function(self) self:SetBackdropBorderColor(unpack(C.border)) end)
    return b
end

-- Two-way toggle ("All kills | Honor", "Today | Lifetime")
local function Segmented(parent, labels, onPick)
    local holder = Box(parent, C.panel2, C.border)
    holder:SetHeight(24)
    holder.buttons = {}
    for i, label in ipairs(labels) do
        local b = CreateFrame("Button", nil, holder)
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetAllPoints()
        b.text = Text(b, NARROW, 13, C.text, "CENTER")
        b.text:SetPoint("CENTER")
        b.text:SetText(label)
        b:SetScript("OnClick", function() onPick(i) end)
        holder.buttons[i] = b
    end
    function holder:Layout()
        local w = self:GetWidth() or 0
        if w <= 2 then return end
        local n = #self.buttons
        for i, b in ipairs(self.buttons) do
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", 1 + (i - 1) * (w - 2) / n, -1)
            b:SetSize((w - 2) / n, 22)
        end
    end
    holder:SetScript("OnSizeChanged", holder.Layout)
    function holder:Select(i)
        self:Layout()
        for j, b in ipairs(self.buttons) do
            if j == i then
                b.bg:SetColorTexture(unpack(C.blood)); b.text:SetTextColor(1, 0.95, 0.88)
            else
                b.bg:SetColorTexture(0, 0, 0, 0); b.text:SetTextColor(0.71, 0.66, 0.56)
            end
        end
    end
    return holder
end

-- Our own checkbox: dark square, blood-red with a tick when on
local function Check(parent)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(16, 16)
    Skin(b, { 0.055, 0.043, 0.035, 1 }, { 0.478, 0.369, 0.243, 1 })
    b.tick = b:CreateTexture(nil, "OVERLAY")
    b.tick:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    b.tick:SetPoint("TOPLEFT", -3, 3)
    b.tick:SetPoint("BOTTOMRIGHT", 3, -3)
    function b:SetOn(on)
        self.on = on and true or false
        if self.on then
            self:SetBackdropColor(unpack(C.blood)); self:SetBackdropBorderColor(0.83, 0.33, 0.25, 1); self.tick:Show()
        else
            self:SetBackdropColor(0.055, 0.043, 0.035, 1); self:SetBackdropBorderColor(0.478, 0.369, 0.243, 1); self.tick:Hide()
        end
    end
    return b
end

local function ClassName(name)
    return BB.Colorize(name, BB:ClassOf(name))
end

local function NiceDay(day)
    local y, m, d = day:match("^(%d+)-(%d+)-(%d+)$")
    if not y then return day end
    return date("%a, %b %d", time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }))
end

local function Ago(t)
    local d = GetServerTime() - (t or 0)
    if d < 60 then return "just now" end
    if d < 3600 then return math.floor(d / 60) .. " min ago" end
    if d < 86400 then return math.floor(d / 3600) .. " h ago" end
    return math.floor(d / 86400) .. " d ago"
end

-------------------------------------------------------------------------------
-- Frame, title bar, tabs, status strip
-------------------------------------------------------------------------------

function UI:Build()
    if self.frame then return end
    local f = CreateFrame("Frame", "BloodboardFrame", UIParent, "BackdropTemplate")
    f:SetSize(W, H)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, rel, x, y = self:GetPoint()
        BB.db.settings.windowPos = { point, rel, x, y }
    end)
    f:SetClampedToScreen(true)
    f:Hide()
    Skin(f, C.bg, C.border, 2)
    tinsert(UISpecialFrames, "BloodboardFrame")   -- Escape closes it
    local pos = BB.db and BB.db.settings.windowPos
    if pos then f:ClearAllPoints(); f:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) end
    self.frame = f

    -- Title bar
    local bar = f:CreateTexture(nil, "BORDER")
    bar:SetPoint("TOPLEFT", 2, -2)
    bar:SetPoint("TOPRIGHT", -2, -2)
    bar:SetHeight(HEADER - 2)
    bar:SetTexture(WHITE)
    if bar.SetGradient and CreateColor then
        bar:SetGradient("VERTICAL", CreateColor(0.10, 0.075, 0.067, 1), CreateColor(0.165, 0.114, 0.094, 1))
    else
        bar:SetColorTexture(0.13, 0.09, 0.08, 1)
    end
    local barLine = f:CreateTexture(nil, "ARTWORK")
    barLine:SetColorTexture(unpack(C.line))
    barLine:SetPoint("TOPLEFT", 2, -HEADER)
    barLine:SetPoint("TOPRIGHT", -2, -HEADER)
    barLine:SetHeight(1)

    local icon = f:CreateTexture(nil, "ARTWORK")
    icon:SetTexture(MEDIA .. "icon")
    icon:SetSize(32, 32)
    icon:SetPoint("TOPLEFT", 8, -7)
    local title = Text(f, FRIZ, 16, C.gold)
    title:SetPoint("TOPLEFT", 46, -9)
    title:SetText("BLOODBOARD")
    local sub = Text(f, NARROW, 12, C.muted)
    sub:SetPoint("TOPLEFT", 46, -28)
    sub:SetText(BB.GUILD .. " \194\183 by " .. BB.AUTHOR)

    local close = IconButton(f, "Interface\\Buttons\\UI-StopButton", 24, "Close", function() f:Hide() end)
    close:SetPoint("TOPRIGHT", -10, -11)
    local sync = IconButton(f, "Interface\\Buttons\\UI-RefreshButton", 24, "Sync the board with the guild", function()
        BB.Comm:RequestBoard(BB.Today(viewOffset), true)
        BB:Print("Requested the board from the guild.")
    end)
    sync:SetPoint("RIGHT", close, "LEFT", -6, 0)
    local post = IconButton(f, "Interface\\Icons\\INV_Misc_Horn_01", 24, function()
        return UI.tab == "honor" and "Post the Honor board to guild chat" or "Post the top killers to guild chat"
    end, function()
        local range, offset, honor = UI:CurrentView()
        BB:PostToGuild(5, honor and "honor" or "all", range, offset)
    end)
    post.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    post:SetPoint("RIGHT", sync, "LEFT", -6, 0)
    local export = IconButton(f, "Interface\\Icons\\INV_Misc_Note_01", 24, "Copy this board for Discord",
        function() BB.Export:Show() end)
    export.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    export:SetPoint("RIGHT", post, "LEFT", -6, 0)

    -- Pages share the space between the title bar and the status strip
    self.pages = {}
    for _, key in ipairs({ "board", "stats", "bounties", "settings" }) do
        local p = CreateFrame("Frame", nil, f)
        p:SetPoint("TOPLEFT", 2, -(HEADER + 1))
        p:SetPoint("BOTTOMRIGHT", -2, STATUS)
        p:Hide()
        self.pages[key] = p
    end
    self:BuildBoard(self.pages.board)
    self:BuildStats(self.pages.stats)
    self:BuildBounties(self.pages.bounties)
    self:BuildSettings(self.pages.settings)
    self:BuildStatus(f)

    -- Tabs hang under the window
    self.tabs = {}
    for i, def in ipairs({ { "week", "Week" }, { "day", "Today" }, { "stats", "Stats" }, { "bounties", "Bounties" }, { "settings", "Settings" } }) do
        local t = CreateFrame("Button", nil, f, "BackdropTemplate")
        Skin(t, { 0.102, 0.078, 0.067, 1 }, C.border, 2)
        t:SetSize(70, 30)
        t:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 12 + (i - 1) * 75, 2)
        t:SetFrameLevel(math.max(1, f:GetFrameLevel() - 1))
        t.text = Text(t, NARROW, 14, C.text, "CENTER")
        t.text:SetPoint("CENTER", 0, -1)
        t.text:SetText(def[2])
        t:SetScript("OnClick", function() UI:ShowPage(def[1]) end)
        t.key = def[1]
        self.tabs[i] = t
    end

    self.tab = BB.db.settings.honorOnly and "honor" or "all"
    self.range = "week"
    self.weekRange = "week"     -- the Week tab shows "week" or "all"
    self.page = "week"
    f:SetScript("OnShow", function() UI:ShowPage(UI.page) end)
    local acc = 0
    f:SetScript("OnUpdate", function(_, e)   -- keep "x min ago" texts fresh
        acc = acc + e
        if acc >= 15 then acc = 0; UI:RefreshStatus() end
    end)
end

-- The Week and Today tabs share the board page
local PAGE_OF = { week = "board", day = "board" }

function UI:ShowPage(key)
    if key == "board" then key = "week" end
    self.page = key
    if key == "day" then self.range = "day"
    elseif key == "week" then self.range = self.weekRange or "week" end
    local frameKey = PAGE_OF[key] or key
    for k, p in pairs(self.pages) do p:SetShown(k == frameKey) end
    for _, t in ipairs(self.tabs) do
        if t.key == key then
            t:SetBackdropColor(0.165, 0.114, 0.094, 1); t:SetBackdropBorderColor(0.478, 0.369, 0.243, 1)
            t.text:SetTextColor(unpack(C.gold))
        else
            t:SetBackdropColor(0.102, 0.078, 0.067, 1); t:SetBackdropBorderColor(unpack(C.border))
            t.text:SetTextColor(0.71, 0.66, 0.56)
        end
    end
    self:Refresh()
end

function UI:BuildStatus(f)
    local s = CreateFrame("Frame", nil, f)
    s:SetPoint("BOTTOMLEFT", 2, 2)
    s:SetPoint("BOTTOMRIGHT", -2, 2)
    s:SetHeight(STATUS - 2)
    local line = s:CreateTexture(nil, "ARTWORK")
    line:SetColorTexture(unpack(C.line))
    line:SetPoint("TOPLEFT"); line:SetPoint("TOPRIGHT"); line:SetHeight(1)

    local function Dot(r, g, b)
        local d = s:CreateTexture(nil, "ARTWORK")
        d:SetSize(7, 7)
        d:SetColorTexture(r, g, b, 1)
        return d
    end
    self.honorDot = Dot(1, 0.82, 0)
    self.honorDot:SetPoint("LEFT", 12, 0)
    self.honorLabel = Text(s, NARROW, 12, C.muted)
    self.honorLabel:SetPoint("LEFT", self.honorDot, "RIGHT", 5, 0)
    self.honorLabel:SetText("Honor mode")
    self.syncDot = Dot(0.37, 0.75, 0.37)
    self.syncLabel = Text(s, NARROW, 12, C.muted)
    self.syncLabel:SetPoint("LEFT", self.syncDot, "RIGHT", 5, 0)
    self.peersLabel = Text(s, NARROW, 12, C.muted, "RIGHT")
    self.peersLabel:SetPoint("RIGHT", -12, 0)
end

function UI:RefreshStatus()
    if not (self.frame and self.frame:IsShown()) then return end
    local honor = BB.db.settings.honorOnly == true
    self.honorDot:SetShown(honor); self.honorLabel:SetShown(honor)
    self.syncDot:ClearAllPoints()
    if honor then self.syncDot:SetPoint("LEFT", self.honorLabel, "RIGHT", 14, 0)
    else self.syncDot:SetPoint("LEFT", 12, 0) end
    local last = BB.Comm and BB.Comm.lastRecv
    if last then
        self.syncDot:SetColorTexture(0.37, 0.75, 0.37, 1)
        self.syncLabel:SetText("Synced " .. Ago(last))
    else
        self.syncDot:SetColorTexture(0.5, 0.5, 0.5, 1)
        self.syncLabel:SetText("No guild sync yet")
    end
    local n, me = 0, BB.Me()
    for name, t in pairs((BB.Comm and BB.Comm.peers) or {}) do
        if name ~= me and GetTime() - t < 1800 then n = n + 1 end
    end
    self.peersLabel:SetText(n == 1 and "1 guildmate on Bloodboard" or (n .. " guildmates on Bloodboard"))
end

-------------------------------------------------------------------------------
-- Board tab
-------------------------------------------------------------------------------

local CARD = {
    { w = 130, h = 100, label = "TOP KILLER", border = C.goldB,  bg = { 0.17, 0.10, 0.07, 1 }, labelColor = C.gold, big = 30 },
    { w = 115, h = 82,  label = "2ND",        border = C.silver, bg = C.panel,               labelColor = { 0.75, 0.75, 0.78 }, big = 22 },
    { w = 115, h = 72,  label = "3RD",        border = C.bronze, bg = C.panel,               labelColor = { 0.82, 0.54, 0.32 }, big = 18 },
}

function UI:BuildBoard(p)
    -- Day navigation
    local prev = IconButton(p, "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-Up", 24, "Earlier", function()
        local keep = BB.db.settings.keepDays or 30
        if UI.range == "week" then weekOffset = math.max(weekOffset - 1, -math.floor((keep - 1) / 7))
        else viewOffset = math.max(viewOffset - 1, -(keep - 1)) end
        UI:Refresh()
    end)
    self.prevDay = prev
    prev.icon:ClearAllPoints(); prev.icon:SetPoint("TOPLEFT", -2, 2); prev.icon:SetPoint("BOTTOMRIGHT", 2, -2)
    prev:SetPoint("TOPLEFT", 12, -10)
    local nxt = IconButton(p, "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up", 24, "Later", function()
        if UI.range == "week" then weekOffset = math.min(weekOffset + 1, 0)
        else viewOffset = math.min(viewOffset + 1, 0) end
        UI:Refresh()
    end)
    nxt.icon:ClearAllPoints(); nxt.icon:SetPoint("TOPLEFT", -2, 2); nxt.icon:SetPoint("BOTTOMRIGHT", 2, -2)
    nxt:SetPoint("TOPRIGHT", -12, -10)
    self.nextDay = nxt
    self.dayTitle = Text(p, FRIZ, 15, { 0.94, 0.89, 0.78 }, "CENTER")
    self.dayTitle:SetPoint("TOP", 0, -9)
    self.daySub = Text(p, NARROW, 12, C.muted, "CENTER")
    self.daySub:SetPoint("TOP", 0, -27)

    -- Day / Week / All time, and All kills / Honor
    local RANGES = { "week", "all" }
    self.rangeToggle = Segmented(p, { "This week", "All time" }, function(i)
        UI.weekRange = RANGES[i]; UI.range = RANGES[i]; UI:Refresh()
    end)
    self.rangeToggle:SetPoint("TOPLEFT", 12, -46)
    self.rangeToggle:SetSize(184, 24)
    self.rangeIndex = { week = 1, all = 2 }
    self.boardToggle = Segmented(p, { "Kills", "Honor" }, function(i)
        UI.tab = i == 2 and "honor" or "all"; UI:Refresh()
    end)
    self.boardToggle:SetPoint("TOPRIGHT", -12, -46)
    self.boardToggle:SetHeight(24)

    -- Podium: 2nd, 1st, 3rd from left to right, bottoms lined up
    local podiumBottom = -182
    self.cards = {}
    local order, x = { 2, 1, 3 }, 12
    for _, rank in ipairs(order) do
        local d = CARD[rank]
        local c = Box(p, d.bg, d.border)
        c:SetSize(d.w, d.h)
        c:SetPoint("TOPLEFT", x, podiumBottom + d.h)
        x = x + d.w + 8
        c.label = Text(c, NARROW, 11, d.labelColor, "CENTER")
        c.label:SetPoint("TOP", 0, -7)
        c.label:SetText(d.label)
        c.name = Text(c, NARROW, rank == 1 and 15 or 14, C.text, "CENTER")
        c.name:SetPoint("TOP", 0, -21)
        c.name:SetWidth(d.w - 10)
        c.value = Text(c, FRIZ, d.big, rank == 1 and { 1, 0.91, 0.66 } or { 0.94, 0.89, 0.78 }, "CENTER")
        c.value:SetPoint("TOP", c.name, "BOTTOM", 0, -3)
        c.sub = Text(c, NARROW, 11, C.muted, "CENTER")
        c.sub:SetPoint("BOTTOM", 0, 6)
        c:EnableMouse(true)
        c:SetScript("OnEnter", function(self) if self.player then UI:PlayerTip(self, self.player) end end)
        c:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.cards[rank] = c
    end

    -- Column headers
    local y = -192
    local function ColHeader(text, right)
        local fs = Text(p, NARROW, 11, C.muted, "RIGHT")
        fs:SetPoint("TOPRIGHT", right, y)
        fs:SetWidth(40)
        fs:SetText(text)
        return fs
    end
    local hRank = Text(p, NARROW, 11, C.muted); hRank:SetPoint("TOPLEFT", 14, y); hRank:SetText("#")
    local hName = Text(p, NARROW, 11, C.muted); hName:SetPoint("TOPLEFT", 40, y); hName:SetText("Killer")
    self.colHeads = { ColHeader("KBs", -94), ColHeader("HKs", -54), ColHeader("Asst", -14) }

    -- Places 4 and down
    self.rows = {}
    for i = 1, LIST_ROWS do
        local r = CreateFrame("Frame", nil, p)
        r:SetHeight(22)
        r:SetPoint("TOPLEFT", 4, y - 14 - (i - 1) * 22)
        r:SetPoint("TOPRIGHT", -4, y - 14 - (i - 1) * 22)
        if i % 2 == 0 then
            local bg = r:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, 0.025)
        end
        r.rank = Text(r, NARROW, 13, C.muted); r.rank:SetPoint("LEFT", 10, 0)
        r.name = Text(r, NARROW, 13); r.name:SetPoint("LEFT", 36, 0)
        r.bar = r:CreateTexture(nil, "ARTWORK")
        r.bar:SetColorTexture(C.blood[1], C.blood[2], C.blood[3], 0.75)
        r.bar:SetHeight(4)
        r.bar:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
        r.c1 = Text(r, NARROW, 13, C.text, "RIGHT"); r.c1:SetPoint("RIGHT", -90, 0); r.c1:SetWidth(40)
        r.c2 = Text(r, NARROW, 13, C.text, "RIGHT"); r.c2:SetPoint("RIGHT", -50, 0); r.c2:SetWidth(40)
        r.c3 = Text(r, NARROW, 13, C.text, "RIGHT"); r.c3:SetPoint("RIGHT", -10, 0); r.c3:SetWidth(40)
        r:EnableMouse(true)
        r:SetScript("OnEnter", function(self) if self.player then UI:PlayerTip(self, self.player) end end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.rows[i] = r
    end
    self.empty = Text(p, NARROW, 13, C.muted, "CENTER")
    self.empty:SetPoint("TOP", 0, -236)

    -- You, pinned
    local you = Box(p, { C.blood[1], C.blood[2], C.blood[3], 0.14 }, C.blood)
    you:SetHeight(26)
    you:SetPoint("TOPLEFT", 10, y - 14 - LIST_ROWS * 22 - 6)
    you:SetPoint("TOPRIGHT", -10, y - 14 - LIST_ROWS * 22 - 6)
    you.rank = Text(you, NARROW, 13, C.gold); you.rank:SetPoint("LEFT", 6, 0)
    you.name = Text(you, NARROW, 13); you.name:SetPoint("LEFT", 30, 0); you.name:SetWidth(200)
    you.c1 = Text(you, NARROW, 13, C.text, "RIGHT"); you.c1:SetPoint("RIGHT", -84, 0); you.c1:SetWidth(40)
    you.c2 = Text(you, NARROW, 13, C.text, "RIGHT"); you.c2:SetPoint("RIGHT", -44, 0); you.c2:SetWidth(40)
    you.c3 = Text(you, NARROW, 13, C.text, "RIGHT"); you.c3:SetPoint("RIGHT", -4, 0); you.c3:SetWidth(40)
    self.you = you

    -- Recent kills
    local fy = y - 14 - LIST_ROWS * 22 - 44
    Rule(p, fy)
    local fh = Text(p, FRIZ, 13, C.gold); fh:SetPoint("TOPLEFT", 12, fy - 8); fh:SetText("Recent kills")
    local fs = Text(p, NARROW, 11, C.muted, "RIGHT"); fs:SetPoint("TOPRIGHT", -12, fy - 10); fs:SetText("guild-wide")
    self.hotZone = fs
    self.feed = {}
    for i = 1, FEED_ROWS do
        local ly = fy - 28 - (i - 1) * 16
        local left = Text(p, NARROW, 12); left:SetPoint("TOPLEFT", 12, ly); left:SetWidth(270)
        local zone = Text(p, NARROW, 12, C.muted, "RIGHT"); zone:SetPoint("TOPRIGHT", -12, ly); zone:SetWidth(100)
        self.feed[i] = { left = left, zone = zone }
    end
end

-- How many times this killer has killed this victim today, counting this entry and older ones
local function RepeatCount(feed, i)
    local e = feed[i]
    local day, n = BB.DayOf(e.t), 0
    for j = i, #feed do
        local o = feed[j]
        if BB.DayOf(o.t) ~= day then break end
        if o.killer == e.killer and o.victim == e.victim then n = n + 1 end
    end
    return n
end

-- range, offset, honor for the board on screen (used by the Discord export)
local askedAllTime = 0

function UI:CurrentView()
    local range = self.range or "day"
    return range, range == "week" and weekOffset or range == "day" and viewOffset or 0, self.tab == "honor"
end

function UI:RefreshBoard()
    local day = BB.Today(viewOffset)
    local honorTab = self.tab == "honor"
    local range = self.range or "day"
    local list, title, sub = BB.Boards:View(UI:CurrentView())
    if range == "day" then
        self.dayTitle:SetText(viewOffset == 0 and "Today" or viewOffset == -1 and "Yesterday" or NiceDay(day))
        self.daySub:SetText(NiceDay(day) .. " \194\183 server time")
        self.nextDay:SetAlpha(viewOffset == 0 and 0.4 or 1)
    else
        self.dayTitle:SetText(title)
        self.daySub:SetText(sub)
        self.nextDay:SetAlpha(weekOffset == 0 and 0.4 or 1)
    end
    self.prevDay:SetShown(range ~= "all"); self.nextDay:SetShown(range ~= "all")
    if range == "all" and GetTime() - askedAllTime > 120 then
        askedAllTime = GetTime()
        BB:SafeSync(BB.Comm.RequestBoard, "ALL")
    end
    -- Week tab: This week / All time on the left; Today tab: Kills / Honor across the whole row
    self.rangeToggle:SetShown(range ~= "day")
    self.boardToggle:ClearAllPoints()
    self.boardToggle:SetPoint("TOPRIGHT", self.pages.board, "TOPRIGHT", -12, -46)
    if range == "day" then
        self.boardToggle:SetPoint("TOPLEFT", self.pages.board, "TOPLEFT", 12, -46)
    else
        self.boardToggle:SetPoint("TOPLEFT", self.rangeToggle, "TOPRIGHT", 8, 0)
        self.rangeToggle:Select(self.rangeIndex[range])
    end
    self.boardToggle:Select(honorTab and 2 or 1)
    if range == "day" then
        local zone, n = BB.Boards:HotZone(day)
        self.hotZone:SetText(zone and string.format("hot zone: |cffff8c5a%s|r \194\183 %d", zone, n) or "guild-wide")
    else
        self.hotZone:SetText("guild-wide")
    end
    local function Cols(e)
        if honorTab then return e.hn, e.hkb, e.hk end
        return e.kb, e.hk, e.as
    end
    self.colHeads[1]:SetText(honorTab and "Honor" or "KBs")
    self.colHeads[2]:SetText(honorTab and "H.KBs" or "HKs")
    self.colHeads[3]:SetText(honorTab and "HKs" or "Asst")

    for rank = 1, 3 do
        local c, e = self.cards[rank], list[rank]
        c.player = e and e.name
        if e then
            local v1, v2, v3 = Cols(e)
            c.name:SetText(ClassName(e.name))
            c.value:SetText(v1)
            c.sub:SetText(honorTab and string.format("honor \194\183 %d HKs", v3) or string.format("KBs \194\183 %d asst", v3))
        else
            c.name:SetText(MUTED_HEX .. "\226\128\148|r"); c.value:SetText(""); c.sub:SetText("")
        end
    end

    local top = list[1] and (Cols(list[1])) or 0
    for i = 1, LIST_ROWS do
        local r, e = self.rows[i], list[i + 3]
        r.player = e and e.name
        if e then
            local v1, v2, v3 = Cols(e)
            r.rank:SetText(i + 3)
            r.name:SetText(ClassName(e.name))
            local nw = r.name.GetUnboundedStringWidth and r.name:GetUnboundedStringWidth() or r.name:GetStringWidth()
            r.name:SetWidth(math.min(nw + 2, 170))
            local w = top > 0 and math.floor(70 * v1 / top) or 0
            r.bar:SetWidth(math.max(w, 1)); r.bar:SetShown(w > 0)
            r.c1:SetText(v1); r.c2:SetText(v2); r.c3:SetText(v3)
            r:Show()
        else
            r:Hide()
        end
    end
    local period = range == "day" and "this day" or range == "week" and "this week" or "anyone yet"
    self.empty:SetText(#list == 0 and (honorTab and ("No kill honor recorded for " .. period .. ".")
        or ("No kills recorded for " .. period .. ".")) or "")

    -- Pinned row for me
    local me, mine, myRank = BB.Me(), nil, nil
    for i, e in ipairs(list) do if e.name == me then mine, myRank = e, i break end end
    local you = self.you
    if mine then
        local v1, v2, v3 = Cols(mine)
        you.rank:SetText(myRank); you.c1:SetText(v1); you.c2:SetText(v2); you.c3:SetText(v3)
        you.name:SetText("You \194\183 " .. ClassName(me))
    else
        you.rank:SetText("\226\128\148"); you.c1:SetText(""); you.c2:SetText(""); you.c3:SetText("")
        you.name:SetText("You \194\183 " .. ClassName(me) .. MUTED_HEX .. "  not on this board yet|r")
    end

    -- Feed
    local feed = BB.db.feed
    for i = 1, FEED_ROWS do
        local row, e = self.feed[i], feed[i]
        if e then
            local lvl = e.level and (e.level > 0 and (" " .. MUTED_HEX .. e.level .. "|r") or (" " .. MUTED_HEX .. "??|r")) or ""
            local n = RepeatCount(feed, i)
            local rep = n >= 2 and (" " .. BLOODTXT_HEX .. "\195\151" .. n .. "|r") or ""
            row.left:SetText(string.format("%s%s|r  %s %skilled|r %s%s%s", MUTED_HEX, BB.ClockOf(e.t),
                ClassName(e.killer), MUTED_HEX, BB.Colorize(e.victim, e.class), lvl, rep))
            row.zone:SetText(e.zone or "")
        else
            row.left:SetText(i == 1 and (MUTED_HEX .. "Nothing yet.|r") or "")
            row.zone:SetText("")
        end
    end
end

-------------------------------------------------------------------------------
-- Stats tab
-------------------------------------------------------------------------------

local TILES = { "KILLING BLOWS", "HONOR KILLS", "ASSISTS", "DEATHS", "K / D", "KILL HONOR" }
local MAX_CHIPS = 9

function UI:BuildStats(p)
    local t = Text(p, FRIZ, 15, { 0.94, 0.89, 0.78 })
    t:SetPoint("TOPLEFT", 12, -12)
    t:SetText("My PvP stats")
    self.statsMode = 1
    self.statsToggle = Segmented(p, { "Today", "Lifetime" }, function(i) UI.statsMode = i; UI:Refresh() end)
    self.statsToggle:SetSize(140, 24)
    self.statsToggle:SetPoint("TOPRIGHT", -12, -9)

    self.tiles = {}
    local tw = (W - 4 - 24 - 16) / 3
    for i, label in ipairs(TILES) do
        local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
        local tile = Box(p, C.panel, C.line)
        tile:SetSize(tw, 60)
        tile:SetPoint("TOPLEFT", 12 + col * (tw + 8), -44 - row * 68)
        tile.label = Text(tile, NARROW, 11, C.muted); tile.label:SetPoint("TOPLEFT", 9, -7); tile.label:SetText(label)
        tile.value = Text(tile, FRIZ, 22, { 0.94, 0.89, 0.78 }); tile.value:SetPoint("TOPLEFT", 9, -20)
        tile.sub = Text(tile, NARROW, 11, C.muted); tile.sub:SetPoint("BOTTOMLEFT", 9, 6)
        self.tiles[i] = tile
    end

    -- Earned today
    local ey = -186
    local eh = Text(p, FRIZ, 13, C.gold); eh:SetPoint("TOPLEFT", 12, ey); eh:SetText("Earned today")
    self.streakText = Text(p, NARROW, 11, C.muted, "RIGHT"); self.streakText:SetPoint("TOPRIGHT", -12, ey - 2)
    self.chipArea = { x = 12, y = ey - 20, w = W - 4 - 24 }
    self.chips = {}
    for i = 1, MAX_CHIPS do
        local c = Box(p, { 0.141, 0.110, 0.090, 1 }, C.border)
        c:SetHeight(20)
        c.text = Text(c, NARROW, 12, C.text, "CENTER"); c.text:SetPoint("CENTER", 0, 0)
        c:Hide()
        self.chips[i] = c
    end
    self.noChips = Text(p, NARROW, 12, C.muted)
    self.noChips:SetPoint("TOPLEFT", 12, ey - 23)
    self.noChips:SetText("Nothing yet today. Go make some noise.")

    -- Favorite victims / Killed me most
    local cy = -260
    local cw = (W - 4 - 24 - 8) / 2
    local function ListCard(x, title)
        local c = Box(p, { 0.090, 0.071, 0.059, 1 }, C.line)
        c:SetSize(cw, 98)
        c:SetPoint("TOPLEFT", x, cy)
        local h = Text(c, FRIZ, 13, C.gold); h:SetPoint("TOPLEFT", 10, -8); h:SetText(title)
        c.lines = {}
        for i = 1, 4 do
            local name = Text(c, NARROW, 12); name:SetPoint("TOPLEFT", 10, -28 - (i - 1) * 16); name:SetWidth(cw - 50)
            local count = Text(c, NARROW, 12, C.gold, "RIGHT"); count:SetPoint("TOPRIGHT", -10, -28 - (i - 1) * 16)
            c.lines[i] = { name = name, count = count }
        end
        return c
    end
    self.victimCard = ListCard(12, "Favorite victims")
    self.killerCard = ListCard(12 + cw + 8, "Killed me most")

    -- Recent deaths
    local dy = cy - 112
    Rule(p, dy)
    local dh = Text(p, FRIZ, 13, C.gold); dh:SetPoint("TOPLEFT", 12, dy - 8); dh:SetText("Recent deaths")
    self.deathLines = {}
    for i = 1, 5 do
        local ly = dy - 28 - (i - 1) * 16
        local left = Text(p, NARROW, 12); left:SetPoint("TOPLEFT", 12, ly); left:SetWidth(270)
        local zone = Text(p, NARROW, 12, C.muted, "RIGHT"); zone:SetPoint("TOPRIGHT", -12, ly); zone:SetWidth(100)
        self.deathLines[i] = { left = left, zone = zone }
    end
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

local REPEAT_KEYS = { bully = true, spawncamper = true, landlord = true }

function UI:RefreshStats()
    local db, L = BB.db, BB.db.lifetime
    local lifetime = self.statsMode == 2
    self.statsToggle:Select(self.statsMode)
    local kb, hk, as = BB:MyToday()
    local honor = (db.honor or {})[BB.Today()] or 0
    local deaths = BB:DeathsToday()
    local function kd(k, d)
        if d == 0 then return k > 0 and tostring(k) or "\226\128\148" end
        return string.format("%.1f", k / d)
    end
    local today = { kb, hk, as, deaths, kd(kb, deaths), honor }
    local life = { L.kb or 0, L.hk or 0, L.as or 0, L.deaths or 0, kd(L.kb or 0, L.deaths or 0), L.honor or 0 }
    for i, tile in ipairs(self.tiles) do
        local big, small = today[i], life[i]
        if lifetime then big, small = life[i], today[i] end
        tile.value:SetText(BreakUpLargeNumbers and type(big) == "number" and BreakUpLargeNumbers(big) or tostring(big))
        tile.value:SetTextColor(unpack(i == 5 and C.gold or { 0.94, 0.89, 0.78 }))
        tile.sub:SetText(tostring(small) .. (lifetime and " today" or " lifetime"))
    end
    self.streakText:SetText(string.format("streak %d \194\183 best %d", db.streak or 0, db.bestStreak or 0))

    -- Chips for today's callouts, wrapped into rows
    local earned = (db.achToday and db.achToday.day == BB.Today()) and db.achToday.list or {}
    local area, x, y = self.chipArea, 0, 0
    local shown = 0
    for i, c in ipairs(self.chips) do
        local a = earned[i]
        if a and y > -50 then
            local label = a.text:gsub("!$", "")
            if REPEAT_KEYS[a.key] and a.detail then
                local who = a.detail:match("on (.-) today")
                if who then label = label .. " \194\183 " .. who end
            elseif a.n > 1 then
                label = label .. " \195\151" .. a.n
            end
            c.text:SetText(label)
            local cw = c.text:GetStringWidth() + 18
            if x > 0 and x + cw > area.w then x, y = 0, y - 26 end
            if y > -50 then
                c:SetWidth(cw)
                c:ClearAllPoints()
                c:SetPoint("TOPLEFT", self.pages.stats, "TOPLEFT", area.x + x, area.y + y)
                if a.key == "firstblood" then
                    c:SetBackdropBorderColor(unpack(C.goldB)); c.text:SetTextColor(unpack(C.gold))
                elseif REPEAT_KEYS[a.key] then
                    c:SetBackdropBorderColor(unpack(C.blood)); c.text:SetTextColor(1, 0.60, 0.54)
                else
                    c:SetBackdropBorderColor(unpack(C.border)); c.text:SetTextColor(unpack(C.text))
                end
                c:Show()
                x = x + cw + 6
                shown = shown + 1
            else
                c:Hide()
            end
        else
            c:Hide()
        end
    end
    self.noChips:SetShown(shown == 0)

    local function FillCard(card, list, hex, empty)
        for i, line in ipairs(card.lines) do
            local e = list[i]
            if e then
                line.name:SetText(BB.Colorize(e.name, e.class))
                line.count:SetText(hex .. "\195\151" .. e.count .. "|r")
            else
                line.name:SetText(i == 1 and (MUTED_HEX .. empty .. "|r") or "")
                line.count:SetText("")
            end
        end
    end
    FillCard(self.victimCard, Top(db.log, "victim", "class", function(e) return not e.assist end), GOLD_HEX, "No killing blows yet.")
    FillCard(self.killerCard, Top(db.deaths, "killer", "class"), "|cffff6a5a", "No PvP deaths yet.")

    for i, line in ipairs(self.deathLines) do
        local d = (db.deaths or {})[i]
        if d then
            line.left:SetText(string.format("%s%s|r  %s", MUTED_HEX, BB.ClockOf(d.t), BB.Colorize(d.killer, d.class)))
            line.zone:SetText(d.zone or "")
        else
            line.left:SetText(i == 1 and (MUTED_HEX .. "None yet.|r") or "")
            line.zone:SetText("")
        end
    end
end

-------------------------------------------------------------------------------
-- Settings tab
-------------------------------------------------------------------------------

local RATES = { 0, 15, 30, 60, 120 }
local KEEP = { 7, 14, 30, 60, 90 }

local function NextIn(list, cur)
    for i, v in ipairs(list) do if v == cur then return list[i % #list + 1] end end
    return list[1]
end

local function Flag(key, default)
    return function()
        local v = BB.db.settings[key]
        if v == nil then return default end
        return v ~= false
    end
end
local function SetFlag(key, label)
    return function(on)
        BB.db.settings[key] = on and true or false
        BB:Print("%s: %s", label, on and "|cff00ff00on|r" or "|cffff0000off|r")
    end
end

local GROUPS = {
    { title = "Announcements", options = {
        { label = "Guild chat", get = Flag("guildChat", true), set = function(on) BB:SetGuildChat(on) end,
          buttons = {
            { label = "Kill lines", tip = "Write your own kill posts, or pick which built-in ones are used",
              click = function() BB.LinesEditor:Show("kill") end },
            { label = function()
                local r = BB.db.settings.guildRate or 30
                return r > 0 and ("Every " .. r .. "s") or "Every fight"
              end, tip = "At most one guild announcement this often. Click to change.",
              click = function() BB:SetGuildRate(NextIn(RATES, BB.db.settings.guildRate or 30)) end },
            { label = "Test", tip = "Send a test line to guild chat", click = function() SlashCmdList.BLOODBOARD("testchat") end },
          } },
        { label = "Party / raid chat", get = Flag("groupChat", true), set = function(on) BB:SetGroupChat(on) end },
        { label = "Welcome back yesterday's top killer", get = Flag("welcomeTop", true), set = SetFlag("welcomeTop", "Top killer welcome"),
          buttons = { { label = "Lines", tip = "Edit the welcome lines", click = function() BB.LinesEditor:Show("welcome") end } } },
        { label = "Only my killing blows", get = Flag("kbOnly", true), set = function(on) BB:SetKBOnly(on) end },
        { label = "Honor mode", sub = "only kills that give honor", get = Flag("honorOnly", false),
          set = function(on) BB:SetHonorOnly(on) end },
        { label = "Self-roasts on Bully / Camper / Landlord", get = Flag("roast", true), set = function(on) BB:SetRoast(on) end,
          buttons = { { label = "Lines", tip = "Edit the roast lines",
                        click = function() BB.LinesEditor:Show("bully") end } } },
    } },
    { title = "Alerts", options = {
        { label = "Voice-over for streaks and multi-kills", get = Flag("achVoice", true), set = SetFlag("achVoice", "Achievement voice-over"),
          buttons = { { label = function() return BB.Voice:Current().name end,
                        tip = "Voice pack for the callouts. Click for the next one; packs are add-ons named Bloodboard_Voice_...",
                        click = function()
                            local p = BB.Voice:Cycle()
                            if p then BB:Print("Voice pack: %s", BB.Voice:Describe(p)) end
                        end },
                      { label = "Test", tip = "Play a sample callout", click = function() BB.Ach:Test() end } } },
        { label = "Callouts on screen", get = Flag("achScreen", true), set = SetFlag("achScreen", "On-screen callouts") },
        { label = "Eye when enemies target me", get = Flag("targetWarn", true), set = function(on) BB.Targeted:SetEnabled(on) end,
          buttons = { { label = function() return BB.db.settings.eyeUnlocked and "Lock" or "Move" end,
                        tip = "Move the eye, then lock it in place",
                        click = function() BB.Targeted:Command(BB.db.settings.eyeUnlocked and "lock" or "move") end } } },
        { label = "Soft ping with the eye", get = Flag("targetSound", true), set = SetFlag("targetSound", "Targeted warning sound") },
        { label = "Kill flash", sub = "red pulse on a killing blow", get = Flag("killFlash", true), set = SetFlag("killFlash", "Kill flash"),
          buttons = { { label = "Test", tip = "Show the kill flash", click = function()
              local was = BB.db.settings.killFlash; BB.db.settings.killFlash = true; BB.Flash:Play(); BB.db.settings.killFlash = was
          end } } },
        { label = "Bounty & nemesis alerts", get = Flag("huntAlerts", true), set = SetFlag("huntAlerts", "Bounty and nemesis alerts") },
    } },
    { title = "Board & data", options = {
        { label = "Share my kills with the guild", get = Flag("shareKills", true), set = SetFlag("shareKills", "Sharing kills with guild") },
        { label = "Show yesterday's winners on login", get = Flag("dailyRecap", true), set = SetFlag("dailyRecap", "Daily recap on login") },
        { label = "Minimap button", get = Flag("minimap", true), set = function(on) BB.Minimap:SetShown(on) end },
        { label = "Keep history", noCheck = true,
          buttons = { { label = function() return (BB.db.settings.keepDays or 30) .. " days" end,
                        tip = "How many days of boards to keep. Click to change.",
                        click = function()
                            BB.db.settings.keepDays = NextIn(KEEP, BB.db.settings.keepDays or 30)
                            viewOffset = math.max(viewOffset, -(BB.db.settings.keepDays - 1))
                            BB:Print("Keeping %d days of boards.", BB.db.settings.keepDays)
                        end } } },
    } },
}

function UI:BuildSettings(p)
    self.optionRows = {}
    local y = -10
    for _, g in ipairs(GROUPS) do
        local h = 32 + #g.options * 24 + 6
        local card = Box(p, { 0.090, 0.071, 0.059, 1 }, C.line)
        card:SetPoint("TOPLEFT", 12, y)
        card:SetPoint("TOPRIGHT", -12, y)
        card:SetHeight(h)
        local title = Text(card, FRIZ, 13, C.gold); title:SetPoint("TOPLEFT", 10, -9); title:SetText(g.title)
        for i, o in ipairs(g.options) do
            local row = CreateFrame("Button", nil, card)
            row:SetHeight(24)
            row:SetPoint("TOPLEFT", 6, -28 - (i - 1) * 24)
            row:SetPoint("TOPRIGHT", -6, -28 - (i - 1) * 24)
            local label = Text(row, NARROW, 13)
            if not o.noCheck then
                row.check = Check(row)
                row.check:SetPoint("LEFT", 4, 0)
                label:SetPoint("LEFT", row.check, "RIGHT", 8, 0)
                local function Toggle() o.set(not o.get()); UI:Refresh() end
                row.check:SetScript("OnClick", Toggle)
                row:SetScript("OnClick", Toggle)
            else
                label:SetPoint("LEFT", 28, 0)
            end
            label:SetText(o.label .. (o.sub and ("  " .. MUTED_HEX .. "\194\183 " .. o.sub .. "|r") or ""))
            row.buttons = {}
            local anchor
            for j = #(o.buttons or {}), 1, -1 do
                local bd = o.buttons[j]
                local b = SmallButton(row, type(bd.label) == "function" and bd.label() or bd.label, function()
                    bd.click(); UI:Refresh()
                end)
                if anchor then b:SetPoint("RIGHT", anchor, "LEFT", -6, 0) else b:SetPoint("RIGHT", -4, 0) end
                if bd.tip then Tip(b, bd.tip) end
                b.def = bd
                anchor = b
                row.buttons[#row.buttons + 1] = b
            end
            row.option = o
            self.optionRows[#self.optionRows + 1] = row
        end
        y = y - h - 10
    end
end

function UI:RefreshSettings()
    for _, row in ipairs(self.optionRows) do
        if row.check then row.check:SetOn(row.option.get()) end
        for _, b in ipairs(row.buttons) do
            if type(b.def.label) == "function" then b:SetLabel(b.def.label()) end
        end
    end
end

-------------------------------------------------------------------------------
-- Guildmate tooltip (board rows and podium cards)
-------------------------------------------------------------------------------

function UI:PlayerTip(owner, name)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(ClassName(name))
    local function Line(label, e)
        if not e then return end
        GameTooltip:AddDoubleLine(label, string.format("%d KBs \194\183 %d HKs \194\183 %d asst \194\183 %s honor",
            e.kb or 0, e.hk or 0, e.as or 0, BreakUpLargeNumbers and BreakUpLargeNumbers(e.hn or 0) or (e.hn or 0)),
            0.66, 0.61, 0.53, 1, 1, 1)
    end
    Line("Today", (BB.db.days[BB.Today()] or {})[name])
    Line("This week", BB.Boards:WeekMap(0)[name])
    local all = BB.Boards:AllTimeMap()[name]
    Line("All time", all)
    if all and (all.best or 0) > 0 then
        GameTooltip:AddDoubleLine("Best kill streak", tostring(all.best), 0.66, 0.61, 0.53, 1, 0.82, 0)
    end
    local collected = 0
    for _, c in ipairs(BB.Hunt and BB.Hunt:Claims() or {}) do if c.killer == name then collected = collected + 1 end end
    if collected > 0 then
        GameTooltip:AddDoubleLine("Bounties collected", tostring(collected), 0.66, 0.61, 0.53, 1, 0.82, 0)
    end
    if name ~= BB.Me() and BB.Comm and BB.Comm.versions then
        local v = BB.Comm.versions[name]
        if v == false then
            GameTooltip:AddLine("Running an older Bloodboard (before 2.0)", 1, 0.4, 0.3)
        elseif v then
            GameTooltip:AddLine("Bloodboard " .. v, 0.5, 0.5, 0.5)
        end
    end
    GameTooltip:Show()
end

-------------------------------------------------------------------------------
-- Bounties tab
-------------------------------------------------------------------------------

local BOUNTY_ROWS, CLAIM_ROWS = 7, 5

function UI:BuildBounties(p)
    local t = Text(p, FRIZ, 15, { 0.94, 0.89, 0.78 })
    t:SetPoint("TOPLEFT", 12, -12)
    t:SetText("Bounties")
    local hint = Text(p, NARROW, 11, C.muted, "RIGHT")
    hint:SetPoint("TOPRIGHT", -12, -15)
    hint:SetText("first guildmate to kill them collects")

    -- Name box + Place + Target
    local boxBg = Box(p, { 0.055, 0.043, 0.035, 1 }, C.border)
    boxBg:SetPoint("TOPLEFT", 12, -38)
    boxBg:SetSize(196, 24)
    local box = CreateFrame("EditBox", nil, boxBg)
    box:SetPoint("TOPLEFT", 8, 0)
    box:SetPoint("BOTTOMRIGHT", -6, 0)
    box:SetAutoFocus(false)
    box:SetFontObject(Font(NARROW, 13))
    box:SetTextColor(unpack(C.text))
    box:SetMaxLetters(40)
    local placeholder = Text(boxBg, NARROW, 13, C.muted)
    placeholder:SetPoint("LEFT", 8, 0)
    placeholder:SetText("Enemy player's name")
    box:SetScript("OnTextChanged", function(self) placeholder:SetShown(self:GetText() == "") end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local function PlaceTyped()
        local name = box:GetText()
        if name and name:match("%S") then
            BB.Hunt:PlaceName(name)
            box:SetText(""); box:ClearFocus()
        end
    end
    box:SetScript("OnEnterPressed", PlaceTyped)
    local place = SmallButton(p, "Place", function() PlaceTyped(); UI:Refresh() end, 56)
    place:SetHeight(24)
    place:SetPoint("LEFT", boxBg, "RIGHT", 6, 0)
    Tip(place, "Put a bounty on the name you typed")
    local target = SmallButton(p, "On my target", function()
        if UnitExists("target") and UnitIsPlayer("target") and UnitCanAttack("player", "target") then
            BB.Hunt:Command("", "")
        else
            BB:Print("Target an enemy player first.")
        end
        UI:Refresh()
    end, 104)
    target:SetHeight(24)
    target:SetPoint("LEFT", place, "RIGHT", 6, 0)

    -- Open bounties
    local oy = -74
    local oh = Text(p, FRIZ, 13, C.gold); oh:SetPoint("TOPLEFT", 12, oy); oh:SetText("Open")
    self.bountyCount = Text(p, NARROW, 11, C.muted, "RIGHT"); self.bountyCount:SetPoint("TOPRIGHT", -12, oy - 2)
    self.bountyRows = {}
    for i = 1, BOUNTY_ROWS do
        local r = CreateFrame("Frame", nil, p)
        r:SetHeight(24)
        r:SetPoint("TOPLEFT", 4, oy - 18 - (i - 1) * 24)
        r:SetPoint("TOPRIGHT", -4, oy - 18 - (i - 1) * 24)
        if i % 2 == 0 then
            local bg = r:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, 0.025)
        end
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetTexture(MEDIA .. "icon")
        r.icon:SetSize(16, 16)
        r.icon:SetPoint("LEFT", 8, 0)
        r.name = Text(r, NARROW, 13); r.name:SetPoint("LEFT", 30, 0); r.name:SetWidth(150)
        r.by = Text(r, NARROW, 12, C.muted); r.by:SetPoint("LEFT", 186, 0); r.by:SetWidth(130)
        r.remove = SmallButton(r, "Remove", function(self) BB.Hunt:Remove(self.victim); UI:Refresh() end, 56)
        r.remove:SetPoint("RIGHT", -6, 0)
        self.bountyRows[i] = r
    end
    self.noBounties = Text(p, NARROW, 12, C.muted)
    self.noBounties:SetPoint("TOPLEFT", 12, oy - 24)
    self.noBounties:SetText("No open bounties. Name someone who's been a problem.")

    -- Collected
    local cy = oy - 18 - BOUNTY_ROWS * 24 - 12
    Rule(p, cy)
    local ch = Text(p, FRIZ, 13, C.gold); ch:SetPoint("TOPLEFT", 12, cy - 8); ch:SetText("Collected")
    self.claimLines = {}
    for i = 1, CLAIM_ROWS do
        local ly = cy - 28 - (i - 1) * 16
        local left = Text(p, NARROW, 12); left:SetPoint("TOPLEFT", 12, ly); left:SetWidth(290)
        local when = Text(p, NARROW, 12, C.muted, "RIGHT"); when:SetPoint("TOPRIGHT", -12, ly); when:SetWidth(80)
        self.claimLines[i] = { left = left, when = when }
    end

    -- Nemesis
    local ny = cy - 28 - CLAIM_ROWS * 16 - 10
    local card = Box(p, { 0.12, 0.05, 0.05, 1 }, { 0.45, 0.12, 0.14, 1 })
    card:SetPoint("TOPLEFT", 12, ny)
    card:SetPoint("TOPRIGHT", -12, ny)
    card:SetHeight(54)
    local skull = card:CreateTexture(nil, "ARTWORK")
    skull:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcon_8")
    skull:SetSize(28, 28)
    skull:SetPoint("LEFT", 10, 0)
    local nt = Text(card, FRIZ, 13, { 1, 0.45, 0.4 }); nt:SetPoint("TOPLEFT", 48, -9); nt:SetText("Your nemesis")
    self.nemesisName = Text(card, NARROW, 14); self.nemesisName:SetPoint("TOPLEFT", 48, -27); self.nemesisName:SetWidth(310)
end

function UI:RefreshBounties()
    local list = BB.Hunt:Active()
    self.bountyCount:SetText(#list == 1 and "1 open" or (#list .. " open"))
    self.noBounties:SetShown(#list == 0)
    local me = BB.Me()
    for i, r in ipairs(self.bountyRows) do
        local e = list[i]
        if e then
            r.name:SetText(BB.Colorize(e.victim, e.class))
            r.by:SetText("by " .. (e.by or "?") .. " \194\183 " .. BB.Hunt.Ago(e.t))
            r.remove.victim = e.victim
            r.remove:SetShown(e.by == me)
            r:Show()
        else
            r:Hide()
        end
    end
    local claims = BB.Hunt:Claims()
    for i, line in ipairs(self.claimLines) do
        local c = claims[i]
        if c then
            line.left:SetText(string.format("%s %scollected|r %s", ClassName(c.killer), MUTED_HEX,
                BB.Colorize(c.victim, BB.db.rivals and BB.db.rivals[c.victim] and BB.db.rivals[c.victim].class)))
            line.when:SetText(BB.Hunt.Ago(c.t))
        else
            line.left:SetText(i == 1 and (MUTED_HEX .. "Nobody has collected a bounty yet.|r") or "")
            line.when:SetText("")
        end
    end
    local name, r = BB:Nemesis()
    if name then
        self.nemesisName:SetText(string.format("%s  %s\194\183 killed you %d \194\183 you killed them %d|r",
            BB.Colorize(name, r.class), MUTED_HEX, r.d or 0, r.k or 0))
    else
        self.nemesisName:SetText(MUTED_HEX .. "Nobody yet. It takes 3 deaths to the same player.|r")
    end
end

-------------------------------------------------------------------------------
-- Lines editor: the chat lines Bloodboard picks from (kill posts, roasts,
-- welcome). Switch built-in lines on/off, add and delete your own.
-------------------------------------------------------------------------------

local LE = {}
BB.LinesEditor = LE
local LE_ROWS = 12
local LE_POOLS = { { "kill", "Kill posts" }, { "bully", "Bully" }, { "spawncamper", "Camper" },
                   { "landlord", "Landlord" }, { "welcome", "Welcome" } }

function LE:Build()
    if self.frame then return end
    local f = CreateFrame("Frame", "BloodboardLinesFrame", UIParent, "BackdropTemplate")
    f:SetSize(540, 500)
    f:SetPoint("CENTER", 0, 20)
    f:SetFrameStrata("DIALOG")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    f:SetClampedToScreen(true)
    Skin(f, C.bg, C.border, 2)
    tinsert(UISpecialFrames, "BloodboardLinesFrame")
    f:Hide()
    self.frame = f

    local title = Text(f, FRIZ, 16, C.gold); title:SetPoint("TOPLEFT", 14, -12); title:SetText("Chat lines")
    local sub = Text(f, NARROW, 12, C.muted); sub:SetPoint("LEFT", title, "RIGHT", 10, -1)
    sub:SetText("Bloodboard picks one at random each time")
    local close = IconButton(f, "Interface\\Buttons\\UI-StopButton", 24, "Close", function() f:Hide() end)
    close:SetPoint("TOPRIGHT", -10, -9)

    local labels = {}
    for i, p in ipairs(LE_POOLS) do labels[i] = p[2] end
    self.poolToggle = Segmented(f, labels, function(i) LE.key = LE_POOLS[i][1]; LE.offset = 0; LE:Refresh() end)
    self.poolToggle:SetPoint("TOPLEFT", 14, -42)
    self.poolToggle:SetPoint("TOPRIGHT", -14, -42)

    self.vars = Text(f, NARROW, 12, C.muted)
    self.vars:SetPoint("TOPLEFT", 14, -74)
    self.vars:SetWidth(512)
    self.vars:SetWordWrap(true)
    self.vars:SetJustifyV("TOP")

    -- Add your own
    local boxBg = Box(f, { 0.055, 0.043, 0.035, 1 }, C.border)
    boxBg:SetPoint("TOPLEFT", 14, -106)
    boxBg:SetSize(452, 26)
    local box = CreateFrame("EditBox", nil, boxBg)
    box:SetPoint("TOPLEFT", 8, 0)
    box:SetPoint("BOTTOMRIGHT", -6, 0)
    box:SetAutoFocus(false)
    box:SetFontObject(Font(NARROW, 13))
    box:SetTextColor(unpack(C.text))
    box:SetMaxLetters(200)
    local placeholder = Text(boxBg, NARROW, 13, C.muted)
    placeholder:SetPoint("LEFT", 8, 0)
    placeholder:SetText("Type your own line, e.g. {victim} got sent home from {zone}. {today}")
    box:SetScript("OnTextChanged", function(self)
        local t = self:GetText()
        placeholder:SetShown(t == "")
        LE.preview:SetText(t ~= "" and ("Preview: " .. BB.Lines:Preview(LE.key, t)) or "")
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    local function AddTyped()
        local ok, err = BB.Lines:Add(LE.key, box:GetText())
        if ok then box:SetText(""); box:ClearFocus(); LE.offset = 9999; LE:Refresh()
        else BB:Print(err) end
    end
    box:SetScript("OnEnterPressed", AddTyped)
    local add = SmallButton(f, "Add", AddTyped, 56)
    add:SetHeight(26)
    add:SetPoint("LEFT", boxBg, "RIGHT", 8, 0)
    self.box = box
    self.preview = Text(f, NARROW, 12, { 0.75, 0.9, 0.75 })
    self.preview:SetPoint("TOPLEFT", 16, -138)
    self.preview:SetWidth(508)

    -- The list
    local listTop = -160
    self.count = Text(f, NARROW, 11, C.muted, "RIGHT"); self.count:SetPoint("TOPRIGHT", -14, listTop + 2)
    self.rows = {}
    for i = 1, LE_ROWS do
        local r = CreateFrame("Frame", nil, f)
        r:SetHeight(24)
        r:SetPoint("TOPLEFT", 8, listTop - 12 - (i - 1) * 24)
        r:SetPoint("TOPRIGHT", -8, listTop - 12 - (i - 1) * 24)
        if i % 2 == 0 then
            local bg = r:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, 0.025)
        end
        r.check = Check(r)
        r.check:SetPoint("LEFT", 6, 0)
        r.check:SetScript("OnClick", function(self)
            local e = self:GetParent().entry
            if e and e.builtIn then BB.Lines:SetBuiltIn(LE.key, e.index, not e.on); LE:Refresh() end
        end)
        r.text = Text(r, NARROW, 13); r.text:SetPoint("LEFT", 30, 0); r.text:SetWidth(426)
        r.del = SmallButton(r, "Delete", function(self)
            local e = self:GetParent().entry
            if e and not e.builtIn then BB.Lines:DeleteCustom(LE.key, e.index); LE:Refresh() end
        end, 56)
        r.del:SetPoint("RIGHT", -6, 0)
        r:EnableMouse(true)
        r:SetScript("OnEnter", function(self)
            if not self.entry then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
            GameTooltip:AddLine(self.entry.builtIn and "Built-in line" or "Your line", 1, 0.82, 0)
            GameTooltip:AddLine(self.entry.text, 1, 1, 1, true)
            GameTooltip:AddLine(BB.Lines:Preview(LE.key, self.entry.text), 0.75, 0.9, 0.75, true)
            GameTooltip:Show()
        end)
        r:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.rows[i] = r
    end
    f:EnableMouseWheel(true)
    f:SetScript("OnMouseWheel", function(_, delta)
        LE.offset = math.max(0, (LE.offset or 0) - delta * 3); LE:Refresh()
    end)

    -- Footer
    local test = SmallButton(f, "Preview a random line", function() BB.Lines:Command(LE.key, "test", "", "") end)
    test:SetHeight(24); test:SetPoint("BOTTOMLEFT", 14, 12)
    local restore = SmallButton(f, "Turn built-ins back on", function() BB.Lines:Restore(LE.key); LE:Refresh() end)
    restore:SetHeight(24); restore:SetPoint("LEFT", test, "RIGHT", 8, 0)
    local mine = SmallButton(f, "Use only my lines", function()
        if #BB.Lines:Store(LE.key).custom == 0 then BB:Print("Add a line of your own first.") return end
        BB.Lines:OnlyMine(LE.key); LE:Refresh()
    end)
    mine:SetHeight(24); mine:SetPoint("LEFT", restore, "RIGHT", 8, 0)
    self.scrollHint = Text(f, NARROW, 11, C.muted, "RIGHT"); self.scrollHint:SetPoint("BOTTOMRIGHT", -14, 18)
end

function LE:Refresh()
    if not (self.frame and self.frame:IsShown()) then return end
    local key = self.key or "kill"
    for i, p in ipairs(LE_POOLS) do if p[1] == key then self.poolToggle:Select(i) end end
    local def = BB.Lines:Get(key)
    self.vars:SetText("Placeholders: " .. (def.vars or ""))
    local all = BB.Lines:All(key)
    local maxOff = math.max(0, #all - LE_ROWS)
    self.offset = math.min(self.offset or 0, maxOff)
    self.count:SetText(string.format("%d lines \194\183 %d in use", #all, #BB.Lines:Pool(key)))
    self.scrollHint:SetText(#all > LE_ROWS and "scroll for more" or "")
    for i, r in ipairs(self.rows) do
        local e = all[i + self.offset]
        r.entry = e
        if e then
            r.text:SetText(e.text)
            if e.builtIn then
                r.check:Show(); r.check:SetOn(e.on); r.del:Hide()
                r.text:SetTextColor(unpack(e.on and C.text or { 0.45, 0.42, 0.38 }))
            else
                r.check:Hide(); r.del:Show()
                r.text:SetTextColor(0.55, 1, 0.55)
            end
            r:Show()
        else
            r:Hide()
        end
    end
end

function LE:Show(key)
    self:Build()
    self.key = key or self.key or "kill"
    self.offset = 0
    self.frame:Show()
    self:Refresh()
end

-------------------------------------------------------------------------------
-- Refresh / open
-------------------------------------------------------------------------------

function UI:Refresh()
    if not (self.frame and self.frame:IsShown()) then return end
    if self.page == "week" or self.page == "day" then self:RefreshBoard()
    elseif self.page == "stats" then self:RefreshStats()
    elseif self.page == "bounties" then self:RefreshBounties()
    else self:RefreshSettings() end
    self:RefreshStatus()
end

-- /bboard stats opens the window on the Stats tab (or closes it if already there)
function UI:ToggleStats()
    self:Build()
    if self.frame:IsShown() and self.page == "stats" then self.frame:Hide() return end
    self.page = "stats"
    if self.frame:IsShown() then self:ShowPage("stats") else self.frame:Show() end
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
