--!strict
--[[
	Item system configuration (P2.1 Item Foundation). Documented in docs/ITEMIZATION_DESIGN.md
	and docs/BALANCE.md (Items). Pure data – unit-tested with Lune.

	APPROVED STRUCTURE: ten ordinary equipment slots plus a separate permanent Wings panel slot
	(not an item – see docs/WING_PROGRESSION_DESIGN.md). Four ordinary rarities. Ordinary affix
	tiers are T5 (lowest) … T1 (highest); T0 is never used by ordinary affixes.
	PRELIMINARY VALUES: capacities, rarity weights, quality rules, requirement factor.
]]

local Items = {}

Items.SchemaVersion = 1 -- serialized item format (ItemSerialize; migrations in docs/TECHNICAL_DESIGN.md)

Items.MinItemLevel = 1
Items.MaxItemLevel = 255

-- Ten ordinary equipment slots (item slots).
Items.EquipmentSlots = table.freeze({
	"MainHand",
	"OffHand",
	"Helmet",
	"BodyArmour",
	"Gloves",
	"Boots",
	"Belt",
	"Amulet",
	"Ring1",
	"Ring2",
})

-- Eleven displayed equipment categories: the ten item slots + the permanent Wings slot.
-- Wings are NOT items: never generated, never in affix pools, inventory or drop pools.
Items.PanelSlots = table.freeze({
	"MainHand",
	"OffHand",
	"Helmet",
	"BodyArmour",
	"Gloves",
	"Boots",
	"Belt",
	"Amulet",
	"Ring1",
	"Ring2",
	"Wings",
})
Items.WingsPanelSlot = "Wings"

-- Equipment categories. capacity = rare prefix / suffix limits [Preliminary].
-- quality = which local base values ordinary quality improves (see ItemCalc).
export type Category = {
	class: string, -- "Weapon" | "OffHand" | "Armour" | "Accessory"
	prefixes: number,
	suffixes: number,
	quality: { string },
}

Items.Categories = table.freeze({
	OneHandWeapon = table.freeze({ class = "Weapon", prefixes = 3, suffixes = 3, quality = { "physical" } }),
	TwoHandWeapon = table.freeze({ class = "Weapon", prefixes = 4, suffixes = 4, quality = { "physical" } }),
	Shield = table.freeze({ class = "OffHand", prefixes = 3, suffixes = 3, quality = { "armour", "evasion" } }),
	Focus = table.freeze({ class = "OffHand", prefixes = 2, suffixes = 3, quality = {} }),
	Quiver = table.freeze({ class = "OffHand", prefixes = 2, suffixes = 3, quality = {} }),
	Helmet = table.freeze({ class = "Armour", prefixes = 3, suffixes = 3, quality = { "armour", "evasion" } }),
	BodyArmour = table.freeze({ class = "Armour", prefixes = 4, suffixes = 4, quality = { "armour", "evasion" } }),
	Gloves = table.freeze({ class = "Armour", prefixes = 3, suffixes = 3, quality = { "armour", "evasion" } }),
	Boots = table.freeze({ class = "Armour", prefixes = 3, suffixes = 3, quality = { "armour", "evasion" } }),
	Belt = table.freeze({ class = "Accessory", prefixes = 3, suffixes = 3, quality = {} }),
	Amulet = table.freeze({ class = "Accessory", prefixes = 3, suffixes = 3, quality = {} }),
	Ring = table.freeze({ class = "Accessory", prefixes = 2, suffixes = 2, quality = {} }),
} :: { [string]: Category })

-- Equipment types. slots = compatible equipment slots. hands = 1 or 2 (weapons).
-- dualWield: may also be equipped in the Off Hand next to another one-handed weapon.
-- offHandAllowed: off-hand types usable next to this main-hand type (two-handed weapons
-- occupy both weapon slots unless an off-hand type is listed, e.g. Bow + Quiver).
-- requiresMainHand: off-hand types that need specific main-hand types (Quiver → Bow).
export type EquipmentType = {
	category: string,
	slots: { string },
	hands: number?,
	dualWield: boolean?,
	offHandAllowed: { string }?,
	requiresMainHand: { string }?,
}

local ONE_HAND_OFFHANDS = { "Shield", "Focus" }

local function oneHand(dual: boolean): EquipmentType
	return table.freeze({
		category = "OneHandWeapon",
		slots = if dual then { "MainHand", "OffHand" } else { "MainHand" },
		hands = 1,
		dualWield = dual,
		offHandAllowed = ONE_HAND_OFFHANDS,
	})
end

local function twoHand(offHand: { string }?): EquipmentType
	return table.freeze({
		category = "TwoHandWeapon",
		slots = { "MainHand" },
		hands = 2,
		offHandAllowed = offHand or {},
	})
end

