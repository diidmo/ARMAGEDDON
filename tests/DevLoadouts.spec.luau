--!strict
-- P2.2: Studio-only dev kits – every item valid, unique ids, DevGrant origin, never Dev previews.
local Fixtures = require("./InventoryFixtures")
local DevLoadouts = require("../src/shared/Inventory/DevLoadouts")
local ItemValidate = require("../src/shared/Items/ItemValidate")
local ItemIds = require("../src/shared/Items/ItemIds")
local ItemSerialize = require("../src/shared/Items/ItemSerialize")
local ItemsConfig = require("../src/shared/Config/Items/Items")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue
	local db = Fixtures.db

	t:test("every dev kit item passes ItemValidate and round-trips", function()
		local ids = ItemIds.newSource("devkit")
		for _, kitId in DevLoadouts.Order do
			local items = DevLoadouts.build(db, ItemsConfig, kitId, ids.next)
			expectTrue(items ~= nil and #items > 0, kitId .. " builds")
			for _, item in items :: any do
				local ok, problems = ItemValidate.validate(db, item)
				expectTrue(ok, kitId .. " " .. item.baseId .. ": " .. (problems[1] and problems[1].message or ""))
				expectEqual(item.origin, "DevGrant")
				local restored = ItemSerialize.deserialize(db, ItemSerialize.serialize(item))
				expectTrue(restored ~= nil and ItemSerialize.equal(restored, item), "round trip " .. item.baseId)
			end
		end
	end)

	t:test("repeated grants produce new unique ids", function()
		local ids = ItemIds.newSource("devkit2")
		local seen = {}
		for _ = 1, 3 do
			for _, item in DevLoadouts.build(db, ItemsConfig, "Caster", ids.next) :: any do
				expectTrue(seen[item.id] == nil, "duplicate id " .. item.id)
				seen[item.id] = true
			end
		end
	end)

	t:test("builds are deterministic apart from ids and unknown kits are rejected", function()
		local a = DevLoadouts.build(db, ItemsConfig, "HighLevel", ItemIds.newSource("a").next) :: any
		local b = DevLoadouts.build(db, ItemsConfig, "HighLevel", ItemIds.newSource("a").next) :: any
		expectTrue(ItemSerialize.equal(a[1], b[1]), "same midpoint rolls")
		expectEqual(DevLoadouts.build(db, ItemsConfig, "Nope", ItemIds.newSource("c").next), nil)
	end)

	t:test("DevGrant is a known origin; Dev previews stay non-equippable", function()
		expectTrue(table.find(ItemsConfig.Origins, "DevGrant") ~= nil, "DevGrant origin")
		local state = Fixtures.state()
		local preview = Fixtures.item("ring_iron", { origin = "Dev" })
		state.inventory.slots[1] = preview
		local Loadout = require("../src/shared/Inventory/Loadout")
		local result = Loadout.equip(state, Fixtures.context(), 1)
		expectEqual(result.ok, false)
		expectEqual(result.reason, "PreviewItem")
	end)
end
