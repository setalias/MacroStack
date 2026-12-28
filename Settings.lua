-- MacroStack's settings window (the kit's), its minimap button and its place in the other
-- Forever addons' switcher.
--   Bars     the spells on your bars, a chain for each, Apply and Undo all
--   Chains   the target orders, yours to change; every macro on a chain follows
--   Macros   hand-written macros MacroStack can take over
--   Options  the self-cast key, start attack, auto convert

local _, ns = ...
local L = ns.L
local Kit = LibStub("ForeverKit-1")
local Chains = ns.Chains
local Stack = ns.Stack
local Compat = ns.Compat

local Settings = {}
ns.Settings = Settings

-- ----------------------------------------------------------------- words

-- A step as the player reads it.
local UNIT_NAMES = {
	mouseover = L["Mouseover"],
	target = L["Target"],
	targettarget = L["Target's target"],
	focus = L["Focus"],
	focustarget = L["Focus's target"],
	pet = L["Pet"],
	player = L["Myself"],
	plain = L["Whatever the game picks"],
}

-- The starting chains' names (a chain the player named keeps its own).
local CHAIN_NAMES = {
	enemy = L["Enemy"],
	friend = L["Friend"],
	hover = L["Mouseover"],
	focus = L["Focus first"],
	self = L["Myself"],
}

local KIND_NAMES = { harm = L["Enemies"], help = L["Friends"], any = L["Anyone"] }

-- A chain's name.
function Settings.ChainName(key)
	if key == "none" then
		return L["Leave alone"]
	end
	local chain = ns.db.chains[key]
	if not chain then
		return L["Leave alone"]
	end
	if type(chain.name) == "string" and chain.name ~= "" then
		return chain.name
	end
	return CHAIN_NAMES[key] or key
end

