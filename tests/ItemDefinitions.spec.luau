--!strict
-- P2.1: item definition database (bases, affixes, uniques, slots, wings separation).
local ItemDb = require("../src/shared/Items/ItemDb")
local Items = require("../src/shared/Config/Items/Items")

local function rawWith(overrides: { [string]: any }): any
	local raw = table.clone(ItemDb.Raw) :: any
	for key, value in overrides do
		raw[key] = value
	end
	return raw
end

local function validBase(): { [string]: any }
	return {
		id = "test_sword",
		name = "Test Sword",
		type = "Sword",
		level = 1,
		str = 0,
		dex = 0,
		int = 0,
		minItemLevel = 1,
		weight = 100,
		damage = { Physical = { 2, 5 } },
		attacksPerSecond = 1.4,
		critChance = 0.05,
		implicits = {},
		tags = { "Weapon", "Melee", "Attack" },
	}
end

local function errorsFor(bases: { any }): { string }
	local _, errors = ItemDb.build(rawWith({ Bases = bases, Uniques = {} }))
	return errors
end

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	t:test("live database builds without errors", function()
		local db, errors = ItemDb.build(ItemDb.Raw)
		expectEqual(#errors, 0, table.concat(errors, "; "))
		expectTrue(#db.baseList >= 30 and #db.baseList <= 40, "30-40 bases, got " .. #db.baseList)
		expectTrue(db.familyCount >= 30, "affix families")
		expectTrue(#db.affixList > 100, "affix tiers")
		expectEqual(#db.uniqueList, 1, "one unique fixture")
	end)

	t:test("ten equipment slots plus a separate Wings panel slot", function()
		expectEqual(#Items.EquipmentSlots, 10)
		expectEqual(#Items.PanelSlots, 11)
		expectEqual(table.find(Items.EquipmentSlots, "Wings"), nil)
		expectTrue(table.find(Items.PanelSlots, "Wings") ~= nil)
	end)

	t:test("wings are never bases, types, categories or affix targets", function()
		local db = ItemDb.default()
		expectEqual(Items.Types.Wings, nil)
		expectEqual(Items.Categories.Wings, nil)
		for _, base in db.baseList do
			expectTrue(not base.tags.Wings and table.find(base.slots, "Wings") == nil, base.id)
		end
		for _, affix in db.affixList do
			expectEqual(affix.categories.Wings, nil, affix.id)
		end
		local bad = validBase()
		bad.tags = { "Wings" }
		expectTrue(#errorsFor({ bad }) > 0, "a base tagged Wings is rejected")
	end)

	t:test("every required equipment type and category has a representative base", function()
		local db = ItemDb.default()
		local seen = {}
		for _, base in db.baseList do
			seen[base.type] = true
		end
		for typeId in Items.Types do
			expectTrue(seen[typeId], "no base for " .. typeId)
		end
	end)

	t:test("rare capacities are category-specific (no universal six-affix limit)", function()
		local c = Items.Categories
		expectEqual(c.OneHandWeapon.prefixes + c.OneHandWeapon.suffixes, 6)
		expectEqual(c.TwoHandWeapon.prefixes + c.TwoHandWeapon.suffixes, 8)
		expectEqual(c.BodyArmour.prefixes + c.BodyArmour.suffixes, 8)
		expectEqual(c.Focus.prefixes, 2)
		expectEqual(c.Focus.suffixes, 3)
		expectEqual(c.Quiver.prefixes, 2)
		expectEqual(c.Ring.prefixes + c.Ring.suffixes, 4)
	end)

	t:test("base fields are filled from the equipment type", function()
		local db = ItemDb.default()
		local bow = db.bases.bow_short
		expectEqual(bow.category, "TwoHandWeapon")
		expectEqual(bow.hands, 2)
		local ring = db.bases.ring_iron
		expectTrue(table.find(ring.slots, "Ring1") ~= nil and table.find(ring.slots, "Ring2") ~= nil)
	end)

	t:test("valid base accepted; invalid bases rejected with a reason", function()
		expectEqual(#errorsFor({ validBase() }), 0)
		local cases: { any } = {
			{
				"unknown type",
				function(b)
					b.type = "Spoon"
				end,
			},
			{
				"display name id",
				function(b)
					b.id = "Test Sword"
				end,
			},
			{
				"level 0",
				function(b)
					b.level = 0
				end,
			},
			{
				"min item level 256",
				function(b)
					b.minItemLevel = 256
				end,
			},
			{
				"zero weight",
				function(b)
					b.weight = 0
				end,
			},
			{
				"negative requirement",
				function(b)
					b.str = -1
				end,
			},
			{
				"inverted damage",
				function(b)
					b.damage = { Physical = { 9, 3 } }
				end,
			},
			{
				"unknown damage type",
				function(b)
					b.damage = { Poison = { 1, 2 } }
				end,
			},
			{
				"missing attack speed",
				function(b)
					b.attacksPerSecond = nil
				end,
			},
			{
				"bad implicit stat",
				function(b)
					b.implicits = {
						{
							id = "x",
							text = "x",
							stats = {
								{
									stat = "energyShield",
									op = "flat",
									scope = "Global",
									min = 1,
									max = 2,
									precision = 1,
								},
							},
						},
					}
				end,
			},
		}
		for _, case in cases do
			local base = validBase()
			case[2](base)
			expectTrue(#errorsFor({ base }) > 0, case[1] .. " should be rejected")
		end
		expectTrue(#errorsFor({ validBase(), validBase() }) > 0, "duplicate id rejected")
	end)

	t:test("affix tier ids are stable <family>_T<tier>; T0 never used by ordinary affixes", function()
		local db = ItemDb.default()
		for _, affix in db.affixList do
			expectEqual(affix.id, affix.familyId .. "_T" .. affix.tier)
			expectTrue(affix.tier >= 1 and affix.tier <= 5, affix.id)
		end
		local family = {
			id = "BadTier",
			kind = "Prefix",
			text = "{1}",
			name = "Bad",
			categories = { "Ring" },
			modTags = {},
			stats = { { stat = "maxLife", op = "flat", scope = "Global", precision = 1 } },
			tiers = { { tier = 0, ilvl = 1, weight = 1, rolls = { { 1, 2 } } } },
		}
		local _, errors = ItemDb.build(rawWith({ Affixes = { family } }))
		expectTrue(#errors > 0, "T0 affix rejected")
	end)

	t:test("affix definition checks: ranges, local scope, damage pairs, tier order", function()
		local function family(mutate: (any) -> ()): { string }
			local def = {
				id = "TestFamily",
				kind = "Suffix",
				text = "{1}",
				name = "of Testing",
				categories = { "Ring" },
				modTags = {},
				stats = { { stat = "maxLife", op = "flat", scope = "Global", precision = 1 } },
				tiers = {
					{ tier = 5, ilvl = 1, weight = 10, rolls = { { 1, 2 } } },
					{ tier = 4, ilvl = 10, weight = 5, rolls = { { 3, 4 } } },
				},
			}
			mutate(def)
			local _, errors = ItemDb.build(rawWith({ Affixes = { def } }))
			return errors
		end
		expectEqual(#family(function() end), 0)
		expectTrue(#family(function(d)
			d.tiers[1].rolls = { { 5, 1 } }
		end) > 0, "inverted roll range")
		expectTrue(#family(function(d)
			d.stats[1].scope = "Local"
		end) > 0, "maxLife cannot be local")
		expectTrue(#family(function(d)
			d.tiers[2].ilvl = 0
		end) > 0, "item level 0")
		expectTrue(#family(function(d)
			d.tiers[2].ilvl = 1
			d.tiers[1].ilvl = 20
		end) > 0, "higher tier unlocking first")
		expectTrue(#family(function(d)
			d.kind = "Infix"
		end) > 0, "kind")
		expectTrue(#family(function(d)
			d.stats = {
				{ stat = "fireDamageMin", op = "flat", scope = "Global", precision = 1 },
				{ stat = "fireDamageMax", op = "flat", scope = "Global", precision = 1 },
			}
			d.tiers = { { tier = 5, ilvl = 1, weight = 1, rolls = { { 1, 6 }, { 4, 8 } } } }
		end) > 0, "overlapping damage pair")
	end)

	t:test("tier item levels differ between families and reach into endgame", function()
		local db = ItemDb.default()
		local t1Levels = {}
		local maxT1 = 0
		for _, affix in db.affixList do
			if affix.tier == 1 then
				t1Levels[affix.ilvl] = true
				maxT1 = math.max(maxT1, affix.ilvl)
			end
		end
		local distinct = 0
		for _ in t1Levels do
			distinct += 1
		end
		expectTrue(distinct >= 5, "T1 thresholds not shared by all families")
		expectTrue(maxT1 >= 150, "some T1 affixes need deep progression")
		-- no T1 affix is reachable during the campaign (~level 60)
		for _, affix in db.affixList do
			if affix.tier == 1 then
				expectTrue(affix.ilvl > 60, affix.id .. " T1 reachable in the campaign")
			end
		end
	end)

	t:test("unique fixture: stable ids, tier 5-0, mods with ids", function()
		local db = ItemDb.default()
		local unique = db.uniques.unique_dawnbreaker
		expectTrue(unique ~= nil)
		expectTrue(unique.tier >= 0 and unique.tier <= 5)
		expectTrue(unique.modById.physPct ~= nil and unique.modById.addedHoly ~= nil)
		local bad = table.clone(ItemDb.Raw.Uniques[1])
		bad.tier = 6
		local _, errors = ItemDb.build(rawWith({ Uniques = { bad } }))
		expectTrue(#errors > 0, "tier 6 rejected")
	end)

	t:test("definitions are frozen (no shared mutable data)", function()
		local db = ItemDb.default()
		expectTrue(table.isfrozen(db.bases.sword_rusted))
		expectTrue(table.isfrozen(db.affixList[1]))
		expectTrue(table.isfrozen(db.affixList[1].stats[1]))
	end)
end
