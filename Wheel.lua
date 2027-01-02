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
Wheel.DEAD = 28 -- how far the mouse has to move from where the key went down before a callout is picked (the default)

-- What letting go in the middle does: nothing, the callout at the top, the last one used, or the
-- wheel stays open and the next left click picks.
Wheel.MIDDLES = { "none", "top", "last", "stay" }
local MIDDLE_OK = { none = true, top = true, last = true, stay = true }
local USE_OK = { spell = true, item = true, macro = true }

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
Wheel.PING_ATLAS = {
	warning = "Ping_Wheel_Icon_Warning",
	attack = "Ping_Wheel_Icon_Attack",
	assist = "Ping_Wheel_Icon_Assist",
	onmyway = "Ping_Wheel_Icon_OnMyWay",
}
local PING_OK = { warning = true, attack = true, assist = true, onmyway = true }

-- Where a callout can be said, and the chat command for it. "group" is whichever of party, raid
-- or instance group the player is in at the time (nothing when alone).
Wheel.CHANNELS = { "group", "party", "raid", "warning", "say", "yell", "none" }
local CHAT = { party = "/p", raid = "/raid", instance = "/i", warning = "/rw", say = "/s", yell = "/y" }

-- Pictures a callout can wear, all from the game's own icons. A marker callout wears its marker.
Wheel.ICONS = {
	"horn", "flare", "shield", "wait", "heal", "mana", "interrupt", "move",
	"banner", "sheep", "kill", "sight", "ready", "stack", "timer", "other",
	"@Interface\\TargetingFrame\\UI-RaidTargetingIcon_7", "@Interface\\TargetingFrame\\UI-RaidTargetingIcon_8",
	-- The game's own pictures come first wherever it has one for what a callout does.
	"atlas:Ping_Wheel_Icon_Warning", "atlas:Ping_Wheel_Icon_Attack", "atlas:Ping_Wheel_Icon_Assist",
	"atlas:Ping_Wheel_Icon_OnMyWay", "@Interface\\RaidFrame\\ReadyCheck-Ready",
	-- 24 to 29: the other target icons (star, circle, diamond, triangle, moon, square).
	"@Interface\\TargetingFrame\\UI-RaidTargetingIcon_1", "@Interface\\TargetingFrame\\UI-RaidTargetingIcon_2",
	"@Interface\\TargetingFrame\\UI-RaidTargetingIcon_3", "@Interface\\TargetingFrame\\UI-RaidTargetingIcon_4",
	"@Interface\\TargetingFrame\\UI-RaidTargetingIcon_5", "@Interface\\TargetingFrame\\UI-RaidTargetingIcon_6",
}
-- Where the painted pictures live: callout-<name>.
Wheel.ART = "Interface\\AddOns\\MacroStack\\media\\callout-"

-- The names of the icons that go over a target's head, by the game's number for each.
Wheel.RAID_NAMES = {}
for _, marker in ipairs(Wheel.MARKERS) do
	Wheel.RAID_NAMES[marker.icon] = marker.name
