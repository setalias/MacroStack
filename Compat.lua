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

-- The icon an action slot shows, or nil for an empty one.
function Compat.SlotIcon(slot)
	local ok, has = pcall(C_ActionBar.HasAction, slot)
	if not ok or ns.Known(has) ~= true then
		return nil
	end
	local got, icon = pcall(C_ActionBar.GetActionTexture, slot)
	return got and ns.Known(icon) or nil
end

-- The game's clock in seconds (0 where there is none).
function Compat.Now()
	return type(GetTime) == "function" and ns.Number(GetTime()) or 0
end

-- The key commands of the game's bars: { first slot, command }.
local COMMANDS = {
	{ 1, "ACTIONBUTTON" }, { 61, "MULTIACTIONBAR1BUTTON" }, { 49, "MULTIACTIONBAR2BUTTON" },
	{ 25, "MULTIACTIONBAR3BUTTON" }, { 37, "MULTIACTIONBAR4BUTTON" }, { 145, "MULTIACTIONBAR5BUTTON" },
	{ 157, "MULTIACTIONBAR6BUTTON" }, { 169, "MULTIACTIONBAR7BUTTON" },
}

local SHORT = { { "SHIFT%-", "S" }, { "CTRL%-", "C" }, { "ALT%-", "A" }, { "META%-", "M" }, { "MOUSEWHEELUP", "WU" },
	{ "MOUSEWHEELDOWN", "WD" }, { "BUTTON", "M" }, { "NUMPAD", "N" }, { "BACKSPACE", "Bs" }, { "SPACE", "Sp" } }

-- The key bound to a slot of the game's own bars, short enough for an icon's corner, or nil.
local function BoundKey(slot)
	for _, bar in ipairs(COMMANDS) do
		if slot >= bar[1] and slot < bar[1] + 12 and type(GetBindingKey) == "function" then
			local ok, key = pcall(GetBindingKey, bar[2] .. (slot - bar[1] + 1))
			key = ok and ns.Known(key)
			if type(key) == "string" and key ~= "" then
				for _, pair in ipairs(SHORT) do
					key = key:gsub(pair[1], pair[2])
				end
				return key
			end
		end
	end
	return nil
end

-- Your action buttons as the screen shows them, whichever addon draws the bars:
-- [slot] = { key = text or nil, x =, y = } with x and y only for a button that is on the screen.
-- Out of combat only.
function Compat.Buttons()
	local out = {}
	for slot = 1, Compat.SLOTS do
		out[slot] = { key = BoundKey(slot) }
	end
	local f = type(EnumerateFrames) == "function" and EnumerateFrames() or nil
	while f do
		-- A frame the game keeps from addons is skipped: even looking at its fields is an error.
		local open = not (f.IsForbidden and f:IsForbidden())
		local hot = open and rawget(f, "HotKey")
		if type(hot) == "table" and hot.GetText then
			local slot = ns.Number(rawget(f, "action"))
			if not slot and f.GetAttribute then
				local ok, value = pcall(f.GetAttribute, f, "action")
				slot = ok and ns.Known(value) and tonumber(value) or nil
			end
			local seen, visible = pcall(f.IsVisible, f)
			local b = slot and out[slot]
			if b and seen and ns.Known(visible) == true then
				local ok, text = pcall(hot.GetText, hot)
				text = ok and ns.Known(text)
				if type(text) == "string" and text ~= "" and text ~= RANGE_INDICATOR then
					b.key = text
				end
				local got, x, y = pcall(f.GetCenter, f)
				local scaled, scale = pcall(f.GetEffectiveScale, f)
				x, y, scale = ns.Number(x), ns.Number(y), ns.Number(scale)
				if got and scaled and x and y and scale then
					b.x, b.y = x * scale, y * scale
				end
			end
		end
		f = EnumerateFrames(f)
	end
	return out
end

-- The ID of the spell on the cursor (dragged from a bar or the spellbook), or nil.
function Compat.CursorSpell()
	if type(GetCursorInfo) ~= "function" then
		return nil
	end
	local kind, _, _, id = GetCursorInfo()
	if kind == "spell" then
		return ns.Number(id)
	end
	return nil
end

-- What the cursor holds, for a callout wheel: { kind = "spell" | "item" | "macro", name = ,
-- id = (spell or item ID), tex = its picture }, or nil for anything else.
function Compat.CursorThing()
	if type(GetCursorInfo) ~= "function" then
		return nil
	end
	local kind, a, _, spellID = GetCursorInfo()
	if kind == "spell" then
		local facts = Compat.Spell(ns.Number(spellID))
		return facts and { kind = "spell", name = facts.name, id = facts.id, tex = facts.icon }
	elseif kind == "item" then
		local id = ns.Number(a)
		local name = id and ns.String(C_Item.GetItemNameByID(id))
		return name and { kind = "item", name = name, id = id, tex = ns.Known(C_Item.GetItemIconByID(id)) }
	elseif kind == "macro" and type(GetMacroInfo) == "function" then
		local name, icon = GetMacroInfo(a)
		name = ns.String(name)
		return name and { kind = "macro", name = name, tex = ns.Known(icon) }
	end
	return nil
