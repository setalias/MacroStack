-- MacroStack test suite. Run from the repository root:  lua5.1 tests/run.lua
-- Exits non-zero when any test fails.

package.path = "./tests/?.lua;" .. package.path
local Mock = require("mock")

local passed, failed = 0, 0

local function test(name, fn)
	local ok, err = pcall(fn)
	if ok then
		passed = passed + 1
	else
		failed = failed + 1
		print("FAIL " .. name .. "\n     " .. tostring(err))
	end
end

local function eq(actual, expected, what)
	if actual ~= expected then
		error(("%s: expected %s, got %s"):format(what or "value", tostring(expected), tostring(actual)), 2)
	end
end

-- The character macro with this name in the mock, or nil.
local function Macro(state, name)
	for _, m in ipairs(state.macros) do
		if m.name == name then
			return m
		end
	end
end

-- Logs in with macros named after their spell, which most tests look macros up by.
local function Login(state)
	local ns = Mock.Login(state)
	ns.db.labels = "spell"
	return ns
end

local EARTH = "#showtooltip Earth Shock\n/cast [@mouseover,harm,nodead][harm,nodead][@targettarget,harm,nodead] Earth Shock"

-- ---------------------------------------------------------------- chains

test("Build: the enemy chain writes the three-step macro", function()
	local ns = Login(Mock.DefaultState())
	local chains = ns.Chains.Defaults()
	local body, length = ns.Chains.Build({ spell = "Earth Shock", chain = chains.enemy })
	eq(body, EARTH)
	eq(length, #EARTH)
end)

test("Build: friend chain, rank, stop, attack, self key", function()
	local ns = Login(Mock.DefaultState())
	local chains = ns.Chains.Defaults()
	eq(ns.Chains.Build({ spell = "Healing Wave", rank = "Rank 1", chain = chains.friend, selfMod = "alt" }),
		"#showtooltip Healing Wave\n/cast [mod:alt,@player][@mouseover,help,nodead][help,nodead][@targettarget,help,nodead]"
			.. "[@player] Healing Wave(Rank 1)")
	eq(ns.Chains.Build({ spell = "Earth Shock", chain = chains.enemy, stop = true, attack = true, selfMod = "alt" }),
		"#showtooltip Earth Shock\n/stopcasting\n/startattack [harm,nodead]\n"
			.. "/cast [@mouseover,harm,nodead][harm,nodead][@targettarget,harm,nodead] Earth Shock")
	eq(ns.Chains.Build({ spell = "Purge", chain = chains.hover, noTip = true }),
		"/cast [@mouseover,exists,nodead][] Purge")
	eq(ns.Chains.Clause("harm", "player"), nil, "no self on an enemy chain")
end)

test("Build: a friend and an enemy spell on one button", function()
	local ns = Login(Mock.DefaultState())
	local chains = ns.Chains.Defaults()
	local want = "#showtooltip\n/cast [@mouseover,help,nodead][help,nodead][@targettarget,help,nodead] Cure Poison; "
		.. "[@mouseover,harm,nodead][harm,nodead][@targettarget,harm,nodead] Purge; [@player] Cure Poison"
	eq(ns.Chains.Build({ spell = "Purge", chain = chains.enemy,
		pair = { spell = "Cure Poison", chain = chains.friend } }), want, "from the enemy spell")
	eq(ns.Chains.Build({ spell = "Cure Poison", chain = chains.friend,
		pair = { spell = "Purge", chain = chains.enemy } }), want, "from the friendly spell")
end)

test("Parse: reads a hand-written macro back", function()
	local ns = Login(Mock.DefaultState())
	local p = ns.Chains.Parse("#showtooltip\n/cast [@mouseover,harm,nodead][harm,nodead][@targettarget,harm,nodead] Earth Shock")
	eq(p.spell, "Earth Shock")
	eq(p.kind, "harm")
	eq(table.concat(p.steps, ","), "mouseover,target,targettarget")
	eq(p.noTip, nil)
	p = ns.Chains.Parse("/stopcasting\n/cast [target=mouseover, help, nodead] [@player] Healing Wave(Rank 2)")
	eq(p.spell, "Healing Wave")
	eq(p.rank, "Rank 2")
	eq(p.kind, "help")
	eq(table.concat(p.steps, ","), "mouseover,player")
	eq(p.stop, true)
	eq(p.noTip, true)
	eq(ns.Chains.Parse("/cast Earth Shock"), nil, "no conditions")
	eq(ns.Chains.Parse("/cast [mod:shift] A; B"), nil, "two spells")
	eq(ns.Chains.Parse("/cast [@mouseover,harm][combat] Earth Shock"), nil, "a condition a chain cannot say")
	eq(ns.Chains.Parse("/cast [@mouseover,harm][@mouseover,help] X"), nil, "mixed kinds")
	eq(ns.Chains.Parse("/say hi\n/cast [harm] X"), nil, "other lines")
	eq(ns.Chains.Parse("/cast [@player,harm] X"), nil, "harm on yourself")
end)

test("Cut keeps letters whole", function()
	local ns = Login(Mock.DefaultState())
	eq(ns.Chains.Cut("Lightning Bolt", 16), "Lightning Bolt")
	eq(ns.Chains.Cut("Greater Healing Wave", 16), "Greater Healing")
	eq(ns.Chains.Cut("Schattenblitzüüü", 14), "Schattenblitz")
	eq(ns.Chains.Cut("Schattenblitzüüü", 15), "Schattenblitzü")
end)

-- ---------------------------------------------------------------- apply and undo

test("Apply: spells become macros in the same slots", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	local result = ns.Stack.Apply()
	eq(result.made, 3, "Earth Shock, Lightning Bolt, Healing Wave")
	eq(Macro(state, "Earth Shock").body, EARTH)
	eq(state.slots[1][1], "macro")
	eq(state.slots[1][2], "Earth Shock")
	eq(state.slots[13][2], "Earth Shock", "both slots of the spell")
	eq(state.slots[3][2], "Healing Wave")
	eq(state.slots[4][1], "spell", "a spell with no target is left alone")
	eq(state.cursor, nil, "nothing left on the cursor")
	eq(ns.Stack.Apply().made, 0, "a second Apply makes nothing new")
	eq(#state.macros, 3)
end)

test("Undo: every spell back, every macro gone", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	ns.Stack.Apply()
	local result = ns.Stack.Undo()
	eq(result.restored, 3)
	eq(#state.macros, 0)
	eq(state.slots[1][1], "spell")
	eq(state.slots[1][2], 8046)
	eq(state.slots[13][2], 8046)
	eq(state.slots[3][2], 331)
	eq(next(ns.char.made), nil)
end)

test("Apply never touches the player's own macros", function()
	local state = Mock.DefaultState()
	state.macros[1] = { name = "Earth Shock", body = "/cast Earth Shock\n/say mine" }
	local ns = Login(state)
	ns.Stack.Apply()
	eq(state.macros[1].body, "/cast Earth Shock\n/say mine")
	eq(Macro(state, "Earth Shock 2").body, EARTH, "ours got another name")
	ns.Stack.Undo()
	eq(#state.macros, 1)
	eq(state.macros[1].name, "Earth Shock")
end)

test("a macro changed by hand is left as it is, on relink and on undo", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	ns.Stack.Apply()
	Macro(state, "Earth Shock").body = "/cast Earth Shock\n/say edited"
	ns.db.chains.enemy.steps = { "mouseover", "target" }
	ns.Stack.Relink()
	eq(Macro(state, "Earth Shock").body, "/cast Earth Shock\n/say edited")
	eq(Macro(state, "Lightning Bolt").body, "#showtooltip Lightning Bolt\n/cast [@mouseover,harm,nodead][harm,nodead] Lightning Bolt",
		"the others follow the chain")
	ns.Stack.Undo()
	eq(Macro(state, "Earth Shock") ~= nil, true, "the edited macro stays")
	eq(state.slots[1][1], "macro", "and stays on the bar")
	eq(Macro(state, "Lightning Bolt"), nil)
end)

test("linked: changing a pick rewrites the macro, leave alone puts the spell back", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	ns.Stack.Apply()
	ns.Stack.SetPick("Earth Shock", "stop", true)
	ns.Stack.Relink()
	eq(Macro(state, "Earth Shock").body, "#showtooltip Earth Shock\n/stopcasting\n"
		.. "/cast [@mouseover,harm,nodead][harm,nodead][@targettarget,harm,nodead] Earth Shock")
	ns.Stack.SetPick("Earth Shock", "chain", "none")
	local result = ns.Stack.Relink()
	eq(result.restored, 1)
	eq(Macro(state, "Earth Shock"), nil)
	eq(state.slots[1][2], 8046)
	eq(Macro(state, "Lightning Bolt") ~= nil, true)
end)

test("nothing changes in a fight; it runs when the fight ends", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	state.combat = true
	local result, why = ns.Stack.Apply()
	eq(result, nil)
	eq(why, "combat")
	eq(#state.macros, 0)
	state.combat = false
	Mock.Fire("PLAYER_REGEN_ENABLED")
	eq(#state.macros, 3)
	state.combat = true
	ns.Stack.Undo()
	eq(#state.macros, 3)
	state.combat = false
	Mock.Fire("PLAYER_REGEN_ENABLED")
	eq(#state.macros, 0)
end)

test("no free macro slots: the rest stay plain spells", function()
	local state = Mock.DefaultState()
	state.maxMacros = 2
	local ns = Login(state)
	local result = ns.Stack.Apply()
	eq(result.made, 2)
	eq(result.full, 1)
	eq(#state.macros, 2)
end)

test("an older rank on the bar keeps its rank", function()
	local state = Mock.DefaultState()
	state.known[8042] = true
	state.slots[5] = { "spell", 8042 }
	local ns = Login(state)
	ns.Stack.Apply()
	eq(Macro(state, "Earth Shock R1").body,
		"#showtooltip Earth Shock\n/cast [@mouseover,harm,nodead][harm,nodead][@targettarget,harm,nodead] Earth Shock(Rank 1)")
	eq(state.slots[5][2], "Earth Shock R1")
	eq(state.slots[1][2], "Earth Shock")
	ns.Stack.Undo()
	eq(state.slots[5][2], 8042)
end)

test("pair: Purge and Cure Poison share a button", function()
	local state = Mock.DefaultState()
	state.slots[6] = { "spell", 370 }
	state.slots[7] = { "spell", 526 }
	local ns = Login(state)
	ns.Stack.SetPick("Purge", "pair", "Cure Poison")
	ns.Stack.Apply()
	eq(Macro(state, "Purge").body,
		"#showtooltip\n/cast [@mouseover,help,nodead][help,nodead][@targettarget,help,nodead] Cure Poison; "
			.. "[@mouseover,harm,nodead][harm,nodead][@targettarget,harm,nodead] Purge; [@player] Cure Poison")
end)

test("a macro over 255 letters is not made", function()
	local state = Mock.DefaultState()
	state.slots[6] = { "spell", 370 }
	state.slots[7] = { "spell", 526 }
	local ns = Login(state)
	ns.db.chains.friend.steps = { "mouseover", "focus", "target", "targettarget", "player" }
	ns.db.chains.enemy.steps = { "mouseover", "focus", "focustarget", "target", "targettarget" }
	ns.Stack.SetPick("Purge", "pair", "Cure Poison")
	local result = ns.Stack.Apply()
	eq(result.long, 1)
	eq(Macro(state, "Purge"), nil)
	eq(state.slots[6][1], "spell")
end)

test("one spell at a time: its own Apply and Undo", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	local result = ns.Stack.ApplyOne("Earth Shock")
	eq(result.made, 1)
	eq(#state.macros, 1)
	eq(state.slots[1][2], "Earth Shock")
	eq(state.slots[2][1], "spell", "the others stay plain spells")
	eq(ns.char.applied, nil, "auto convert still waits for Apply all")
	ns.Settings.Window():Open("bars")
	local row = ns.Bars.harmRows[1]
	eq(row.act.label:GetText(), "Remove macro")
	eq(ns.Bars.harmRows[2].act.label:GetText(), "Make macro")
	result = ns.Stack.UndoOne("Earth Shock")
	eq(result.restored, 1)
	eq(#state.macros, 0)
	eq(state.slots[1][2], 8046)
	state.combat = true
	eq(ns.Stack.ApplyOne("Earth Shock"), nil)
	eq(ns.Stack.pending, nil, "a single spell is not queued")
end)

-- ---------------------------------------------------------------- adopt

test("Adopt: a hand-written macro joins its chain and follows it", function()
	local state = Mock.DefaultState()
	state.slots[1] = { "macro", "ES" }
	state.slots[13] = nil
	state.macros[1] = { name = "ES", body = "#showtooltip\n/cast [@mouseover,harm,nodead][harm,nodead][@targettarget,harm,nodead] Earth Shock" }
	state.macros[2] = { name = "Chat", body = "/say hello" }
	local ns = Login(state)
	local list = ns.Stack.Adoptable()
	eq(#list, 1)
	eq(list[1].name, "ES")
	eq(list[1].chain, "enemy")
	ns.Stack.Adopt(list[1])
	eq(#ns.Stack.Adoptable(), 0)
	ns.db.chains.enemy.steps = { "mouseover", "target" }
	ns.Stack.Relink()
	eq(Macro(state, "ES").body, "#showtooltip\n/cast [@mouseover,harm,nodead][harm,nodead] Earth Shock")
	ns.Stack.Undo()
	eq(Macro(state, "ES") ~= nil, true, "an adopted macro is never deleted")
	eq(state.slots[1][2], "ES")
end)

test("Adopt: a target order no chain has makes a new chain", function()
	local state = Mock.DefaultState()
	state.macros[1] = { name = "HW", body = "/cast [@focus,help,nodead][@mouseover,help,nodead][@player] Healing Wave" }
	local ns = Login(state)
	local list = ns.Stack.Adoptable()
	eq(#list, 1)
	eq(list[1].chain, nil)
	local key = ns.Stack.Adopt(list[1])
	eq(ns.db.chains[key].kind, "help")
	eq(table.concat(ns.db.chains[key].steps, ","), "focus,mouseover,player")
	eq(Macro(state, "HW").body, "/cast [@focus,help,nodead][@mouseover,help,nodead][@player] Healing Wave",
		"no #showtooltip added to a macro that had none")
end)

-- ---------------------------------------------------------------- auto convert

test("auto convert: a spell put on the bars later gets its macro", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	ns.db.autoConvert = true
	state.slots[6] = { "spell", 370 }
	Mock.Fire("ACTIONBAR_SLOT_CHANGED", 6)
	Mock.RunTimers()
	eq(#state.macros, 0, "not before the first Apply")
	ns.Stack.Apply()
	state.slots[8] = { "spell", 526 }
	Mock.Fire("ACTIONBAR_SLOT_CHANGED", 8)
	Mock.RunTimers()
	eq(state.slots[8][1], "macro")
	eq(state.slots[8][2], "Cure Poison")
end)

-- ---------------------------------------------------------------- window and commands

test("chains page: new chain, steps, delete", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	local win = ns.Settings.Window()
	win:Open("chains")
	ns.Stack.Apply()
	local key = ns.Settings.NewChain()
	eq(ns.db.chains[key].kind, "harm")
	eq(ns.Settings.chainSteps:Toggle("targettarget"), true)
	eq(table.concat(ns.db.chains[key].steps, ","), "mouseover,target")
	ns.Stack.SetPick("Earth Shock", "chain", key)
	ns.Stack.Relink()
	eq(Macro(state, "Earth Shock").body, "#showtooltip Earth Shock\n/cast [@mouseover,harm,nodead][harm,nodead] Earth Shock")
	ns.Settings.DeleteChain()
	eq(ns.db.chains[key], nil)
	eq(Macro(state, "Earth Shock"), nil, "its spell is a plain spell again")
	eq(state.slots[1][2], 8046)
	eq(ns.lastError, nil, "no error")
end)

test("slash commands", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	_G.SlashCmdList.MACROSTACK("apply")
	eq(#state.macros, 3)
	eq(Mock.chat[#Mock.chat]:find("3 made", 1, true) ~= nil, true)
	_G.SlashCmdList.MACROSTACK("undo")
	eq(#state.macros, 0)
	_G.SlashCmdList.MACROSTACK("")
	eq(ns.Settings.IsShown(), true)
	_G.SlashCmdList.MACROSTACK("help")
	eq(ns.lastError, nil, "no error")
end)

test("saved settings: a damaged chain is dropped, defaults filled", function()
	local state = Mock.DefaultState()
	state.savedDB = { version = 1, chains = { enemy = { kind = "harm", steps = { "target" } }, bad = "x" } }
	local ns = Login(state)
	eq(ns.db.chains.bad, nil)
	eq(#ns.db.chains.enemy.steps, 1, "the player's own chain is kept")
	eq(ns.db.harmChain, "enemy")
end)

-- ---------------------------------------------------------------- labels and tooltips

-- The character macro with this text in the mock, or nil.
local function ByBody(state, body)
	for _, m in ipairs(state.macros) do
		if m.body == body then
			return m
		end
	end
end

test("labels: a new button says nothing, and names its spell for the tooltip", function()
	local state = Mock.DefaultState()
	local ns = Mock.Login(state)
	eq(ns.Stack.Apply().made, 3)
	local m = ByBody(state, EARTH)
	eq(m.name:find("%S"), nil, "a name of spaces")
	eq(state.slots[1][2], m.name)
	eq(state.slots[13][2], m.name)
	local seen = {}
	for _, macro in ipairs(state.macros) do
		eq(seen[macro.name], nil, "every macro its own name")
		seen[macro.name] = true
	end
	eq(ns.Stack.Undo().restored, 3)
	eq(#state.macros, 0)
end)

test("labels: your own text renames the macro, its buttons follow", function()
	local state = Mock.DefaultState()
	local ns = Mock.Login(state)
	ns.Stack.Apply()
	ns.Settings.SetLabel("Earth Shock", "  ES  ")
	eq(Macro(state, "ES").body, EARTH)
	eq(state.slots[1][2], "ES")
	eq(ns.char.made.ES.spell, "Earth Shock")
	eq(#state.macros, 3)
	ns.Settings.SetLabel("Earth Shock", "A very long label for it")
	eq(ByBody(state, EARTH).name, "A very long labe")
	ns.Settings.SetLabel("Earth Shock", "")
	eq(ByBody(state, EARTH).name:find("%S"), nil, "back to nothing")
	-- A label set before Apply is used when the macro is made.
	ns.Stack.Undo()
	ns.Settings.SetLabel("Earth Shock", "Zap")
	ns.Stack.Apply()
	eq(Macro(state, "Zap").body, EARTH)
	eq(state.slots[1][2], "Zap")
end)

test("labels: a client that drops empty names gets the spell's name", function()
	local state = Mock.DefaultState()
	state.trimNames = true
	local ns = Mock.Login(state)
	eq(ns.Stack.Apply().made, 3)
	eq(#state.macros, 3, "no stray macros")
	eq(Macro(state, "Earth Shock").body, EARTH)
	eq(state.slots[1][2], "Earth Shock")
	ns.Settings.SetLabel("Earth Shock", "ES")
	eq(Macro(state, "ES").body, EARTH)
	ns.Settings.SetLabel("Earth Shock", "")
	eq(Macro(state, "ES").body, EARTH, "the name it had stays")
	eq(state.slots[1][2], "ES")
end)

test("labels: macros from before labels are renamed once", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	ns.Stack.Apply()
	for _, rec in pairs(ns.char.made) do
		rec.label = nil
		rec.body = rec.body:gsub("#showtooltip [^\n]+", "#showtooltip")
	end
	for _, m in ipairs(state.macros) do
		m.body = m.body:gsub("#showtooltip [^\n]+", "#showtooltip")
	end
	ns.db.labels = "none"
	ns.Stack.Relink()
	local m = ByBody(state, EARTH)
	eq(m ~= nil, true, "the tooltip line names the spell now")
	eq(m.name:find("%S"), nil)
	eq(state.slots[1][2], m.name)
end)

-- ---------------------------------------------------------------- per-spell checkboxes

test("checkboxes: a spell can drop and add targets and conditions", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	local Stack = ns.Stack
	eq(Stack.Body("Earth Shock", "harm"), EARTH)
	Stack.SetPick("Earth Shock", "skip", { targettarget = true })
	eq(Stack.Body("Earth Shock", "harm"),
		"#showtooltip Earth Shock\n/cast [@mouseover,harm,nodead][harm,nodead] Earth Shock")
	Stack.SetPick("Earth Shock", "add", { focus = true })
	eq(Stack.Body("Earth Shock", "harm"),
		"#showtooltip Earth Shock\n/cast [@mouseover,harm,nodead][harm,nodead][@focus,harm,nodead] Earth Shock")
	Stack.SetPick("Earth Shock", "dead", true)
	eq(Stack.Body("Earth Shock", "harm"),
		"#showtooltip Earth Shock\n/cast [@mouseover,harm][harm][@focus,harm] Earth Shock")
	Stack.SetPick("Earth Shock", "anyone", true)
	eq(Stack.Body("Earth Shock", "harm"),
		"#showtooltip Earth Shock\n/cast [@mouseover,exists][exists][@focus,exists] Earth Shock")
	-- An added target goes ahead of yourself.
	Stack.SetPick("Healing Wave", "add", { focus = true })
	eq(Stack.Body("Healing Wave", "help"), "#showtooltip Healing Wave\n/cast [@mouseover,help,nodead]"
		.. "[help,nodead][@targettarget,help,nodead][@focus,help,nodead][@player] Healing Wave")
	-- Everything taken out: the spell is left alone.
	Stack.SetPick("Lightning Bolt", "skip", { mouseover = true, target = true, targettarget = true })
	eq(Stack.Body("Lightning Bolt", "harm"), nil)
end)

test("Parse: a macro that casts on the dead too is read back", function()
	local ns = Login(Mock.DefaultState())
	local p = ns.Chains.Parse("#showtooltip Rebirth\n/cast [@mouseover,help][help] Rebirth")
	eq(p.dead, true)
	eq(p.bareTip, nil)
	eq(ns.Chains.Parse("/cast [@mouseover,help,nodead][help] X"), nil, "half of them skip the dead")
end)

test("a macro whose record was lost is taken back, and Undo works on it", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	ns.Stack.Apply()
	ns.char.made["Earth Shock"] = nil
	local found
	for _, e in ipairs(ns.Stack.Scan()) do
		if e.name == "Earth Shock" then
			found = e
		end
	end
	eq(found and found.made, "Earth Shock", "back in the list")
	eq(ns.Stack.UndoOne("Earth Shock").restored, 1)
	eq(state.slots[1][1], "spell")
	eq(Macro(state, "Earth Shock"), nil)
	-- A macro the player wrote that is not what MacroStack would write is never taken.
	state.macros[#state.macros + 1] = { name = "Mine", body = "/cast [@focus,harm,nodead] Earth Shock" }
	state.slots[20] = { "macro", "Mine" }
	ns.Stack.Scan()
	eq(ns.char.made.Mine, nil)
end)

test("Undo on one spell in a fight waits for the end of it", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	ns.Stack.Apply()
	state.combat = true
	local result, why = ns.Stack.UndoOne("Earth Shock")
	eq(result, nil)
	eq(why, "combat")
	eq(ns.char.made["Earth Shock"] ~= nil, true, "still known")
	eq(state.slots[1][1], "macro")
	state.combat = false
	Mock.Fire("PLAYER_REGEN_ENABLED")
	eq(state.slots[1][1], "spell")
	eq(Macro(state, "Earth Shock"), nil)
end)

-- ---------------------------------------------------------------- the Bars page

-- Opens the window on the Bars page.
local function OpenBars(ns)
	ns.Settings.Window():Open("bars")
	return ns.Bars
end

test("the window opens every page; a row says what its spell does", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	local win = ns.Settings.Window()
	for _, key in ipairs({ "bars", "chains", "macros", "options", "help" }) do
		win:Open(key)
	end
	eq(ns.lastError, nil, "no error")
	local Bars = OpenBars(ns)
	local row = Bars.harmRows[1]
	eq(row.data.name, "Earth Shock")
	eq(row.summary:GetText(), "Mouseover, Target, Target of target")
	eq(row.act.label:GetText(), "Make macro")
	eq(row.mark:IsShown(), false)
	ns.Stack.Apply()
	ns.Settings.Refresh()
	eq(row.mark:IsShown(), true, "the gold mark of a macro")
	eq(row.note:GetText(), "macro")
	eq(ns.lastError, nil, "no error")
end)

test("card: a click on a row opens it, its list reorders and drops targets", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	local Bars = OpenBars(ns)
	local row = Bars.harmRows[1]
	row:GetScript("OnMouseUp")(row, "LeftButton")
	eq(Bars.selected, "Earth Shock")
	local card = Bars.card
	eq(card:IsShown(), true)
	eq(card.data.name, "Earth Shock")
	eq(card.chain.label:GetText(), "Target order: Offensive")
	eq(card.macro:GetText(), EARTH)
	-- The list: the three in use, then the rest; no yourself on an enemy spell.
	local names = {}
	for i, r in ipairs(card.steps.rows) do
		if r:IsShown() then
			names[i] = r.unit
		end
	end
	eq(table.concat(names, ","), "mouseover,target,targettarget,focus,focustarget,pet,plain")
	eq(card.steps.rows[1].up:IsShown(), false, "the first cannot go up")
	eq(card.steps.rows[1].down:IsShown(), true)
	eq(card.steps.rows[4].down:IsShown(), false, "one not in use does not move")
	-- Before Apply: target's target first, mouseover out.
	card.steps:Move("targettarget", -1)
	card.steps:Move("targettarget", -1)
	card.steps:Toggle("mouseover")
	eq(table.concat(ns.char.spells["Earth Shock"].steps, ","), "targettarget,target")
	eq(card.chain.label:GetText(), "Target order: Offensive (custom)")
	card.act:GetScript("OnClick")(card.act)
	eq(Macro(state, "Earth Shock").body,
		"#showtooltip Earth Shock\n/cast [@targettarget,harm,nodead][harm,nodead] Earth Shock")
	eq(card.act.label:GetText(), "Remove macro")
	-- After: the macro follows each change. "Whatever the game picks" stays last.
	card.steps:Toggle("plain")
	card.steps:Toggle("focus")
	eq(Macro(state, "Earth Shock").body,
		"#showtooltip Earth Shock\n/cast [@targettarget,harm,nodead][harm,nodead][@focus,harm,nodead][] Earth Shock")
	eq(card.steps:Move("plain", -1), false, "it cannot move up")
	-- The checks.
	card.flags.alive.check:GetScript("OnClick")(card.flags.alive.check)
	card.flags.stop.check:GetScript("OnClick")(card.flags.stop.check)
	eq(Macro(state, "Earth Shock").body,
		"#showtooltip Earth Shock\n/stopcasting\n/cast [@targettarget,harm][harm][@focus,harm][] Earth Shock")
	-- Back to the chain's order.
	card.back:GetScript("OnClick")(card.back)
	eq(ns.char.spells["Earth Shock"].steps, nil)
	eq(Macro(state, "Earth Shock").body,
		"#showtooltip Earth Shock\n/stopcasting\n/cast [@mouseover,harm][harm][@targettarget,harm] Earth Shock")
	-- The last target cannot be taken out.
	ns.Stack.SetSteps("Earth Shock", "harm", { "target" })
	eq(card.steps:Toggle("target"), false)
	-- A second click on the row closes the card.
	row:GetScript("OnMouseUp")(row, "LeftButton")
	eq(Bars.selected, nil)
	eq(card:IsShown(), false)
	eq(ns.lastError, nil, "no error")
end)

test("target lists: at most five, yourself and the game's pick stay last", function()
	local ns = Login(Mock.DefaultState())
	local Bars = ns.Bars
	eq(table.concat(Bars.Toggled({ "mouseover", "player" }, "focus"), ","), "mouseover,focus,player")
	eq(table.concat(Bars.Toggled({ "mouseover", "plain" }, "player"), ","), "mouseover,player,plain")
	eq(table.concat(Bars.Toggled({ "mouseover", "player" }, "plain"), ","), "mouseover,player,plain")
	eq(Bars.Toggled({ "mouseover", "target", "targettarget", "focus", "pet" }, "focustarget"), nil, "full")
	eq(Bars.Moved({ "mouseover", "player" }, "mouseover", 1), nil, "not past yourself")
	eq(table.concat(Bars.Moved({ "mouseover", "target" }, "target", -1), ","), "target,mouseover")
end)

test("find and filter narrow the list", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	local Bars = OpenBars(ns)
	eq(#Bars.Group("harm"), 2)
	ns.Stack.ApplyOne("Earth Shock")
	Bars.filter = "made"
	ns.Settings.Refresh()
	eq(#Bars.Group("harm"), 1)
	eq(Bars.Group("harm")[1].name, "Earth Shock")
	eq(Bars.harmRows[2]:IsShown(), false)
	Bars.filter = "todo"
	ns.Settings.Refresh()
	eq(Bars.Group("harm")[1].name, "Lightning Bolt")
	Bars.filter, Bars.search = "all", "light"
	ns.Settings.Refresh()
	eq(#Bars.Group("harm"), 1)
	eq(#Bars.Group("help"), 0)
	Bars.search = ""
end)

test("bars view: your buttons in their slots, a click opens the card", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	local Bars = OpenBars(ns)
	ns.Stack.ApplyOne("Earth Shock")
	Bars.viewItem.buttons[2]:GetScript("OnClick")(Bars.viewItem.buttons[2])
	eq(ns.db.view, "bars")
	eq(Bars.harmRows[1]:IsShown(), false, "the list is gone")
	local cell = Bars.cells[1]
	eq(cell:IsShown(), true)
	eq(cell.data.name, "Earth Shock")
	eq(cell.frame:IsShown(), true, "a macro already")
	eq(Bars.cells[2].frame:IsShown(), false)
	eq(Bars.cells[6].data, false, "an empty button opens nothing")
	eq(Bars.cells[30], nil, "a bar without spells is left out")
	Bars.cells[2]:GetScript("OnClick")(Bars.cells[2])
	eq(Bars.selected, Bars.cells[2].data.name)
	eq(Bars.card:IsShown(), true)
	Bars.viewItem.buttons[1]:GetScript("OnClick")(Bars.viewItem.buttons[1])
	eq(Bars.harmRows[1]:IsShown(), true)
	Bars.selected = nil
	eq(ns.lastError, nil, "no error")
end)

test("bars view: right-click makes and removes a macro", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	ns.db.view = "bars"
	local Bars = OpenBars(ns)
	Bars.cells[2]:GetScript("OnClick")(Bars.cells[2], "RightButton")
	eq(#state.macros, 1)
	eq(Bars.cells[2].frame:IsShown(), true)
	eq(Bars.selected, nil, "no card")
	Bars.cells[2]:GetScript("OnClick")(Bars.cells[2], "RightButton")
	eq(#state.macros, 0)
	Bars.cells[4]:GetScript("OnClick")(Bars.cells[4], "RightButton")
	eq(#state.macros, 0)
	eq(Bars.selected, "Lightning Shield", "no macro to make: its card opens")
	Bars.selected = nil
end)

test("bars view: the bars in the screen's order, with the keys on the buttons", function()
	local state = Mock.DefaultState()
	state.slots[61], state.slots[49], state.slots[25] = { "spell", 8046 }, { "spell", 331 }, { "spell", 403 }
	local ns = Login(state)
	-- Bar 3 over bar 1, bar 4 right of bar 3 (a hair lower), bar 2 on no screen.
	local list = {}
	for i, def in ipairs({ { 1, 100, 50, "1" }, { 49, 100, 90, "S1" }, { 25, 700, 89, "\226\151\143" } }) do
		list[i] = { action = def[1], HotKey = { GetText = function() return def[4] end },
			IsVisible = function() return true end, GetCenter = function() return def[2], def[3] end,
			GetEffectiveScale = function() return 1 end }
	end
	-- A frame the game keeps from addons: never read, though it claims slot 1.
	list[#list + 1] = { action = 1, HotKey = { GetText = function() return "X" end },
		IsForbidden = function() return true end, IsVisible = function() return true end,
		GetCenter = function() return 0, 0 end, GetEffectiveScale = function() return 1 end }
	local next = {}
	for i, f in ipairs(list) do
		next[f] = list[i + 1]
	end
	_G.RANGE_INDICATOR = "\226\151\143"
	_G.EnumerateFrames = function(f)
		if f then
			return next[f]
		end
		return list[1]
	end
	_G.GetBindingKey = function(command)
		return ({ MULTIACTIONBAR3BUTTON1 = "CTRL-0", MULTIACTIONBAR1BUTTON1 = "SHIFT-BUTTON4" })[command]
	end
	ns.db.view = "bars"
	local Bars = OpenBars(ns)
	local at = ns.Compat.Buttons()
	eq(at[1].key, "1")
	eq(at[25].key, "C0", "the range dot is no key")
	eq(at[61].key, "SM4")
	local map = {}
	for _, slot in ipairs({ 1, 13, 25, 49, 61 }) do
		map[slot] = {}
	end
	local names = {}
	for i, bar in ipairs(Bars.Blocks(map, at)) do
		names[i] = bar.name .. (bar.hidden and "*" or "")
	end
	eq(table.concat(names, ","), "Bar 3,Bar 4,Bar 1,Bar 2*,Bar 1, page 2*")
	eq(Bars.cells[49].key:GetText(), "S1")
	_G.EnumerateFrames, _G.GetBindingKey = nil, nil
end)

test("a spell dragged onto the window opens its card", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	local Bars = OpenBars(ns)
	state.cursor = { "spell", 331 }
	eq(Bars.Drop(), true)
	eq(state.cursor, nil, "the cursor is empty again")
	eq(Bars.selected, "Healing Wave")
	state.cursor = { "spell", 370 } -- Purge: known, on no bar
	eq(Bars.Drop(), false)
	eq(ns.Settings.lastResult, "Purge is not on your bars. Put it on a bar first.")
	state.cursor = nil
	eq(Bars.Drop(), false)
	Bars.selected = nil
end)

test("Apply all shows what will change first", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	local Bars = OpenBars(ns)
	local apply = Bars.buttons.buttons[1]
	apply:GetScript("OnClick")(apply)
	eq(#state.macros, 0, "nothing yet")
	eq(table.concat(Bars.preview, ","), "Earth Shock,Healing Wave,Lightning Bolt")
	eq(Bars.answer.buttons[1].label:GetText(), "Make 3 macros")
	Bars.answer.buttons[2]:GetScript("OnClick")(Bars.answer.buttons[2])
	eq(Bars.preview, nil)
	eq(#state.macros, 0, "Cancel leaves the bars alone")
	apply:GetScript("OnClick")(apply)
	Bars.answer.buttons[1]:GetScript("OnClick")(Bars.answer.buttons[1])
	eq(#state.macros, 3)
	eq(Bars.preview, nil)
	apply:GetScript("OnClick")(apply)
	eq(Bars.preview, nil, "nothing new: no question")
end)

test("per-spell picks from the old menu still count", function()
	local ns = Login(Mock.DefaultState())
	ns.Stack.SetPick("Earth Shock", "skip", { targettarget = true })
	eq(table.concat(ns.Stack.Steps("Earth Shock", "harm"), ","), "mouseover,target")
	ns.Stack.SetSteps("Earth Shock", "harm", { "target" })
	eq(ns.char.spells["Earth Shock"].skip, nil)
	eq(table.concat(ns.Stack.Steps("Earth Shock", "harm"), ","), "target")
	ns.Stack.SetSteps("Earth Shock", "harm", { "mouseover", "target", "targettarget" })
	eq(ns.char.spells["Earth Shock"], nil, "the chain's own order keeps nothing")
end)

test("starter orders: three, and the two retired ones leave an untouched save", function()
	local state = Mock.DefaultState()
	state.savedDB = { version = 1, chains = {
		enemy = { kind = "harm", steps = { "mouseover", "target", "targettarget" } },
		friend = { kind = "help", steps = { "mouseover", "target", "targettarget", "player" } },
		hover = { kind = "any", steps = { "mouseover", "plain" } },
		focus = { kind = "harm", steps = { "focus", "mouseover", "target" } },
		self = { kind = "help", steps = { "player" }, name = "Just me" },
	} }
	local ns = Login(state)
	eq(table.concat(ns.Chains.Keys(ns.db.chains), ","), "enemy,friend,hover,self")
	eq(ns.Settings.ChainName("hover"), "Any target")
	eq(ns.Settings.ChainName("self"), "Just me", "one the player named stays")
end)

test("first run: the window opens by itself, once, and not in a fight", function()
	local state = Mock.DefaultState()
	state.combat = true
	local ns = Mock.Login(state)
	Mock.RunTimers()
	eq(ns.Settings.IsShown(), false, "not in a fight")
	eq(ns.db.seen, false)
	state.combat = false
	Mock.Fire("PLAYER_REGEN_ENABLED")
	Mock.RunTimers()
	eq(ns.Settings.IsShown(), true)
	eq(ns.db.seen, true)
	ns.Settings.Toggle()
	ns.FirstOpen()
	Mock.RunTimers()
	eq(ns.Settings.IsShown(), false, "only once")
end)

test("card: the rows below it stay below it when the page is laid out again", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	local Bars = OpenBars(ns)
	local row, below = Bars.harmRows[1], Bars.harmRows[2]
	row:GetScript("OnMouseUp")(row, "LeftButton")
	-- Where a row sits: how far down its top is.
	local function Top(r)
		return -r.anchors[1][3]
	end
	local gap = Top(below) - Top(row)
	eq(gap > Bars.card.height, true, "the card has its room")
	Mock.RunTimers() -- the page lays itself out once more a moment later
	eq(Top(below) - Top(row), gap, "and keeps it")
	eq(Bars.card:IsShown(), true)
	Bars.selected = nil
end)

-- ---------------------------------------------------------------- callout wheels

-- Logs in with the starter wheel on the F key.
local function WheelLogin(state)
	local ns = Login(state)
	ns.db.wheels[1].key = "F"
	ns.db.wheels[1].middle = "none" -- the tests say which way of letting go they are about
	ns.Wheel.Sync()
	return ns, ns.db.wheels[1], ns.Wheel.buttons[1]
end

test("wheel: the starter wheel is on the middle mouse button; without a key a wheel takes none", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	eq(#ns.db.wheels, 2, "the callouts, and the finer calls")
	eq(ns.db.wheels[1].key, "BUTTON3")
	-- The second wheel is on Shift + whatever key the first has, until it gets a key of its own.
	eq(ns.db.wheels[2].key, "SHIFT-BUTTON3")
	eq(state.keys["SHIFT-BUTTON3"], "MacroStackWheel2")
	ns.Settings.Open("callouts")
	ns.Callouts.Select(1)
	ns.Callouts.SetKey("F")
	eq(ns.db.wheels[2].key, "SHIFT-F")
	ns.Callouts.SetKey("SHIFT-G")
	eq(ns.db.wheels[2].key, "", "no Shift + Shift")
	ns.Callouts.SetKey("")
	eq(ns.db.wheels[2].key, "")
	state.bindings = { ["SHIFT-H"] = "TOGGLEAUTORUN" }
	ns.Callouts.SetKey("H")
	eq(ns.db.wheels[2].key, "", "a key the game uses is left alone")
	ns.Callouts.SetKey("BUTTON3")
	eq(ns.db.wheels[2].key, "SHIFT-BUTTON3")
	ns.Callouts.Select(2)
	ns.Callouts.SetKey("J")
	ns.Callouts.Select(1)
	ns.Callouts.SetKey("K")
	eq(ns.db.wheels[2].key, "J", "a key of its own stays")
	ns.Callouts.SetKey("BUTTON3")
	ns.Settings.Toggle()
	eq(ns.db.wheels[1].middle, "stay", "a tap leaves it open for a click")
	eq(ns.Wheel.Clean(ns.db.wheels)[1].middle, "stay", "and it is still so after the next login")
	eq(state.keys.BUTTON3, "MacroStackWheel1", "over the game's own use of that button")
	ns.db.wheels[1].key, ns.db.wheels[2].key = "", ""
	ns.Wheel.Sync()
	eq(next(state.keys), nil, "no key taken")
end)

test("wheel: a middle mouse button the player uses is asked for, the game's default is just taken", function()
	local state = Mock.DefaultState()
	state.bindings = { BUTTON3 = "MOVEANDSTEER" }
	local ns = Login(state)
	eq(ns.db.wheels[1].key, "BUTTON3")
	eq(ns.db.wheelAsk, nil)
	state = Mock.DefaultState()
	state.bindings = { BUTTON3 = "TOGGLEAUTORUN" }
	ns = Login(state)
	eq(ns.db.wheels[1].key, "", "not taken without asking")
	eq(ns.db.wheelAsk, "BUTTON3")
	eq(next(state.keys), nil)
	local card = ns.Callouts.AskKey()
	card.use:GetScript("OnClick")(card.use)
	eq(ns.db.wheels[1].key, "BUTTON3")
	eq(state.keys.BUTTON3, "MacroStackWheel1")
	eq(ns.db.wheelAsk, nil, "asked once")
	eq(ns.Callouts.AskKey(), nil)
end)

test("wheel: Pick goes clockwise from the top, and nothing inside the dead zone", function()
	local ns = Login(Mock.DefaultState())
	local Pick = ns.Wheel.Pick
	eq(Pick(0, 10, 4), 0, "too close")
	eq(Pick(0, 100, 4), 1, "up")
	eq(Pick(100, 0, 4), 2, "right")
	eq(Pick(0, -100, 4), 3, "down")
	eq(Pick(-100, 0, 4), 4, "left")
	eq(Pick(-10, 100, 4), 1, "just left of up is still the top one")
	eq(Pick(60, 60, 6), 2)
	eq(Pick(0, 100, 1), 1)
	for i = 1, 8 do
		local x, y = ns.Wheel.Spot(i, 8, 100)
		eq(Pick(x, y, 8), i, "a callout's own spot picks it")
	end
end)

test("wheel: Build writes marker, ping, chat and the extra line", function()
	local ns = Login(Mock.DefaultState())
	local wheel = ns.Wheel.Starter()[1]
	eq(ns.Wheel.PressMacro(wheel), "/wm [@cursor] 1")
	eq(ns.Wheel.PressMacro(wheel, true), "/wm [@cursor] 1\n/target [@mouseover,exists]")
	eq(ns.Wheel.CancelMacro(wheel), "/cwm 1")
	eq(ns.Wheel.Build(wheel, wheel.slices[1], "party"), "/p Stay here, I'm pulling the next pack to {rt6}")
	eq(ns.Wheel.Build(wheel, wheel.slices[3], "raid"), "/cwm 1\n/ping [@target] attack\n/tm 8\n/raid Kill %t first")
	eq(ns.Wheel.Build(wheel, wheel.slices[5], nil), "/cwm 1", "alone: nothing is said")
	eq(ns.Wheel.Build(wheel, wheel.slices[7], "instance"), "/cwm 1\n/ping [@cursor] warning")
	wheel.slices[5].say, wheel.slices[5].extra = "yell", "/readycheck"
	eq(ns.Wheel.Build(wheel, wheel.slices[5], nil), "/cwm 1\n/y Wait, don't pull yet\n/readycheck")
	-- A wheel without marker callouts drops and clears nothing.
	for _, slice in ipairs(wheel.slices) do
		slice.spot = "none"
	end
	eq(ns.Wheel.PressMacro(wheel, true), "/target [@mouseover,exists]", "Kill %t still wants a target")
	wheel.slices[3].text, wheel.slices[5].extra = "Kill it.", ""
	wheel.slices[4].text, wheel.slices[3].raid, wheel.slices[4].raid = "Then that.", 0, 0
	eq(ns.Wheel.PressMacro(wheel), "")
	eq(ns.Wheel.Build(wheel, wheel.slices[6], "party"), "/p Mana break")
end)

test("wheel: Clean repairs a damaged save", function()
	local ns = Login(Mock.DefaultState())
	local wheels = ns.Wheel.Clean({ "junk", { name = 5, key = 7, marker = 99, slices = { { text = "a\nb", say = "x", spot = 3, icon = 400 }, "junk" } } })
	eq(#wheels, 1)
	eq(wheels[1].key, "")
	eq(wheels[1].marker, 1)
	eq(#wheels[1].slices, 1)
	local slice = wheels[1].slices[1]
	eq(slice.text, "a b")
	eq(slice.say, "group")
	eq(slice.spot, "none")
	eq(slice.icon, 1)
end)

test("wheel: key down drops the marker, a flick picks the callout, key up says it", function()
	local state = Mock.DefaultState()
	state.group = "party"
	local _, _, button = WheelLogin(state)
	eq(state.keys.F, "MacroStackWheel1")
	state.mouse = { 400, 300 }
	eq(Mock.Click(button, true), "/wm [@cursor] 1", "the marker lands where the mouse was on the press")
	eq(_G.MacroStackWheelRing:IsShown(), true)
	state.mouse = { 400, 400 } -- straight up: callout 1
	eq(Mock.Click(button, false), "/p Stay here, I'm pulling the next pack to {rt6}")
	eq(_G.MacroStackWheelRing:IsShown(), false)
	-- Down and to the right of the press: callout 3 of 6, which has no marker, so it goes again.
	state.mouse = { 100, 100 }
	Mock.Click(button, true)
	state.mouse = { 180, 50 }
	eq(Mock.Click(button, false), "/cwm 1\n/ping [@target] attack\n/tm 8\n/p Kill %t first")
end)

test("wheel: what the mouse is over on the press is the target, and the target goes back after", function()
	local state = Mock.DefaultState()
	state.group = "party"
	local _, _, button = WheelLogin(state)
	-- Over a monster, nothing targeted: "Kill this first" is for that monster, then nobody is
	-- targeted again, so the next callout can take another.
	state.mouseover = true
	state.mouse = { 100, 100 }
	eq(Mock.Click(button, true), "/wm [@cursor] 1\n/target [@mouseover,exists]")
	state.mouse = { 180, 50 }
	eq(Mock.Click(button, false), "/cwm 1\n/ping [@target] attack\n/tm 8\n/p Kill %t first\n/cleartarget")
	-- Any other callout and letting go in the middle hand it back too.
	state.mouse = { 400, 300 }
	Mock.Click(button, true)
	state.mouse = { 400, 400 }
	eq(Mock.Click(button, false), "/p Stay here, I'm pulling the next pack to {rt6}\n/cleartarget")
	state.mouse = { 400, 300 }
	Mock.Click(button, true)
	eq(Mock.Click(button, false), "/cwm 1\n/cleartarget")
	-- "Watch out" (callout 7 of 7, up and to the left) pings the one the press took, not the ground.
	state.mouse = { 400, 300 }
	Mock.Click(button, true)
	state.mouse = { 340, 380 }
	eq(Mock.Click(button, false), "/cwm 1\n/ping [@target] warning\n/cleartarget")
	state.mouseover = nil
	state.mouse = { 400, 300 }
	eq(Mock.Click(button, true), "/wm [@cursor] 1", "over nobody: nothing is taken")
	state.mouse = { 340, 380 }
	eq(Mock.Click(button, false), "/cwm 1\n/ping [@cursor] warning", "over nobody: the ground")
	-- With a target already, the one under the mouse is still taken, and the old target comes back.
	state.mouseover, state.target = true, true
	state.mouse = { 100, 100 }
	Mock.Click(button, true)
	state.mouse = { 180, 50 }
	eq(Mock.Click(button, false), "/cwm 1\n/ping [@target] attack\n/tm 8\n/p Kill %t first\n/targetlasttarget")
	-- A target and the mouse over nobody: the callout is for the target, which stays.
	state.mouseover = nil
	state.mouse = { 100, 100 }
	Mock.Click(button, true)
	state.mouse = { 180, 50 }
	eq(Mock.Click(button, false), "/cwm 1\n/ping [@target] attack\n/tm 8\n/p Kill %t first")
end)

test("wheel: stay open, then a left click picks; Escape, a middle click or the key call it off", function()
	local state = Mock.DefaultState()
	state.group = "party"
	local ns, wheel, button = WheelLogin(state)
	wheel.middle = "stay"
	ns.Wheel.Sync()
	local catch, ring = ns.Wheel.catch, _G.MacroStackWheelRing
	-- A tap: the marker drops, the ring stays, nothing is said yet.
	state.mouseover = true
	state.mouse = { 400, 300 }
	Mock.Click(button, true)
	eq(Mock.Click(button, false), nil)
	eq(ring:IsShown(), true)
	eq(catch:IsShown(), true)
	eq(state.keys.ESCAPE, "MacroStackWheelCatch")
	eq(ns.Wheel.last, nil, "no callout yet")
	-- A left click down and to the right of the ring's middle: "Kill this first", for the one
	-- the mouse was over on the press, and the target goes back.
	state.mouseover = nil
	state.mouse = { 480, 250 }
	eq(Mock.Click(catch, false), "/cwm 1\n/ping [@target] attack\n/tm 8\n/p Kill %t first\n/cleartarget")
	eq(ring:IsShown(), false)
	eq(catch:IsShown(), false)
	eq(state.keys.ESCAPE, nil, "Escape is the game's again")
	eq(ns.Wheel.last, wheel.slices[3])
	-- Escape (the catch button's right-click) calls it off: the marker goes away.
	state.mouse = { 400, 300 }
	Mock.Click(button, true)
	Mock.Click(button, false)
	state.mouse = { 400, 500 }
	eq(Mock.Click(catch, false, "RightButton"), "/cwm 1")
	eq(ring:IsShown(), false)
	-- A left click in the middle calls it off too.
	state.mouse = { 400, 300 }
	Mock.Click(button, true)
	Mock.Click(button, false)
	eq(Mock.Click(catch, false), "/cwm 1")
	-- And so does the wheel's own key, on the way down; its way up then does nothing.
	Mock.Click(button, true)
	Mock.Click(button, false)
	eq(Mock.Click(button, true), "/cwm 1")
	eq(ring:IsShown(), false)
	eq(catch:IsShown(), false)
	eq(Mock.Click(button, false), nil)
	-- A flick still picks at once.
	state.mouse = { 400, 300 }
	Mock.Click(button, true)
	state.mouse = { 400, 400 }
	eq(Mock.Click(button, false), "/p Stay here, I'm pulling the next pack to {rt6}")
	eq(catch:IsShown(), false)
end)

test("wheel: letting go in the middle takes the marker away and says nothing", function()
	local state = Mock.DefaultState()
	state.group = "party"
	local ns, _, button = WheelLogin(state)
	state.mouse = { 400, 300 }
	Mock.Click(button, true)
	state.mouse = { 405, 303 }
	eq(Mock.Click(button, false), "/cwm 1")
	eq(ns.Wheel.last, nil)
	-- A release with no press before it (the key was held through a reload) does nothing at all.
	eq(Mock.Click(button, false), nil)
end)

test("wheel: the snippet and Wheel.Pick agree all the way round", function()
	local state = Mock.DefaultState()
	state.group = "party"
	local ns, wheel, button = WheelLogin(state)
	for n = 1, 8 do
		wheel.slices = {}
		for i = 1, n do
			wheel.slices[i] = ns.Wheel.NewSlice()
		end
		ns.Wheel.Sync()
		for step = 0, 71 do
			local angle = step * math.pi / 36 + 0.01
			local dx, dy = 90 * math.sin(angle), 90 * math.cos(angle)
			state.mouse = { 500, 500 }
			Mock.Click(button, true)
			state.mouse = { 500 + dx, 500 + dy }
			Mock.Click(button, false)
			eq(button:GetAttribute("ms-pick"), ns.Wheel.Pick(dx, dy, n), ("n %d step %d"):format(n, step))
		end
	end
end)

test("wheel: alone, a group callout shows on your own screen", function()
	local state = Mock.DefaultState()
	local _, _, button = WheelLogin(state)
	state.mouse = { 500, 500 }
	Mock.Click(button, true)
	state.mouse = { 500, 600 }
	eq(Mock.Click(button, false), nil, "nothing to say it in, and the marker stays")
	eq(Mock.errors[#Mock.errors]:find("Stay here, I'm pulling the next pack to |TInterface\\TargetingFrame\\UI-RaidTargetingIcon_6:0|t", 1, true), 1)
	eq(#Mock.ns.db.wheelLog, 1)
end)

test("wheel: the chat follows the group, and a change in a fight waits", function()
	local state = Mock.DefaultState()
	state.group = "party"
	local ns, wheel, button = WheelLogin(state)
	eq(button:GetAttribute("ms-m6"), "/cwm 1\n/p Mana break")
	state.group = "raid"
	Mock.Fire("GROUP_ROSTER_UPDATE")
	eq(button:GetAttribute("ms-m6"), "/cwm 1\n/raid Mana break")
	state.combat = true
	wheel.slices[6].text = "Drinking."
	eq(ns.Wheel.Sync(), false)
	eq(ns.Wheel.Waiting(), true)
	eq(button:GetAttribute("ms-m6"), "/cwm 1\n/raid Mana break", "untouched in the fight")
	state.combat = false
	Mock.Fire("PLAYER_REGEN_ENABLED")
	eq(button:GetAttribute("ms-m6"), "/cwm 1\n/raid Drinking.")
	eq(ns.Wheel.Waiting(), false)
end)

test("wheel: a callout too long for the game does nothing instead of half a macro", function()
	local state = Mock.DefaultState()
	state.group = "party"
	local ns, wheel, button = WheelLogin(state)
	wheel.slices[6].text = ("x"):rep(180)
	wheel.slices[6].extra = ("y"):rep(120)
	ns.Wheel.Sync()
	eq(button:GetAttribute("ms-m6"), "/cwm 1")
end)

test("callouts page: builds, selects, adds, moves, removes and sets keys", function()
	local state = Mock.DefaultState()
	local ns = Login(state)
	ns.Settings.Open("callouts")
	local C = ns.Callouts
	local wheel = C.Editing()
	eq(wheel.name, "Callouts")
	C.Select(nil, 2)
	eq(C.art.pick, 2, "the ring on the page lights the callout shown")
	C.SetKey("SHIFT-F")
	eq(state.keys["SHIFT-F"], "MacroStackWheel1")
	-- A right-click on the key button takes the key away.
	C.keyBox.button:GetScript("OnClick")(C.keyBox.button, "RightButton")
	eq(wheel.key, "")
	eq(next(state.keys), nil)
	C.SetKey("SHIFT-F")
	eq(C.Preview():find("/wm [@cursor] 1", 1, true) ~= nil, true)
	local second = C.NewWheel()
	eq(#ns.db.wheels, 3)
	C.SetKey("SHIFT-F")
	eq(wheel.key, "", "a key moves to the wheel that takes it")
	eq(second.key, "SHIFT-F")
	eq(state.keys["SHIFT-F"], "MacroStackWheel3")
	C.NewSlice()
	eq(#second.slices, 2)
	local added = second.slices[2]
	C.Move(1)
	eq(second.slices[1], added, "past the end it comes round to the front")
	C.DeleteSlice()
	eq(#second.slices, 1)
	C.SetSpot(second.slices[1], "pingtarget:assist")
	eq(second.slices[1].spot, "pingtarget")
	eq(second.slices[1].ping, "assist")
	C.DeleteWheel()
	eq(#ns.db.wheels, 2)
	eq(next(state.keys), nil, "the deleted wheel's key is free again")
	ns.Settings.Toggle()
end)

test("wheel: a spell, an item or a macro on a callout, and the macro is followed", function()
	local state = Mock.DefaultState()
	state.group = "party"
	local ns, wheel, button = WheelLogin(state)
	ns.Settings.Open("callouts")
	local C = ns.Callouts
	state.cursor = { "spell", 8042 } -- Earth Shock in the mock's spellbook
	eq(C.Drop(true), true)
	local slice = wheel.slices[#wheel.slices]
	eq(slice.use.kind, "spell")
	eq(slice.name, slice.use.name)
	eq(state.cursor, nil, "the cursor is empty again")
	eq(button:GetAttribute("ms-m" .. #wheel.slices), "/cwm 1\n/cast " .. slice.use.name)
	eq(ns.Wheel.Icon(wheel, slice), slice.tex)
	-- The starting callouts wear painted pictures, with their marker or ping as a small mark.
	eq(ns.Wheel.Icon(wheel, wheel.slices[1]), "Interface\\AddOns\\MacroStack\\media\\callout-sight")
	eq(ns.Wheel.Badge(wheel, wheel.slices[1]), "Interface\\TargetingFrame\\UI-RaidTargetingIcon_6")
	-- Where the game has a picture of its own, that is the picture, with no second mark.
	eq(ns.Wheel.Icon(wheel, wheel.slices[3]), "Interface\\TargetingFrame\\UI-RaidTargetingIcon_8")
	eq(ns.Wheel.Badge(wheel, wheel.slices[3]), nil, "the skull is its picture already")
	eq(ns.Wheel.Badge(wheel, wheel.slices[4]), nil, "the cross is its picture already")
	eq(ns.Wheel.Icon(wheel, wheel.slices[7]), "atlas:Ping_Wheel_Icon_Warning")
	eq(ns.Wheel.Badge(wheel, wheel.slices[7]), nil)
	eq(ns.Wheel.Picture(ns.Wheel.QuickAdds()[16].icon), "Interface\\RaidFrame\\ReadyCheck-Ready")
	eq(ns.Wheel.Badge(wheel, wheel.slices[5]), nil)
	-- A macro: its text as it is now, without the # lines, and again after it changes.
	state.macros[#state.macros + 1] = { name = "Burst", body = "#showtooltip\n/cast Bloodlust\n/use 13" }
	slice.use = { kind = "macro", name = "Burst" }
	ns.Wheel.Sync()
	eq(button:GetAttribute("ms-m" .. #wheel.slices), "/cwm 1\n/cast Bloodlust\n/use 13")
	state.macros[#state.macros].body = "/cast Heroism"
	Mock.Fire("UPDATE_MACROS")
	eq(button:GetAttribute("ms-m" .. #wheel.slices), "/cwm 1\n/cast Heroism")
	slice.use = { kind = "item", name = "Healthstone", id = 5512 }
	eq(ns.Wheel.Build(wheel, slice, "party"), "/cwm 1\n/use item:5512")
	C.ClearUse()
	eq(slice.use, nil)
	eq(C.Drop(false), false, "nothing on the cursor")
	ns.Settings.Toggle()
end)

test("wheel: letting go in the middle can use the top callout or the last one", function()
	local state = Mock.DefaultState()
	state.group = "party"
	local ns, wheel, button = WheelLogin(state)
	wheel.middle = "top"
	ns.Wheel.Sync()
	Mock.Click(button, true)
	eq(Mock.Click(button, false), "/p Stay here, I'm pulling the next pack to {rt6}")
	wheel.middle = "last"
	ns.Wheel.Sync()
	state.mouse = { 500, 500 }
	Mock.Click(button, true)
	state.mouse = { 500, 400 } -- straight down: callout 4 of 6
	eq(Mock.Click(button, false), "/cwm 1\n/p Wait, don't pull yet")
	state.mouse = { 500, 500 }
	Mock.Click(button, true)
	eq(Mock.Click(button, false), "/cwm 1\n/p Wait, don't pull yet", "a tap repeats it")
end)

test("wheel: the flick distance setting is the one the key uses", function()
	local state = Mock.DefaultState()
	state.group = "party"
	local ns, _, button = WheelLogin(state)
	ns.db.wheelDead = 60
	ns.Wheel.Sync()
	state.mouse = { 500, 500 }
	Mock.Click(button, true)
	state.mouse = { 500, 550 }
	eq(Mock.Click(button, false), "/cwm 1", "50 is inside 60")
	eq(ns.Wheel.Pick(0, 50, 6, 60), 0)
end)

test("wheel: a share code brings the whole wheel over, without the key", function()
	local ns, wheel = WheelLogin(Mock.DefaultState())
	wheel.middle = "last"
	wheel.slices[2].use = { kind = "item", name = "Healthstone; big, 100%", id = 5512 }
	wheel.slices[2].tex = 135230
	local code = ns.Wheel.Export(wheel)
	eq(code:find("^MS1;") ~= nil, true)
	eq(code:find("[^%w%%,;]"), nil, "plain letters only")
	local copy = ns.Wheel.Import("  " .. code .. "\n")
	eq(copy.key, "")
	eq(copy.name, wheel.name)
	eq(copy.middle, "last")
	eq(#copy.slices, #wheel.slices)
	for i, slice in ipairs(wheel.slices) do
		eq(ns.Wheel.Build(copy, copy.slices[i], "raid"), ns.Wheel.Build(wheel, slice, "raid"), "callout " .. i)
		eq(copy.slices[i].name, slice.name)
	end
	eq(copy.slices[2].use.name, "Healthstone; big, 100%")
	eq(copy.slices[2].tex, 135230)
	eq(ns.Wheel.Import("hello"), nil)
	eq(ns.Wheel.Import(nil), nil)
	ns.Settings.Open("callouts")
	eq(ns.Callouts.Import(code) ~= nil, true)
	eq(#ns.db.wheels, 3)
	eq(ns.Callouts.Share(), ns.Wheel.Export(ns.db.wheels[3]))
	ns.Callouts.QuickAdd(16)
	eq(ns.db.wheels[3].slices[#ns.db.wheels[3].slices].extra, "/readycheck")
	-- Every ready-made callout makes a macro that fits.
	for i, quick in ipairs(ns.Wheel.QuickAdds()) do
		eq(ns.Wheel.QuickSlice(i).name, quick.name)
	end
	eq(#ns.Wheel.QuickAdds(), 19)
	ns.Settings.Toggle()
end)

test("wheel: the middle never shows %t, it names the target or says your target", function()
	local state = Mock.DefaultState()
	local ns, wheel = WheelLogin(state)
	local slice = { text = "Kill %t first. {mark}" }
	eq(ns.Wheel.Shown(wheel, slice), "Kill your target first. {rt" .. ns.Wheel.MARKERS[wheel.marker].icon .. "}")
	eq(ns.Wheel.Shown(wheel, { text = "Kill %t." }, "Defias 100% Thug"), "Kill Defias 100% Thug.")
	eq(ns.Wheel.Message(wheel, { text = "Kill %t." }), "Kill %t.", "the chat line keeps %t for the game")
	state.names = { target = "Kobold" }
	eq(ns.Compat.Name("target"), "Kobold")
	eq(ns.Compat.Name("focus"), nil)
end)

print(("%d passed, %d failed"):format(passed, failed))
if failed > 0 then
	os.exit(1)
end
