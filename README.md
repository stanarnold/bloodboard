# Bloodboard

A world PvP kill tracker for WoW: Forever. It records your kills outside battlegrounds and arenas, shares them with your guild, and keeps a top-killers board for each day.

## Install
Copy the `Bloodboard` folder to `World of Warcraft\_forever_\Interface\AddOns\`. Your Forever install folder may have a different name. Every guildmate who wants to appear on the board needs the addon too.

## The window
`/bboard` opens a window with five tabs along the bottom:
- **Week:** the main board, covering everything since the weekly server reset (Tuesday on US realms). Switch between **This week** and **All time**, and between **Kills** and **Honor**. The arrows step back through earlier weeks. The top three stand on a podium, everyone else is listed below with a bar showing their kills against the leader's, and your own row stays pinned at the bottom of the list. Hover over anyone to see their day, week and all-time numbers, best kill streak and Bloodboard version.
- **Today:** the same board for a single day, with arrows to step back through earlier days. **Recent kills** shows the latest guild kills with the victim's level, the zone and a ×N tag for repeat kills, and the day's **hot zone**: where the guild drew the most blood.
- **Stats:** your killing blows, HKs, assists, deaths, K/D and kill honor, today or lifetime, plus the callouts you earned today, the players you kill most, the players who kill you most and your recent deaths.
- **Bounties:** place bounties, see who's wanted, who collected, and your nemesis.
- **Settings:** every option, grouped into Announcements, Alerts, and Board & data.

The title bar has four buttons: **copy for Discord** (the note), **post the board you're viewing to guild chat** (the horn), **sync** (the arrows) and **close**. The strip at the bottom shows whether honor mode is on, when the board last synced and how many guildmates are running Bloodboard. Drag the window anywhere; it remembers where you left it.

The first time you log in after the weekly reset, Bloodboard names last week's champion and the week's top honor earner.

When yesterday's top killer logs in for the first time that day, one guildmate's Bloodboard greets them in guild chat ("Look who it is..."). It only happens once a day, only when the top killer runs Bloodboard 2.0 or later, and only from guildmates with guild announcements on. Turn it off in Settings (Welcome back yesterday's top killer).

The **minimap button** opens the board with a left-click and the Settings tab with a right-click. Drag it to move it around the minimap. Hide it from the Settings tab or with `/bboard minimap`, and use `/bboard minimap reset` to bring it back to its starting spot.

## Use
- `/bboard`: open or close the board. You can also open it from the minimap AddOns menu.
- `/bboard post [n]`: post this week's top n killers to guild chat (5 if you leave out n). The horn button posts whichever board you're viewing.
- `/bboard sync`: ask your guildmates for today's board.
- `/bboard share`: turn sharing your kills with the guild on or off.
- `/bboard chat`, or the Settings tab: post your killing blows in guild chat. This is on by default. Kills from one fight go out together once you leave combat.
- `/bboard rate <seconds>`: the minimum gap between guild announcements, from 0 to 600 seconds. 0 means once per fight. The default is 30.
- `/bboard testchat`: send a test message to guild chat.

The game blocks addons from posting chat messages while you are in combat. Kill announcements wait until you leave combat, then post.
- `/bboard feed`: turn the chat messages for guildmates' kills on or off.
- `/bboard stats`, or the **Stats** tab: open the window on the Stats tab. It shows today's and lifetime kills, honor, deaths and K/D, the players you kill most, the players who kill you most, and your recent deaths.
- `/bboard party`, or the Settings tab: post your killing blows in party or raid chat while you're grouped. This is on by default.
- `/bboard kbonly`, or "Only my killing blows" on the Settings tab: when on (the default), only your killing blows are announced. When off, HKs and assists are announced too.

## How it counts
- **Killing blows (KBs)** come from `PARTY_KILL` when you or your pet land the final hit on a player. The board ranks by KBs.
- **Honorable kills (HKs)** come from `CHAT_MSG_COMBAT_HONOR_GAIN`, which also covers assists. HKs break ties.
- **Assists** are kills of enemy players you were fighting where you got neither the killing blow nor honor, such as gray targets someone else finished. "Fighting" means that while you were in combat, the enemy was your target, focus or mouseover, or was targeting you. You also have to see them die, through your target or their nameplate. This is a best guess because the combat log is closed.
- Nothing is counted inside battlegrounds or arenas.
- **Honor board:** the window has two tabs. **All kills** ranks by killing blows. **Honor** ranks by kill honor earned that day, so killing a high-level player counts for more than a low-level one, then by honor killing blows (killing blows that gave honor). Honor from quests and other sources doesn't count. Both boards sync with your guild.
- **Honor mode** (off by default): opens the board on the Honor tab and only announces killing blows that gave honor. Callouts like streaks and multi-kills only count those too, and your chat posts start with **[Bloodboard HM]**. Every kill is still recorded for both boards. Turn it on in the Settings tab or `/bboard honor`.
- Each day runs midnight to midnight on the server's clock, the same time as the in-game calendar, so the whole guild shares one reset time.

Forever runs on the Midnight client, which blocks addons from reading the combat log. That's why kills come from the two events above.

## Achievements
Bloodboard calls out multi-kills (Double Kill up to Massacre), kill streaks (Killing Spree at 3 up to Legendary at 30), First Blood, Revenge, taking the lead on the guild board, and killing the same player again and again in one day: **Bully!** at 5, **Spawn Camper!** at 10 and **Landlord!** at 20. Those three also post a roast of you to guild and party chat, for example "Team Guy has killed Brolly Dragonball 10 times today. This is officially a hostage situation." Each callout has 15 built-in roasts, picked at random. `/bboard roast` turns the roasts off.

Roast lines are editable like every other chat line; see **Chat lines** below.

### Voice and on-screen callouts
Each callout shows in big text and is spoken aloud.

- Each callout plays a clip from the chosen **voice pack** if it has one. Otherwise WoW's built-in text-to-speech reads it. Voice packs are small add-ons of their own; pick one in Settings or with `/bboard voice pack`. [VOICEPACKS.md](VOICEPACKS.md) explains how to make one.
- `/bboard voice` turns the voice on or off. The Settings tab also has this, plus a **Test** button.
- `/bboard voice list` shows the text-to-speech voices, and `/bboard voice <number>` picks one.
- `/bboard voice test <name>` plays a callout, for example `/bboard voice test triplekill`. `/bboard voice test all` plays every callout in a row.
- Each callout starts with one of WoW's original orc battle cries, such as the charge shout, a cheer, a taunt, a laugh or "Congratulations!". `/bboard voice cry` turns the battle cries on or off.
- `/bboard voice cries` plays every available cry with its name. `/bboard voice male` or `female` switches the orc voice.
- `/bboard voice set <callout> <cry>` picks the cry for one callout, for example `/bboard voice set firstblood charge`. Use `off` for no cry or `default` to undo it.
- `/bboard voice volume 0-100` and `/bboard voice speed -10-10` change how the voice sounds.
- `/bboard voice screen` turns the big on-screen text on or off.
- `/bboard voice sounds` lists the sound file names.

## Chat lines
Bloodboard picks a random line each time it posts. You can write your own and choose which built-in lines are used for:
- **Kill posts:** your guild and party message for a killing blow. Ten built-in lines, like "Killed Ma Luchona (58 Rogue) in Hillsbrad Foothills. 3 killing blows today." or "Sent Ma Luchona (58 Rogue) back to the graveyard from Hillsbrad Foothills."
- **Roasts:** Bully, Spawn Camper and Landlord, 15 built-in lines each.
- **Welcome:** the greeting for yesterday's top killer, 8 built-in lines.

The easy way: **Settings tab → Kill lines** (or **Lines** next to roasts and the welcome), or `/bboard lines`. In the editor, type a line and press **Add**. You see a preview as you type. Untick built-in lines to stop using them, **Use only my lines** switches all of them off, and **Turn built-ins back on** undoes that. Hover over a line to see it filled in.

Placeholders for kill posts: `{victim}`, `{who}` (name, level and class), `{zone}`, `{today}` (your count sentence, like "3 killing blows today."), `{kb}`, `{hk}`, `{honor}`, `{times}` (kills on that player today) and `{me}`. Roasts use `{me}`, `{victim}`, `{n}` and `{nth}` ("5th"). The welcome uses `{name}` and `{n}`.

From chat: `/bboard killmsg add <text>`, `/bboard killmsg list`, `/bboard killmsg remove <#>`, `/bboard killmsg mine`, `/bboard killmsg restore` and `/bboard killmsg test`. The same commands work for any pool with `/bboard lines <kill|bully|camper|landlord|welcome> ...`, and `/bboard roast <command> <tier>` still works.