end

-- Empties the cursor.
function Compat.DropCursor()
	ClearCursor()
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

-- ----------------------------------------------------------------- groups and keys (callout wheels)

-- The name of a unit, or nil when there is none or the game hides it.
function Compat.Name(unit)
	local ok, name = pcall(UnitName, unit)
	name = ok and ns.String(name) or nil
	return name and name ~= "" and name or nil
end

-- The group the player is in: "instance" (a group the game put together), "raid", "party", or
-- nil when alone.
function Compat.Group()
	local inGroup, inRaid = _G.IsInGroup, _G.IsInRaid
	if type(inGroup) ~= "function" then
		return nil
	end
	local instance = _G.LE_PARTY_CATEGORY_INSTANCE
	if instance and ns.Known(inGroup(instance)) == true then
		return "instance"
	elseif type(inRaid) == "function" and ns.Known(inRaid()) == true then
		return "raid"
	elseif ns.Known(inGroup()) == true then
		return "party"
	end
	return nil
end

-- Whether a macro can ping: "ok", "off" (turned off in the game's settings) or "none" (this
-- client has no pings).
function Compat.Pings()
	-- restricted-ok: only looked at, never called (the game's own /ping calls it from the key)
	if type(C_Ping) ~= "table" or type(C_Ping.SendMacroPing) ~= "function" then
		return "none"
	end
	if type(C_Ping.IsPingSystemEnabled) == "function" and ns.Known(C_Ping.IsPingSystemEnabled()) == false then
		return "off"
	end
	return "ok"
end

-- Puts picture on texture: a file, a file ID, or "atlas:Name" for one of the game's atlases
-- (fallback is shown where the client lacks the atlas; with none the texture hides). A game icon
-- loses its built-in rim; whole keeps every pixel, for our own art.
function Compat.SetPicture(texture, picture, fallback, whole)
	local atlas = type(picture) == "string" and picture:match("^atlas:(.+)$")
	local trim = whole and 0 or 0.07
	if atlas and type(C_Texture) == "table" and type(C_Texture.GetAtlasInfo) == "function"
		and C_Texture.GetAtlasInfo(atlas) then
		texture:SetTexCoord(0, 1, 0, 1)
		texture:SetAtlas(atlas)
		texture:Show()
		return
	end
	if atlas then
		picture = fallback
	end
	texture:SetShown(picture ~= nil)
	texture:SetTexture(picture)
	texture:SetTexCoord(trim, 1 - trim, trim, 1 - trim)
end

-- Shows text in the middle of the player's own screen, the way a raid warning shows. Nobody
-- else sees it.
function Compat.ShowAlone(text)
	local frame, info = _G.RaidWarningFrame, _G.ChatTypeInfo and _G.ChatTypeInfo.RAID_WARNING
	if type(_G.RaidNotice_AddMessage) == "function" and frame and info then
		_G.RaidNotice_AddMessage(frame, text, info)
	else
		UIErrorsFrame:AddMessage(text, 1, 0.82, 0)
	end
end

-- Takes back every key given out in owner's name. Out of combat only.
function Compat.ClearKeys(owner)
	if type(_G.ClearOverrideBindings) == "function" then
		_G.ClearOverrideBindings(owner)
	end
end

-- Makes key click the button with this name, on the way down and up, in owner's name. The key's
-- own binding stays as it is underneath and comes back when the wheel lets go of the key. Out of
-- combat only.
function Compat.SetKey(owner, key, button)
	if type(_G.SetOverrideBindingClick) == "function" then
		_G.SetOverrideBindingClick(owner, false, key, button, "LeftButton")
	end
end

-- A key as the game shows it ("Shift-F"), or nil for none.
function Compat.KeyText(key)
	if type(key) ~= "string" or key == "" then
		return nil
	end
	if type(_G.GetBindingText) == "function" then
		return ns.String(_G.GetBindingText(key)) or key
	end
	return key
end

-- What the game's own Key Bindings have on this key: the action's own name ("MOVEANDSTEER"), or
-- nil for nothing.
function Compat.KeyAction(key)
	if type(_G.GetBindingAction) ~= "function" then
		return nil
	end
	local action = ns.String(_G.GetBindingAction(key))
	if not action or action == "" then
		return nil
	end
	return action
end

-- The same, as the game names it to the player.
function Compat.KeyUse(key)
	local action = Compat.KeyAction(key)
	return action and (ns.String(_G["BINDING_NAME_" .. action]) or action)
end

-- The key just pressed with the modifiers held now in front ("SHIFT-F").
function Compat.WithModifiers(key)
	local out = key
	if IsShiftKeyDown() then
		out = "SHIFT-" .. out
	end
	if IsControlKeyDown() then
		out = "CTRL-" .. out
	end
	if IsAltKeyDown() then
		out = "ALT-" .. out
	end
	return out
end
