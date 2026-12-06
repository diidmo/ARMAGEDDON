--!strict
-- P2.2: equip / unequip transactions, compatibility, requirements and atomic rollback.
local Fixtures = require("./InventoryFixtures")
local Inventory = require("../src/shared/Inventory/Inventory")
local Loadout = require("../src/shared/Inventory/Loadout")
local Requirements = require("../src/shared/Inventory/Requirements")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	local function snapshot(state: Loadout.State): string
		local parts = {}
		for index = 1, state.inventory.capacity do
			local item = state.inventory.slots[index]
			if item then
				table.insert(parts, index .. "=" .. item.id)
			end
		end
		for _, slot in Fixtures.items.EquipmentSlots do
			local item = state.equipment[slot]
			if item then
				table.insert(parts, slot .. "=" .. item.id)
			end
		end
		return table.concat(parts, ",") .. "#" .. state.revision
	end

	local function expectRejected(state: Loadout.State, result: Loadout.Result, reason: string, before: string)
		expectTrue(not result.ok, "rejected")
		expectEqual(result.reason, reason)
		expectEqual(snapshot(state), before, "state unchanged")
	end

	t:test("equip moves the item from the inventory into its slot", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		local helmet = Fixtures.item("helmet_cap")
		Fixtures.fill(state, { helmet })
		local result = Loadout.equip(state, ctx, 1, nil)
		expectTrue(result.ok, "equipped")
		expectEqual(state.equipment.Helmet, helmet)
		expectEqual(state.inventory.slots[1], nil)
		expectEqual(state.revision, 1)
		expectTrue((Loadout.checkInvariants(state, ctx)), "invariants hold")
	end)

	t:test("unequip moves the item to the first empty (or chosen) inventory slot", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		local helmet = Fixtures.item("helmet_cap")
		state.equipment.Helmet = helmet
		Fixtures.fill(state, { Fixtures.item("ring_iron") })
		expectTrue(Loadout.unequip(state, ctx, "Helmet", nil).ok, "unequipped")
		expectEqual(state.inventory.slots[2], helmet)
		expectEqual(state.equipment.Helmet, nil)
		expectTrue(Loadout.equip(state, ctx, 2, nil).ok, "re-equipped")
		expectTrue(Loadout.unequip(state, ctx, "Helmet", 30).ok, "to slot 30")
		expectEqual(state.inventory.slots[30], helmet)
	end)

	t:test("replacing equipment returns the old item to the source slot", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		local old, new = Fixtures.item("boots_sandals"), Fixtures.item("boots_greaves")
		state.equipment.Boots = old
		state.inventory.slots[9] = new
		expectTrue(Loadout.equip(state, ctx, 9, nil).ok, "replaced")
		expectEqual(state.equipment.Boots, new)
		expectEqual(state.inventory.slots[9], old)
	end)

	t:test("unequip onto an occupied inventory slot swaps when compatible", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		local old, new = Fixtures.item("gloves_wraps"), Fixtures.item("gloves_gauntlets")
		state.equipment.Gloves = old
		state.inventory.slots[4] = new
		expectTrue(Loadout.unequip(state, ctx, "Gloves", 4).ok, "swap")
		expectEqual(state.equipment.Gloves, new)
		expectEqual(state.inventory.slots[4], old)
		local before = snapshot(state)
		state.inventory.slots[5] = Fixtures.item("ring_iron")
		before = snapshot(state)
		expectRejected(state, Loadout.unequip(state, ctx, "Gloves", 5), "IncompatibleSlot", before)
	end)

	t:test("rings: right-click prefers an empty ring slot, then replaces Ring 1", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		local a, b, c = Fixtures.item("ring_iron"), Fixtures.item("ring_ruby"), Fixtures.item("ring_iron")
		Fixtures.fill(state, { a, b, c })
		expectTrue(Loadout.equip(state, ctx, 1, nil).ok, "first ring")
		expectEqual(state.equipment.Ring1, a)
		expectTrue(Loadout.equip(state, ctx, 2, nil).ok, "second ring")
		expectEqual(state.equipment.Ring2, b)
		expectEqual(Fixtures.config.RingReplaceSlot, "Ring1")
		expectTrue(Loadout.equip(state, ctx, 3, nil).ok, "third ring replaces Ring 1")
		expectEqual(state.equipment.Ring1, c)
		expectEqual(state.inventory.slots[3], a)
		expectTrue(Loadout.equip(state, ctx, 3, "Ring2").ok, "explicit Ring 2")
		expectEqual(state.equipment.Ring2, a)
		expectTrue(Loadout.swapEquipment(state, ctx, "Ring1", "Ring2").ok, "swap rings")
		expectEqual(state.equipment.Ring1, a)
		expectEqual(state.equipment.Ring2, c)
	end)

	t:test("items only fit compatible slots; the Wings slot never accepts items", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		Fixtures.fill(state, { Fixtures.item("helmet_cap"), Fixtures.item("ring_iron") })
		local before = snapshot(state)
		expectRejected(state, Loadout.equip(state, ctx, 1, "BodyArmour"), "IncompatibleSlot", before)
		expectRejected(state, Loadout.equip(state, ctx, 2, "Amulet"), "IncompatibleSlot", before)
		expectRejected(state, Loadout.equip(state, ctx, 1, "Wings"), "WingsSlot", before)
		expectRejected(state, Loadout.equip(state, ctx, 1, "Nonsense"), "IncompatibleSlot", before)
		expectRejected(state, Loadout.equip(state, ctx, 5, nil), "EmptySlot", before)
		expectRejected(state, Loadout.equip(state, ctx, 61, nil), "InvalidSlot", before)
	end)

	t:test("two-handed weapons displace the off hand into the inventory", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		local sword, shield, staff =
			Fixtures.item("sword_rusted"), Fixtures.item("shield_buckler"), Fixtures.item("staff_pilgrim")
		state.equipment.MainHand = sword
		state.equipment.OffHand = shield
		state.inventory.slots[1] = staff
		expectTrue(Loadout.equip(state, ctx, 1, nil).ok, "two-hander equipped")
		expectEqual(state.equipment.MainHand, staff)
		expectEqual(state.equipment.OffHand, nil)
		expectEqual(state.inventory.slots[1], sword)
		expectEqual(state.inventory.slots[2], shield)
		-- A shield cannot be added next to a two-hander.
		local before = snapshot(state)
		expectRejected(state, Loadout.equip(state, ctx, 2, nil), "WeaponConflict", before)
	end)

	t:test("two-handed weapon is rejected when the displaced off hand does not fit", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		state.equipment.MainHand = Fixtures.item("sword_rusted")
		state.equipment.OffHand = Fixtures.item("shield_buckler")
		for index = 1, 60 do
			state.inventory.slots[index] = Fixtures.item("belt_rope")
		end
		state.inventory.slots[60] = Fixtures.item("staff_pilgrim")
		local before = snapshot(state)
		expectRejected(state, Loadout.equip(state, ctx, 60, nil), "InventoryFull", before)
	end)

	t:test("bows accept quivers; quivers require a bow; shields and foci need a one-hander", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		local bow, quiver, wand, focus =
			Fixtures.item("bow_short"),
			Fixtures.item("quiver_hide"),
			Fixtures.item("wand_ash"),
			Fixtures.item("focus_votive")
		Fixtures.fill(state, { bow, quiver, wand, focus })
		local before = snapshot(state)
		expectRejected(state, Loadout.equip(state, ctx, 2, nil), "WeaponConflict", before)
		expectTrue(Loadout.equip(state, ctx, 1, nil).ok, "bow")
		expectTrue(Loadout.equip(state, ctx, 2, nil).ok, "quiver with bow")
		expectEqual(state.equipment.OffHand, quiver)
		before = snapshot(state)
		expectRejected(state, Loadout.equip(state, ctx, 4, nil), "WeaponConflict", before)
		-- Wand into the main hand: the quiver no longer fits and returns to the inventory.
		expectTrue(Loadout.equip(state, ctx, 3, nil).ok, "wand replaces bow")
		expectEqual(state.equipment.MainHand, wand)
		expectEqual(state.equipment.OffHand, nil)
		expectTrue(Loadout.equip(state, ctx, 4, nil).ok, "focus with wand")
		expectEqual(state.equipment.OffHand, focus)
	end)

	t:test("unequipping the bow also unequips the quiver (space permitting)", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		state.equipment.MainHand = Fixtures.item("bow_short")
		state.equipment.OffHand = Fixtures.item("quiver_hide")
		expectTrue(Loadout.unequip(state, ctx, "MainHand", nil).ok, "bow removed")
		expectEqual(state.equipment.OffHand, nil)
		expectEqual(Inventory.count(state.inventory), 2)
	end)

	t:test("dual wielding: one-handers may go into the off hand; sceptres may not", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		local a, b, sceptre =
			Fixtures.item("sword_rusted"), Fixtures.item("dagger_glass"), Fixtures.item("sceptre_acolyte")
		Fixtures.fill(state, { a, b, sceptre })
		expectTrue(Loadout.equip(state, ctx, 1, nil).ok, "main hand")
		expectTrue(Loadout.equip(state, ctx, 2, "OffHand").ok, "dual wield")
		local before = snapshot(state)
		expectRejected(state, Loadout.equip(state, ctx, 3, "OffHand"), "IncompatibleSlot", before)
		expectTrue(Loadout.swapEquipment(state, ctx, "MainHand", "OffHand").ok, "swap hands")
		expectEqual(state.equipment.MainHand, b)
	end)

	t:test("level requirement is enforced", function()
		local state = Fixtures.state()
		local plate = Fixtures.item("body_plate") -- level 68
		Fixtures.fill(state, { plate })
		local ctx = Fixtures.context(60)
		local before = snapshot(state)
		local result = Loadout.equip(state, ctx, 1, nil)
		expectRejected(state, result, "Level", before)
		expectEqual(result.detail, 68)
		expectTrue(Loadout.equip(state, Fixtures.context(68), 1, nil).ok, "at level 68")
	end)

	t:test("attribute requirements are enforced", function()
		local state = Fixtures.state()
		local maul = Fixtures.item("warhammer_maul") -- 24 Strength
		Fixtures.fill(state, { maul })
		local ctx = Fixtures.context(100, { strength = 20, dexterity = 0, intelligence = 0, vitality = 0 })
		local before = snapshot(state)
		local result = Loadout.equip(state, ctx, 1, nil)
		expectRejected(state, result, "Strength", before)
		expectEqual(result.detail, 24)
		local wand = Fixtures.item("wand_ash") -- 14 Intelligence
		state.inventory.slots[2] = wand
		before = snapshot(state)
		expectRejected(state, Loadout.equip(state, ctx, 2, nil), "Intelligence", before)
	end)

	t:test("an item cannot satisfy its own attribute requirement", function()
		local state = Fixtures.state()
		-- Iron Hatchet needs 14 Str / 6 Dex; this one grants +35 Strength itself.
		local hatchet = Fixtures.item("axe_hatchet", { suffixes = { { id = "Strength_T1", values = { 35 } } } })
		Fixtures.fill(state, { hatchet })
		local ctx = Fixtures.context(100, { strength = 0, dexterity = 10, intelligence = 0, vitality = 0 })
		local before = snapshot(state)
		expectRejected(state, Loadout.equip(state, ctx, 1, nil), "Strength", before)
	end)

	t:test("another active item's attribute bonus can satisfy a requirement", function()
		local state = Fixtures.state()
		local ring = Fixtures.item("ring_iron", { suffixes = { { id = "Strength_T1", values = { 30 } } } })
		local maul = Fixtures.item("warhammer_maul")
		state.equipment.Ring1 = ring
		Fixtures.fill(state, { maul })
		local ctx = Fixtures.context(100, { strength = 0, dexterity = 0, intelligence = 0, vitality = 0 })
		expectTrue(Loadout.equip(state, ctx, 1, nil).ok, "ring strength enables the maul")
	end)

	t:test("circular attribute dependencies never activate (least fixed point)", function()
		local ctx = Fixtures.context(100, { strength = 0, dexterity = 0, intelligence = 0, vitality = 0 })
		-- Each item needs Strength and grants Strength; neither is active without the other.
		local maul = Fixtures.item("warhammer_maul", { suffixes = { { id = "Strength_T1", values = { 30 } } } }) -- needs 24
		local hatchet = Fixtures.item("axe_hatchet", { suffixes = { { id = "Dexterity_T1", values = { 30 } } } }) -- 14 Str, 6 Dex
		local gloves = Fixtures.item("gloves_wraps", { suffixes = { { id = "Strength_T1", values = { 30 } } } }) -- needs 6 Dex
		local equipment = { MainHand = maul, Gloves = gloves }
		local active = Requirements.activeSet(ctx, Fixtures.items.EquipmentSlots, equipment)
		expectTrue(
			not active.MainHand and not active.Gloves,
			"maul (needs Str from gloves) and gloves (need Dex) inactive"
		)
		-- With the hatchet's Dex instead the chain still needs a starting point.
		equipment = { MainHand = hatchet, Gloves = gloves }
		active = Requirements.activeSet(ctx, Fixtures.items.EquipmentSlots, equipment)
		expectTrue(not active.MainHand and not active.Gloves, "mutual dependency: neither active")
		-- Give a real starting point: 6 allocated Dex activates the gloves, whose Str enables the hatchet.
		ctx.attributes.dexterity = 6
		active = Requirements.activeSet(ctx, Fixtures.items.EquipmentSlots, equipment)
		expectTrue(active.Gloves and active.MainHand, "chain resolves from a real starting point")
	end)

	t:test("removing an item whose bonus another item needs is rejected", function()
		local state = Fixtures.state()
		local ring = Fixtures.item("ring_iron", { suffixes = { { id = "Strength_T1", values = { 30 } } } })
		local maul = Fixtures.item("warhammer_maul")
		state.equipment.Ring1 = ring
		state.equipment.MainHand = maul
		local ctx = Fixtures.context(100, { strength = 0, dexterity = 0, intelligence = 0, vitality = 0 })
		local before = snapshot(state)
		local result = Loadout.unequip(state, ctx, "Ring1", nil)
		expectRejected(state, result, "WouldInvalidate", before)
		-- Replacing the ring with one without Strength is rejected too (lost modifiers count).
		state.inventory.slots[1] = Fixtures.item("ring_iron")
		before = snapshot(state)
		expectRejected(state, Loadout.equip(state, ctx, 1, "Ring1"), "WouldInvalidate", before)
		-- Unequipping the dependent maul first works, then the ring.
		expectTrue(Loadout.unequip(state, ctx, "MainHand", nil).ok, "maul off")
		expectTrue(Loadout.unequip(state, ctx, "Ring1", nil).ok, "ring off")
	end)

	t:test("equipment invalidated by a level/attribute reset stays equipped but inactive", function()
		local state = Fixtures.state()
		local plate = Fixtures.item("body_plate")
		state.equipment.BodyArmour = plate
		local ctx = Fixtures.context(10)
		local active = Requirements.activeSet(ctx, Fixtures.items.EquipmentSlots, state.equipment)
		expectTrue(not active.BodyArmour, "inactive")
		expectEqual(state.equipment.BodyArmour, plate, "never destroyed")
		local code, value = Requirements.explain(ctx, Fixtures.items.EquipmentSlots, state.equipment, "BodyArmour")
		expectEqual(code, "Level")
		expectEqual(value, 68)
		-- An inactive item can always be unequipped.
		expectTrue(Loadout.unequip(state, ctx, "BodyArmour", nil).ok, "unequip inactive item")
	end)

	t:test("rejected operations are atomic: nothing lost, duplicated or moved", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		state.equipment.MainHand = Fixtures.item("sword_rusted")
		state.equipment.OffHand = Fixtures.item("shield_buckler")
		for index = 1, 60 do
			state.inventory.slots[index] = Fixtures.item("belt_rope")
		end
		local staff = Fixtures.item("staff_pilgrim")
		state.inventory.slots[30] = staff
		local idsBefore = table.concat(Loadout.itemIds(state), ",")
		local before = snapshot(state)
		for _ = 1, 5 do
			expectTrue(not Loadout.equip(state, ctx, 30, nil).ok, "rejected")
			expectTrue(not Loadout.unequip(state, ctx, "Helmet", nil).ok, "empty slot rejected")
		end
		expectEqual(snapshot(state), before)
		expectEqual(table.concat(Loadout.itemIds(state), ","), idsBefore)
		expectTrue((Loadout.checkInvariants(state, ctx)), "invariants hold")
	end)

	t:test("full inventory: unequip is rejected and keeps the item equipped", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		local helmet = Fixtures.item("helmet_cap")
		state.equipment.Helmet = helmet
		for index = 1, 60 do
			state.inventory.slots[index] = Fixtures.item("belt_rope")
		end
		local before = snapshot(state)
		expectRejected(state, Loadout.unequip(state, ctx, "Helmet", nil), "InventoryFull", before)
		expectEqual(state.equipment.Helmet, helmet)
	end)

	t:test("preview (Dev) items can never be equipped", function()
		local state, ctx = Fixtures.state(), Fixtures.context()
		state.inventory.slots[1] = Fixtures.item("helmet_cap", { origin = "Dev" })
		local before = snapshot(state)
		expectRejected(state, Loadout.equip(state, ctx, 1, nil), "PreviewItem", before)
	end)

	t:test("locate finds items by instance id", function()
		local state = Fixtures.state()
		local ring, helmet = Fixtures.item("ring_iron"), Fixtures.item("helmet_cap")
		state.inventory.slots[12] = ring
		state.equipment.Helmet = helmet
		local where, at = Loadout.locate(state, ring.id)
		expectEqual(where, "inventory")
		expectEqual(at, 12)
		where, at = Loadout.locate(state, helmet.id)
		expectEqual(where, "equipment")
		expectEqual(at, "Helmet")
		expectEqual((Loadout.locate(state, "nope-1")), nil)
	end)
end
