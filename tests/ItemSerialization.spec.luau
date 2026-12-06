--!strict
-- P2.1: item validation, versioned serialization, presentation, batch statistics and
-- Studio Item Inspector request validation.
local ItemBatch = require("../src/shared/Items/ItemBatch")
local ItemDb = require("../src/shared/Items/ItemDb")
local ItemDevRequest = require("../src/shared/Items/ItemDevRequest")
local ItemGen = require("../src/shared/Items/ItemGen")
local ItemIds = require("../src/shared/Items/ItemIds")
local ItemPresent = require("../src/shared/Items/ItemPresent")
local ItemSerialize = require("../src/shared/Items/ItemSerialize")
local ItemValidate = require("../src/shared/Items/ItemValidate")
local Rng = require("../src/shared/Items/Rng")

local db = ItemDb.default()

local function rare(seed: number?): any
	local item = ItemGen.generate(
		db,
		{ itemLevel = 200, rarity = "Rare", category = "TwoHandWeapon", quality = 7 },
		Rng.seeded(seed or 11),
		ItemIds.newSource("ser")
	)
	return item
end

local function codes(item: any): { [string]: boolean }
	local _, problems = ItemValidate.validate(db, item)
	local set = {}
	for _, problem in problems do
		set[problem.code] = true
	end
	return set
end

local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local out = {}
	for key, child in value do
		out[key] = deepCopy(child)
	end
	return out
