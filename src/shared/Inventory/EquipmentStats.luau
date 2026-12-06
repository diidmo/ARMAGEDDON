--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	EquipmentStats – global modifiers of ACTIVE equipped items for the character (P2.2).
	Pure Luau, unit-tested.

	- Only items in the active set (Requirements.activeSet) contribute. Inactive items
	  (requirements no longer met) grant nothing.
	- Only GLOBAL modifiers leave the item. Local modifiers (weapon damage, local attack speed
	  and crit, armour/evasion/block on the piece) only change that item's own stats
	  (ItemCalc.compute) and are never added to the character – nothing counts twice.
	- Attribute modifiers (strength, dexterity, intelligence, allAttributes) become
	  `attributes` (bonus points, kept separate from allocated points); allAttributes adds to
	  all four attributes.
	- Every other global modifier is summed per stat through StatAggregator (source "Items").
	The result is recomputed from scratch on every change (event-driven, never per frame), so
	repeated equip/unequip can never accumulate bonuses.
]]

local ItemCalc = if script then require(script.Parent.Parent.Items.ItemCalc) else require("../Items/ItemCalc")
local StatAggregator = if script
	then require(script.Parent.Parent.Items.StatAggregator)
	else require("../Items/StatAggregator")
local Requirements = if script then require(script.Parent.Requirements) else require("./Requirements")

local EquipmentStats = {}

local ATTRIBUTE_STATS = { strength = true, dexterity = true, intelligence = true, allAttributes = true }

export type Summary = {
	attributes: { [string]: number }, -- bonus attribute points from active items
	totals: { [string]: any }, -- stat -> ModifierMath accumulator (global, non-attribute)
	sources: { { slot: string, item: string, stat: string, op: string, value: number } },
}

function EquipmentStats.collect(
	db: any,
	slotOrder: { string },
	equipment: { [string]: any },
	active: { [string]: boolean }
): Summary
	local attributes = { strength = 0, dexterity = 0, intelligence = 0, vitality = 0 }
	local modifiers = {}
	local sources = {}
	for _, slot in slotOrder do
		local item = equipment[slot]
		if item and active[slot] then
			local bonus = Requirements.attributeBonus(db, item)
			for id, value in bonus do
				attributes[id] += value
			end
			for _, mod in ItemCalc.contributions(db, item) do
				if mod.scope == "Global" then
					table.insert(
						sources,
						{ slot = slot, item = item.id, stat = mod.stat, op = mod.op, value = mod.value }
					)
					if not ATTRIBUTE_STATS[mod.stat] then
						table.insert(modifiers, { stat = mod.stat, op = mod.op, value = mod.value })
					end
				end
			end
		end
	end
	local totals = StatAggregator.aggregate({ { source = "Items", modifiers = modifiers } })
	return { attributes = attributes, totals = totals, sources = sources }
end

-- Global item stats with a gameplay effect in P2.2 (applied by Util/CharacterStats).
EquipmentStats.Functional = table.freeze({
	maxLife = true,
	maxMana = true,
	lifeRegen = true,
	manaRegen = true,
	spellDamage = true,
	holyDamage = true,
	critChance = true,
	critMultiplier = true,
	castSpeed = true,
	movementSpeed = true,
	strength = true,
	dexterity = true,
	intelligence = true,
	allAttributes = true,
})

-- Aggregated and displayed, but no gameplay effect yet (resistance mitigation not active).
EquipmentStats.DisplayOnly = table.freeze({
	fireResistance = true,
	coldResistance = true,
	lightningResistance = true,
	holyResistance = true,
	chaosResistance = true,
	allElementalResistance = true,
	maxFireResistance = true,
	maxColdResistance = true,
	maxLightningResistance = true,
	maxHolyResistance = true,
	maxChaosResistance = true,
})

-- Status of one modifier stat on an item: "Active" | "Display" | "Reserved" | "Local".
function EquipmentStats.status(stat: string, scope: string?): string
	if scope == "Local" then
		return "Local"
	end
	if EquipmentStats.Functional[stat] then
		return "Active"
	elseif EquipmentStats.DisplayOnly[stat] then
		return "Display"
	end
	return "Reserved"
end

-- Reserved global totals (no gameplay effect) for display: stat -> flat or increased total.
function EquipmentStats.reserved(totals: { [string]: any }): { [string]: number }
	local out = {}
	for stat, acc in totals do
		if EquipmentStats.status(stat, "Global") == "Reserved" then
			local value = if acc.flat ~= 0 then acc.flat else acc.increased
			if value ~= 0 then
				out[stat] = value
			end
		end
	end
	return out
end

return EquipmentStats
