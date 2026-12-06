--!strict
-- P2.1: weighted item generation, rarity rules, affix eligibility and determinism.
local ItemDb = require("../src/shared/Items/ItemDb")
local ItemGen = require("../src/shared/Items/ItemGen")
local ItemIds = require("../src/shared/Items/ItemIds")
local ItemValidate = require("../src/shared/Items/ItemValidate")
local Rng = require("../src/shared/Items/Rng")

local db = ItemDb.default()

local function gen(params: any, seed: number?): (any, any)
	return ItemGen.generate(db, params, Rng.seeded(seed or 1), ItemIds.newSource("test"))
end

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	t:test("unique instance ids: never repeat, valid format, opaque", function()
		local ids = ItemIds.newSource("ab12")
		local seen = {}
		for _ = 1, 5000 do
			local id = ids.next()
			expectTrue(not seen[id], "duplicate id " .. id)
			expectTrue(ItemIds.isValid(id, 40), id)
			seen[id] = true
		end
		for _, bad in { "", "x", "Sword-1", "ab 12-1", "ab12-", "-1", 12, nil, string.rep("a", 50) .. "-1" } do
			expectEqual(ItemIds.isValid(bad, 40), false, tostring(bad))
		end
		expectTrue(not pcall(ItemIds.newSource, "bad token!"))
	end)

	t:test("item level boundaries: 1 and 255 accepted, 0 / 256 / fractions rejected", function()
		expectTrue((gen({ itemLevel = 1 })) ~= nil)
		expectTrue((gen({ itemLevel = 255 })) ~= nil)
		for _, bad in { 0, 256, 10.5, -3, 0 / 0, "50" } do
			local item, err = gen({ itemLevel = bad })
			expectEqual(item, nil, tostring(bad))
			expectTrue(type(err) == "string")
		end
	end)

	t:test("base eligibility follows item level and filters", function()
		for _, base in ItemGen.eligibleBases(db, 1) do
			expectEqual(base.minItemLevel, 1)
		end
		expectEqual(#ItemGen.eligibleBases(db, 255), #db.baseList)
		for _, base in ItemGen.eligibleBases(db, 100, { category = "Ring" }) do
			expectEqual(base.category, "Ring")
		end
		local item, err = gen({ itemLevel = 10, baseId = "body_carapace" })
		expectEqual(item, nil)
		expectTrue(string.find(err, "item level") ~= nil)
		local ok = gen({ itemLevel = 150, baseId = "body_carapace" })
		expectEqual(ok.baseId, "body_carapace")
		expectEqual((gen({ itemLevel = 50, baseId = "nope" })), nil, "unknown base")
		expectEqual((gen({ itemLevel = 50, category = "Ring", baseId = "sword_rusted" })), nil, "filter mismatch")
	end)

	t:test("normal items: base stats and implicits only", function()
		for seed = 1, 30 do
			local item = gen({ itemLevel = 100, rarity = "Normal" }, seed)
			expectEqual(#item.prefixes + #item.suffixes, 0)
			expectEqual(#item.implicits, #db.bases[item.baseId].implicits)
			expectEqual(item.name, nil)
		end
	end)

	t:test("magic items: 1-2 affixes, at most one prefix and one suffix", function()
		local counts = {}
		for seed = 1, 300 do
			local item = gen({ itemLevel = 120, rarity = "Magic" }, seed)
			expectTrue(#item.prefixes <= 1 and #item.suffixes <= 1)
			local n = #item.prefixes + #item.suffixes
			expectTrue(n >= 1 and n <= 2)
			counts[n] = (counts[n] or 0) + 1
		end
		expectTrue((counts[1] or 0) > 50 and (counts[2] or 0) > 50, "both counts occur")
	end)

	t:test("rare items respect category-specific capacities", function()
		local maxSeen = {}
		for _, category in db.config.CategoryOrder do
			local cap = db.config.Categories[category]
			for seed = 1, 120 do
				local item = gen({ itemLevel = 255, rarity = "Rare", category = category }, seed)
				expectTrue(#item.prefixes <= cap.prefixes, category .. " prefixes")
				expectTrue(#item.suffixes <= cap.suffixes, category .. " suffixes")
				expectTrue(#item.prefixes + #item.suffixes >= 1)
				expectTrue(type(item.name) == "string" and #item.name > 0, "rare name")
				maxSeen[category] = math.max(maxSeen[category] or 0, #item.prefixes + #item.suffixes)
			end
		end
		expectTrue(maxSeen.TwoHandWeapon > 6, "two-handed rares can exceed six affixes")
		expectTrue(maxSeen.Ring <= 4)
	end)

	t:test("unique fixture generation", function()
		local item = gen({ itemLevel = 30, rarity = "Unique" })
		expectEqual(item.uniqueId, "unique_dawnbreaker")
		expectEqual(item.baseId, "sword_rusted")
		expectEqual(#item.prefixes + #item.suffixes, 0)
		expectEqual(#item.uniqueMods, 3)
		expectTrue((ItemValidate.validate(db, item)))
		expectEqual((gen({ itemLevel = 30, rarity = "Unique", category = "Ring" })), nil, "no ring unique")
	end)

	t:test("affix tier eligibility: no tier above the item level; low tiers keep rolling", function()
		local lowTierAtMax = false
		for seed = 1, 200 do
			local item = gen({ itemLevel = 20, rarity = "Rare" }, seed)
			for _, key in { "prefixes", "suffixes" } do
				for _, entry in item[key] do
					expectTrue(db.affixes[entry.id].ilvl <= 20, entry.id)
				end
			end
			local high = gen({ itemLevel = 255, rarity = "Rare" }, seed)
			for _, entry in high.prefixes do
				if db.affixes[entry.id].tier == 5 then
					lowTierAtMax = true
				end
			end
		end
		expectTrue(lowTierAtMax, "T5 affixes still roll at item level 255")
	end)

	t:test("modifier groups: one affix per group; conflicts respected", function()
		local base = db.bases.sword_rusted
		local t3 = db.affixes.LocalPhysicalPct_T3
		expectEqual(ItemGen.isAffixEligible(base, 255, db.affixes.LocalPhysicalPct_T1, { t3 }), false)
		expectTrue(ItemGen.isAffixEligible(base, 255, db.affixes.LocalAttackSpeed_T1, { t3 }))
		-- explicit conflict via a fixture
		local a = table.clone(db.affixes.LocalAttackSpeed_T5) :: any
		a.conflicts = { [t3.group] = true }
		expectEqual(ItemGen.isAffixEligible(base, 255, a, { t3 }), false)
		expectEqual(ItemGen.isAffixEligible(base, 255, t3, { a }), false, "conflict checked both ways")
		for seed = 1, 300 do
			local item = gen({ itemLevel = 255, rarity = "Rare", category = "TwoHandWeapon" }, seed)
			local groups = {}
			for _, key in { "prefixes", "suffixes" } do
				for _, entry in item[key] do
					local group = db.affixes[entry.id].group
					expectTrue(not groups[group], "duplicate group " .. group)
					groups[group] = true
				end
			end
		end
	end)

	t:test("affix category and tag rules: no caster-only affix on a melee sword", function()
		local sword = db.bases.sword_rusted
		expectEqual(ItemGen.isAffixEligible(sword, 255, db.affixes.SpellDamagePct_T5, {}), false)
		expectTrue(ItemGen.isAffixEligible(db.bases.wand_ash, 255, db.affixes.SpellDamagePct_T5, {}))
		expectEqual(ItemGen.isAffixEligible(db.bases.wand_ash, 255, db.affixes.LifeOnHit_T5, {}), false, "excluded tag")
		expectEqual(ItemGen.isAffixEligible(sword, 255, db.affixes.MovementSpeed_T5, {}), false, "boots only")
		expectEqual(ItemGen.isAffixEligible(db.bases.helmet_cap, 255, db.affixes.LocalArmourFlat_T5, {}), false)
	end)

	t:test("weighted selection follows weights (seeded, tolerant bounds)", function()
		local rng = Rng.seeded(99)
		local hits = { 0, 0, 0 }
		for _ = 1, 6000 do
			local index = Rng.weightedIndex(rng, { 1, 2, 3 }) :: number
			hits[index] += 1
		end
		expectTrue(hits[1] > 800 and hits[1] < 1200, "w1 " .. hits[1])
		expectTrue(hits[3] > 2700 and hits[3] < 3300, "w3 " .. hits[3])
		expectEqual(Rng.weightedIndex(rng, { 0, 0 }), nil)
		-- T5 affixes are far more common than T1 at item level 255
		local tiers = {}
		for seed = 1, 400 do
			local item = gen({ itemLevel = 255, rarity = "Rare" }, seed)
			for _, key in { "prefixes", "suffixes" } do
				for _, entry in item[key] do
					local tier = db.affixes[entry.id].tier
					tiers[tier] = (tiers[tier] or 0) + 1
				end
			end
		end
		expectTrue((tiers[5] or 0) > (tiers[1] or 0) * 4, "T5 much more frequent than T1")
	end)

	t:test("rolled values stay inside ranges and on the precision grid", function()
		for seed = 1, 400 do
			local item = gen({ itemLevel = 255, rarity = "Rare" }, seed)
			local ok, problems = ItemValidate.validate(db, item)
			expectTrue(ok, problems[1] and problems[1].message)
		end
		local rng = Rng.seeded(5)
		local sawMin, sawMax = false, false
		for _ = 1, 500 do
			local value = ItemGen.rollValue(rng, 0.15, 0.24, 0.01)
			expectTrue(value >= 0.15 - 1e-9 and value <= 0.24 + 1e-9)
			expectTrue(math.abs(value * 100 - math.floor(value * 100 + 0.5)) < 1e-6)
			sawMin = sawMin or value == 0.15
			sawMax = sawMax or value == 0.24
		end
		expectTrue(sawMin and sawMax, "both range ends reachable")
		expectEqual(ItemGen.rollValue(rng, 10, 10, 1), 10, "fixed roll")
	end)

	t:test("multi-stat affixes roll every stat (damage min <= max, hybrid)", function()
		local rng = Rng.seeded(3)
		for _ = 1, 200 do
			local values = ItemGen.rollStats(rng, db.affixes.LocalAddedPhysical_T1.stats)
			expectEqual(#values, 2)
			expectTrue(values[1] <= values[2])
		end
		local hybrid = ItemGen.rollStats(rng, db.affixes.LocalPhysicalAccuracy_T3.stats)
		expectEqual(#hybrid, 2)
		expectEqual(db.affixes.LocalPhysicalAccuracy_T3.stats[2].stat, "accuracy")
	end)

	t:test("deterministic: same seed and parameters give identical items", function()
		for seed = 1, 20 do
			local a = gen({ itemLevel = 140, rarity = "Rare" }, seed)
			local b = gen({ itemLevel = 140, rarity = "Rare" }, seed)
			expectEqual(a.baseId, b.baseId)
			expectEqual(a.name, b.name)
			expectEqual(#a.prefixes, #b.prefixes)
			for index, entry in a.prefixes do
				expectEqual(entry.id, b.prefixes[index].id)
				expectEqual(entry.values[1], b.prefixes[index].values[1])
			end
		end
	end)

	t:test("independent instances: no shared tables between items", function()
		local ids = ItemIds.newSource("ind")
		local rng = Rng.seeded(8)
		local a = ItemGen.generate(db, { itemLevel = 50, baseId = "ring_iron", rarity = "Normal" }, rng, ids) :: any
		local b = ItemGen.generate(db, { itemLevel = 50, baseId = "ring_iron", rarity = "Normal" }, rng, ids) :: any
		expectTrue(a.id ~= b.id)
		expectTrue(a.implicits ~= b.implicits and a.implicits[1].values ~= b.implicits[1].values)
		local before = b.implicits[1].values[1]
		a.implicits[1].values[1] = 999
		expectEqual(b.implicits[1].values[1], before)
		expectEqual(db.bases.ring_iron.implicits[1].stats[1].min, 1, "definition untouched")
	end)

	t:test("exhausted affix pool: generation stops safely without looping", function()
		local raw = table.clone(ItemDb.Raw) :: any
		local onlyOne = {}
		for _, family in ItemDb.Raw.Affixes do
			if family.id == "MaxLife" then
				table.insert(onlyOne, family)
			end
		end
		raw.Affixes = onlyOne
		local small = ItemDb.build(raw)
		local rng, ids = Rng.seeded(4), ItemIds.newSource("ex")
		local item, info = ItemGen.generate(small, { itemLevel = 255, rarity = "Rare", baseId = "ring_iron" }, rng, ids)
		expectTrue(item ~= nil)
		expectEqual(#item.prefixes + #item.suffixes, 1, "only one family exists")
		expectTrue(info.exhausted or info.requested == 1)
		-- a base with no eligible affixes at all becomes Normal rather than looping
		local none = ItemGen.generate(small, { itemLevel = 255, rarity = "Magic", baseId = "quiver_hide" }, rng, ids)
		expectEqual(none.rarity, "Normal")
	end)

	t:test("bounded generation: invalid rarity, quality and origin rejected", function()
		expectEqual((gen({ itemLevel = 10, rarity = "Divine" })), nil)
		expectEqual((gen({ itemLevel = 10, quality = 21 })), nil)
		expectEqual((gen({ itemLevel = 10, quality = -1 })), nil)
		expectEqual((gen({ itemLevel = 10, origin = "Robux" })), nil)
		expectEqual(db.config.MaxBatch, 1000)
	end)

	t:test("generation context hook: rarity weights and increased rarity", function()
		local rares = 0
		for seed = 1, 200 do
			local item =
				gen({ itemLevel = 50, context = { rarityWeights = { Normal = 0, Magic = 0, Rare = 1 } } }, seed)
			if item.rarity == "Rare" then
				rares += 1
			end
		end
		expectEqual(rares, 200)
		local function countRares(bonus: number): number
			local n = 0
			for seed = 1, 400 do
				local item = gen({ itemLevel = 50, context = { increasedRarity = bonus } }, seed)
				if item.rarity == "Rare" then
					n += 1
				end
			end
			return n
		end
		expectTrue(countRares(3) > countRares(0), "increased rarity raises rare count")
	end)
end
