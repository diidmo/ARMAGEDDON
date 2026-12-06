--!strict
-- P2.2: tooltip lines, advanced info, search/filter, comparison and drop preview.
local Fixtures = require("./InventoryFixtures")
local InventoryView = require("../src/shared/Inventory/InventoryView")
local Loadout = require("../src/shared/Inventory/Loadout")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue
	local db = Fixtures.db

	local function kinds(lines: { any }, kind: string): { string }
		local out = {}
		for _, line in lines do
			if line.kind == kind then
				table.insert(out, line.text)
			end
		end
		return out
	end

	local function has(list: { string }, pattern: string): boolean
		for _, text in list do
			if string.find(text, pattern, 1, true) then
				return true
			end
		end
		return false
	end

	t:test("tooltip: unmet requirements are reqBad (red), met ones are req", function()
		local plate = Fixtures.item("body_plate")
		local low = InventoryView.tooltip(db, plate, { level = 10, attributes = { strength = 20 } })
		expectTrue(has(kinds(low, "reqBad"), "Requires Level 68"), "level red")
		expectTrue(has(kinds(low, "reqBad"), "Requires Str 140"), "strength red")
		local high = InventoryView.tooltip(db, plate, { level = 100, attributes = { strength = 200 } })
		expectEqual(#kinds(high, "reqBad"), 0)
		expectTrue(has(kinds(high, "req"), "Requires Level 68"), "level met")
	end)

	t:test("tooltip: advanced info shows affix kind, tier, range, scope, tags and status", function()
		local ring = Fixtures.item("ring_iron", { prefixes = { { id = "MaxLife_T1", values = { 90 } } } })
		local normal = InventoryView.tooltip(db, ring, { level = 255, attributes = {} })
		expectEqual(#kinds(normal, "advanced"), 0)
		local adv = InventoryView.tooltip(db, ring, { level = 255, attributes = {}, advanced = true })
		local advanced = kinds(adv, "advanced")
		expectTrue(has(advanced, "Prefix · T1"), "prefix tier")
		expectTrue(has(advanced, "value 90"), "rolled value")
		expectTrue(has(advanced, "(80–99)"), "range")
		expectTrue(has(advanced, "Global"), "scope")
		expectTrue(has(advanced, "active"), "status")
	end)

	t:test("tooltip: reserved modifiers are marked; display-only resistances labelled", function()
		local ring = Fixtures.item("ring_iron", { suffixes = { { id = "FireResistance_T1", values = { 32 } } } })
		local adv = InventoryView.tooltip(db, ring, { level = 255, attributes = {}, advanced = true })
		expectTrue(has(kinds(adv, "advanced"), "display only"), "resistance display only")
		local gloves = Fixtures.item("gloves_wraps", { suffixes = { { id = "LifeOnHit_T5", values = { 2 } } } })
		local lines = InventoryView.tooltip(db, gloves, { level = 255, attributes = {}, advanced = true })
		expectEqual(#kinds(lines, "reserved"), 1)
		expectTrue(has(kinds(lines, "advanced"), "RESERVED"), "reserved label")
	end)

	t:test("tooltip: inactive equipped item says it grants no stats", function()
		local lines =
			InventoryView.tooltip(db, Fixtures.item("ring_iron"), { level = 1, attributes = {}, inactive = true })
		expectTrue(has(kinds(lines, "reqBad"), "grants no stats"), "inactive line")
	end)

	t:test("search: name, base, category, rarity, modifier text; category filter", function()
		local ring = Fixtures.item("ring_iron", { prefixes = { { id = "MaxLife_T1", values = { 90 } } } })
		expectTrue(InventoryView.matches(db, ring, "", nil), "empty query")
		expectTrue(InventoryView.matches(db, ring, "iron", nil), "base name")
		expectTrue(InventoryView.matches(db, ring, "RING", nil), "category, case-insensitive")
		expectTrue(InventoryView.matches(db, ring, "magic", nil), "rarity")
		expectTrue(InventoryView.matches(db, ring, "maximum life", nil), "modifier text")
		expectTrue(not InventoryView.matches(db, ring, "sword", nil), "no match")
		expectTrue(InventoryView.matches(db, ring, nil, "Ring"), "category filter")
		expectTrue(not InventoryView.matches(db, ring, nil, "Helmet"), "category filter excludes")
		expectTrue(InventoryView.matches(db, ring, "%[(", nil) == false, "patterns are plain text")
	end)

	t:test("compare targets: rings both slots, two-hander includes displaced off-hand", function()
		local items = Fixtures.items
		local ringTargets = InventoryView.compareTargets(db, items, {}, Fixtures.item("ring_iron"))
		expectEqual(#ringTargets, 2)
		local equipment = { MainHand = Fixtures.item("wand_ash"), OffHand = Fixtures.item("focus_votive") }
		local staff = InventoryView.compareTargets(db, items, equipment, Fixtures.item("staff_pilgrim"))
		expectEqual(#staff, 1)
		expectEqual(#staff[1].slots, 2)
		local bowWithQuiver = { MainHand = Fixtures.item("bow_short"), OffHand = Fixtures.item("quiver_hide") }
		local bow = InventoryView.compareTargets(db, items, bowWithQuiver, Fixtures.item("bow_short"))
		expectEqual(#bow[1].slots, 1)
	end)

	t:test("compare: better stats green, worse red, unchanged omitted", function()
		local strong = Fixtures.item("ring_iron", { prefixes = { { id = "MaxLife_T1", values = { 90 } } } })
		local weak = Fixtures.item("ring_iron", { prefixes = { { id = "MaxLife_T5", values = { 10 } } } })
		local diff = InventoryView.compare(db, strong, { weak })
		expectEqual(#diff, 1)
		expectTrue(diff[1].better, "more life is better")
		expectTrue(string.find(diff[1].text, "+80", 1, true) ~= nil, diff[1].text)
		local reverse = InventoryView.compare(db, weak, { strong })
		expectTrue(not reverse[1].better, "less life is worse")
		expectEqual(#InventoryView.compare(db, strong, { strong }), 0)
	end)

	t:test("compare: weapon DPS stays weapon DPS (never spell damage)", function()
		local diff = InventoryView.compare(db, Fixtures.item("greatsword_worn"), {})
		local sawDps, sawSpell = false, false
		for _, entry in diff do
			sawDps = sawDps or string.find(entry.text, "DPS", 1, true) ~= nil
			sawSpell = sawSpell or string.find(entry.text, "Spell", 1, true) ~= nil
		end
		expectTrue(sawDps and not sawSpell, "dps only")
	end)

	t:test("drop preview runs the transaction on a copy (state untouched)", function()
		local state = Fixtures.state()
		local ctx = Fixtures.context()
		state.inventory.slots[1] = Fixtures.item("ring_iron")
		state.inventory.slots[2] = Fixtures.item("helmet_cap")
		local ok = InventoryView.dropAllowed(
			state,
			ctx,
			{ kind = "inventory", index = 1 },
			{ kind = "equipment", slot = "Ring2" }
		)
		expectTrue(ok, "ring to ring slot")
		local bad, reason = InventoryView.dropAllowed(
			state,
			ctx,
			{ kind = "inventory", index = 2 },
			{ kind = "equipment", slot = "Ring1" }
		)
		expectTrue(not bad, "helmet to ring slot refused")
		expectEqual(reason, "IncompatibleSlot")
		expectTrue(state.inventory.slots[1] ~= nil and state.equipment.Ring2 == nil, "original untouched")
		expectEqual(state.revision, 0)
		local moved = InventoryView.dropAllowed(
			state,
			ctx,
			{ kind = "inventory", index = 1 },
			{ kind = "inventory", index = 9 }
		)
		expectTrue(moved, "inventory move")
		local _ = Loadout
	end)
end
