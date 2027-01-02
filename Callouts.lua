-- The Callouts settings page: the wheels, each one's key and aim marker, and its callouts.
-- The ring on the page is the wheel as it opens in the game: click a callout to change it.

local _, ns = ...
local L = ns.L
local Kit = LibStub("ForeverKit-1")
local Wheel = ns.Wheel
local Compat = ns.Compat

local Callouts = {}
ns.Callouts = Callouts

local wheelIndex, sliceIndex = 1, 1 -- what the page shows

-- The wheel and the callout the page shows (the first ones when they are gone), with their places.
local function Editing()
	local wheels = ns.db.wheels
	if not wheels[wheelIndex] then
		wheelIndex = 1
	end
	local wheel = wheels[wheelIndex]
	if wheel and not wheel.slices[sliceIndex] then
		sliceIndex = math.max(1, math.min(sliceIndex, #wheel.slices))
	end
	return wheel, wheel and wheel.slices[sliceIndex], wheelIndex, sliceIndex
end
Callouts.Editing = Editing

-- Shows wheel w and its callout s (for the page's controls and for tests).
function Callouts.Select(w, s)
	wheelIndex, sliceIndex = w or wheelIndex, s or sliceIndex
	ns.Settings.Refresh()
end

-- After any change: onto the keys, and the page again.
local function Changed()
	Wheel.Sync()
	ns.Settings.Refresh()
end

-- ----------------------------------------------------------------- wheels and callouts

-- Adds a wheel and shows it. Nil when there are as many as there can be.
function Callouts.NewWheel()
	local wheels = ns.db.wheels
	if #wheels >= Wheel.MAX_WHEELS then
		return nil
	end
	wheels[#wheels + 1] = Wheel.NewWheel()
	wheelIndex, sliceIndex = #wheels, 1
	Changed()
	return wheels[#wheels]
end

-- Deletes the wheel shown.
function Callouts.DeleteWheel()
	if ns.db.wheels[wheelIndex] then
		table.remove(ns.db.wheels, wheelIndex)
		wheelIndex, sliceIndex = 1, 1
		Changed()
	end
end

-- Adds a callout to the wheel shown and shows it. Nil when the wheel is full.
function Callouts.NewSlice()
	local wheel = Editing()
	if not wheel or #wheel.slices >= Wheel.MAX_SLICES then
		return nil
	end
	wheel.slices[#wheel.slices + 1] = Wheel.NewSlice()
	sliceIndex = #wheel.slices
	Changed()
	return wheel.slices[sliceIndex]
end

-- Removes the callout shown.
function Callouts.DeleteSlice()
	local wheel, slice = Editing()
	if slice then
		table.remove(wheel.slices, sliceIndex)
		Changed()
	end
end

-- Moves the callout shown one place around the wheel (by -1 or 1), past the ends too.
function Callouts.Move(by)
	local wheel, slice = Editing()
	if not slice or #wheel.slices < 2 then
		return
	end
	local to = (sliceIndex - 1 + by) % #wheel.slices + 1
	table.remove(wheel.slices, sliceIndex)
	table.insert(wheel.slices, to, slice)
	sliceIndex = to
	Changed()
end

-- Gives the wheel shown this key ("" for none). A key another wheel has moves here.
function Callouts.SetKey(key)
	local wheel = Editing()
	if not wheel then
		return
	end
	local other = Wheel.KeyTaken(key, wheelIndex)
	if other then
		other.key = ""
	end
	wheel.key = key
	wheel.follow = nil -- a key of its own from here on
	Wheel.Follow(ns.db.wheels, Compat.KeyAction)
	Changed()
end

-- Puts what the cursor holds (a spell, an item or a macro) on the callout shown, or with
-- asNew on a new callout named after it. False when the cursor holds nothing a wheel can use.
function Callouts.Drop(asNew)
	local thing = Compat.CursorThing()
	if not thing then
		return false
	end
	local slice
	if asNew then
		slice = Callouts.NewSlice()
		if slice then
			slice.name, slice.say = Wheel.OneLine(thing.name, 24), "none"
		end
	else
		slice = select(2, Editing())
	end
	if not slice then
		return false
	end
	Compat.DropCursor()
	slice.use = { kind = thing.kind, name = thing.name, id = thing.id }
	slice.tex = thing.tex
	Changed()
	return true
end

-- Takes the spell, item or macro off the callout shown.
function Callouts.ClearUse()
	local _, slice = Editing()
	if slice and slice.use then
		slice.use, slice.tex = nil, nil
		Changed()
	end
end

-- Adds ready-made callout i (see Wheel.QuickAdds) to the wheel shown.
function Callouts.QuickAdd(i)
	local wheel = Editing()
	local slice = Wheel.QuickSlice(i)
	if not wheel or not slice or #wheel.slices >= Wheel.MAX_SLICES then
		return nil
	end
	wheel.slices[#wheel.slices + 1] = slice
	sliceIndex = #wheel.slices
	Changed()
	return slice
end

-- Adds the wheel a share code holds and shows it. Nil when the text is no share code or there
-- are as many wheels as there can be.
function Callouts.Import(code)
	local wheel = Wheel.Import(code)
	if not wheel or #ns.db.wheels >= Wheel.MAX_WHEELS then
		return nil
	end
	ns.db.wheels[#ns.db.wheels + 1] = wheel
	wheelIndex, sliceIndex = #ns.db.wheels, 1
	Changed()
	return wheel
end

local shareWindow -- the window a share code shows in, made on first use

-- Shows the share code of the wheel shown, selected and ready to copy.
function Callouts.Share()
	local wheel = Editing()
	if not wheel then
		return nil
	end
	local code = Wheel.Export(wheel)
	shareWindow = shareWindow or Kit.NewTextWindow("MacroStackShareWindow")
	shareWindow:Show(Kit.EscapeText(wheel.name), code)
	return code
end

-- ----------------------------------------------------------------- the drop slot

-- The control on the "Cast, use or run" row: drop a spell, an item or a macro on it, right-click
-- to empty it.
local function UseSlot(row)
	local C = Kit.COLORS
	local b = CreateFrame("Button", nil, row)
	b:SetSize(32, 32)
	Kit.Tex(b, C.box):SetAllPoints()
	Kit.Outline(b, C.border)
	local icon = b:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 2, -2)
	icon:SetPoint("BOTTOMRIGHT", -2, 2)
	icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	b.name = Kit.Text(b, 11, C.text)
	b.name:SetPoint("RIGHT", b, "LEFT", -8, 0)
	b.name:SetJustifyH("RIGHT")
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:RegisterForDrag("LeftButton")
	b:SetScript("OnReceiveDrag", function()
		Callouts.Drop(false)
	end)
	b:SetScript("OnClick", function(_, click)
		if click == "RightButton" then
			Callouts.ClearUse()
		else
			Callouts.Drop(false)
		end
	end)
	b.Refresh = function()
		local _, slice = Editing()
		local use = slice and slice.use
		icon:SetTexture(use and (slice.tex or 134400) or nil)
		b.name:SetText(use and Kit.EscapeText(use.name) or "")
	end
	b.Value = function()
		local _, slice = Editing()
		return slice and slice.use and slice.use.name
	end
	return b
end

-- ----------------------------------------------------------------- the key button

local MODIFIERS = {
	LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
	LMETA = true, RMETA = true, UNKNOWN = true,
}
local MOUSE_KEYS = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

-- The control on the key row: click the button, then press a key or a side mouse button.
-- Escape leaves it as it was. A right-click takes the key away (the tooltip says so).
local function KeyControl(row)
	local box = CreateFrame("Frame", nil, row)
	box:SetSize(140, 24)
	local b = Kit.FlatButton(box, "", 140, nil)
	b:SetPoint("LEFT")
	local listening = false
	local function Paint()
		local wheel = Editing()
		b.label:SetText(listening and L["Press a key..."] or Compat.KeyText(wheel and wheel.key) or L["None"])
	end
	local function Stop()
		listening = false
		b:SetScript("OnKeyDown", nil)
		b:SetScript("OnMouseDown", nil)
		b:EnableKeyboard(false) -- a key script turns the keyboard on for the frame: off again
		Paint()
	end
	local function Take(key)
		Stop()
		Callouts.SetKey(Compat.WithModifiers(key))
	end
	b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	b:SetScript("OnClick", function(_, click)
		if click == "RightButton" then
			Stop()
			Callouts.SetKey("")
			return
		end
		if listening then
			Stop()
			return
		end
		listening = true
		Paint()
		b:SetScript("OnKeyDown", function(_, key)
			if MODIFIERS[key] then
				return
			elseif key == "ESCAPE" then
				Stop()
			else
				Take(key)
			end
		end)
		b:SetScript("OnMouseDown", function(_, button)
			if MOUSE_KEYS[button] then
				Take(MOUSE_KEYS[button])
			end
		end)
		b:EnableKeyboard(true)
	end)
	b:SetScript("OnHide", function()
		if listening then
			Stop()
		end
	end)
	b:HookScript("OnEnter", function()
		GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
		GameTooltip:SetText(L["Right-click to unbind"], 1, 1, 1)
		GameTooltip:Show()
	end)
	b:HookScript("OnLeave", function()
		GameTooltip:Hide()
	end)
	box.Refresh = Paint
	box.Value = function()
		local wheel = Editing()
		return wheel and wheel.key
	end
	box.button = b -- for tests
	Callouts.keyBox = box
	Paint()
	return box
end

-- ----------------------------------------------------------------- the key card

-- On a player's first load the starting wheel wants the middle mouse button. When they have put
-- something of their own on it, this small card asks once: give the button to the wheel, or
-- pick another key. Closing it leaves the wheel without a key. ns.db.wheelAsk holds the key
-- asked about until the card is answered.
local card
function Callouts.AskKey()
	local key = ns.db.wheelAsk
	if type(key) ~= "string" then
		return nil
	end
	local C = Kit.COLORS
	if not card then
		card = CreateFrame("Frame", "MacroStackKeyCard", UIParent)
		card:SetSize(400, 118)
		card:SetPoint("CENTER", 0, 180)
		card:SetFrameStrata("FULLSCREEN_DIALOG")
		card:EnableMouse(true)
		card:SetMovable(true)
		card:RegisterForDrag("LeftButton")
		card:SetScript("OnDragStart", card.StartMoving)
		card:SetScript("OnDragStop", card.StopMovingOrSizing)
		Kit.Tex(card, C.bg):SetAllPoints()
		local edge = Kit.Tex(card, C.gold, "BORDER")
		edge:SetPoint("TOPLEFT")
		edge:SetPoint("BOTTOMLEFT")
		edge:SetWidth(2)
		local title = Kit.Text(card, 13, C.gold)
		title:SetPoint("TOPLEFT", 16, -12)
		title:SetText("MacroStack")
		local line = Kit.Gradient(card, "HORIZONTAL", { C.gold[1], C.gold[2], C.gold[3], 0.5 },
			{ C.gold[1], C.gold[2], C.gold[3], 0 }, "BORDER")
		line:SetPoint("TOPLEFT", 16, -30)
		line:SetSize(300, 1)
		card.rows = { CreateFrame("Frame", nil, card), CreateFrame("Frame", nil, card) }
		for i, row in ipairs(card.rows) do
			row:SetSize(10, 16)
			row:SetPoint("TOPLEFT", 16, -22 - i * 18)
			row.runs = {}
		end
		local close = CreateFrame("Button", nil, card)
		close:SetSize(28, 28)
		close:SetPoint("TOPRIGHT", -2, -2)
		Kit.DressClose(close, C, 10)
		close:SetScript("OnClick", function()
			card:Hide()
		end)
		card.use = Kit.PrimaryButton(card, L["Use it for the wheel"], 170, function()
			local asked = ns.db.wheelAsk
			ns.db.wheelAsk = nil
			card:Hide()
			local wheel = ns.db.wheels[1]
			if wheel and type(asked) == "string" then
				Callouts.Select(1)
				Callouts.SetKey(asked)
			end
		end)
		card.use:SetPoint("BOTTOMLEFT", 16, 12)
		card.other = Kit.TextLink(card, L["Pick another key"], function()
			ns.db.wheelAsk = nil
			card:Hide()
			ns.Settings.Open("callouts")
		end)
		card.other:SetPoint("LEFT", card.use, "RIGHT", 16, 0)
		-- Closed any other way (the X, Escape): the wheel stays without a key and nobody is asked again.
		card:SetScript("OnHide", function()
			ns.db.wheelAsk = nil
		end)
		table.insert(_G.UISpecialFrames, "MacroStackKeyCard") -- Escape closes it
	end
	-- The two lines. \1 and \2 stand around the words that stand out, in a light blue.
	local use = (Compat.KeyUse(key) or L["nothing"]):lower()
	local lines = {
		L["callout wheel is bound to %smiddle mouse click%s by default"]:format("\1", "\2"),
		L["you have middle mouse bound to: %s"]:format("\1" .. use .. "\2"),
	}
	local widest = 0
	for i, row in ipairs(card.rows) do
		local n, x = 0, 0
		for plain, bold in (lines[i] .. "\1\2"):gmatch("([^\1]*)\1([^\2]*)\2") do
			for _, part in ipairs({ { plain, false }, { bold, true } }) do
				if part[1] ~= "" then
					n = n + 1
					local run = row.runs[n]
					if not run then
						run = { Kit.Text(row, 12, C.text), Kit.Text(row, 12, C.text) }
						row.runs[n] = run
					end
					local text = Kit.EscapeText(part[1])
					run[1]:ClearAllPoints()
					run[1]:SetPoint("LEFT", row, "LEFT", x, 0)
					run[1]:SetText(text)
					run[1]:Show()
					run[2]:ClearAllPoints()
					run[2]:SetPoint("LEFT", run[1], "LEFT", 0.6, 0)
					run[2]:SetText(text)
					run[2]:Hide() -- the doubled drawing (a bold of sorts) is out: a light blue marks them
					if part[2] then
						run[1]:SetTextColor(0.62, 0.82, 1)
					else
						run[1]:SetTextColor(C.text[1], C.text[2], C.text[3])
					end
					x = x + (ns.Number(run[1]:GetStringWidth()) or 0)
				end
			end
		end
		for extra = n + 1, #row.runs do
			row.runs[extra][1]:Hide()
			row.runs[extra][2]:Hide()
		end
		widest = math.max(widest, x)
	end
	card:SetWidth(math.max(400, widest + 32))
	card:Show()
	card:Raise()
	return card
end

-- ----------------------------------------------------------------- words

local MIDDLE_NAMES = { none = L["Nothing"], top = L["The top callout"], last = L["The last one used"],
	stay = L["Stay open"] }

local SAY_NAMES = {
	group = L["Your group (party, raid or instance)"],
	party = L["Party"],
	raid = L["Raid"],
	warning = L["Raid warning"],
	say = L["Say"],
	yell = L["Yell"],
	none = L["Nowhere"],
}

-- The choices of "Mark": nothing, the aim marker, or a ping on the ground or on the target.
local function SpotChoices()
	local list = { { "none", L["Nothing"] }, { "marker", L["World marker where you aimed"] } }
	for _, ping in ipairs(Wheel.PINGS) do
		list[#list + 1] = { "ping:" .. ping, L["Ping the ground: %s"]:format(Wheel.PING_NAMES[ping]) }
	end
	for _, ping in ipairs(Wheel.PINGS) do
		list[#list + 1] = { "pingtarget:" .. ping, L["Ping your target: %s"]:format(Wheel.PING_NAMES[ping]) }
	end
	return list
end

-- A callout's "Mark" as one value, and back.
local function SpotValue(slice)
	if slice.spot == "ping" or slice.spot == "pingtarget" then
		return slice.spot .. ":" .. slice.ping
	end
	return slice.spot
end
local function SetSpot(slice, value)
	local spot, ping = value:match("^(%a+):(%a+)$")
	slice.spot, slice.ping = spot or value, ping or slice.ping
end
Callouts.SpotChoices, Callouts.SetSpot = SpotChoices, SetSpot

-- The finished macro of the callout shown, how long it is, and what is wrong with it if anything.
local function Preview()
	local wheel, slice = Editing()
	if not slice then
		return ""
	end
	local group = Compat.Group()
	local body, length = Wheel.Build(wheel, slice, group, Compat.MacroBody)
	local lines = {}
	local press = Wheel.PressMacro(wheel, true)
	if press ~= "" then
		lines[#lines + 1] = L["Key down:"] .. " |cffffffff" .. press .. "|r"
	end
	lines[#lines + 1] = L["Key up:"] .. " |cffffffff" .. (body ~= "" and Kit.EscapeText(body) or L["Nothing"]) .. "|r"
	lines[#lines + 1] = L["%d of %d"]:format(length, Wheel.MAX_MACRO)
	if length > Wheel.MAX_MACRO then
		lines[#lines + 1] = "|cffff6060" .. L["Too long for the game. Shorten the message."] .. "|r"
	end
	if not group and (slice.spot == "marker" or (slice.say == "group" and slice.text ~= "")) then
		lines[#lines + 1] = L["You are alone. World markers need a group, and the message shows on your screen only."]
	end
	if slice.spot == "ping" or slice.spot == "pingtarget" then
		local pings = Compat.Pings()
		if pings == "off" then
			lines[#lines + 1] = "|cffff6060" .. L["Pings are turned off in the game's settings."] .. "|r"
		elseif pings == "none" then
			lines[#lines + 1] = "|cffff6060" .. L["This game client has no pings."] .. "|r"
		end
	end
	if Wheel.broken then
		lines[#lines + 1] = "|cffff6060" .. L["The game refused the wheel's key. See /ms help."] .. "|r"
	end
	if Wheel.Waiting() then
		lines[#lines + 1] = L["In a fight. Changes reach the key when it ends."]
	end
	return table.concat(lines, "\n")
end
Callouts.Preview = Preview

-- What the page says under the key: what else is on it.
local function KeyNote()
	local wheel = Editing()
	if not wheel or wheel.key == "" then
		return L["No key yet. The wheel is off until it has one."]
	end
	local use = Compat.KeyUse(wheel.key)
	if use then
		return L["This key also does: %s. The wheel has it from now on."]:format(Kit.EscapeText(use))
	end
	return ""
end

-- ----------------------------------------------------------------- the page

-- A flat button that asks for a second click within a few seconds before it runs.
local function TwoClicks(item, i, label, run, confirm)
	return function()
		local b = item().buttons[i]
		if not b.armed then
			b.armed = true
			b.label:SetText(confirm or L["Click again"])
			C_Timer.After(3, function()
				b.armed = nil
				b.label:SetText(label)
			end)
			return
		end
		b.armed = nil
		b.label:SetText(label)
		run()
	end
end

-- A text box for a field of the callout shown.
local function SliceEdit(page, label, note, field, width, max)
	return page:Edit(label, note, function()
		local _, slice = Editing()
		return slice and slice[field] or ""
	end, function(text)
		local _, slice = Editing()
		if slice then
			slice[field] = Wheel.OneLine(text, max)
			Changed()
		end
	end, width, max, function()
		return select(2, Editing()) ~= nil
	end)
end

-- The Callouts page.
function Callouts.Build(page)
	local function HasWheel()
		return Editing() ~= nil
	end
	local function HasSlice()
		return select(2, Editing()) ~= nil
	end

	page:Section(L["Wheel"])
	page:Dropdown(L["Wheel to change"], nil, function()
		local list = {}
		for i, wheel in ipairs(ns.db.wheels) do
			list[i] = { i, Kit.EscapeText(wheel.name ~= "" and wheel.name or L["My wheel"]) }
		end
		return list
	end, function()
		return select(3, Editing())
	end, function(v)
		Callouts.Select(v, 1)
	end, L["No wheels"])
	page:Edit(L["Name"], nil, function()
		local wheel = Editing()
		return wheel and wheel.name or ""
	end, function(text)
		local wheel = Editing()
		text = Wheel.OneLine(text, 24)
		if wheel and text ~= "" then
			wheel.name = text
			Changed()
		end
	end, 170, 24, HasWheel)
	Callouts.keyRow = page:Row(L["Key"],
		L["Hold it, move toward a callout, let go. Let go in the middle and nothing happens."], KeyControl, HasWheel)
	local keyNote = page:Text("", 11, Kit.COLORS.dim)
	keyNote.refresh = function()
		keyNote.fs:SetText(KeyNote())
	end
	page:Cycler(L["Aim marker"], L["Dropped where you aim the moment the key goes down. Gone again when the callout you pick has no marker."], -- luacheck: no max line length
		function()
			local list = {}
			for i, marker in ipairs(Wheel.MARKERS) do
				list[i] = { i, ("|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%d:14|t %s"):format(marker.icon, marker.name) }
			end
			return list
		end, function()
			local wheel = Editing()
			return wheel and wheel.marker
		end, function(v)
			local wheel = Editing()
			if wheel then
				wheel.marker = v
				Changed()
			end
		end, 170, HasWheel)
	page:Dropdown(L["Let go in the middle"],
		L["A quick tap of the key does this. Stay open: then left-click a callout. Escape closes."], function()
		local list = {}
		for i, key in ipairs(Wheel.MIDDLES) do
			list[i] = { key, MIDDLE_NAMES[key] }
		end
		return list
	end, function()
		local wheel = Editing()
		return wheel and wheel.middle
	end, function(v)
		local wheel = Editing()
		if wheel then
			wheel.middle = v
			Changed()
		end
	end, nil, HasWheel)
	local wheelButtons
	wheelButtons = page:Buttons({
		{ L["New wheel"], 110, function()
			Callouts.NewWheel()
		end },
		{ L["Delete wheel"], 110, TwoClicks(function()
			return wheelButtons
		end, 2, L["Delete wheel"], Callouts.DeleteWheel) },
		{ L["Share this wheel"], 120, function()
			Callouts.Share()
		end },
	})
	page:Edit(L["Paste a share code"], L["Press Enter and the wheel is added."], function()
		return ""
	end, function(text)
		Callouts.Import(text)
	end, 200, 8000)

	page:Section(L["Callouts"], L["click one to change it, or drop a spell, item or macro on the wheel"])
	local art = Wheel.NewArt(page.content, function(i)
		if not Callouts.Drop(true) then
			Callouts.Select(nil, i)
		end
	end)
	Callouts.art = art
	art:EnableMouse(true)
	art:SetScript("OnReceiveDrag", function()
		Callouts.Drop(true)
	end)
	art:SetScript("OnMouseUp", function()
		Callouts.Drop(true)
	end)
	page:Add({
		refresh = function()
			local wheel, _, _, s = Editing()
			art:Paint(wheel, wheel and s or 0)
		end,
		place = function(y, width)
			art:ClearAllPoints()
			art:SetPoint("TOP", page.content, "TOPLEFT", width / 2, -(y + 6))
			return y + 6 + Wheel.SIZE + 8
		end,
	})
	page:Buttons({
		{ L["Move section clockwise"], 180, function()
			Callouts.Move(1)
		end },
		{ L["Move section counterclockwise"], 220, function()
			Callouts.Move(-1)
		end },
	})
	local sliceButtons
	sliceButtons = page:Buttons({
		{ L["Delete section from wheel"], 220, TwoClicks(function()
			return sliceButtons
		end, 1, L["Delete section from wheel"], Callouts.DeleteSlice, L["Click again to confirm delete"]) },
	})

	-- The ready-made callouts, under a line that says what they are, or that the wheel is full.
	local quickNote = page:Text("", 11, Kit.COLORS.dim)
	quickNote.refresh = function()
		local wheel = Editing()
		if wheel and #wheel.slices >= Wheel.MAX_SLICES then
			quickNote.fs:SetText("|cffff6060" .. L["The wheel is full (%d). Remove one to add another."]:format(Wheel.MAX_SLICES)
				.. "|r")
		else
			quickNote.fs:SetText(L["Ready-made callouts. Click one to add it to the wheel:"])
		end
	end
	-- Four to a row, so every one of them fits the page.
	local quick = {}
	for i, q in ipairs(Wheel.QuickAdds()) do
		quick[#quick + 1] = { q.name, 118, function()
			Callouts.QuickAdd(i)
		end }
		if #quick == 4 then
			page:Buttons(quick)
			quick = {}
		end
	end
	if #quick > 0 then
		page:Buttons(quick)
	end

	page:Section(L["Callout"])
	page:Buttons({
		{ L["Add to wheel"], 120, function()
			Callouts.NewSlice()
		end },
	})
	SliceEdit(page, L["Name"], nil, "name", 170, 24)
	SliceEdit(page, L["Message"], L["{mark} shows the aim marker. %t is your target's name."], "text", 300, Wheel.MAX_TEXT)
	page:Dropdown(L["Say it in"], nil, function()
		local list = {}
		for i, key in ipairs(Wheel.CHANNELS) do
			list[i] = { key, SAY_NAMES[key] }
		end
		return list
	end, function()
		local _, slice = Editing()
		return slice and slice.say
	end, function(v)
		local _, slice = Editing()
		if slice then
			slice.say = v
			Changed()
		end
	end, nil, HasSlice)
	page:Dropdown(L["Mark"], L["A ping lands where the mouse is when you let go."], SpotChoices, function()
		local _, slice = Editing()
		return slice and SpotValue(slice)
	end, function(v)
		local _, slice = Editing()
		if slice then
			SetSpot(slice, v)
			Changed()
		end
	end, nil, HasSlice)
	page:Dropdown(L["Icon on your target"], nil, function()
		local list = { { 0, L["Nothing"] } }
		for i = 8, 1, -1 do
			list[#list + 1] = { i, ("|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%d:14|t %s"):format(i,
				Wheel.RAID_NAMES[i]) }
		end
		return list
	end, function()
		local _, slice = Editing()
		return slice and slice.raid
	end, function(v)
		local _, slice = Editing()
		if slice then
			slice.raid = v
			Changed()
		end
	end, nil, HasSlice)
	page:Cycler(L["Picture"], nil, function()
		local list = {}
		for i in ipairs(Wheel.ICONS) do
			local picture = Wheel.Picture(i)
			local atlas = picture:match("^atlas:(.+)$")
			list[i] = { i, (atlas and "|A:%s:20:20|a %d" or "|T%s:20|t %d"):format(atlas or picture, i) }
		end
		return list
	end, function()
		local _, slice = Editing()
		return slice and slice.icon
	end, function(v)
		local _, slice = Editing()
		if slice then
			slice.icon = v
			Changed()
		end
	end, 90, function()
		local _, slice = Editing()
		return slice ~= nil and not slice.tex -- a spell, item or macro wears its own picture
	end)
	Callouts.useRow = page:Row(L["Cast, use or run"], L["Drop a spell, an item or a macro here. Right-click empties it."],
		UseSlot, HasSlice)
	SliceEdit(page, L["Extra macro line"], L["One line of any macro, run after the message."], "extra", 300,
		Wheel.MAX_EXTRA)
	local preview = page:Text("", 11, Kit.COLORS.dim)
	preview.refresh = function()
		preview.fs:SetText(Preview())
	end
end

-- The sliders every wheel shares, for the Options page.
function Callouts.BuildOptions(page)
	page:Section(L["Callout wheels"])
	page:Slider(L["Wheel size"], nil, 70, 140, 5, function()
		return math.floor(ns.db.wheelScale * 100 + 0.5)
	end, function(v)
		ns.db.wheelScale = v / 100
		Wheel.Sync()
	end, function(v)
		return ("%d%%"):format(v)
	end)
	page:Toggle("wheelNames", L["Names on the wheel"], L["Each callout's name under its picture."])
	page:Slider(L["Flick distance"], L["How far the mouse moves before a callout is picked."], 12, 60, 2, function()
		return ns.db.wheelDead
	end, function(v)
		ns.db.wheelDead = v
		Wheel.Sync()
	end, function(v)
		return ("%d"):format(v)
	end)
end
