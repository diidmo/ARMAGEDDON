--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	ItemCalc – local item statistics, global modifier contributions and requirements (P2.1).
	Pure Luau, unit-tested. Always calculated from validated item data and the definitions –
	never from client-provided totals.

	LOCAL CALCULATION ORDER (per value, e.g. weapon Physical min damage, Armour):
	  1. base value                      (item base definition)
	  2. quality                         base × (1 + quality%) – only for the category's quality
	                                     targets (weapons: physical damage; armour pieces and
	                                     shields: Armour and Evasion). Quality never scales
	                                     flat added values, explicit modifiers or unique mechanics.
	  3. local flat modifiers            + Σ flat
	  4. local increased / reduced       × (1 + Σ increased − Σ reduced)   (additive group)
	  5. local more / less               × Π (1 + more) × Π (1 − less)
	  6. rounding (presentation)         damage, Armour, Evasion: nearest whole number;
	                                     attacks per second: 0.01; crit chance: 0.0001 (0.01%)
	So: final = round(((base × (1 + q)) + flat) × (1 + inc) × more).
	Local modifiers stop here; they are never added to `global` (no modifier counts twice).
	Attacks per second and crit chance: base × (1 + Σ increased local) × more (no quality).
	Block chance (points): base + Σ flat local.

	GLOBAL modifiers are returned per stat as accumulators for the future character stat
	aggregation (StatAggregator, P2.9). They are NOT applied to combat in P2.1.
]]

local ModifierMath = if script then require(script.Parent.ModifierMath) else require("./ModifierMath")

local ItemCalc = {}

export type Contribution = { stat: string, op: string, value: number, scope: string, source: string }

-- Every modifier on the item with its rolled value: { stat, op, scope, value, source }.
function ItemCalc.contributions(db: any, item: any): { Contribution }
	local list: { Contribution } = {}
	local base = db.bases[item.baseId]
	local function addAll(rollDefs: { any }, values: { number }, source: string)
		for index, def in rollDefs do
			table.insert(
				list,
				{ stat = def.stat, op = def.op, scope = def.scope, value = values[index], source = source }
			)
		end
	end
	for _, entry in item.implicits or {} do
		local implicit = base and base.implicitById[entry.id]
		if implicit then
			addAll(implicit.stats, entry.values, "Implicit")
		end
	end
	for _, key in { "prefixes", "suffixes" } do
		for _, entry in item[key] or {} do
			local affix = db.affixes[entry.id]
			if affix then
				addAll(affix.stats, entry.values, if key == "prefixes" then "Prefix" else "Suffix")
			end
		end
	end
	if item.uniqueId then
		local unique = db.uniques[item.uniqueId]
		for _, entry in item.uniqueMods or {} do
			local mod = unique and unique.modById[entry.id]
			if mod then
				addAll(mod.stats, entry.values, "Unique")
			end
		end
	end
	return list
end

local function round(value: number): number
	return math.floor(value + 0.5)
end

