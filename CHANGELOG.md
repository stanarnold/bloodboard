## Bloodboard 2.3.0

### New
- **`/bboard purge`** lists the players on your boards who aren't in your guild and shows what each one has: day boards, the all-time board, feed lines. `/bboard purge confirm` removes them. This is the same cleanup that runs on its own when the roster loads, and it has the same safety checks. If a check fails, it says which one and how to fix it, for example by ticking "Show Offline Members".

### Fixed
- **Each guild sees only its own boards.** Bloodboard saves its data per account, so a player who left your guild, or has an alt in another guild, carried your guild's boards into their new guild, and sync spread them there. Daily boards, the all-time board, the kill feed and bounties are now kept separately for each guild, and only the current guild's are shown and shared. A character in a different guild starts with an empty board there.
- **Players from other guilds are removed from your boards.** Once your guild roster has loaded, anyone who has never been on it (and never synced with your guild) is dropped from the boards, and sync from older Bloodboard versions can't add them back. Guildmates who leave later keep their records.

### Notes
- On updating, your existing boards go to the guild of the first character you log in with that's in a guild.
- Your own kill log, lifetime totals, streaks, rivals and settings are still shared by all your characters.

## Bloodboard 2.2.0

### New
- **Click the eye to target.** When the targeted-warning eye shows, click it to target the player targeting you; with several, it picks whoever targeted you most recently. WoW only lets an add-on change what a click targets out of combat, so in a fight the click keeps the player it had when the fight started, and an eye that first appears mid-fight is a warning only until the fight ends. The tooltip says which player a click will target.

## Bloodboard 2.1.0

### New
- **Voice packs.** Callouts can come from voice packs: small add-ons of their own, so a Bloodboard update never deletes them and you can share them. Pick one in Settings (the button on the Voice-over row) or with `/bboard voice pack`. VOICEPACKS.md on the GitHub page explains how to make one, with a template and a script that cuts clips out of one long recording. Files in the old `Bloodboard\Sounds` folder still play, as the **Sounds folder** pack.
- **Play on more than one computer.** Your all-time totals catch up from the guild when you log in. If you played the same character on another computer, your all-time board picks up the kills from there, and new kills count on top. Your kill log, streaks and Stats tab stay on the computer where they happened.
- **Dying in a dungeon or battleground keeps your kill streak.** Kills don't count in instances, so deaths there no longer end the streak. Only an open-world death does.

### Fixed
- Trivial (gray) kills made by your pet now count as killing blows. They give no honor and the game sends no kill event for a pet's blow, so they used to count only as assists.
- The targeted-warning eye failed to build on Forever (an error when an enemy first targeted you), so it never showed. It works now.