When several kills land in one post, Bloodboard lists them all in one message instead of using a line. Your edits are saved with your settings, so updates keep them.

## Bounties
Put a mark on an enemy player who's been a problem. The bounty goes out to every guildmate running Bloodboard, and the first one to land the killing blow collects it.
- `/bboard bounty` puts a bounty on your current target. `/bboard bounty <name>` does it by name, for example `/bboard bounty Ma Luchona`. The Bounties tab has a name box and an **On my target** button too.
- `/bboard bounty list` shows open bounties. `/bboard bounty remove <name>` takes one down.
- A bounty target nearby gets the Bloodboard icon over their nameplate and an alert on screen. Placing and collecting a bounty is announced in guild chat (when guild announcements are on), and collecting one plays the **Bounty Hunter!** callout.
- Open bounties lapse after 7 days. Guildmates who log in later get the open list from whoever answers first.

## Nemesis and enemy tooltips
- Your **nemesis** is the enemy player who has killed you most, once they've done it at least 3 times. When they're nearby you get an alert and a skull over their nameplate, and killing them plays **Nemesis Slain!**
- Hover over an enemy player to see your record against them: how many times you've killed each other, and where and when you last met. Bounty targets and your nemesis are labelled.
- Turn the nearby alerts off in Settings (Bounty & nemesis alerts).

