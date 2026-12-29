-- MacroStack: chains and macro text. Pure logic, no game calls.
--
-- A chain is a target order: { name = "..." or nil, kind = "harm" | "help" | "any", steps = { unit, ... } }.
-- dead = true on a chain leaves "nodead" out (the dead count too).
-- A step is a unit ("mouseover", "target", "targettarget", "focus", "focustarget", "pet", "player")
-- or "plain" (no condition: what the game does with a bare spell).
-- Build() writes the macro for a spell on a chain; Parse() reads a hand-written macro back.

local _, ns = ...

local Chains = {}
ns.Chains = Chains

-- The longest macro the game takes, in bytes.
Chains.MAX_BODY = 255
-- The longest macro name, in bytes.
Chains.MAX_NAME = 16
-- The most steps a chain may have.
Chains.MAX_STEPS = 5

-- Every step a chain may use, in the order the menus show them.
Chains.UNITS = { "mouseover", "target", "targettarget", "focus", "focustarget", "pet", "player", "plain" }
local IS_UNIT = {}
for _, unit in ipairs(Chains.UNITS) do
	IS_UNIT[unit] = true
end

-- The kinds a chain may be: enemies only, friends only, or whoever is there.
Chains.KINDS = { "harm", "help", "any" }

-- The chains a new player starts with. "enemy" and "friend" are the defaults for harmful and
-- helpful spells.
function Chains.Defaults()
	return {
		enemy = { kind = "harm", steps = { "mouseover", "target", "targettarget" } },
		friend = { kind = "help", steps = { "mouseover", "target", "targettarget", "player" } },
		hover = { kind = "any", steps = { "mouseover", "plain" } },
	}
end

-- The order the starting chains are listed in; chains the player made follow by name.
Chains.ORDER = { "enemy", "friend", "hover" }

-- Two starting chains of the first version, since taken out: dropped from a save that never
-- changed them.
Chains.RETIRED = {
	focus = { kind = "harm", steps = { "focus", "mouseover", "target" } },
	self = { kind = "help", steps = { "player" } },
}

-- One condition for a unit on a chain of this kind ("[@mouseover,harm,nodead]"), or nil when the
-- step makes no sense there (yourself on an enemy chain). dead = true leaves "nodead" out.
function Chains.Clause(kind, unit, dead)
	if unit == "plain" then
		return "[]"
	end
	if unit == "player" then
		return kind ~= "harm" and "[@player]" or nil
	end
	local test = kind == "harm" and "harm" or kind == "help" and "help" or "exists"
	if not dead then
		test = test .. ",nodead"
	end
	if unit == "target" then
		return "[" .. test .. "]"
	end
	return "[@" .. unit .. "," .. test .. "]"
end

