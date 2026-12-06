--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	ItemGen – server-authoritative weighted item generation (P2.1). Pure Luau, unit-tested.
	Only the server calls generate(); clients never choose ids, rarity, affixes, tiers or rolls.

	generate(db, params, rng, ids) -> (item?, info | errorMessage)
	  params.itemLevel   1–255 (required)
	  params.category    optional equipment category filter
	  params.typeId      optional equipment type filter
	  params.baseId      optional forced base (must be eligible at the item level)
	  params.rarity      optional forced rarity; otherwise rolled from rarity weights
	  params.quality     optional whole percent 0–20 (default 0)
	  params.origin      "Dev" | "Drop" | "Test" (default "Test")
	  params.context     GenerationContext – the defined hook for future loot tables, monster
	                     rarity, area modifiers and item rarity bonuses (see below)
	  rng                Rng source (Rng.seeded in tests, Rng.fromRandom on the server)
	  ids                ItemIds source

	GenerationContext (all optional):
	  rarityWeights          replaces Config DefaultRarityWeights { Normal, Magic, Rare }
	  increasedRarity        e.g. 0.5 = +50%: Magic weight × 1.5, Rare weight × 1.5
	  tierWeightMultipliers  { [tier] = multiplier } applied to affix tier weights
	  baseWeightMultipliers  { [baseId] = multiplier } applied to base spawn weights

	Rules: base eligibility (minItemLevel <= item level, filters), affix eligibility
	(kind capacity, category, required/excluded tags, tier ilvl <= item level, modifier group
	not taken, no conflicts), weighted selection, category-specific rare capacity, roll ranges
	and precision. No retry loops: every pick draws from the list of currently eligible affixes;
	when that list is empty the item simply stops (info.exhausted = true).
]]

local ItemNames = if script then require(script.Parent.ItemNames) else require("./ItemNames")
local ModifierMath = if script then require(script.Parent.ModifierMath) else require("./ModifierMath")
local Rng = if script then require(script.Parent.Rng) else require("./Rng")

export type Roll = { id: string, values: { number } }
export type Item = {
	schema: number,
	id: string,
	baseId: string,
	rarity: string,
	itemLevel: number,
	quality: number,
	origin: string,
	implicits: { Roll },
	prefixes: { Roll },
	suffixes: { Roll },
	uniqueId: string?,
	uniqueMods: { Roll }?,
	name: string?,
}

local ItemGen = {}

-- One value within [min, max] on the precision grid.
function ItemGen.rollValue(rng: any, min: number, max: number, precision: number): number
	local steps = math.floor((max - min) / precision + 1e-9)
	local value = min + rng.int(0, math.max(0, steps)) * precision
	return ModifierMath.roundTo(math.min(max, value), precision)
end

function ItemGen.rollStats(rng: any, stats: { any }): { number }
	local values = {}
	for _, roll in stats do
		table.insert(values, ItemGen.rollValue(rng, roll.min, roll.max, roll.precision))
	end
	return values
end

local function matchesFilter(base: any, params: any): boolean
	if params.category and base.category ~= params.category then
		return false
	end
	if params.typeId and base.type ~= params.typeId then
		return false
	end
	return true
end

function ItemGen.eligibleBases(db: any, itemLevel: number, params: any?): { any }
	local list = {}
	for _, base in db.baseList do
		if base.minItemLevel <= itemLevel and matchesFilter(base, params or {}) then
			table.insert(list, base)
		end
	end
	return list
end

local function hasAnyTag(base: any, tags: { string }): boolean
	for _, tag in tags do
		if base.tags[tag] then
			return true
		end
	end
	return false
end

-- chosen = affix records already on the item.
function ItemGen.isAffixEligible(base: any, itemLevel: number, affix: any, chosen: { any }): boolean
	if affix.ilvl > itemLevel or not affix.categories[base.category] then
		return false
	end
	if affix.requireTags and not hasAnyTag(base, affix.requireTags) then
		return false
	end
	if affix.excludeTags and hasAnyTag(base, affix.excludeTags) then
		return false
	end
	for _, other in chosen do
		if other.group == affix.group or other.familyId == affix.familyId then
			return false
		end
		if affix.conflicts[other.group] or other.conflicts[affix.group] then
			return false
		end
	end
	return true
