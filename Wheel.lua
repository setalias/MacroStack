-- Callout wheels. Hold a wheel's key and its callouts open in a ring around the mouse; move
-- toward one and let go, and it is said (and marked) in one go. Letting go in the middle does
-- nothing.
--
-- A callout is one small macro: a chat line, a mark on the world, and one extra line of the
-- player's own. The mark on the world is the hard part: the flick that picks a callout moves the
-- mouse off the spot the player aimed at. So a world marker is dropped the moment the key goes
-- DOWN, while the mouse still points at the spot, and taken away again on release when the
-- callout that was picked has no marker (or none was picked).
--
-- Everything a fight could need is written onto the key's secure button out of combat: one macro
-- per callout, the press macro and the cancel macro. During a fight the button's own secure
-- snippet only picks among them by the direction the mouse moved, so the wheel works in combat.
-- A change made in a fight waits for the end of it.
--
-- This file is the part that can be tested without the game: the saved shape, the macro text and
-- which callout a flick picks. WheelFrames.lua holds the key, the secure button and the ring.

local _, ns = ...
local L = ns.L

local Wheel = {}
ns.Wheel = Wheel

Wheel.MAX_WHEELS = 6
Wheel.MAX_SLICES = 8
Wheel.MAX_MACRO = 255 -- what the game runs from one button
Wheel.MAX_TEXT = 180 -- a callout's chat line
Wheel.MAX_EXTRA = 120 -- its extra macro line
Wheel.DEAD = 28 -- how far the mouse has to move from where the key went down before a callout is picked

-- World markers as /wm numbers them, with the raid target icon each one looks like (for the
-- picture, and for {rtN} in chat).
Wheel.MARKERS = {
	{ icon = 6, name = L["Blue square"] },
	{ icon = 4, name = L["Green triangle"] },
	{ icon = 3, name = L["Purple diamond"] },
	{ icon = 7, name = L["Red cross"] },
	{ icon = 1, name = L["Yellow star"] },
	{ icon = 2, name = L["Orange circle"] },
	{ icon = 5, name = L["Silver moon"] },
	{ icon = 8, name = L["White skull"] },
}

-- The pings a macro can send.
Wheel.PINGS = { "warning", "attack", "assist", "onmyway" }
local PING_OK = { warning = true, attack = true, assist = true, onmyway = true }

-- Where a callout can be said, and the chat command for it. "group" is whichever of party, raid
-- or instance group the player is in at the time (nothing when alone).
Wheel.CHANNELS = { "group", "party", "raid", "warning", "say", "yell", "none" }
local CHAT = { party = "/p", raid = "/raid", instance = "/i", warning = "/rw", say = "/s", yell = "/y" }

-- Pictures a callout can wear, all from the game's own icons. A marker callout wears its marker.
Wheel.ICONS = {
	"Ability_Warrior_BattleShout", "Spell_Fire_Flare", "INV_Shield_04", "INV_Misc_PocketWatch_01",
	"Spell_Holy_Heal", "INV_Drink_07", "Spell_Frost_ChainsOfIce", "Ability_Rogue_Sprint",
	"Ability_Warrior_Charge", "Spell_Nature_Polymorph", "INV_Misc_Bone_HumanSkull_01", "Ability_Vanish",
	"Spell_Holy_PowerWordShield", "Ability_Hunter_SniperShot", "Spell_Nature_Slow", "INV_Misc_QuestionMark",
}

-- ----------------------------------------------------------------- the saved shape

-- One line of text: no line breaks, no leading or trailing blanks, at most max bytes.
local function OneLine(text, max)
	text = type(text) == "string" and text or ""
	text = text:gsub("[\r\n]+", " "):gsub("^%s+", ""):gsub("%s+$", "")
	return text:sub(1, max)
end
Wheel.OneLine = OneLine

-- A whole number from lo to hi, or fallback.
local function Whole(value, lo, hi, fallback)
	if type(value) == "number" and value >= lo and value <= hi and value == math.floor(value) then
		return value
	end
	return fallback
end

