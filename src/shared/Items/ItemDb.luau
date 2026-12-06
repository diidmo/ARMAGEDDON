--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	ItemDb – builds and validates the item definition database (P2.1). Pure Luau, unit-tested.

	ItemDb.build(raw) -> (db, errors)
	  raw = { Items, Stats, Bases, Affixes, Uniques } (Config/Items modules or test fixtures)
	  Every definition is checked: stable ids, known types/categories/stats/operations, valid
	  item levels, positive weights and precisions, roll ranges (min <= max, damage min range
	  below max range), ordinary affix tiers 5–1 (never 0), unique tiers 5–0, no wings.
	  An invalid definition is reported in `errors` and left out of the db.
	ItemDb.default() -> db   the validated live database (errors abort: CI catches them).

	Built records copy what they need and are frozen; item instances only store ids, so no item
	shares mutable data with a definition or with another item.
]]

local ItemsConfig = if script
	then require(script.Parent.Parent.Config.Items.Items)
	else require("../Config/Items/Items")
local StatsConfig = if script
	then require(script.Parent.Parent.Config.Items.Stats)
	else require("../Config/Items/Stats")
local BasesData = if script then require(script.Parent.Parent.Config.Items.Bases) else require("../Config/Items/Bases")
local AffixData = if script
	then require(script.Parent.Parent.Config.Items.Affixes)
	else require("../Config/Items/Affixes")
local UniqueData = if script
	then require(script.Parent.Parent.Config.Items.Uniques)
	else require("../Config/Items/Uniques")

export type StatRoll = { stat: string, op: string, scope: string, min: number, max: number, precision: number }
export type Implicit = { id: string, text: string, stats: { StatRoll } }

export type Base = {
	id: string,
	name: string,
	type: string,
	category: string,
	class: string,
	slots: { string },
	hands: number?,
	level: number,
	str: number,
	dex: number,
	int: number,
	minItemLevel: number,
	weight: number,
	damage: { [string]: { number } }?,
	attacksPerSecond: number?,
	critChance: number?,
	armour: number?,
	evasion: number?,
	blockChance: number?,
	implicits: { Implicit },
	implicitById: { [string]: Implicit },
	tags: { [string]: boolean },
	tagList: { string },
	visual: { [string]: any },
}

export type Affix = {
	id: string, -- tier affix id, e.g. LocalPhysicalPct_T3
	familyId: string,
	kind: string,
	group: string,
	conflicts: { [string]: boolean },
	text: string,
	name: string,
	categories: { [string]: boolean },
	requireTags: { string }?,
	excludeTags: { string }?,
	modTags: { string },
	tier: number,
	ilvl: number,
	weight: number,
	stats: { StatRoll },
}

export type Unique = {
	id: string,
	name: string,
	baseId: string,
	tier: number,
	minItemLevel: number,
	mods: { Implicit },
	modById: { [string]: Implicit },
	mechanics: { string },
	flavour: string?,
}

export type Db = {
	config: any,
	stats: any,
	bases: { [string]: Base },
	baseList: { Base },
	affixes: { [string]: Affix },
	affixList: { Affix },
	familyCount: number,
	uniques: { [string]: Unique },
	uniqueList: { Unique },
}

local ItemDb = {}

local function isWhole(value: any): boolean
	return type(value) == "number" and value == value and value % 1 == 0
end

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function isId(value: any, maxLength: number): boolean
	return type(value) == "string" and #value >= 1 and #value <= maxLength and string.match(value, "^[%w_]+$") ~= nil
end

local function inItemLevel(config: any, value: any): boolean
	return isWhole(value) and value >= config.MinItemLevel and value <= config.MaxItemLevel
end

-- Checks one stat roll spec. `localTargets` = set of local calculation targets.
local function checkRoll(raw: any, roll: any, where: string, errors: { string }, needRange: boolean): boolean
	local stats = raw.Stats
	if type(roll) ~= "table" then
		table.insert(errors, where .. ": stat entry is not a table")
		return false
	end
	local def = stats.Defs[roll.stat]
	if not def then
		table.insert(errors, where .. ": unknown stat " .. tostring(roll.stat))
		return false
	end
	if table.find(stats.Operations, roll.op) == nil then
		table.insert(errors, where .. ": unknown operation " .. tostring(roll.op))
		return false
	end
	if roll.scope ~= "Local" and roll.scope ~= "Global" then
		table.insert(errors, where .. ": scope must be Local or Global")
		return false
	end
	if roll.scope == "Local" and not def.localTarget then
		table.insert(errors, where .. ": stat " .. roll.stat .. " cannot be local")
		return false
	end
	if not isFinite(roll.precision) or roll.precision <= 0 then
		table.insert(errors, where .. ": precision must be > 0")
		return false
	end
	if needRange then
		if not isFinite(roll.min) or not isFinite(roll.max) or roll.min > roll.max then
			table.insert(errors, where .. ": invalid roll range")
			return false
		end
	end
	return true