-- A chain's steps in words ("Mouseover, Target, Target's target").
function Settings.ChainSteps(key)
	local chain = ns.db.chains[key]
	local out = {}
	for _, unit in ipairs(chain and chain.steps or {}) do
		out[#out + 1] = UNIT_NAMES[unit] or unit
	end
	return table.concat(out, ", ")
end

-- Every chain as dropdown choices; withNone puts "Leave alone" first.
local function ChainChoices(withNone)
	local list = {}
	if withNone then
		list[1] = { "none", L["Leave alone"] }
	end
	for _, key in ipairs(Chains.Keys(ns.db.chains)) do
		list[#list + 1] = { key, Settings.ChainName(key) }
	end
	return list
end

-- ----------------------------------------------------------------- lists

-- A list of rows on a page: icon, name, grey note, and one button on the right.
-- opts.rows() -> { row data, ... }; opts.paint(r, data) fills r.icon, r.name, r.note, r.button;
-- opts.click(r) runs on the button; opts.tip(r, tooltip) fills the hover tooltip (optional).
-- opts.act(r) (optional) adds a second, small button at the far right (r.act).
-- opts.press(r) (optional) runs on a left click on the row itself (its icon and name).
-- Returns the row frames (r.data is what the row shows).
local ACT_W = 70 -- the width of a row's second button
local function List(page, opts)
	local C = Kit.COLORS
	local rows, data = {}, {}
	-- Row i, made the first time it is needed.
	local function Row(i)
		if rows[i] then
			return rows[i]
		end
		local r = CreateFrame("Frame", nil, page.content)
		r:SetHeight(28)
		Kit.Tex(r, C.row):SetAllPoints()
		r.icon = r:CreateTexture(nil, "ARTWORK")
		r.icon:SetSize(20, 20)
		r.icon:SetPoint("LEFT", 8, 0)
		r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
		r.name = Kit.Text(r, 12, C.text)
		r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
		r.name:SetWordWrap(false)
		r.name:SetJustifyH("LEFT")
		r.button = Kit.FlatButton(r, "", opts.buttonWidth or 170, function()
			opts.click(r)
		end)
		r.button:SetHeight(22)
		if opts.act then
			r.act = Kit.FlatButton(r, "", ACT_W, function()
				opts.act(r)
			end)
			r.act:SetHeight(22)
			r.act:SetPoint("RIGHT", -6, 0)
			r.button:SetPoint("RIGHT", r.act, "LEFT", -6, 0)
		else
			r.button:SetPoint("RIGHT", -6, 0)
		end
		r.button.label:SetWordWrap(false)
		r.note = Kit.Text(r, 10, C.dim)
		r.note:SetJustifyH("RIGHT")
		r.note:SetPoint("RIGHT", r.button, "LEFT", -10, 0)
		r.note:SetWordWrap(false)
		if opts.tip then
			r:EnableMouse(true)
			r:SetScript("OnEnter", function(self)
				if self.data then
					GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
					opts.tip(self, GameTooltip)
					GameTooltip:Show()
				end
			end)
			r:SetScript("OnLeave", function()
				GameTooltip:Hide()
			end)
		end
		if opts.press then
			r:EnableMouse(true)
			r:SetScript("OnMouseUp", function(self, button)
				if button == "LeftButton" and self.data then
					opts.press(self)
				end
			end)
		end
		rows[i] = r
		return r
	end
	page:Add({
		refresh = function()
			data = opts.rows()
			for i, d in ipairs(data) do
				local r = Row(i)
				r.data = d
				opts.paint(r, d)
			end
			for i = #data + 1, #rows do
				rows[i]:Hide()
				rows[i].data = nil
			end
		end,
		place = function(y, width)
			for i = 1, #data do
				local r = rows[i]
				r.name:SetWidth(math.max(80, width - (opts.buttonWidth or 170) - (opts.act and ACT_W + 6 or 0) - 150))
				r:ClearAllPoints()
				r:SetPoint("TOPLEFT", 0, -y)
				r:SetPoint("TOPRIGHT", 0, -y)
				r:Show()
				y = y + 30
			end
			return y
		end,
	})
	return rows
end

-- ----------------------------------------------------------------- the label box

local labelBox -- the small window that asks for a button label, made on first use

-- Sets what the button of a spell's macro says ("" for nothing) and renames the macro.
function Settings.SetLabel(spell, text)
	text = type(text) == "string" and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
	Stack.SetPick(spell, "label", Chains.Cut(text, Chains.MAX_NAME))
	Stack.Relink()
	Stack.Changed()
end

-- Asks what the button of a spell's macro should say. Enter keeps it, Escape leaves it as it was.
function Settings.AskLabel(e)
	local C = Kit.COLORS
	if not labelBox then
		local f = CreateFrame("Frame", "MacroStackLabelBox", UIParent)
		f:SetSize(300, 112)
		f:SetPoint("CENTER", 0, 120)
		f:SetFrameStrata("FULLSCREEN_DIALOG")
		f:EnableMouse(true)
		Kit.Tex(f, C.bg or C.box):SetAllPoints()
		Kit.Outline(f, C.gold)
		f.title = Kit.Text(f, 12, C.gold)
		f.title:SetPoint("TOPLEFT", 14, -12)
		f.hint = Kit.Text(f, 10, C.dim)
		f.hint:SetPoint("TOPLEFT", 14, -30)
		f.hint:SetText(L["What the button says. Up to 16 letters. Empty: nothing."])
		local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
		box:SetSize(264, 22)
		box:SetPoint("TOPLEFT", 20, -48)
		box:SetAutoFocus(true)
		box:SetMaxBytes(Chains.MAX_NAME + 1)
		f.box = box
		local function Keep()
			f:Hide()
			if f.spell then
				Settings.SetLabel(f.spell, box:GetText())
			end
		end
		box:SetScript("OnEnterPressed", Keep)
		box:SetScript("OnEscapePressed", function()
			f:Hide()
		end)
		f.ok = Kit.FlatButton(f, L["Keep"], 90, Keep)
		f.ok:SetPoint("BOTTOMRIGHT", -12, 10)
		f.cancel = Kit.FlatButton(f, L["Cancel"], 90, function()
			f:Hide()
		end)
		f.cancel:SetPoint("RIGHT", f.ok, "LEFT", -8, 0)
		f:Hide()
		labelBox = f
	end
	labelBox.spell = e.name
	labelBox.title:SetText(Kit.EscapeText(e.name))
	labelBox.box:SetText(Stack.Label(e.name))
	labelBox:Show()
	labelBox:Raise()
	labelBox.box:SetFocus()
	labelBox.box:HighlightText()
	return labelBox
end

-- ----------------------------------------------------------------- the Bars page

local scan = {} -- the last Stack.Scan(), shared by the page's three lists

-- The entries of one kind group ("harm", "help", or "other" for the rest).
local function Group(kind)
	local out = {}
	for _, e in ipairs(scan) do
		local k = e.kind
		if k == "any" then
			k = "other"
		end
		if k == kind then
			out[#out + 1] = e
		end
	end
	return out
end

-- The grey note beside a spell: what state its macro is in.
local function StateText(e)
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

-- What the chain menu of a spell holds, as data (the game's menu is drawn from it):
-- { { kind = "title" | "radio" | "check" | "divider" | "sub" | "button", text, get, set, run, items }, ... }
function Settings.SpellMenu(e)
	local function Changed()
		Stack.Relink()
		Stack.Changed()
	end
	local items = { { kind = "title", text = e.name } }
	for _, choice in ipairs(ChainChoices(true)) do
		local key, text = choice[1], choice[2]
		if key ~= "none" then
			text = text .. "  |cff8a8a8a" .. Settings.ChainSteps(key) .. "|r"
		end
		items[#items + 1] = { kind = "radio", text = text, get = function()
			return Stack.ChainKey(e.name, e.kind) == key
		end, set = function()
			Stack.SetPick(e.name, "chain", key)
			Changed()
		end }
	end
	-- What this spell's macro checks, each one on as its chain has it and free to take out.
	local chain = ns.db.chains[Stack.ChainKey(e.name, e.kind)]
	if chain then
		local inChain = {}
		for _, unit in ipairs(chain.steps) do
			inChain[unit] = true
		end
		-- A set of units kept on a pick ("skip" or "add"), flipped for one unit.
		local function Flip(field, unit)
			local set = {}
			for k, v in pairs(Stack.Pick(e.name)[field] or {}) do
				set[k] = v
			end
			set[unit] = not set[unit] or nil
			Stack.SetPick(e.name, field, next(set) and set or nil)
			Changed()
		end
		items[#items + 1] = { kind = "divider" }
		items[#items + 1] = { kind = "title", text = L["Casts on, in this order"] }
		for _, unit in ipairs(Chains.UNITS) do
			if not (unit == "player" and chain.kind == "harm") then
				items[#items + 1] = { kind = "check", text = UNIT_NAMES[unit], unit = unit, get = function()
					local pick = Stack.Pick(e.name)
					if inChain[unit] then
						return not (pick.skip and pick.skip[unit])
					end
					return pick.add ~= nil and pick.add[unit] == true
				end, set = function()
					Flip(inChain[unit] and "skip" or "add", unit)
				end }
			end
		end
		items[#items + 1] = { kind = "divider" }
		if chain.kind ~= "any" then
			items[#items + 1] = { kind = "check", flag = "kind",
				text = chain.kind == "harm" and L["Only enemies"] or L["Only friends"], get = function()
					return not Stack.Pick(e.name).anyone
				end, set = function()
					Stack.SetPick(e.name, "anyone", not Stack.Pick(e.name).anyone or nil)
					Changed()
				end }
		end
		if not chain.dead then
			items[#items + 1] = { kind = "check", flag = "alive", text = L["Only the living"], get = function()
				return not Stack.Pick(e.name).dead
			end, set = function()
				Stack.SetPick(e.name, "dead", not Stack.Pick(e.name).dead or nil)
				Changed()
			end }
		end
	end
	items[#items + 1] = { kind = "divider" }
	items[#items + 1] = { kind = "check", text = L["Stop casting first"], get = function()
		return Stack.Pick(e.name).stop == true
	end, set = function()
		Stack.SetPick(e.name, "stop", not Stack.Pick(e.name).stop or nil)
		Changed()
	end }
	if e.kind == "harm" then
		items[#items + 1] = { kind = "check", text = L["Start attack"], get = function()
			local pick = Stack.Pick(e.name).attack
			if pick == nil then
				return ns.db.attack == true
			end
			return pick
		end, set = function()
			local pick = Stack.Pick(e.name).attack
			if pick == nil then
				pick = ns.db.attack == true
			end
			Stack.SetPick(e.name, "attack", not pick)
			Changed()
		end }
	end
	items[#items + 1] = { kind = "button", text = L["Label on the button..."], run = function()
		Settings.AskLabel(e)
	end }
	-- One button for a friend and an enemy spell: the spells of the other kind on the bars.
	local other = e.kind == "harm" and "help" or e.kind == "help" and "harm" or nil
	local partners = other and Group(other) or {}
	if #partners > 0 then
		local sub = { { kind = "radio", text = L["Nothing"], get = function()
			return Stack.Pick(e.name).pair == nil
		end, set = function()
			Stack.SetPick(e.name, "pair", nil)
			Changed()
		end } }
		for _, p in ipairs(partners) do
			sub[#sub + 1] = { kind = "radio", text = p.name, get = function()
				return Stack.Pick(e.name).pair == p.name
			end, set = function()
				Stack.SetPick(e.name, "pair", p.name)
				Changed()
			end }
		end
		items[#items + 1] = { kind = "sub", items = sub,
			text = other == "help" and L["On a friend, cast"] or L["On an enemy, cast"] }
	end
	return items
end

-- The menu behind a spell's name: what its button says, and the way to change it.
function Settings.NameMenu(e)
	local label = Stack.Label(e.name)
	return {
		{ kind = "title", text = e.name },
		{ kind = "button", text = L["Label on the button..."], run = function()
			Settings.AskLabel(e)
		end },
		{ kind = "check", text = L["No label"], get = function()
			return Stack.Label(e.name) == ""
		end, set = function()
			Settings.SetLabel(e.name, label == "" and (Chains.SplitSpell(e.name)) or "")
		end },
	}
end

-- Draws menu data (Settings.SpellMenu) into one of the game's menus.
local function FillMenu(root, items)
	for _, item in ipairs(items) do
		if item.kind == "title" then
			root:CreateTitle(item.text)
		elseif item.kind == "divider" then
			root:CreateDivider()
		elseif item.kind == "radio" then
			root:CreateRadio(item.text, item.get, item.set)
		elseif item.kind == "check" then
			root:CreateCheckbox(item.text, item.get, item.set)
		elseif item.kind == "button" then
			root:CreateButton(item.text, item.run)
		elseif item.kind == "sub" then
			FillMenu(root:CreateButton(item.text), item.items)
		end
	end
end

-- The hover tooltip of a spell row: the exact macro, and how much of the 255 it uses.
local function SpellTip(r, tooltip)
	local e = r.data
	tooltip:AddLine(e.name)
	local spec = Stack.Spec(e.name, e.kind)
	if not spec then
		tooltip:AddLine(L["Left as it is: a plain spell."], 0.6, 0.6, 0.6)
		return
	end
	local body, length = Chains.Build(spec)
	for line in (body .. "\n"):gmatch("(.-)\n") do
		tooltip:AddLine(line, 1, 1, 1)
	end
	local over = length > Chains.MAX_BODY
	tooltip:AddLine(L["%d of 255 letters"]:format(length), over and 1 or 0.6, over and 0.3 or 0.6, over and 0.3 or 0.6)
end

-- One group of spells on the Bars page.
local function SpellList(page, kind)
	return List(page, {
		buttonWidth = 170,
		rows = function()
			return Group(kind)
		end,
		paint = function(r, e)
			r.icon:SetTexture(e.icon)
			r.name:SetText(Kit.EscapeText(e.name))
			r.note:SetText(StateText(e))
			local text = Settings.ChainName(Stack.ChainKey(e.name, e.kind))
			if Stack.Pick(e.name).pair and Stack.ChainKey(e.name, e.kind) ~= "none" then
				text = text .. " + " .. Stack.Pick(e.name).pair
			end
			r.button.label:SetText(Kit.EscapeText(text))
			-- The row's own button: Undo for a spell that is a macro, Apply for one that could be.
			local can = Stack.Body(e.name, e.kind) ~= nil
			local undo = e.made ~= nil and not next(e.slots)
			r.act.label:SetText(undo and L["Undo"] or L["Apply"])
			r.act:SetShown(undo or can)
		end,
		act = function(r)
			local e = r.data
			if e then
				local undo = e.made ~= nil and not next(e.slots)
				Settings.lastResult = ns.Report((undo and Stack.UndoOne or Stack.ApplyOne)(e.name))
				Settings.Refresh()
			end
		end,
		click = function(r)
			if r.data then
				local items = Settings.SpellMenu(r.data)
				Kit.ContextMenu(r.button, function(_, root)
					FillMenu(root, items)
				end)
			end
		end,
		-- A click on the name: the menu to change what the button says.
		press = function(r)
			local e = r.data
			GameTooltip:Hide()
			Kit.ContextMenu(r, function(_, root)
				FillMenu(root, Settings.NameMenu(e))
			end)
		end,
		tip = SpellTip,
	})
end

-- The line at the top of the Bars page: the last result, or where things stand.
local function StatusText()
	if Stack.pending then
		return L["In a fight. MacroStack does it the moment the fight ends."]
	end
	if Settings.lastResult then
		return Settings.lastResult
	end
	local made = 0
	for _ in pairs(ns.char.made) do
		made = made + 1
	end
	return L["%d spells on your bars. %d are MacroStack macros. %d macro slots free."]:format(#scan, made,
		Compat.FreeMacros())
end

-- Runs Apply or Undo from a button and keeps what it did for the status line.
local function Run(fn)
	Settings.lastResult = ns.Report(fn())
	Settings.Refresh()
end

-- The Bars page.
local function BuildBars(page)
	local status = page:Text("", 12, Kit.COLORS.text)
	page:Add({
		refresh = function()
			scan = Stack.Scan()
			status.fs:SetText(StatusText())
		end,
		place = function(y)
			return y
		end,
	})
	page:Buttons({
		{ L["Apply all"], 120, function()
			Run(Stack.Apply)
		end },
		{ L["Undo all"], 120, function()
			Run(Stack.Undo)
		end },
	})
	page:Text(L["Apply turns a spell into a macro in the same slot. Same keybind, same icon. Use a spell's own Apply, or Apply all. Point at a spell to read its macro."]) -- luacheck: no max line length
	page:Section(L["Enemy spells"])
	Settings.harmRows = SpellList(page, "harm")
	page:Section(L["Friendly spells"])
	Settings.helpRows = SpellList(page, "help")
	page:Section(L["Other spells"], L["left alone unless you pick a chain"])
	Settings.otherRows = SpellList(page, "other")
end

-- ----------------------------------------------------------------- the Chains page

local editing = "enemy" -- the chain the Chains page shows

-- The chain being edited (the first one when it is gone).
local function Editing()
	if not ns.db.chains[editing] then
		editing = Chains.Keys(ns.db.chains)[1] or "enemy"
	end
	return ns.db.chains[editing], editing
end

-- After a chain changed: every macro on it follows.
local function ChainChanged()
	Stack.Relink()
	Settings.Refresh()
end

-- Step choices: every unit, and "nothing" to end the chain there.
local function StepChoices()
	local list = { { "", L["Nothing"] } }
	for _, unit in ipairs(Chains.UNITS) do
		list[#list + 1] = { unit, UNIT_NAMES[unit] }
	end
	return list
end

-- Sets step i of the chain being edited; "" removes it and closes the gap.
local function SetStep(i, unit)
	local chain = Editing()
	if not chain then
		return
	end
	local steps = {}
	for n = 1, Chains.MAX_STEPS do
		local step = chain.steps[n]
		if n == i then
			step = unit ~= "" and unit or nil
		end
		if step then
			steps[#steps + 1] = step
		end
	end
	if #steps > 0 then
		chain.steps = steps
		ChainChanged()
	end
end

-- What the chain being edited writes, and who it would pick right now.
local function ChainPreview()
	local chain = Editing()
	if not chain then
		return ""
	end
	local clauses = Chains.Clauses(chain)
	local text = "|cffffffff/cast " .. clauses .. " " .. L["Spell"] .. "|r"
	local who = Compat.Pick(clauses)
	if who then
		text = text .. "\n" .. L["Right now it would pick %s."]:format(Kit.EscapeText(who))
	else
		text = text .. "\n" .. L["Right now it would pick nobody. Point at or target someone to try it."]
	end
	return text
end

-- Makes a chain (a copy of the one shown) and shows it.
function Settings.NewChain()
	local from = Editing()
	local key = Chains.NewKey(ns.db.chains)
	local steps = {}
	for i, unit in ipairs(from and from.steps or { "mouseover", "target" }) do
		steps[i] = unit
	end
	ns.db.chains[key] = { name = L["My chain"], kind = from and from.kind or "harm", steps = steps }
	editing = key
	Settings.Refresh()
	return key
end

-- Deletes the chain shown. Its spells go back to plain spells.
function Settings.DeleteChain()
	local _, key = Editing()
	ns.db.chains[key] = nil
	ChainChanged()
end

-- The Chains page.
local function BuildChains(page)
	page:Section(L["Chain"])
	page:Dropdown(L["Chain to change"], L["Every macro on a chain is rewritten when the chain changes."],
		function()
			return ChainChoices(false)
		end, function()
			return select(2, Editing())
		end, function(v)
			editing = v
			Settings.Refresh()
		end)
	page:Edit(L["Name"], nil, function()
		return Settings.ChainName(select(2, Editing()))
	end, function(text)
		local chain = Editing()
		text = type(text) == "string" and text:gsub("^%s+", ""):gsub("%s+$", "") or ""
		if chain and text ~= "" then
			chain.name = text
			Settings.Refresh()
		end
	end, 170, 24)
	page:Dropdown(L["Casts on"], nil, function()
		return { { "harm", KIND_NAMES.harm }, { "help", KIND_NAMES.help }, { "any", KIND_NAMES.any } }
	end, function()
		local chain = Editing()
		return chain and chain.kind
	end, function(v)
		local chain = Editing()
		if chain then
			chain.kind = v
			ChainChanged()
		end
	end)
	page:Section(L["Target order"], L["the first one that fits gets the spell"])
	Settings.stepItems = {}
	for i = 1, Chains.MAX_STEPS do
		Settings.stepItems[i] = page:Dropdown(L["Step %d"]:format(i), nil, StepChoices, function()
			local chain = Editing()
			return chain and chain.steps[i] or ""
		end, function(v)
			SetStep(i, v)
		end)
	end
	local preview = page:Text("", 12, Kit.COLORS.dim)
	preview.refresh = function()
		preview.fs:SetText(ChainPreview())
	end
	-- Who the chain would pick changes as the mouse moves: look again a few times a second.
	local ticker = CreateFrame("Frame", nil, page.content)
	local waited = 0
	ticker:SetScript("OnUpdate", function(_, elapsed)
		waited = waited + elapsed
		if waited >= 0.3 then
			waited = 0
			preview.fs:SetText(ChainPreview())
		end
	end)
	local delete
	delete = page:Buttons({
		{ L["New chain"], 120, function()
			Settings.NewChain()
		end },
		{ L["Delete chain"], 120, function()
			-- Two clicks within a few seconds, so one stray click cannot delete a chain.
			local b = delete.buttons[2]
			if not b.armed then
				b.armed = true
				b.label:SetText(L["Click again"])
				C_Timer.After(3, function()
					b.armed = nil
					b.label:SetText(L["Delete chain"])
				end)
				return
			end
			b.armed = nil
			b.label:SetText(L["Delete chain"])
			Settings.DeleteChain()
		end },
	})
	page:Section(L["New spells"])
	page:Dropdown(L["Enemy spells start on"], nil, function()
		return ChainChoices(true)
	end, function()
		return ns.db.chains[ns.db.harmChain] and ns.db.harmChain or "none"
	end, function(v)
		ns.db.harmChain = v
		ChainChanged()
	end)
	page:Dropdown(L["Friendly spells start on"], nil, function()
		return ChainChoices(true)
	end, function()
		return ns.db.chains[ns.db.helpChain] and ns.db.helpChain or "none"
	end, function(v)
		ns.db.helpChain = v
		ChainChanged()
	end)
end

-- ----------------------------------------------------------------- the Macros page

-- The Macros page: hand-written macros that say what a chain says.
local function BuildMacros(page)
	page:Text(L["Macros you wrote that are one spell on a target order. Adopt one and it follows its chain from then on. MacroStack never deletes an adopted macro."]) -- luacheck: no max line length
	local none = page:Text("", 12, Kit.COLORS.dim)
	local list = {}
	page:Add({
		refresh = function()
			list = Stack.Adoptable()
			none.fs:SetText(#list == 0 and L["Nothing to adopt right now."] or "")
		end,
		place = function(y)
			return y
		end,
	})
	Settings.adoptRows = List(page, {
		buttonWidth = 100,
		rows = function()
			return list
		end,
		paint = function(r, entry)
			local facts = Compat.Spell(entry.id)
			r.icon:SetTexture(facts and facts.icon or 134400)
			r.name:SetText(Kit.EscapeText(entry.name))
			r.note:SetText(entry.chain and Kit.EscapeText(Settings.ChainName(entry.chain)) or L["new chain"])
			r.button.label:SetText(L["Adopt"])
		end,
		click = function(r)
			if r.data then
				Stack.Adopt(r.data)
				Settings.Refresh()
			end
		end,
		tip = function(r, tooltip)
			tooltip:AddLine(r.data.name)
			for line in (r.data.body .. "\n"):gmatch("(.-)\n") do
				tooltip:AddLine(line, 1, 1, 1)
			end
		end,
	})
end

-- ----------------------------------------------------------------- the Options page

-- The Options page.
local function BuildOptions(page)
	page:Section(L["Friend chains"])
	page:Dropdown(L["Hold to cast on myself"], L["Friend chains pick you while this key is down."], function()
		return { { "none", L["Nothing"] }, { "alt", "Alt" }, { "shift", "Shift" }, { "ctrl", "Ctrl" } }
	end, function()
		return ns.db.selfMod
	end, function(v)
		ns.db.selfMod = v
		Stack.Relink()
	end)
	page:Section(L["Enemy spells"])
	page:Toggle("attack", L["Start attack"], L["Enemy spells also start your attack. Each spell can say otherwise."],
		function()
			Stack.Relink()
		end)
	page:Section(L["Bars"])
	page:Dropdown(L["Label on new buttons"], L["A macro's name shows on its button. Each spell can have its own."],
		function()
			return { { "none", L["Nothing"] }, { "spell", L["The spell's name"] } }
		end, function()
			return ns.db.labels
		end, function(v)
			ns.db.labels = v
			Stack.Relink()
		end)
	page:Toggle("autoConvert", L["Convert new spells on their own"],
		L["A spell you put on your bars later gets its macro without pressing Apply."])
	page:Check(L["Show the minimap button"], nil, function()
		return not ns.db.minimapHide
	end, function(v)
		ns.db.minimapHide = not v
		Settings.UpdateMinimap()
	end)
end

-- The Commands page.
local function BuildHelp(page)
	page:Section(L["Commands"])
	for _, line in ipairs(ns.Help()) do
		page:Text(line)
	end
end

local PAGES = {
	{ group = "MacroStack" },
	{ key = "bars", label = L["Bars"], subtitle = L["Every spell on your bars finds its own target."],
		build = BuildBars, reset = false },
	{ key = "chains", label = L["Chains"], subtitle = L["Who a spell goes to, in order."], build = BuildChains,
		reset = false },
	{ key = "macros", label = L["Your macros"], subtitle = L["Hand-written macros MacroStack can take over."],
		build = BuildMacros, reset = false },
	{ key = "options", label = L["Options"], subtitle = L["Small things."], build = BuildOptions },
	{ key = "help", label = L["Commands"], subtitle = L["Every command."], build = BuildHelp, reset = false },
}

-- ----------------------------------------------------------------- the window

local win -- the kit window, made on first use

-- The window, made on first use.
function Settings.Window()
	if not win then
		win = Kit.NewSettings({
			name = "MacroStackSettings",
			db = function()
				return ns.db
			end,
			defaults = ns.DEFAULTS,
			onReset = function()
				Stack.Relink()
			end,
			pages = PAGES,
			onError = ns.Fault,
			version = Kit.Version(ns.ADDON),
			suite = "MacroStack",
		})
		Settings.pages = win.pages -- for tests
	end
	return win
end

-- Opens the window on page key (or the last page shown).
function Settings.Open(key)
	Settings.Window():Open(key)
end

-- True while the window is open.
function Settings.IsShown()
	return win ~= nil and win:IsShown()
end

-- Opens or closes the window.
function Settings.Toggle()
	if Settings.IsShown() then
		win:Close()
	else
		Settings.lastResult = nil
		-- Macros made by an older version are brought in line once a session.
		if not Settings.relinked then
			Settings.relinked = true
			Stack.Relink()
		end
		Settings.Open()
	end
end

-- Paints the open page again (after the bars, the macros or a chain changed).
function Settings.Refresh()
	if Settings.IsShown() and win.Refresh then
		win:Refresh()
	end
end

-- ----------------------------------------------------------------- minimap button

-- The minimap tooltip.
local function FillTooltip(tooltip)
	tooltip:AddLine("MacroStack")
	tooltip:AddLine(L["Left-click: settings"], 0.7, 0.7, 0.7)
	tooltip:AddLine(L["Right-click: Apply all"], 0.7, 0.7, 0.7)
end

-- Left-click opens or closes settings, right-click applies (the result shows on screen).
function Settings.Click(button)
	if button == "RightButton" then
		local text = ns.Report(Stack.Apply())
		Settings.lastResult = text
		UIErrorsFrame:AddMessage("MacroStack: " .. text, 1, 0.82, 0)
	else
		Settings.Toggle()
	end
end

-- Shows or hides the minimap button per the setting.
function Settings.UpdateMinimap()
	if Settings.minimap then
		Settings.minimap:Update()
	end
end

-- At login: the switcher entry and the minimap button.
function Settings.Setup()
	Kit.RegisterSuite({ key = "MacroStack", title = "MacroStack", icon = ns.ICON, open = function()
		Settings.Open()
	end, window = function()
		return Settings.Window()
	end })
	Settings.minimap = Kit.NewMinimapButton({
		name = "MacroStack",
		icon = ns.ICON,
		db = function()
			return ns.db
		end,
		onClick = Settings.Click,
		tooltip = FillTooltip,
	})
end
