-- MacroStack: shared namespace, saved settings, events and commands.
-- Nothing reads the game at file scope: setup waits for PLAYER_LOGIN.
--
-- The files:
--   Chains.lua    chains (target orders) and the macro text they make; reads hand-written macros
--   Compat.lua    every call into the game's macros, action slots and spells
--   Stack.lua     the spells on the bars, Apply, Undo, adopting hand-written macros
--   Wheel.lua     callout wheels: what a callout says and which one a flick picks
--   WheelFrames.lua  the wheel's key, its secure button and the ring on screen
--   Callouts.lua  the Callouts settings page
--   Settings.lua  the settings window, the minimap button

local ADDON, ns = ...
local Kit = LibStub("ForeverKit-1")

ns.ADDON = ADDON
ns.TITLE = "MacroStack"
-- Translations: L[english] gives the client's language (Locales/*.lua fill it), or the English.
ns.L, ns.AddLocale = Kit.NewLocale()
local L = ns.L
ns.DB_VERSION = 1

ns.IsSecret = Kit.IsSecret
ns.Known = Kit.Known
ns.Number = Kit.Number
ns.String = Kit.String
ns.InCombat = Kit.InCombat

-- Where the addon's textures live.
ns.MEDIA = "Interface\\AddOns\\MacroStack\\media\\"
-- The addon's painted icon where the kit has one, else one of the game's notes.
ns.ICON = (Kit.BadgeIcon and Kit.BadgeIcon("MacroStack")) or "Interface\\Icons\\INV_Misc_Note_01"

-- -------------------------------------------------------------------- chat

local PREFIX = "|cffffd100MacroStack:|r "

-- A chat line with the MacroStack prefix. Only typed commands answer in chat.
function ns.Print(message)
	DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. message)
end

-- An error, kept for /ms help (no chat line on its own).
function ns.Fault(text)
	ns.lastError = tostring(text)
end

-- -------------------------------------------------------------------- saved settings

-- Every account-wide setting and its default. Chains are shared by all characters.
local DEFAULTS = {
	chains = ns.Chains.Defaults(),
	harmChain = "enemy", -- the chain new harmful spells start on
	helpChain = "friend", -- and new helpful ones
	selfMod = "none", -- "alt", "shift" or "ctrl": hold it to cast friend chains on yourself
	attack = false, -- new harmful spells also start your attack
	seen = false, -- the window opened by itself once (the first time MacroStack ran on this account)
	labels = "none", -- what a new macro's button says: "none" (nothing) or "spell" (the spell's name)
	view = "list", -- the Bars page: "list" or "bars"
	autoConvert = false, -- spells put on the bars later get their macro on their own
	minimapHide = false,
	wheelScale = 1, -- callout wheels: how large the ring is drawn
	wheelNames = true, -- each callout's name under its picture
	wheelDead = 28, -- and how far the mouse has to move before a callout is picked
}
ns.DEFAULTS = DEFAULTS

-- Per character (bars and character macros are the character's own):
--   spells[spell as listed] = { chain = key or "none", stop = bool, attack = bool,
--                               pair = spell as listed, noTip = bool, bareTip = bool,
--                               label = text on the button ("" for none; nil: the setting),
--                               steps = { unit, ... } the spell's own target order (nil: the chain's),
--                               skip = { [unit] = true } chain steps this spell leaves out,
--                               add = { [unit] = true } steps it adds, dead = bool (the dead
--                               count too), anyone = bool (friend or enemy is not asked) }
--     (as listed: the name, with "(Rank 3)" behind it for an older rank kept on the bar)
--   made[macro name] = { spell = as listed, id = spellID, kind = , body = text last written, label = text ("" none),
--                        slots = { [slot] = spellID that was there }, adopted = bool }
--   applied = true once Apply ran (auto convert waits for that)

-- A deep copy of a default value.
local function Copy(value)
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for k, v in pairs(value) do
		out[k] = Copy(v)
	end
	return out
end

-- Fills in what a saved table is missing, and drops values of the wrong type.
local function Fill(db, defaults)
	for key, value in pairs(defaults) do
		if db[key] == nil or type(db[key]) ~= type(value) then
			db[key] = Copy(value)
		end
	end
end

-- Drops chains that are not a kind plus a list of steps, so a damaged save cannot break a macro.
local function CleanChains(chains)
	for key, chain in pairs(chains) do
		if type(key) ~= "string" or type(chain) ~= "table" or type(chain.steps) ~= "table"
			or (chain.kind ~= "harm" and chain.kind ~= "help" and chain.kind ~= "any") then
			chains[key] = nil
		end
	end
end

