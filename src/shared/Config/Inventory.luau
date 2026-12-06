--!strict
--[[
	Inventory and equipment settings (P2.2) [Preliminary]. Documented in docs/BALANCE.md and
	docs/ITEMIZATION_DESIGN.md §12. Pure data – unit-tested with Lune.
]]

return table.freeze({
	Capacity = 60, -- ordinary inventory slots per character (one equipment item per slot)
	MaxCapacity = 240, -- hard bound for saved/requested capacities (future expansions)
	Columns = 6, -- UI grid: 6 columns × 10 rows = 60 slots

	-- Requests (client → server). One remote, validated in order: rate → shape → seq → revision.
	RequestBurst = 12,
	RequestsPerSecond = 8,
	MaxActionLength = 16,
	MaxItemIdLength = 40, -- = Config/Items.MaxIdLength

	-- Right-click a ring when both ring slots are occupied: replace this slot (documented rule).
	RingReplaceSlot = "Ring1",

	-- Automatic sort order: category (this order) → rarity (high first) → item level (high
	-- first) → base name (A–Z) → item instance id (A–Z, stable tie-breaker). Empty slots last.
	SortCategoryOrder = table.freeze({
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
	}),
	SortRarityOrder = table.freeze({ "Unique", "Rare", "Magic", "Normal" }),

	-- Movement speed from equipment: final walk speed multiplier is clamped to this range.
	MovementSpeedMultiplier = table.freeze({ Min = 0.5, Max = 2 }),
	-- Seconds the movement validator keeps the previous (higher) speed after a decrease.
	MovementSpeedGraceSeconds = 1.5,

	-- UI (Client/Controllers/InventoryController). Placeholder icons per category: a glyph
	-- and a tint. A base's visual.icon (rbxassetid, when real assets exist) replaces the glyph.
	ToggleKey = "I",
	SlotSize = 52, -- pixels at 1080p (square slots)
	SlotGap = 6,
	CategoryIcons = table.freeze({
		OneHandWeapon = table.freeze({ glyph = "†", tint = table.freeze({ 196, 196, 210 }) }),
		TwoHandWeapon = table.freeze({ glyph = "⚔", tint = table.freeze({ 210, 196, 180 }) }),
		Shield = table.freeze({ glyph = "⛨", tint = table.freeze({ 180, 170, 150 }) }),
		Focus = table.freeze({ glyph = "◉", tint = table.freeze({ 170, 190, 240 }) }),
		Quiver = table.freeze({ glyph = "➶", tint = table.freeze({ 190, 170, 130 }) }),
		Helmet = table.freeze({ glyph = "⛑", tint = table.freeze({ 180, 180, 190 }) }),
		BodyArmour = table.freeze({ glyph = "▣", tint = table.freeze({ 180, 170, 160 }) }),
		Gloves = table.freeze({ glyph = "✋", tint = table.freeze({ 190, 175, 160 }) }),
		Boots = table.freeze({ glyph = "▙", tint = table.freeze({ 170, 160, 150 }) }),
		Belt = table.freeze({ glyph = "═", tint = table.freeze({ 170, 150, 120 }) }),
		Amulet = table.freeze({ glyph = "♁", tint = table.freeze({ 230, 200, 120 }) }),
		Ring = table.freeze({ glyph = "○", tint = table.freeze({ 230, 200, 120 }) }),
	}),
	-- Equipment panel: slot positions (in slot units, relative to the silhouette's top-left)
	-- and empty-slot labels. Wings is a non-interactive placeholder (no wing items in P2.2).
	EquipmentLayout = table.freeze({
		Helmet = table.freeze({ x = 1.6, y = 0, label = "Helmet" }),
		Amulet = table.freeze({ x = 2.9, y = 0.5, label = "Amulet" }),
		MainHand = table.freeze({ x = 0, y = 1.3, label = "Main Hand", tall = true }),
		BodyArmour = table.freeze({ x = 1.6, y = 1.3, label = "Body", tall = true }),
		OffHand = table.freeze({ x = 3.2, y = 1.3, label = "Off Hand", tall = true }),
		Ring1 = table.freeze({ x = 0.6, y = 3.6, label = "Ring" }),
		Belt = table.freeze({ x = 1.6, y = 3.6, label = "Belt" }),
		Ring2 = table.freeze({ x = 2.6, y = 3.6, label = "Ring" }),
		Gloves = table.freeze({ x = 0.3, y = 4.7, label = "Gloves" }),
		Boots = table.freeze({ x = 2.9, y = 4.7, label = "Boots" }),
		Wings = table.freeze({ x = 1.6, y = 4.7, label = "Wings" }),
	}),
	NoticeSeconds = 2.5,

	-- Studio-only developer tools.
	DevFillMaxItems = 60,
})