end

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	t:test("generated items validate", function()
		for seed = 1, 50 do
			local ok, problems = ItemValidate.validate(db, rare(seed))
			expectTrue(ok, problems[1] and problems[1].message)
		end
	end)

	t:test("malformed items rejected with specific codes", function()
		local cases: { any } = {
			{
				"Schema",
				function(i)
					i.schema = 99
				end,
			},
			{
				"Id",
				function(i)
					i.id = "Doom Bane"
				end,
			},
			{
				"Base",
				function(i)
					i.baseId = "missing_base"
				end,
			},
			{
				"Rarity",
				function(i)
					i.rarity = "Legendary"
				end,
			},
			{
				"ItemLevel",
				function(i)
					i.itemLevel = 300
				end,
			},
			{
				"Quality",
				function(i)
					i.quality = 25
				end,
			},
			{
				"Origin",
				function(i)
					i.origin = "Shop"
				end,
			},
			{
				"UnknownField",
				function(i)
					i.damageTotal = 9999
				end,
			},
			{
				"UnknownAffix",
				function(i)
					i.prefixes[1] = { id = "GodMode_T1", values = { 1 } }
				end,
			},
			{
				"RollRange",
				function(i)
					i.prefixes[1].values[1] = 1e6
				end,
			},
			{
				"RollCount",
				function(i)
					i.prefixes[1].values = {}
				end,
			},
			{
				"AffixKind",
				function(i)
					i.suffixes[1] = { id = i.prefixes[1].id, values = i.prefixes[1].values }
				end,
			},
			{
				"Name",
				function(i)
					i.name = nil
				end,
			},
			{
				"Unique",
				function(i)
					i.uniqueId = "unique_dawnbreaker"
				end,
			},
			{
				"Structure",
				function(i)
					i.prefixes = "lots"
				end,
			},
		}
		for _, case in cases do
			local item = rare()
			case[2](item)
			expectTrue(codes(item)[case[1]], "expected code " .. case[1])
		end
		expectEqual((ItemValidate.validate(db, nil)), false)
		expectEqual((ItemValidate.validate(db, "item")), false)
	end)

	t:test("validation catches duplicate groups, capacity, tier and precision violations", function()
		local item = rare()
		item.prefixes = {
			{ id = "LocalPhysicalPct_T5", values = { 0.2 } },
			{ id = "LocalPhysicalPct_T4", values = { 0.3 } },
		}
		expectTrue(codes(item).DuplicateGroup)
		local magic = rare()
		magic.rarity = "Magic"
		magic.name = nil
		expectTrue(codes(magic).Capacity, "magic with several affixes")
		local low = rare()
		low.itemLevel = 5
		low.baseId = "greatsword_worn"
		low.implicits = {}
		low.prefixes = { { id = "LocalPhysicalPct_T1", values = { 1.2 } } }
		low.suffixes = {}
		expectTrue(codes(low).AffixTier)
		local grid = rare()
		grid.prefixes = { { id = "LocalPhysicalPct_T5", values = { 0.155 } } }
		grid.suffixes = {}
		expectTrue(codes(grid).RollPrecision)
		local ring = rare()
		ring.baseId = "ring_iron"
		ring.implicits = { { id = "phys", values = { 1, 3 } } }
		ring.prefixes = { { id = "SpellDamagePct_T5", values = { 0.15 } } }
		ring.suffixes = {}
		expectTrue(codes(ring).AffixEligibility)
	end)

	t:test("serialization round trip is exact (no reroll)", function()
		for seed = 1, 40 do
			local item = rare(seed)
			local data = ItemSerialize.serialize(item)
			expectTrue(data ~= item, "serialized copy is a new table")
			local restored, err = ItemSerialize.deserialize(db, data)
			expectTrue(restored ~= nil, err)
			expectTrue(ItemSerialize.equal(restored, item), "round trip changed the item")
		end
		local unique =
			ItemGen.generate(db, { itemLevel = 20, rarity = "Unique" }, Rng.seeded(2), ItemIds.newSource("u"))
		local restored = ItemSerialize.deserialize(db, ItemSerialize.serialize(unique))
		expectTrue(ItemSerialize.equal(restored, unique))
	end)

	t:test("deserialize rejects malformed and hostile data safely", function()
		local function rejects(data: any, label: string)
			local item, err = ItemSerialize.deserialize(db, data)
			expectEqual(item, nil, label)
			expectTrue(type(err) == "string", label)
		end
		rejects(nil, "nil")
		rejects("text", "string")
		rejects({}, "empty")
		local noSchema = ItemSerialize.serialize(rare())
		noSchema.schema = nil
		rejects(noSchema, "no schema")
		local newer = ItemSerialize.serialize(rare())
		newer.schema = 2
		rejects(newer, "newer schema")
		local unknown = ItemSerialize.serialize(rare())
		unknown.baseId = "removed_base"
		rejects(unknown, "unknown base not regenerated")
		local fn = ItemSerialize.serialize(rare())
		fn.name = function() end :: any
		rejects(fn, "function value")
		local deep = ItemSerialize.serialize(rare())
		deep.prefixes[1].values = { { { { 1 } } } }
		rejects(deep, "deep nesting")
		local huge = ItemSerialize.serialize(rare())
		huge.name = string.rep("x", 500)
		rejects(huge, "long string")
		local nan = ItemSerialize.serialize(rare())
		nan.prefixes[1].values[1] = 0 / 0
		rejects(nan, "NaN")
		local many = ItemSerialize.serialize(rare())
		local big = {}
		for i = 1, 400 do
			big[i] = i
		end
		many.prefixes[1].values = big
		rejects(many, "too many values")
	end)

	t:test("schema migrations run step by step", function()
		local data = ItemSerialize.serialize(rare())
		data.schema = 0
		local item = ItemSerialize.deserialize(db, data)
		expectEqual(item, nil, "schema 0 has no migration")
		ItemSerialize.Migrations[0] = function(old)
			old.legacyField = nil
			return old
		end
		data.legacyField = 1
		local migrated, err = ItemSerialize.deserialize(db, data)
		ItemSerialize.Migrations[0] = nil
		expectTrue(migrated ~= nil, err)
		expectEqual(migrated.schema, 1)
	end)

	t:test("presentation: name, rarity colour, requirements, tier info, plain data", function()
		local item = rare(4)
		local view = ItemPresent.present(db, item)
		expectEqual(view.name, item.name)
		expectEqual(view.rarity, "Rare")
		expectEqual(#view.color, 3)
		expectTrue(#view.properties >= 3)
		expectEqual(#view.prefixes, #item.prefixes)
		for _, entry in view.prefixes do
			expectTrue(entry.tier >= 1 and entry.tier <= 5)
			expectTrue(type(entry.text) == "string" and not string.find(entry.text, "{"), entry.text)
		end
		local text = ItemPresent.toText(view)
		expectTrue(string.find(text, "Item Level 200") ~= nil)
		expectEqual(ItemPresent.formatNumber(0.15 * 100), "15")
		expectEqual(ItemPresent.formatNumber(2.5), "2.5")
		local magic = ItemGen.generate(
			db,
			{ itemLevel = 60, rarity = "Magic", baseId = "sword_rusted" },
			Rng.seeded(9),
			ItemIds.newSource("m")
		)
		local magicView = ItemPresent.present(db, magic :: any)
		expectTrue(string.find(magicView.name, "Rusted Sword", 1, true) ~= nil)
	end)

	t:test("batch statistics report distributions and finds violations", function()
		local report = ItemBatch.new()
		local rng, ids = Rng.seeded(17), ItemIds.newSource("bat")
		for _ = 1, 300 do
			local item, info = ItemGen.generate(db, { itemLevel = 255 }, rng, ids)
			ItemBatch.record(report, db, item, info)
		end
		expectEqual(report.total, 300)
		expectEqual(report.invalid, 0)
		expectEqual(report.roundTripFailures, 0)
		local bad = rare()
		bad.prefixes[1].values[1] = 1e6
		ItemBatch.record(report, db, bad, nil)
		local dup = rare()
		dup.prefixes = {
			{ id = "LocalPhysicalPct_T5", values = { 0.2 } },
			{ id = "LocalPhysicalPct_T4", values = { 0.3 } },
		}
		ItemBatch.record(report, db, dup, nil)
		expectEqual(report.invalid, 2)
		expectTrue(report.rollViolations >= 1)
		expectTrue(report.duplicateGroups >= 1)
		local lines = ItemBatch.summary(report)
		expectTrue(#lines >= 6 and #lines <= 10, "short summary")
	end)

	t:test("developer requests: valid ones normalised, invalid ones rejected", function()
		local ok = ItemDevRequest.validate(db, { action = "Generate", itemLevel = 60, rarity = "Rare", quality = 10 })
		expectTrue(ok ~= nil and ok.count == 1)
		local batch = ItemDevRequest.validate(db, { action = "Batch", itemLevel = 255, count = 1000 })
		expectEqual(batch.count, 1000)
		expectTrue(ItemDevRequest.validate(db, { action = "Clear" }) ~= nil)
		local bad: { any } = {
			nil,
			"Generate",
			{},
			{ action = "Spawn" },
			{ action = "Generate" },
			{ action = "Generate", itemLevel = 0 },
			{ action = "Generate", itemLevel = 256 },
			{ action = "Generate", itemLevel = 0 / 0 },
			{ action = "Generate", itemLevel = 10, quality = 21 },
			{ action = "Generate", itemLevel = 10, rarity = "Divine" },
			{ action = "Generate", itemLevel = 10, category = "Wings" },
			{ action = "Generate", itemLevel = 10, baseId = string.rep("x", 200) },
			{ action = "Generate", itemLevel = 10, typeId = 5 },
			{ action = "Batch", itemLevel = 10, count = 1001 },
			{ action = "Batch", itemLevel = 10, count = 0 },
			{ action = "Generate", itemLevel = 10, item = { id = "x" } },
			{ action = "Generate", itemLevel = 10, affixes = {} },
		}
		for index, request in bad do
			local result, reason = ItemDevRequest.validate(db, request)
			expectEqual(result, nil, "bad request " .. index)
			expectTrue(type(reason) == "string")
		end
	end)

	t:test("serialized items are independent copies", function()
		local item = rare()
		local data = ItemSerialize.serialize(item)
		data.prefixes[1].values[1] = -1
		expectTrue(item.prefixes[1].values[1] ~= -1)
		local copy = deepCopy(data)
		expectTrue(ItemSerialize.equal(copy, data))
	end)
end
