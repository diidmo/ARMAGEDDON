--!strict
-- The string require is the Lune (unit test) path; Roblox always takes the script branch.
--# selene: allow(incorrect_standard_library_use)
--[[
	DevLoadouts – fixed test kits for the STUDIO-ONLY inventory tools (P2.2). Pure Luau,
	unit-tested (every kit item must pass ItemValidate).

	A kit lists bases with chosen affix tier ids; `build` turns it into real item instances:
	  - every rolled value is the MIDPOINT of its range (deterministic, readable in tooltips)
	  - rare names come from the normal rare-name tables (midpoint picks)
	  - origin "DevGrant" (Config/Items/Items.Origins): granted by a developer in Studio,
	    equippable for testing, never part of a future economy
	  - ids come from the caller (the server id source), so repeated grants never share ids
	Kits are test data, not balance targets. ALL NUMBERS [Preliminary].
]]

local ItemGen = if script then require(script.Parent.Parent.Items.ItemGen) else require("../Items/ItemGen")
local ItemNames = if script then require(script.Parent.Parent.Items.ItemNames) else require("../Items/ItemNames")

local DevLoadouts = {}

export type KitItem = {
	baseId: string,
	rarity: string,
	itemLevel: number,
	prefixes: { string }?,
	suffixes: { string }?,
}

local function kit(label: string, items: { KitItem }): { label: string, items: { KitItem } }
	return { label = label, items = items }
end

DevLoadouts.Kits = {
	-- Level-1 friendly gear (Normal / Magic, low tiers).
	Starter = kit("Starter set", {
		{ baseId = "wand_ash", rarity = "Magic", itemLevel = 5, prefixes = { "SpellDamagePct_T5" } },
		{ baseId = "focus_votive", rarity = "Normal", itemLevel = 5 },
		{ baseId = "helmet_cap", rarity = "Normal", itemLevel = 5 },
		{ baseId = "body_robe", rarity = "Magic", itemLevel = 5, prefixes = { "MaxLife_T5" } },
		{ baseId = "gloves_wraps", rarity = "Normal", itemLevel = 5 },
		{ baseId = "boots_sandals", rarity = "Normal", itemLevel = 5 },
		{ baseId = "belt_rope", rarity = "Normal", itemLevel = 5 },
		{ baseId = "amulet_bone", rarity = "Normal", itemLevel = 5 },
		{ baseId = "ring_iron", rarity = "Magic", itemLevel = 5, suffixes = { "Intelligence_T5" } },
		{ baseId = "ring_iron", rarity = "Normal", itemLevel = 5 },
	}),
	-- Archangel caster: spell / holy / crit / cast speed / mana / movement on mid-level bases.
	Caster = kit("Archangel caster set", {
		{
			baseId = "sceptre_acolyte",
			rarity = "Rare",
			itemLevel = 40,
			prefixes = { "SpellDamagePct_T4", "MaxMana_T4" },
			suffixes = { "CastSpeed_T4", "CritMultiplier_T4" },
		},
		{
			baseId = "focus_votive",
			rarity = "Rare",
			itemLevel = 40,
			prefixes = { "SpellDamagePct_T4" },
			suffixes = { "Intelligence_T4", "ManaRegen_T4" },
		},
		{ baseId = "boots_sandals", rarity = "Magic", itemLevel = 40, prefixes = { "MovementSpeed_T5" } },
		{
			baseId = "amulet_bone",
			rarity = "Rare",
			itemLevel = 40,
			suffixes = { "AllAttributes_T4", "GlobalCritChance_T4" },
		},
		{
			baseId = "ring_iron",
			rarity = "Rare",
			itemLevel = 40,
			prefixes = { "MaxLife_T4" },
			suffixes = { "FireResistance_T4", "HolyResistance_T4" },
		},
		{ baseId = "ring_iron", rarity = "Magic", itemLevel = 40, suffixes = { "LifeRegen_T4" } },
	}),
	-- High-level gear: T1 rolls and late requirements (shows red requirements at low level).
	HighLevel = kit("High-level set", {
		{
			baseId = "wand_seraphic",
			rarity = "Rare",
			itemLevel = 160,
			prefixes = { "SpellDamagePct_T1" },
			suffixes = { "CastSpeed_T1", "CritMultiplier_T1" },
		},
		{
			baseId = "focus_halo",
			rarity = "Rare",
			itemLevel = 160,
			prefixes = { "MaxMana_T1" },
			suffixes = { "GlobalCritChance_T1" },
		},
		{ baseId = "helmet_crusader", rarity = "Magic", itemLevel = 160, prefixes = { "MaxLife_T1" } },
		{
			baseId = "body_plate",
			rarity = "Rare",
			itemLevel = 160,
			prefixes = { "MaxLife_T1" },
			suffixes = { "ColdResistance_T1", "LightningResistance_T1" },
		},
		{ baseId = "gloves_gauntlets", rarity = "Magic", itemLevel = 160, suffixes = { "Strength_T1" } },
		{ baseId = "boots_greaves", rarity = "Magic", itemLevel = 160, prefixes = { "MovementSpeed_T1" } },
		{ baseId = "belt_chain", rarity = "Magic", itemLevel = 160, suffixes = { "ChaosResistance_T2" } },
		{
			baseId = "ring_ruby",
			rarity = "Rare",
			itemLevel = 160,
			suffixes = { "Intelligence_T1", "FireResistance_T1" },
		},
	}),
}

DevLoadouts.Order = table.freeze({ "Starter", "Caster", "HighLevel" })

-- Deterministic "rng" that always picks the middle of a range.
local MIDPOINT = {
	int = function(min: number, max: number): number
		return math.floor((min + max) / 2)
	end,
}

local function rolls(db: any, ids: { string }?): { any }
	local list = {}
	for _, id in ids or {} do
		local affix = db.affixes[id]
		assert(affix, "DevLoadouts: unknown affix " .. id)
		table.insert(list, { id = id, values = ItemGen.rollStats(MIDPOINT, affix.stats) })
	end
	return list
end

-- One item from a kit entry. `newId()` returns a fresh unique instance id.
function DevLoadouts.buildItem(db: any, config: any, entry: KitItem, newId: () -> string): any
	local base = db.bases[entry.baseId]
	assert(base, "DevLoadouts: unknown base " .. entry.baseId)
	local implicits = {}
	for _, implicit in base.implicits do
		table.insert(implicits, { id = implicit.id, values = ItemGen.rollStats(MIDPOINT, implicit.stats) })
	end
	local item: any = {
		schema = config.SchemaVersion,
		id = newId(),
		baseId = base.id,
		rarity = entry.rarity,
		itemLevel = entry.itemLevel,
		quality = 0,
		origin = "DevGrant",
		implicits = implicits,
		prefixes = rolls(db, entry.prefixes),
		suffixes = rolls(db, entry.suffixes),
	}
	if entry.rarity == "Rare" then
		item.name = ItemNames.rareName(config, base.class, MIDPOINT)
	end
	return item
end

-- All items of a kit (nil for an unknown kit id).
function DevLoadouts.build(db: any, config: any, kitId: string, newId: () -> string): { any }?
	local selected = DevLoadouts.Kits[kitId]
	if not selected then
		return nil
	end
	local out = {}
	for _, entry in selected.items do
		table.insert(out, DevLoadouts.buildItem(db, config, entry, newId))
	end
	return out
end

return DevLoadouts
