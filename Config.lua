-- Consume Clock options window. Open with /cclock.

local ADDON, ns = ...

local W = 430
local PAD = 16

local panel = CreateFrame("Frame", "ConsumeClockConfig", UIParent, "BackdropTemplate")
panel:SetWidth(W)
panel:SetPoint("CENTER")
panel:SetFrameStrata("DIALOG")
panel:SetMovable(true)
panel:SetClampedToScreen(true)
panel:EnableMouse(true)
panel:SetBackdrop({
	bgFile = "Interface\\Buttons\\WHITE8X8",
	edgeFile = "Interface\\Buttons\\WHITE8X8", edgeSize = 1,
	insets = { left = 1, right = 1, top = 1, bottom = 1 },
})
panel:SetBackdropColor(0.07, 0.07, 0.08, 0.94)
panel:SetBackdropBorderColor(0, 0, 0, 1)
panel:SetScript("OnMouseDown", function(self) self:StartMoving() end)
panel:SetScript("OnMouseUp", function(self) self:StopMovingOrSizing() end)
panel:Hide()
tinsert(UISpecialFrames, "ConsumeClockConfig") -- Escape closes it

local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -2, -2)

local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
title:SetPoint("TOPLEFT", PAD, -14)
title:SetText("Consume Clock")

----------------------------------------------------------------------
-- Small builders
----------------------------------------------------------------------
local y = -44 -- running layout cursor

local function Header(text)
	local h = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
	h:SetPoint("TOPLEFT", PAD, y)
	h:SetText(text)
	local line = panel:CreateTexture(nil, "ARTWORK")
	line:SetColorTexture(1, 0.82, 0, 0.25)
	line:SetHeight(1)
	line:SetPoint("LEFT", h, "RIGHT", 8, 0)
	line:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
	y = y - 22
end

local n = 0
local function Check(text, x, yy, onClick)
	n = n + 1
	local cb = CreateFrame("CheckButton", "ConsumeClockCfgCheck" .. n, panel, "UICheckButtonTemplate")
	cb:SetSize(24, 24)
	cb:SetPoint("TOPLEFT", x, yy)
	local label = cb.Text or _G[cb:GetName() .. "Text"]
	label:SetText(text)
	label:SetFontObject("GameFontHighlight")
	cb:SetScript("OnClick", function(self) onClick(self:GetChecked() and true or false) end)
	return cb
end

local function Button(text, width, onClick)
	local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
	b:SetSize(width, 22)
	b:SetText(text)
	b:SetScript("OnClick", onClick)
	return b
end

local function Slider(label, minV, maxV, step, fmt, onChange)
	n = n + 1
	local name = "ConsumeClockCfgSlider" .. n
	local s = CreateFrame("Slider", name, panel, "OptionsSliderTemplate")
	s:SetPoint("TOPLEFT", PAD + 4, y - 14)
	s:SetWidth(W - 2 * PAD - 8)
	s:SetMinMaxValues(minV, maxV)
	s:SetValueStep(step)
	if s.SetObeyStepOnDrag then s:SetObeyStepOnDrag(true) end
	local low = s.Low or _G[name .. "Low"]
	local high = s.High or _G[name .. "High"]
	local text = s.Text or _G[name .. "Text"]
	low:SetText(string.format(fmt, minV))
	high:SetText(string.format(fmt, maxV))
	s:SetScript("OnValueChanged", function(self, v)
		v = tonumber(string.format("%.2f", math.floor(v / step + 0.5) * step))
		text:SetText(label .. ": " .. string.format(fmt, v))
		onChange(v)
	end)
	y = y - 48
	return s
end

local function NumberBox(parent, width)
	local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	e:SetSize(width, 20)
	e:SetAutoFocus(false)
	e:SetNumeric(true)
	e:SetMaxLetters(4)
	e:SetJustifyH("CENTER")
	return e
end

----------------------------------------------------------------------
-- Bar
----------------------------------------------------------------------
Header("Bar")
local cbLock = Check("Lock bar (clicks pass through)", PAD, y, function(v)
	ns.DB().locked = v; ns.ApplyLock()
end)
local cbSound = Check("Sound when ready", PAD + 250, y, function(v) ns.DB().sound = v end)
y = y - 30

local slWindow = Slider("Timeline length", 60, 300, 15, "%ds", function(v)
	local db = ns.DB()
	if db.window ~= v then db.window = v; ns.LayoutTicks() end
end)
local slScale = Slider("Bar size", 0.3, 1.2, 0.05, "%.2f", function(v)
	ns.DB().scale = v; ns.ApplyScale()
end)
local slWidth = Slider("Bar width", 200, 800, 20, "%dpx", function(v)
	local db = ns.DB()
	if db.width ~= v then db.width = v; ns.ApplyWidth() end
end)
local btnReset = Button("Reset bar position", 150, function() ns.ResetPosition() end)
btnReset:SetPoint("TOPLEFT", PAD, y)
y = y - 36

