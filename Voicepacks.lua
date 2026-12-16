-- Bloodboard voice packs: which sound files speak the callouts.
--
-- A voice pack is a small add-on of its own (Bloodboard_Voice_<Name>) that holds
-- the sound files and registers them here. Keeping packs out of the Bloodboard
-- folder means an update never wipes them, and anyone can share one.
-- VOICEPACKS.md in the repository explains how to make one; the template is in
-- voicepacks/template.
--
-- A pack registers with:
--
--   Bloodboard.RegisterVoicepack({
--       id     = "arena",                      -- unique, lowercase, no spaces
--       name   = "Arena Announcer",            -- shown in Settings and chat
--       author = "Sadboize",                   -- optional
--       path   = "Interface\\AddOns\\Bloodboard_Voice_Arena\\Sounds\\",
--       cry    = false,                        -- optional: skip the orc battle cry
--       files  = {                             -- optional, see below
--           doublekill = "double.ogg",
--           godlike    = { "godlike1.ogg", "godlike2.ogg" },   -- picked at random
--       },
--   })
--
-- Without files, Bloodboard looks for <callout>.ogg, then <callout>.mp3, in path.
-- A callout the pack doesn't have is read by text-to-speech instead.

local _, ns = ...
local BB = ns.BB
local Voice = {}
BB.Voice = Voice

local packs, order = {}, {}

-- Built in: text-to-speech only, and the old Bloodboard\Sounds folder
local LEGACY = "sounds"

local function Add(pack)
    if not packs[pack.id] then order[#order + 1] = pack.id end
    packs[pack.id] = pack
end

Add({ id = "tts", name = "Text-to-speech", builtin = true, noFiles = true })
Add({ id = LEGACY, name = "Sounds folder", builtin = true,
      path = "Interface\\AddOns\\Bloodboard\\Sounds\\" })

-- Bloodboard.RegisterVoicepack(pack) from a voice pack add-on.
-- Also accepts Bloodboard:RegisterVoicepack(pack).
function BB.RegisterVoicepack(a, b)
    local pack = (a == BB) and b or a
    if type(pack) ~= "table" then return false end
    local id = type(pack.id) == "string" and pack.id:lower():gsub("[^%w_%-]", "") or ""
    if id == "" or (packs[id] and packs[id].builtin) then
        print("|cffc41e3aBloodboard:|r a voice pack needs a unique id; skipped " .. tostring(pack.name or pack.id))
        return false
    end
    local path = type(pack.path) == "string" and pack.path or ""
    if path ~= "" and not path:find("[\\/]$") then path = path .. "\\" end
    Add({
        id = id,
        name = type(pack.name) == "string" and pack.name or id,
        author = type(pack.author) == "string" and pack.author or nil,
        path = path,
        files = type(pack.files) == "table" and pack.files or nil,
        cry = pack.cry ~= false,
    })
    return true
end

-- The chosen pack; the Sounds folder if none is chosen or the chosen pack's
-- add-on isn't loaded any more
function Voice:Current()
    local id = BB.db and BB.db.settings.voicepack
    return packs[id] or packs[LEGACY]
end

function Voice:List()
    local list = {}
    for _, id in ipairs(order) do list[#list + 1] = packs[id] end
    return list
end

function Voice:Get(id) return id and packs[id:lower()] end

-- Should the orc battle cry play before this pack's lines?
function Voice:CryAllowed()
    return self:Current().cry ~= false
end

-- File paths to try for a callout, in order
local function Candidates(pack, key)
    if pack.noFiles or not pack.path or pack.path == "" then return {} end
    local f = pack.files and pack.files[key]
    if type(f) == "table" and #f > 0 then f = f[math.random(#f)] end
    if type(f) == "string" and f ~= "" then return { pack.path .. f } end
    return { pack.path .. key .. ".ogg", pack.path .. key .. ".mp3" }
end

-- Plays the callout from the current pack. Returns true if a file played.
function Voice:Play(key)
    for _, file in ipairs(Candidates(self:Current(), key)) do
        local ok, willPlay = pcall(PlaySoundFile, file, "Master")
        if ok and willPlay then return true end
    end
    return false
end

function Voice:Select(id)
    local pack = self:Get(id)
    if not pack then return false end
    BB.db.settings.voicepack = pack.id
    return pack
end

-- Next pack in the list, for the Settings button
function Voice:Cycle()
    local cur = self:Current().id
    for i, id in ipairs(order) do
        if id == cur then return self:Select(order[i % #order + 1]) end
    end
    return self:Select(order[1])
end

function Voice:Describe(pack)
    pack = pack or self:Current()
    return pack.author and string.format("%s (by %s)", pack.name, pack.author) or pack.name
end

-- /bboard voice pack [id]
function Voice:Command(arg)
    arg = (arg or ""):match("^%s*(.-)%s*$")
    if arg == "" then
        local cur = self:Current()
        BB:Print("Voice packs (use /bboard voice pack <id>):")
        for _, p in ipairs(self:List()) do
            print(string.format("  %s  -  %s%s", p.id, self:Describe(p),
                p == cur and "  |cff00ff00(current)|r" or ""))
        end
        return
    end
    local pack = self:Select(arg)
    if not pack then
        BB:Print("No voice pack called %s. /bboard voice pack lists them.", arg)
        return
    end
    BB:Print("Voice pack: %s", self:Describe(pack))
    if BB.Ach then BB.Ach:Test() end
end
