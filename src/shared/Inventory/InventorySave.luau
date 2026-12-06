--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	InventorySave – session save representation of a character's inventory and equipment
	(P2.2, SaveSchema v3). Pure Luau, unit-tested.

	Saved form (plain data, inside CharacterData):
	  inventory  = { capacity = 60, items = { { slot = <1..capacity>, item = <serialized> } } }
	  equipment  = { items = { { slot = "MainHand" | …, item = <serialized> } } }
	  quarantine = { { reason = <text>, data = <original entry> } }   (bounded)

	Loading policy (never rerolls, never replaces anything with a random item):
	  1. Every item goes through ItemSerialize.deserialize (copy limits, migrations, full
	     ItemValidate). Invalid data → quarantine (kept for inspection, not usable).
	  2. Preview items (origin "Dev") → quarantine.
	  3. Duplicate instance ids: the FIRST occurrence (equipment first, then inventory in
	     saved order) is kept; every later copy → quarantine.
	  4. Equipment in an unknown or incompatible slot, or breaking the weapon loadout → moved
	     to the first empty inventory slot (or quarantine when the inventory is full).
	  5. Inventory entries with an invalid or already used slot index → first empty slot (or
	     quarantine when full).
	Requirements are NOT checked at load: an item whose requirements are unmet stays equipped
	but inactive (Requirements.activeSet), exactly like after a level reset.
]]

local EquipRules = if script then require(script.Parent.Parent.Items.EquipRules) else require("../Items/EquipRules")
local ItemSerialize = if script
	then require(script.Parent.Parent.Items.ItemSerialize)
	else require("../Items/ItemSerialize")
local Inventory = if script then require(script.Parent.Inventory) else require("./Inventory")

local InventorySave = {}

InventorySave.MaxQuarantine = 50

local function addEntry(entries: { any }, slot: any, item: any)
	table.insert(entries, { slot = slot, item = ItemSerialize.serialize(item) })
end

-- Plain saved form of a Loadout state.
function InventorySave.save(state: any, slotOrder: { string }): ({ [string]: any }, { [string]: any })
	local inventoryItems = {}
	for index = 1, state.inventory.capacity do
		local item = state.inventory.slots[index]
		if item then
			addEntry(inventoryItems, index, item)
		end
	end
	local equipmentItems = {}
	for _, slot in slotOrder do
		local item = state.equipment[slot]
		if item then
			addEntry(equipmentItems, slot, item)
		end
	end
	return { capacity = state.inventory.capacity, items = inventoryItems }, { items = equipmentItems }
end

local function entriesOf(container: any): { any }
	if type(container) ~= "table" or type(container.items) ~= "table" then
		return {}
	end
	local list = {}
	for _, entry in container.items do
		table.insert(list, entry)
	end
	return list
end

--[[
	Restores a Loadout state from saved data.
	Returns (state, quarantine: { { reason, data } }, notes: { string }).
]]
function InventorySave.load(
	db: any,
	items: any,
	config: any,
	savedInventory: any,
	savedEquipment: any
): (any, { any }, { string })
	local capacity = config.Capacity
	if type(savedInventory) == "table" then
		local saved = savedInventory.capacity
		if type(saved) == "number" and saved % 1 == 0 and saved >= 1 and saved <= config.MaxCapacity then
			capacity = math.max(saved, config.Capacity)
		end
	end
	local state = { inventory = Inventory.new(capacity), equipment = {}, revision = 0 }
	local quarantine = {}
	local notes = {}
	local seen: { [string]: boolean } = {}
	local pending: { any } = {} -- items waiting for a free inventory slot

	local function reject(reason: string, data: any)
		if #quarantine < InventorySave.MaxQuarantine then
			table.insert(quarantine, { reason = reason, data = data })
		end
		table.insert(notes, reason)
	end

	local function restore(entry: any): any?
		if type(entry) ~= "table" then
			reject("entry is not a table", nil)
			return nil
		end
		local item, err = ItemSerialize.deserialize(db, entry.item)
		if not item then
			reject("invalid item: " .. tostring(err), entry)
			return nil
		end
		if item.origin == "Dev" then
			reject("preview item cannot be owned", entry)
			return nil
		end
		if seen[item.id] then
			reject("duplicate item id " .. item.id, entry)
			return nil
		end
		seen[item.id] = true
		return item
	end

	local function typeOf(item: any): string?
		local base = db.bases[item.baseId]
		return base and base.type
	end

	-- Equipment first (an equipped copy wins over an inventory copy of the same id).
	for _, entry in entriesOf(savedEquipment) do
		local item = restore(entry)
		if item then
			local slot = entry.slot
			local typeId = typeOf(item)
			if
				type(slot) == "string"
				and table.find(items.EquipmentSlots, slot) ~= nil
				and state.equipment[slot] == nil
				and typeId
				and EquipRules.canUseSlot(items, typeId, slot)
			then
				state.equipment[slot] = item
			else
				table.insert(notes, "equipment item moved to inventory: " .. item.id)
				table.insert(pending, item)
			end
		end
	end
	-- Weapon loadout must be valid; otherwise the off hand goes to the inventory.
	local function weaponType(slot: string): string?
		local item = state.equipment[slot]
		return item and typeOf(item)
	end
	if not EquipRules.isValidLoadout(items, weaponType("MainHand"), weaponType("OffHand")) then
		table.insert(notes, "invalid weapon loadout: off hand moved to inventory")
		table.insert(pending, state.equipment.OffHand)
		state.equipment.OffHand = nil
	end

	for _, entry in entriesOf(savedInventory) do
		local item = restore(entry)
		if item then
			local index = entry.slot
			if Inventory.isValidIndex(state.inventory, index) and state.inventory.slots[index] == nil then
				state.inventory.slots[index] = item
			else
				table.insert(pending, item)
			end
		end
	end
	for _, item in pending do
		local index = Inventory.firstEmpty(state.inventory)
		if index then
			state.inventory.slots[index] = item
		else
			reject("inventory full while restoring " .. item.id, { item = ItemSerialize.serialize(item) })
		end
	end
	return state, quarantine, notes
end

return InventorySave