### Notes
- Voice packs are separate add-ons named `Bloodboard_Voice_<Name>`. Install one next to Bloodboard in your AddOns folder and restart the game. Guide: [VOICEPACKS.md](https://github.com/stanarnold/bloodboard/blob/main/VOICEPACKS.md).
- The all-time catch-up works with guildmates on any 2.x version: they already store your totals.

## Bloodboard 2.0.0

### Highlights
- **A weekly board.** The main board now covers the whole week and resets with the weekly server reset (Tuesday on US realms). Today's board has its own **Today** tab. The first time you log in after the reset, Bloodboard names last week's champion and top honor earner.
- **A redesigned window.** The top three killers stand on a podium, everyone else gets a bar showing their kills against the leader's, and your own row stays pinned below the list. Tabs along the bottom: **Week**, **Today**, **Stats**, **Bounties** and **Settings**.
- **Bounties.** Put a mark on an enemy player with `/bboard bounty <name>`, on your target, or from the **Bounties** tab. Every guildmate sees it, the target gets a marker over their nameplate and an on-screen alert when they're nearby, and the first guildmate to land the killing blow collects it, with a **Bounty Hunter!** callout and a guild chat announcement.
- **Nemesis.** The enemy who has killed you most (at least 3 times) becomes your nemesis. You get an alert and a skull over their nameplate when they're nearby, and **Nemesis Slain!** when you get them back.
- **Your own kill posts.** Kill posts now pick from 10 built-in lines, and you can write your own with placeholders like `{who}`, `{zone}` and `{today}`. The new **Lines editor** (Settings → Kill lines, or `/bboard lines`) lets you add lines with a live preview, switch built-in ones off, or use only your own. It edits the roast and welcome lines too. From chat: `/bboard killmsg add <text>`.
- **Welcome back the champ.** When yesterday's top killer logs in for the first time that day, a guildmate's Bloodboard greets them in guild chat with one of 8 lines, like "Look who it is: Extraspare Parts, yesterday's big killer with 6 killing blows." It posts once, from one guildmate. Turn it off in Settings.
- **Discord export.** `/bboard export`, or the note button in the title bar, gives you the board as Discord-ready text to copy and paste.

### Also new
- **All-time board.** The Week tab switches between **This week** and **All time**.
- **Enemy tooltips.** Hover over an enemy player to see your record against them: kills each way, and where and when you last met.
- **Guildmate tooltips.** Hover over anyone on the board to see their day, week and all-time numbers, best kill streak and Bloodboard version.
- **Hot zone.** The Today board shows where the guild drew the most blood.
- **Kill flash.** A quick red pulse around the screen edges on every killing blow. Turn it off in Settings.
- **Stats tab.** Big numbers for today or lifetime, the callouts you earned today, the players you kill most and who kill you most, and your recent deaths.
- **Settings tab.** Every option in one place, grouped into Announcements, Alerts, and Board & data, with new buttons for the guild chat rate and how many days of history to keep.
- **Title bar buttons** for Discord export, posting the board you're viewing to guild chat, and syncing, plus a status strip showing honor mode, the last sync and how many guildmates run Bloodboard.
- **Minimap button.** Left-click opens the board, right-click opens Settings, and you can drag it around the minimap. Hide it in Settings or with `/bboard minimap`.
- **Update nudge.** Bloodboard tells you once when a guildmate runs a newer version, and names guildmates still on a version from before 2.0.
- Recent kills show the victim's level and a ×N tag for repeat kills.
- `/bboard post` now posts the weekly board.
- The window remembers where you dragged it, and the addon list shows the Bloodboard tally icon.

### Notes
- Everyone in the guild should update. Guildmates on older versions still sync the daily boards, but they won't see bounties, the all-time board or each other's versions.
- The week follows the game's weekly reset day, read from the game, so EU realms reset on Wednesday. Weeks are counted in whole server days.
- Your all-time total starts from your lifetime stats on the first character you log in with that has kills this month. Alts start from their own recent boards.

## Bloodboard 1.18.1

### New
- **The Ultimate Team Guy.** Along with yesterday's top killer, the login recap now names the guildmate with the most assists the day before.
- **Repeat-kill callouts.** Kill the same player again and again in one day and you get **Bully!** at 5, **Spawn Camper!** at 10 and **Landlord!** at 20, each with an orc cry and the victim's name on screen. Your chat line for a repeat kill also shows the count, like "(x3 today)".
- **Repeat-kill roasts.** When you hit Bully, Spawn Camper or Landlord, Bloodboard posts a line to guild and party chat that makes you look like a jerk, such as "This is officially a hostage situation." Each callout has 15 built-in lines, and you can add your own or switch built-in ones off with `/bboard roast` commands. Turn roasts off with `/bboard roast off`.

## Bloodboard 1.18.0

### New
- **Targeted warning.** A small eye icon appears on screen while enemy players have you targeted, with a count and a hover list of who they are. You also hear a soft ping when a new enemy targets you. Turn it off, mute the ping, or move the icon with `/bboard eye` or the checkbox and **Move** button in the window.
- **Honor board.** A new **Honor** tab ranks your guild by kill honor earned that day, so high-level kills count for more, then by killing blows that gave honor. It syncs with your guild alongside the All kills board. **Post to guild** posts whichever tab you're viewing.
- **Honor mode.** Opens the board on the Honor tab and only announces killing blows that gave honor. Callouts like streaks and multi-kills only count those too, and your chat posts start with **[Bloodboard HM]**. Every kill is still recorded. Use the checkbox in the window or `/bboard honor`.

### Fixes
- Kills by summoned helpers that aren't your pet, such as the Emerald Dragon Whelp from Dragon's Call, now count as your killing blows. In a group, they count only when the victim was your own target and no groupmate's pet was attacking them.

## Bloodboard 1.17.3

- First release built automatically from the GitHub repository. No gameplay changes since 1.17.2.

## Bloodboard 1.17.2

### Changes
- **Days follow server time.** The daily board now resets at midnight on the server's clock instead of UTC. Everyone in the guild should update so all boards change days at the same time.
- **Guild report posts in order.** "Post to guild" now sends one line per player, each waiting for the previous line to appear in chat, so lines no longer arrive out of order.

### Fixes
- Guildmates' kills no longer go missing from the board. A guildmate could be mistaken for you and have their kills ignored. Existing data is repaired automatically on first load.
- Deaths are no longer counted twice. Duplicate deaths already in your history are removed and your totals corrected.
- Kill announcements now include the victim's level, even when their nameplate disappeared at death.
- Guild and party announcements for the same kill always post in the same order, guild first.
- An announcement the game held back no longer gets overtaken by a newer one.
- Clicking "Post to guild" again while a report is still posting no longer sends it twice.