----------------------------------------------------------------------
-- Consumes (one row per entry, built on show)
----------------------------------------------------------------------
Header("Consumes")
local colFirst = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
colFirst:SetPoint("TOPLEFT", PAD + 226, y)
colFirst:SetText("First reminder (s)")
local colCd = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
colCd:SetPoint("TOPLEFT", PAD + 334, y)
colCd:SetText("Cooldown (s)")
y = y - 16

local entriesTop = y
local rows = {}
local ROW_H = 28

local function SaveNumber(box, e, key, minV)
	local v = tonumber(box:GetText())
	if v and v >= minV then e[key] = v end
	box:SetText(tostring(e[key] or 0))
	box:ClearFocus()
end

local function Row(i)
	local r = rows[i]
	if r then return r end
	r = CreateFrame("Frame", nil, panel)
	r:SetSize(W - 2 * PAD, ROW_H)
	r:SetPoint("TOPLEFT", PAD, entriesTop - (i - 1) * ROW_H)
	r.check = CreateFrame("CheckButton", nil, r, "UICheckButtonTemplate")
	r.check:SetSize(24, 24)
	r.check:SetPoint("LEFT", 0, 0)
	r.icon = r:CreateTexture(nil, "ARTWORK")
	r.icon:SetSize(20, 20)
	r.icon:SetPoint("LEFT", r.check, "RIGHT", 4, 0)
	r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
	r.label:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
	r.first = NumberBox(r, 50)
	r.first:SetPoint("LEFT", r, "LEFT", 236, 0)
	r.cd = NumberBox(r, 50)
	r.cd:SetPoint("LEFT", r, "LEFT", 338, 0)
	rows[i] = r
	return r
end

local function EntryTexture(e)
	if e.kind == "item" then
		local get = (C_Item and C_Item.GetItemIconByID) or GetItemIcon
		return get and get(e.show or e.ids[1])
	end
	if C_Spell and C_Spell.GetSpellTexture then return C_Spell.GetSpellTexture(e.spell) end
	return GetSpellTexture and GetSpellTexture(e.spell)
end

local function RefreshEntries()
	local db = ns.DB()
	for i, e in ipairs(db.entries) do
		local r = Row(i)
		r.label:SetText(e.label)
		r.icon:SetTexture(EntryTexture(e) or 134400)
		r.check:SetChecked(not e.disabled)
		r.check:SetScript("OnClick", function(self) e.disabled = not self:GetChecked() or nil; ns.LayoutButtons() end)
		r.first:SetText(tostring(e.first or 0))
		local key = e.kind == "buff" and "warn" or "interval"
		r.cd:SetText(tostring(e[key] or 0))
		r.first:SetScript("OnEnterPressed", function(self) SaveNumber(self, e, "first", 0) end)
		r.first:SetScript("OnEditFocusLost", function(self) SaveNumber(self, e, "first", 0) end)
		r.cd:SetScript("OnEnterPressed", function(self) SaveNumber(self, e, key, 1) end)
		r.cd:SetScript("OnEditFocusLost", function(self) SaveNumber(self, e, key, 1) end)
		r:Show()
	end
	for i = #db.entries + 1, #rows do rows[i]:Hide() end
	return #db.entries
end

-- Practice section sits under the rows; its position depends on the row count.
local practice = CreateFrame("Frame", nil, panel)
practice:SetSize(W, 190)

local note = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
note:SetPoint("TOPLEFT", practice, "TOPLEFT", PAD, 4)
note:SetPoint("RIGHT", panel, "RIGHT", -PAD, 0)
note:SetJustifyH("LEFT")
note:SetText("In fights the real cooldown is read from the game. The cooldown here draws the faded later icons.")

----------------------------------------------------------------------
-- Practice (simulator and replays)
----------------------------------------------------------------------
local pHeader = practice:CreateFontString(nil, "OVERLAY", "GameFontNormal")
pHeader:SetPoint("TOPLEFT", PAD, -34)
pHeader:SetText("Practice")
local pLine = practice:CreateTexture(nil, "ARTWORK")
pLine:SetColorTexture(1, 0.82, 0, 0.25)
pLine:SetHeight(1)
pLine:SetPoint("LEFT", pHeader, "RIGHT", 8, 0)
pLine:SetPoint("RIGHT", practice, "RIGHT", -PAD, 0)

n = n + 1
local speedName = "ConsumeClockCfgSlider" .. n
local slSpeed = CreateFrame("Slider", speedName, practice, "OptionsSliderTemplate")
slSpeed:SetPoint("TOPLEFT", PAD + 4, -70)
slSpeed:SetWidth(W - 2 * PAD - 8)
slSpeed:SetMinMaxValues(1, 20)
slSpeed:SetValueStep(1)
if slSpeed.SetObeyStepOnDrag then slSpeed:SetObeyStepOnDrag(true) end
;(slSpeed.Low or _G[speedName .. "Low"]):SetText("1x")
;(slSpeed.High or _G[speedName .. "High"]):SetText("20x")
slSpeed:SetScript("OnValueChanged", function(self, v)
	v = math.floor(v + 0.5)
	;(self.Text or _G[speedName .. "Text"]):SetText("Speed: " .. v .. "x")
	ns.DB().simSpeed = v
end)

