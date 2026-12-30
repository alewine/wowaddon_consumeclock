# Consume Clock

A side-scrolling timeline for boss fights. Icons for your consumes and buffs scroll toward a "now" line. When one arrives it is ready: it moves to the ready box, pulses, and plays a sound until you use it.

Defaults: Inner Focus, Dark Sacrifice, Demonic/Dark Rune (Demonic first, since it is soulbound), and mana potion, each on its real cooldown. Use one early and the schedule runs from that use. Buffs to keep up (`kind = "buff"`) are also supported.

Shows only in dungeons and raids, and is hidden everywhere else (it also shows while the options window is open, so you can move it). Between bosses it sits idle and dimmed, with no blinking or sound. It starts on a boss pull inside the instance. World bosses don't start it. After each fight it prints one line with how many times you used each consume.

`/cclock` opens the options window: lock and sound, timeline length, bar size and width, turn each consume on or off, set its first reminder and cooldown, and run simulations or replays.

Commands: `/cclock start | stop | sim [speed] [manual] | replay [n] [speed] | lock | unlock | sound | window <sec> | list | reset`.

## Simulator

`/cclock sim` runs a fake fight on a sped-up clock (4x by default), so you can watch the timeline without a boss and without spending consumes. Ready icons are used for you after a few seconds. `/cclock sim 8 manual` runs at 8x and waits for you to click each ready icon instead. `/cclock stop` ends it. A real boss pull ends the simulator and starts the real timer.

## Replays

`/cclock replay` lists 19 real boss pulls from Hyjal Summit on Dec 16 2026, taken from Warcraft Logs (`Replays.lua`). `/cclock replay 5` plays one at 8x: icons are used at the second they were used that night, so you can see how long each one sat ready. The summary at the end counts the uses.
