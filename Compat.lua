-- MacroStack: every call into the game's macros, action slots and spells lives here, so a
-- change in the client lands in one place. Values from the game pass through the kit's guards.

local _, ns = ...

local Compat = {}
ns.Compat = Compat

-- Action slots to look at: the main bars and the stance and form pages behind them.
Compat.SLOTS = 180

-- The icon a new macro gets: the question mark, which the game swaps for the spell's own.
local QUESTION_MARK = 134400

-- How many macros fit: account-wide, per character.
function Compat.MacroLimits()
	local consts = type(Constants) == "table" and Constants.MacroConsts
	if type(consts) == "table" then
		return ns.Number(consts.MAX_ACCOUNT_MACROS) or 120, ns.Number(consts.MAX_CHARACTER_MACROS) or 18
	end
	return 120, 18
end

-- How many macros exist: account-wide, per character.
function Compat.MacroCounts()
	if type(GetNumMacros) ~= "function" then
		return 0, 0
	end
	local account, character = GetNumMacros()
	return ns.Number(account) or 0, ns.Number(character) or 0
end

-- Character macro slots still free.
function Compat.FreeMacros()
	local _, max = Compat.MacroLimits()
	local _, used = Compat.MacroCounts()
	return math.max(0, max - used)
end

-- A macro's text as the game hands it back, without the line break the game adds at the end.
local function Text(body)
	return ((ns.String(body) or ""):gsub("[\r\n]+$", ""))
end

-- The index of the character macro with exactly this name, or nil. Looked up one by one: asking
-- the game by name can miss a name it reads differently (one made of spaces).
function Compat.FindMacro(name)
	if type(GetMacroInfo) ~= "function" or type(name) ~= "string" then
		return nil
	end
	local maxAccount = Compat.MacroLimits()
	local _, character = Compat.MacroCounts()
	for i = maxAccount + 1, maxAccount + character do
		local ok, found, _, body = pcall(GetMacroInfo, i)
		if ok and not ns.IsSecret(found) and found == name then
			return i, Text(body)
		end
	end
	-- Not found by walking the list: ask the game by name.
	if type(GetMacroIndexByName) == "function" then
		local ok, index = pcall(GetMacroIndexByName, name)
		index = ok and ns.Number(index) or 0
		if index > maxAccount then
			local got, found, _, body = pcall(GetMacroInfo, index)
			if got and not ns.IsSecret(found) and found == name then
				return index, Text(body)
			end
		end
	end
	return nil
end

-- The ID of the spell the macro with this name shows right now, or nil.
function Compat.MacroSpell(name)
	local index = Compat.FindMacro(name)
	if not index or type(GetMacroSpell) ~= "function" then
		return nil
	end
	local ok, id = pcall(GetMacroSpell, index)
	return ok and ns.Number(id) or nil
end

-- What the game answers about macros and one action slot, as text, for finding faults.
function Compat.Probe(slot)
	local function Say(fn, ...)
		if type(fn) ~= "function" then
			return "missing"
		end
		local out = { pcall(fn, ...) }
		for i = 1, #out do
			out[i] = ns.IsSecret(out[i]) and "secret" or tostring(out[i]):gsub("\n", " / ")
		end
		return table.concat(out, " | ")
	end
	local maxAccount = Compat.MacroLimits()
	return {
		"GetNumMacros: " .. Say(GetNumMacros),
		"MacroLimits: " .. Say(Compat.MacroLimits),
		"GetMacroInfo first: " .. Say(GetMacroInfo, maxAccount + 1),
		"GetActionInfo: " .. Say(GetActionInfo, slot),
		"GetActionText: " .. Say(C_ActionBar.GetActionText, slot),
	}
end

-- The text of the character macro with this name, or nil when there is none.
function Compat.MacroBody(name)
	local _, body = Compat.FindMacro(name)
	return body
end

