-- Callout wheels in the game: the key, the secure button it clicks, and the ring on screen.
-- Wheel.lua holds what a callout says; see its head for how the aim marker works.
--
-- Per wheel one hidden secure button, clicked by the wheel's key on the way down and on the way
-- up. A secure snippet wrapped around the click does the work, so it also runs in a fight:
--   down: remember where the mouse is, show the ring there, run the press macro
--   up:   hide the ring, pick the callout by the direction the mouse moved, run its macro
-- The button is one of the game's press-and-hold buttons ("pressAndHoldAction"): the game runs
-- its "type" action on the way down and its "typerelease" action on the way up, which is how
-- one key can act twice.
-- The snippet only reads what Wheel.Sync wrote onto the button out of combat. The ring's
-- pictures are plain frames on top of a secure frame: they only draw.

local _, ns = ...
local L = ns.L
local Kit = LibStub("ForeverKit-1")
local Wheel = ns.Wheel
local Compat = ns.Compat

local SIZE = 340 -- the whole ring
local ART = ns.MEDIA .. "wheel-" -- wheel-ring, wheel-lit, wheel-wedge-<n>
-- The painted ring's measures (tools/make-wheel.py): the band runs from 230 to 491 of 512.
local INNER, OUTER, HUB = 230 / 1024 * SIZE, 491 / 1024 * SIZE, 206 / 1024 * SIZE
local RADIUS, TILE = (INNER + OUTER) / 2, 46 -- how far the callouts sit from the middle, and a callout's picture
local ROUND = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
Wheel.SIZE = SIZE
local BUTTON = "MacroStackWheel" -- the secure buttons are MacroStackWheel1, 2, ...

local screen -- a secure frame over the whole screen: the mouse position is read against it
local ring -- the secure frame the snippet moves to the mouse and shows
local BASE = 1.38 -- how large the ring is drawn at a wheel size of 100%
-- Air between a picture and its name: some painted ones reach the edge of their square, some
-- bring room of their own.
local GAPS = { kill = 5, mana = 1, flare = 1, ["atlas:Ping_Wheel_Icon_Warning"] = 3 }
local live -- the ring's pictures
local catch -- a secure button over the whole screen: the click on a wheel that stayed open
local buttons = {} -- the secure button of each wheel
local pending = false -- a change came in a fight: written when it ends

-- The click snippet. self is the wheel's button, down is true on the way down. The sum that
-- picks a callout is Wheel.Pick's, word for word (the tests run both).
-- What a wheel's button (holder) runs for callout pick (0 for none) when the press took the
-- unit under the mouse as the target (took: "last", "none" or nil): into text. Shared by both
-- snippets.
local FINISH = [[
	text = pick > 0 and holder:GetAttribute("ms-m" .. pick) or holder:GetAttribute("ms-cancel") or ""
	if pick > 0 and took then
		-- A ground ping goes on the one the mouse was over on the press.
		text = holder:GetAttribute("ms-g" .. pick) or text
	end
	if took then
		local back = holder:GetAttribute("ms-back" .. took)
		text = text ~= "" and (text .. "\n" .. back) or back
	end
	if pick > 0 then
		holder:SetAttribute("ms-last", pick)
	end
]]

