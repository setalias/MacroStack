-- MacroStack's Bars page: the spells on your bars as a list or as the bars themselves, the card
-- that opens under the spell you click, the starting setups and the look before "Apply all".
-- Also the ordered target list (Bars.StepList) the card and the Chains page share.

local _, ns = ...
local L = ns.L
local Kit = LibStub("ForeverKit-1")
local Chains = ns.Chains
local Stack = ns.Stack
local Compat = ns.Compat

local Bars = {}
ns.Bars = Bars

Bars.selected = nil -- the spell whose card is open
Bars.filter = "all" -- "all", "made" (macros) or "todo" (not yet)
Bars.search = "" -- what the Find box holds
Bars.preview = nil -- the spells "Apply all" would change, while it asks

local scan = {} -- the last Stack.Scan(), refreshed with the page

-- The settings module (loaded after this file).
local function S()
	return ns.Settings
end

-- A unit as the player reads it.
local function UnitName(unit)
	return S().UNIT_NAMES[unit] or unit
end

-- ----------------------------------------------------------------- the ordered target list

-- Yourself and "whatever the game picks" always fit, so nothing after them is ever reached:
-- they stay at the end, in this order.
local LAST = { player = 1, plain = 2 }

-- steps with unit switched on or off. A new one goes ahead of the two that stay last.
-- Returns nil when that would leave nothing, or more steps than a macro holds.
function Bars.Toggled(steps, unit)
	local out, had = {}, false
	for _, step in ipairs(steps) do
		if step == unit then
			had = true
		else
			out[#out + 1] = step
		end
	end
	if had then
		return #out > 0 and out or nil
	end
	if #out >= Chains.MAX_STEPS then
		return nil
	end
	local at = #out + 1
	for i, step in ipairs(out) do
		if LAST[step] and (not LAST[unit] or LAST[step] > LAST[unit]) then
			at = i
			break
		end
	end
	table.insert(out, at, unit)
	return out
end

-- steps with unit moved one place up (dir -1) or down (dir 1), or nil when it cannot move.
function Bars.Moved(steps, unit, dir)
	for i, step in ipairs(steps) do
		if step == unit then
			local other = steps[i + dir]
			if not other or LAST[step] or LAST[other] then
				return nil
			end
			local out = {}
			for n, s in ipairs(steps) do
				out[n] = s
			end
			out[i], out[i + dir] = other, step
			return out
		end
	end
	return nil
end

-- The targets a list offers: the ones in use in their order, then the rest. Yourself is left
-- out for enemy spells (it can never fit).
local function Offered(steps, kind)
	local out, used = {}, {}
	for _, unit in ipairs(steps) do
		out[#out + 1] = unit
		used[unit] = true
	end
	for _, unit in ipairs(Chains.UNITS) do
		if not used[unit] and not (unit == "player" and kind == "harm") then
			out[#out + 1] = unit
		end
	end
	return out
end

local STEP_H = 24

-- A small button that wears one of the game's arrows.
local function Arrow(parent, up, onClick)
	local b = CreateFrame("Button", nil, parent)
	b:SetSize(18, 18)
	local art = "Interface\\Buttons\\Arrow-" .. (up and "Up" or "Down")
	b:SetNormalTexture(art .. "-Up")
	b:SetPushedTexture(art .. "-Down")
	b:SetHighlightTexture(art .. "-Up", "ADD")
	b:SetScript("OnClick", onClick)
	return b
end

-- An ordered list of targets: a checkbox for each, the ones in use numbered and movable.
-- opts.get() -> steps in use, opts.kind() -> "harm" | "help" | "any", opts.set(steps).
-- Returns the frame: list:Refresh(), list:Toggle(unit), list:Move(unit, dir), list.height.
function Bars.StepList(parent, opts)
	local C = Kit.COLORS
	local list = CreateFrame("Frame", nil, parent)
	local rows = {}
	list.height = 0

	-- Switches a target on or off.
	function list.Toggle(_, unit)
		local steps = Bars.Toggled(opts.get(), unit)
		if steps then
			opts.set(steps)
		end
		return steps ~= nil
	end

	-- Moves a target up or down.
	function list.Move(_, unit, dir)
		local steps = Bars.Moved(opts.get(), unit, dir)
		if steps then
			opts.set(steps)
		end
		return steps ~= nil
	end

	-- Row i, made the first time it is needed.
	local function Row(i)
		if rows[i] then
			return rows[i]
		end
		local r = CreateFrame("Frame", nil, list)
		r:SetHeight(STEP_H)
		r:SetPoint("TOPLEFT", 0, -(i - 1) * STEP_H)
		r:SetPoint("TOPRIGHT", 0, -(i - 1) * STEP_H)
		r.check = Kit.Checkbox(r, function()
			return r.on == true
		end, function()
			list:Toggle(r.unit)
		end, function()
			return r.on or r.room
		end)
		r.check:SetPoint("LEFT", 0, 0)
		r.number = Kit.Text(r, 11, C.gold)
		r.number:SetPoint("LEFT", r.check, "RIGHT", 8, 0)
		r.number:SetWidth(16)
		r.name = Kit.Text(r, 12, C.text)
		r.name:SetPoint("LEFT", r.number, "RIGHT", 2, 0)
		r.down = Arrow(r, false, function()
			list:Move(r.unit, 1)
		end)
		r.down:SetPoint("RIGHT", -2, 0)
		r.up = Arrow(r, true, function()
			list:Move(r.unit, -1)
		end)
		r.up:SetPoint("RIGHT", r.down, "LEFT", -4, 0)
		rows[i] = r
		return r
	end

	-- Paints the list from what opts.get() says now.
	function list.Refresh()
		local steps = opts.get()
		local offered = Offered(steps, opts.kind())
		for i, unit in ipairs(offered) do
			local r = Row(i)
			r.unit = unit
			r.on = i <= #steps
			r.room = #steps < Chains.MAX_STEPS
			r.number:SetText(r.on and (i .. ".") or "")
			r.name:SetText(UnitName(unit))
			r.name:SetAlpha(r.on and 1 or 0.55)
			r.up:SetShown(r.on and Bars.Moved(steps, unit, -1) ~= nil)
			r.down:SetShown(r.on and Bars.Moved(steps, unit, 1) ~= nil)
			if r.check.Paint then
				r.check.Paint()
			end
			r:Show()
		end
		for i = #offered + 1, #rows do
			rows[i]:Hide()
		end
		list.height = #offered * STEP_H
		list:SetHeight(math.max(1, list.height))
	end

	list.rows = rows -- for tests
	return list
end

-- ----------------------------------------------------------------- spells

-- A spell's targets in words ("Mouseover, Target, Myself"), or why it has none.
function Bars.Summary(e)
	local steps = Stack.Steps(e.name, e.kind)
	if #steps == 0 then
		return L["Left as it is: a plain spell."]
	end
	local out = {}
	for i, unit in ipairs(steps) do
		out[i] = UnitName(unit)
	end
	return table.concat(out, ", ")
end

-- True when the spell is a MacroStack macro on every button it has.
local function IsMacro(e)
	return e.made ~= nil and not next(e.slots)
end

-- The grey note beside a spell: what state its macro is in.
function Bars.StateText(e)
	if Stack.waiting[e.name] then
		return L["after the fight"]
	end
	if e.made then
		local rec = ns.char.made[e.made]
		if rec and not Stack.Untouched(e.made) then
			return L["changed by hand"]
		end
		if next(e.slots) then
			return L["press Apply"] -- its macro exists, but a plain copy of the spell is on the bars too
		end
		return L["macro"]
	end
	local body, why = Stack.Body(e.name, e.kind)
	if body then
		return L["press Apply"]
	end
	return why == "long" and L["too long"] or ""
end

-- True when the spell passes the filter and the Find box.
local function Passes(e)
	if Bars.filter == "made" and not IsMacro(e) then
		return false
	end
	if Bars.filter == "todo" and (IsMacro(e) or Stack.Body(e.name, e.kind) == nil) then
		return false
	end
	local find = Bars.search:lower()
	return find == "" or e.name:lower():find(find, 1, true) ~= nil
end

-- The scanned spells of one kind that pass the filter. Spells that are neither helpful nor
-- harmful sit under "other" unless the player gave them a chain.
function Bars.Group(kind)
	local out = {}
	for _, e in ipairs(scan) do
		if e.kind == kind and Passes(e) then
			out[#out + 1] = e
		end
	end
	return out
end

-- The scanned spell with this name, or nil.
function Bars.Entry(name)
	for _, e in ipairs(scan) do
		if e.name == name then
			return e
		end
	end
	return nil
end

-- Opens the card of a spell (closes it when it is open already).
function Bars.Select(name)
	Bars.selected = Bars.selected ~= name and name or nil
	S().Refresh()
end

-- After a pick changed: the macro follows, the page is painted again.
local function Changed()
	Stack.Relink()
	S().Refresh()
end

-- Runs Apply or Undo for one spell and keeps what it did for the status line.
local function Act(e)
	S().lastResult = ns.Report((IsMacro(e) and Stack.UndoOne or Stack.ApplyOne)(e.name))
	S().Refresh()
end

-- A spell dragged onto the window: its card opens. A spell that is on no bar cannot become a
-- macro in place, so the status line says so.
function Bars.Drop()
	local id = Compat.CursorSpell()
	if not id then
		return false
	end
	Compat.DropCursor()
	local facts = Compat.Spell(id)
	if not facts then
		return false
	end
	for _, e in ipairs(scan) do
		if e.id == id or (Chains.SplitSpell(e.name)) == facts.name then
			Bars.selected = e.name
			Bars.search, Bars.filter = "", "all"
			S().lastResult = nil
			S().Refresh()
			return true
		end
	end
	S().lastResult = L["%s is not on your bars. Put it on a bar first."]:format(facts.name)
	S().Refresh()
	return false
end

-- Lets a frame take a dragged spell (dropped, or clicked while it is on the cursor).
local function TakeDrops(frame, click)
	frame:EnableMouse(true)
	frame:SetScript("OnReceiveDrag", Bars.Drop)
	frame:SetScript("OnMouseUp", function(self, button)
		if Compat.CursorSpell() then
			Bars.Drop()
		elseif click and button == "LeftButton" then
			click(self)
		end
	end)
end

-- ----------------------------------------------------------------- the card

local CARD_PAD = 12

-- The chain menu of the card: every chain, and "Leave alone".
local function ChainMenu(owner, e)
	Kit.ContextMenu(owner, function(_, root)
		local keys = Chains.Keys(ns.db.chains)
		keys[#keys + 1] = "none"
		for _, key in ipairs(keys) do
			local chain = ns.db.chains[key]
			local text = S().ChainName(key)
			if chain then
				text = text .. "  |cff999999" .. S().ChainSteps(key) .. "|r"
			end
			root:CreateRadio(text, function()
				return Stack.ChainKey(e.name, e.kind) == key
			end, function()
				Stack.SetPick(e.name, "chain", key)
				Stack.SetSteps(e.name, e.kind, nil)
				Changed()
			end)
		end
	end)
end

-- The spells a spell can share its button with: the other kind's, on the bars.
local function Partners(e)
	local other = e.kind == "harm" and "help" or e.kind == "help" and "harm" or nil
	local out = {}
	for _, p in ipairs(scan) do
		if other and p.kind == other then
			out[#out + 1] = p
		end
	end
	return out, other
end

-- The menu of the card's "one button for two" choice.
local function PairMenu(owner, e)
	Kit.ContextMenu(owner, function(_, root)
		root:CreateRadio(L["Nothing"], function()
			return Stack.Pick(e.name).pair == nil
		end, function()
			Stack.SetPick(e.name, "pair", nil)
			Changed()
		end)
		for _, p in ipairs((Partners(e))) do
			root:CreateRadio(p.name, function()
				return Stack.Pick(e.name).pair == p.name
			end, function()
				Stack.SetPick(e.name, "pair", p.name)
				Changed()
			end)
		end
	end)
end

-- The card's checkboxes: { key, text(e), shown(e, chain), get(e), set(e) }.
local FLAGS = {
	{ "kind", function(_, chain)
		return chain.kind == "harm" and L["Only enemies"] or L["Only friends"]
	end, function(_, chain)
		return chain.kind ~= "any"
	end, function(e)
		return not Stack.Pick(e.name).anyone
	end, function(e)
		Stack.SetPick(e.name, "anyone", not Stack.Pick(e.name).anyone or nil)
	end },
	{ "alive", function()
		return L["Only the living"]
	end, function(_, chain)
		return not chain.dead
	end, function(e)
		return not Stack.Pick(e.name).dead
	end, function(e)
		Stack.SetPick(e.name, "dead", not Stack.Pick(e.name).dead or nil)
	end },
	{ "stop", function()
		return L["Stop casting first"]
	end, function()
		return true
	end, function(e)
		return Stack.Pick(e.name).stop == true
	end, function(e)
		Stack.SetPick(e.name, "stop", not Stack.Pick(e.name).stop or nil)
	end },
	{ "attack", function()
		return L["Start attack"]
	end, function(e)
		return e.kind == "harm"
	end, function(e)
		local own = Stack.Pick(e.name).attack
		if own == nil then
			return ns.db.attack == true
		end
		return own
	end, function(e)
		local own = Stack.Pick(e.name).attack
		if own == nil then
			own = ns.db.attack == true
		end
		Stack.SetPick(e.name, "attack", not own)
	end },
}

-- Who the spell would go to right now, as a line of text ("" in a fight).
local function NowText(e)
	local chain = Stack.Effective(e.name, e.kind)
	if not chain or ns.InCombat() then
		return ""
	end
	local who = Compat.Pick(Chains.Clauses(chain))
	if who then
		return L["Right now it would pick %s."]:format(Kit.EscapeText(who))
	end
	return L["Right now it would pick nobody. Point at or target someone to try it."]
end

-- Builds the card (once). It shows the spell in card.data; card.height is how tall it is.
local function BuildCard(page)
	local C = Kit.COLORS
	local card = CreateFrame("Frame", nil, page.content)
	Kit.Tex(card, C.box or C.row):SetAllPoints()
	Kit.Outline(card, C.gold)
	TakeDrops(card)
	card.height = 0

	card.icon = card:CreateTexture(nil, "ARTWORK")
	card.icon:SetSize(32, 32)
	card.icon:SetPoint("TOPLEFT", CARD_PAD, -CARD_PAD)
	card.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
	card.title = Kit.Text(card, 14, C.gold)
	card.title:SetPoint("TOPLEFT", card.icon, "TOPRIGHT", 10, -1)
	card.state = Kit.Text(card, 10, C.dim)
	card.state:SetPoint("TOPLEFT", card.title, "BOTTOMLEFT", 0, -4)
	card.act = Kit.PrimaryButton(card, "", 90, function()
		if card.data then
			Act(card.data)
		end
	end)
	card.act:SetPoint("TOPRIGHT", -CARD_PAD, -CARD_PAD)
	card.close = Kit.FlatButton(card, L["Close"], 70, function()
		Bars.selected = nil
		S().Refresh()
	end)
	card.close:SetPoint("RIGHT", card.act, "LEFT", -6, 0)

	-- Left column: the chain and the targets in order.
	card.orderHead = Kit.Text(card, 11, C.gold)
	card.orderHead:SetPoint("TOPLEFT", CARD_PAD, -58)
	card.orderHead:SetText(L["Casts on, in this order"])
	card.chain = Kit.FlatButton(card, "", 250, function()
		if card.data then
			ChainMenu(card.chain, card.data)
		end
	end)
	card.chain:SetPoint("TOPLEFT", CARD_PAD, -76)
	card.chain.label:SetWordWrap(false)
	card.steps = Bars.StepList(card, {
		get = function()
			return card.data and Stack.Steps(card.data.name, card.data.kind) or {}
		end,
		kind = function()
			local chain = card.data and Stack.Effective(card.data.name, card.data.kind)
			return chain and chain.kind or "any"
		end,
		set = function(steps)
			Stack.SetSteps(card.data.name, card.data.kind, steps)
			Changed()
		end,
	})
	card.steps:SetPoint("TOPLEFT", CARD_PAD, -110)
	card.steps:SetWidth(260)
	card.back = Kit.TextLink(card, L["Back to the chain's order"], function()
		if card.data then
			Stack.SetSteps(card.data.name, card.data.kind, nil)
			Changed()
		end
	end)

	-- Right column: the checks, the label, the second spell.
	card.flagHead = Kit.Text(card, 11, C.gold)
	card.flagHead:SetPoint("TOPLEFT", 300, -58)
	card.flagHead:SetText(L["And"])
	card.flags = {}
	for i, def in ipairs(FLAGS) do
		local check = Kit.Checkbox(card, function()
			return card.data ~= nil and def[4](card.data) == true
		end, function()
			def[5](card.data)
			Changed()
		end)
		local text = Kit.Text(card, 12, C.text)
		text:SetPoint("LEFT", check, "RIGHT", 8, 0)
		card.flags[i] = { check = check, text = text, def = def }
		card.flags[def[1]] = card.flags[i]
	end
	card.label = Kit.FlatButton(card, "", 250, function()
		if card.data then
			S().AskLabel(card.data)
		end
	end)
	card.label.label:SetWordWrap(false)
	card.pair = Kit.FlatButton(card, "", 250, function()
		if card.data then
			PairMenu(card.pair, card.data)
		end
	end)
	card.pair.label:SetWordWrap(false)

	-- Below both: the macro as it will be written.
	card.macroHead = Kit.Text(card, 11, C.gold)
	card.macroHead:SetText(L["The macro"])
	card.macro = Kit.Text(card, 12, C.text)
	card.macro:SetJustifyH("LEFT")
	card.macro:SetWordWrap(true)
	card.count = Kit.Text(card, 10, C.dim)
	card.now = Kit.Text(card, 10, C.dim)

	-- Paints the card for card.data and works out its height at this width.
	function card:Fill(width)
		local e = self.data
		-- Two columns: the targets on the left, the rest on the right.
		local col = math.floor(width / 2)
		local leftW, rightW = col - CARD_PAD - 10, width - col - CARD_PAD
		self.chain:SetWidth(leftW)
		self.steps:SetWidth(leftW)
		self.label:SetWidth(rightW)
		self.pair:SetWidth(rightW)
		self.flagHead:ClearAllPoints()
		self.flagHead:SetPoint("TOPLEFT", col, -58)
		local facts = Compat.Spell(e.id) or Compat.Spell((Chains.SplitSpell(e.name)))
		self.icon:SetTexture(e.icon or (facts and facts.icon) or 134400)
		self.title:SetText(Kit.EscapeText(e.name))
		self.state:SetText(Bars.StateText(e))
		local key = Stack.ChainKey(e.name, e.kind)
		local chain = ns.db.chains[key]
		local own = Stack.Pick(e.name).steps ~= nil
		self.chain.label:SetText(L["Chain: %s"]:format(Kit.EscapeText(S().ChainName(key)))
			.. (own and (" (" .. L["own order"] .. ")") or ""))
		self.steps:SetShown(chain ~= nil)
		if chain then
			self.steps.Refresh()
		end
		local left = 110 + (chain and self.steps.height or 0)
		self.back:SetShown(own)
		if own then
			self.back:ClearAllPoints()
			self.back:SetPoint("TOPLEFT", CARD_PAD, -(left + 4))
			left = left + 24
		end
		-- The right column, top to bottom: only what applies to this spell.
		local right = 76
		local effective = Stack.Effective(e.name, e.kind)
		for _, flag in ipairs(self.flags) do
			local shown = effective ~= nil and flag.def[3](e, chain) == true
			flag.check:SetShown(shown)
			flag.text:SetShown(shown)
			if shown then
				flag.check:ClearAllPoints()
				flag.check:SetPoint("TOPLEFT", col, -right)
				flag.text:SetText(flag.def[2](e, chain))
				if flag.check.Paint then
					flag.check.Paint()
				end
				right = right + 24
			end
		end
		local label = Stack.Label(e.name)
		self.label.label:SetText(L["Button text: %s"]:format(label == "" and L["none"] or Kit.EscapeText(label)))
		self.label:ClearAllPoints()
		self.label:SetPoint("TOPLEFT", col, -(right + 6))
		right = right + 38
		local partners = Partners(e)
		local canPair = effective ~= nil and #partners > 0
		self.pair:SetShown(canPair)
		if canPair then
			local with = Stack.Pick(e.name).pair
			self.pair.label:SetText((e.kind == "harm" and L["On a friend, cast"] or L["On an enemy, cast"]) .. ": "
				.. (with and Kit.EscapeText(with) or L["Nothing"]))
			self.pair:ClearAllPoints()
			self.pair:SetPoint("TOPLEFT", col, -right)
			right = right + 32
		end
		-- The macro itself.
		local y = math.max(left, right) + 10
		self.macroHead:ClearAllPoints()
		self.macroHead:SetPoint("TOPLEFT", CARD_PAD, -y)
		local spec = Stack.Spec(e.name, e.kind)
		local body, length = "", 0
		if spec then
			body, length = Chains.Build(spec)
		end
		self.macro:SetWidth(math.max(120, width - 2 * CARD_PAD - 20))
		self.macro:SetText(spec and Kit.EscapeText(body) or L["Left as it is: a plain spell."])
		self.macro:ClearAllPoints()
		self.macro:SetPoint("TOPLEFT", CARD_PAD, -(y + 18))
		local tall = self.macro:GetStringHeight()
		y = y + 18 + math.ceil(type(tall) == "number" and tall or 12) + 6
		local over = length > Chains.MAX_BODY
		self.count:SetText(spec and ((over and "|cffff5555" or "") .. L["%d of 255 letters"]:format(length)) or "")
		self.count:ClearAllPoints()
		self.count:SetPoint("TOPLEFT", CARD_PAD, -y)
		self.now:SetText(NowText(e))
		self.now:ClearAllPoints()
		self.now:SetPoint("TOPLEFT", CARD_PAD, -(y + 14))
		y = y + 14
		local can = Stack.Body(e.name, e.kind) ~= nil
		self.act.label:SetText(IsMacro(e) and L["Undo"] or L["Apply"])
		self.act:SetShown(IsMacro(e) or can)
		self.height = y + 14 + CARD_PAD
		self:SetHeight(self.height)
	end

	-- Who the spell would pick changes as the mouse moves: look again a few times a second.
	local waited = 0
	card:SetScript("OnUpdate", function(self, elapsed)
		waited = waited + elapsed
		if waited >= 0.3 and self.data then
			waited = 0
			self.now:SetText(NowText(self.data))
		end
	end)
	card:Hide()
	return card
end

-- Puts the card at y (under the row or the bars) and returns where the page goes on.
local function PlaceCard(card, y, width)
	card:ClearAllPoints()
	card:SetPoint("TOPLEFT", 6, -y)
	card:SetPoint("TOPRIGHT", -6, -y)
	card:Fill(width - 12)
	card:Show()
	card.placed = true
	return y + card.height + 6
end

-- ----------------------------------------------------------------- the list view

local ROW_H = 36
local ACT_W = 70

-- One group of spells: a row each (icon, name, targets in words, state, Apply or Undo), the
-- card under the one that is open. Returns the row frames.
local function SpellList(page, kind, card)
	local C = Kit.COLORS
	local rows, data = {}, {}
	-- Row i, made the first time it is needed.
	local function Row(i)
		if rows[i] then
			return rows[i]
		end
		local r = CreateFrame("Frame", nil, page.content)
		r:SetHeight(ROW_H - 2)
		Kit.Tex(r, C.row):SetAllPoints()
		r.glow = Kit.Tex(r, { C.gold[1], C.gold[2], C.gold[3], 0.10 }, "BORDER")
		r.glow:SetAllPoints()
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(26, 26)
		r.icon:SetPoint("LEFT", 6, 0)
		r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		r.mark = r:CreateTexture(nil, "OVERLAY")
		r.mark:SetTexture(Kit.MEDIA .. "check")
		r.mark:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
		r.mark:SetSize(14, 14)
		r.mark:SetPoint("BOTTOMRIGHT", r.icon, "BOTTOMRIGHT", 5, -4)
		r.name = Kit.Text(r, 12, C.text)
		r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 10, 0)
		r.name:SetWordWrap(false)
		r.name:SetJustifyH("LEFT")
		r.summary = Kit.Text(r, 10, C.dim)
		r.summary:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 10, 0)
		r.summary:SetWordWrap(false)
		r.summary:SetJustifyH("LEFT")
		r.act = Kit.FlatButton(r, "", ACT_W, function()
			if r.data then
				Act(r.data)
			end
		end)
		r.act:SetHeight(22)
		r.act:SetPoint("RIGHT", -6, 0)
		r.note = Kit.Text(r, 10, C.dim)
		r.note:SetJustifyH("RIGHT")
		r.note:SetPoint("RIGHT", r.act, "LEFT", -10, 0)
		r.note:SetWordWrap(false)
		TakeDrops(r, function(self)
			if self.data then
				Bars.Select(self.data.name)
			end
		end)
		rows[i] = r
		return r
	end
	page:Add({
		refresh = function()
			data = Bars.view == "bars" and {} or Bars.Group(kind)
			for i, e in ipairs(data) do
				local r = Row(i)
				r.data = e
				r.icon:SetTexture(e.icon)
				r.name:SetText(Kit.EscapeText(e.name))
				r.summary:SetText(Bars.Summary(e))
				r.note:SetText(Bars.StateText(e))
				r.mark:SetShown(IsMacro(e))
				r.glow:SetShown(Bars.selected == e.name)
				r.act.label:SetText(IsMacro(e) and L["Undo"] or L["Apply"])
				r.act:SetShown(IsMacro(e) or Stack.Body(e.name, e.kind) ~= nil)
			end
			for i = #data + 1, #rows do
				rows[i]:Hide()
				rows[i].data = nil
			end
		end,
		place = function(y, width)
			for i = 1, #data do
				local r = rows[i]
				local room = math.max(80, width - ACT_W - 150)
				r.name:SetWidth(room)
				r.summary:SetWidth(room)
				r:ClearAllPoints()
				r:SetPoint("TOPLEFT", 0, -y)
				r:SetPoint("TOPRIGHT", 0, -y)
				r:Show()
				y = y + ROW_H
				if Bars.selected == r.data.name and not card.placed then
					card.data = r.data
					y = PlaceCard(card, y, width)
				end
			end
			return y
		end,
	})
	return rows
end

-- ----------------------------------------------------------------- the bars view

local CELL = 34
local PER_BAR = 12
local BAR_COUNT = 10 -- action slots 1 to 120: the six bars and the pages behind the first

-- [slot] = the scanned spell on it (a plain spell or its macro).
local function SlotMap()
	local map = {}
	for _, e in ipairs(scan) do
		for slot in pairs(e.slots) do
			map[slot] = e
		end
		for slot in pairs(e.held) do
			map[slot] = e
		end
	end
	return map
end

-- Your bars as they are: every button in its place. A click on a spell opens its card under
-- the bars; other buttons (items, your own macros) are greyed.
local function BarGrid(page, card)
	local C = Kit.COLORS
	local grid = CreateFrame("Frame", nil, page.content)
	TakeDrops(grid)
	local cells, heads = {}, {}
	local shown = {} -- the bars that hold anything, in order
	-- The button for a slot, made the first time it is needed.
	local function Cell(slot)
		if cells[slot] then
			return cells[slot]
		end
		local b = CreateFrame("Button", nil, grid)
		b:SetSize(CELL - 4, CELL - 4)
		Kit.Tex(b, C.row):SetAllPoints()
		b.icon = b:CreateTexture(nil, "ARTWORK")
		b.icon:SetPoint("TOPLEFT", 1, -1)
		b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
		b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		b.mark = b:CreateTexture(nil, "OVERLAY")
		b.mark:SetTexture(Kit.MEDIA .. "check")
		b.mark:SetVertexColor(C.gold[1], C.gold[2], C.gold[3], 1)
		b.mark:SetSize(14, 14)
		b.mark:SetPoint("BOTTOMRIGHT", 3, -3)
		b.ring = Kit.Tex(b, { C.gold[1], C.gold[2], C.gold[3], 0.35 }, "OVERLAY")
		b.ring:SetAllPoints()
		b:SetScript("OnClick", function(self)
			if Compat.CursorSpell() then
				Bars.Drop()
			elseif self.data then
				Bars.Select(self.data.name)
			end
		end)
		b:SetScript("OnReceiveDrag", Bars.Drop)
		b:SetScript("OnEnter", function(self)
			if self.data then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:AddLine(self.data.name)
				GameTooltip:AddLine(Bars.Summary(self.data), 0.7, 0.7, 0.7)
				GameTooltip:Show()
			end
		end)
		b:SetScript("OnLeave", function()
			GameTooltip:Hide()
		end)
		cells[slot] = b
		return b
	end
	page:Add({
		refresh = function()
			shown = {}
			if Bars.view ~= "bars" then
				grid:Hide()
				return
			end
			local map = SlotMap()
			for bar = 1, BAR_COUNT do
				local any = false
				for n = 1, PER_BAR do
					local slot = (bar - 1) * PER_BAR + n
					local icon = Compat.SlotIcon(slot)
					local e = map[slot]
					any = any or icon ~= nil
					local b = Cell(slot)
					local open = e ~= nil and Passes(e) -- a spell whose card this button opens
					b.data = open and e or false
					b.icon:SetTexture(icon)
					b.icon:SetShown(icon ~= nil)
					b.icon:SetDesaturated(not open)
					b.icon:SetAlpha(open and 1 or 0.35)
					b.mark:SetShown(open and e.held[slot] == true)
					b.ring:SetShown(open and Bars.selected == e.name)
				end
				if any then
					shown[#shown + 1] = bar
				end
			end
		end,
		place = function(y, width)
			if Bars.view ~= "bars" then
				return y
			end
			grid:ClearAllPoints()
			grid:SetPoint("TOPLEFT", 0, -y)
			grid:SetPoint("TOPRIGHT", 0, -y)
			local used = {}
			for row, bar in ipairs(shown) do
				local head = heads[row]
				if not head then
					head = Kit.Text(grid, 10, C.dim)
					heads[row] = head
				end
				head:SetText(L["Bar %d"]:format(bar))
				head:ClearAllPoints()
				head:SetPoint("TOPLEFT", 10, -((row - 1) * CELL + 12))
				head:Show()
				for n = 1, PER_BAR do
					local slot = (bar - 1) * PER_BAR + n
					local b = cells[slot]
					b:ClearAllPoints()
					b:SetPoint("TOPLEFT", 60 + (n - 1) * CELL, -((row - 1) * CELL + 2))
					b:Show()
					used[slot] = true
				end
			end
			for slot, b in pairs(cells) do
				if not used[slot] then
					b:Hide()
				end
			end
			for row = #shown + 1, #heads do
				heads[row]:Hide()
			end
			local tall = #shown * CELL + 8
			grid:SetHeight(math.max(1, tall))
			grid:Show()
			y = y + tall
			local e = Bars.selected and Bars.Entry(Bars.selected)
			if e and not card.placed then
				card.data = e
				y = PlaceCard(card, y, width)
			end
			return y
		end,
	})
	Bars.cells = cells -- for tests
	return grid
end

-- ----------------------------------------------------------------- starting setups

-- The starting setups: the enemy and the friend chain of each.
Bars.PRESETS = {
	heal = { enemy = { "target", "targettarget" }, friend = { "mouseover", "target", "targettarget", "player" } },
	damage = { enemy = { "mouseover", "target", "targettarget" }, friend = { "mouseover", "target", "player" } },
	simple = { enemy = { "mouseover", "target" }, friend = { "mouseover", "target", "player" } },
}

-- Sets the two starting chains from a setup ("none": leave them) and stops asking.
function Bars.Preset(key)
	local preset = Bars.PRESETS[key]
	if preset then
		for name, steps in pairs(preset) do
			local chain = ns.db.chains[name]
			if not chain then
				chain = { kind = name == "enemy" and "harm" or "help" }
				ns.db.chains[name] = chain
			end
			chain.steps = { unpack(steps) }
		end
		Stack.Relink()
	end
	ns.db.preset = key
	S().Refresh()
end

-- The card a new player sees once: three starting setups.
local function PresetCard(page)
	local C = Kit.COLORS
	local f = CreateFrame("Frame", nil, page.content)
	Kit.Tex(f, C.box or C.row):SetAllPoints()
	Kit.Outline(f, C.border or C.gold)
	local head = Kit.Text(f, 13, C.gold)
	head:SetPoint("TOPLEFT", 12, -10)
	head:SetText(L["How do you play?"])
	local text = Kit.Text(f, 11, C.dim)
	text:SetPoint("TOPLEFT", 12, -30)
	text:SetText(L["Sets who your spells go to first. Change it any time under Chains."])
	local defs = {
		{ "heal", L["Healer"], L["Friends: mouseover first. Enemies: your target, then its target."] },
		{ "damage", L["Damage"], L["Enemies: mouseover, target, then your target's target."] },
		{ "simple", L["Keep it simple"], L["Mouseover, then target. Nothing else."] },
	}
	f.buttons = {}
	for i, def in ipairs(defs) do
		local b = Kit.FlatButton(f, def[2], 130, function()
			Bars.Preset(def[1])
		end)
		b:SetPoint("TOPLEFT", 12, -(52 + (i - 1) * 30))
		local note = Kit.Text(f, 11, C.text)
		note:SetPoint("LEFT", b, "RIGHT", 10, 0)
		note:SetText(def[3])
		f.buttons[i] = b
	end
	f.skip = Kit.TextLink(f, L["Not now"], function()
		Bars.Preset("none")
	end)
	f.skip:SetPoint("TOPLEFT", 12, -(52 + #defs * 30 + 4))
	local tall = 52 + #defs * 30 + 30
	page:Add({
		refresh = function()
			f:SetShown(not ns.db.preset)
		end,
		place = function(y)
			if ns.db.preset then
				return y
			end
			f:ClearAllPoints()
			f:SetPoint("TOPLEFT", 6, -(y + 6))
			f:SetPoint("TOPRIGHT", -6, -(y + 6))
			f:SetHeight(tall)
			return y + tall + 12
		end,
	})
	Bars.presetCard = f -- for tests
	return f
end

-- ----------------------------------------------------------------- the page

-- The spells "Apply all" would turn into macros right now.
function Bars.Pending()
	local out = {}
	for _, e in ipairs(Stack.Scan()) do
		if next(e.slots) and Stack.Body(e.name, e.kind) ~= nil then
			out[#out + 1] = e.name
		end
	end
	return out
end

-- "Apply all": with spells to change it first shows which; with none it only brings the
-- macros in line.
function Bars.ApplyAll()
	local names = Bars.Pending()
	if #names == 0 then
		S().lastResult = ns.Report(Stack.Apply())
		Bars.preview = nil
	else
		Bars.preview = names
	end
	S().Refresh()
end

-- The answer to the look before "Apply all".
function Bars.Confirm(yes)
	Bars.preview = nil
	if yes then
		S().lastResult = ns.Report(Stack.Apply())
	end
	S().Refresh()
end

-- The line at the top of the page: the last result, or where things stand.
local function StatusText()
	if Stack.pending then
		return L["In a fight. MacroStack does it the moment the fight ends."]
	end
	if S().lastResult then
		return S().lastResult
	end
	local made = 0
	for _ in pairs(ns.char.made) do
		made = made + 1
	end
	return L["%d spells on your bars. %d are MacroStack macros. %d macro slots free."]:format(#scan, made,
		Compat.FreeMacros())
end

-- A row of buttons where one is the choice in force (the others are dimmed).
-- defs = { { value, label, width }, ... }.
local function Choice(page, defs, get, set)
	local row = {}
	for i, def in ipairs(defs) do
		row[i] = { def[2], def[3], function()
			set(def[1])
			S().Refresh()
		end }
	end
	local item = page:Buttons(row)
	item.refresh = function()
		for i, def in ipairs(defs) do
			item.buttons[i]:SetAlpha(get() == def[1] and 1 or 0.5)
		end
	end
	return item
end

-- Builds the Bars page.
function Bars.Build(page)
	Bars.view = ns.db.view == "bars" and "bars" or "list"
	local card = BuildCard(page)
	Bars.card = card
	TakeDrops(page.content)
	local status = page:Text("", 12, Kit.COLORS.text)
	page:Add({
		refresh = function()
			scan = Stack.Scan()
			if Bars.selected and not Bars.Entry(Bars.selected) then
				Bars.selected = nil
			end
			status.fs:SetText(StatusText())
			-- The card is placed by the row or the bars that hold its spell; hidden when none does.
			card.placed = false
			card:Hide()
		end,
		place = function(y)
			return y
		end,
	})
	PresetCard(page)
	Bars.buttons = page:Buttons({
		{ L["Apply all"], 120, Bars.ApplyAll },
		{ L["Undo all"], 120, function()
			Bars.preview = nil
			S().lastResult = ns.Report(Stack.Undo())
			S().Refresh()
		end },
	})
	-- The look before "Apply all": which spells change, then yes or no.
	local ask = page:Text("", 12, Kit.COLORS.text)
	local answer = page:Buttons({
		{ L["Apply"], 120, function()
			Bars.Confirm(true)
		end },
		{ L["Cancel"], 120, function()
			Bars.Confirm(false)
		end },
	})
	local placeAsk, placeAnswer = ask.place, answer.place
	ask.refresh = function()
		local names = Bars.preview
		ask.fs:SetShown(names ~= nil)
		for _, b in ipairs(answer.buttons) do
			b:SetShown(names ~= nil)
		end
		if names then
			ask.fs:SetText(L["%d spells become macros in their own slots:"]:format(#names) .. " |cffffffff"
				.. Kit.EscapeText(table.concat(names, ", ")) .. "|r")
			answer.buttons[1].label:SetText(L["Apply %d"]:format(#names))
		end
	end
	ask.place = function(y, width)
		return Bars.preview and placeAsk(y, width) or y
	end
	answer.place = function(y, width)
		return Bars.preview and placeAnswer(y, width) or y
	end
	Bars.answer = answer -- for tests
	page:Edit(L["Find a spell"], nil, function()
		return Bars.search
	end, function(text)
		Bars.search = type(text) == "string" and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
		S().Refresh()
	end, 170, 30)
	Bars.filterItem = Choice(page, {
		{ "all", L["All"], 80 },
		{ "made", L["Macros"], 90 },
		{ "todo", L["Not yet"], 90 },
	}, function()
		return Bars.filter
	end, function(v)
		Bars.filter = v
	end)
	Bars.viewItem = Choice(page, {
		{ "list", L["As a list"], 110 },
		{ "bars", L["As your bars"], 110 },
	}, function()
		return Bars.view
	end, function(v)
		Bars.view = v
		ns.db.view = v
	end)
	BarGrid(page, card)
	-- A heading over a group of the list (gone with the list in the bars view).
	local function Heading(label, aside)
		local C = Kit.COLORS
		local fs = Kit.Text(page.content, 13, C.gold)
		fs:SetText(label)
		local hint
		if aside then
			hint = Kit.Text(page.content, 10, C.dim)
			hint:SetPoint("BOTTOMLEFT", fs, "BOTTOMRIGHT", 10, 0)
			hint:SetText(aside)
		end
		page:Add({
			place = function(y)
				local on = Bars.view ~= "bars"
				fs:SetShown(on)
				if hint then
					hint:SetShown(on)
				end
				if not on then
					return y
				end
				fs:ClearAllPoints()
				fs:SetPoint("TOPLEFT", 4, -(y + 16))
				return y + 16 + 20
			end,
		})
	end
	Heading(L["Enemy spells"])
	Bars.harmRows = SpellList(page, "harm", card)
	Heading(L["Friendly spells"])
	Bars.helpRows = SpellList(page, "help", card)
	Heading(L["Other spells"], L["left alone unless you pick a chain"])
	Bars.otherRows = SpellList(page, "other", card)
end