function ItemCalc.compute(db: any, item: any): { [string]: any }
	local base = db.bases[item.baseId]
	assert(base, "ItemCalc: unknown base")
	local category = db.config.Categories[base.category]
	local quality = (item.quality or 0) / 100
	local qualityTargets = {}
	for _, target in category.quality do
		qualityTargets[target] = true
	end

	local localAcc: { [string]: ModifierMath.Accumulator } = {}
	local function acc(key: string): ModifierMath.Accumulator
		local existing = localAcc[key]
		if existing then
			return existing
		end
		local created = ModifierMath.new()
		localAcc[key] = created
		return created
	end
	local global: { [string]: ModifierMath.Accumulator } = {}
	local globalList = {}

	for _, mod in ItemCalc.contributions(db, item) do
		if mod.scope == "Local" then
			local typeKey, bound = string.match(mod.stat, "^(%a+)Damage(M%a%a)$")
			if typeKey and (bound == "Min" or bound == "Max") then
				ModifierMath.add(acc(typeKey .. bound), mod.op, mod.value)
			elseif string.match(mod.stat, "^%a+Damage$") then
				local key = string.match(mod.stat, "^(%a+)Damage$") :: string
				ModifierMath.add(acc(key .. "Min"), mod.op, mod.value)
				ModifierMath.add(acc(key .. "Max"), mod.op, mod.value)
			else
				ModifierMath.add(acc(mod.stat), mod.op, mod.value)
			end
		else
			local target = global[mod.stat]
			if not target then
				target = ModifierMath.new()
				global[mod.stat] = target
			end
			ModifierMath.add(target, mod.op, mod.value)
			table.insert(globalList, mod)
		end
	end

	local result: { [string]: any } = { global = global, globalList = globalList }

	if category.class == "Weapon" then
		local damage = {}
		local totalAverage, elementalAverage = 0, 0
		for _, damageType in db.stats.DamageTypes do
			local key = string.lower(damageType)
			local range = base.damage and base.damage[damageType]
			local baseMin = if range then range[1] else 0
			local baseMax = if range then range[2] else 0
			if damageType == "Physical" and qualityTargets.physical then
				baseMin *= 1 + quality
				baseMax *= 1 + quality
			end
			local minAcc, maxAcc = localAcc[key .. "Min"], localAcc[key .. "Max"]
			local low = if minAcc then ModifierMath.apply(baseMin, minAcc) else baseMin
			local high = if maxAcc then ModifierMath.apply(baseMax, maxAcc) else baseMax
			low, high = round(low), round(high)
			if high > 0 then
				damage[damageType] = { math.min(low, high), high }
				local average = (math.min(low, high) + high) / 2
				totalAverage += average
				if table.find(db.stats.ElementalTypes, damageType) then
					elementalAverage += average
				end
			end
		end
		local speedAcc = localAcc.attackSpeed or ModifierMath.new()
		local critAcc = localAcc.critChance or ModifierMath.new()
		local aps = ModifierMath.roundTo(base.attacksPerSecond * ModifierMath.multiplier(speedAcc), 0.01)
		local crit = ModifierMath.roundTo(base.critChance * ModifierMath.multiplier(critAcc), 0.0001)
		result.damage = damage
		result.attacksPerSecond = aps
		result.critChance = crit
		local physical = damage.Physical
		result.physicalDps = if physical then ModifierMath.roundTo((physical[1] + physical[2]) / 2 * aps, 0.1) else 0
		result.elementalDps = ModifierMath.roundTo(elementalAverage * aps, 0.1)
		result.totalDps = ModifierMath.roundTo(totalAverage * aps, 0.1)
	end

	for _, key in { "armour", "evasion" } do
		local baseValue = base[key] or 0
		local localMods = localAcc[key]
		if baseValue > 0 or localMods then
			if qualityTargets[key] then
				baseValue *= 1 + quality
			end
			result[key] = round(if localMods then ModifierMath.apply(baseValue, localMods) else baseValue)
		end
	end
	if base.blockChance or localAcc.blockChance then
		local blockAcc = localAcc.blockChance
		result.blockChance = (base.blockChance or 0) + (if blockAcc then blockAcc.flat else 0)
	end
	return result
end

-- Equipment requirements. Item level alone never sets the requirement.
function ItemCalc.requirements(db: any, item: any): { level: number, str: number, dex: number, int: number }
	local base = db.bases[item.baseId]
	local level = base.level
	local highest = 0
	for _, key in { "prefixes", "suffixes" } do
		for _, entry in item[key] or {} do
			local affix = db.affixes[entry.id]
			if affix and affix.ilvl > highest then
				highest = affix.ilvl
			end
		end
	end
	level = math.max(level, math.floor(highest * db.config.AffixLevelRequirementFactor))
	return { level = math.min(255, level), str = base.str, dex = base.dex, int = base.int }
end

return ItemCalc
