-- A small stand-in for the WoW: Forever client, enough to load MacroStack and drive it.
-- Tests describe the game in a state table (Mock.DefaultState), call Mock.Login(state), then
-- change the state and fire events.

local Mock = {}

local frames = {}

-- Stands for a value the game keeps secret.
Mock.SECRET = "<secret>"

local function NewFrame(kind, name)
	local f = { kind = kind, name = name, scripts = {}, events = {}, shown = false, text = "" }
	function f:GetName()
		return self.name
	end
	function f:RegisterEvent(event)
		self.events[event] = true
	end
	function f:UnregisterEvent(event)
		self.events[event] = nil
	end
	function f:SetScript(script, fn)
		self.scripts[script] = fn
		-- As in the game: a key script turns keyboard input on, and keys stop at the frame.
		if fn and (script == "OnKeyDown" or script == "OnKeyUp") then
			self.keyboard = true
		end
	end
	function f:EnableKeyboard(on)
		self.keyboard = on and true or false
	end
	function f:SetPropagateKeyboardInput(on) -- restricted-ok: mock
		self.propagate = on and true or false
	end
	function f:GetScript(script)
		return self.scripts[script]
	end
	-- Anchors, kept so tests can see where a window was placed.
	function f:SetPoint(...)
		local anchors = rawget(self, "anchors") or {}
		anchors[#anchors + 1] = { ... }
		rawset(self, "anchors", anchors)
	end
	function f:ClearAllPoints()
		rawset(self, "anchors", {})
	end
	function f:Show()
		self.shown = true
	end
	function f:Hide()
		self.shown = false
		if self.scripts.OnHide then
			self.scripts.OnHide(self)
		end
	end
	function f:IsShown()
		return self.shown
	end
	function f:SetText(text)
		self.text = text
	end
	function f:GetText()
		return self.text
	end
	function f:SetTitle(title)
		self.title = title
	end
	function f:HighlightText()
		self.highlighted = true
	end
	function f:CreateFontString()
		return NewFrame("FontString")
	end
	function f:CreateTexture()
		return NewFrame("Texture")
	end
	function f:GetStringHeight()
		return 12
	end
	function f:GetWidth()
		return 140
	end
	function f:IsVisible()
		return self.shown
	end
	function f:SetAlpha(a)
		self.alpha = a
	end
	function f:SetShown(on)
		if on then
			self:Show()
		else
			self.shown = false
		end
	end
	function f:SetEnabled(on)
		self.enabled = on and true or false
	end
	function f:IsEnabled()
		return rawget(self, "enabled") ~= false
	end
	function f:SetChecked(v)
		self.checked = v and true or false
	end
	function f:GetChecked()
		return self.checked == true
	end
	setmetatable(f, {
		-- Any game method the mock does not model is a no-op. Refresh and Paint are the kit's own
		-- optional fields on its controls (never game methods), so those stay nil when unset.
		__index = function(_, key)
			if key == "Refresh" or key == "Paint" then
				return nil
			end
			return function() end
		end,
	})
	frames[#frames + 1] = f
	if name then
		_G[name] = f
	end
	return f
end


function Mock.Fire(event, ...)
	for _, f in ipairs(frames) do
		if f.events[event] and f.scripts.OnEvent then
			f.scripts.OnEvent(f, event, ...)
		end
	end
end

-- Runs every OnUpdate script once, as if 0.2 seconds went by.
function Mock.Tick()
	for _, f in ipairs(frames) do
		if f.scripts.OnUpdate then
			f.scripts.OnUpdate(f, 0.2)
		end
	end
end

local timers = {}

-- Runs the waiting C_Timer callbacks (and any they schedule).
function Mock.RunTimers()
	local guard = 0
	while #timers > 0 do
		guard = guard + 1
		assert(guard < 100, "timers keep scheduling timers")
		local batch = timers
		timers = {}
		for _, fn in ipairs(batch) do
			fn()
		end
	end
end

-- Spells the tests use: [spellID] = { name, rank, "harm" | "help" | "any" | "other" | "passive" }.
Mock.SPELLS = {
	[8042] = { "Earth Shock", "Rank 1", "harm" },
	[8046] = { "Earth Shock", "Rank 4", "harm" },
	[403] = { "Lightning Bolt", "Rank 1", "harm" },
	[331] = { "Healing Wave", "Rank 1", "help" },
	[526] = { "Cure Poison", "", "help" },
	[370] = { "Purge", "Rank 1", "harm" },
	[324] = { "Lightning Shield", "Rank 1", "other" },
	[2008] = { "Ancestral Spirit", "Rank 1", "help" },
	[9999] = { "Passive Thing", "", "passive" },
}

function Mock.DefaultState()
	return {
		combat = false,
		known = { [8046] = true, [403] = true, [331] = true, [526] = true, [370] = true, [324] = true },
		-- [slot] = { "spell", spellID } or { "macro", macro name }
		slots = { [1] = { "spell", 8046 }, [2] = { "spell", 403 }, [3] = { "spell", 331 }, [4] = { "spell", 324 },
			[13] = { "spell", 8046 } },
		macros = {}, -- character macros, in order: { name = , body = }
		accountMacros = {},
		cursor = nil, -- { "spell", id } or { "macro", name }
		now = 0,
	}
end

-- Puts the game's functions in place, reading from state.
local function Install(state)
	frames, timers = {}, {}
	Mock.chat = {}
	_G.issecretvalue = function(v)
		return v == Mock.SECRET
	end
	Mock.errors = {}
	_G.UIErrorsFrame = { AddMessage = function(_, text)
		Mock.errors[#Mock.errors + 1] = text
	end }
	_G.DEFAULT_CHAT_FRAME = { AddMessage = function(_, text)
		Mock.chat[#Mock.chat + 1] = text
	end }
	_G.CreateFrame = function(kind, name, _, template)
		local f = NewFrame(kind, name)
		f.template = template
		f.attributes = {}
		function f:SetAttribute(k, v)
			self.attributes[k] = v
		end
		function f:GetAttribute(k)
			return self.attributes[k]
		end
		-- Secure frames (callout wheels): frame refs, the wrapped click snippet, hooks, and the
		-- mouse position against a screen 1000 wide and 1000 high.
		f.refs, f.hooks = {}, {}
		function f:GetFrameRef(label)
			return self.refs[label]
		end
		function f:HookScript(script, fn)
			self.hooks[script] = fn
		end
		-- Bindings a secure snippet sets through a frame (allowed in a fight).
		f.bound = {}
		function f:SetBindingClick(_, key, button)
			state.keys[key] = button
			self.bound[key] = true
		end
		function f:ClearBindings()
			for key in pairs(self.bound) do
				state.keys[key] = nil
			end
			self.bound = {}
		end
		if template == "SecureHandlerBaseTemplate" then
			function f:GetWidth()
				return 1000
			end
			function f:GetHeight()
				return 1000
			end
			function f:GetMousePosition()
				local m = state.mouse or { 500, 500 }
				return m[1] / 1000, m[2] / 1000
			end
			function f:GetEffectiveScale()
				return 1
			end
		end
		return f
	end
	_G.SecureHandlerSetFrameRef = function(frame, label, ref)
		frame.refs[label] = ref
	end
	_G.SecureHandlerWrapScript = function(frame, script, _, body)
		frame.wrap = { script = script, body = body }
	end
	state.keys = {}
	_G.ClearOverrideBindings = function()
		assert(not state.combat, "bindings cannot change in combat")
		state.keys = {}
	end
	_G.SetOverrideBindingClick = function(_, _, key, button)
		assert(not state.combat, "bindings cannot change in combat")
		state.keys[key] = button
	end
	_G.date = os.date
	_G.LE_PARTY_CATEGORY_INSTANCE = 2
	_G.IsInGroup = function(category)
		if category == 2 then
			return state.group == "instance"
		end
		return state.group ~= nil
	end
	_G.IsInRaid = function()
		return state.group == "raid"
	end
	_G.GetCursorPosition = function()
		local m = state.mouse or { 500, 500 }
		return m[1], m[2]
	end
	_G.GetBindingText = function(key)
		return key
	end
	_G.GetBindingAction = function(key)
		return state.bindings and state.bindings[key] or ""
	end
	_G.UIParent = NewFrame("Frame", "UIParent")
	_G.UISpecialFrames = {}
	_G.SlashCmdList = {}
	_G.GameTooltip = NewFrame("GameTooltip", "GameTooltip")
	_G.Minimap = NewFrame("Minimap", "Minimap")
	_G.InCombatLockdown = function()
		return state.combat
	end
	_G.IsControlKeyDown = function() return false end
	_G.IsAltKeyDown = function() return false end
	_G.IsShiftKeyDown = function() return false end
	_G.GetLocale = function() return "enUS" end
	_G.GetTime = function() return state.now end
	_G.C_Timer = { After = function(_, fn)
		timers[#timers + 1] = fn
	end }
	_G.C_AddOns = { GetAddOnMetadata = function() return "@project-version@" end }
	-- Macros: account-wide ones are 1..120, the character's 121..138, by index or by name.
	local function FindMacro(which)
		if type(which) == "number" then
			if which > 120 then
				return state.macros, which - 120
			end
			return state.accountMacros, which
		end
		for _, list in ipairs({ state.accountMacros, state.macros }) do
			for i, m in ipairs(list) do
				if m.name == which then
					return list, i
				end
			end
		end
	end
	_G.Constants = { MacroConsts = { MAX_ACCOUNT_MACROS = 120, MAX_CHARACTER_MACROS = state.maxMacros or 18 } }
	_G.GetNumMacros = function()
		return #state.accountMacros, #state.macros
	end
	_G.GetMacroInfo = function(which)
		local list, i = FindMacro(which)
		local m = list and list[i]
		if m then
			return m.name, 134400, m.body .. "\n" -- the game adds a line break at the end
		end
	end
	_G.CreateMacro = function(name, _, body, perCharacter)
		local list = perCharacter and state.macros or state.accountMacros
		assert(#list < (perCharacter and (state.maxMacros or 18) or 120), "no free macro slot")
		assert(#name <= 16, "macro name too long")
		assert(#body <= 255, "macro too long")
		-- state.trimNames: a client that does not keep a name made of spaces.
		if state.trimNames and not name:find("%S") then
			name = ""
		end
		list[#list + 1] = { name = name, body = body }
		return #list + (perCharacter and 120 or 0)
	end
	_G.EditMacro = function(which, name, _, body)
		local list, i = FindMacro(which)
		assert(list and list[i], "no such macro")
		assert(not state.combat, "macro changed in combat")
		list[i].body = body
		if name and name ~= list[i].name then
			assert(#name <= 16, "macro name too long")
			if state.trimNames and not name:find("%S") then
				name = ""
			end
			-- Buttons hold the macro itself, so they follow its new name.
			for _, action in pairs(state.slots) do
				if action[1] == "macro" and action[2] == list[i].name then
					action[2] = name
				end
			end
			list[i].name = name
		end
		return i + (list == state.macros and 120 or 0)
	end
	_G.DeleteMacro = function(which)
		local list, i = FindMacro(which)
		if list and list[i] then
			local name = list[i].name
			table.remove(list, i)
			for slot, action in pairs(state.slots) do
				if action[1] == "macro" and action[2] == name then
					state.slots[slot] = nil
				end
			end
		end
	end
	_G.PickupMacro = function(which)
		local list, i = FindMacro(which)
		if list and list[i] then
			state.cursor = { "macro", list[i].name }
		end
	end
	_G.GetCursorInfo = function()
		if state.cursor then
			if state.cursor[1] == "spell" then
				return "spell", 1, "spell", state.cursor[2] -- as the game: slot, book, spell ID
			end
			return state.cursor[1], state.cursor[2]
		end
	end
	_G.ClearCursor = function()
		state.cursor = nil
	end
	_G.PlaceAction = function(slot)
		assert(not state.combat, "action placed in combat")
		local was = state.slots[slot]
		state.slots[slot] = state.cursor
		state.cursor = was
		Mock.Fire("ACTIONBAR_SLOT_CHANGED", slot)
	end
	_G.GetActionInfo = function(slot)
		local action = state.slots[slot]
		if action then
			return action[1], action[1] == "spell" and action[2] or 1
		end
	end
	_G.C_ActionBar = { GetActionText = function(slot)
		local action = state.slots[slot]
		return action and action[1] == "macro" and action[2] or nil
	end, HasAction = function(slot)
		return state.slots[slot] ~= nil
	end, GetActionTexture = function(slot)
		return state.slots[slot] and 134400 or nil
	end }
	-- A spell by ID, or by name: the best rank the character knows.
	local function FindSpell(spell)
		if type(spell) == "number" then
			return Mock.SPELLS[spell] and spell
		end
		local best
		for id, s in pairs(Mock.SPELLS) do
			if s[1] == spell and state.known[id] and (not best or id > best) then
				best = id
			end
		end
		return best
	end
	_G.C_Spell = {
		GetSpellInfo = function(spell)
			local id = FindSpell(spell)
			return id and { spellID = id, name = Mock.SPELLS[id][1], iconID = 136000 + id } or nil
		end,
		GetSpellSubtext = function(id)
			return Mock.SPELLS[id] and Mock.SPELLS[id][2]
		end,
		IsSpellPassive = function(id)
			return Mock.SPELLS[id][3] == "passive"
		end,
		IsSpellHelpful = function(id)
			local kind = Mock.SPELLS[id][3]
			return kind == "help" or kind == "any"
		end,
		IsSpellHarmful = function(id)
			local kind = Mock.SPELLS[id][3]
			return kind == "harm" or kind == "any"
		end,
		PickupSpell = function(id)
			state.cursor = { "spell", id }
		end,
	}
	_G.SecureCmdOptionParse = function(clauses)
		-- The wheel's own question: no target, but the mouse is over someone?
		if clauses == "[@mouseover,exists] yes; no" then
			return state.mouseover and "yes" or "no"
		elseif clauses == "[@target,exists] yes; no" then
			return state.target and "yes" or "no"
		end
		return state.pick and "x", state.pick
	end
	_G.UnitName = function(unit)
		return unit == "player" and "Tester" or (state.names and state.names[unit])
	end
	_G.UnitFullName = function() return "Tester", "Realm" end
	_G.GetRealmName = function() return "Realm" end
	_G.GetNormalizedRealmName = function() return "Realm" end
	_G.UnitClass = function() return "Class", "SHAMAN" end
	_G.LibStub = nil
	_G.MacroStackDB = state.savedDB
	_G.MacroStackCharDB = state.savedChar
end

-- Presses (down = true) or lets go of the key that clicks a secure button: runs the snippet
-- wrapped around its click the way the game would, then "runs" the macro the button holds when
-- the button acts on that half of the click, then the addon's own hook. Returns the macro run
-- (nil when the button did not act).
function Mock.Click(button, down, mouse)
	mouse = mouse or "LeftButton"
	local run = assert(loadstring("local self, button, down = ...\n" .. button.wrap.body))
	run(button, mouse, down)
	local ran
	if button.attributes.pressAndHoldAction then
		-- A press-and-hold button: "type" acts on the way down, "typerelease" on the way up.
		if button.attributes[down and "type" or "typerelease"] == "macro" then
			ran = button.attributes.macrotext
		end
	elseif not down and button.attributes.type == "macro" then
		ran = button.attributes.macrotext -- a plain button that acts on the way up
	end
	if button.hooks.OnClick then
		button.hooks.OnClick(button, mouse, down)
	end
	return ran
end

-- The TOC's files, in order.
local function TocFiles(root)
	local files = {}
	for line in io.lines(root .. "MacroStack.toc") do
		line = line:gsub("\r", "")
		if line ~= "" and not line:match("^#") then
			files[#files + 1] = line
		end
	end
	return files
end

-- Loads the addon fresh into a new namespace and logs in.
function Mock.Login(state, root)
	root = root or "./"
	Install(state)
	local ns = {}
	for _, file in ipairs(TocFiles(root)) do
		local chunk, err = loadfile(root .. file:gsub("\\", "/"))
		assert(chunk, err)
		chunk("MacroStack", ns)
	end
	Mock.Fire("PLAYER_LOGIN")
	Mock.ns = ns
	return ns
end

return Mock
