--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	Requirements – equipment requirement validation without circular dependencies (P2.2).
	Pure Luau, unit-tested.

	An equipped item is ACTIVE (grants its stats) when the character's level and attributes
	meet its requirements (ItemCalc.requirements: level, Strength, Dexterity, Intelligence).

	Attributes used for a requirement check = allocated attributes + attribute bonuses from
	OTHER ACTIVE equipped items. The active set is the least fixed point:
	  1. start with no active items;
	  2. repeatedly activate every equipped item whose requirements are met by allocated
	     attributes + bonuses of the items already active (never its own bonus);
	  3. stop when nothing changes.
	So an item can never satisfy its own requirement, and two items can never "hold each
	other up" (each needing the other's bonus): neither is activated first. The result does
	not depend on slot order.

	Attribute bonuses from items: Global flat strength / dexterity / intelligence, and
	allAttributes (adds to all four attributes: Strength, Dexterity, Intelligence, Vitality).
	Inactive items stay equipped (never destroyed) but grant nothing.
]]

local ItemCalc = if script then require(script.Parent.Parent.Items.ItemCalc) else require("../Items/ItemCalc")

local Requirements = {}

-- Attribute ids (CharacterData.attributes) in display order.
Requirements.Attributes = table.freeze({ "strength", "dexterity", "intelligence", "vitality" })

export type Context = {
	db: any,
	level: number,
	attributes: { [string]: number }, -- allocated points (strength, dexterity, intelligence, vitality)
}

-- Attribute bonuses (allocated-attribute ids) granted by one item's global modifiers.
function Requirements.attributeBonus(db: any, item: any): { [string]: number }
	local bonus = { strength = 0, dexterity = 0, intelligence = 0, vitality = 0 }
	for _, mod in ItemCalc.contributions(db, item) do
		if mod.scope == "Global" and mod.op == "flat" then
			if mod.stat == "allAttributes" then
				for _, id in Requirements.Attributes do
					bonus[id] += mod.value
				end
			elseif bonus[mod.stat] ~= nil then
				bonus[mod.stat] += mod.value
			end
		end
	end
	return bonus
end

-- First unmet requirement of `item` for the given level and attributes, or nil when all are met.
-- Returns (code, requiredValue): "Level" | "Strength" | "Dexterity" | "Intelligence".
function Requirements.unmet(db: any, item: any, level: number, attributes: { [string]: number }): (string?, number?)
	local req = ItemCalc.requirements(db, item)
	if level < req.level then
		return "Level", req.level
	end
	if (attributes.strength or 0) < req.str then
		return "Strength", req.str
	end
	if (attributes.dexterity or 0) < req.dex then
		return "Dexterity", req.dex
	end
	if (attributes.intelligence or 0) < req.int then
		return "Intelligence", req.int
	end
	return nil, nil
end

local function attributesWith(ctx: Context, bonuses: { { [string]: number } }): { [string]: number }
	local total = {}
	for _, id in Requirements.Attributes do
		total[id] = ctx.attributes[id] or 0
	end
	for _, bonus in bonuses do
		for id, value in bonus do
			total[id] += value
		end
	end
	return total
end

--[[
	Active equipment slots for an equipment map (slot -> item).
	Returns (active: { [slot]: true }, attributes: total attributes from allocated points +
	active item bonuses).
]]
function Requirements.activeSet(
	ctx: Context,
	slotOrder: { string },
	equipment: { [string]: any }
): ({ [string]: boolean }, { [string]: number })
	local active: { [string]: boolean } = {}
	local bonusBySlot: { [string]: { [string]: number } } = {}
	for _, slot in slotOrder do
		local item = equipment[slot]
		if item then
			bonusBySlot[slot] = Requirements.attributeBonus(ctx.db, item)
		end
	end
	local changed = true
	while changed do
		changed = false
		local activeBonuses = {}
		for _, slot in slotOrder do
			if active[slot] then
				table.insert(activeBonuses, bonusBySlot[slot])
			end
		end
		local attributes = attributesWith(ctx, activeBonuses)
		for _, slot in slotOrder do
			local item = equipment[slot]
			if item and not active[slot] and Requirements.unmet(ctx.db, item, ctx.level, attributes) == nil then
				active[slot] = true
				changed = true
			end
		end
	end
	local finalBonuses = {}
	for _, slot in slotOrder do
		if active[slot] then
			table.insert(finalBonuses, bonusBySlot[slot])
		end
	end
	return active, attributesWith(ctx, finalBonuses)
end

-- Why an equipped item in `slot` is not active: its first unmet requirement against the
-- allocated attributes plus the bonuses of the active items (it is never active itself).
function Requirements.explain(
	ctx: Context,
	slotOrder: { string },
	equipment: { [string]: any },
	slot: string
): (string?, number?)
	local item = equipment[slot]
	if not item then
		return nil, nil
	end
	local active, attributes = Requirements.activeSet(ctx, slotOrder, equipment)
	if active[slot] then
		return nil, nil
	end
	return Requirements.unmet(ctx.db, item, ctx.level, attributes)
end

return Requirements