local SNIPPET = [[
	local screen, ring, catch = self:GetFrameRef("screen"), self:GetFrameRef("ring"), self:GetFrameRef("catch")
	local open = ring:GetAttribute("ms-open")
	if down and open then
		-- A wheel is waiting for its click ("Stay open"): the key calls it off.
		local holder, pick, took = catch:GetFrameRef("wheel" .. open), 0, ring:GetAttribute("ms-took")
		local text
		]] .. FINISH .. [[
		ring:SetAttribute("ms-open", nil)
		ring:Hide()
		catch:Hide()
		catch:ClearBindings()
		self:SetAttribute("ms-x", nil)
		self:SetAttribute("ms-y", nil)
		self:SetAttribute("type", text ~= "" and "macro" or nil)
		self:SetAttribute("typerelease", nil)
		self:SetAttribute("macrotext", text)
	elseif down then
		local x, y = screen:GetMousePosition()
		if not x then
			x, y = 0.5, 0.5
		end
		x, y = x * screen:GetWidth(), y * screen:GetHeight()
		self:SetAttribute("ms-x", x)
		self:SetAttribute("ms-y", y)
		local scale = ring:GetScale() or 1 -- offsets count in the ring's own scale
		ring:ClearAllPoints()
		ring:SetPoint("CENTER", screen, "BOTTOMLEFT", x / scale, y / scale)
		ring:SetAttribute("wheel", self:GetAttribute("ms-wheel"))
		ring:Show()
		local press = self:GetAttribute("ms-press") or ""
		-- The mouse is over someone: the press takes them as the target, and the release hands
		-- the target back, to the one before ("last") or to nobody ("none").
		local over = self:GetAttribute("ms-over")
		local took
		if over and SecureCmdOptionParse(self:GetAttribute("ms-overtest")) == "yes" then
			press = over
			took = SecureCmdOptionParse(self:GetAttribute("ms-hadtest")) == "yes" and "last" or "none"
		end
		self:SetAttribute("ms-took", took)
		self:SetAttribute("type", press ~= "" and "macro" or nil)
		self:SetAttribute("typerelease", nil)
		self:SetAttribute("macrotext", press)
	else
		local text = ""
		local pick = 0
		local stay = false
		local ox, oy = self:GetAttribute("ms-x"), self:GetAttribute("ms-y")
		local took = self:GetAttribute("ms-took")
		if ox and oy then
			local n = self:GetAttribute("ms-n") or 0
			local x, y = screen:GetMousePosition()
			if x and n > 0 then
				local dx, dy = x * screen:GetWidth() - ox, y * screen:GetHeight() - oy
				local dead = self:GetAttribute("ms-dead") or 28
				if dx * dx + dy * dy >= dead * dead then
					local turn = math.atan2(dx, dy) / (2 * math.pi)
					pick = math.floor((turn * n + 0.5) % n) + 1
				else
					-- Let go in the middle: nothing, the top callout, the last one used, or the
					-- wheel stays up for a click.
					local middle = self:GetAttribute("ms-middle")
					local last = self:GetAttribute("ms-last") or 0
					if middle == "top" then
						pick = 1
					elseif middle == "last" and last <= n then
						pick = last
					elseif middle == "stay" then
						stay = true
					end
				end
			end
			if stay then
				-- The ring stays where it is. A button over the whole screen takes the click
				-- (CATCH below), and Escape is that button's right-click.
				ring:SetAttribute("ms-open", self:GetAttribute("ms-wheel"))
				ring:SetAttribute("ms-ox", ox)
				ring:SetAttribute("ms-oy", oy)
				ring:SetAttribute("ms-took", took)
				catch:Show()
				catch:SetBindingClick(true, "ESCAPE", catch:GetName(), "RightButton")
			else
				local holder = self
				]] .. FINISH .. [[
			end
		end
		if not stay then
			ring:Hide()
		end
		self:SetAttribute("ms-stayed", stay or nil)
		self:SetAttribute("ms-took", nil)
		self:SetAttribute("ms-x", nil)
		self:SetAttribute("ms-y", nil)
		self:SetAttribute("ms-pick", pick)
		self:SetAttribute("type", nil)
		self:SetAttribute("typerelease", text ~= "" and "macro" or nil)
		self:SetAttribute("macrotext", text)
	end
]]

-- The click on a wheel that stayed open. self is the button over the whole screen. A left
-- click picks by where it is from the ring's middle, the same sum again; a click in the
-- middle, any other mouse button and Escape call the wheel off.
local CATCH = [[
	local screen, ring = self:GetFrameRef("screen"), self:GetFrameRef("ring")
	local open = ring:GetAttribute("ms-open")
	local holder = open and self:GetFrameRef("wheel" .. open)
	local text = ""
	local pick = 0
	if holder then
		local took = ring:GetAttribute("ms-took")
		local n = holder:GetAttribute("ms-n") or 0
		local x, y = screen:GetMousePosition()
		if button == "LeftButton" and x and n > 0 then
			local dx = x * screen:GetWidth() - ring:GetAttribute("ms-ox")
			local dy = y * screen:GetHeight() - ring:GetAttribute("ms-oy")
			local dead = holder:GetAttribute("ms-dead") or 28
			if dx * dx + dy * dy >= dead * dead then
				local turn = math.atan2(dx, dy) / (2 * math.pi)
				pick = math.floor((turn * n + 0.5) % n) + 1
			end
		end
		]] .. FINISH .. [[
	end
	ring:SetAttribute("ms-open", nil)
	ring:Hide()
	self:Hide()
	self:ClearBindings()
	self:SetAttribute("ms-index", open)
	self:SetAttribute("ms-pick", pick)
	self:SetAttribute("type", text ~= "" and "macro" or nil)
	self:SetAttribute("macrotext", text)
]]
Wheel.SNIPPET, Wheel.CATCH = SNIPPET, CATCH -- for tests