end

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
	slice.raid = Whole(slice.raid, 0, 8, 0) -- the icon put over your target's head: 0 for none
	-- use = { kind = "spell" | "item" | "macro", name = , id = }: what the callout also casts,
	-- uses or runs. tex is that thing's own picture.
	local use = slice.use
	if type(use) ~= "table" or not USE_OK[use.kind] or type(use.name) ~= "string" or use.name == ""
		or (use.kind == "item" and type(use.id) ~= "number") then
		slice.use = nil
	end
	if not slice.use or (type(slice.tex) ~= "number" and type(slice.tex) ~= "string") then
		slice.tex = nil
	end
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
			wheel.follow = wheel.follow == true or nil -- its key is Shift + the first wheel's key
			wheel.marker = Whole(wheel.marker, 1, #Wheel.MARKERS, 1)
			wheel.middle = MIDDLE_OK[wheel.middle] and wheel.middle or "none"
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
	return CleanSlice({ name = L["New callout"], text = "", icon = 16 })
end

-- A new wheel with one empty callout and no key.
function Wheel.NewWheel()
	return { name = L["My wheel"], key = "", marker = 1, middle = "stay", slices = { Wheel.NewSlice() } }
end

-- Every ready-made callout, by a short name of its own. Where the game has a picture for what a
-- callout does (a ping, a target icon, the ready check), that is its picture.
local function Ready()
	return {
		sight = { name = L["Line of sight"], text = L["Stay here, I'm pulling the next pack to {mark}"],
			spot = "marker", icon = 12 },
		stack = { name = L["Stack here"], text = L["Stack on {mark}"], spot = "marker", icon = 14 },
		first = { name = L["Kill this first"], text = L["Kill %t first"], spot = "pingtarget", ping = "attack",
			icon = 18, raid = 8 },
		second = { name = L["Kill this second"], text = L["Kill %t second"], icon = 17, raid = 7 },
		wait = { name = L["Wait"], text = L["Wait, don't pull yet"], icon = 4 },
		mana = { name = L["Mana break"], text = L["Mana break"], icon = 6 },
		watch = { name = L["Watch out"], text = "", say = "none", spot = "ping", ping = "warning", icon = 19 },
		-- Each of the game's pictures keeps the game's own meaning for it.
		onmyway = { name = L["Moving here"], text = "", say = "none", spot = "ping", ping = "onmyway", icon = 22 },
		assist = { name = L["Assist"], text = "", say = "none", spot = "ping", ping = "assist", icon = 21 },
		attack = { name = L["Attack this"], text = "", say = "none", spot = "pingtarget", ping = "attack",
			icon = 20 },
		-- No target icon for an interrupt, so it is never taken for a crowd control mark.
		interrupt = { name = L["Interrupt this"], text = L["Interrupt %t"], spot = "pingtarget", ping = "attack",
			icon = 7 },
		-- Crowd control wears the marks groups have long used for it: the moon for a sheep and for
		-- crowd control at large, the square for a trap, the star for a sap, the diamond for a
		-- banish, the triangle for a shackle, the circle for a sleep. The picture is 23 + the mark.
		cc = { name = L["CC this"], text = L["CC %t"], icon = 28, raid = 5 },
		sheep = { name = L["Sheep this"], text = L["Sheep %t"], icon = 28, raid = 5 },
		trap = { name = L["Trap this"], text = L["Trap %t"], icon = 29, raid = 6 },
		sap = { name = L["Sap this"], text = L["Sap %t"], icon = 24, raid = 1 },
		banish = { name = L["Banish this"], text = L["Banish %t"], icon = 26, raid = 3 },
		shackle = { name = L["Shackle this"], text = L["Shackle %t"], icon = 27, raid = 4 },
		sleep = { name = L["Sleep this"], text = L["Sleep %t"], icon = 25, raid = 2 },
		pull = { name = L["Pulling now"], text = L["Pulling now"], icon = 1 },
		back = { name = L["Back up"], text = L["Back up"], icon = 8 },
		heal = { name = L["Heal me"], text = L["Heal me"], icon = 5 },
		ready = { name = L["Ready check"], text = "", say = "none", extra = "/readycheck", icon = 23 },
		pull10 = { name = L["Pull in 10"], text = "", say = "none", extra = "/countdown 10", icon = 15 },
		pull5 = { name = L["Pull in 5"], text = "", say = "none", extra = "/countdown 5", icon = 15 },
		nopull = { name = L["Cancel pull timer"], text = "", say = "none", extra = "/countdown 0", icon = 4 },
	}
end
-- The order the page offers them in.
local QUICK = {
	"first", "second", "attack", "watch", "onmyway", "assist", "interrupt", "cc", "sheep", "trap", "sap", "banish",
	"shackle", "sleep", "sight", "stack",
	"pull", "wait", "back", "heal", "mana", "ready", "pull10", "pull5", "nopull",
}

-- The ready-made callouts named by keys, in that order.
local function Pack(keys)
	local ready, slices = Ready(), {}
	for i, key in ipairs(keys) do
		slices[i] = ready[key]
	end
	return slices
end

-- Gives every wheel that follows the first one (wheel.follow) Shift + the first wheel's key, or
-- no key when the first has none, has Shift in it already, or the shifted key is in use: by
-- another wheel, or by the game (bound(key) says so).
function Wheel.Follow(wheels, bound)
	local first = wheels[1] and wheels[1].key or ""
	for i, wheel in ipairs(wheels) do
		if i > 1 and wheel.follow then
			local key = (first ~= "" and not first:find("SHIFT%-")) and ("SHIFT-" .. first) or ""
			for j, other in ipairs(wheels) do
				if j ~= i and not other.follow and other.key == key then
					key = ""
				end
			end
			if key ~= "" and bound and bound(key) then
				key = ""
			end
			wheel.key = key
		end
	end
end

-- The second starting wheel: the finer calls, on Shift + the middle mouse button.
function Wheel.More()
	return Wheel.Clean({ {
		name = L["More callouts"],
		key = "SHIFT-BUTTON3",
		follow = true, -- whatever key the first wheel gets, this one is Shift + that key
		marker = 1,
		middle = "stay",
		slices = Pack({ "onmyway", "interrupt", "cc", "pull", "back", "assist", "ready" }),
	} })[1]
end

-- The wheels every account starts with: a tank's callouts on the middle mouse button, and the
-- finer calls on Shift + the middle mouse button.
function Wheel.Starter()
	local wheels = Wheel.Clean({ {
		name = L["Callouts"],
		key = "BUTTON3", -- the middle mouse button; the wheel takes it over from the game's "Move and steer"
		marker = 1,
		middle = "stay", -- a tap leaves the wheel open for a click
		slices = Pack({ "sight", "stack", "first", "second", "wait", "mana", "watch" }),
	} })
	wheels[2] = Wheel.More()
	return wheels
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

-- True when a callout acts on your target: it pings it, names it (%t), or casts or runs something.
function Wheel.NeedsTarget(slice)
	return slice.spot == "pingtarget" or slice.raid > 0 or slice.use ~= nil or slice.extra ~= ""
		or (slice.say ~= "none" and slice.text:find("%t", 1, true) ~= nil)
end

-- True when the key going down may take what the mouse is over as your target: some callout on
-- the wheel acts on a target.
function Wheel.TakesTarget(wheel)
	for _, slice in ipairs(wheel.slices) do
		if Wheel.NeedsTarget(slice) or slice.spot == "ping" then
			return true
		end
	end
	return false
end

-- Taking what the mouse is over as the target while the wheel is up. The flick moves the mouse
-- off it, so the press targets it and the release hands the target back: to nobody when there
-- was no target before (BACK_NONE), else to the one before (BACK_LAST). The secure snippet asks
-- the two questions below as the key goes down.
Wheel.TAKE = "/target [@mouseover,exists]"
Wheel.BACK_NONE = "/cleartarget"
Wheel.BACK_LAST = "/targetlasttarget"
Wheel.OVER_TEST = "[@mouseover,exists] yes; no"
Wheel.HAD_TEST = "[@target,exists] yes; no"

-- What the key going down runs: the aim marker where the mouse points, and with over (the mouse
-- is over someone, on a wheel with a callout for a target) that one becomes the target.
function Wheel.PressMacro(wheel, over)
	local lines = {}
	if Wheel.DropsMarker(wheel) then
		lines[#lines + 1] = ("/wm [@cursor] %d"):format(wheel.marker)
	end
	if over and Wheel.TakesTarget(wheel) then
		lines[#lines + 1] = Wheel.TAKE
	end
	return table.concat(lines, "\n")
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

-- The message as a player reads it on the wheel: %t is the name it will say (target, when known),
-- else plain words for it.
function Wheel.Shown(wheel, slice, target)
	local name = type(target) == "string" and target ~= "" and target or L["your target"]
	return (Wheel.Message(wheel, slice):gsub("%%[tT]", (name:gsub("%%", "%%%%"))))
end

-- The lines a callout's spell, item or macro adds. macroBody(name) gives a macro's text as it is
-- now, so a wheel follows its macro when that changes (MacroStack's own included).
local function UseLines(use, macroBody, lines)
	if use.kind == "spell" then
		lines[#lines + 1] = "/cast " .. use.name
	elseif use.kind == "item" then
		lines[#lines + 1] = "/use item:" .. use.id
	elseif macroBody then
		for line in ((macroBody(use.name) or "") .. "\n"):gmatch("(.-)\r?\n") do
			if line ~= "" and line:sub(1, 1) ~= "#" then
				lines[#lines + 1] = line
			end
		end
	end
end

-- The macro a callout runs on release, and its length. group: see Wheel.ChatCommand.
-- macroBody: see UseLines (only needed for callouts that run a macro). onTarget: a ground ping
-- goes on your target instead.
function Wheel.Build(wheel, slice, group, macroBody, onTarget)
	local lines = {}
	if slice.spot ~= "marker" and Wheel.DropsMarker(wheel) then
		lines[#lines + 1] = ("/cwm %d"):format(wheel.marker)
	end
	if slice.spot == "ping" then
		lines[#lines + 1] = (onTarget and "/ping [@target] " or "/ping [@cursor] ") .. slice.ping
	elseif slice.spot == "pingtarget" then
		lines[#lines + 1] = "/ping [@target] " .. slice.ping
	end
	if slice.raid > 0 then
		lines[#lines + 1] = "/tm " .. slice.raid
	end
	local command = Wheel.ChatCommand(slice, group)
	if command and slice.text ~= "" then
		lines[#lines + 1] = command .. " " .. Wheel.Message(wheel, slice)
	end
	if slice.use then
		UseLines(slice.use, macroBody, lines)
	end
	if slice.extra ~= "" then
		lines[#lines + 1] = slice.extra
	end
	local body = table.concat(lines, "\n")
	return body, #body
end

-- Everything a wheel's key needs for a fight: { press, cancel, n, macros = { per callout } }.
-- A callout whose macro is too long for the game gets the cancel macro (it does nothing).
function Wheel.Plan(wheel, group, macroBody)
	local takes = Wheel.TakesTarget(wheel)
	local plan = { press = Wheel.PressMacro(wheel), cancel = Wheel.CancelMacro(wheel), n = #wheel.slices,
		macros = {}, taken = {}, takes = takes, pressOver = takes and Wheel.PressMacro(wheel, true) or nil }
	for i, slice in ipairs(wheel.slices) do
		local body, length = Wheel.Build(wheel, slice, group, macroBody)
		-- Room for the line that hands a taken target back.
		if takes then
			length = length + #Wheel.BACK_LAST + 1
		end
		plan.macros[i] = length <= Wheel.MAX_MACRO and body or plan.cancel
		-- A ground ping goes on whoever the press took as the target instead (same length).
		if slice.spot == "ping" and length <= Wheel.MAX_MACRO then
			plan.taken[i] = Wheel.Build(wheel, slice, group, macroBody, true)
		end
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

-- Picture i of Wheel.ICONS as a file: a painted one, or one of the game's own ("@" and its path).
function Wheel.Picture(i)
	local name = Wheel.ICONS[i]
	return name:match("^@(.+)$") or (name:find("^atlas:") and name) or (Wheel.ART .. name)
end

-- A callout's picture: its spell's, item's or macro's own, else the one picked for it.
function Wheel.Icon(_, slice)
	return slice.tex or Wheel.Picture(slice.icon)
end

-- The small mark on a callout's picture: the world marker it drops or the ping it sends
-- ("atlas:" names one of the game's atlases). Nil when it does neither.
function Wheel.Badge(wheel, slice)
	if slice.raid > 0 then
		-- The icon it puts on your target, unless that is its picture already.
		local mark = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. slice.raid
		return mark ~= Wheel.Icon(wheel, slice) and mark or nil
	elseif slice.spot == "marker" then
		return "Interface\\TargetingFrame\\UI-RaidTargetingIcon_" .. Wheel.MARKERS[wheel.marker].icon
	elseif slice.spot == "ping" or slice.spot == "pingtarget" then
		-- The ping it sends, unless that is its picture already.
		local mark = "atlas:" .. Wheel.PING_ATLAS[slice.ping]
		return mark ~= Wheel.Icon(wheel, slice) and mark or nil
	end
	return nil
end

-- ----------------------------------------------------------------- ready-made callouts

-- Callouts the page adds with one click: every ready-made one. /countdown is the game's own pull
-- timer.
function Wheel.QuickAdds()
	return Pack(QUICK)
end

-- A copy of ready-made callout i, to put on a wheel.
function Wheel.QuickSlice(i)
	local quick = Wheel.QuickAdds()[i]
	return quick and CleanSlice(quick)
end

-- ----------------------------------------------------------------- share codes

-- A wheel as one line of plain letters, to paste to a friend: "MS1" and then the wheel's and
-- each callout's values, every value with anything but letters and digits written as %XX.
-- The key stays out of it: that is the other player's to pick.
local function Escape(value)
	return (tostring(value):gsub("[^%w]", function(c)
		return ("%%%02X"):format(c:byte())
	end))
end
local function Unescape(text)
	return (text:gsub("%%(%x%x)", function(hex)
		return string.char(tonumber(hex, 16))
	end))
end

-- The share code of a wheel.
function Wheel.Export(wheel)
	local parts = { "MS1", Escape(wheel.name) .. "," .. wheel.marker .. "," .. wheel.middle }
	for _, slice in ipairs(wheel.slices) do
		local use = slice.use or {}
		local fields = { slice.name, slice.text, slice.say, slice.spot, slice.ping, slice.icon, slice.extra,
			use.kind or "", use.name or "", use.id or "", slice.tex or "", type(slice.tex) == "number" and "n" or "s",
			slice.raid }
		for i, value in ipairs(fields) do
			fields[i] = Escape(value)
		end
		parts[#parts + 1] = table.concat(fields, ",")
	end
	return table.concat(parts, ";")
end

-- The wheel a share code holds (in shape, without a key), or nil when the text is no share code.
function Wheel.Import(code)
	if type(code) ~= "string" then
		return nil
	end
	local parts = {}
	for part in (code:gsub("%s+", "") .. ";"):gmatch("(.-);") do
		parts[#parts + 1] = part
	end
	if parts[1] ~= "MS1" or not parts[2] then
		return nil
	end
	-- One part's values, in order.
	local function Fields(part)
		local out = {}
		for field in (part .. ","):gmatch("(.-),") do
			out[#out + 1] = Unescape(field)
		end
		return out
	end
	local head = Fields(parts[2])
	local wheel = { name = head[1], key = "", marker = tonumber(head[2]), middle = head[3], slices = {} }
	for i = 3, #parts do
		local f = Fields(parts[i])
		local slice = { name = f[1], text = f[2], say = f[3], spot = f[4], ping = f[5], icon = tonumber(f[6]), extra = f[7],
			raid = tonumber(f[13]) }
		if f[8] and f[8] ~= "" then
			slice.use = { kind = f[8], name = f[9], id = tonumber(f[10]) }
			if f[12] == "n" then
				slice.tex = tonumber(f[11])
			elseif f[11] ~= "" then
				slice.tex = f[11]
			end
		end
		wheel.slices[#wheel.slices + 1] = slice
	end
	return Wheel.Clean({ wheel })[1]
end