end

-- Every affix (all tiers) currently eligible for the given kinds.
function ItemGen.affixPool(
	db: any,
	base: any,
	itemLevel: number,
	chosen: { any },
	kinds: { [string]: boolean }
): { any }
	local pool = {}
	for _, affix in db.affixList do
		if kinds[affix.kind] and ItemGen.isAffixEligible(base, itemLevel, affix, chosen) then
			table.insert(pool, affix)
		end
	end
	return pool
end

function ItemGen.capacity(db: any, base: any, rarity: string): (number, number)
	local config = db.config
	if rarity == "Magic" then
		return config.Magic.MaxPrefixes, config.Magic.MaxSuffixes
	elseif rarity == "Rare" then
		local category = config.Categories[base.category]
		return category.prefixes, category.suffixes
	end
	return 0, 0
end

local function rollRarity(db: any, context: any, rng: any): string
	local weights = context.rarityWeights or db.config.DefaultRarityWeights
	local bonus = 1 + math.max(0, context.increasedRarity or 0)
	local order = { "Normal", "Magic", "Rare" }
	local list = {
		weights.Normal or 0,
		(weights.Magic or 0) * bonus,
		(weights.Rare or 0) * bonus,
	}
	local index = Rng.weightedIndex(rng, list)
	return order[index or 1]
end

