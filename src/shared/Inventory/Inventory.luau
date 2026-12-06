--!strict
--[[
	Inventory – slot container for ordinary equipment items (P2.2). Pure Luau, unit-tested.

	- `slots[index]` holds one validated item instance (P2.1 item table) or nil. Index 1 …
	  capacity. Every ordinary equipment item occupies exactly one slot; nothing stacks.
	- Items are stored by reference and NEVER modified here: moving, sorting, equipping keeps
	  the instance id, rarity, item level, quality and rolled modifiers unchanged.
	- Future stackable currencies/materials will live in a separate container (or a stack
	  entry type); this module deliberately rejects anything without an item instance id.
	- Mutating helpers here are single-container primitives. Multi-container operations
	  (equip / unequip / swaps) go through Inventory/Loadout, which copies, validates and
	  commits atomically.
]]

local Inventory = {}

export type Inventory = {
	capacity: number,
	slots: { [number]: any },
}

function Inventory.new(capacity: number): Inventory
	assert(type(capacity) == "number" and capacity >= 1 and capacity % 1 == 0, "capacity must be a whole number >= 1")
	return { capacity = capacity, slots = {} }
end

function Inventory.isValidIndex(inventory: Inventory, index: any): boolean
	return type(index) == "number" and index == index and index % 1 == 0 and index >= 1 and index <= inventory.capacity
end

-- First empty slot index in ascending order (or nil when full). `slots` may be a working copy.
function Inventory.firstEmpty(inventory: Inventory, slots: { [number]: any }?): number?
	local map = slots or inventory.slots
	for index = 1, inventory.capacity do
		if map[index] == nil then
			return index
		end
	end
	return nil
end

function Inventory.count(inventory: Inventory): number
	local n = 0
	for index = 1, inventory.capacity do
		if inventory.slots[index] ~= nil then
			n += 1
		end
	end
	return n
end

function Inventory.freeCount(inventory: Inventory): number
	return inventory.capacity - Inventory.count(inventory)
end

function Inventory.findIndexById(inventory: Inventory, itemId: string): number?
	for index = 1, inventory.capacity do
		local item = inventory.slots[index]
		if item and item.id == itemId then
			return index
		end
	end
	return nil
end

--[[
	Adds an item. index = preferred slot (must be empty) or nil for the first empty slot.
	Returns (index, nil) or (nil, reason): "InvalidItem", "DuplicateItem", "InvalidSlot",
	"SlotOccupied", "InventoryFull". The caller is responsible for the global ownership check.
]]
function Inventory.add(inventory: Inventory, item: any, index: number?): (number?, string?)
	if type(item) ~= "table" or type(item.id) ~= "string" then
		return nil, "InvalidItem"
	end
	if Inventory.findIndexById(inventory, item.id) then
		return nil, "DuplicateItem"
	end
	local target = index
	if target ~= nil then
		if not Inventory.isValidIndex(inventory, target) then
			return nil, "InvalidSlot"
		end
		if inventory.slots[target] ~= nil then
			return nil, "SlotOccupied"
		end
	else
		target = Inventory.firstEmpty(inventory)
		if not target then
			return nil, "InventoryFull"
		end
	end
	inventory.slots[target :: number] = item
	return target, nil
end

-- Removes and returns the item at index (nil if empty or invalid).
function Inventory.remove(inventory: Inventory, index: number): any?
	if not Inventory.isValidIndex(inventory, index) then
		return nil
	end
	local item = inventory.slots[index]
	inventory.slots[index] = nil
	return item
end

-- Moves an item to another slot; swaps when the destination is occupied.
function Inventory.move(inventory: Inventory, from: number, to: number): (boolean, string?)
	if not Inventory.isValidIndex(inventory, from) or not Inventory.isValidIndex(inventory, to) then
		return false, "InvalidSlot"
	end
	if from == to then
		return false, "SameSlot"
	end
	local item = inventory.slots[from]
	if item == nil then
		return false, "EmptySlot"
	end
	inventory.slots[from], inventory.slots[to] = inventory.slots[to], item
	return true, nil
end

-- Items in slot order (for iteration / tests).
function Inventory.items(inventory: Inventory): { any }
	local list = {}
	for index = 1, inventory.capacity do
		local item = inventory.slots[index]
		if item then
			table.insert(list, item)
		end
	end
	return list
end

return Inventory
