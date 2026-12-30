-- Consume Clock: a side-scrolling timeline of consumes and buffs for boss fights.
-- Icons scroll right-to-left toward the "now" line. When one arrives, it is
-- ready: it moves into its spot in the ready box on the left, its border blinks
-- gold, and a sound plays. Click it there to use it.

local ADDON, ns = ...

----------------------------------------------------------------------
-- Defaults
----------------------------------------------------------------------
-- kind = "item":  ready when the item's cooldown is up. ids share one cooldown,
--                 in order of preference: the first one in your bags sets the
--                 icon. `show` is the icon when you have none (default ids[1]).
-- kind = "spell": ready when the spell's cooldown is up. If the client gives no
--                 cooldown, falls back to `interval` after your last cast.
-- kind = "buff":  ready when the buff is missing or has under `warn` seconds left.
--                 `duration` is only used by the simulator.
-- first: seconds after the pull before the first reminder (skip opener pots).
--        Using it sooner is fine: the schedule then runs from that use.
-- interval: used to draw the ghost icons of later uses on the timeline.
-- Listed in priority order: the ready box shows them left to right.
local DEFAULT_ENTRIES = {
	{ label = "Mana Potion",   kind = "item",  ids = { 22832, 13444, 13443 }, show = 13444, interval = 120, first = 60 }, -- Super / Major / Superior
	-- Demonic Rune first: it is soulbound, so spend it before Dark Runes. The two
	-- share a cooldown. With neither in your bags the icon shows a Dark Rune.
	{ label = "Dark Rune",     kind = "item",  ids = { 12662, 20520 }, show = 20520, interval = 120, first = 60 },
	{ label = "Inner Focus",   kind = "spell", spell = "Inner Focus", interval = 180, first = 0 },
	{ label = "Dark Sacrifice", kind = "spell", spell = "Dark Sacrifice", interval = 600, first = 0 },
}

-- Put saved entries in the default priority order; any others go last, in the
-- order they were in.
local function SortEntries(entries)
	local rank, sorted = {}, {}
	for i, e in ipairs(DEFAULT_ENTRIES) do rank[e.label] = i end
	for i, e in ipairs(entries) do sorted[i] = { e = e, k = (rank[e.label] or 100) * 1000 + i } end
	table.sort(sorted, function(a, b) return a.k < b.k end)
	for i, s in ipairs(sorted) do entries[i] = s.e end
end

local DEFAULTS = {
	locked = false,
	sound = true,
	window = 150,     -- seconds of future shown on the timeline
	scale = 1,
	width = 380,      -- pixels of timeline (the ready box is extra)
	point = { "CENTER", "UIParent", "CENTER", 0, -180 },
	entries = DEFAULT_ENTRIES,
}

----------------------------------------------------------------------
-- API compatibility (Forever runs a modern engine; globals may have moved)
----------------------------------------------------------------------
local function Pick(...)
	for i = 1, select("#", ...) do
		local f = select(i, ...)
		if f then return f end
	end
end

local GetItemCooldownF = Pick(C_Container and C_Container.GetItemCooldown, GetItemCooldown)
local GetItemCountF    = Pick(C_Item and C_Item.GetItemCount, GetItemCount)
local GetItemIconF     = Pick(C_Item and C_Item.GetItemIconByID, GetItemIcon)

-- Secret values: in combat the game hands addons some numbers (cooldown
-- times, for one) as "secrets". They can be shown but not compared or used
-- in math; doing so throws an error. Check before touching any of them.
local IsSecret = issecretvalue or function() return false end
local function Readable(...)
	for i = 1, select("#", ...) do
		if IsSecret((select(i, ...))) then return false end
	end
	return true
end

-- Returns startTime, duration, isActive. isActive (on cooldown or not) stays
-- readable in combat even when the times are secret.
local function SpellCooldown(name)
	if C_Spell and C_Spell.GetSpellCooldown then
		local info = C_Spell.GetSpellCooldown(name)
		if info then return info.startTime, info.duration, info.isActive end
		return nil
	end
	if GetSpellCooldown then return GetSpellCooldown(name) end
end

-- The spell an item casts when used, by name (potions: "Restore Mana").
local ITEM_SPELLS = { [13443] = "Restore Mana", [13444] = "Restore Mana", [22832] = "Restore Mana",
	[20520] = "Dark Rune", [12662] = "Demonic Rune" }
local itemSpellCache = {}
local function ItemSpellName(id)
	if itemSpellCache[id] == nil then
		local get = (C_Item and C_Item.GetItemSpell) or GetItemSpell
		local name = get and get(id)
		if name and not IsSecret(name) then itemSpellCache[id] = name end
	end
	return itemSpellCache[id] or ITEM_SPELLS[id]
end

local function SpellIcon(name)
	if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(name) end
	if GetSpellTexture then return GetSpellTexture(name) end
end

