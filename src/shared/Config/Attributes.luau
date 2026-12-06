--!strict
--[[
	Primary attributes and automatic level scaling. ALL VALUES [Preliminary, experimental].
	Documented in docs/BALANCE.md. Formulas live in Util/CharacterStats (single source).
	Pure data so it is unit-tested with Lune.
]]

local Attributes = {
	-- Attribute ids are the keys of CharacterData.attributes (SaveSchema).
	Order = { "strength", "dexterity", "intelligence", "vitality" },

	DisplayNames = {
		strength = "Strength",
		dexterity = "Dexterity",
		intelligence = "Intelligence",
		vitality = "Vitality",
	},

	-- Bonus per allocated point. Fractions: 0.005 = 0.5% increased.
	PerPoint = {
		strength = { increasedPhysicalAttackDamage = 0.005 },
		dexterity = { increasedAttackSpeed = 0.0015 },
		intelligence = { increasedSpellDamage = 0.005, maxMana = 1 },
		vitality = { maxLife = 3, lifeRegen = 0.02 },
	},

	-- Automatic gains per level above 1 (in addition to allocated attributes).
	PerLevel = { maxLife = 2, maxMana = 1 },

	-- Allocation requests (server validation).
	MaxPointsPerRequest = 1000,
	MaxAttributeIdLength = 32, -- M10: longer attribute ids are rejected unread
	AllocationRequestBurst = 10,
	AllocationRequestsPerSecond = 10,
}

return table.freeze(Attributes)
