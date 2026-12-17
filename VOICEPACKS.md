# Making a Bloodboard voice pack

Bloodboard calls out multi-kills, kill streaks, first blood and the rest. Out of the box, WoW's text-to-speech reads them. A **voice pack** replaces that with real recordings: your own voice, your guild's, or an announcer you have permission to use.

A voice pack is a tiny add-on of its own, named `Bloodboard_Voice_<Something>`. It sits next to Bloodboard in your AddOns folder, so Bloodboard updates never delete it, and you can share it like any other add-on.

## The short version

1. Copy the template folder `voicepacks/template/Bloodboard_Voice_MyPack` into `World of Warcraft\_forever_\Interface\AddOns\`.
2. Rename the folder and its `.toc` file to match, e.g. `Bloodboard_Voice_Grimz` and `Bloodboard_Voice_Grimz.toc`. The two names must be identical, capitals and underscores included, or WoW won't load the pack.
3. Open `Pack.lua` and change the `id`, `name` and `author`. Change the `Title` and `Author` lines in the `.toc` file too. Leave the `IconTexture` line as it is: it shows Bloodboard's icon next to your pack in the AddOns list. To use your own, point it at a square `.tga` or `.blp` in your pack's folder instead.
4. Put your clips in the `Sounds` folder, named after the callouts (`doublekill.ogg`, `firstblood.ogg`, …).
5. Restart WoW, open Bloodboard's **Settings**, and click the voice pack button on the **Voice-over** row until your pack shows. Or type `/bboard voice pack grimz`.
6. Type `/bboard voice test all` to hear every callout.

## Callout names

| File name | Callout | When it plays |
|---|---|---|
| `doublekill` | Double Kill! | 2 killing blows, each within 10 seconds of the last |
| `triplekill` | Triple Kill! | 3 in a row |
| `quadkill` | Quad Kill! | 4 in a row |
| `massacre` | Massacre! | 5 or more in a row |
| `killingspree` | Killing Spree! | 3 killing blows without dying |
| `rampage` | Rampage! | 5 without dying |
| `dominating` | Dominating! | 8 without dying |
| `unstoppable` | Unstoppable! | 12 without dying |
| `godlike` | Godlike! | 20 without dying |
| `legendary` | Legendary! | 30 without dying |
| `firstblood` | First Blood! | your first killing blow of the day |
| `revenge` | Revenge! | a killing blow on the last player who killed you |
| `takenlead` | You've taken the lead! | you move to #1 on today's guild board |
| `nemesis` | Nemesis Slain! | you kill the enemy who has killed you most |
| `bountyhunter` | Bounty Hunter! | you collect a bounty |
| `bully` | Bully! | 5 killing blows on the same player in one day |
| `spawncamper` | Spawn Camper! | 10 on the same player in one day |
| `landlord` | Landlord! | 20 on the same player in one day |

You don't need all of them. Any callout without a file is read by text-to-speech. In game, `/bboard voice sounds` prints this list.

## Recording or finding clips

- **Format:** `.ogg` (best) or `.mp3`. Bloodboard only looks for those two, so convert anything else.
- **Length:** keep each clip under about 1.5 seconds. Callouts play one after another, and the next one starts about 1.6 seconds after the last (2.6 seconds when the orc battle cry plays first), so longer clips talk over each other.
- **Volume:** make every clip about equally loud. The cutting script below does this for you.
- **Battle cry:** Bloodboard plays an orc battle cry before each line. If your clips have their own lead-in, set `cry = false` in `Pack.lua`.
- **Rights:** only use audio you made or have permission to share. Sound ripped from games, streams or videos usually belongs to someone else, so keep packs like that to yourself and don't upload them.

### Cutting clips from one long recording

Record all your lines in one go (or use one long audio file), note where each line starts and ends, and let `voicepacks/tools/cut_clips.py` do the rest. It needs [Python 3](https://www.python.org/downloads/) and [ffmpeg](https://ffmpeg.org/download.html).

Write a `cues.txt`, one callout per line: name, start, end (seconds or minutes:seconds):

```
doublekill    1:10.8   1:11.9
triplekill    1:13.0   1:14.1
firstblood    1:29.0   1:30.9
```

Then run:

```
python cut_clips.py recording.wav cues.txt "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\Bloodboard_Voice_Grimz\Sounds"
```

Each clip is trimmed of silence at both ends, made mono, evened out in loudness and saved as `<callout>.ogg`. At the end the script lists the callouts that still have no clip.

To find the times, open the recording in a free audio editor such as [Audacity](https://www.audacityteam.org/) and read them off the timeline.

## Extra options in Pack.lua

```lua
local FOLDER = ...

Bloodboard.RegisterVoicepack({
    id     = "grimz",
    name   = "Grimz",
    author = "Grimz",
    path   = "Interface\\AddOns\\" .. FOLDER .. "\\Sounds\\",
    cry    = false,
    files  = {
        doublekill = "double_kill.ogg",                    -- a different file name
        godlike    = { "godlike1.ogg", "godlike2.ogg" },   -- one picked at random each time
    },
})
```

- `id`: short, lowercase, no spaces. It's what `/bboard voice pack <id>` uses, so make it unique.
- `name`: what Settings shows. Keep it short so it fits on the button.
- `files`: only for callouts whose file isn't simply `<callout>.ogg`. Callouts not listed still use `<callout>.ogg` or `.mp3`.

## Sharing your pack

Zip the `Bloodboard_Voice_<Something>` folder. Others unzip it into their AddOns folder and pick it in Settings. You can also upload it to CurseForge as its own project; the `## Dependencies: Bloodboard` line in the `.toc` makes sure it only loads alongside Bloodboard.

## When something doesn't play

- **Check the folder name.** WoW only loads an add-on whose folder is named exactly like its `.toc` file: `Bloodboard_Voice_Grimz\Bloodboard_Voice_Grimz.toc`, same capitals, underscores not hyphens. Watch out when downloading: a GitHub download or `git clone` names the folder after the repository (`bloodboard-voice-grimz`, `Bloodboard_Voice_Grimz-main`), and unzipping can add an extra folder level (`Bloodboard_Voice_Grimz\Bloodboard_Voice_Grimz\...`). Naming the repository exactly like the add-on folder avoids the first problem.
- **Restart WoW** after adding a pack or adding or renaming a file. `/reload` doesn't pick up new add-ons or new sound files.
- **Check the name.** `/bboard voice test doublekill` plays one callout; if you hear text-to-speech, Bloodboard couldn't find `doublekill.ogg` in your pack's `Sounds` folder.
- **Check the pack is chosen:** `/bboard voice pack` lists the packs and marks the current one. If yours isn't listed, the add-on isn't loaded: check it's ticked in the AddOns list on the character screen.
- **Old `Bloodboard\Sounds` folder:** files there still work as the built-in **Sounds folder** pack, but a Bloodboard update deletes them. Move them into a pack of your own.