-- Returns expirationTime (0 = no duration) or nil if the buff is missing.
local function FindBuff(name)
	for i = 1, 40 do
		local auraName, expiration
		if C_UnitAuras and C_UnitAuras.GetBuffDataByIndex then
			local a = C_UnitAuras.GetBuffDataByIndex("player", i)
			if not a then return nil end
			auraName, expiration = a.name, a.expirationTime
		else
			local n, _, _, _, _, exp = UnitBuff("player", i)
			if not n then return nil end
			auraName, expiration = n, exp
		end
		if IsSecret(auraName) or IsSecret(expiration) then return 0 end -- unreadable: hide it
		if auraName == name then return expiration or 0 end
	end
end

----------------------------------------------------------------------
-- State
----------------------------------------------------------------------
local db
local fightStart       -- GetTime() of the pull, nil when not running
local inEncounter = false
local lastCast = {}    -- spell name -> GetTime() of the player's last cast
local alerted = {}     -- entry index -> true once its ready alert played
local uses = {}        -- entry index -> times used this fight
local useSeen = {}     -- entry index -> when its latest counted use happened
local wasReady = {}    -- entry index -> true if it was ready at the previous update
local Stop             -- defined below; the update loop ends replays with it

-- Simulator: a fake fight on its own sped-up clock. No boss needed and no
-- consumes spent. Sim time starts at 0 on the pull.
local sim              -- nil, or { realStart, speed, auto, used, buffExp, readySince,
                       --           replay = { name, dur, uses }, step }
local SIM_AUTO_DELAY = 2.5   -- real seconds an icon sits ready before auto-use

local function Now()
	if sim then return (GetTime() - sim.realStart) * sim.speed end
	return GetTime()
end

local function Print(msg)
	DEFAULT_CHAT_FRAME:AddMessage("|cff66ccffConsume Clock|r: " .. msg)
end

-- Dungeons and raids only: the bar is hidden everywhere else.
local function InGroupInstance()
	local inInstance, kind = IsInInstance()
	return inInstance and (kind == "party" or kind == "raid")
end

local configOpen = false -- set by Config.lua; shows the bar anywhere to move it

local function CopyDefaults(src, dst)
	for k, v in pairs(src) do
		if dst[k] == nil then
			dst[k] = type(v) == "table" and CopyDefaults(v, {}) or v
		end
	end
	return dst
end

----------------------------------------------------------------------
-- Timeline logic
----------------------------------------------------------------------
local function ItemFor(e)
	for _, id in ipairs(e.ids) do
		local n = GetItemCountF(id)
		if IsSecret(n) then return id, true end
		if (n or 0) > 0 then return id, true end
	end
	return e.show or e.ids[1], false
end

-- When did we last see the player use this entry? (from UNIT_SPELLCAST_SUCCEEDED)
local function LastUse(e)
	if e.kind == "spell" then return lastCast[e.spell] end
	local last
	for _, id in ipairs(e.ids or {}) do
		local t = lastCast[ItemSpellName(id) or ""]
		if t and (not last or t > last) then last = t end
	end
	return last
end

-- Cooldown end read from the game while it was readable, per entry label.
local apiCache = {}

-- Combine what the game says (when readable) with the casts we saw.
local function CooldownReady(e, now, start, dur, isActive)
	local key = e.label
	local castEnd = LastUse(e) and (LastUse(e) + (e.interval or 120))
	if Readable(start, dur) then
		if start == nil then return castEnd or now end -- unknown spell: casts only
		local t = (start > 0 and dur > 1.5) and (start + dur) or now
		apiCache[key] = t
		return t
	end
	-- Secret (in combat). isActive, if readable, still says ready or not.
	if isActive == false and not IsSecret(isActive) then return now end
	local t = math.max(apiCache[key] or now, castEnd or now)
	return t
end

-- When is this entry next ready? Absolute time on the Now() clock, or nil to hide it.
local function ReadyAt(e, now, i)
	local t
	if sim then
		if e.kind == "buff" then
			local exp = sim.buffExp[i]
			t = exp and (exp - (e.warn or 30)) or now
		else
			local used = sim.used[i]
			t = used and (used + (e.interval or 120)) or now
		end
	elseif e.kind == "item" then
		local id = ItemFor(e)
		local start, dur = GetItemCooldownF(id)
		t = CooldownReady(e, now, start, dur)
	elseif e.kind == "spell" then
		local start, dur, isActive = SpellCooldown(e.spell)
		t = CooldownReady(e, now, start, dur, isActive)
	elseif e.kind == "buff" then
		local exp = FindBuff(e.spell)
		if not exp then t = now
		elseif exp == 0 then return nil
		else t = exp - (e.warn or 30) end
	end
	if fightStart then t = math.max(t, fightStart + (e.first or 0)) end
	return t
end

