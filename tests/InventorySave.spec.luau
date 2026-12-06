--!strict
-- P2.2: session save representation, SaveSchema v3 migration, duplicate / invalid data policy.
local Fixtures = require("./InventoryFixtures")
local Inventory = require("../src/shared/Inventory/Inventory")
local InventorySave = require("../src/shared/Inventory/InventorySave")
local ItemSerialize = require("../src/shared/Items/ItemSerialize")
local SaveSchema = require("../src/shared/Data/SaveSchema")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue
	local db, items, config = Fixtures.db, Fixtures.items, Fixtures.config
	local slots = items.EquipmentSlots

	local function load(inv: any, eq: any)
		return InventorySave.load(db, items, config, inv, eq)
	end

	t:test("SaveSchema v3: new characters get an empty 60-slot inventory and empty equipment", function()
		expectEqual(SaveSchema.CURRENT_VERSION, 3)
		expectEqual(SaveSchema.DEFAULT_INVENTORY_CAPACITY, config.Capacity)
		local c = SaveSchema.createCharacter("c", "Archangel", "Trade")
		expectEqual(c.inventory.capacity, 60)
		expectEqual(#c.inventory.items, 0)
		expectEqual(#c.equipment.items, 0)
		expectEqual(#c.quarantine, 0)
	end)

	t:test("v2 -> v3 migration keeps progression and creates empty containers", function()
		local migrated: any = SaveSchema.migrate({
			schemaVersion = 2,
			activeCharacterId = "a",
			characters = {
				a = {
					id = "a",
					classId = "Archangel",
					gameMode = "SSF",
					level = 42,
					experience = 99,
					attributes = { strength = 1, dexterity = 2, intelligence = 3, vitality = 4 },
					inventory = {},
					equipment = {},
					bonusAttributePoints = 0,
					bonusSkillPoints = 0,
					skills = {},
				},
			},
			stash = { Trade = {}, SSF = {} },
		})
		local c = migrated.characters.a
		expectEqual(migrated.schemaVersion, 3)
		expectEqual(c.level, 42)
		expectEqual(c.experience, 99)
		expectEqual(c.attributes.intelligence, 3)
		expectEqual(c.inventory.capacity, 60)
		expectEqual(#c.inventory.items, 0)
		expectEqual(#c.equipment.items, 0)
		expectEqual(type(c.quarantine), "table")
		local state, quarantine = load(c.inventory, c.equipment)
		expectEqual(Inventory.count(state.inventory), 0)
		expectEqual(#quarantine, 0)
	end)

	t:test("v2 -> v3 migration carries old entries over for validation", function()
		local ring = ItemSerialize.serialize(Fixtures.item("ring_iron"))
		local migrated: any = SaveSchema.migrate({
			schemaVersion = 2,
			characters = { a = { inventory = { ring, { junk = true } }, equipment = {} } },
			stash = { Trade = {}, SSF = {} },
		})
		local c = migrated.characters.a
		expectEqual(#c.inventory.items, 2)
		local state, quarantine = load(c.inventory, c.equipment)
		expectEqual(Inventory.count(state.inventory), 1)
		expectEqual(#quarantine, 1, "invalid entry quarantined")
	end)

	t:test("inventory and equipment round-trip: same slots, ids and rolls (no reroll)", function()
		local state = Fixtures.state()
		local a = Fixtures.item("sword_rusted", { suffixes = { { id = "Strength_T3", values = { 20 } } } })
		local b = Fixtures.item("ring_ruby")
		local c = Fixtures.item("helmet_cap")
		state.inventory.slots[3] = a
		state.inventory.slots[47] = b
		state.equipment.Helmet = c
		local savedInv, savedEq = InventorySave.save(state, slots)
		local restored, quarantine = load(savedInv, savedEq)
		expectEqual(#quarantine, 0)
		expectTrue(ItemSerialize.equal(restored.inventory.slots[3], a), "slot 3 identical")
		expectTrue(ItemSerialize.equal(restored.inventory.slots[47], b), "slot 47 identical")
		expectTrue(ItemSerialize.equal(restored.equipment.Helmet, c), "helmet identical")
		expectEqual(restored.inventory.slots[3].suffixes[1].values[1], 20, "rolled value kept")
	end)

	t:test("duplicate item ids in saved data: first copy kept, later copies quarantined", function()
		local ring = Fixtures.item("ring_iron")
		local data = ItemSerialize.serialize(ring)
		local inv = { capacity = 60, items = { { slot = 1, item = data }, { slot = 2, item = data } } }
		local eq = { items = { { slot = "Ring1", item = data } } }
		local state, quarantine = load(inv, eq)
		expectEqual(state.equipment.Ring1.id, ring.id, "equipped copy wins")
		expectEqual(Inventory.count(state.inventory), 0, "inventory copies removed")
		expectEqual(#quarantine, 2)
		expectTrue(string.find(quarantine[1].reason, "duplicate") ~= nil, "reason recorded")
	end)

	t:test("invalid saved items are quarantined, never replaced", function()
		local good = ItemSerialize.serialize(Fixtures.item("belt_rope"))
		local bad = ItemSerialize.serialize(Fixtures.item("belt_rope"))
		bad.implicits[1].values[1] = 999999 -- out of range
		local preview = ItemSerialize.serialize(Fixtures.item("belt_rope", { origin = "Dev" }))
		local inv = {
			capacity = 60,
			items = { { slot = 1, item = good }, { slot = 2, item = bad }, { slot = 3, item = preview }, "junk" },
		}
		local state, quarantine = load(inv, nil)
		expectEqual(Inventory.count(state.inventory), 1)
		expectEqual(state.inventory.slots[1].id, good.id)
		expectEqual(#quarantine, 3)
	end)

	t:test("misplaced equipment moves to the inventory; bad slot indices are repaired", function()
		local ring = ItemSerialize.serialize(Fixtures.item("ring_iron"))
		local shield = ItemSerialize.serialize(Fixtures.item("shield_buckler"))
		local staff = ItemSerialize.serialize(Fixtures.item("staff_pilgrim"))
		local belt = ItemSerialize.serialize(Fixtures.item("belt_rope"))
		local eq = {
			items = {
				{ slot = "Helmet", item = ring }, -- wrong slot
				{ slot = "MainHand", item = staff },
				{ slot = "OffHand", item = shield }, -- invalid with a two-hander
			},
		}
		local inv = { capacity = 60, items = { { slot = 999, item = belt } } }
		local state, quarantine = load(inv, eq)
		expectEqual(#quarantine, 0)
		expectEqual(state.equipment.Helmet, nil)
		expectEqual(state.equipment.OffHand, nil)
		expectEqual(state.equipment.MainHand.id, staff.id)
		expectEqual(Inventory.count(state.inventory), 3)
		expectTrue((require("../src/shared/Inventory/Loadout").checkInvariants(state, Fixtures.context())), "valid")
	end)

	t:test("saved capacity is bounded and never below the default", function()
		local state = load({ capacity = 10, items = {} }, nil)
		expectEqual(state.inventory.capacity, 60)
		state = load({ capacity = 100000, items = {} }, nil)
		expectEqual(state.inventory.capacity, 60)
		state = load({ capacity = 120, items = {} }, nil)
		expectEqual(state.inventory.capacity, 120)
	end)

	t:test("full inventory while restoring quarantines the overflow instead of dropping it", function()
		local list = {}
		for index = 1, 60 do
			list[index] = { slot = index, item = ItemSerialize.serialize(Fixtures.item("belt_rope")) }
		end
		local helmetInRingSlot = { slot = "Ring1", item = ItemSerialize.serialize(Fixtures.item("helmet_cap")) }
		local state, quarantine = load({ capacity = 60, items = list }, { items = { helmetInRingSlot } })
		expectEqual(Inventory.count(state.inventory), 60)
		expectEqual(#quarantine, 1)
	end)
end
