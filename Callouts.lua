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
	Changed()
end

-- ----------------------------------------------------------------- the key button

local MODIFIERS = {
	LSHIFT = true, RSHIFT = true, LCTRL = true, RCTRL = true, LALT = true, RALT = true,
	LMETA = true, RMETA = true, UNKNOWN = true,
}
local MOUSE_KEYS = { MiddleButton = "BUTTON3", Button4 = "BUTTON4", Button5 = "BUTTON5" }

-- The control on the key row: click the button, then press a key or a side mouse button.
-- Escape leaves it as it was. "No key" takes the key away.
local function KeyControl(row)
	local box = CreateFrame("Frame", nil, row)
	box:SetSize(214, 24)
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
	b:SetScript("OnClick", function()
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
	local clear = Kit.FlatButton(box, L["No key"], 66, function()
		Stop()
		Callouts.SetKey("")
	end)
	clear:SetPoint("LEFT", b, "RIGHT", 8, 0)
	box.Refresh = Paint
	box.Value = function()
		local wheel = Editing()
		return wheel and wheel.key
	end
	box.button, box.clear = b, clear -- for tests
	Paint()
	return box
end

-- ----------------------------------------------------------------- words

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
	local body, length = Wheel.Build(wheel, slice, group)
	local lines = {}
	local press = Wheel.PressMacro(wheel)
	if press ~= "" then
		lines[#lines + 1] = L["Key down:"] .. " |cffffffff" .. press .. "|r"
	end
	lines[#lines + 1] = L["Key up:"] .. " |cffffffff" .. (body ~= "" and Kit.EscapeText(body) or L["Nothing"]) .. "|r"
	lines[#lines + 1] = L["%d of %d"]:format(length, Wheel.MAX_MACRO)
	if length > Wheel.MAX_MACRO then
		lines[#lines + 1] = "|cffff6060" .. L["Too long for the game. Shorten the message."] .. "|r"
	end
	if slice.say == "group" and slice.text ~= "" and not group then
		lines[#lines + 1] = L["You are alone: the message shows on your screen only."]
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
local function TwoClicks(item, i, label, run)
	return function()
		local b = item().buttons[i]
		if not b.armed then
			b.armed = true
			b.label:SetText(L["Click again"])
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
	local wheelButtons
	wheelButtons = page:Buttons({
		{ L["New wheel"], 110, function()
			Callouts.NewWheel()
		end },
		{ L["Delete wheel"], 110, TwoClicks(function()
			return wheelButtons
		end, 2, L["Delete wheel"], Callouts.DeleteWheel) },
	})

	page:Section(L["Callouts"], L["click one to change it"])
	local art = Wheel.NewArt(page.content, function(i)
		Callouts.Select(nil, i)
	end)
	Callouts.art = art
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
	local sliceButtons
	sliceButtons = page:Buttons({
		{ L["Add callout"], 100, function()
			Callouts.NewSlice()
		end },
		{ L["Remove callout"], 110, TwoClicks(function()
			return sliceButtons
		end, 2, L["Remove callout"], Callouts.DeleteSlice) },
		{ L["Move back"], 90, function()
			Callouts.Move(-1)
		end },
		{ L["Move on"], 90, function()
			Callouts.Move(1)
		end },
	})

	page:Section(L["Callout"])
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
	page:Cycler(L["Picture"], nil, function()
		local list = {}
		for i, icon in ipairs(Wheel.ICONS) do
			list[i] = { i, ("|TInterface\\Icons\\%s:16|t %d"):format(icon, i) }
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
		return slice ~= nil and slice.spot ~= "marker" -- a marker callout wears its marker
	end)
	SliceEdit(page, L["Extra macro line"], L["One line of any macro, run after the message."], "extra", 300,
		Wheel.MAX_EXTRA)
	local preview = page:Text("", 11, Kit.COLORS.dim)
	preview.refresh = function()
		preview.fs:SetText(Preview())
	end
end