-- Count uses during a fight. A cast we saw counts; so does a ready entry going
-- on cooldown, in case the cast itself was unreadable. The two can arrive a
-- moment apart, so anything within 3 seconds of a counted use is the same use.
local function TrackUse(e, i, t, now)
	local at
	if sim then
		if e.kind ~= "buff" then at = sim.used[i] end
	else
		at = LastUse(e)
	end
	if not (at and at >= fightStart and at ~= useSeen[i]) then
		at = wasReady[i] and t and t > now and now or nil
	end
	if at and (not useSeen[i] or at - useSeen[i] > 3) then
		uses[i] = (uses[i] or 0) + 1
		useSeen[i] = at
	end
	wasReady[i] = t and t <= now or nil
end

local function EntryIcon(e)
	if e.kind == "item" then
		local id, have = ItemFor(e)
		return GetItemIconF(id), have or sim ~= nil
	end
	return SpellIcon(e.spell), true
end

-- Simulator: pretend the player used entry i right now.
local function SimUse(i)
	local e = db.entries[i]
	local now = Now()
	if e.kind == "buff" then
		sim.buffExp[i] = now + (e.duration or 600)
	else
		-- Refuse only a real cooldown. Before its first reminder it can be used
		-- early, and the schedule then runs from that use.
		local used = sim.used[i]
		if used and used + (e.interval or 120) > now then return false end
		sim.used[i] = now
	end
	sim.readySince[i] = nil
	return true
end

----------------------------------------------------------------------
-- UI
----------------------------------------------------------------------
-- Look: ElvUI-style flat. Dark bar, 1-pixel black borders, square cropped
-- icons, a narrow font, and big countdown numbers on the icons.
local ICON = 32
local READY_SLOTS = 4
local READY_W = READY_SLOTS * (ICON + 4) + 2   -- ready box, left of the now line
local TRACK_W = 380     -- set from db.width on load and by the width slider
local HEIGHT = ICON + 8
local GHOSTS = 2
local FONT = "Fonts\\ARIALN.TTF"             -- Arial Narrow ships with the game
local WHITE = "Interface\\Buttons\\WHITE8X8"
local GOLD = { 1, 0.82, 0 }

local function Flat(f, r, g, b, a)
	f:SetBackdrop({ bgFile = WHITE, edgeFile = WHITE, edgeSize = 1 })
	f:SetBackdropColor(r, g, b, a)
	f:SetBackdropBorderColor(0, 0, 0, 1)
end

local function Text(parent, size, layer)
	local fs = parent:CreateFontString(nil, layer or "OVERLAY")
	fs:SetFont(FONT, size, "OUTLINE")
	return fs
end

local frame = CreateFrame("Frame", "ConsumeClockFrame", UIParent, "BackdropTemplate")
frame:SetSize(READY_W + TRACK_W, HEIGHT)
Flat(frame, 0.06, 0.06, 0.06, 0.9)
frame:SetMovable(true)
frame:SetClampedToScreen(true)
frame:RegisterForDrag("LeftButton")
-- The bar holds secure buttons, so the game blocks moving, resizing, showing or
-- hiding it in combat. A drag still going when combat starts is ended there.
local moving = false
local function EndDrag()
	if not moving then return end
	moving = false
	frame:StopMovingOrSizing()
	local p, _, rp, x, y = frame:GetPoint()
	db.point = { p, "UIParent", rp, x, y }
end
frame:SetScript("OnDragStart", function(self)
	if db.locked or InCombatLockdown() then return end
	moving = true
	self:StartMoving()
end)
frame:SetScript("OnDragStop", EndDrag)
frame:Hide()

-- Second, lighter 1px line outside the black border, as ElvUI draws it.
local outer = CreateFrame("Frame", nil, frame, "BackdropTemplate")
outer:SetPoint("TOPLEFT", -1, 1)
outer:SetPoint("BOTTOMRIGHT", 1, -1)
outer:SetFrameLevel(math.max(0, frame:GetFrameLevel() - 1))
outer:SetBackdrop({ edgeFile = WHITE, edgeSize = 1 })
outer:SetBackdropBorderColor(0.17, 0.17, 0.17, 1)

local nowLine = frame:CreateTexture(nil, "ARTWORK")
nowLine:SetColorTexture(1, 1, 1, 1)
nowLine:SetPoint("TOPLEFT", frame, "TOPLEFT", READY_W, -1)
nowLine:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", READY_W, 1)
nowLine:SetWidth(1)

-- Header above the bar: title (or simulator state) left, fight clock right.
local title = Text(frame, 13)
title:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", 1, 3)
title:SetTextColor(0.9, 0.9, 0.9)
local clock = Text(frame, 13)
clock:SetPoint("BOTTOMRIGHT", frame, "TOPRIGHT", -1, 3)
clock:SetTextColor(0.9, 0.9, 0.9)

