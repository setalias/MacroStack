std = "lua51"
max_line_length = 120
exclude_files = { "tools/**", ".luacheckrc", "Libs/LibStub/**", "Libs/ForeverKit/**" }

-- Globals the addon defines.
globals = {
	"MacroStackDB",
	"MacroStackCharDB",
	"SLASH_MACROSTACK1",
	"SLASH_MACROSTACK2",
	"SlashCmdList",
}

-- Game API the addon reads.
read_globals = {
	"LibStub",
	"GetMacroIndexByName",
	"GetMacroSpell",
	"C_ActionBar",
	"C_Item",
	"date",
	"C_Ping",
	"C_Texture",
	"C_Spell",
	"C_Timer",
	"ClearCursor",
	"Constants",
	"CreateFrame",
	"CreateMacro",
	"DEFAULT_CHAT_FRAME",
	"DeleteMacro",
	"EditMacro",
	"EnumerateFrames",
	"GameTooltip",
	"GetActionInfo",
	"GetBindingKey",
	"GetCursorPosition",
	"IsAltKeyDown",
	"IsControlKeyDown",
	"IsShiftKeyDown",
	"GetTime",
	"GetCursorInfo",
	"GetMacroInfo",
	"GetNumMacros",
	"PickupMacro",
	"PlaceAction",
	"RANGE_INDICATOR",
	"SecureCmdOptionParse",
	"UIErrorsFrame",
	"UIParent",
	"UnitName",
}

files["tests/**"] = { std = "+busted", globals = { "_G" }, read_globals = {} }
files["tests/**"].ignore = { "211", "212", "213" }
files["tests/run.lua"] = { max_line_length = false }
files["Locales/**"] = { max_line_length = false }