Items.Types = table.freeze({
	Sword = oneHand(true),
	Axe = oneHand(true),
	Mace = oneHand(true),
	Dagger = oneHand(true),
	Claw = oneHand(true),
	Wand = oneHand(true),
	Sceptre = oneHand(false),
	Greatsword = twoHand(),
	Greataxe = twoHand(),
	Warhammer = twoHand(),
	Staff = twoHand(),
	Bow = twoHand({ "Quiver" }),
	Shield = table.freeze({ category = "Shield", slots = { "OffHand" } }),
	Focus = table.freeze({ category = "Focus", slots = { "OffHand" } }),
	Quiver = table.freeze({ category = "Quiver", slots = { "OffHand" }, requiresMainHand = { "Bow" } }),
	Helmet = table.freeze({ category = "Helmet", slots = { "Helmet" } }),
	BodyArmour = table.freeze({ category = "BodyArmour", slots = { "BodyArmour" } }),
	Gloves = table.freeze({ category = "Gloves", slots = { "Gloves" } }),
	Boots = table.freeze({ category = "Boots", slots = { "Boots" } }),
	Belt = table.freeze({ category = "Belt", slots = { "Belt" } }),
	Amulet = table.freeze({ category = "Amulet", slots = { "Amulet" } }),
	Ring = table.freeze({ category = "Ring", slots = { "Ring1", "Ring2" } }),
} :: { [string]: EquipmentType })

-- Display order for developer tools.
Items.CategoryOrder = table.freeze({
	"OneHandWeapon",
	"TwoHandWeapon",
	"Shield",
	"Focus",
	"Quiver",
	"Helmet",
	"BodyArmour",
	"Gloves",
	"Boots",
	"Belt",
	"Amulet",
	"Ring",
})

Items.Rarities = table.freeze({ "Normal", "Magic", "Rare", "Unique" })

-- Rarity rules. Magic: at most 1 prefix and 1 suffix. Rare: category capacity.
Items.Magic = table.freeze({ MaxPrefixes = 1, MaxSuffixes = 1, TwoAffixChance = 0.5 })
Items.Rare = table.freeze({
	MinAffixes = 3,
	-- Relative weights for the total explicit affix count (filtered by the category capacity).
	CountWeights = table.freeze({ [3] = 40, [4] = 35, [5] = 15, [6] = 7, [7] = 2, [8] = 1 }),
})

-- Random rarity distribution used when no rarity is forced. [Preliminary – NOT final].
-- Uniques are never rolled randomly in P2.1 (no unique drop pools yet).
Items.DefaultRarityWeights = table.freeze({ Normal = 60, Magic = 30, Rare = 10 })

-- Ordinary affix tiers: 5 (lowest) … 1 (highest). T0 is reserved for uniques and runes.
Items.AffixTiers = table.freeze({ 5, 4, 3, 2, 1 })
Items.MinAffixTier = 1
Items.MaxAffixTier = 5
-- Unique tiers T5 … T0 (ITEMIZATION_DESIGN.md).
Items.MinUniqueTier = 0
Items.MaxUniqueTier = 5

-- Quality [Preliminary]: whole percent 0–20 for ordinary items.
Items.Quality = table.freeze({ Min = 0, Max = 20 })

-- Level requirement from rolled affixes [Preliminary]:
-- required level = max(base level, floor(highest affix tier item level × factor)).
Items.AffixLevelRequirementFactor = 0.6

-- Generation limits (bounded requests).
Items.MaxBatch = 1000
Items.MaxNameLength = 48
Items.MaxIdLength = 40
Items.MaxIdLengthDefinition = 48 -- base / affix / unique definition ids

-- Allowed item origins.
--   "Dev"      Studio Item Inspector preview: never in an inventory, never equipped.
--   "DevGrant" (P2.2) Studio developer tools granted it into a session inventory; may be
--              equipped for testing, must never enter a future persistent/production economy.
--   "Drop"     future loot drops (P2.3).  "Test" unit tests / server API default.
Items.Origins = table.freeze({ "Dev", "DevGrant", "Drop", "Test" })

-- Rarity colours (UI). Normal grey-white, Magic blue, Rare gold, Unique orange-bronze.
Items.RarityColors = table.freeze({
	Normal = table.freeze({ 200, 200, 200 }),
	Magic = table.freeze({ 110, 140, 255 }),
	Rare = table.freeze({ 240, 210, 90 }),
	Unique = table.freeze({ 214, 130, 54 }),
})

-- Rare name parts (two random words). Grouped by category class.
Items.RareNames = table.freeze({
	First = table.freeze({
		"Doom",
		"Grim",
		"Dawn",
		"Ash",
		"Storm",
		"Hallowed",
		"Ember",
		"Wrath",
		"Soul",
		"Gloom",
		"Seraph",
		"Hell",
		"Rune",
		"Blood",
		"Star",
		"Oath",
		"Dusk",
		"Sun",
		"Void",
		"Cinder",
	}),
	Second = table.freeze({
		Weapon = table.freeze({ "Bane", "Edge", "Song", "Fang", "Reaver", "Thirst", "Spire", "Brand", "Cry", "Bite" }),
		OffHand = table.freeze({ "Ward", "Guard", "Aegis", "Lantern", "Bastion", "Sigil", "Vigil", "Shelter" }),
		Armour = table.freeze({ "Shell", "Mantle", "Veil", "Hide", "Carapace", "Shroud", "Coat", "Crown", "Stride" }),
		Accessory = table.freeze({ "Loop", "Clasp", "Knot", "Coil", "Band", "Charm", "Heart", "Eye", "Circle" }),
	}),
})

return table.freeze(Items)