local function TrackX(dt) -- left edge of an icon dt seconds from now
	return READY_W + 3 + dt / db.window * (TRACK_W - ICON - 7)
end

-- Tick marks on the track: every 15/30/60/120s, whichever keeps the
-- labels at least 40 pixels apart at the current width. Labels sit under the bar.
local ticks = {}
local function LayoutTicks()
	for _, t in ipairs(ticks) do t.tex:Hide(); t.label:Hide() end
	local pxPerSec = (TRACK_W - ICON - 7) / db.window
	local stepS = 120
	for _, c in ipairs({ 15, 30, 60 }) do
		if c * pxPerSec >= 40 then stepS = c; break end
	end
	local i = 0
	for s = stepS, db.window, stepS do
		i = i + 1
		local t = ticks[i]
		if not t then
			t = { tex = frame:CreateTexture(nil, "BORDER"), label = Text(frame, 12) }
			t.tex:SetColorTexture(0.15, 0.15, 0.15, 1)
			t.label:SetTextColor(0.55, 0.55, 0.55)
			ticks[i] = t
		end
		local x = TrackX(s) + ICON / 2
		t.tex:ClearAllPoints()
		t.tex:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -1)
		t.tex:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", x, 1)
		t.tex:SetWidth(1); t.tex:Show()
		t.label:ClearAllPoints(); t.label:SetPoint("TOP", frame, "BOTTOMLEFT", x, -3)
		t.label:SetText(string.format("%d:%02d", math.floor(s / 60), s % 60)); t.label:Show()
	end
end

local function MakeIcon(parent)
	local b = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	b:SetSize(ICON, ICON)
	b:SetFrameLevel(parent:GetFrameLevel() + 5)
	Flat(b, 0, 0, 0, 1)
	b.tex = b:CreateTexture(nil, "ARTWORK")
	b.tex:SetPoint("TOPLEFT", 1, -1)
	b.tex:SetPoint("BOTTOMRIGHT", -1, 1)
	b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.text = Text(b, 17)
	b.text:SetPoint("CENTER", 1, 0)
	-- Simulator only: click an icon to "use" it.
	b:SetScript("OnMouseUp", function(self)
		if sim and self.index then SimUse(self.index) end
	end)
	b:EnableMouse(false)
	b:Hide()
	return b
end

-- Put icons on the timeline. list = { { icon =, x = left edge, i = entry index } }.
-- Icons that would overlap are fanned like a hand of cards: the soonest (or, at
-- the same time, the higher priority) in front, the rest peeking out behind it
-- to the right and a little higher. level = frame level of the front card.
local FAN_X, FAN_Y = 11, 3
local function PlaceOnTrack(list, level)
	table.sort(list, function(a, b)
		if math.abs(a.x - b.x) > 0.5 then return a.x < b.x end
		return a.i < b.i
	end)
	local maxX = TrackX(db.window)
	local first = 1
	while list[first] do
		-- Find the run of icons that overlap, spreading them as we go.
		local last = first
		while list[last + 1] and list[last + 1].x < list[last].x + ICON do
			last = last + 1
			list[last].x = math.min(maxX, math.max(list[last].x, list[last - 1].x + FAN_X))
		end
		for k = first, last do
			local l = list[k]
			local y = (k - (first + last) / 2) * FAN_Y
			l.icon:SetFrameLevel(math.max(level - 3, level - (k - first)))
			l.icon:ClearAllPoints()
			l.icon:SetPoint("LEFT", frame, "LEFT", l.x, math.max(-3, math.min(3, y)))
		end
		first = last + 1
	end
end

-- "Coming later": a small icon just past the right end of the bar for an
-- entry that is on its way but beyond the timeline, with the time left.
local MINI = 18
local function MakeMini(parent)
	local b = CreateFrame("Frame", nil, parent, "BackdropTemplate")
	b:SetSize(MINI, MINI)
	Flat(b, 0, 0, 0, 1)
	b.tex = b:CreateTexture(nil, "ARTWORK")
	b.tex:SetPoint("TOPLEFT", 1, -1)
	b.tex:SetPoint("BOTTOMRIGHT", -1, 1)
	b.tex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	b.text = Text(b, 11)
	b.text:SetPoint("LEFT", b, "RIGHT", 2, 0)
	b.text:SetTextColor(0.75, 0.75, 0.75)
	b:Hide()
	return b
end

local function Later(d) -- 4:12 under ten minutes, 14m beyond
	if d < 600 then return string.format("%d:%02d", math.floor(d / 60), math.floor(d % 60)) end
	return string.format("%dm", math.floor(d / 60))
end

local icons = {}   -- [entryIndex] = { main = icon, ghosts = { icon, icon }, mini = small icon }
local function IconsFor(i)
	local set = icons[i]
	if not set then
		set = { main = MakeIcon(frame), ghosts = {}, mini = MakeMini(frame) }
		set.main.index = i
		for g = 1, GHOSTS do set.ghosts[g] = MakeIcon(frame) end
		icons[i] = set
	end
	return set