local cbManual = CreateFrame("CheckButton", "ConsumeClockCfgManual", practice, "UICheckButtonTemplate")
cbManual:SetSize(24, 24)
cbManual:SetPoint("TOPLEFT", PAD, -100)
local manualText = cbManual.Text or _G.ConsumeClockCfgManualText
manualText:SetFontObject("GameFontHighlight")
manualText:SetText("Click icons to use them")
cbManual:SetScript("OnClick", function(self) ns.DB().simManual = self:GetChecked() and true or nil end)

local btnSim = CreateFrame("Button", nil, practice, "UIPanelButtonTemplate")
btnSim:SetSize(120, 22)
btnSim:SetPoint("TOPRIGHT", -PAD, -100)
btnSim:SetText("Simulate fight")
btnSim:SetScript("OnClick", function()
	local db = ns.DB()
	if ns.SimBlocked() then return end
	ns.Stop()
	ns.StartSim(db.simSpeed or 4, not db.simManual)
end)

-- Replay picker
local dd = CreateFrame("Frame", "ConsumeClockCfgReplay", practice, "UIDropDownMenuTemplate")
dd:SetPoint("TOPLEFT", PAD - 16, -130)
UIDropDownMenu_SetWidth(dd, 220)
local picked = 1
local function ReplayText(i)
	local r = ConsumeClockReplays and ConsumeClockReplays[i]
	return r and string.format("%d. %s, %s", i, r.name, ns.MMSS(r.dur)) or "No replays"
end
UIDropDownMenu_Initialize(dd, function(self, level)
	for i in ipairs(ConsumeClockReplays or {}) do
		local info = UIDropDownMenu_CreateInfo()
		info.text = ReplayText(i)
		info.checked = (picked == i)
		info.func = function() picked = i; UIDropDownMenu_SetText(dd, ReplayText(i)) end
		UIDropDownMenu_AddButton(info, level)
	end
end)

local btnReplay = CreateFrame("Button", nil, practice, "UIPanelButtonTemplate")
btnReplay:SetSize(120, 22)
btnReplay:SetPoint("TOPRIGHT", -PAD, -132)
btnReplay:SetText("Replay pull")
btnReplay:SetScript("OnClick", function()
	local r = ConsumeClockReplays and ConsumeClockReplays[picked]
	if not r then return end
	if ns.SimBlocked() then return end
	ns.Stop()
	ns.StartSim(ns.DB().simSpeed or 8, false, r)
	ns.Print("replaying " .. r.name .. ". Icons are used when you used them that night.")
end)

local btnStop = CreateFrame("Button", nil, practice, "UIPanelButtonTemplate")
btnStop:SetSize(120, 22)
btnStop:SetPoint("TOPRIGHT", -PAD, -162)
btnStop:SetText("Stop")
btnStop:SetScript("OnClick", function() ns.Stop() end)

local status = practice:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
status:SetPoint("LEFT", practice, "TOPLEFT", PAD, -173)

local acc = 0
practice:SetScript("OnUpdate", function(self, elapsed)
	acc = acc + elapsed
	if acc < 0.25 then return end
	acc = 0
	local running, simulating = ns.IsRunning()
	status:SetText(not running and "|cff888888Not running|r"
		or simulating and "|cffff9900Simulation running|r" or "|cff44ff44Boss fight running|r")
	btnStop:SetEnabled(running)
end)

----------------------------------------------------------------------
-- Show / toggle
----------------------------------------------------------------------
panel:SetScript("OnHide", function() ns.SetConfigOpen(false) end)
panel:SetScript("OnShow", function()
	ns.SetConfigOpen(true)
	local db = ns.DB()
	cbLock:SetChecked(db.locked)
	cbSound:SetChecked(db.sound)
	slWindow:SetValue(db.window)
	slScale:SetValue(db.scale or 1)
	slWidth:SetValue(db.width or 380)
	db.simSpeed = db.simSpeed or 8
	slSpeed:SetValue(db.simSpeed)
	cbManual:SetChecked(db.simManual)
	UIDropDownMenu_SetText(dd, ReplayText(picked))

	local count = RefreshEntries()
	local rowsBottom = entriesTop - count * ROW_H
	practice:ClearAllPoints()
	practice:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, rowsBottom - 10)
	panel:SetHeight(-(rowsBottom - 10) + 196)
end)

function ns.ToggleConfig()
	if panel:IsShown() then panel:Hide() else panel:Show() end
end
