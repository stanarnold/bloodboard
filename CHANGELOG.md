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