end

----------------------------------------------------------------------
-- Click to use
----------------------------------------------------------------------
-- An invisible secure button sits over each spot in the ready box. Addons can't
-- move or change these in combat, so every entry keeps one fixed spot.
local slots = {}       -- entry index -> its spot in the ready box
local buttons = {}     -- spot -> secure button
local layoutPending = false -- a change was asked for in combat; apply it after

-- True in combat, and remembers to apply the change when combat ends.
local function Deferred()
	if InCombatLockdown() then layoutPending = true; return true end
	return false
end

-- Items list every id in order of preference; ones you don't have do nothing.
-- This way a click still works if you run out of the first one mid-fight.
local function UseMacro(e)
	if e.kind ~= "item" then return "/cast " .. e.spell end
	local lines = {}
	for i, id in ipairs(e.ids) do lines[i] = "/use item:" .. id end
	return table.concat(lines, "\n")
end

local function SlotX(slot) return 4 + (slot - 1) * (ICON + 4) end

local function LayoutButtons(combatStarting)
	if not db or Deferred() then return end
	-- Off during a simulation and while the options are open, so a click there
	-- never spends a real consume.
	local live = not sim and (not configOpen or (combatStarting and InGroupInstance()))
	wipe(slots)
	local n = 0
	for i, e in ipairs(db.entries) do
		if not e.disabled then
			n = n + 1
			slots[i] = math.min(n, READY_SLOTS)
			if n <= READY_SLOTS then
				local b = buttons[n]
				if not b then
					b = CreateFrame("Button", "ConsumeClockButton" .. n, frame, "SecureActionButtonTemplate")
					b:SetSize(ICON, ICON)
					b:SetPoint("LEFT", frame, "LEFT", SlotX(n), 0)
					b:SetFrameLevel(frame:GetFrameLevel() + 10)
					b:RegisterForClicks("LeftButtonUp")
					b:SetAttribute("useOnKeyDown", false)
					b:SetAttribute("type", "macro")
					b.hover = b:CreateTexture(nil, "HIGHLIGHT")
					b.hover:SetAllPoints()
					b.hover:SetColorTexture(1, 1, 1, 0.25)
					buttons[n] = b
				end
				b:SetAttribute("macrotext", UseMacro(e))
				if live then b:Show() else b:Hide() end
			end
		end
	end
	for k = n + 1, #buttons do buttons[k]:Hide() end
end