-- Puts a saved callout in shape (a damaged save cannot break the key).
local function CleanSlice(slice)
	slice.name = OneLine(slice.name, 24)
	slice.text = OneLine(slice.text, Wheel.MAX_TEXT)
	slice.extra = OneLine(slice.extra, Wheel.MAX_EXTRA)
	if not CHAT[slice.say] and slice.say ~= "group" and slice.say ~= "none" then
		slice.say = "group"
	end
	if slice.spot ~= "marker" and slice.spot ~= "ping" and slice.spot ~= "pingtarget" then
		slice.spot = "none"
	end
	if not PING_OK[slice.ping] then
		slice.ping = "warning"
	end
	slice.icon = Whole(slice.icon, 1, #Wheel.ICONS, 1)
	return slice
end

-- Puts the saved wheels in shape: a list of at most MAX_WHEELS, each with a name, a key ("" for
-- none), its aim marker and at most MAX_SLICES callouts. Returns the list.
function Wheel.Clean(wheels)
	local out = {}
	for _, wheel in ipairs(type(wheels) == "table" and wheels or {}) do
		if type(wheel) == "table" and #out < Wheel.MAX_WHEELS then
			wheel.name = OneLine(wheel.name, 24)
			wheel.key = type(wheel.key) == "string" and wheel.key or ""
			wheel.marker = Whole(wheel.marker, 1, #Wheel.MARKERS, 1)
			local slices = {}
			for _, slice in ipairs(type(wheel.slices) == "table" and wheel.slices or {}) do
				if type(slice) == "table" and #slices < Wheel.MAX_SLICES then
					slices[#slices + 1] = CleanSlice(slice)
				end
			end
			wheel.slices = slices
			out[#out + 1] = wheel
		end
	end
	return out
end

-- A new callout with nothing in it yet.
function Wheel.NewSlice()
	return CleanSlice({ name = L["New callout"], text = "", icon = 1 })
end

-- A new wheel with one empty callout and no key.
function Wheel.NewWheel()
	return { name = L["My wheel"], key = "", marker = 1, slices = { Wheel.NewSlice() } }
end

-- The wheel every account starts with: a tank's callouts, with no key until the player picks one.
function Wheel.Starter()
	return Wheel.Clean({ {
		name = L["Callouts"],
		key = "",
		marker = 1,
		slices = {
			{ name = L["Line of sight"], text = L["Stay here. I'm pulling the next pack to {mark}."], spot = "marker" },
			{ name = L["Stack here"], text = L["Stack on {mark}."], spot = "marker" },
			{ name = L["Kill this first"], text = L["Kill %t first."], spot = "pingtarget", ping = "attack", icon = 11 },
			{ name = L["Wait"], text = L["Wait, don't pull yet."], icon = 4 },
			{ name = L["Mana break"], text = L["Mana break."], icon = 6 },
			{ name = L["Watch out"], text = "", say = "none", spot = "ping", ping = "warning", icon = 2 },
		},
	} })
end

-- ----------------------------------------------------------------- the macros

-- True when the key going down drops the wheel's aim marker: some callout on it wants one.
function Wheel.DropsMarker(wheel)
	for _, slice in ipairs(wheel.slices) do
		if slice.spot == "marker" then
			return true
		end
	end
	return false
end

-- What the key going down runs: the aim marker where the mouse points, or nothing.
function Wheel.PressMacro(wheel)
	return Wheel.DropsMarker(wheel) and ("/wm [@cursor] %d"):format(wheel.marker) or ""
end

-- What letting go in the middle runs: the aim marker goes away again.
function Wheel.CancelMacro(wheel)
	return Wheel.DropsMarker(wheel) and ("/cwm %d"):format(wheel.marker) or ""
end

-- The chat command a callout is said with right now. group: "instance", "raid", "party" or nil
-- (alone). Nil when it is said nowhere.
function Wheel.ChatCommand(slice, group)
	if slice.say == "group" then
		return group and CHAT[group] or nil
	end
	return CHAT[slice.say]
end

-- A callout's chat line as it is sent: {mark} names the wheel's aim marker the way chat draws it.
function Wheel.Message(wheel, slice)
	local icon = Wheel.MARKERS[wheel.marker].icon
	return (slice.text:gsub("{mark}", "{rt" .. icon .. "}"))
end

-- The macro a callout runs on release, and its length. group: see Wheel.ChatCommand.
function Wheel.Build(wheel, slice, group)
	local lines = {}
	if slice.spot ~= "marker" and Wheel.DropsMarker(wheel) then
		lines[#lines + 1] = ("/cwm %d"):format(wheel.marker)
	end
	if slice.spot == "ping" then
		lines[#lines + 1] = "/ping [@cursor] " .. slice.ping
	elseif slice.spot == "pingtarget" then
		lines[#lines + 1] = "/ping [@target] " .. slice.ping
	end
	local command = Wheel.ChatCommand(slice, group)
	if command and slice.text ~= "" then
		lines[#lines + 1] = command .. " " .. Wheel.Message(wheel, slice)
	end
	if slice.extra ~= "" then
		lines[#lines + 1] = slice.extra
	end
	local body = table.concat(lines, "\n")
	return body, #body
end

-- Everything a wheel's key needs for a fight: { press, cancel, n, macros = { per callout } }.
-- A callout whose macro is too long for the game gets the cancel macro (it does nothing).
function Wheel.Plan(wheel, group)
	local plan = { press = Wheel.PressMacro(wheel), cancel = Wheel.CancelMacro(wheel), n = #wheel.slices, macros = {} }
	for i, slice in ipairs(wheel.slices) do
		local body, length = Wheel.Build(wheel, slice, group)
		plan.macros[i] = length <= Wheel.MAX_MACRO and body or plan.cancel
	end
	return plan
end

-- ----------------------------------------------------------------- the flick

-- Which of n callouts a move of (dx, dy) from the wheel's middle picks (up is positive dy), or 0
-- inside the dead zone. Callout 1 sits at the top, the rest follow clockwise. The secure snippet
-- in WheelFrames.lua does the same sum, and the tests hold the two together.
function Wheel.Pick(dx, dy, n, dead)
	dead = dead or Wheel.DEAD
	if n < 1 or dx * dx + dy * dy < dead * dead then
		return 0
	end
	local turn = math.atan2(dx, dy) / (2 * math.pi)
	return math.floor((turn * n + 0.5) % n) + 1
end

-- Where callout i of n sits on a ring of this radius: x, y from the middle.
function Wheel.Spot(i, n, radius)
	local angle = (i - 1) / n * 2 * math.pi
	return radius * math.sin(angle), radius * math.cos(angle)
end

-- A callout's picture: its marker when it drops one, else the icon picked for it.
function Wheel.Icon(wheel, slice)
	if slice.spot == "marker" then
		return "Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. Wheel.MARKERS[wheel.marker].icon
	end
	return "Interface\\Icons\\" .. Wheel.ICONS[slice.icon]
end