end

-- Damage pairs (xDamageMin / xDamageMax in one modifier): the min range must lie below the
-- max range so every roll keeps min <= max.
local function checkPairs(statsList: { any }, ranges: { { number } }, where: string, errors: { string }): boolean
	for index, entry in statsList do
		local prefix = string.match(entry.stat, "^(%a+)DamageMin$")
		if prefix then
			for other, otherEntry in statsList do
				if otherEntry.stat == prefix .. "DamageMax" then
					if ranges[index][2] > ranges[other][1] then
						table.insert(errors, where .. ": damage min range overlaps max range")
						return false
					end
				end
			end
		end
	end
	return true
end

local function buildImplicitList(
	raw: any,
	list: any,
	where: string,
	errors: { string }
): ({ Implicit }?, { [string]: Implicit }?)
	if type(list) ~= "table" then
		table.insert(errors, where .. ": modifier list missing")
		return nil, nil
	end
	local out: { Implicit } = {}
	local byId: { [string]: Implicit } = {}
	for _, mod in list do
		local here = where .. "." .. tostring(mod.id)
		if not isId(mod.id, raw.Items.MaxIdLengthDefinition) or byId[mod.id] then
			table.insert(errors, here .. ": missing or duplicate modifier id")
			return nil, nil
		end
		if type(mod.text) ~= "string" or type(mod.stats) ~= "table" or #mod.stats == 0 then
			table.insert(errors, here .. ": text and stats required")
			return nil, nil
		end
		local rolls: { StatRoll } = {}
		local ranges = {}
		for _, roll in mod.stats do
			if not checkRoll(raw, roll, here, errors, true) then
				return nil, nil
			end
			table.insert(rolls, table.freeze(table.clone(roll)) :: any)
			table.insert(ranges, { roll.min, roll.max })
		end
		if not checkPairs(mod.stats, ranges, here, errors) then
			return nil, nil
		end
		local record = table.freeze({ id = mod.id, text = mod.text, stats = table.freeze(rolls) })
		table.insert(out, record :: any)
		byId[mod.id] = record :: any
	end
	return out, byId
end

local function buildBase(raw: any, def: any, errors: { string }): Base?
	local config = raw.Items
	local where = "base " .. tostring(def.id)
	if not isId(def.id, config.MaxIdLengthDefinition) then
		table.insert(errors, where .. ": invalid id")
		return nil
	end
	if type(def.name) ~= "string" or #def.name == 0 then
		table.insert(errors, where .. ": missing name")
		return nil
	end
	local typeDef = config.Types[def.type]
	if not typeDef then
		table.insert(errors, where .. ": unknown equipment type " .. tostring(def.type))
		return nil
	end
	local category = config.Categories[typeDef.category]
	if not category then
		table.insert(errors, where .. ": type has unknown category")
		return nil
	end
	for _, slot in typeDef.slots do
		if table.find(config.EquipmentSlots, slot) == nil then
			table.insert(errors, where .. ": invalid slot " .. tostring(slot))
			return nil
		end
	end
	if not (isWhole(def.level) and def.level >= 1 and def.level <= 255) then
		table.insert(errors, where .. ": required level must be 1-255")
		return nil
	end
	for _, key in { "str", "dex", "int" } do
		if not (isWhole(def[key]) and def[key] >= 0) then
			table.insert(errors, where .. ": attribute requirement " .. key .. " must be a whole number >= 0")
			return nil
		end
	end
	if not inItemLevel(config, def.minItemLevel) then
		table.insert(errors, where .. ": minItemLevel out of range")
		return nil
	end
	if not (isFinite(def.weight) and def.weight > 0) then
		table.insert(errors, where .. ": weight must be > 0")
		return nil
	end
	local damage = nil
	if category.class == "Weapon" then
		if type(def.damage) ~= "table" or not isFinite(def.attacksPerSecond) or def.attacksPerSecond <= 0 then
			table.insert(errors, where .. ": weapons need damage and attacksPerSecond")
			return nil
		end
		if not isFinite(def.critChance) or def.critChance < 0 or def.critChance > 1 then
			table.insert(errors, where .. ": critChance must be 0-1")
			return nil
		end
		damage = {}
		for damageType, range in def.damage do
			if table.find(raw.Stats.DamageTypes, damageType) == nil then
				table.insert(errors, where .. ": unknown damage type " .. tostring(damageType))
				return nil
			end
			if
				type(range) ~= "table"
				or not isFinite(range[1])
				or not isFinite(range[2])
				or range[1] < 0
				or range[1] > range[2]
			then
				table.insert(errors, where .. ": invalid damage range")
				return nil
			end
			damage[damageType] = table.freeze({ range[1], range[2] })
		end
	end
	for _, key in { "armour", "evasion", "blockChance" } do
		if def[key] ~= nil and not (isFinite(def[key]) and def[key] >= 0) then
			table.insert(errors, where .. ": " .. key .. " must be >= 0")
			return nil
		end
	end
	if type(def.tags) ~= "table" then
		table.insert(errors, where .. ": tags missing")
		return nil
	end
	local tagSet = {}
	for _, tag in def.tags do
		if tag == "Wings" then
			table.insert(errors, where .. ": wings are not ordinary items")
			return nil
		end
		tagSet[tag] = true
	end
	local implicits, implicitById = buildImplicitList(raw, def.implicits or {}, where .. " implicit", errors)
	if not implicits or not implicitById then
		return nil
	end
	local visual = {}
	for key, value in def.visual or {} do
		if type(value) ~= "string" and type(value) ~= "table" then
			table.insert(errors, where .. ": visual." .. key .. " must be a string or table")
			return nil
		end
		visual[key] = value
	end
	return table.freeze({
		id = def.id,
		name = def.name,
		type = def.type,
		category = typeDef.category,
		class = category.class,
		slots = table.freeze(table.clone(typeDef.slots)),
		hands = typeDef.hands,
		level = def.level,
		str = def.str,
		dex = def.dex,
		int = def.int,
		minItemLevel = def.minItemLevel,
		weight = def.weight,
		damage = if damage then table.freeze(damage) else nil,
		attacksPerSecond = def.attacksPerSecond,
		critChance = def.critChance,
		armour = def.armour,
		evasion = def.evasion,
		blockChance = def.blockChance,
		implicits = table.freeze(implicits),
		implicitById = table.freeze(implicitById),
		tags = table.freeze(tagSet),
		tagList = table.freeze(table.clone(def.tags)),
		visual = table.freeze(visual),
	}) :: any
