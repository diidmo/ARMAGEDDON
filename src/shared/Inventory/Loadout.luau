--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	Loadout – atomic inventory/equipment transactions (P2.2). Pure Luau, unit-tested.

	State = { inventory = Inventory, equipment = { [slot]: item }, revision = number }.

	TRANSACTION RULE: every operation works on COPIES of the inventory slot map and the
	equipment map, checks every rule on the copies, and only then commits both copies in one
	step (no yielding in between). A rejected operation leaves the state untouched – no item
	is lost, duplicated or moved. A successful operation increments `revision` once.

	Ownership invariant (checkInvariants): every item instance id appears at most once across
	inventory and equipment; equipment items sit in compatible slots; the weapon loadout is
	valid; nothing ordinary is ever in the Wings panel slot.

	Equip rules:
	  - Slot choice when none is given: the type's only slot; rings → first empty of Ring1 /
	    Ring2, else Config/Inventory.RingReplaceSlot (Ring1); one-handed weapons → MainHand
	    (drag onto the Off Hand to dual wield).
	  - The displaced item goes into the inventory slot the new item came from; a second
	    displaced item (an incompatible off hand) goes into the first empty slot. Not enough
	    space → the whole operation is rejected ("InventoryFull").
	  - Equipping into the Main Hand moves an off hand that becomes incompatible (shield or
	    focus with a two-hander, quiver without a bow) back to the inventory. Equipping an off
	    hand that does not fit the current main hand is rejected ("WeaponConflict").
	  - Requirements are evaluated on the RESULTING equipment (Requirements.activeSet):
	    the new item must be active, and no item that is active now may become inactive
	    (e.g. by removing an item whose attribute bonus it needs) → "WouldInvalidate".
	Unequip rules: into the given (empty) inventory slot or the first empty one; dropping on
	an occupied inventory slot equips that item instead (swap). Unequipping the Main Hand
	also unequips a quiver that would be left without a bow (space permitting).
]]

local EquipRules = if script then require(script.Parent.Parent.Items.EquipRules) else require("../Items/EquipRules")
local Inventory = if script then require(script.Parent.Inventory) else require("./Inventory")
local InventorySort = if script then require(script.Parent.InventorySort) else require("./InventorySort")
local Requirements = if script then require(script.Parent.Requirements) else require("./Requirements")

local Loadout = {}

export type State = {
	inventory: Inventory.Inventory,
	equipment: { [string]: any },
	revision: number,
}

export type Context = {
	db: any, -- ItemDb
	items: any, -- Config/Items/Items
	config: any, -- Config/Inventory
	level: number,
	attributes: { [string]: number }, -- allocated attribute points
}

export type Result = {
	ok: boolean,
	reason: string?, -- machine code (InventoryMessages turns it into player text)
	detail: any?, -- e.g. required value or item name
}

local function fail(reason: string, detail: any?): Result
	return { ok = false, reason = reason, detail = detail }
end

local OK: Result = table.freeze({ ok = true })

function Loadout.newState(capacity: number): State
	return { inventory = Inventory.new(capacity), equipment = {}, revision = 0 }
end

local function typeOf(ctx: Context, item: any): (string?, any)
	local base = ctx.db.bases[item.baseId]
	if not base then
		return nil, nil
	end
	return base.type, ctx.items.Types[base.type]
end

local function weaponTypes(ctx: Context, equipment: { [string]: any }): (string?, string?)
	local main = equipment.MainHand and typeOf(ctx, equipment.MainHand)
	local off = equipment.OffHand and typeOf(ctx, equipment.OffHand)
	return main, off
end

local function loadoutValid(ctx: Context, equipment: { [string]: any }): (boolean, string?)
	local main, off = weaponTypes(ctx, equipment)
	return EquipRules.isValidLoadout(ctx.items, main, off)
end

local function requirementContext(ctx: Context): Requirements.Context
	return { db = ctx.db, level = ctx.level, attributes = ctx.attributes }
end

-- Requirement check on a proposed equipment map. newSlot = the slot whose item must become active.
local function checkRequirements(
	ctx: Context,
	before: { [string]: any },
	after: { [string]: any },
	newSlot: string?
): Result?
	local rctx = requirementContext(ctx)
	local slots = ctx.items.EquipmentSlots
	local activeAfter, attributesAfter = Requirements.activeSet(rctx, slots, after)
	if newSlot and not activeAfter[newSlot] then
		local code, value = Requirements.unmet(ctx.db, after[newSlot], ctx.level, attributesAfter)
		return fail(code or "Requirements", value)
	end
	local activeBefore = Requirements.activeSet(rctx, slots, before)
	for _, slot in slots do
		local item = before[slot]
		if item and activeBefore[slot] and after[slot] == item and not activeAfter[slot] then
			return fail("WouldInvalidate", ctx.db.bases[item.baseId] and ctx.db.bases[item.baseId].name or slot)
		end
	end
	return nil
