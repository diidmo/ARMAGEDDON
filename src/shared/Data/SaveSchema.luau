--!strict
--[[
	SaveSchema
	Versioned player profile format and migrations.

	Phase 1: profiles live in memory only (no DataStore). The schema is versioned now so that
	persistence can be added later without breaking existing data.

	Pure module: no Roblox services, so it can be unit-tested with Lune.

	Adding a new version:
	  1. Increase CURRENT_VERSION.
	  2. Add MIGRATIONS[oldVersion] = function(data) ... return data end (transforms old -> old + 1).
	  3. Update the types and createDefaultProfile/createCharacter.
	  4. Add tests in tests/SaveSchema.spec.luau.
]]

local SaveSchema = {}

SaveSchema.CURRENT_VERSION = 3

-- = Config/Inventory.Capacity (checked by a unit test; SaveSchema stays dependency-free).
SaveSchema.DEFAULT_INVENTORY_CAPACITY = 60

export type GameMode = "Trade" | "SSF"

export type Attributes = {
	strength: number,
	dexterity: number,
	intelligence: number,
	vitality: number,
}

export type SavedInventory = {
	capacity: number,
	items: { { slot: number, item: any } },
}

export type SavedEquipment = {
	items: { { slot: string, item: any } },
}

export type CharacterData = {
	id: string,
	classId: string,
	gameMode: GameMode,
	level: number,
	experience: number,
	attributes: Attributes,
	unspentAttributePoints: number,
	unspentSkillPoints: number,
	-- v2: points from future quests/campaign rewards, so earned points stay verifiable:
	-- earned = (level - 1) × per-level points + bonus.
	bonusAttributePoints: number,
	bonusSkillPoints: number,
	skills: { [string]: number }, -- future class skill-tree investments: nodeId/skillId -> points
	-- v3 (P2.2): session save representation, see Inventory/InventorySave.
	inventory: SavedInventory,
	equipment: SavedEquipment,
	quarantine: { any }, -- invalid saved item data kept for inspection, never usable
	currency: { [string]: number }, -- currencyId -> amount (Phase 7)
	campaign: { [string]: any }, -- campaign progression (Phase 5)
	abyss: { [string]: any }, -- Abyss progression (Phase 6)
}

export type Profile = {
	schemaVersion: number,
	characters: { [string]: CharacterData },
	activeCharacterId: string?,
	stash: { Trade: { any }, SSF: { any } }, -- stashes are separated per game mode
}

local VALID_GAME_MODES: { [string]: boolean } = { Trade = true, SSF = true }

-- MIGRATIONS[v] upgrades a profile from version v to v + 1.
local MIGRATIONS: { [number]: (any) -> any } = {
	-- v1 -> v2 (M6): bonus point counters for future quest/campaign rewards.
	[1] = function(data)
		for _, character in data.characters or {} do
			character.bonusAttributePoints = character.bonusAttributePoints or 0
			character.bonusSkillPoints = character.bonusSkillPoints or 0
			character.skills = character.skills or {}
		end
		data.schemaVersion = 2
		return data
	end,
	-- v2 -> v3 (P2.2): inventory / equipment become slot-based containers. Old data was an
	-- (always empty in Phase 1) item array and a slot map; any entries are carried over as
	-- saved entries and validated by InventorySave on load (invalid ones are quarantined).
	[2] = function(data)
		for _, character in data.characters or {} do
			local oldInventory = character.inventory
			local items = {}
			if type(oldInventory) == "table" and oldInventory.items == nil then
				for index, entry in oldInventory do
					if type(index) == "number" then
						table.insert(items, { slot = index, item = entry })
					end
				end
			elseif type(oldInventory) == "table" and type(oldInventory.items) == "table" then
				items = oldInventory.items
			end
			character.inventory = { capacity = SaveSchema.DEFAULT_INVENTORY_CAPACITY, items = items }
			local oldEquipment = character.equipment
			local equipped = {}
			if type(oldEquipment) == "table" and oldEquipment.items == nil then
				for slot, entry in oldEquipment do
					if type(slot) == "string" then
						table.insert(equipped, { slot = slot, item = entry })
					end
				end
				table.sort(equipped, function(a, b)
					return a.slot < b.slot
				end)
			elseif type(oldEquipment) == "table" and type(oldEquipment.items) == "table" then
				equipped = oldEquipment.items
			end
			character.equipment = { items = equipped }
			character.quarantine = character.quarantine or {}
		end
		data.schemaVersion = 3
		return data
	end,
}

function SaveSchema.createDefaultProfile(): Profile
	return {
		schemaVersion = SaveSchema.CURRENT_VERSION,
		characters = {},
		activeCharacterId = nil,
		stash = { Trade = {}, SSF = {} },
	}
end

function SaveSchema.createCharacter(id: string, classId: string, gameMode: GameMode): CharacterData
	assert(type(id) == "string" and #id > 0, "character id must be a non-empty string")
	assert(type(classId) == "string" and #classId > 0, "classId must be a non-empty string")
	assert(VALID_GAME_MODES[gameMode], "invalid game mode")

	return {
		id = id,
		classId = classId,
		gameMode = gameMode,
		level = 1,
		experience = 0,
		attributes = { strength = 0, dexterity = 0, intelligence = 0, vitality = 0 },
		unspentAttributePoints = 0,
		unspentSkillPoints = 0,
		bonusAttributePoints = 0,
		bonusSkillPoints = 0,
		skills = {},
		inventory = { capacity = SaveSchema.DEFAULT_INVENTORY_CAPACITY, items = {} },
		equipment = { items = {} },
		quarantine = {},
		currency = {},
		campaign = {},
		abyss = {},
	}
end

--[[
	Upgrades raw stored data to CURRENT_VERSION.
	- nil -> fresh default profile.
	- Data from a NEWER version raises an error: it must never be downgraded or overwritten.
	Returns the migrated profile (may be the same table).
]]
function SaveSchema.migrate(raw: any): Profile
	if raw == nil then
		return SaveSchema.createDefaultProfile()
	end

	assert(type(raw) == "table", "profile data must be a table")
	local version = raw.schemaVersion
	assert(
		type(version) == "number" and version >= 1 and version % 1 == 0,
		"profile schemaVersion must be a positive integer"
	)

	if version > SaveSchema.CURRENT_VERSION then
		error(
			string.format(
				"profile schemaVersion %d is newer than supported version %d; refusing to load",
				version,
				SaveSchema.CURRENT_VERSION
			)
		)
	end

	local data = raw
	while data.schemaVersion < SaveSchema.CURRENT_VERSION do
		local from = data.schemaVersion
		local step = MIGRATIONS[from]
		assert(step ~= nil, string.format("missing migration from schemaVersion %d", from))
		data = step(data)
		assert(data.schemaVersion == from + 1, string.format("migration from %d did not bump schemaVersion", from))
	end

	return data :: Profile
end

-- Exposed for tests only.
SaveSchema._migrations = MIGRATIONS

return SaveSchema
