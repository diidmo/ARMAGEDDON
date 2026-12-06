--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	ItemValidate – full validation of an item instance against the definitions (P2.1).
	Pure Luau, unit-tested. Used after generation, after deserialization and by the Studio
	Item Inspector. Never trusts stored totals: only ids and rolled values are stored, and every
	value is re-checked against its definition's range and precision.

	validate(db, item) -> (ok, errors)   errors = { { code, message } }
	Codes: Structure, UnknownField, Schema, Id, Base, Rarity, ItemLevel, Quality, Origin,
	       Implicit, UnknownAffix, AffixKind, AffixEligibility, AffixTier, RollCount, RollRange,
	       RollPrecision, DuplicateGroup, Conflict, Capacity, Unique, Name
]]

local ItemIds = if script then require(script.Parent.ItemIds) else require("./ItemIds")

export type Problem = { code: string, message: string }

local ItemValidate = {}

local KNOWN_FIELDS = {
	schema = true,
	id = true,
	baseId = true,
	rarity = true,
	itemLevel = true,
	quality = true,
	origin = true,
	implicits = true,
	prefixes = true,
	suffixes = true,
	uniqueId = true,
	uniqueMods = true,
	name = true,
}

local EPSILON = 1e-6

local function isNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function isWhole(value: any): boolean
	return isNumber(value) and value % 1 == 0
end

