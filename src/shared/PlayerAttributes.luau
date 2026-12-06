--!strict
--[[
	Names of the attributes the server sets on each Player instance.
	The server is the only writer. Clients read them (e.g. the HUD); a client changing its own
	copy has no effect on the server.
]]

return table.freeze({
	Health = "Health",
	MaxHealth = "MaxHealth",
	Mana = "Mana",
	MaxMana = "MaxMana",
	Alive = "Alive",
	RespawnAt = "RespawnAt", -- workspace:GetServerTimeNow() of the next respawn, nil while alive

	ClassId = "ClassId",
	Level = "Level",
	Experience = "Experience",
	ExperienceToNext = "ExperienceToNext", -- 0 at the maximum level
	UnspentAttributePoints = "UnspentAttributePoints",
	UnspentSkillPoints = "UnspentSkillPoints",
	MaxLevel = "MaxLevel",

	-- Dodge (M7): server time when the next charge is ready (0 = ready), charges available/max.
	DodgeReadyAt = "DodgeReadyAt",
	DodgeCharges = "DodgeCharges",
	DodgeMaxCharges = "DodgeMaxCharges",

	-- Allocated attribute points (M6), attribute id -> attribute name.
	Attributes = table.freeze({
		strength = "Strength",
		dexterity = "Dexterity",
		intelligence = "Intelligence",
		vitality = "Vitality",
	}),

	-- Derived stats published by CharacterService (Util/CharacterStats keys -> attribute name).
	-- maxLife / maxMana are published as MaxHealth / MaxMana above.
	Stats = table.freeze({
		lifeRegen = "LifeRegen",
		manaRegen = "ManaRegen",
		increasedPhysicalAttackDamage = "IncreasedPhysicalAttackDamage",
		increasedSpellDamage = "IncreasedSpellDamage",
		increasedAttackSpeed = "IncreasedAttackSpeed",
		-- P2.2 equipment stats
		increasedHolyDamage = "IncreasedHolyDamage",
		increasedCritChance = "IncreasedCritChance",
		addedCritMultiplier = "AddedCritMultiplier",
		increasedCastSpeed = "IncreasedCastSpeed",
		movementSpeedMultiplier = "MovementSpeedMultiplier",
		fireResistance = "FireResistance",
		coldResistance = "ColdResistance",
		lightningResistance = "LightningResistance",
		holyResistance = "HolyResistance",
		chaosResistance = "ChaosResistance",
	}),
	-- P2.2: bonus attribute points from active equipment (attribute id -> attribute name).
	BonusAttributes = table.freeze({
		strength = "BonusStrength",
		dexterity = "BonusDexterity",
		intelligence = "BonusIntelligence",
		vitality = "BonusVitality",
	}),
	-- P2.2: JSON { stat: total } of reserved (not yet functional) global equipment stats,
	-- shown in the character panel as "not active yet".
	ReservedItemStats = "ReservedItemStats",

	-- JSON { [skillId]: Modifiers } of the player's active skill modifiers (M5: Studio test
	-- presets only). Clients use it for tooltips/local gating; the server never reads it back.
	SkillModifiers = "SkillModifiers",
})
