--!strict
-- Shared fixtures for the P2.2 inventory / equipment specs (not a spec itself).
local ItemDb = require("../src/shared/Items/ItemDb")
local ItemGen = require("../src/shared/Items/ItemGen")
local ItemIds = require("../src/shared/Items/ItemIds")
local ItemValidate = require("../src/shared/Items/ItemValidate")
local Rng = require("../src/shared/Items/Rng")
local ItemsConfig = require("../src/shared/Config/Items/Items")
local InventoryConfig = require("../src/shared/Config/Inventory")
local Loadout = require("../src/shared/Inventory/Loadout")

local Fixtures = {}

Fixtures.db = ItemDb.default()
Fixtures.items = ItemsConfig
Fixtures.config = InventoryConfig

local counter = 0

-- A valid Normal item of `baseId`; `suffixes` / `prefixes` = { { id, values } } (affix ids).
function Fixtures.item(baseId: string, opts: { [string]: any }?): any
	counter += 1
	local options = opts or {}
	local ids = ItemIds.newSource("fx" .. counter)
	local item = ItemGen.generate(Fixtures.db, {
		itemLevel = options.itemLevel or 255,
		baseId = baseId,
		rarity = "Normal",
		origin = options.origin or "Test",
	}, Rng.seeded(counter), ids)
	assert(item, "fixture generation failed for " .. baseId)
	if options.suffixes or options.prefixes then
		item.rarity = "Magic"
		item.prefixes = options.prefixes or {}
		item.suffixes = options.suffixes or {}
		if #item.prefixes > 1 or #item.suffixes > 1 then
			item.rarity = "Rare"
			item.name = "Test Item"
		end
	end
	local ok, problems = ItemValidate.validate(Fixtures.db, item)
	assert(ok, "fixture invalid: " .. (problems[1] and problems[1].message or "?"))
	return item
end

function Fixtures.context(level: number?, attributes: { [string]: number }?): Loadout.Context
	return {
		db = Fixtures.db,
		items = ItemsConfig,
		config = InventoryConfig,
		level = level or 255,
		attributes = attributes or { strength = 500, dexterity = 500, intelligence = 500, vitality = 0 },
	}
end

function Fixtures.state(): Loadout.State
	return Loadout.newState(InventoryConfig.Capacity)
end

-- Puts items into the inventory starting at slot 1.
function Fixtures.fill(state: Loadout.State, list: { any })
	for index, item in list do
		state.inventory.slots[index] = item
	end
end

return Fixtures