end

local function buildFamily(raw: any, def: any, db: any, errors: { string })
	local config = raw.Items
	local where = "affix family " .. tostring(def.id)
	if not isId(def.id, config.MaxIdLengthDefinition - 3) then
		table.insert(errors, where .. ": invalid id")
		return
	end
	if def.kind ~= "Prefix" and def.kind ~= "Suffix" then
		table.insert(errors, where .. ": kind must be Prefix or Suffix")
		return
	end
	-- Several families may share one group on purpose (they then exclude each other).
	local group = def.group or def.id
	if type(def.text) ~= "string" or type(def.name) ~= "string" then
		table.insert(errors, where .. ": text and name required")
		return
	end
	if type(def.categories) ~= "table" or #def.categories == 0 then
		table.insert(errors, where .. ": categories required")
		return
	end
	local categories = {}
	for _, category in def.categories do
		if not config.Categories[category] then
			table.insert(errors, where .. ": unknown category " .. tostring(category))
			return
		end
		categories[category] = true
	end
	if type(def.stats) ~= "table" or #def.stats == 0 then
		table.insert(errors, where .. ": stats required")
		return
	end
	for _, spec in def.stats do
		if not checkRoll(raw, spec, where, errors, false) then
			return
		end
	end
	if type(def.tiers) ~= "table" or #def.tiers == 0 then
		table.insert(errors, where .. ": tiers required")
		return
	end
	local conflicts = {}
	for _, other in def.conflicts or {} do
		conflicts[other] = true
	end
	local seenTiers = {}
	local tierLevels = {}
	for _, tierDef in def.tiers do
		local tier = tierDef.tier
		if not (isWhole(tier) and tier >= config.MinAffixTier and tier <= config.MaxAffixTier) then
			table.insert(errors, where .. ": ordinary affix tiers are 5-1 (T0 is reserved), got " .. tostring(tier))
			return
		end
		if seenTiers[tier] then
			table.insert(errors, where .. ": duplicate tier " .. tier)
			return
		end
		seenTiers[tier] = true
		if not inItemLevel(config, tierDef.ilvl) then
			table.insert(errors, where .. " T" .. tier .. ": ilvl out of range")
			return
		end
		tierLevels[tier] = tierDef.ilvl
		if not (isFinite(tierDef.weight) and tierDef.weight > 0) then
			table.insert(errors, where .. " T" .. tier .. ": weight must be > 0")
			return
		end
		if type(tierDef.rolls) ~= "table" or #tierDef.rolls ~= #def.stats then
			table.insert(errors, where .. " T" .. tier .. ": one roll range per stat required")
			return
		end
		local rolls: { StatRoll } = {}
		for index, range in tierDef.rolls do
			local spec = def.stats[index]
			if type(range) ~= "table" or not isFinite(range[1]) or not isFinite(range[2]) or range[1] > range[2] then
				table.insert(errors, where .. " T" .. tier .. ": invalid roll range")
				return
			end
			table.insert(
				rolls,
				table.freeze({
					stat = spec.stat,
					op = spec.op,
					scope = spec.scope,
					precision = spec.precision,
					min = range[1],
					max = range[2],
				}) :: any
			)
		end
		if not checkPairs(def.stats, tierDef.rolls, where .. " T" .. tier, errors) then
			return
		end
		local id = def.id .. "_T" .. tier
		local affix: Affix = table.freeze({
			id = id,
			familyId = def.id,
			kind = def.kind,
			group = group,
			conflicts = table.freeze(table.clone(conflicts)),
			text = def.text,
			name = def.name,
			categories = table.freeze(table.clone(categories)),
			requireTags = if def.requireTags then table.freeze(table.clone(def.requireTags)) else nil,
			excludeTags = if def.excludeTags then table.freeze(table.clone(def.excludeTags)) else nil,
			modTags = table.freeze(table.clone(def.modTags or {})),
			tier = tier,
			ilvl = tierDef.ilvl,
			weight = tierDef.weight,
			stats = table.freeze(rolls),
		}) :: any
		db.affixes[id] = affix
		table.insert(db.affixList, affix)
	end
	-- Higher tiers never unlock below lower tiers of the same family.
	for tier = config.MinAffixTier, config.MaxAffixTier - 1 do
		local higher, lower = tierLevels[tier], tierLevels[tier + 1]
		if higher and lower and higher < lower then
			table.insert(errors, where .. ": T" .. tier .. " unlocks before T" .. (tier + 1))
		end
	end
	db.familyCount += 1
