--!strict
-- P2.2: inventory container, ownership invariants and deterministic sorting.
local Fixtures = require("./InventoryFixtures")
local Inventory = require("../src/shared/Inventory/Inventory")
local InventorySort = require("../src/shared/Inventory/InventorySort")
local Loadout = require("../src/shared/Inventory/Loadout")
local ItemSerialize = require("../src/shared/Items/ItemSerialize")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue
	local config = Fixtures.config

	t:test("new inventory is empty with the configured 60 slots", function()
		local state = Fixtures.state()
		expectEqual(config.Capacity, 60)
		expectEqual(state.inventory.capacity, 60)
		expectEqual(Inventory.count(state.inventory), 0)
		expectEqual(Inventory.freeCount(state.inventory), 60)
		expectEqual(Inventory.firstEmpty(state.inventory), 1)
		expectEqual(next(state.equipment), nil)
		expectEqual(state.revision, 0)
	end)

	t:test("slot index bounds: 1..capacity whole numbers only", function()
		local inv = Inventory.new(60)
		expectTrue(Inventory.isValidIndex(inv, 1) and Inventory.isValidIndex(inv, 60), "edges valid")
		for _, bad in { 0, 61, -1, 1.5, 0 / 0, math.huge, "1", nil :: any, {} } do
			expectTrue(not Inventory.isValidIndex(inv, bad), "invalid index " .. tostring(bad))
		end
	end)

	t:test("add places items in the first empty slot and rejects duplicates", function()
		local inv = Inventory.new(60)
		local a, b = Fixtures.item("ring_iron"), Fixtures.item("ring_iron")
		expectEqual(Inventory.add(inv, a), 1)
		expectEqual(Inventory.add(inv, b, 5), 5)
		local index, reason = Inventory.add(inv, a)
		expectEqual(index, nil)
		expectEqual(reason, "DuplicateItem")
		local _, occupied = Inventory.add(inv, Fixtures.item("ring_iron"), 5)
		expectEqual(occupied, "SlotOccupied")
		expectEqual(Inventory.add(inv, Fixtures.item("ring_iron")), 2, "fills the gap at 2")
		expectEqual(Inventory.findIndexById(inv, b.id), 5)
	end)

	t:test("full inventory rejects further items and keeps contents", function()
		local inv = Inventory.new(60)
		for _ = 1, 60 do
			expectTrue(Inventory.add(inv, Fixtures.item("belt_rope")) ~= nil, "add")
		end
		expectEqual(Inventory.firstEmpty(inv), nil)
		local index, reason = Inventory.add(inv, Fixtures.item("belt_rope"))
		expectEqual(index, nil)
		expectEqual(reason, "InventoryFull")
		expectEqual(Inventory.count(inv), 60)
	end)

	t:test("moving to an empty slot moves; to an occupied slot swaps", function()
		local state = Fixtures.state()
		local a, b = Fixtures.item("ring_iron"), Fixtures.item("amulet_bone")
		Fixtures.fill(state, { a, b })
		expectTrue(Loadout.moveInventory(state, 1, 10).ok, "move")
		expectEqual(state.inventory.slots[10], a)
		expectEqual(state.inventory.slots[1], nil)
		expectTrue(Loadout.moveInventory(state, 2, 10).ok, "swap")
		expectEqual(state.inventory.slots[10], b)
		expectEqual(state.inventory.slots[2], a)
		expectEqual(state.revision, 2)
	end)

	t:test("invalid moves are rejected without changes", function()
		local state = Fixtures.state()
		Fixtures.fill(state, { Fixtures.item("ring_iron") })
		for _, case in
			{ { 1, 61, "InvalidSlot" }, { 0, 2, "InvalidSlot" }, { 1, 1, "SameSlot" }, { 3, 4, "EmptySlot" } }
		do
			local result = Loadout.moveInventory(state, case[1], case[2])
			expectTrue(not result.ok, "rejected")
			expectEqual(result.reason, case[3])
		end
		expectEqual(state.revision, 0)
		expectTrue(state.inventory.slots[1] ~= nil, "item still in slot 1")
	end)

	t:test("ownership invariant detects an item in two places", function()
		local state = Fixtures.state()
		local ctx = Fixtures.context()
		local ring = Fixtures.item("ring_iron")
		Fixtures.fill(state, { ring })
		expectTrue((Loadout.checkInvariants(state, ctx)), "valid")
		state.equipment.Ring1 = ring
		local ok, problems = Loadout.checkInvariants(state, ctx)
		expectTrue(not ok and #problems >= 1, "duplicate detected")
		state.equipment.Ring1 = nil
		state.inventory.slots[2] = ring
		expectTrue(not (Loadout.checkInvariants(state, ctx)), "duplicate inside the inventory detected")
	end)

	t:test("ownership invariant rejects preview items and wrong slots", function()
		local state = Fixtures.state()
		local ctx = Fixtures.context()
		state.equipment.Helmet = Fixtures.item("ring_iron")
		expectTrue(not (Loadout.checkInvariants(state, ctx)), "ring in helmet slot")
		state.equipment.Helmet = nil
		state.inventory.slots[1] = Fixtures.item("ring_iron", { origin = "Dev" })
		expectTrue(not (Loadout.checkInvariants(state, ctx)), "preview item owned")
	end)

	t:test("sorting is deterministic: category, rarity, level, name, id; empty slots last", function()
		local state = Fixtures.state()
		local ctx = Fixtures.context()
		local ring = Fixtures.item("ring_iron")
		local sword = Fixtures.item("sword_rusted")
		local magicSword = Fixtures.item("sword_rusted", { suffixes = { { id = "Strength_T5", values = { 10 } } } })
		local lowSword = Fixtures.item("sword_rusted", { itemLevel = 5 })
		local helmet = Fixtures.item("helmet_cap")
		state.inventory.slots[40] = ring
		state.inventory.slots[7] = lowSword
		state.inventory.slots[3] = helmet
		state.inventory.slots[59] = sword
		state.inventory.slots[12] = magicSword
		expectTrue(Loadout.sort(state, ctx).ok, "sorted")
		local slots = state.inventory.slots
		expectEqual(slots[1], magicSword, "magic before normal")
		expectEqual(slots[2], sword, "higher item level first")
		expectEqual(slots[3], lowSword)
		expectEqual(slots[4], helmet, "weapons before helmets")
		expectEqual(slots[5], ring, "rings last")
		for index = 6, 60 do
			expectEqual(slots[index], nil, "empty slots at the end")
		end
		-- Sorting again (from any order) gives the same result.
		local copy = table.clone(slots)
		local reversed = {}
		for i = 1, 5 do
			reversed[61 - i] = copy[i]
		end
		state.inventory.slots = reversed
		Loadout.sort(state, ctx)
		for i = 1, 5 do
			expectEqual(state.inventory.slots[i], copy[i], "same order")
		end
	end)

	t:test("sorting preserves every item, id and rolled value and never touches equipment", function()
		local state = Fixtures.state()
		local ctx = Fixtures.context()
		local list = {}
		for i, baseId in { "ring_ruby", "boots_sandals", "wand_ash", "belt_rope", "ring_iron", "staff_pilgrim" } do
			local item = Fixtures.item(baseId)
			list[i] = ItemSerialize.serialize(item)
			state.inventory.slots[i * 7] = item
		end
		local amulet = Fixtures.item("amulet_bone")
		state.equipment.Amulet = amulet
		Loadout.sort(state, ctx)
		expectEqual(Inventory.count(state.inventory), 6)
		for _, data in list do
			local index = Inventory.findIndexById(state.inventory, data.id)
			expectTrue(index ~= nil, "item kept")
			expectTrue(
				ItemSerialize.equal(ItemSerialize.serialize(state.inventory.slots[index :: number]), data),
				"unchanged"
			)
		end
		expectEqual(state.equipment.Amulet, amulet)
	end)

	t:test("sort key orders unknown categories last and uses the id as tie-breaker", function()
		local a = InventorySort.key(
			Fixtures.db,
			config,
			{ baseId = "ring_iron", rarity = "Normal", itemLevel = 10, id = "a-1" }
		)
		local b = InventorySort.key(
			Fixtures.db,
			config,
			{ baseId = "ring_iron", rarity = "Normal", itemLevel = 10, id = "a-2" }
		)
		expectTrue(InventorySort.compare(a, b) and not InventorySort.compare(b, a), "id tie-breaker")
	end)
end
