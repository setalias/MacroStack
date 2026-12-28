-- MacroStack: the spells on the bars and what becomes of them.
--   Scan()    every spell on the bars, with the chain picked for it
--   Apply()   makes or rewrites the macros and puts them where the spells are (never in a fight)
--   Undo()    puts the spells back and deletes the macros MacroStack made
--   Adopt()   takes a hand-written macro that says what a chain says under MacroStack's care
-- MacroStack only ever changes macros listed in the character's `made` table, and only while
-- their text is still what it last wrote.

local _, ns = ...
local Chains = ns.Chains
local Compat = ns.Compat

local Stack = {}
ns.Stack = Stack

-- ---------------------------------------------------------------- picks

-- The chain key a spell of this kind starts on.
local function DefaultChain(kind)
	if kind == "harm" then
		return ns.db.harmChain
	elseif kind == "help" then
		return ns.db.helpChain
	end
	return "none"
end

-- What the player picked for a spell (a table, maybe empty; never saved until something is set).
function Stack.Pick(spell)
	return ns.char.spells[spell] or {}
end

-- Sets one field of a spell's pick. An empty pick is dropped.
function Stack.SetPick(spell, field, value)
	local pick = ns.char.spells[spell] or {}
	pick[field] = value
	if next(pick) == nil then
		ns.char.spells[spell] = nil
	else
		ns.char.spells[spell] = pick
	end
end

-- The chain key in force for a spell: the pick, else the default for its kind. "none": left alone.
function Stack.ChainKey(spell, kind)
	local key = Stack.Pick(spell).chain or DefaultChain(kind)
	if key ~= "none" and not ns.db.chains[key] then
		return "none"
	end
	return key
end

-- Whether a harmful spell's macro also starts the attack: the pick, else the setting.
local function Attack(pick, kind)
	if pick.attack ~= nil then
		return pick.attack
	end
	return kind == "harm" and ns.db.attack == true
end

