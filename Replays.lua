-- Real boss pulls for /cclock replay. Red Kross, Hyjal Summit, Dec 16 2026.
-- Source: forever.warcraftlogs.com/reports/Tk7c9C8p2PJ16bZV
-- uses: { seconds after the pull, entry label }.
-- cd: seconds of cooldown left at the pull, carried over from an earlier pull.
ConsumeClockReplays = {
	{ name = "Bandalar (kill)", dur = 171, cd = {  }, uses = { { 81, "Mana Potion" }, { 81, "Dark Rune" }, { 82, "Dark Sacrifice" }, { 93, "Inner Focus" } } },
	{ name = "Gloomlurker (wipe)", dur = 109, cd = { ["Dark Sacrifice"] = 90 }, uses = { { 73, "Mana Potion" }, { 89, "Inner Focus" } } },
	{ name = "Gloomlurker (wipe)", dur = 22, cd = { ["Inner Focus"] = 129, ["Mana Potion"] = 53 }, uses = {  } },
	{ name = "Gloomlurker (wipe)", dur = 155, cd = {  }, uses = { { 108, "Mana Potion" } } },
	{ name = "Gloomlurker (kill)", dur = 248, cd = {  }, uses = { { 106, "Inner Focus" }, { 144, "Mana Potion" }, { 192, "Dark Sacrifice" } } },
	{ name = "Gharalis (wipe)", dur = 218, cd = { ["Dark Sacrifice"] = 192 }, uses = {  } },
	{ name = "Gharalis (wipe)", dur = 141, cd = {  }, uses = {  } },
	{ name = "Gharalis (kill)", dur = 202, cd = {  }, uses = { { 138, "Mana Potion" }, { 139, "Inner Focus" }, { 150, "Dark Sacrifice" }, { 156, "Dark Rune" } } },
	{ name = "Kathris (wipe)", dur = 221, cd = {  }, uses = { { 42, "Inner Focus" }, { 103, "Mana Potion" }, { 115, "Dark Sacrifice" } } },
	{ name = "Kathris (wipe)", dur = 211, cd = { ["Dark Sacrifice"] = 255 }, uses = { { 46, "Inner Focus" }, { 166, "Mana Potion" }, { 191, "Dark Rune" } } },
	{ name = "Kathris (kill)", dur = 231, cd = {  }, uses = { { 94, "Mana Potion" }, { 95, "Dark Sacrifice" }, { 174, "Dark Rune" }, { 175, "Inner Focus" } } },
	{ name = "Ancient (kill)", dur = 255, cd = {  }, uses = { { 53, "Mana Potion" }, { 161, "Dark Rune" }, { 163, "Dark Sacrifice" }, { 216, "Mana Potion" }, { 226, "Inner Focus" } } },
	{ name = "Battalion (wipe)", dur = 303, cd = {  }, uses = { { 159, "Mana Potion" }, { 161, "Dark Sacrifice" }, { 162, "Inner Focus" } } },
	{ name = "Battalion (kill)", dur = 234, cd = { ["Dark Sacrifice"] = 192 }, uses = { { 76, "Mana Potion" }, { 78, "Inner Focus" }, { 126, "Dark Rune" }, { 195, "Dark Sacrifice" }, { 197, "Mana Potion" } } },
	{ name = "Sylvestris (kill)", dur = 333, cd = {  }, uses = { { 106, "Inner Focus" }, { 126, "Dark Sacrifice" }, { 209, "Mana Potion" }, { 242, "Dark Rune" }, { 303, "Inner Focus" } } },
	{ name = "Priestess (wipe)", dur = 226, cd = {  }, uses = { { 38, "Dark Sacrifice" }, { 39, "Inner Focus" }, { 95, "Dark Rune" }, { 121, "Mana Potion" } } },
	{ name = "Priestess (wipe)", dur = 231, cd = { ["Dark Sacrifice"] = 189 }, uses = { { 71, "Inner Focus" } } },
	{ name = "Priestess (wipe)", dur = 252, cd = {  }, uses = { { 33, "Mana Potion" }, { 51, "Inner Focus" } } },
	{ name = "Priestess (kill)", dur = 173, cd = {  }, uses = { { 81, "Mana Potion" }, { 90, "Inner Focus" }, { 103, "Dark Rune" }, { 104, "Dark Sacrifice" } } },
}