-- Checks rolled values against roll definitions. Returns false after the first problem.
local function checkValues(rolls: { any }, values: any, where: string, add: (string, string) -> ()): boolean
	if type(values) ~= "table" or #values ~= #rolls then
		add("RollCount", where .. ": expected " .. #rolls .. " rolled values")
		return false
	end
	for index, roll in rolls do
		local value = values[index]
		if not isNumber(value) then
			add("RollRange", where .. ": value " .. index .. " is not a finite number")
			return false
		end
		if value < roll.min - EPSILON or value > roll.max + EPSILON then
			add("RollRange", string.format("%s: value %s outside %s-%s", where, tostring(value), roll.min, roll.max))
			return false
		end
		local steps = (value - roll.min) / roll.precision
		if math.abs(steps - math.floor(steps + 0.5)) > 1e-4 then
			add("RollPrecision", where .. ": value " .. tostring(value) .. " is off the precision grid")
			return false
		end
	end
	return true
end

-- A list of { id, values } entries. Returns the list or nil.
local function entryList(list: any, where: string, add: (string, string) -> ()): { any }?
	if type(list) ~= "table" then
		add("Structure", where .. " must be a list")
		return nil
	end
	local count = 0
	for key in list do
		count += 1
		if type(key) ~= "number" then
			add("Structure", where .. " must be an array")
			return nil
		end
	end
	if count ~= #list then
		add("Structure", where .. " has holes")
		return nil
	end
	for index, entry in list do
		if type(entry) ~= "table" or type(entry.id) ~= "string" or type(entry.values) ~= "table" then
			add("Structure", where .. "[" .. index .. "] must be { id, values }")
			return nil
		end
		for key in entry do
			if key ~= "id" and key ~= "values" then
				add("UnknownField", where .. "[" .. index .. "] has unknown field " .. tostring(key))
				return nil
			end
		end
	end
	return list
end

function ItemValidate.validate(db: any, item: any): (boolean, { Problem })
	local problems: { Problem } = {}
	local function add(code: string, message: string)
		table.insert(problems, { code = code, message = message })
	end
	local config = db.config
	if type(item) ~= "table" then
		add("Structure", "item is not a table")
		return false, problems
	end
	for key in item do
		if not KNOWN_FIELDS[key] then
			add("UnknownField", "unknown field " .. tostring(key))
		end
	end
	if item.schema ~= config.SchemaVersion then
		add("Schema", "unsupported schema version " .. tostring(item.schema))
	end
	if not ItemIds.isValid(item.id, config.MaxIdLength) then
		add("Id", "invalid instance id")
	end
	local base = type(item.baseId) == "string" and db.bases[item.baseId] or nil
	if not base then
		add("Base", "unknown base " .. tostring(item.baseId))
		return false, problems
	end
	if table.find(config.Rarities, item.rarity) == nil then
		add("Rarity", "unknown rarity " .. tostring(item.rarity))
		return false, problems
	end
	local itemLevel = item.itemLevel
	if not (isWhole(itemLevel) and itemLevel >= config.MinItemLevel and itemLevel <= config.MaxItemLevel) then
		add("ItemLevel", "item level must be a whole number 1-255")
		return false, problems
	end
	if itemLevel < base.minItemLevel then
		add("ItemLevel", "item level below the base's minimum " .. base.minItemLevel)
	end
	if not (isWhole(item.quality) and item.quality >= config.Quality.Min and item.quality <= config.Quality.Max) then
		add("Quality", "quality must be a whole number 0-20")
	end
	if table.find(config.Origins, item.origin) == nil then
		add("Origin", "unknown origin " .. tostring(item.origin))
	end

	-- Implicits: exactly the base's implicits, each once.
	local implicits = entryList(item.implicits, "implicits", add)
	if implicits then
		local seen = {}
		for _, entry in implicits do
			local implicit = base.implicitById[entry.id]
			if not implicit or seen[entry.id] then
				add("Implicit", "unknown or duplicate implicit " .. tostring(entry.id))
			else
				seen[entry.id] = true
				checkValues(implicit.stats, entry.values, "implicit " .. entry.id, add)
			end
		end
		for _, implicit in base.implicits do
			if not seen[implicit.id] then
				add("Implicit", "missing implicit " .. implicit.id)
			end
		end
	end

	local prefixes = entryList(item.prefixes, "prefixes", add)
	local suffixes = entryList(item.suffixes, "suffixes", add)
	if not prefixes or not suffixes then
		return false, problems
	end

	if item.rarity == "Unique" then
		if #prefixes > 0 or #suffixes > 0 then
			add("Unique", "unique items have no prefixes or suffixes")
		end
		local unique = type(item.uniqueId) == "string" and db.uniques[item.uniqueId] or nil
		if not unique then
			add("Unique", "unknown unique " .. tostring(item.uniqueId))
		else
			if unique.baseId ~= base.id then
				add("Unique", "unique does not belong to base " .. base.id)
			end
			if itemLevel < unique.minItemLevel then
				add("ItemLevel", "item level below the unique's minimum")
			end
			local mods = entryList(item.uniqueMods, "uniqueMods", add)
			if mods then
				local seen = {}
				for _, entry in mods do
					local mod = unique.modById[entry.id]
					if not mod or seen[entry.id] then
						add("Unique", "unknown or duplicate unique modifier " .. tostring(entry.id))
					else
						seen[entry.id] = true
						checkValues(mod.stats, entry.values, "unique modifier " .. entry.id, add)
					end
				end
				for _, mod in unique.mods do
					if not seen[mod.id] then
						add("Unique", "missing unique modifier " .. mod.id)
					end
				end
			end
		end
		if item.name ~= nil then
			add("Name", "unique names come from the definition")
		end
		return #problems == 0, problems
	end

	if item.uniqueId ~= nil or item.uniqueMods ~= nil then
		add("Unique", "only unique items may reference a unique definition")
	end

	-- Explicit affixes.
	local chosen = {}
	local function checkAffixes(list: { any }, kind: string)
		for _, entry in list do
			local affix = db.affixes[entry.id]
			if not affix then
				add("UnknownAffix", "unknown affix " .. tostring(entry.id))
				continue
			end
			if affix.kind ~= kind then
				add("AffixKind", affix.id .. " is a " .. affix.kind .. ", not a " .. kind)
			end
			if not affix.categories[base.category] then
				add("AffixEligibility", affix.id .. " cannot roll on " .. base.category)
			end
			local tagsOk = true
			if affix.requireTags then
				tagsOk = false
				for _, tag in affix.requireTags do
					if base.tags[tag] then
						tagsOk = true
					end
				end
			end
			for _, tag in affix.excludeTags or {} do
				if base.tags[tag] then
					tagsOk = false
				end
			end
			if not tagsOk then
				add("AffixEligibility", affix.id .. " is not allowed by the base tags")
			end
			if affix.ilvl > itemLevel then
				add(
					"AffixTier",
					string.format("%s needs item level %d (item level %d)", affix.id, affix.ilvl, itemLevel)
				)
			end
			for _, other in chosen do
				if other.group == affix.group or other.familyId == affix.familyId then
					add("DuplicateGroup", affix.id .. " repeats modifier group " .. affix.group)
				elseif affix.conflicts[other.group] or other.conflicts[affix.group] then
					add("Conflict", affix.id .. " conflicts with " .. other.id)
				end
			end
			table.insert(chosen, affix)
			checkValues(affix.stats, entry.values, "affix " .. affix.id, add)
		end
	end
	checkAffixes(prefixes, "Prefix")
	checkAffixes(suffixes, "Suffix")

	local maxPrefixes, maxSuffixes = 0, 0
	if item.rarity == "Magic" then
		maxPrefixes, maxSuffixes = config.Magic.MaxPrefixes, config.Magic.MaxSuffixes
	elseif item.rarity == "Rare" then
		local category = config.Categories[base.category]
		maxPrefixes, maxSuffixes = category.prefixes, category.suffixes
	end
	if #prefixes > maxPrefixes or #suffixes > maxSuffixes then
		add(
			"Capacity",
			string.format(
				"%s %s allows %d prefixes / %d suffixes (has %d / %d)",
				item.rarity,
				base.category,
				maxPrefixes,
				maxSuffixes,
				#prefixes,
				#suffixes
			)
		)
	end
	if (item.rarity == "Magic" or item.rarity == "Rare") and #prefixes + #suffixes == 0 then
		add("Capacity", item.rarity .. " items need at least one explicit affix")
	end

	if item.rarity == "Rare" then
		if type(item.name) ~= "string" or #item.name == 0 or #item.name > config.MaxNameLength then
			add("Name", "rare items need a generated name")
		end
	elseif item.name ~= nil then
		add("Name", item.rarity .. " items do not store a name")
	end
	return #problems == 0, problems
end

return ItemValidate