-- Every macro: { { name = , body = }, ... }, account-wide ones first.
function Compat.Macros()
	local out = {}
	if type(GetMacroInfo) ~= "function" then
		return out
	end
	local maxAccount = Compat.MacroLimits()
	local account, character = Compat.MacroCounts()
	local function Add(index)
		local ok, name, _, body = pcall(GetMacroInfo, index)
		if ok and ns.String(name) then
			out[#out + 1] = { name = name, body = Text(body) }
		end
	end
	for i = 1, account do
		Add(i)
	end
	for i = 1, character do
		Add(maxAccount + i)
	end
	return out
end

-- Makes a character macro. Returns true when the game took it under exactly this name (a name
-- the game changed, such as one of spaces it trimmed, is deleted again and counts as not taken).
function Compat.CreateMacro(name, body)
	if type(CreateMacro) ~= "function" then
		return false
	end
	local ok, index = pcall(CreateMacro, name, QUESTION_MARK, body, true)
	if not ok or index == nil then
		return false
	end
	if Compat.MacroBody(name) ~= body then
		pcall(DeleteMacro, index)
		return false
	end
	return true
end

-- Renames the macro called old, keeping its text. Returns true when it now goes by new.
function Compat.RenameMacro(old, new, body)
	local index = Compat.FindMacro(old)
	if not index or type(EditMacro) ~= "function" then
		return false
	end
	pcall(EditMacro, index, new, nil, body)
	if Compat.MacroBody(new) == body then
		return true
	end
	if Compat.FindMacro(old) then
		return false -- the game kept the old name
	end
	-- The game gave it some other name: find it by its text and give the old name back.
	local maxAccount = Compat.MacroLimits()
	local _, character = Compat.MacroCounts()
	for i = maxAccount + 1, maxAccount + character do
		local ok, found, _, text = pcall(GetMacroInfo, i)
		if ok and type(found) == "string" and not ns.IsSecret(found) and Text(text) == body
			and not found:find("%S") then
			pcall(EditMacro, i, old, nil, body)
			break
		end
	end
	return false
end

-- Rewrites the text of the macro with this name. Returns true when the game took it.
function Compat.EditMacro(name, body)
	local index = Compat.FindMacro(name)
	if not index or type(EditMacro) ~= "function" then
		return false
	end
	pcall(EditMacro, index, nil, nil, body)
	return Compat.MacroBody(name) == body
end

-- Deletes the macro with this name. Returns true when it is gone.
function Compat.DeleteMacro(name)
	local index = Compat.FindMacro(name)
	if index and type(DeleteMacro) == "function" then
		pcall(DeleteMacro, index)
	end
	return Compat.FindMacro(name) == nil
end

-- What an action slot holds: "spell", spellID or "macro", macro name. Nil for anything else.
function Compat.SlotAction(slot)
	if type(GetActionInfo) ~= "function" then
		return nil
	end
	local ok, kind, id = pcall(GetActionInfo, slot)
	if not ok then
		return nil
	end
	kind = ns.String(kind)
	if kind == "spell" then
		id = ns.Number(id)
		if id and id > 0 then
			return "spell", id
		end
	elseif kind == "macro" then
		local name = ns.String(C_ActionBar.GetActionText(slot))
		if name then
			return "macro", name
		end
	end
	return nil
end

-- Puts whatever the cursor holds into the slot and drops what was there.
local function Place(slot)
	PlaceAction(slot)
	ClearCursor()
end

-- Puts the macro with this name into an action slot. Out of combat only.
function Compat.PutMacro(slot, name)
	local index = Compat.FindMacro(name)
	if not index then
		return false
	end
	ClearCursor()
	PickupMacro(index)
	local kind = GetCursorInfo()
	if kind ~= "macro" then
		ClearCursor()
		return false
	end
	Place(slot)
	return true
end

-- Puts a spell into an action slot. Out of combat only.
function Compat.PutSpell(slot, spellID)
	ClearCursor()
	C_Spell.PickupSpell(spellID)
	local kind = GetCursorInfo()
	if kind ~= "spell" then
		ClearCursor()
		return false
	end
	Place(slot)
	return true
end

-- What MacroStack needs to know about a spell (an ID or a name), or nil:
-- { id, name, rank, icon, kind = "harm" | "help" | "any" | "other" }.
function Compat.Spell(spell)
	local ok, info = pcall(C_Spell.GetSpellInfo, spell)
	if not ok or type(info) ~= "table" then
		return nil
	end
	local id, name = ns.Number(info.spellID), ns.String(info.name)
	if not id or not name or name == "" then
		return nil
	end
	local passive = ns.Known(C_Spell.IsSpellPassive(id))
	if passive == true then
		return nil
	end
	local help = ns.Known(C_Spell.IsSpellHelpful(id)) == true
	local harm = ns.Known(C_Spell.IsSpellHarmful(id)) == true
	local rank = ns.String(C_Spell.GetSpellSubtext(id))
	return {
		id = id,
		name = name,
		rank = rank ~= "" and rank or nil,
		icon = ns.Known(info.iconID) or QUESTION_MARK,
		kind = harm and help and "any" or harm and "harm" or help and "help" or "other",
	}
end

-- The name of who a list of conditions would pick right now, or nil when none fits.
-- Out of combat only: names can be hidden in a fight.
function Compat.Pick(clauses)
	if type(SecureCmdOptionParse) ~= "function" or ns.InCombat() then
		return nil
	end
	local ok, hit, unit = pcall(SecureCmdOptionParse, clauses .. " x")
	if not ok or hit == nil then
		return nil
	end
	unit = ns.String(unit)
	if not unit or unit == "" then
		unit = "target"
	end
	local name = ns.String(UnitName(unit))
	return name and name ~= "" and name or nil
end