-- Loads both saved tables. A table from an unknown format is set aside under `previous`.
function ns.InitDB()
	local db = type(MacroStackDB) == "table" and MacroStackDB or {}
	if db.version ~= nil and db.version ~= ns.DB_VERSION then
		db = { previous = db }
	end
	db.version = ns.DB_VERSION
	Fill(db, DEFAULTS)
	CleanChains(db.chains)
	-- The two starting chains that were taken out go, unless the player changed or named them.
	if db.starters ~= 2 then
		for key, old in pairs(ns.Chains.RETIRED) do
			local chain = db.chains[key]
			if chain and chain.name == nil and chain.kind == old.kind
				and table.concat(chain.steps, ",") == table.concat(old.steps, ",") then
				db.chains[key] = nil
			end
		end
		db.starters = 2
	end
	MacroStackDB = db
	ns.db = db
	local char = type(MacroStackCharDB) == "table" and MacroStackCharDB or {}
	if type(char.spells) ~= "table" then
		char.spells = {}
	end
	if type(char.made) ~= "table" then
		char.made = {}
	end
	MacroStackCharDB = char
	ns.char = char
	return db
end

-- -------------------------------------------------------------------- events

-- Game events. Several modules may listen to one; each handler runs under pcall.
ns.On = Kit.NewEvents(function(text)
	ns.Fault(text)
end)

-- -------------------------------------------------------------------- commands

-- Every command, one line each, in the client's language.
function ns.Help()
	return {
		L["/ms - open or close MacroStack"],
		L["/ms apply - make a macro for every spell on your bars"],
		L["/ms undo - remove MacroStack's macros and put every spell back"],
	}
end

-- What Apply or Undo did, as one chat line.
function ns.Report(result, reason)
	if not result then
		if reason == "combat" then
			return L["In a fight. MacroStack does it the moment the fight ends."]
		end
		return L["Nothing to do."]
	end
	local parts = {}
	if result.made > 0 then
		parts[#parts + 1] = L["%d made"]:format(result.made)
	end
	if result.changed > 0 then
		parts[#parts + 1] = L["%d updated"]:format(result.changed)
	end
	if result.restored > 0 then
		parts[#parts + 1] = L["%d removed"]:format(result.restored)
	end
	if result.full > 0 then
		parts[#parts + 1] = L["%d not changed: no free macro slots"]:format(result.full)
	end
	if result.long > 0 then
		parts[#parts + 1] = L["%d not changed: macro too long"]:format(result.long)
	end
	if #parts == 0 then
		return L["Nothing to do."]
	end
	return table.concat(parts, ", ") .. "."
end

local COMMANDS = {
	[""] = function()
		ns.Settings.Toggle()
	end,
	wheelkey = function() -- shows the card about the middle mouse button again, for a look at it
		ns.db.wheelAsk = ns.db.wheelAsk or "BUTTON3"
		ns.Callouts.AskKey()
	end,
	apply = function()
		ns.Print(ns.Report(ns.Stack.Apply()))
	end,
	undo = function()
		ns.Print(ns.Report(ns.Stack.Undo()))
	end,
	help = function()
		for _, line in ipairs(ns.Help()) do
			ns.Print(line)
		end
		if ns.lastError then
			ns.Print("|cff999999" .. ns.lastError .. "|r")
		end
	end,
}
COMMANDS.options = COMMANDS[""]
COMMANDS.settings = COMMANDS[""]
COMMANDS.config = COMMANDS[""]
ns.COMMANDS = COMMANDS

SLASH_MACROSTACK1 = "/macrostack"
SLASH_MACROSTACK2 = "/ms"
SlashCmdList.MACROSTACK = function(text)
	local word = (type(text) == "string" and text or ""):lower():match("^%s*(%S*)")
	local run = COMMANDS[word] or COMMANDS.help
	local ok, err = pcall(run)
	if not ok then
		ns.Fault("command: " .. tostring(err))
	end
end

-- -------------------------------------------------------------------- login

ns.On("PLAYER_LOGIN", function()
	if Kit.IsBlocked() then
		return
	end
	ns.InitDB()
	for _, module in ipairs({ ns.Stack, ns.Wheel, ns.Settings }) do
		local ok, err = pcall(module.Setup)
		if not ok then
			ns.Fault("setup: " .. tostring(err))
		end
	end
	ns.FirstOpen()
end)

-- The first time MacroStack runs on an account its window opens by itself, once, so a new
-- player sees it is there. In a fight it waits for the end of it.
function ns.FirstOpen()
	if ns.db.seen then
		return
	end
	C_Timer.After(3, function()
		if ns.db.seen then
			return
		end
		if ns.InCombat() then
			ns.openAfterFight = true
			return
		end
		ns.db.seen = true
		if not ns.Settings.IsShown() then
			ns.Settings.Toggle()
		end
	end)
end

ns.On("PLAYER_REGEN_ENABLED", function()
	if ns.openAfterFight then
		ns.openAfterFight = nil
		ns.FirstOpen()
	end
end)
