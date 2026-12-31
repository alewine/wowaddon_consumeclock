# Consume Clock

A side-scrolling timeline for boss fights. Icons for your consumes and buffs scroll left to right toward a "now" line. When one arrives it is ready: it moves to its own spot in the ready box, blinks, and plays a sound. Click it there to use it.

Defaults, in priority order from right to left: mana potion, Demonic/Dark Rune (Demonic first, since it is soulbound), Inner Focus, and Dark Sacrifice, each on its real cooldown. Use one early and the schedule runs from that use. Buffs to keep up (`kind = "buff"`) are also supported.

Shows only in dungeons and raids, and is hidden everywhere else (it also shows while the options window is open, so you can move it). Between bosses it sits idle and dimmed, with no blinking or sound. It starts on a boss pull inside the instance. World bosses don't start it. After each fight it prints one line with how many times you used each consume.

Ready icons pack against the right end with no gaps, highest priority rightmost. Use one and the rest slide right; when it is ready again it goes back to its place. You can just click the rightmost icon, or click any other. After a click, the bar ignores clicks for about half a second, so a double click does not use two things.

The game does not let addons read cooldowns and move clickable buttons in combat, so in a fight the order comes from countdowns that start when you click the bar. They can be off by a few seconds. If you use a consume from your action bars instead, its spot stays empty until combat ends or you click that spot.

A consume you have none of goes last as a gray icon and never on the timeline. The spots stay clickable even when they look empty and when the bar is locked. They are off during simulations and while the options window is open, so testing never spends a consume. Position, size and on/off changes made in combat apply when combat ends.

`/cclock` opens the options window: lock and sound, timeline length, bar size and width, turn each consume on or off, set its first reminder and cooldown, and run simulations or replays.

Commands: `/cclock start | stop | sim [speed] [manual] | replay [n] [speed] | lock | unlock | sound | window <sec> | list | reset`.

## Simulator

`/cclock sim` runs a fake fight on a sped-up clock (4x by default), so you can watch the timeline without a boss and without spending consumes. Ready icons are used for you after a few seconds. `/cclock sim 8 manual` runs at 8x and waits for you to click each ready icon instead. `/cclock stop` ends it. A real boss pull ends the simulator and starts the real timer.

## Replays

`/cclock replay` lists 19 real boss pulls from Hyjal Summit on Dec 16 2026, taken from Warcraft Logs (`Replays.lua`). `/cclock replay 5` plays one at 8x: icons are used at the second they were used that night, so you can see how long each one sat ready. The summary at the end counts the uses.
