--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	ItemPresent – presentation data for tooltips and the Studio Item Inspector (P2.1).
	Pure Luau, unit-tested. Builds plain strings and numbers only (safe to send to a client).
	Includes affix tier / group / range information for developer inspection.
]]

local ItemCalc = if script then require(script.Parent.ItemCalc) else require("./ItemCalc")
local ItemNames = if script then require(script.Parent.ItemNames) else require("./ItemNames")

local ItemPresent = {}

function ItemPresent.formatNumber(value: number): string
	if math.abs(value - math.floor(value + 0.5)) < 1e-6 then
		return tostring(math.floor(value + 0.5))
	end
	local text = string.format("%.2f", value)
	text = string.gsub(text, "0+$", "")
	text = string.gsub(text, "%.$", "")
	return text
end

local function displayValue(db: any, stat: string, value: number): number
	local def = db.stats.Defs[stat]
	if def and def.display == "percent" then
		return value * 100
	end
	return value
end

-- Fills {1}, {2} … in a modifier's text with its formatted values.
function ItemPresent.formatText(db: any, text: string, rolls: { any }, values: { number }): string
	return (
		string.gsub(text, "{(%d+)}", function(index: string): string
			local i = tonumber(index) :: number
			local roll, value = rolls[i], values[i]
			if not roll or value == nil then
				return "?"
			end
			return ItemPresent.formatNumber(displayValue(db, roll.stat, value))
		end)
	)
end

local function rangeText(db: any, rolls: { any }): string
	local parts = {}
	for _, roll in rolls do
		local low = ItemPresent.formatNumber(displayValue(db, roll.stat, roll.min))
		local high = ItemPresent.formatNumber(displayValue(db, roll.stat, roll.max))
		table.insert(parts, if low == high then low else low .. "–" .. high)
	end
	return "(" .. table.concat(parts, ", ") .. ")"
end

function ItemPresent.present(db: any, item: any): { [string]: any }
	local base = db.bases[item.baseId]
	local calc = ItemCalc.compute(db, item)
	local requirements = ItemCalc.requirements(db, item)
	local color = db.config.RarityColors[item.rarity]
	local lines = {}
	local function line(text: string)
		table.insert(lines, text)
	end

	if calc.damage then
		for _, damageType in db.stats.DamageTypes do
			local range = calc.damage[damageType]
			if range then
				line(string.format("%s Damage: %d–%d", damageType, range[1], range[2]))
			end
		end
		line(string.format("Critical Strike Chance: %.2f%%", calc.critChance * 100))
		line(string.format("Attacks per Second: %.2f", calc.attacksPerSecond))
		line(
			string.format(
				"DPS: %s total (%s physical, %s elemental)",
				ItemPresent.formatNumber(calc.totalDps),
				ItemPresent.formatNumber(calc.physicalDps),
				ItemPresent.formatNumber(calc.elementalDps)
			)
		)
	end
	if calc.armour then
		line("Armour: " .. calc.armour)
	end
	if calc.evasion then
		line("Evasion Rating: " .. calc.evasion)
	end
	if calc.blockChance then
		line("Chance to Block: " .. ItemPresent.formatNumber(calc.blockChance) .. "%")
	end

	local function modLines(list: { any }, lookup: (string) -> any?, withTier: boolean): { any }
		local out = {}
		for _, entry in list or {} do
			local def = lookup(entry.id)
			if def then
				table.insert(out, {
					text = ItemPresent.formatText(db, def.text, def.stats, entry.values),
					id = entry.id,
					tier = if withTier then def.tier else nil,
					group = def.group,
					range = rangeText(db, def.stats),
					minItemLevel = def.ilvl,
				})
			else
				table.insert(out, { text = "Unknown modifier " .. tostring(entry.id), id = entry.id })
			end
		end
		return out
	end

	local unique = item.uniqueId and db.uniques[item.uniqueId]
	return {
		id = item.id,
		name = ItemNames.displayName(db, item),
		rarity = item.rarity,
		color = { color[1], color[2], color[3] },
		baseName = base.name,
		typeName = base.type,
		category = base.category,
		itemLevel = item.itemLevel,
		quality = item.quality,
		origin = item.origin,
		uniqueTier = if unique then unique.tier else nil,
		requirements = requirements,
		properties = lines,
		implicits = modLines(item.implicits, function(id)
			return base.implicitById[id]
		end, false),
		prefixes = modLines(item.prefixes, function(id)
			return db.affixes[id]
		end, true),
		suffixes = modLines(item.suffixes, function(id)
			return db.affixes[id]
		end, true),
		uniqueMods = modLines(item.uniqueMods or {}, function(id)
			return unique and unique.modById[id]
		end, false),
		flavour = if unique then unique.flavour else nil,
	}
end

-- Plain multi-line text (Output printing, tests).
function ItemPresent.toText(view: { [string]: any }): string
	local out = {}
	local function add(text: string)
		table.insert(out, text)
	end
	add(string.format("%s  [%s%s]", view.name, view.rarity, if view.uniqueTier then " T" .. view.uniqueTier else ""))
	if view.name ~= view.baseName then
		add(view.baseName)
	end
	add(string.format("Item Level %d   Quality +%d%%   (%s)", view.itemLevel, view.quality, view.typeName))
	local req = view.requirements
	add(string.format("Requires Level %d, %d Str, %d Dex, %d Int", req.level, req.str, req.dex, req.int))
	for _, text in view.properties do
		add("  " .. text)
	end
	for _, entry in view.implicits do
		add("  (implicit) " .. entry.text)
	end
	for _, entry in view.uniqueMods do
		add("  " .. entry.text)
	end
	for _, key in { "prefixes", "suffixes" } do
		for _, entry in view[key] do
			add(
				string.format(
					"  %s  [%s T%s %s]",
					entry.text,
					string.sub(key, 1, 1),
					tostring(entry.tier),
					entry.range or ""
				)
			)
		end
	end
	return table.concat(out, "\n")
end

return ItemPresent