-- ----------------------------------------------------------------- the ring's pictures

-- A ring of callouts drawn on parent. click(i) (optional) makes the callouts clickable, for the
-- settings page; the ring on screen takes no clicks. art:Paint(wheel, pick) draws wheel with
-- callout pick lit (0 for none).
function Wheel.NewArt(parent, click)
	local C = Kit.COLORS
	local art = CreateFrame("Frame", nil, parent)
	art:SetSize(SIZE, SIZE)
	art.shrink = 1 -- pictures and words are drawn at this share of the ring's scale
	-- The painted ring, and over it the same ring lit, cut down to the picked callout's slice.
	local base = art:CreateTexture(nil, "BACKGROUND")
	base:SetTexture(ART .. "ring")
	base:SetAllPoints()
	art.lit = art:CreateTexture(nil, "BORDER")
	art.lit:SetTexture(ART .. "lit")
	art.lit:SetAllPoints()
	art.lit:Hide()
	local wedge = art.CreateMaskTexture and art:CreateMaskTexture()
	if wedge then
		wedge:SetAllPoints(art.lit)
		art.lit:AddMaskTexture(wedge)
	end
	-- A fine line between neighbours.
	art.lines = {}
	for i = 1, Wheel.MAX_SLICES do
		local line = art:CreateTexture(nil, "BORDER", nil, 1)
		line:SetColorTexture(0.79, 0.63, 0.27, 0.3)
		line:SetSize(1.5, OUTER - INNER - 10)
		art.lines[i] = line
	end
	-- The hub: the picked callout's name and what it says.
	-- The well in the hub: as wide as the flick distance, so it shows where the mouse picks
	-- nothing yet (and where a click on an open wheel calls it off). A thin gold rim, dark inside.
	art.well = {}
	for i, color in ipairs({ { 0.86, 0.68, 0.30, 0.45 }, { 0.03, 0.03, 0.05, 0.62 } }) do
		local disc = art:CreateTexture(nil, "ARTWORK", nil, i)
		disc:SetPoint("CENTER")
		disc:SetColorTexture(color[1], color[2], color[3], color[4])
		local mask = art.CreateMaskTexture and art:CreateMaskTexture()
		if mask then
			mask:SetTexture(ROUND)
			mask:SetAllPoints(disc)
			disc:AddMaskTexture(mask)
		else
			disc:Hide()
		end
		disc:Hide()
		art.well[i] = disc
	end
	-- Sizes the well for a flick distance of dead (in the ring's own measure); 0 hides it.
	function art:Well(dead)
		for i, disc in ipairs(self.well) do
			local across = dead * 2 + (i == 1 and 2.5 or 0)
			disc:SetSize(across, across)
		end
		self.welled = dead > 0 and art.CreateMaskTexture ~= nil
		self:WellShown(self.pick == 0)
	end
	-- The well only shows while the mouse is in it: once a callout is lit, the words have the hub.
	function art:WellShown(on)
		for _, disc in ipairs(self.well) do
			disc:SetShown(on and self.welled == true)
		end
	end
	-- They sit on a frame of their own, so a larger ring can keep its words the same size.
	art.hub = CreateFrame("Frame", nil, art)
	art.hub:SetSize(1, 1)
	art.hub:SetPoint("CENTER")
	art.title = Kit.Text(art.hub, 12, C.gold)
	art.title:SetPoint("CENTER", art.hub, "CENTER", 0, 0)
	art.title:SetJustifyH("CENTER")
	art.title:SetWidth(HUB * 2 - 18)
	art.words = Kit.Text(art.hub, 11, C.text)
	art.words:SetPoint("CENTER", art.hub, "CENTER", 0, 0)
	art.words:SetJustifyH("CENTER")
	art.words:SetWordWrap(true)
	art.words:SetWidth(HUB * 2 - 22)
	art.tiles = {}
	for i = 1, Wheel.MAX_SLICES do
		local tile = CreateFrame(click and "Button" or "Frame", nil, art)
		tile:SetSize(TILE, TILE + 14)
		-- Our painted pictures are drawn as they are; a game icon is cut round.
		tile.icon = tile:CreateTexture(nil, "ARTWORK")
		tile.icon:SetSize(TILE, TILE)
		tile.icon:SetPoint("TOP")
		tile.round = tile:CreateTexture(nil, "ARTWORK")
		tile.round:SetSize(TILE - 6, TILE - 6)
		tile.round:SetPoint("CENTER", tile.icon)
		local mask = tile.CreateMaskTexture and tile:CreateMaskTexture()
		if mask then
			mask:SetTexture(ROUND)
			mask:SetAllPoints(tile.round)
			tile.round:AddMaskTexture(mask)
		end
		tile.badge = tile:CreateTexture(nil, "OVERLAY")
		tile.badge:SetSize(18, 18)
		tile.badge:SetPoint("BOTTOMRIGHT", tile.icon, "BOTTOMRIGHT", 5, -1)
		tile.name = Kit.Text(tile, 10, C.text)
		tile.name:SetJustifyH("CENTER")
		tile.name:SetWidth(88)
		tile.name:SetPoint("TOP", tile.icon, "BOTTOM", 0, 0)
		if click then
			tile:SetScript("OnClick", function()
				click(i)
			end)
		end
		art.tiles[i] = tile
	end

	-- Draws wheel with callout pick lit. idle (optional) is what the middle says while no callout
	-- is lit, in place of the wheel's name.
	function art:Paint(wheel, pick, idle)
		local n = wheel and #wheel.slices or 0
		local step = n > 0 and 2 * math.pi / n or 0
		for i, tile in ipairs(self.tiles) do
			local slice = wheel and wheel.slices[i]
			local line = self.lines[i]
			if slice then
				local lit = i == pick
				local scale = (lit and 1.08 or 1) * self.shrink
				local x, y = Wheel.Spot(i, n, RADIUS)
				tile:SetScale(scale)
				tile:ClearAllPoints()
				tile:SetPoint("CENTER", self, "CENTER", x / scale, y / scale) -- offsets count in the tile's own scale
				local own = slice.tex ~= nil
				Compat.SetPicture(own and tile.round or tile.icon, Wheel.Icon(wheel, slice), nil, not own)
				tile.icon:SetShown(not own)
				tile.round:SetShown(own)
				Compat.SetPicture(tile.badge, Wheel.Badge(wheel, slice), nil, true)
				local picture = not own and Wheel.ICONS[slice.icon] or ""
				local gap = GAPS[picture] or (own or picture:find("^@") or picture:find("^atlas:")) and 5 or 3
				tile.name:ClearAllPoints()
				tile.name:SetPoint("TOP", tile.icon, "BOTTOM", 0, -gap)
				tile.name:SetText(Kit.EscapeText(slice.name))
				-- Without its name a picture sits in the middle of the band.
				local named = ns.db.wheelNames ~= false
				tile.name:SetShown(named)
				tile.icon:ClearAllPoints()
				tile.icon:SetPoint("TOP", tile, "TOP", 0, named and 0 or -7)
				tile:SetAlpha((pick == 0 or lit) and 1 or 0.7)
				local color = lit and C.gold or C.text
				tile.name:SetTextColor(color[1], color[2], color[3])
				tile:Show()
				-- The line between this callout and the next (the game turns to the left).
				local lx, ly = Wheel.Spot(i + 0.5, n, RADIUS)
				line:ClearAllPoints()
				line:SetPoint("CENTER", self, "CENTER", lx, ly)
				line:SetRotation(-(i - 0.5) * step)
				line:SetShown(n > 1)
			else
				tile:Hide()
				line:Hide()
			end
		end
		local chosen = wheel and wheel.slices[pick]
		if chosen and wedge then
			wedge:SetTexture(ART .. "wedge-" .. n, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
			wedge:SetRotation(-(pick - 1) * step)
		end
		self.lit:SetShown(chosen ~= nil and wedge ~= nil)
		self.pick = pick
		-- The hub says one thing. With a callout lit: what the group will read (its name when it
		-- says nothing). With none lit: the wheel's name, or idle.
		-- {rtN} is drawn as its marker, the way chat shows it.
		-- The live wheel names who the key took as target; the page's picture says "your target".
		if self.live then
			self.named = Compat.Name("target")
		end
		local words = ""
		if chosen then
			words = Kit.EscapeText(Wheel.Shown(wheel, chosen, self.live and self.named))
			if chosen.say == "none" or words == "" then
				words = Kit.EscapeText(chosen.name)
			end
		end
		self.words:SetText((words:gsub("{rt(%d)}", "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%1:0|t")))
		self.title:SetText(chosen and "" or Kit.EscapeText(idle or (wheel and wheel.name) or ""))
		self.pick = pick
		self:WellShown(not chosen)
	end
	return art
end

-- Where the mouse is, in the screen's measure (the one the secure snippet counts in).
local function Mouse()
	local x, y = GetCursorPosition()
	local scale = ns.Number(screen:GetEffectiveScale()) or 1
	if type(x) ~= "number" or type(y) ~= "number" or scale <= 0 then
		return nil
	end
	return x / scale, y / scale
end

-- With the right mouse button held the game steers the camera and hides the mouse, so a flick
-- would go nowhere. The ring lets the mouse go while it is up, and hands it back after when
-- the button is still held.
local paused = false
local function FreeMouse()
	if type(_G.IsMouselooking) == "function" and _G.IsMouselooking() and type(_G.MouselookStop) == "function" then
		paused = true
		_G.MouselookStop()
	end
end
local function ReturnMouse()
	if paused then
		paused = false
		if type(_G.IsMouseButtonDown) == "function" and _G.IsMouseButtonDown("RightButton")
			and type(_G.MouselookStart) == "function" then
			_G.MouselookStart()
		end
	end
end

-- The ring came up: draw its wheel, and from then on light the callout the mouse moved toward.
local function LiveShown(self)
	FreeMouse()
	self.wheel = ns.db.wheels[ring:GetAttribute("wheel")]
	self.ox, self.oy = Mouse()
	self.open = false
	self:Paint(self.wheel, 0)
end

-- While the ring is up: which callout would be picked now.
local function LiveUpdate(self)
	local x, y = Mouse()
	if not (x and self.ox and self.wheel) then
		return
	end
	local pick = Wheel.Pick(x - self.ox, y - self.oy, #self.wheel.slices, ns.db.wheelDead)
	-- A wheel that stayed open waits for a click: one in the middle calls it off, and says so.
	local open = ring:GetAttribute("ms-open") ~= nil
	if pick ~= self.pick or open ~= self.open then
		self.open = open
		self:Paint(self.wheel, pick, open and L["Cancel"] or nil)
	end
end

-- ----------------------------------------------------------------- the key

-- After a release: alone there is nobody to say a callout to, so it shows in the middle of the
-- player's own screen instead (the way a raid warning does), and a wheel can be tried without a
-- group. Markers in the text are drawn as their pictures, as chat would.
local heard = 0 -- party chat lines seen, for the trail below
function Wheel.Released(index, pick, button)
	local wheel = ns.db.wheels[index]
	local slice = wheel and wheel.slices[pick]
	Wheel.last = slice -- for tests
	-- The macros speak to the group they were written for. Should a change of group have slipped
	-- by, they are written again now, so at most one callout goes to the wrong place.
	if Compat.Group() ~= Wheel.group then
		Wheel.Sync()
	end
	-- A short trail of what the key did, read from the saved file when a wheel misbehaves.
	-- TODO: take this out before the release.
	local log = type(ns.db.wheelLog) == "table" and ns.db.wheelLog or {}
	ns.db.wheelLog = log
	local ran = button and ("%s: %s"):format(tostring(button:GetAttribute("typerelease") or button:GetAttribute("type")),
		tostring(button:GetAttribute("macrotext")):gsub("\n", " | ")) or ""
	local line = ("%s wheel %s pick %s of %s group %s ran %s"):format(date("%H:%M:%S"), tostring(index),
		tostring(pick), tostring(wheel and #wheel.slices), tostring(Compat.Group()), ran)
	log[#log + 1] = line
	if #log > 20 then
		table.remove(log, 1)
	end
	-- Did a party line come back within a moment?
	local before = heard
	C_Timer.After(1.5, function()
		for i, entry in ipairs(log) do
			if entry == line then
				log[i] = line .. " heard " .. (heard - before)
			end
		end
	end)
	if not slice or Compat.Group() then
		return
	end
	local text
	if slice.say == "group" and slice.text ~= "" then
		text = Wheel.Shown(wheel, slice, live and live.named)
		text = text:gsub("{rt(%d)}", "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%1:0|t")
	elseif slice.spot == "marker" then
		text = slice.name
	end
	if text then
		Compat.ShowAlone(text .. "\n|cff999999" .. L["Alone: only you see this."] .. "|r")
	end
end

-- The secure frames, made once and out of combat. False when that is not possible yet.
local function Frames()
	if screen then
		return true
	end
	if ns.InCombat() or type(_G.SecureHandlerWrapScript) ~= "function"
		or type(_G.SecureHandlerSetFrameRef) ~= "function" then
		return false
	end
	screen = CreateFrame("Frame", "MacroStackWheelScreen", UIParent, "SecureHandlerBaseTemplate")
	screen:SetAllPoints(UIParent)
	ring = CreateFrame("Frame", "MacroStackWheelRing", UIParent, "SecureHandlerBaseTemplate")
	ring:SetSize(SIZE, SIZE)
	ring:SetFrameStrata("FULLSCREEN_DIALOG")
	ring:SetPoint("CENTER")
	ring:Hide()
	live = Wheel.NewArt(ring)
	live.live = true
	-- The ring is drawn larger; its pictures and words keep their size.
	live.shrink = 1 / BASE
	live.hub:SetScale(live.shrink)
	live.title:SetWidth((HUB * 2 - 18) * BASE)
	live.words:SetWidth((HUB * 2 - 22) * BASE)
	live:SetAllPoints(ring)
	live:SetScript("OnShow", LiveShown)
	live:SetScript("OnUpdate", LiveUpdate)
	live:SetScript("OnHide", ReturnMouse)
	-- For "Stay open": shown by the snippet, under the ring, it takes the next click anywhere.
	catch = CreateFrame("Button", "MacroStackWheelCatch", UIParent, "SecureActionButtonTemplate")
	catch:SetAllPoints(UIParent)
	catch:SetFrameStrata("FULLSCREEN")
	catch:RegisterForClicks("AnyUp")
	catch:SetAttribute("useOnKeyDown", false) -- Escape, like the mouse, acts on the way up
	catch:Hide()
	_G.SecureHandlerSetFrameRef(catch, "screen", screen)
	_G.SecureHandlerSetFrameRef(catch, "ring", ring)
	local ok, err = pcall(_G.SecureHandlerWrapScript, catch, "OnClick", screen, CATCH)
	if not ok then
		Wheel.broken = true
		ns.Fault("wheel: " .. tostring(err))
	end
	catch:HookScript("OnClick", function(self)
		local index = self:GetAttribute("ms-index")
		if index then
			Wheel.Released(index, self:GetAttribute("ms-pick"), self)
		end
	end)
	Wheel.catch = catch -- for tests
	return true
end

-- The secure button of wheel index, made on first use (out of combat).
local function Button(index)
	local b = buttons[index]
	if not b then
		b = CreateFrame("Button", BUTTON .. index, UIParent, "SecureActionButtonTemplate")
		b:RegisterForClicks("AnyDown", "AnyUp")
		b:SetAttribute("pressAndHoldAction", true)
		b:SetAttribute("ms-wheel", index)
		_G.SecureHandlerSetFrameRef(b, "screen", screen)
		_G.SecureHandlerSetFrameRef(b, "ring", ring)
		_G.SecureHandlerSetFrameRef(b, "catch", catch)
		_G.SecureHandlerSetFrameRef(catch, "wheel" .. index, b)
		-- An early Forever build could not compile secure snippets at all: say so instead of
		-- breaking the login.
		local ok, err = pcall(_G.SecureHandlerWrapScript, b, "OnClick", screen, SNIPPET)
		if not ok then
			Wheel.broken = true
			ns.Fault("wheel: " .. tostring(err))
		end
		b:HookScript("OnClick", function(self, _, down)
			if not down and not self:GetAttribute("ms-stayed") then
				Wheel.Released(index, self:GetAttribute("ms-pick"), self)
			end
		end)
		buttons[index] = b
	end
	return b
end
Wheel.buttons = buttons -- for tests

-- Writes every wheel onto its button and gives each its key. In a fight it waits for the end of
-- it (the game allows neither). Returns false when it had to wait.
function Wheel.Sync()
	if ns.InCombat() or not Frames() then
		pending = true
		return false
	end
	pending = false
	local group = Compat.Group()
	Wheel.group = group -- the group the macros are written for
	ring:SetScale(ns.db.wheelScale * BASE)
	-- The flick distance counts in the screen's measure: turn it into the ring's.
	live:Well(math.min(ns.db.wheelDead / (ns.db.wheelScale * BASE), HUB - 6))
	Compat.ClearKeys(screen)
	for index, wheel in ipairs(ns.db.wheels) do
		if wheel.key ~= "" and #wheel.slices > 0 then
			local b = Button(index)
			local plan = Wheel.Plan(wheel, group, Compat.MacroBody)
			b:SetAttribute("ms-n", plan.n)
			b:SetAttribute("ms-dead", ns.db.wheelDead)
			b:SetAttribute("ms-middle", wheel.middle)
			b:SetAttribute("ms-press", plan.press)
			b:SetAttribute("ms-cancel", plan.cancel)
			b:SetAttribute("ms-over", plan.pressOver)
			b:SetAttribute("ms-overtest", Wheel.OVER_TEST)
			b:SetAttribute("ms-hadtest", Wheel.HAD_TEST)
			b:SetAttribute("ms-backnone", Wheel.BACK_NONE)
			b:SetAttribute("ms-backlast", Wheel.BACK_LAST)
			for i = 1, Wheel.MAX_SLICES do
				b:SetAttribute("ms-m" .. i, plan.macros[i])
				b:SetAttribute("ms-g" .. i, plan.taken[i])
			end
			Compat.SetKey(screen, wheel.key, BUTTON .. index)
		end
	end
	return true
end

-- True while a change waits for the fight to end.
function Wheel.Waiting()
	return pending
end

-- The wheel another wheel's key is already on, or nil.
function Wheel.KeyTaken(key, except)
	for index, wheel in ipairs(ns.db.wheels) do
		if index ~= except and wheel.key == key and key ~= "" then
			return wheel
		end
	end
end

-- At login: the wheels in shape, then onto their keys. The group the player is in decides where
-- "group" callouts are said, so they are written again when it changes.
function Wheel.Setup()
	local fresh = type(ns.db.wheels) ~= "table"
	ns.db.wheels = fresh and Wheel.Starter() or Wheel.Clean(ns.db.wheels)
	-- The starting wheel sits on the middle mouse button and takes it from the game's own "Move
	-- and steer". A player who put something else there is asked first (Callouts.AskKey).
	local start = ns.db.wheels[1]
	local action = fresh and start and Compat.KeyAction(start.key)
	if action and action ~= "MOVEANDSTEER" then
		ns.db.wheelAsk = start.key
		start.key = ""
	end
	-- The second starting wheel is on Shift + the first wheel's key, when that is free. Wheels
	-- saved before it existed get it once. TODO: take the second half out before the release.
	if not fresh and not ns.db.wheelMore and #ns.db.wheels < Wheel.MAX_WHEELS then
		ns.db.wheels[#ns.db.wheels + 1] = Wheel.More()
	end
	-- "Heal me" was on that wheel for one test build. TODO: take this out before the release.
	if ns.db.wheelMore == 1 then
		for _, wheel in ipairs(ns.db.wheels) do
			for i = #wheel.slices, 1, -1 do
				if wheel.slices[i].text == "Heal me" and #wheel.slices > 1 then
					table.remove(wheel.slices, i)
				end
			end
		end
	end
	-- The on-my-way ping's callout went by other names in test builds. TODO: take this out before
	-- the release.
	if ns.db.wheelMore and ns.db.wheelMore < 6 then
		for _, wheel in ipairs(ns.db.wheels) do
			for _, slice in ipairs(wheel.slices) do
				if (slice.name == "Move here" or slice.name == L["On my way"]) and slice.spot == "ping"
					and slice.ping == "onmyway" then
					slice.name = L["Moving here"]
				end
			end
		end
	end
	-- And "Interrupt this" and "CC this" changed their ping and picture.
	if ns.db.wheelMore and ns.db.wheelMore < 6 then
		local more = Wheel.More().slices
		for _, wheel in ipairs(ns.db.wheels) do
			for _, slice in ipairs(wheel.slices) do
				for _, new in ipairs(more) do
					if slice.text == new.text and (new.text == L["Interrupt %t"] or new.text == L["CC %t"]) then
						slice.spot, slice.ping, slice.icon, slice.raid = new.spot, new.ping, new.icon, new.raid
					end
				end
			end
		end
	end
	ns.db.wheelMore = 6
	Wheel.Follow(ns.db.wheels, Compat.KeyAction)
	if ns.db.wheelAsk then
		C_Timer.After(4, function()
			ns.Callouts.AskKey()
		end)
	end
	-- Wheels saved by the first test builds picked from the old pictures: the starting callouts
	-- get the painted ones. TODO: take this out before the release.
	if ns.db.wheelArt ~= 3 then
		ns.db.wheelArt = 3
		local starter = Wheel.Starter()[1].slices
		local painted = {}
		for _, slice in ipairs(starter) do
			painted[slice.name] = slice
		end
		for _, quick in ipairs(Wheel.QuickAdds()) do
			if quick.extra == "/readycheck" then
				painted[quick.name] = { icon = quick.icon, raid = 0 }
			end
		end
		for _, wheel in ipairs(ns.db.wheels) do
			local first, second
			for i, slice in ipairs(wheel.slices) do
				local new = painted[slice.name]
				if new then
					slice.icon, slice.raid = new.icon, new.raid
				end
				first = slice.name == starter[3].name and i or first
				second = second or slice.name == starter[4].name
			end
			if first and not second and #wheel.slices < Wheel.MAX_SLICES then
				table.insert(wheel.slices, first + 1, starter[4])
			end
		end
	end
	-- The starting callouts lost their full stops: saved ones follow, unless their words were
	-- changed. TODO: take this out before the release.
	if ns.db.wheelStops ~= 1 then
		ns.db.wheelStops = 1
		local old = {}
		for _, slice in ipairs(Wheel.Starter()[1].slices) do
			old[slice.text .. "."] = slice.text
		end
		old["Stay here. I'm pulling the next pack to {mark}."] = L["Stay here, I'm pulling the next pack to {mark}"]
		for _, wheel in ipairs(ns.db.wheels) do
			for _, slice in ipairs(wheel.slices) do
				if type(old[slice.text]) == "string" then
					slice.text = old[slice.text]
				end
			end
		end
	end
	Wheel.Sync()
	ns.On("GROUP_ROSTER_UPDATE", Wheel.Sync)
	ns.On("GROUP_JOINED", Wheel.Sync)
	ns.On("GROUP_LEFT", Wheel.Sync)
	ns.On("UPDATE_MACROS", Wheel.Sync) -- a callout that runs a macro follows its macro
	ns.On("PLAYER_ENTERING_WORLD", Wheel.Sync)
	-- For the trail in Wheel.Released. TODO: take this out before the release.
	local function Heard()
		heard = heard + 1
	end
	ns.On("CHAT_MSG_PARTY", Heard)
	ns.On("CHAT_MSG_PARTY_LEADER", Heard)
	ns.On("PLAYER_REGEN_ENABLED", function()
		if pending then
			Wheel.Sync()
		end
	end)
end

-- The words for a ping, for the settings page.
Wheel.PING_NAMES = {
	warning = L["Warning"],
	attack = L["Attack"],
	assist = L["Assist"],
	onmyway = L["On my way"],
}