end

local function commit(state: State, slots: { [number]: any }, equipment: { [string]: any })
	state.inventory.slots = slots
	state.equipment = equipment
	state.revision += 1
end

-- Slot a right-click equip would use for this item.
function Loadout.defaultSlot(ctx: Context, equipment: { [string]: any }, item: any): string?
	local _, typeDef = typeOf(ctx, item)
	if not typeDef then
		return nil
	end
	local slots = typeDef.slots
	if typeDef.category == "Ring" then
		if equipment.Ring1 == nil then
			return "Ring1"
		elseif equipment.Ring2 == nil then
			return "Ring2"
		end
		return ctx.config.RingReplaceSlot
	end
	return slots[1]
end

local function isOrdinarySlot(ctx: Context, slot: any): boolean
	return type(slot) == "string" and table.find(ctx.items.EquipmentSlots, slot) ~= nil
end

--[[
	Equip the item in inventory slot `index` into `slot` (nil = default slot).
]]
function Loadout.equip(state: State, ctx: Context, index: number, slot: string?): Result
	local inventory = state.inventory
	if not Inventory.isValidIndex(inventory, index) then
		return fail("InvalidSlot")
	end
	local item = inventory.slots[index]
	if item == nil then
		return fail("EmptySlot")
	end
	if item.origin == "Dev" then
		return fail("PreviewItem")
	end
	local typeId, typeDef = typeOf(ctx, item)
	if not typeId or not typeDef then
		return fail("InvalidItem")
	end
	if slot ~= nil and slot == ctx.items.WingsPanelSlot then
		return fail("WingsSlot")
	end
	local target = slot or Loadout.defaultSlot(ctx, state.equipment, item)
	if not target or not isOrdinarySlot(ctx, target) then
		return fail("IncompatibleSlot")
	end
	if not EquipRules.canUseSlot(ctx.items, typeId, target) then
		return fail("IncompatibleSlot")
	end

	local slots = table.clone(inventory.slots)
	local equipment = table.clone(state.equipment)
	local displaced = {}
	if equipment[target] then
		table.insert(displaced, equipment[target])
	end
	equipment[target] = item
	slots[index] = nil

	local valid = loadoutValid(ctx, equipment)
	if not valid and target == "MainHand" and equipment.OffHand then
		table.insert(displaced, equipment.OffHand)
		equipment.OffHand = nil
		valid = loadoutValid(ctx, equipment)
	end
	if not valid then
		return fail("WeaponConflict")
	end

	for position, displacedItem in displaced do
		local destination = if position == 1 then index else Inventory.firstEmpty(inventory, slots)
		if not destination then
			return fail("InventoryFull")
		end
		slots[destination] = displacedItem
	end

	local problem = checkRequirements(ctx, state.equipment, equipment, target)
	if problem then
		return problem
	end
	commit(state, slots, equipment)
	return OK
end

--[[
	Unequip `slot` into inventory slot `index` (nil = first empty). If `index` holds an item,
	that item is equipped into `slot` instead (a swap, with all equip rules).
]]
function Loadout.unequip(state: State, ctx: Context, slot: string, index: number?): Result
	if not isOrdinarySlot(ctx, slot) then
		return fail(if slot == ctx.items.WingsPanelSlot then "WingsSlot" else "InvalidEquipmentSlot")
	end
	local item = state.equipment[slot]
	if item == nil then
		return fail("EmptySlot")
	end
	local inventory = state.inventory
	if index ~= nil then
		if not Inventory.isValidIndex(inventory, index) then
			return fail("InvalidSlot")
		end
		if inventory.slots[index] ~= nil then
			return Loadout.equip(state, ctx, index, slot)
		end
	end

	local slots = table.clone(inventory.slots)
	local equipment = table.clone(state.equipment)
	local destination = index or Inventory.firstEmpty(inventory, slots)
	if not destination then
		return fail("InventoryFull")
	end
	equipment[slot] = nil
	slots[destination] = item

	if not loadoutValid(ctx, equipment) and slot == "MainHand" and equipment.OffHand then
		local extra = Inventory.firstEmpty(inventory, slots)
		if not extra then
			return fail("InventoryFull")
		end
		slots[extra] = equipment.OffHand
		equipment.OffHand = nil
	end
	if not loadoutValid(ctx, equipment) then
		return fail("WeaponConflict")
	end

	local problem = checkRequirements(ctx, state.equipment, equipment, nil)
	if problem then
		return problem
	end
	commit(state, slots, equipment)
	return OK
end