## Kill flash
A quick red pulse around the edges of the screen when you land a killing blow. Turn it off, or test it, in Settings.

## Discord export
`/bboard export`, or the note button in the title bar, opens a box with the board you're looking at as Discord-ready text: the top 10 with medals, The Ultimate Team Guy, the hot zone and open bounties. Press Ctrl+C, then paste it into Discord. Emoji are written as `:first_place:` and the like, which Discord turns into emoji when you send it.

## Targeted warning
While an enemy player has you targeted, a small eye icon appears near the top-middle of your screen. It shows a count when several enemies are targeting you. Hover over it to see who they are. When a new enemy targets you, you hear a soft ping, at most once every few seconds.

- `/bboard eye` turns the warning on or off. The Settings tab also has this, plus a **Move** button.
- `/bboard eye sound` turns the ping on or off.
- `/bboard eye move` lets you drag the eye to a new spot. `/bboard eye lock` saves the position, and `/bboard eye reset` puts it back where it started.

Only enemies your client can see are checked: your target, focus, mouseover and visible nameplates.

## Deaths
When you die outside battlegrounds and arenas, Bloodboard records who killed you. It gets the killer from Blizzard's death recap when the game allows it. Otherwise it uses the enemy player who was targeting you most recently. Deaths with no enemy player nearby, such as to mobs or falling, aren't recorded.

## Guild sync
Messages use the addon prefix `BLDBRD` on the GUILD channel. Each count is merged by keeping the higher number, so a repeated or out-of-order message never counts a kill twice. When you log in, the addon asks for today's board. A random guildmate who has the addon answers, so the board fills in even for kills made while you were offline.

The all-time board adds up every day Bloodboard has kept, plus each guildmate's own totals, which they send after kills. Days older than your history setting are folded into the all-time totals before they're dropped.

Since 2.0 every message carries the sender's Bloodboard version. When a guildmate runs a newer version you get a one-time note to update, and guildmates still on a version from before 2.0 are named once per session so you can nudge them.

## Known limits
- Kills only count for people running the addon.
- Sync trusts guildmates, so anyone with an edited copy could inflate a count.
- If GUIDs or chat text are hidden as "secret" values, the addon skips that event. On Forever this can happen in some situations.
