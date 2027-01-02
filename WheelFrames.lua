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

local RADIUS, TILE = 104, 40 -- how far the callouts sit from the middle, and a callout's picture
local SIZE = 2 * RADIUS + 110 -- the whole ring, names included
Wheel.SIZE = SIZE
local BUTTON = "MacroStackWheel" -- the secure buttons are MacroStackWheel1, 2, ...

local screen -- a secure frame over the whole screen: the mouse position is read against it
local ring -- the secure frame the snippet moves to the mouse and shows
local live -- the ring's pictures
local buttons = {} -- the secure button of each wheel
local pending = false -- a change came in a fight: written when it ends

-- The click snippet. self is the wheel's button, down is true on the way down. The sum that
-- picks a callout is Wheel.Pick's, word for word (the tests run both).
local SNIPPET = [[
	local screen, ring = self:GetFrameRef("screen"), self:GetFrameRef("ring")
	if down then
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
		-- No target, but the mouse is over someone: the press macro takes them as the target.
		-- Remembered, so a callout with no use for a target can give it back.
		local test = self:GetAttribute("ms-take")
		self:SetAttribute("ms-took", test and SecureCmdOptionParse(test) == "yes" or nil)
		self:SetAttribute("type", press ~= "" and "macro" or nil)
		self:SetAttribute("typerelease", nil)
		self:SetAttribute("macrotext", press)
	else
		ring:Hide()
		local text = ""
		local pick = 0
		local ox, oy = self:GetAttribute("ms-x"), self:GetAttribute("ms-y")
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
					-- Let go in the middle: nothing, the top callout, or the last one used.
					local middle = self:GetAttribute("ms-middle")
					local last = self:GetAttribute("ms-last") or 0
					if middle == "top" then
						pick = 1
					elseif middle == "last" and last <= n then
						pick = last
					end
				end
			end
			if pick > 0 then
				self:SetAttribute("ms-last", pick)
			end
			text = pick > 0 and self:GetAttribute("ms-m" .. pick) or self:GetAttribute("ms-cancel") or ""
			if self:GetAttribute("ms-took") and not (pick > 0 and self:GetAttribute("ms-t" .. pick)) then
				local back = self:GetAttribute("ms-back")
				text = text ~= "" and (text .. "\n" .. back) or back
			end
		end
		self:SetAttribute("ms-took", nil)
		self:SetAttribute("ms-x", nil)
		self:SetAttribute("ms-y", nil)
		self:SetAttribute("ms-pick", pick)
		self:SetAttribute("type", nil)
		self:SetAttribute("typerelease", text ~= "" and "macro" or nil)
		self:SetAttribute("macrotext", text)
	end
]]
Wheel.SNIPPET = SNIPPET -- for tests

-- ----------------------------------------------------------------- the ring's pictures

-- A ring of callouts drawn on parent. click(i) (optional) makes the callouts clickable, for the
-- settings page; the ring on screen takes no clicks. art:Paint(wheel, pick) draws wheel with
-- callout pick lit (0 for none).
function Wheel.NewArt(parent, click)
	local C = Kit.COLORS
	local art = CreateFrame("Frame", nil, parent)
	art:SetSize(SIZE, SIZE)
	-- A soft dark disc under everything, so the names read over the game world.
	local disc = art:CreateTexture(nil, "BACKGROUND")
	disc:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
	disc:SetVertexColor(0, 0, 0, 0.6)
	disc:SetPoint("CENTER")
	disc:SetSize(SIZE, SIZE)
	art.title = Kit.Text(art, 13, C.gold)
	art.title:SetPoint("BOTTOM", art, "CENTER", 0, 2)
	art.title:SetJustifyH("CENTER")
	art.title:SetWidth(RADIUS * 2 - TILE - 24)
	art.words = Kit.Text(art, 10, C.text)
	art.words:SetPoint("TOP", art, "CENTER", 0, -2)
	art.words:SetJustifyH("CENTER")
	art.words:SetWordWrap(true)
	art.words:SetWidth(RADIUS * 2 - TILE - 24)
	art.tiles = {}
	for i = 1, Wheel.MAX_SLICES do
		local tile = CreateFrame(click and "Button" or "Frame", nil, art)
		tile:SetSize(TILE, TILE)
		tile.icon = tile:CreateTexture(nil, "ARTWORK")
		tile.icon:SetAllPoints()
		tile.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		-- Round, in the minimap's own gold ring.
		local mask = tile.CreateMaskTexture and tile:CreateMaskTexture()
		if mask then
			mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
			mask:SetAllPoints(tile.icon)
			tile.icon:AddMaskTexture(mask)
		end
		tile.border = tile:CreateTexture(nil, "OVERLAY")
		tile.border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
		tile.border:SetSize(TILE * 2.65, TILE * 2.65)
		tile.border:SetPoint("TOPLEFT", tile.icon, "TOPLEFT", -TILE * 0.35, TILE * 0.25)
		tile.glow = tile:CreateTexture(nil, "OVERLAY")
		tile.glow:SetTexture("Interface\\Buttons\\UI-ActionButton-Border")
		tile.glow:SetBlendMode("ADD")
		tile.glow:SetVertexColor(1, 0.82, 0.3)
		tile.glow:SetSize(TILE * 1.9, TILE * 1.9)
		tile.glow:SetPoint("CENTER")
		tile.name = Kit.Text(tile, 10, C.text)
		tile.name:SetJustifyH("CENTER")
		tile.name:SetWidth(96)
		tile.name:SetPoint("TOP", tile, "BOTTOM", 0, -3)
		if click then
			tile:SetScript("OnClick", function()
				click(i)
			end)
		end
		art.tiles[i] = tile
	end

	-- Draws wheel with callout pick lit.
	function art:Paint(wheel, pick)
		local n = wheel and #wheel.slices or 0
		for i, tile in ipairs(self.tiles) do
			local slice = wheel and wheel.slices[i]
			if slice then
				local lit = i == pick
				local scale = lit and 1.2 or 1
				local x, y = Wheel.Spot(i, n, RADIUS)
				tile:SetScale(scale)
				tile:ClearAllPoints()
				tile:SetPoint("CENTER", self, "CENTER", x / scale, y / scale) -- offsets count in the tile's own scale
				Compat.SetPicture(tile.icon, Wheel.Icon(wheel, slice))
				tile.name:SetText(Kit.EscapeText(slice.name))
				tile:SetAlpha((pick == 0 or lit) and 1 or 0.55)
				tile.glow:SetShown(lit)
				local gold = lit and C.gold or C.text
				tile.name:SetTextColor(gold[1], gold[2], gold[3])
				tile:Show()
			else
				tile:Hide()
			end
		end
		local chosen = wheel and wheel.slices[pick]
		self.pick = pick
		self.title:SetText(Kit.EscapeText(chosen and chosen.name or (wheel and wheel.name) or ""))
		-- {rtN} is drawn as its marker, the way chat shows it.
		local words = chosen and Kit.EscapeText(Wheel.Message(wheel, chosen)) or ""
		self.words:SetText((words:gsub("{rt(%d)}", "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%1:0|t")))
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
	self:Paint(self.wheel, 0)