-- Moves an inventory item to another inventory slot (swaps when occupied).
function Loadout.moveInventory(state: State, from: number, to: number): Result
	local inventory = state.inventory
	if not Inventory.isValidIndex(inventory, from) or not Inventory.isValidIndex(inventory, to) then
		return fail("InvalidSlot")
	end
	if from == to then
		return fail("SameSlot")
	end
	if inventory.slots[from] == nil then
		return fail("EmptySlot")
	end
	local slots = table.clone(inventory.slots)
	slots[from], slots[to] = slots[to], slots[from]
	commit(state, slots, state.equipment)
	return OK
end

-- Automatic sort (InventorySort order). Equipment is never touched.
function Loadout.sort(state: State, ctx: Context): Result
	local inventory = state.inventory
	local sorted = InventorySort.sorted(ctx.db, ctx.config, inventory.slots, inventory.capacity)
	commit(state, sorted, state.equipment)
	return OK
end

-- Swaps two equipment slots (Ring1 ↔ Ring2, Main Hand ↔ Off Hand when dual wielding, or
-- moving an item into an empty compatible slot).
function Loadout.swapEquipment(state: State, ctx: Context, from: string, to: string): Result
	if not isOrdinarySlot(ctx, from) or not isOrdinarySlot(ctx, to) then
		return fail(
			if from == ctx.items.WingsPanelSlot or to == ctx.items.WingsPanelSlot
				then "WingsSlot"
				else "InvalidEquipmentSlot"
		)
	end
	if from == to then
		return fail("SameSlot")
	end
	local a, b = state.equipment[from], state.equipment[to]
	if a == nil then
		return fail("EmptySlot")
	end
	local typeA = typeOf(ctx, a)
	if not typeA or not EquipRules.canUseSlot(ctx.items, typeA, to) then
		return fail("IncompatibleSlot")
	end
	if b then
		local typeB = typeOf(ctx, b)
		if not typeB or not EquipRules.canUseSlot(ctx.items, typeB, from) then
			return fail("IncompatibleSlot")
		end
	end
	local equipment = table.clone(state.equipment)
	equipment[from], equipment[to] = b, a
	if not loadoutValid(ctx, equipment) then
		return fail("WeaponConflict")
	end
	local problem = checkRequirements(ctx, state.equipment, equipment, nil)
	if problem then
		return problem
	end
	commit(state, state.inventory.slots, equipment)
	return OK
end

--[[
	Ownership invariant check. Returns (ok, problems). Used by tests, the dev tool and the
	server after every committed transaction in Studio.
]]
function Loadout.checkInvariants(state: State, ctx: Context): (boolean, { string })
	local problems = {}
	local seen: { [string]: string } = {}
	local function visit(item: any, where: string)
		if type(item) ~= "table" or type(item.id) ~= "string" then
			table.insert(problems, where .. ": not an item")
			return
		end
		if seen[item.id] then
			table.insert(problems, string.format("item %s in both %s and %s", item.id, seen[item.id], where))
		else
			seen[item.id] = where
		end
		if item.origin == "Dev" then
			table.insert(problems, where .. ": preview item owned")
		end
	end
	local inventory = state.inventory
	for index, item in inventory.slots do
		if not Inventory.isValidIndex(inventory, index) then
			table.insert(problems, "inventory index out of range: " .. tostring(index))
		end
		visit(item, "inventory " .. tostring(index))
	end
	for slot, item in state.equipment do
		if not isOrdinarySlot(ctx, slot) then
			table.insert(problems, "invalid equipment slot " .. tostring(slot))
		end
		visit(item, "equipment " .. tostring(slot))
		local typeId = type(item) == "table" and typeOf(ctx, item)
		if typeId and not EquipRules.canUseSlot(ctx.items, typeId, slot) then
			table.insert(problems, string.format("%s cannot be in %s", typeId, tostring(slot)))
		end
	end
	local valid, reason = loadoutValid(ctx, state.equipment)
	if not valid then
		table.insert(problems, "weapon loadout: " .. tostring(reason))
	end
	return #problems == 0, problems
end

-- Every owned item id (inventory + equipment).
function Loadout.itemIds(state: State): { string }
	local ids = {}
	for _, item in state.inventory.slots do
		table.insert(ids, item.id)
	end
	for _, item in state.equipment do
		table.insert(ids, item.id)
	end
	table.sort(ids)
	return ids
end

-- Location of an item by instance id: ("inventory", index) | ("equipment", slot) | nil.
function Loadout.locate(state: State, itemId: string): (string?, any)
	local index = Inventory.findIndexById(state.inventory, itemId)
	if index then
		return "inventory", index
	end
	for slot, item in state.equipment do
		if item.id == itemId then
			return "equipment", slot
		end
	end
	return nil, nil
end

return Loadout