-- The chain as one spell uses it: the picked chain with this spell's own changes (steps taken
-- out or added, the dead counted, friend or enemy no longer asked). Nil when it is left alone.
function Stack.Effective(spell, kind)
	local key = Stack.ChainKey(spell, kind)
	local chain = ns.db.chains[key]
	if key == "none" or not chain then
		return nil
	end
	local pick = Stack.Pick(spell)
	local skip, add = pick.skip or {}, pick.add or {}
	local steps, has = {}, {}
	-- The spell's own order, when it has one, stands in for the chain's.
	local from = chain.steps
	if type(pick.steps) == "table" and #pick.steps > 0 then
		from, skip, add = pick.steps, {}, {}
	end
	for _, unit in ipairs(from) do
		if not skip[unit] then
			steps[#steps + 1] = unit
		end
		has[unit] = true
	end
	-- Added steps go in the order the menu lists them, ahead of yourself and "whatever the game picks".
	for _, unit in ipairs(Chains.UNITS) do
		if add[unit] and not has[unit] then
			local at = #steps + 1
			if unit ~= "player" and unit ~= "plain" then
				for i, step in ipairs(steps) do
					if step == "player" or step == "plain" then
						at = i
						break
					end
				end
			elseif unit == "player" and steps[#steps] == "plain" then
				at = #steps
			end
			table.insert(steps, at, unit)
		end
	end
	if #steps == 0 then
		return nil
	end
	return { kind = pick.anyone and "any" or chain.kind, steps = steps, dead = pick.dead == true or chain.dead }
end

-- The targets a spell casts on, in order ({} when it is left alone).
function Stack.Steps(spell, kind)
	local chain = Stack.Effective(spell, kind)
	return chain and chain.steps or {}
end

-- Gives a spell its own target order. The chain's own order again (or nothing) clears it.
function Stack.SetSteps(spell, kind, steps)
	local chain = ns.db.chains[Stack.ChainKey(spell, kind)]
	local same = chain ~= nil and steps ~= nil and #steps == #chain.steps
	for i = 1, same and #steps or 0 do
		same = same and steps[i] == chain.steps[i]
	end
	Stack.SetPick(spell, "skip", nil)
	Stack.SetPick(spell, "add", nil)
	if same or not steps or #steps == 0 then
		Stack.SetPick(spell, "steps", nil)
	else
		local copy = {}
		for i = 1, math.min(#steps, Chains.MAX_STEPS) do
			copy[i] = steps[i]
		end
		Stack.SetPick(spell, "steps", copy)
	end
end

-- What Chains.Build needs for a spell, or nil when it is left alone. spell is the spell as the
-- list names it: its name, with "(Rank 3)" behind it when the bar holds an older rank.
function Stack.Spec(spell, kind)
	local chain = Stack.Effective(spell, kind)
	if not chain then
		return nil
	end
	local pick = Stack.Pick(spell)
	local name, rank = Chains.SplitSpell(spell)
	local spec = {
		spell = name,
		rank = rank,
		chain = chain,
		stop = pick.stop == true,
		attack = Attack(pick, kind),
		noTip = pick.noTip == true,
		bareTip = pick.bareTip == true,
		selfMod = ns.db.selfMod,
	}
	if pick.pair then
		local otherName, otherRank = Chains.SplitSpell(pick.pair)
		local other = Compat.Spell(otherName)
		local otherChain = other and Stack.Effective(pick.pair, other.kind)
		-- A pair is one friendly chain and one enemy chain. Anything else: the spell alone.
		if otherChain and otherChain.kind ~= "any" and spec.chain.kind ~= "any"
			and otherChain.kind ~= spec.chain.kind then
			spec.pair = { spell = other.name, rank = otherRank, chain = otherChain }
		end
	end
	return spec
end

-- The macro text for a spell, or nil and why not: "none" (left alone) or "long" (over 255).
function Stack.Body(spell, kind)
	local spec = Stack.Spec(spell, kind)
	if not spec then
		return nil, "none"
	end
	local body, length = Chains.Build(spec)
	if length > Chains.MAX_BODY then
		return nil, "long"
	end
	return body
end

-- ---------------------------------------------------------------- the bars

-- True when the macro MacroStack made still says what it last wrote.
function Stack.Untouched(name)
	local rec = ns.char.made[name]
	return rec ~= nil and Compat.MacroBody(name) == rec.body
end

-- Every spell on the bars, and every spell MacroStack made a macro for, by name:
-- (an older rank on the bar is its own entry, named "Spell(Rank 1)", and keeps that rank)
-- { { name, id, icon, kind, slots = { [slot] = spellID } (plain spell),
--     held = { [slot] = true } (our macro), made = macro name or nil }, ... }
function Stack.Scan()
	local byName, list = {}, {}
	local function Entry(name)
		local e = byName[name]
		if not e then
			e = { name = name, slots = {}, held = {}, kind = "other" }
			byName[name] = e
			list[#list + 1] = e
		end
		return e
	end
	local macroSpell = {} -- [macro name] = entry
	-- In a fight the game can hide macro text, which looks the same as a deleted macro.
	local fight = ns.InCombat()
	for name, rec in pairs(ns.char.made) do
		if not fight and Compat.MacroBody(name) == nil then
			ns.char.made[name] = nil -- the player deleted it
		else
			local e = Entry(rec.spell)
			e.made = name
			e.id, e.kind = rec.id, rec.kind or "other"
			macroSpell[name] = e
		end
	end
	for slot = 1, Compat.SLOTS do
		local kind, what = Compat.SlotAction(slot)
		if kind == "spell" then
			local facts = Compat.Spell(what)
			if facts then
				-- The rank on the bar matters only when it is not the best one known.
				local best = Compat.Spell(facts.name)
				local older = best and best.id ~= facts.id and facts.rank or nil
				local e = Entry(Chains.SpellText(facts.name, older))
				e.slots[slot] = facts.id
				e.id, e.kind, e.icon = facts.id, facts.kind, facts.icon
			end
		elseif kind == "macro" and macroSpell[what] then
			macroSpell[what].held[slot] = true
		end
	end
	-- A macro on the bars that is word for word what MacroStack writes for its spell, but that
	-- it has no record of (a lost record): it is taken back, so Undo and the list work again.
	for slot = 1, Compat.SLOTS do
		local kind, what = Compat.SlotAction(slot)
		if kind == "macro" and not fight and not macroSpell[what] and not ns.char.made[what] then
			local body = Compat.MacroBody(what)
			local parsed = body and Chains.Parse(body)
			local spell = parsed and Chains.SpellText(parsed.spell, parsed.rank)
			local facts = spell and not byName[spell]
				and (Compat.Spell(spell) or Compat.Spell(Compat.MacroSpell(what) or 0))
			if facts and facts.kind == "other" then
				facts.kind = parsed.kind
			end
			local want = facts and Stack.Body(spell, facts.kind)
			-- Also the form it wrote before the tooltip line named the spell.
			if want and (want == body or want:gsub("^#showtooltip [^\n]+", "#showtooltip") == body) then
				ns.char.made[what] = { spell = spell, id = facts.id, kind = facts.kind, body = body, slots = {} }
				local e = Entry(spell)
				e.made, e.id, e.kind = what, facts.id, facts.kind
				macroSpell[what] = e
			end
		end
		if kind == "macro" and macroSpell[what] then
			macroSpell[what].held[slot] = true
		end
	end
	ns.char.probe = nil -- what test builds wrote down
	for _, e in ipairs(list) do
		if not e.icon then
			local facts = e.id and Compat.Spell(e.id) or Compat.Spell((Chains.SplitSpell(e.name)))
			e.icon = facts and facts.icon or 134400
		end
	end
	table.sort(list, function(a, b)
		return a.name < b.name
	end)
	return list
end

-- What the button of a spell's macro should say: the pick, else the setting. "" for nothing.
function Stack.Label(spell)
	local label = Stack.Pick(spell).label
	if type(label) == "string" then
		return Chains.Cut(label, Chains.MAX_NAME)
	end
	if ns.db.labels == "spell" then
		return Chains.Cut((Chains.SplitSpell(spell)), Chains.MAX_NAME)
	end
	return ""
end

-- A macro name that shows as label and that no macro uses yet, or nil. A macro's name is what
-- its button says, so "no label" is a name of spaces: one, two, three... each macro its own.
local function LabelName(label)
	if label == "" then
		for n = 1, Chains.MAX_NAME do
			local name = (" "):rep(n)
			if Compat.MacroBody(name) == nil then
				return name
			end
		end
		return nil
	end
	if Compat.MacroBody(label) == nil then
		return label
	end
	local base = Chains.Cut(label, Chains.MAX_NAME - 2)
	for n = 2, 9 do
		local name = base .. " " .. n
		if Compat.MacroBody(name) == nil then
			return name
		end
	end
	return nil
end

-- A macro name for a spell that no macro uses yet, or nil.
local function FreeName(spell)
	local plain, rank = Chains.SplitSpell(spell)
	local digits = rank and rank:match("%d+")
	local name = Chains.Cut(plain, Chains.MAX_NAME)
	if digits then
		name = Chains.Cut(plain, Chains.MAX_NAME - #digits - 2) .. " R" .. digits
	end
	if Compat.MacroBody(name) == nil then
		return name
	end
	local base = Chains.Cut(name, Chains.MAX_NAME - 2)
	for n = 2, 9 do
		name = base .. " " .. n
		if Compat.MacroBody(name) == nil then
			return name
		end
	end
	return nil
end

-- Makes the macro for a spell under a name that shows its label; when the game will not take
-- that name, under the spell's own. Returns the name and the label, or nil when no macro could
-- be made.
local function Create(spell, body)
	local label = Stack.Label(spell)
	local own = Stack.Pick(spell).label == nil and ns.db.labels == "spell"
	local name = not own and LabelName(label)
	if name and Compat.CreateMacro(name, body) then
		return name, label
	end
	name = FreeName(spell)
	if name and Compat.CreateMacro(name, body) then
		return name, label
	end
	return nil
end

-- Puts the spells of one made macro back where its macro sits, and deletes the macro when it is
-- still what MacroStack wrote. An adopted or hand-changed macro is only let go.
local function Restore(name)
	local rec = ns.char.made[name]
	if not rec then
		return false
	end
	local ours = not rec.adopted and Stack.Untouched(name)
	if ours then
		for slot = 1, Compat.SLOTS do
			local kind, what = Compat.SlotAction(slot)
			if kind == "macro" and what == name then
				Compat.PutSpell(slot, rec.slots[slot] or rec.id)
			end
		end
		if not Compat.DeleteMacro(name) then
			return false -- the game kept it (a fight began): the record stays, so Undo can try again
		end
	end
	ns.char.made[name] = nil
	return ours
end

-- A fresh count of what Apply or Undo did.
local function NewResult()
	return { made = 0, changed = 0, restored = 0, full = 0, long = 0 }
end

-- Makes the macros the picks ask for and puts them where the spells are. With relinkOnly, only
-- brings the macros that exist in line (rewritten after a chain changed, put back when their
-- spell is now left alone). In a fight it waits for the end of it.
-- With only (a spell as listed), just that spell, and a fight is not waited out.
-- Returns the counts, or nil and "combat".
function Stack.Apply(relinkOnly, only)
	if ns.InCombat() then
		if only then
			Stack.waiting[only] = "apply"
		else
			Stack.pending = Stack.pending == "apply" and "apply" or (relinkOnly and "relink" or "apply")
		end
		return nil, "combat"
	end
	local result = NewResult()
	Stack.busy = true
	local entries = Stack.Scan()
	if only then
		for i = #entries, 1, -1 do
			if entries[i].name ~= only then
				table.remove(entries, i)
			end
		end
	end
	for _, e in ipairs(entries) do
		local want, why = Stack.Body(e.name, e.kind)
		local rec = e.made and ns.char.made[e.made]
		if rec then
			if not want and why == "none" and not rec.adopted then
				if Restore(e.made) then
					result.restored = result.restored + 1
				end
			elseif not want and why == "long" then
				result.long = result.long + 1
			elseif want and Stack.Untouched(e.made) then
				local changed = false
				if want ~= rec.body and Compat.EditMacro(e.made, want) then
					rec.body = want
					changed = true
				end
				-- The label changed: the macro gets the name that shows it.
				local label = Stack.Label(e.name)
				if not rec.adopted and label ~= rec.label then
					local name = LabelName(label)
					if name and Compat.RenameMacro(e.made, name, rec.body) then
						ns.char.made[e.made] = nil
						ns.char.made[name] = rec
						e.made = name
						changed = true
					end
					rec.label = label -- also when the game refused: not asked again until it changes
				end
				if changed then
					result.changed = result.changed + 1
				end
				if not relinkOnly then
					for slot, id in pairs(e.slots) do
						if Compat.PutMacro(slot, e.made) then
							rec.slots[slot] = id
						end
					end
				end
			end
		elseif want and not relinkOnly and next(e.slots) then
			local name, label
			if Compat.FreeMacros() > 0 then
				name, label = Create(e.name, want)
				if not name then
					name = FreeName(e.name)
					name = name and Compat.CreateMacro(name, want) and name or nil
				end
			end
			if name then
				rec = { spell = e.name, id = e.id, kind = e.kind, body = want, slots = {},
					label = label or Stack.Label(e.name) }
				ns.char.made[name] = rec
				for slot, id in pairs(e.slots) do
					if Compat.PutMacro(slot, name) then
						rec.slots[slot] = id
					end
				end
				result.made = result.made + 1
			else
				result.full = result.full + 1
			end
		elseif why == "long" and not relinkOnly and next(e.slots) then
			result.long = result.long + 1
		end
	end
	Stack.busy = false
	if not relinkOnly and not only then
		ns.char.applied = true
	end
	Stack.Changed()
	return result
end

-- Makes (or brings in line) the macro of one spell only.
function Stack.ApplyOne(spell)
	return Stack.Apply(false, spell)
end

-- Puts one spell back and deletes its macro. Returns the counts, or nil and "combat".
function Stack.UndoOne(spell)
	if ns.InCombat() then
		Stack.waiting[spell] = "undo"
		return nil, "combat"
	end
	local result = NewResult()
	Stack.busy = true
	for name, rec in pairs(ns.char.made) do
		if rec.spell == spell then
			if Restore(name) then
				result.restored = result.restored + 1
			end
			break
		end
	end
	Stack.busy = false
	Stack.Changed()
	return result
end

-- After a chain or an option changed: rewrites the macros that exist, now or after the fight.
function Stack.Relink()
	return Stack.Apply(true)
end

-- Puts every spell back and deletes MacroStack's macros. In a fight it waits for the end of it.
-- Returns the counts, or nil and "combat".
function Stack.Undo()
	if ns.InCombat() then
		Stack.pending = "undo"
		return nil, "combat"
	end
	local result = NewResult()
	Stack.busy = true
	local names = {}
	for name in pairs(ns.char.made) do
		names[#names + 1] = name
	end
	for _, name in ipairs(names) do
		if Restore(name) then
			result.restored = result.restored + 1
		end
	end
	Stack.busy = false
	ns.char.applied = nil
	Stack.Changed()
	return result
end

-- ---------------------------------------------------------------- adopting hand-written macros

-- Hand-written macros that say exactly what a chain would write:
-- { { name, body, parsed, chain = key or nil (a new chain would be made) }, ... }
function Stack.Adoptable()
	local out, taken = {}, {}
	for _, rec in pairs(ns.char.made) do
		taken[rec.spell] = true
	end
	for _, macro in ipairs(Compat.Macros()) do
		local parsed = not ns.char.made[macro.name] and Chains.Parse(macro.body)
		local facts = parsed and Compat.Spell(parsed.spell)
		if facts and not taken[Chains.SpellText(facts.name, parsed.rank)] then
			parsed.spell = facts.name
			local listed = Chains.SpellText(facts.name, parsed.rank)
			local chain = { kind = parsed.kind, steps = parsed.steps, dead = parsed.dead }
			local body = Chains.Build({ spell = parsed.spell, rank = parsed.rank, chain = chain,
				stop = parsed.stop, attack = parsed.attack, noTip = parsed.noTip, bareTip = parsed.bareTip })
			if Chains.Normal(body) == Chains.Normal(macro.body) then
				out[#out + 1] = { name = macro.name, body = macro.body, parsed = parsed, kind = facts.kind,
					id = facts.id, spell = listed, chain = Chains.Find(ns.db.chains, parsed.kind, parsed.steps) }
				taken[listed] = true
			end
		end
	end
	return out
end

-- Takes one hand-written macro (an Adoptable() entry) under MacroStack's care: its spell follows
-- its chain from now on. A chain is made for it when none says the same. Never deleted on Undo.
function Stack.Adopt(entry)
	local key = entry.chain
	if not key then
		key = Chains.NewKey(ns.db.chains)
		ns.db.chains[key] = { name = entry.name, kind = entry.parsed.kind, steps = entry.parsed.steps }
	end
	local p = entry.parsed
	ns.char.spells[entry.spell] = { chain = key, stop = p.stop or nil, attack = p.attack or false,
		noTip = p.noTip or nil, bareTip = p.bareTip or nil, dead = p.dead or nil }
	ns.char.made[entry.name] = { spell = entry.spell, id = entry.id, kind = entry.kind, body = entry.body,
		slots = {}, adopted = true }
	-- Self-cast key and the like may make our text differ from theirs: bring it in line now.
	Stack.Relink()
	return key
end

-- ---------------------------------------------------------------- events

-- Tells the settings window that the bars or macros changed.
function Stack.Changed()
	if ns.Settings and ns.Settings.Refresh then
		ns.Settings.Refresh()
	end
end

-- Single spells whose Apply or Undo waits for the end of a fight: [spell] = "apply" | "undo".
Stack.waiting = {}

-- Runs what a fight put off.
local function AfterCombat()
	local pending = Stack.pending
	Stack.pending = nil
	if pending == "undo" then
		Stack.Undo()
	elseif pending == "apply" then
		Stack.Apply()
	elseif pending == "relink" then
		Stack.Relink()
	end
	local waiting = Stack.waiting
	Stack.waiting = {}
	for spell, what in pairs(waiting) do
		if what == "undo" then
			Stack.UndoOne(spell)
		else
			Stack.ApplyOne(spell)
		end
	end
end

-- A spell landed on the bars: with auto convert on (and Apply run once), it gets its macro.
local function SlotChanged()
	if Stack.busy or Stack.queued or not ns.db.autoConvert or not ns.char.applied then
		return
	end
	Stack.queued = true
	C_Timer.After(0.5, function()
		Stack.queued = nil
		if not Stack.busy and ns.db.autoConvert and ns.char.applied then
			Stack.Apply()
		end
	end)
end

-- At login.
function Stack.Setup()
	ns.On("PLAYER_REGEN_ENABLED", AfterCombat)
	ns.On("ACTIONBAR_SLOT_CHANGED", SlotChanged)
end
