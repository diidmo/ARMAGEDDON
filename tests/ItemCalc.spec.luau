--!strict
-- P2.1: local item stat calculation order, quality, modifier stacking, aggregation.
local ItemCalc = require("../src/shared/Items/ItemCalc")
local ItemDb = require("../src/shared/Items/ItemDb")
local ModifierMath = require("../src/shared/Items/ModifierMath")
local StatAggregator = require("../src/shared/Items/StatAggregator")
local Stats = require("../src/shared/Config/Items/Stats")
local EquipRules = require("../src/shared/Items/EquipRules")
local Items = require("../src/shared/Config/Items/Items")

local db = ItemDb.default()

local function item(fields: { [string]: any }): any
	local base = {
		schema = 1,
		id = "calc-1",
		baseId = "sword_rusted",
		rarity = "Normal",
		itemLevel = 50,
		quality = 0,
		origin = "Test",
		implicits = {},
		prefixes = {},
		suffixes = {},
	}
	for key, value in fields do
		base[key] = value
	end
	return base
end

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	t:test("modifier operations: flat, increased/reduced additive, more/less multiplicative", function()
		local acc = ModifierMath.new()
		ModifierMath.add(acc, "flat", 10)
		ModifierMath.add(acc, "increased", 0.5)
		ModifierMath.add(acc, "increased", 0.3)
		ModifierMath.add(acc, "reduced", 0.3)
		ModifierMath.add(acc, "more", 0.2)
		ModifierMath.add(acc, "more", 0.5)
		ModifierMath.add(acc, "less", 0.1)
		-- (100 + 10) × (1 + 0.5) × 1.2 × 1.5 × 0.9
		local expected = 110 * 1.5 * 1.2 * 1.5 * 0.9
		expectTrue(math.abs(ModifierMath.apply(100, acc) - expected) < 1e-9)
		local floor = ModifierMath.new()
		ModifierMath.add(floor, "reduced", 2)
		expectEqual(ModifierMath.apply(50, floor), 0, "multiplier never negative")
		expectTrue(not pcall(ModifierMath.add, acc, "times", 2))
	end)

	t:test("applying does not mutate the accumulator (no double application)", function()
		local acc = ModifierMath.new()
		ModifierMath.add(acc, "increased", 1)
		local first = ModifierMath.apply(10, acc)
		local second = ModifierMath.apply(10, acc)
		expectEqual(first, second)
		expectEqual(first, 20)
	end)

	t:test("weapon: base damage only (Rusted Sword 4-9, 1.45 APS, 5%)", function()
		local result = ItemCalc.compute(db, item({}))
		expectEqual(result.damage.Physical[1], 4)
		expectEqual(result.damage.Physical[2], 9)
		expectEqual(result.attacksPerSecond, 1.45)
		expectEqual(result.critChance, 0.05)
	end)

	t:test("calculation order: base -> quality -> flat (no increased)", function()
		-- base 4-9 with 20% quality => 4.8-10.8; + flat 10-20 => 14.8-30.8 => 15-31
		local result = ItemCalc.compute(
			db,
			item({
				rarity = "Magic",
				quality = 20,
				prefixes = { { id = "LocalAddedPhysical_T2", values = { 10, 20 } } },
			})
		)
		expectEqual(result.damage.Physical[1], 15)
		expectEqual(result.damage.Physical[2], 31)
	end)

	t:test("calculation order with increased: quality does not scale flat damage", function()
		local result = ItemCalc.compute(
			db,
			item({
				rarity = "Rare",
				name = "Test Edge",
				quality = 20,
				prefixes = {
					{ id = "LocalAddedPhysical_T2", values = { 10, 20 } },
					{ id = "LocalPhysicalPct_T3", values = { 0.5 } },
				},
			})
		)
		-- min: (4 × 1.2 + 10) × 1.5 = 22.2 -> 22 ; max: (9 × 1.2 + 20) × 1.5 = 46.2 -> 46
		expectEqual(result.damage.Physical[1], 22)
		expectEqual(result.damage.Physical[2], 46)
		-- if quality wrongly scaled flat damage: (4 + 10) × 1.2 × 1.5 = 25.2
		expectTrue(result.damage.Physical[1] ~= 25)
	end)

	t:test("local increased modifiers add together (implicit + affix + hybrid)", function()
		local result = ItemCalc.compute(
			db,
			item({
				baseId = "warhammer_abyssal",
				itemLevel = 200,
				rarity = "Rare",
				name = "Doom Bane",
				implicits = { { id = "phys", values = { 0.2 } } },
				prefixes = {
					{ id = "LocalPhysicalPct_T2", values = { 0.7 } },
					{ id = "LocalPhysicalAccuracy_T3", values = { 0.3, 60 } },
				},
			})
		)
		-- 110-190 × (1 + 0.2 + 0.7 + 0.3) = 242-418
		expectEqual(result.damage.Physical[1], 242)
		expectEqual(result.damage.Physical[2], 418)
		-- the hybrid's accuracy is global, the local % is not exported
		expectTrue(result.global.accuracy ~= nil and result.global.accuracy.flat == 60)
		expectEqual(result.global.physicalDamage, nil, "local modifier not counted globally")
	end)

	t:test("local attack speed and crit chance", function()
		local result = ItemCalc.compute(
			db,
			item({
				rarity = "Magic",
				suffixes = { { id = "LocalAttackSpeed_T5", values = { 0.1 } } },
				prefixes = {},
			})
		)
		expectEqual(result.attacksPerSecond, ModifierMath.roundTo(1.45 * 1.1, 0.01))
		local crit = ItemCalc.compute(
			db,
			item({ rarity = "Magic", suffixes = { { id = "LocalCritChance_T5", values = { 0.12 } } } })
		)
		expectEqual(crit.critChance, ModifierMath.roundTo(0.05 * 1.12, 0.0001))
	end)

	t:test("added elemental / holy damage appears as its own damage type", function()
		local result = ItemCalc.compute(
			db,
			item({
				rarity = "Magic",
				prefixes = { { id = "LocalAddedFire_T5", values = { 2, 4 } } },
			})
		)
		expectEqual(result.damage.Fire[1], 2)
		expectEqual(result.damage.Fire[2], 4)
		expectTrue(result.elementalDps > 0)
	end)

	t:test("armour quality: improves base defences, not flat added armour", function()
		local result = ItemCalc.compute(
			db,
			item({
				baseId = "body_plate",
				itemLevel = 80,
				rarity = "Rare",
				name = "Grim Shell",
				quality = 20,
				prefixes = {
					{ id = "LocalArmourFlat_T3", values = { 60 } },
					{ id = "LocalArmourPct_T3", values = { 0.5 } },
				},
			})
		)
		-- (480 × 1.2 + 60) × 1.5 = 954
		expectEqual(result.armour, 954)
	end)

	t:test("quality has no universal effect on accessories or off-hand foci", function()
		local ring0 =
			ItemCalc.compute(db, item({ baseId = "ring_ruby", implicits = { { id = "fireres", values = { 25 } } } }))
		local ring20 = ItemCalc.compute(
			db,
			item({ baseId = "ring_ruby", quality = 20, implicits = { { id = "fireres", values = { 25 } } } })
		)
		expectEqual(ring0.global.fireResistance.flat, ring20.global.fireResistance.flat)
		expectEqual(#Items.Categories.Focus.quality, 0)
	end)

	t:test("shield block: base + local flat", function()
		local result = ItemCalc.compute(
			db,
			item({
				baseId = "shield_buckler",
				rarity = "Magic",
				suffixes = { { id = "LocalBlock_T5", values = { 2 } } },
			})
		)
		expectEqual(result.blockChance, 22)
		expectEqual(result.armour, 12)
	end)

	t:test("requirements: item level alone never raises the level requirement", function()
		local normal = item({ itemLevel = 255 })
		expectEqual(ItemCalc.requirements(db, normal).level, 1)
		local withAffix = item({
			itemLevel = 255,
			rarity = "Magic",
			prefixes = { { id = "LocalPhysicalPct_T1", values = { 1.2 } } },
		})
		local req = ItemCalc.requirements(db, withAffix)
		expectEqual(req.level, math.floor(135 * Items.AffixLevelRequirementFactor))
		expectTrue(req.level < 255)
		expectEqual(req.str, 8)
	end)

	t:test("stat aggregation accepts every planned source including Wings", function()
		local totals, errors = StatAggregator.aggregate({
			{ source = "Base", modifiers = { { stat = "maxLife", op = "flat", value = 100 } } },
			{ source = "Items", modifiers = { { stat = "maxLife", op = "flat", value = 40 } } },
			{ source = "Wings", modifiers = { { stat = "maxLife", op = "increased", value = 0.1 } } },
			{ source = "Runes", modifiers = {} },
			{ source = "Passives", modifiers = { { stat = "maxLife", op = "more", value = 0.1 } } },
			{ source = "Effects", modifiers = {} },
			{ source = "Attributes", modifiers = {} },
		})
		expectEqual(#errors, 0)
		expectTrue(math.abs(ModifierMath.apply(0, totals.maxLife) - 140 * 1.1 * 1.1) < 1e-9)
		local _, bad = StatAggregator.aggregate({ { source = "Robux", modifiers = {} } })
		expectEqual(#bad, 1)
	end)

	t:test("resistances: 75% cap, max resistance modifiers, elemental vs Holy/Chaos", function()
		local totals = StatAggregator.aggregate({
			{
				source = "Items",
				modifiers = {
					{ stat = "fireResistance", op = "flat", value = 60 },
					{ stat = "allElementalResistance", op = "flat", value = 30 },
					{ stat = "holyResistance", op = "flat", value = 40 },
					{ stat = "maxColdResistance", op = "flat", value = 5 },
					{ stat = "maxLightningResistance", op = "flat", value = 50 },
				},
			},
		})
		expectEqual(StatAggregator.resistance(Stats, totals, "Fire"), 75)
		expectEqual(StatAggregator.resistance(Stats, totals, "Cold"), 30)
		expectEqual(StatAggregator.resistance(Stats, totals, "Holy"), 40, "all elemental does not apply to Holy")
		expectEqual(StatAggregator.resistance(Stats, totals, "Chaos"), 0)
		local high = StatAggregator.aggregate({
			{ source = "Items", modifiers = { { stat = "coldResistance", op = "flat", value = 200 } } },
			{ source = "Passives", modifiers = { { stat = "maxColdResistance", op = "flat", value = 50 } } },
		})
		expectEqual(StatAggregator.resistance(Stats, high, "Cold"), Stats.HardMaxResistance)
		expectEqual(Stats.Defs.energyShield, nil, "no Energy Shield")
		expectEqual(Stats.Defs.physicalResistance, nil, "no Physical Resistance (Armour instead)")
		expectEqual(table.find(Stats.DamageTypes, "Poison"), nil, "Poison is an ailment")
	end)

	t:test("equipment compatibility rules", function()
		expectTrue((EquipRules.isValidLoadout(Items, "Sword", "Shield")))
		expectTrue((EquipRules.isValidLoadout(Items, "Sword", "Dagger")), "dual wield")
		expectTrue((EquipRules.isValidLoadout(Items, "Bow", "Quiver")))
		expectEqual((EquipRules.isValidLoadout(Items, "Greatsword", "Shield")), false, "two-handed")
		expectEqual((EquipRules.isValidLoadout(Items, "Sword", "Quiver")), false, "quiver needs bow")
		expectEqual((EquipRules.isValidLoadout(Items, "Sceptre", "Wand")), false, "sceptre no dual wield")
		expectEqual((EquipRules.isValidLoadout(Items, nil, "Quiver")), false)
		expectEqual(EquipRules.canUseSlot(Items, "Ring", "Ring2"), true)
		expectEqual(EquipRules.canUseSlot(Items, "Ring", "Wings"), false)
	end)
end