local function pickAffixes(db: any, base: any, itemLevel: number, rarity: string, context: any, rng: any)
	local maxPrefixes, maxSuffixes = ItemGen.capacity(db, base, rarity)
	local total = maxPrefixes + maxSuffixes
	local count = 0
	if rarity == "Magic" then
		count = if rng.number() < db.config.Magic.TwoAffixChance then 2 else 1
	elseif rarity == "Rare" then
		local options, weights = {}, {}
		local low = math.min(db.config.Rare.MinAffixes, total)
		for n = low, total do
			table.insert(options, n)
			table.insert(weights, db.config.Rare.CountWeights[n] or 0)
		end
		count = options[Rng.weightedIndex(rng, weights) or 1] or low
	end
	local chosen = {}
	local prefixes, suffixes = {}, {}
	local exhausted = false
	local tierMultipliers = context.tierWeightMultipliers or {}
	for _ = 1, count do
		local kinds = { Prefix = #prefixes < maxPrefixes, Suffix = #suffixes < maxSuffixes }
		local pool = ItemGen.affixPool(db, base, itemLevel, chosen, kinds)
		local weights = {}
		for _, affix in pool do
			table.insert(weights, affix.weight * (tierMultipliers[affix.tier] or 1))
		end
		local index = Rng.weightedIndex(rng, weights)
		if not index then
			exhausted = true
			break
		end
		local affix = pool[index]
		table.insert(chosen, affix)
		local entry = { id = affix.id, values = ItemGen.rollStats(rng, affix.stats) }
		table.insert(if affix.kind == "Prefix" then prefixes else suffixes, entry)
	end
	return prefixes, suffixes, exhausted, count
end

local function rollImplicits(base: any, rng: any): { Roll }
	local list = {}
	for _, implicit in base.implicits do
		table.insert(list, { id = implicit.id, values = ItemGen.rollStats(rng, implicit.stats) })
	end
	return list
end

local function pickBase(db: any, params: any, itemLevel: number, rng: any): (any?, string?)
	if params.baseId ~= nil then
		local base = db.bases[params.baseId]
		if not base then
			return nil, "unknown base " .. tostring(params.baseId)
		end
		if base.minItemLevel > itemLevel then
			return nil, string.format("%s needs item level %d or higher", base.name, base.minItemLevel)
		end
		if not matchesFilter(base, params) then
			return nil, "base does not match the category / type filter"
		end
		return base, nil
	end
	local eligible = ItemGen.eligibleBases(db, itemLevel, params)
	if #eligible == 0 then
		return nil, "no eligible base at item level " .. itemLevel
	end
	local multipliers = (params.context and params.context.baseWeightMultipliers) or {}
	local weights = {}
	for _, base in eligible do
		table.insert(weights, base.weight * (multipliers[base.id] or 1))
	end
	local index = Rng.weightedIndex(rng, weights)
	if not index then
		return nil, "no base with positive weight"
	end
	return eligible[index], nil
end

function ItemGen.generate(db: any, params: any, rng: any, ids: any): (Item?, any)
	local config = db.config
	local itemLevel = params.itemLevel
	if
		type(itemLevel) ~= "number"
		or itemLevel % 1 ~= 0
		or itemLevel < config.MinItemLevel
		or itemLevel > config.MaxItemLevel
	then
		return nil, "item level must be a whole number 1-255"
	end
	local quality = params.quality or 0
	if
		type(quality) ~= "number"
		or quality % 1 ~= 0
		or quality < config.Quality.Min
		or quality > config.Quality.Max
	then
		return nil, "quality must be a whole number 0-20"
	end
	local origin = params.origin or "Test"
	if table.find(config.Origins, origin) == nil then
		return nil, "unknown origin"
	end
	local context = params.context or {}
	local rarity = params.rarity
	if rarity ~= nil and table.find(config.Rarities, rarity) == nil then
		return nil, "unknown rarity " .. tostring(rarity)
	end

	-- Uniques: forced only (no unique drop pools in P2.1).
	if rarity == "Unique" then
		local candidates = {}
		for _, unique in db.uniqueList do
			local base = db.bases[unique.baseId]
			local fits = unique.minItemLevel <= itemLevel
				and base.minItemLevel <= itemLevel
				and (params.uniqueId == nil or params.uniqueId == unique.id)
				and (params.baseId == nil or params.baseId == unique.baseId)
				and matchesFilter(base, params)
			if fits then
				table.insert(candidates, unique)
			end
		end
		if #candidates == 0 then
			return nil, "no unique definition matches these parameters"
		end
		local unique = candidates[rng.int(1, #candidates)]
		local base = db.bases[unique.baseId]
		local mods = {}
		for _, mod in unique.mods do
			table.insert(mods, { id = mod.id, values = ItemGen.rollStats(rng, mod.stats) })
		end
		local item: Item = {
			schema = config.SchemaVersion,
			id = ids.next(),
			baseId = base.id,
			rarity = "Unique",
			itemLevel = itemLevel,
			quality = quality,
			origin = origin,
			implicits = rollImplicits(base, rng),
			prefixes = {},
			suffixes = {},
			uniqueId = unique.id,
			uniqueMods = mods,
		}
		return item, { exhausted = false, requested = 0 }
	end

	local base, problem = pickBase(db, params, itemLevel, rng)
	if not base then
		return nil, problem
	end
	rarity = rarity or rollRarity(db, context, rng)
	local prefixes, suffixes, exhausted, requested = pickAffixes(db, base, itemLevel, rarity, context, rng)
	if (rarity == "Magic" or rarity == "Rare") and #prefixes + #suffixes == 0 then
		-- Nothing at all can roll (exhausted pool): fall back to a Normal item instead of looping.
		rarity = "Normal"
	end
	local item: Item = {
		schema = config.SchemaVersion,
		id = ids.next(),
		baseId = base.id,
		rarity = rarity,
		itemLevel = itemLevel,
		quality = quality,
		origin = origin,
		implicits = rollImplicits(base, rng),
		prefixes = prefixes,
		suffixes = suffixes,
	}
	if rarity == "Rare" then
		item.name = ItemNames.rareName(config, base.class, rng)
	end
	return item, { exhausted = exhausted, requested = requested }
end

return ItemGen