end

-- While the ring is up: which callout would be picked now.
local function LiveUpdate(self)
	local x, y = Mouse()
	if not (x and self.ox and self.wheel) then
		return
	end
	local pick = Wheel.Pick(x - self.ox, y - self.oy, #self.wheel.slices, ns.db.wheelDead)
	if pick ~= self.pick then
		self:Paint(self.wheel, pick)
	end
end

-- ----------------------------------------------------------------- the key

-- After a release: alone there is nobody to say a callout to, so it shows in the middle of the
-- player's own screen instead (the way a raid warning does), and a wheel can be tried without a
-- group. Markers in the text are drawn as their pictures, as chat would.
function Wheel.Released(index, pick)
	local wheel = ns.db.wheels[index]
	local slice = wheel and wheel.slices[pick]
	Wheel.last = slice -- for tests
	-- A short trail of what the key did, read from the saved file when a wheel misbehaves.
	-- TODO: take this out before the release.
	local log = type(ns.db.wheelLog) == "table" and ns.db.wheelLog or {}
	ns.db.wheelLog = log
	log[#log + 1] = ("%s wheel %s pick %s of %s group %s"):format(date("%H:%M:%S"), tostring(index), tostring(pick),
		tostring(wheel and #wheel.slices), tostring(Compat.Group()))
	if #log > 20 then
		table.remove(log, 1)
	end
	if not slice or Compat.Group() then
		return
	end
	local text
	if slice.say == "group" and slice.text ~= "" then
		text = Wheel.Message(wheel, slice):gsub("{rt(%d)}", "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_%1:0|t")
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
	live:SetAllPoints(ring)
	live:SetScript("OnShow", LiveShown)
	live:SetScript("OnUpdate", LiveUpdate)
	live:SetScript("OnHide", ReturnMouse)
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
		-- An early Forever build could not compile secure snippets at all: say so instead of
		-- breaking the login.
		local ok, err = pcall(_G.SecureHandlerWrapScript, b, "OnClick", screen, SNIPPET)
		if not ok then
			Wheel.broken = true
			ns.Fault("wheel: " .. tostring(err))
		end
		b:HookScript("OnClick", function(self, _, down)
			if not down then
				Wheel.Released(index, self:GetAttribute("ms-pick"))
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
	ring:SetScale(ns.db.wheelScale)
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
			b:SetAttribute("ms-take", plan.takes and Wheel.TAKE_TEST or nil)
			b:SetAttribute("ms-back", Wheel.GIVE_BACK)
			for i = 1, Wheel.MAX_SLICES do
				b:SetAttribute("ms-m" .. i, plan.macros[i])
				b:SetAttribute("ms-t" .. i, plan.needs[i] or nil)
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
	ns.db.wheels = type(ns.db.wheels) == "table" and Wheel.Clean(ns.db.wheels) or Wheel.Starter()
	Wheel.Sync()
	ns.On("GROUP_ROSTER_UPDATE", Wheel.Sync)
	ns.On("UPDATE_MACROS", Wheel.Sync) -- a callout that runs a macro follows its macro
	ns.On("PLAYER_ENTERING_WORLD", Wheel.Sync)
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