end

local function buildUnique(raw: any, def: any, db: any, errors: { string }): Unique?
	local config = raw.Items
	local where = "unique " .. tostring(def.id)
	if not isId(def.id, config.MaxIdLengthDefinition) then
		table.insert(errors, where .. ": invalid id")
		return nil
	end
	if type(def.name) ~= "string" or #def.name == 0 or #def.name > config.MaxNameLength then
		table.insert(errors, where .. ": invalid name")
		return nil
	end
	if not db.bases[def.baseId] then
		table.insert(errors, where .. ": unknown base " .. tostring(def.baseId))
		return nil
	end
	if not (isWhole(def.tier) and def.tier >= config.MinUniqueTier and def.tier <= config.MaxUniqueTier) then
		table.insert(errors, where .. ": unique tier must be 5-0")
		return nil
	end
	if not inItemLevel(config, def.minItemLevel) then
		table.insert(errors, where .. ": minItemLevel out of range")
		return nil
	end
	local mods, modById = buildImplicitList(raw, def.mods, where, errors)
	if not mods or not modById then
		return nil
	end
	return table.freeze({
		id = def.id,
		name = def.name,
		baseId = def.baseId,
		tier = def.tier,
		minItemLevel = def.minItemLevel,
		mods = table.freeze(mods),
		modById = table.freeze(modById),
		mechanics = table.freeze(table.clone(def.mechanics or {})),
		flavour = def.flavour,
	}) :: any
end

function ItemDb.build(raw: any): (Db, { string })
	local errors: { string } = {}
	local db = {
		config = raw.Items,
		stats = raw.Stats,
		bases = {},
		baseList = {},
		affixes = {},
		affixList = {},
		familyCount = 0,
		uniques = {},
		uniqueList = {},
	}
	for _, def in raw.Bases do
		local base = buildBase(raw, def, errors)
		if base then
			if db.bases[base.id] then
				table.insert(errors, "base " .. base.id .. ": duplicate id")
			else
				db.bases[base.id] = base
				table.insert(db.baseList, base)
			end
		end
	end
	local familyIds = {}
	for _, def in raw.Affixes do
		if familyIds[def.id] then
			table.insert(errors, "affix family " .. tostring(def.id) .. ": duplicate id")
		else
			familyIds[def.id] = true
			buildFamily(raw, def, db, errors)
		end
	end
	for _, def in raw.Uniques do
		local unique = buildUnique(raw, def, db, errors)
		if unique then
			if db.uniques[unique.id] then
				table.insert(errors, "unique " .. unique.id .. ": duplicate id")
			else
				db.uniques[unique.id] = unique
				table.insert(db.uniqueList, unique)
			end
		end
	end
	return db :: any, errors
end

ItemDb.Raw = table.freeze({
	Items = ItemsConfig,
	Stats = StatsConfig,
	Bases = BasesData,
	Affixes = AffixData,
	Uniques = UniqueData,
})

local cached: Db? = nil

function ItemDb.default(): Db
	if cached then
		return cached
	end
	local db, errors = ItemDb.build(ItemDb.Raw)
	if #errors > 0 then
		error("ItemDb: invalid item definitions:\n" .. table.concat(errors, "\n"))
	end
	cached = db
	return db
end

return ItemDb
