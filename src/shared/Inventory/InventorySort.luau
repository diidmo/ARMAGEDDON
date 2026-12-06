--!strict
--[[
	InventorySort – deterministic automatic inventory sorting (P2.2). Pure Luau, unit-tested.

	Order (Config/Inventory):
	  1. equipment category (SortCategoryOrder)
	  2. rarity (SortRarityOrder: Unique, Rare, Magic, Normal)
	  3. item level, highest first
	  4. base name, A–Z
	  5. item instance id, A–Z (stable final tie-breaker: no two items share an id)
	Empty slots move to the end. Sorting only reorders references – items, ids, rolls and
	equipment are never touched. The same contents always produce the same order.
]]

local InventorySort = {}

local function indexOf(list: { string }, value: string): number
	return table.find(list, value) or (#list + 1)
end

-- Comparison key for one item.
function InventorySort.key(db: any, config: any, item: any): { any }
	local base = db.bases[item.baseId]
	local category = if base then base.category else ""
	return {
		indexOf(config.SortCategoryOrder, category),
		indexOf(config.SortRarityOrder, item.rarity),
		-(item.itemLevel or 0),
		if base then base.name else "",
		item.id,
	}
end

function InventorySort.compare(a: { any }, b: { any }): boolean
	for i = 1, #a do
		if a[i] ~= b[i] then
			return a[i] < b[i]
		end
	end
	return false
end

-- Returns a NEW slot map (index -> item) with items packed from slot 1 in sorted order.
function InventorySort.sorted(db: any, config: any, slots: { [number]: any }, capacity: number): { [number]: any }
	local entries = {}
	for index = 1, capacity do
		local item = slots[index]
		if item then
			table.insert(entries, { item = item, key = InventorySort.key(db, config, item) })
		end
	end
	table.sort(entries, function(x, y)
		return InventorySort.compare(x.key, y.key)
	end)
	local result = {}
	for position, entry in entries do
		result[position] = entry.item
	end
	return result
end

return InventorySort
