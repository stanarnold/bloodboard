-- A Bloodboard voice pack. Change the four lines marked "change me", put your
-- sound files in the Sounds folder, and pick the pack in Bloodboard's Settings
-- (or type /bboard voice pack mypack).

local FOLDER = ...   -- this add-on's folder name, filled in by the game

Bloodboard.RegisterVoicepack({
    id     = "mypack",        -- change me: short, lowercase, no spaces, unique
    name   = "My Pack",       -- change me: shown in Settings (keep it short)
    author = "Your Name",     -- change me

    -- Where the sound files are. Leave this as it is.
    path   = "Interface\\AddOns\\" .. FOLDER .. "\\Sounds\\",

    -- Play Bloodboard's orc battle cry before each line? Set to false if your
    -- clips have their own lead-in.
    cry    = true,            -- change me if you like

    -- Optional. By default Bloodboard plays Sounds\<callout>.ogg (or .mp3).
    -- Use this to give a callout a different file name, or several files to
    -- pick from at random:
    -- files = {
    --     doublekill = "double_kill.ogg",
    --     godlike    = { "godlike1.ogg", "godlike2.ogg" },
    -- },
})
