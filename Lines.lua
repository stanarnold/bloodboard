-- Line pools: the chat lines Bloodboard picks from at random. Each pool has
-- built-in lines (which can be switched off one by one) plus the player's own.
-- Pools: kill (guild/party kill posts), bully / spawncamper / landlord (repeat-
-- kill roasts) and welcome (greeting yesterday's top killer).
--
-- Lines are templates; {placeholders} are filled when the line is posted.
-- Edit them in the Lines editor (Settings tab) or with /bboard lines.

local _, ns = ...
local BB = ns.BB
local Lines = {}
BB.Lines = Lines

local pools, order = {}, {}

-- def = { title, defaults = {...}, vars = "help text", sample = {placeholder values for previews},
--         store = function() return { custom = {}, off = {} } end (optional) }
function Lines:Register(key, def)
    if not pools[key] then order[#order + 1] = key end
    def.key = key
    pools[key] = def
end

function Lines:Keys() return order end
function Lines:Get(key) return pools[key] end

-- My edits for a pool: { custom = { "line", ... }, off = { [builtInIndex] = true } }
function Lines:Store(key)
    local p = pools[key]
    if p and p.store then return p.store() end
    BB.db.lines = BB.db.lines or {}
    local s = BB.db.lines[key] or {}
    s.custom = s.custom or {}
    s.off = s.off or {}
    BB.db.lines[key] = s
    return s
end

-- Every line with its state: { text, builtIn, index (built-in number), on }
function Lines:All(key)
    local p, s, out = pools[key], self:Store(key), {}
    for i, line in ipairs(p.defaults) do
        out[#out + 1] = { text = line, builtIn = true, index = i, on = not s.off[i] }
    end
    for i, line in ipairs(s.custom) do
        out[#out + 1] = { text = line, builtIn = false, index = i, on = true }
    end
    return out
end

-- The lines in use right now
function Lines:Pool(key)
    local list = {}
    for _, e in ipairs(self:All(key)) do if e.on then list[#list + 1] = e.text end end
    return list
end

function Lines:Fill(text, vars)
    return (text:gsub("{(%a+)}", function(k)
        local v = vars[k]
        if v == nil then return nil end
        return tostring(v)
    end))
end

-- A random line in use, filled in; nil when the pool is empty
function Lines:Pick(key, vars)
    local list = self:Pool(key)
    if #list == 0 then return nil end
    return self:Fill(list[math.random(#list)], vars)
end

function Lines:Preview(key, text)
    local p = pools[key]
    return self:Fill(text, p.sample or {})
end

function Lines:Add(key, text)
    text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return false, "The line is empty." end
    if #text > 200 then return false, "That line is too long for chat. Keep it under 200 characters." end
    local s = self:Store(key)
    s.custom[#s.custom + 1] = text
    return true
end

function Lines:SetBuiltIn(key, index, on)
    self:Store(key).off[index] = (not on) or nil
end

function Lines:DeleteCustom(key, index)
    table.remove(self:Store(key).custom, index)
end

function Lines:Restore(key)
    wipe(self:Store(key).off)
end

-- Switch every built-in line off, so only my own lines are used
function Lines:OnlyMine(key)
    local s = self:Store(key)
    for i in ipairs(pools[key].defaults) do s.off[i] = true end
end

-------------------------------------------------------------------------------
-- Kill posts
-------------------------------------------------------------------------------

Lines:Register("kill", {
    title = "Kill posts",
    vars = "{victim} {who} (name, level, class) {zone} {today} (your count) {kb} {hk} {honor} {times} (kills on them today) {me}",
    defaults = {
        "Killed {who} in {zone}. {today}",
        "{who} just got deleted in {zone}. {today}",
        "Another one down: {who} in {zone}. {today}",
        "{who} found out the hard way in {zone}. {today}",
        "Sent {who} back to the graveyard from {zone}. {today}",
        "{zone} claims another: {who}. {today}",
        "{victim} won't be questing in {zone} for a minute. {today}",
        "Rest in pieces, {who}. {zone}. {today}",
        "Tagged {who} in {zone}. Next. {today}",
        "{who} tried their luck in {zone}. It ran out. {today}",
    },
    sample = { victim = "Ma Luchona", who = "Ma Luchona (58 Rogue)", zone = "Hillsbrad Foothills",
               today = "3 killing blows today.", kb = 3, hk = 4, honor = 120, times = 2, me = "You" },
})

-------------------------------------------------------------------------------
-- Repeat-kill roasts (built-in lines live in Core; edits stay in db.roasts)
-------------------------------------------------------------------------------

for _, tier in ipairs({ "bully", "spawncamper", "landlord" }) do
    local n = tier == "bully" and 5 or tier == "spawncamper" and 10 or 20
    Lines:Register(tier, {
        title = "Roast: " .. BB.ROAST_LABEL[tier],
        vars = "{me} {victim} {n} (kills on them today) {nth} (\"" .. n .. "th\")",
        defaults = BB.ROASTS[tier],
        sample = { me = "You", victim = "Brolly Dragonball", n = n, nth = BB.Ordinal(n) },
        store = function()
            local r = BB.RoastEdits()
            return { custom = r.custom[tier], off = r.off[tier] }
        end,
    })
end

-------------------------------------------------------------------------------
-- /bboard lines <pool> list | add <text> | remove <#> | restore | mine | test
-------------------------------------------------------------------------------

local ALIASES = { kill = "kill", kills = "kill", post = "kill", posts = "kill",
    bully = "bully", ["5"] = "bully", camper = "spawncamper", spawn = "spawncamper", spawncamper = "spawncamper",
    ["10"] = "spawncamper", landlord = "landlord", ["20"] = "landlord", welcome = "welcome", champ = "welcome" }
Lines.ALIASES = ALIASES

function Lines:Command(poolWord, sub, rest, rawRest, cmdName)
    local key = ALIASES[poolWord or ""]
    cmdName = cmdName or "/bboard lines"
    if not key or not pools[key] then
        BB:Print("Chat lines (pools: kill, bully, camper, landlord, welcome). The Lines editor in Settings does all of this too.")
        print("  " .. cmdName .. " <pool> list          - show the lines with their numbers")
        print("  " .. cmdName .. " <pool> add <text>    - add your own line")
        print("  " .. cmdName .. " <pool> remove <#>    - switch a built-in line off, or delete one of yours")
        print("  " .. cmdName .. " <pool> restore       - switch all built-in lines back on")
        print("  " .. cmdName .. " <pool> mine          - use only your own lines")
        print("  " .. cmdName .. " <pool> test          - preview a random line (only you see it)")
        return
    end
    local p = pools[key]
    local all = self:All(key)
    if sub == "" or sub == "list" then
        BB:Print("%s (%d in use). Placeholders: %s", p.title, #self:Pool(key), p.vars or "")
        for i, e in ipairs(all) do
            local color = not e.on and "|cff666666(off) " or e.builtIn and "|cffffffff" or "|cff80ff80"
            print(string.format("  %s%d. %s|r", color, i, e.text))
        end
    elseif sub == "add" then
        local ok, err = self:Add(key, rawRest)
        if not ok then BB:Print(err) return end
        BB:Print("Added as #%d. Preview: %s", #all + 1, self:Preview(key, rawRest))
    elseif sub == "remove" or sub == "delete" or sub == "off" then
        local n, e = tonumber(rest), nil
        e = n and all[n]
        if not e then BB:Print("No line #%s. Use list to see the numbers.", tostring(rest)) return end
        if e.builtIn then
            self:SetBuiltIn(key, e.index, false)
            BB:Print("Built-in line #%d switched off. restore brings it back.", n)
        else
            self:DeleteCustom(key, e.index)
            BB:Print("Your line #%d deleted.", n)
        end
    elseif sub == "on" then
        local n = tonumber(rest)
        local e = n and all[n]
        if e and e.builtIn then self:SetBuiltIn(key, e.index, true); BB:Print("Built-in line #%d switched on.", n) end
    elseif sub == "restore" then
        self:Restore(key)
        BB:Print("All built-in %s lines are back on. Your own lines are unchanged.", p.title)
    elseif sub == "mine" then
        if #self:Store(key).custom == 0 then BB:Print("Add a line of your own first.") return end
        self:OnlyMine(key)
        BB:Print("%s: only your own lines are used now. restore brings the built-in ones back.", p.title)
    elseif sub == "test" then
        local list = self:Pool(key)
        if #list == 0 then BB:Print("No lines in use for %s.", p.title) return end
        BB:Print("Preview: %s", self:Preview(key, list[math.random(#list)]))
    else
        self:Command(nil)
    end
    if BB.LinesEditor and BB.LinesEditor.Refresh then BB.LinesEditor:Refresh() end
end