----------------------------------------------------------------------
-- Update loop
----------------------------------------------------------------------
local elapsedAcc = 0
local function Update(self, elapsed)
	elapsedAcc = elapsedAcc + elapsed
	if elapsedAcc < 0.03 then return end
	elapsedAcc = 0

	local now = Now()
	if fightStart then
		local s = math.floor(now - fightStart)
		clock:SetText(string.format("%d:%02d", math.floor(s / 60), s % 60))
		if sim then
			title:SetText(string.format("|cffff9900%s x%g|r  %s", sim.replay and "REPLAY" or "SIM", sim.speed,
				sim.replay and sim.replay.name or (sim.auto and "auto-use" or "click icons to use")))
		else
			title:SetText("CONSUMES")
		end
	else
		title:SetText("CONSUMES")
		clock:SetText("|cff8c8c8cwaiting for a boss|r")
	end

	-- Replay: apply the logged uses at their logged times.
	if sim and sim.replay then
		local log = sim.replay.uses
		while log[sim.step] and log[sim.step][1] <= now do
			local label = log[sim.step][2]
			for i, e in ipairs(db.entries) do
				if e.label == label or e.spell == label then
					if e.kind == "buff" then sim.buffExp[i] = log[sim.step][1] + (e.duration or 600)
					else sim.used[i] = log[sim.step][1] end
				end
			end
			sim.step = sim.step + 1
		end
	end

	local coming, ghosts = {}, {} -- icons to place on the timeline
	local later = {}   -- entries past the timeline: { set =, t =, tex = }
	local blinkOn = math.floor(GetTime() / 0.45) % 2 == 0 -- ready border blink
	for i, e in ipairs(db.entries) do
		local set = IconsFor(i)
		local t = not e.disabled and ReadyAt(e, now, i) -- disabled entries are hidden
		if fightStart and not e.disabled then TrackUse(e, i, t, now) end
		local tex, have = EntryIcon(e)
		local main = set.main
		if main:IsMouseEnabled() ~= (sim ~= nil) then main:EnableMouse(sim ~= nil) end
		for _, g in ipairs(set.ghosts) do g:Hide() end
		set.mini:Hide()

		if t and not have then
			-- None in your bags: a gray icon in its spot, with no timeline,
			-- blink or sound.
			main.tex:SetTexture(tex or 134400)
			main.tex:SetDesaturated(true)
			main:ClearAllPoints()
			main:SetPoint("LEFT", frame, "LEFT", SlotX(slots[i] or READY_SLOTS), 0)
			main:SetAlpha(0.6)
			main:SetBackdropBorderColor(0, 0, 0, 1)
			main.text:SetText("")
			main:Show()
			alerted[i] = nil
		elseif not t or t - now > db.window then
			main:Hide()
			alerted[i] = nil
			if t then later[#later + 1] = { set = set, t = t, tex = tex } end
		else
			main.tex:SetTexture(tex or 134400)
			main.tex:SetDesaturated(false)
			if t <= now then
				-- Ready: park it in its spot, blink the border, alert once.
				main:ClearAllPoints()
				main:SetPoint("LEFT", frame, "LEFT", SlotX(slots[i] or READY_SLOTS), 0)
				main:SetAlpha(fightStart and 1 or 0.6)
				if blinkOn and fightStart then main:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
				else main:SetBackdropBorderColor(0, 0, 0, 1) end
				main.text:SetText("")
				if not alerted[i] then
					alerted[i] = true
					if db.sound and fightStart then PlaySound(8959, "Master") end -- raid warning
				end
				if sim and sim.auto then
					sim.readySince[i] = sim.readySince[i] or GetTime()
					if GetTime() - sim.readySince[i] >= SIM_AUTO_DELAY then SimUse(i) end
				end
			else
				coming[#coming + 1] = { icon = main, x = TrackX(t - now), i = i }
				main:SetAlpha(fightStart and 1 or 0.6)
				main:SetBackdropBorderColor(0, 0, 0, 1)
				local d = t - now
				main.text:SetText(d <= 10 and string.format("|cffffd100%d|r", math.ceil(d))
					or string.format("%d", math.floor(d)))
				alerted[i] = nil
			end
			main:Show()

			-- Ghosts: the later uses, if you keep using it on cooldown.
			if e.interval then
				local base = math.max(t, now)
				for g = 1, GHOSTS do
					local gt = base + g * e.interval
					if gt - now > db.window then break end
					local gh = set.ghosts[g]
					gh.tex:SetTexture(tex or 134400)
					gh.tex:SetDesaturated(true)
					gh:SetAlpha(0.3)
					gh.text:SetText("")
					ghosts[#ghosts + 1] = { icon = gh, x = TrackX(gt - now), i = i }
					gh:Show()
				end
			end
		end
	end

	-- Real icons in front of ghosts, and both under the click buttons (+10).
	PlaceOnTrack(coming, frame:GetFrameLevel() + 9)
	PlaceOnTrack(ghosts, frame:GetFrameLevel() + 5)

	-- Coming later: soonest at the top, stacked down the right end of the bar.
	table.sort(later, function(a, b) return a.t < b.t end)
	for k, l in ipairs(later) do
		local m = l.set.mini
		local col, row = math.floor((k - 1) / 2), (k - 1) % 2
		m.tex:SetTexture(l.tex or 134400)
		m.text:SetText(Later(l.t - now))
		m:ClearAllPoints()
		if row == 0 then m:SetPoint("TOPLEFT", frame, "TOPRIGHT", 4 + col * 52, 0)
		else m:SetPoint("BOTTOMLEFT", frame, "BOTTOMRIGHT", 4 + col * 52, 0) end
		m:Show()
	end
end
frame:SetScript("OnUpdate", function(self, elapsed)
	Update(self, elapsed)
	if sim and sim.replay and Now() >= sim.replay.dur then Stop() end
end)

----------------------------------------------------------------------
-- Start / stop
----------------------------------------------------------------------
local function Start(reason)
	if sim then sim = nil; fightStart = nil end -- a real pull ends the simulator
	if fightStart then return end
	fightStart = GetTime()
	wipe(uses); wipe(useSeen); wipe(wasReady)
	wipe(alerted)
	ns.UpdateVisibility()
	if reason then Print("started (" .. reason .. ")") end
end

local function MMSS(s) return string.format("%d:%02d", math.floor(s / 60), math.floor(s % 60)) end

-- After a fight: how many times each entry was used, on one chat line. Each
-- entry has its own color, so no commas are needed. A zero is red.
local SUMMARY_COLORS = { "7dff9a", "c79cff", "ffd100", "66ccff", "ffa64d", "ff9ad5" }
local function Summary()
	local parts = {}
	for i, e in ipairs(db.entries) do
		if not e.disabled then
			local n = uses[i] or 0
			parts[#parts + 1] = string.format("|cff%s%s|r |cff%s%d|r", SUMMARY_COLORS[#parts % #SUMMARY_COLORS + 1],
				e.label, n > 0 and "ffffff" or "ff4040", n)
		end
	end
	Print((sim and (sim.replay and "Replay " or "Sim ") or "") .. MMSS(Now() - fightStart) .. "  "
		.. table.concat(parts, "  "))
end

local function SimBlocked()
	if not InCombatLockdown() then return false end
	Print("can't start a simulation in combat")
	return true
end

local function StartSim(speed, auto, replay)
	sim = { realStart = GetTime(), speed = speed, auto = auto, used = {}, buffExp = {}, readySince = {},
		replay = replay, step = 1 }
	for i, e in ipairs(db.entries) do
		-- Start buffs up, with the warning due 15 seconds in.
		if e.kind == "buff" then sim.buffExp[i] = (e.warn or 30) + 15 end
		-- Replay: a cooldown still running from an earlier pull.
		local left = replay and replay.cd and (replay.cd[e.label] or replay.cd[e.spell])
		if left and e.kind ~= "buff" then sim.used[i] = left - (e.interval or 120) end
	end
	wipe(alerted)
	wipe(uses); wipe(useSeen); wipe(wasReady)
	fightStart = 0
	LayoutButtons()
	ns.UpdateVisibility()
end

function Stop()
	if fightStart and Now() - fightStart >= 20 then Summary() end
	sim = nil
	fightStart = nil
	inEncounter = false
	LayoutButtons()
	ns.UpdateVisibility()
end

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------
local ev = CreateFrame("Frame")
local function SafeRegister(event) pcall(ev.RegisterEvent, ev, event) end

ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, event, ...)
	if event == "ADDON_LOADED" then
		if ... ~= ADDON then return end
		ConsumeClockDB = ConsumeClockDB or {}
		db = ConsumeClockDB
		if db.entries then
			-- v0.1 had Inner Fire as a buff entry; Inner Focus replaces it.
			for i, e in ipairs(db.entries) do
				if e.kind == "buff" and e.spell == "Inner Fire" then
					db.entries[i] = { label = "Inner Focus", kind = "spell", spell = "Inner Focus", interval = 180, first = 0 }
				end
			end
			SortEntries(db.entries)
		end
		CopyDefaults(DEFAULTS, db)
		for i, e in ipairs(db.entries) do
			-- Super Mana Potion (listed first) has no icon on Forever; show Major.
			if e.label == "Mana Potion" and not e.show then e.show = 13444 end
			-- v0.1 guessed a 2-minute cooldown; it is 10 minutes.
			if e.spell == "Dark Sacrifice" and e.interval == 120 then e.interval = 600 end
			-- v0.2 tried Dark Rune before Demonic Rune; Demonic (soulbound) goes first.
			if e.kind == "item" and e.ids and e.ids[1] == 20520 and e.ids[2] == 12662 then
				e.ids = { 12662, 20520 }; e.show = 20520
			end
		end
		frame:ClearAllPoints()
		frame:SetPoint(unpack(db.point))
		db.scale = math.max(0.3, math.min(1.2, db.scale)) -- range changed in 0.2
		frame:SetScale(db.scale)
		ns.ApplyWidth() -- also lays out the ticks
		ns.ApplyLock()
		LayoutButtons()
		SafeRegister("ENCOUNTER_START")
		SafeRegister("ENCOUNTER_END")
		ev:RegisterEvent("PLAYER_REGEN_DISABLED")
		ev:RegisterEvent("PLAYER_REGEN_ENABLED")
		ev:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
		ev:RegisterEvent("PLAYER_ENTERING_WORLD")
		ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
		self:UnregisterEvent("ADDON_LOADED")
	elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
		-- Leaving the instance mid-fight (release, hearth) ends the fight.
		if fightStart and not sim and not InGroupInstance() then Stop() end
		ns.UpdateVisibility()
	elseif event == "ENCOUNTER_START" then
		-- The game's own boss-pull event is the only automatic start. Guessing
		-- from targets started the clock on trash when someone targeted a boss.
		local _, name = ...
		if not InGroupInstance() then return end
		inEncounter = true
		Start(name)
	elseif event == "ENCOUNTER_END" then
		Stop()
	elseif event == "PLAYER_REGEN_DISABLED" then
		-- Last moment the bar can change. In an instance, end any simulation so
		-- the buttons are ready for the fight.
		EndDrag()
		if InGroupInstance() then
			if sim then Stop() end
			LayoutButtons(true)
		end
	elseif event == "PLAYER_REGEN_ENABLED" then
		if layoutPending then
			layoutPending = false
			ns.ApplyScale(); ns.ApplyWidth(); ns.ApplyPosition(); ns.ApplyLock()
		end
		LayoutButtons()
		-- Ends a manual start. Boss fights end with ENCOUNTER_END.
		if not inEncounter and not sim then Stop() end
	elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
		local unit, _, spellID = ...
		if not Readable(unit, spellID) or unit ~= "player" then return end
		local name = (C_Spell and C_Spell.GetSpellName and C_Spell.GetSpellName(spellID))
			or (GetSpellInfo and GetSpellInfo(spellID))
		if name and not IsSecret(name) then lastCast[name] = GetTime() end
	end
end)

----------------------------------------------------------------------
-- Slash commands
----------------------------------------------------------------------
----------------------------------------------------------------------
-- Shared with Config.lua
----------------------------------------------------------------------
-- Shown in dungeons and raids (idle between bosses, live on a boss pull),
-- during a manual start, sim or replay, and while the options are open.
-- Hidden everywhere else.
function ns.UpdateVisibility()
	if not db then return end
	local show = fightStart ~= nil or InGroupInstance() or configOpen
	if show == frame:IsShown() or Deferred() then return end
	if show then frame:Show() else frame:Hide() end
end
function ns.SetConfigOpen(open) configOpen = open; LayoutButtons(); ns.UpdateVisibility() end
-- Locked: clicks pass through to the game, except on the ready box.
function ns.ApplyLock()
	if not Deferred() then frame:EnableMouse(not db.locked) end
	ns.UpdateVisibility()
end
function ns.ApplyScale() if not Deferred() then frame:SetScale(db.scale) end end
function ns.ApplyWidth()
	if Deferred() then return end
	TRACK_W = db.width
	frame:SetWidth(READY_W + TRACK_W)
	LayoutTicks()
end
function ns.ApplyPosition()
	if Deferred() then return end
	frame:ClearAllPoints(); frame:SetPoint(unpack(db.point))
end
function ns.ResetPosition()
	db.point = { "CENTER", "UIParent", "CENTER", 0, -180 }
	ns.ApplyPosition()
end
function ns.DB() return db end
function ns.IsRunning() return fightStart ~= nil, sim ~= nil end
ns.LayoutTicks = LayoutTicks
ns.LayoutButtons = LayoutButtons
ns.SimBlocked = SimBlocked
ns.StartSim = StartSim
ns.Stop = function() Stop() end
ns.MMSS = MMSS
ns.Print = Print

SLASH_CONSUMECLOCK1 = "/cclock"
SLASH_CONSUMECLOCK2 = "/consumeclock"
SlashCmdList.CONSUMECLOCK = function(msg)
	local cmd, arg = strsplit(" ", strtrim(msg or ""):lower(), 2)
	if cmd == "start" then
		Start("manual")
	elseif cmd == "sim" then
		if SimBlocked() then return end
		local manual = arg and arg:find("manual")
		local speed = tonumber(arg and arg:match("[%d%.]+")) or 4
		speed = math.max(1, math.min(20, speed))
		StartSim(speed, not manual)
		Print(string.format("simulating a fight at %gx speed. %s /cclock stop to end.", speed,
			manual and "Click a ready icon to use it." or "Ready icons are used after a few seconds."))
	elseif cmd == "replay" then
		local list = ConsumeClockReplays or {}
		local n = tonumber(arg and arg:match("^(%d+)"))
		if not n or not list[n] then
			Print("real pulls (Hyjal, Dec 16). /cclock replay <number> [speed], default 8x:")
			for i, r in ipairs(list) do Print(string.format("%d. %s, %s, %d use%s", i, r.name, MMSS(r.dur), #r.uses, #r.uses == 1 and "" or "s")) end
			return
		end
		if SimBlocked() then return end
		local speed = tonumber(arg:match("^%d+%s+([%d%.]+)")) or 8
		speed = math.max(1, math.min(20, speed))
		StartSim(speed, false, list[n])
		Print(string.format("replaying %s at %gx. Icons are used when you used them that night.", list[n].name, speed))
	elseif cmd == "stop" then
		Stop(); Print("stopped")
	elseif cmd == "" or cmd == "config" or cmd == "options" then
		ns.ToggleConfig()
	elseif cmd == "lock" then
		db.locked = true; ns.ApplyLock()
		Print("locked. Clicks pass through, except on the ready icons.")
	elseif cmd == "unlock" then
		db.locked = false; ns.ApplyLock(); Print("unlocked. Drag to move.")
	elseif cmd == "sound" then
		db.sound = not db.sound; Print("sound " .. (db.sound and "on" or "off"))
	elseif cmd == "window" and tonumber(arg) then
		db.window = math.max(30, math.min(600, tonumber(arg))); LayoutTicks()
		Print("timeline shows " .. db.window .. " seconds")
	elseif cmd == "list" then
		for i, e in ipairs(db.entries) do
			Print(string.format("%d. %s (%s, first %ds%s)", i, e.label, e.kind, e.first or 0,
				e.interval and (", every " .. e.interval .. "s") or (", warn " .. (e.warn or 30) .. "s")))
		end
	elseif cmd == "reset" then
		ConsumeClockDB = nil; Print("settings reset. /reload to apply.")
	else
		Print("/cclock opens options. Also: start | stop | sim [speed] [manual] | replay [n] [speed] | lock | unlock | sound | window <sec> | list | reset")
	end
end
