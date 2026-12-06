--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	StatAggregator – the future global character stat aggregation contract (P2.1 foundation,
	NOT connected to combat yet; P2.9 Build Integration activates it). Pure Luau, unit-tested.

	Sources (each contributes { stat, op, value } modifiers):
	  Base, Attributes, Items, Runes, Passives, Wings, Effects
	Wings are their own source (Celestial Ascension, docs/WING_PROGRESSION_DESIGN.md) – never
	an item. Every stat gets one accumulator; each modifier is added once (ModifierMath rules).

	Resistances: Fire/Cold/Lightning add allElementalResistance (elemental = Fire, Cold,
	Lightning only; Holy and Chaos are separate). Effective resistance is capped at
	75% + maximum-resistance modifiers, never above HardMaxResistance.
]]

local ModifierMath = if script then require(script.Parent.ModifierMath) else require("./ModifierMath")

local StatAggregator = {}

StatAggregator.Sources = table.freeze({ "Base", "Attributes", "Items", "Runes", "Passives", "Wings", "Effects" })

export type Contribution = { source: string, modifiers: { { stat: string, op: string, value: number } } }

function StatAggregator.aggregate(contributions: { Contribution }): ({ [string]: ModifierMath.Accumulator }, { string })
	local totals: { [string]: ModifierMath.Accumulator } = {}
	local errors = {}
	for _, contribution in contributions do
		if table.find(StatAggregator.Sources, contribution.source) == nil then
			table.insert(errors, "unknown source " .. tostring(contribution.source))
			continue
		end
		for _, mod in contribution.modifiers do
			if not ModifierMath.Operations[mod.op] then
				table.insert(errors, "unknown operation " .. tostring(mod.op))
				continue
			end
			local acc = totals[mod.stat]
			if not acc then
				acc = ModifierMath.new()
				totals[mod.stat] = acc
			end
			ModifierMath.add(acc, mod.op, mod.value)
		end
	end
	return totals, errors
end

-- Effective resistance (points) for one damage type, from aggregated totals.
function StatAggregator.resistance(
	statsConfig: any,
	totals: { [string]: ModifierMath.Accumulator },
	damageType: string
): number
	local key = string.lower(damageType)
	local function flat(stat: string): number
		local acc = totals[stat]
		return if acc then acc.flat else 0
	end
	local total = flat(key .. "Resistance")
	if table.find(statsConfig.ElementalTypes, damageType) then
		total += flat("allElementalResistance")
	end
	local cap =
		math.min(statsConfig.HardMaxResistance, statsConfig.ResistanceCap + flat("max" .. damageType .. "Resistance"))
	return math.min(total, cap)
end

return StatAggregator
