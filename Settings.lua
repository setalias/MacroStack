-- MacroStack's settings window (the kit's), its minimap button and its place in the other
-- Forever addons' switcher.
--   Bars     the spells on your bars, a chain for each, Apply and Undo all
--   Chains   the target orders, yours to change; every macro on a chain follows
--   Callouts the callout wheels (Callouts.lua)
--   Macros   hand-written macros MacroStack can take over
--   Options  the self-cast key, start attack, auto convert

local _, ns = ...
local L = ns.L
local Kit = LibStub("ForeverKit-1")
local Chains = ns.Chains
local Stack = ns.Stack
local Compat = ns.Compat

local Bars = ns.Bars

local Settings = {}
ns.Settings = Settings

-- ----------------------------------------------------------------- words

-- A step as the player reads it.
local UNIT_NAMES = {
	mouseover = L["Mouseover"],
	target = L["Target"],
	targettarget = L["Target of target"],
	focus = L["Focus"],
	focustarget = L["Target of focus"],
	pet = L["Pet"],
	player = L["Self"],
	plain = L["Normal cast (no condition)"],
}

-- The starting chains' names (a chain the player named keeps its own).
local CHAIN_NAMES = {
	enemy = L["Offensive"],
	friend = L["Support"],
	hover = L["Any target"],
	focus = L["Focus first"], -- the two below are no starting orders any more; a save can still hold them
	self = L["Self"],
}

Settings.UNIT_NAMES = UNIT_NAMES

local KIND_NAMES = { harm = L["Hostile targets"], help = L["Friendly targets"], any = L["Any target"] }

-- A chain's name.
function Settings.ChainName(key)
	if key == "none" then
		return L["Don't change"]
	end
	local chain = ns.db.chains[key]
	if not chain then
		return L["Don't change"]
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
		list[1] = { "none", L["Don't change"] }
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
		f.hint:SetText(L["The text on the button. Up to 16 letters. Empty: none."])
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
		text = text .. "\n" .. L["Right now it would cast on %s."]:format(Kit.EscapeText(who))
	else
		text = text .. "\n" .. L["Right now it would cast on nobody. Mouse over or target someone to try it."]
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
	ns.db.chains[key] = { name = L["My target order"], kind = from and from.kind or "harm", steps = steps }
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
	page:Section(L["Target order"])
	page:Dropdown(L["Target order to change"], L["Change a target order and every macro that uses it is rewritten."],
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
	page:Dropdown(L["For"], nil, function()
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
	page:Section(L["Who it casts on"], L["first match wins"])
	local steps = Bars.StepList(page.content, {
		get = function()
			local chain = Editing()
			return chain and chain.steps or {}
		end,
		kind = function()
			local chain = Editing()
			return chain and chain.kind or "any"
		end,
		set = function(list)
			local chain = Editing()
			if chain then
				chain.steps = list
				ChainChanged()
			end
		end,
	})
	Settings.chainSteps = steps
	page:Add({
		refresh = function()
			steps.Refresh()
		end,
		place = function(y)
			steps:ClearAllPoints()
			steps:SetPoint("TOPLEFT", 12, -(y + 6))
			steps:SetWidth(300)
			steps:Show()
			return y + 6 + steps.height + 8
		end,
	})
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
		{ L["New target order"], 120, function()
			Settings.NewChain()
		end },
		{ L["Delete target order"], 120, function()
			-- Two clicks within a few seconds, so one stray click cannot delete a chain.
			local b = delete.buttons[2]
			if not b.armed then
				b.armed = true
				b.label:SetText(L["Click again"])
				C_Timer.After(3, function()
					b.armed = nil
					b.label:SetText(L["Delete target order"])
				end)
				return
			end
			b.armed = nil
			b.label:SetText(L["Delete target order"])
			Settings.DeleteChain()
		end },
	})
	page:Section(L["New spells"])
	page:Dropdown(L["Offensive spells start on"], nil, function()
		return ChainChoices(true)
	end, function()
		return ns.db.chains[ns.db.harmChain] and ns.db.harmChain or "none"
	end, function(v)
		ns.db.harmChain = v
		ChainChanged()
	end)
	page:Dropdown(L["Support spells start on"], nil, function()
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
	page:Text(L["Macros you wrote that cast one spell on a target order. Take one over and it follows its target order from then on. MacroStack never deletes a macro it took over."]) -- luacheck: no max line length
	local none = page:Text("", 12, Kit.COLORS.dim)
	local list = {}
	page:Add({
		refresh = function()
			list = Stack.Adoptable()
			none.fs:SetText(#list == 0 and L["Nothing to take over right now."] or "")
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
			r.note:SetText(entry.chain and Kit.EscapeText(Settings.ChainName(entry.chain)) or L["new target order"])
			r.button.label:SetText(L["Take over"])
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
	page:Section(L["Self-cast"])
	page:Dropdown(L["Self-cast key"], L["Hold it and support spells cast on you."], function()
		return { { "none", L["Nothing"] }, { "alt", "Alt" }, { "shift", "Shift" }, { "ctrl", "Ctrl" } }
	end, function()
		return ns.db.selfMod
	end, function(v)
		ns.db.selfMod = v
		Stack.Relink()
	end)
	page:Section(L["Offensive spells"])
	page:Toggle("attack", L["Start attack"], L["Offensive spells also start your attack. Each spell can say otherwise."],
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
	page:Toggle("autoConvert", L["Make macros for new spells"],
		L["A spell you put on your bars later gets its macro on its own."])
	page:Check(L["Show the minimap button"], nil, function()
		return not ns.db.minimapHide
	end, function(v)
		ns.db.minimapHide = not v
		Settings.UpdateMinimap()
	end)
	ns.Callouts.BuildOptions(page)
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
	{ key = "bars", icon = ns.MEDIA .. "page-bars",
		label = L["Bars"], subtitle = L["Every spell on your bars finds its own target."],
		build = Bars.Build, reset = false },
	{ key = "chains", icon = ns.MEDIA .. "page-chains",
		label = L["Target orders"], subtitle = L["Who a spell casts on, first match wins."],
		build = BuildChains,
		reset = false },
	{ key = "callouts", icon = "Interface\\Icons\\Ability_Warrior_BattleShout",
		label = L["Callouts"], subtitle = L["Hold a key, flick, let go: said and marked."],
		build = ns.Callouts.Build, reset = false },
	{ key = "macros", icon = ns.MEDIA .. "page-macros",
		label = L["Your macros"], subtitle = L["Macros you wrote that MacroStack can take over."],
		build = BuildMacros, reset = false },
	{ key = "options", icon = ns.MEDIA .. "page-options",
		label = L["Options"], subtitle = L["Small things."], build = BuildOptions },
	{ key = "help", icon = ns.MEDIA .. "page-commands",
		label = L["Commands"], subtitle = L["Every command."], build = BuildHelp, reset = false },
}

-- ----------------------------------------------------------------- the window

local win -- the kit window, made on first use

-- The window, made on first use.
function Settings.Window()
	if not win then
		win = Kit.NewSettings({
			name = "MacroStackSettings",
			boxes = true,
			db = function()
				return ns.db
			end,
			defaults = ns.DEFAULTS,
			onReset = function()
				ns.Wheel.Sync()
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
	tooltip:AddLine(L["Right-click: Make all macros"], 0.7, 0.7, 0.7)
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