-- The chain's conditions in order ("[@mouseover,harm,nodead][harm,nodead]").
-- skip (optional) = { [unit] = true } leaves steps out.
function Chains.Clauses(chain, skip)
	local out = {}
	for _, unit in ipairs(chain.steps or {}) do
		if not (skip and skip[unit]) then
			out[#out + 1] = Chains.Clause(chain.kind, unit, chain.dead)
		end
	end
	return table.concat(out)
end

-- The spell as a macro names it: "Earth Shock" or "Earth Shock(Rank 3)".
function Chains.SpellText(spell, rank)
	if type(rank) == "string" and rank ~= "" then
		return spell .. "(" .. rank .. ")"
	end
	return spell
end

-- "Earth Shock(Rank 3)" back into "Earth Shock", "Rank 3". A plain name comes back alone.
function Chains.SplitSpell(text)
	local spell, rank = text:match("^(.-)%((.+)%)$")
	if spell and spell ~= "" then
		return spell, rank
	end
	return text, nil
end

-- The "[mod:alt,@player]" in front of a friend chain, or "".
local function SelfMod(chain, mod)
	if chain.kind == "help" and (mod == "alt" or mod == "shift" or mod == "ctrl") then
		return "[mod:" .. mod .. ",@player]"
	end
	return ""
end

-- The /cast line for a spec (see Build).
function Chains.CastLine(spec)
	local main = Chains.SpellText(spec.spell, spec.rank)
	local pair = spec.pair
	if not pair then
		return "/cast " .. SelfMod(spec.chain, spec.selfMod) .. Chains.Clauses(spec.chain) .. " " .. main
	end
	-- Two spells on one button: the friendly one where a friend is, the harmful one where an
	-- enemy is, and the friendly one on yourself last when its chain ends there.
	local help, harm = spec, pair
	if spec.chain.kind == "harm" then
		help, harm = pair, spec
	end
	local helpText = Chains.SpellText(help.spell, help.rank)
	local harmText = Chains.SpellText(harm.spell, harm.rank)
	local line = "/cast " .. SelfMod(help.chain, spec.selfMod)
		.. Chains.Clauses(help.chain, { player = true, plain = true }) .. " " .. helpText
		.. "; " .. Chains.Clauses(harm.chain, { plain = true }) .. " " .. harmText
	for _, unit in ipairs(help.chain.steps or {}) do
		if unit == "player" then
			line = line .. "; [@player] " .. helpText
			break
		end
	end
	return line
end

-- The whole macro for a spec:
--   { spell = "Earth Shock", rank = nil or "Rank 3", chain = chain, stop = bool, attack = bool,
--     noTip = bool (no #showtooltip line), bareTip = bool (#showtooltip without the spell),
--     selfMod = "alt" | "shift" | "ctrl" | nil,
--     pair = nil or { spell = , rank = , chain = } }
-- Returns the text and its length in bytes.
function Chains.Build(spec)
	local lines = {}
	if not spec.noTip then
		-- Naming the spell keeps the icon and tooltip when nobody fits the chain right now.
		-- A pair always has a spell to cast, so the game picks the tooltip of the one it would use.
		lines[#lines + 1] = (spec.bareTip or spec.pair) and "#showtooltip" or "#showtooltip " .. spec.spell
	end
	if spec.stop then
		lines[#lines + 1] = "/stopcasting"
	end
	if spec.attack then
		lines[#lines + 1] = "/startattack [harm,nodead]"
	end
	lines[#lines + 1] = Chains.CastLine(spec)
	local body = table.concat(lines, "\n")
	if #body > Chains.MAX_BODY and not spec.noTip and not spec.bareTip then
		-- Too long with the spell named: the bare line is shorter.
		lines[1] = "#showtooltip"
		body = table.concat(lines, "\n")
	end
	return body, #body
end

-- The same text with the differences that do not matter taken out (case, spaces, "target=").
function Chains.Normal(body)
	local out = {}
	for line in (tostring(body) .. "\n"):gmatch("(.-)\r?\n") do
		line = line:gsub("^%s+", ""):gsub("%s+$", "")
		if line ~= "" then
			line = line:lower():gsub("target=", "@"):gsub("%s*([%[%],;])%s*", "%1"):gsub("%s+", " ")
			out[#out + 1] = line
		end
	end
	return table.concat(out, "\n")
end

-- Reads one "[...]" group: returns the step, its kind and whether it says "nodead". The kind is
-- "harm", "help", "any", or nil for yourself and plain, which fit every kind. Nil when the group
-- holds anything a chain cannot say.
local function ReadGroup(group)
	local unit, harm, help, exists, nodead
	for token in (group .. ","):gmatch("%s*(.-)%s*,") do
		token = token:lower()
		if token:match("^@") or token:match("^target=") then
			if unit then
				return nil
			end
			unit = token:gsub("^@", ""):gsub("^target=", "")
		elseif token == "harm" then
			harm = true
		elseif token == "help" then
			help = true
		elseif token == "exists" then
			exists = true
		elseif token == "nodead" then
			nodead = true
		elseif token ~= "" then -- "" is "[]" or a stray comma
			return nil
		end
	end
	if harm and help then
		return nil
	end
	if not unit and not harm and not help and not exists and not nodead then
		return "plain", nil
	end
	if unit == "player" and not harm and not help and not exists then
		return "player", nil
	end
	unit = unit or "target"
	if not IS_UNIT[unit] or unit == "plain" or unit == "player" then
		return nil
	end
	return unit, harm and "harm" or help and "help" or "any", nodead == true
end

-- Reads a hand-written macro. Returns { spell, rank, kind, steps, stop, attack, noTip } when it is
-- one spell on one target order and nothing else, or nil.
function Chains.Parse(body)
	if type(body) ~= "string" then
		return nil
	end
	local out = { noTip = true, steps = {} }
	local cast
	for line in (body .. "\n"):gmatch("(.-)\r?\n") do
		line = line:gsub("^%s+", ""):gsub("%s+$", "")
		local low = line:lower()
		if low == "#showtooltip" or low == "#show" then
			out.noTip = nil
			out.bareTip = true
		elseif low:match("^#showtooltip%s") then
			out.noTip = nil
			out.tipSpell = line:gsub("^%S+%s+", "")
		elseif low == "/stopcasting" then
			out.stop = true
		elseif low:match("^/startattack") then
			out.attack = true
		elseif low:match("^/cast%s") or low:match("^/use%s") then
			if cast or line:find(";", 1, true) then
				return nil
			end
			cast = line:gsub("^/%a+%s+", "")
		elseif line ~= "" then
			return nil
		end
	end
	if not cast then
		return nil
	end
	local rest = cast
	while true do
		local group, after = rest:match("^%[([^%]]*)%]%s*(.*)$")
		if not group then
			break
		end
		local unit, kind, nodead = ReadGroup(group)
		if not unit then
			return nil
		end
		if kind then
			-- Every condition must be of one kind, and all or none of them skip the dead.
			if (out.kind and out.kind ~= kind) or (out.kind and out.dead ~= (not nodead)) then
				return nil
			end
			out.kind = kind
			out.dead = not nodead
		end
		out.steps[#out.steps + 1] = unit
		rest = after
	end
	if #out.steps == 0 or #out.steps > Chains.MAX_STEPS or rest == "" or rest:find("[%[%]]") then
		return nil
	end
	out.kind = out.kind or "help" -- only yourself or plain: a friend chain says the same
	out.dead = out.dead or nil
	for _, unit in ipairs(out.steps) do
		if unit == "player" and out.kind == "harm" then
			return nil
		end
	end
	out.spell, out.rank = Chains.SplitSpell(rest)
	if out.tipSpell and out.tipSpell:lower() ~= out.spell:lower() then
		return nil -- the tooltip of another spell: not something a chain writes
	end
	out.tipSpell = nil
	return out
end

-- True when two step lists are the same.
local function SameSteps(a, b)
	if #a ~= #b then
		return false
	end
	for i = 1, #a do
		if a[i] ~= b[i] then
			return false
		end
	end
	return true
end

-- The key of the chain with this kind and these steps, or nil.
function Chains.Find(chains, kind, steps)
	local found
	for key, chain in pairs(chains) do
		if chain.kind == kind and SameSteps(chain.steps or {}, steps) and (not found or key < found) then
			found = key
		end
	end
	return found
end

-- The chain keys in list order: the starting ones first, then the player's own by key.
function Chains.Keys(chains)
	local keys, seen = {}, {}
	for _, key in ipairs(Chains.ORDER) do
		if chains[key] then
			keys[#keys + 1] = key
			seen[key] = true
		end
	end
	local own = {}
	for key in pairs(chains) do
		if not seen[key] then
			own[#own + 1] = key
		end
	end
	table.sort(own)
	for _, key in ipairs(own) do
		keys[#keys + 1] = key
	end
	return keys
end

-- A key no chain uses yet ("c1", "c2", ...).
function Chains.NewKey(chains)
	local n = 1
	while chains["c" .. n] do
		n = n + 1
	end
	return "c" .. n
end

-- text cut to at most max bytes without splitting a letter (UTF-8).
function Chains.Cut(text, max)
	if #text <= max then
		return text
	end
	local cut = max
	while cut > 0 do
		local byte = text:byte(cut + 1)
		if not byte or byte < 128 or byte >= 192 then
			break
		end
		cut = cut - 1
	end
	return (text:sub(1, cut):gsub("%s+$", ""))
end
