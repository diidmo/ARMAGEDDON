--!strict
--[[
	Experience and leveling rules. ALL VALUES [Preliminary – experimental prototype formulas,
	not the final campaign or endgame curves]. Documented in docs/BALANCE.md.
	Pure data so it is unit-tested with Lune. Formulas live in Util/Progression.

	  XP to next level  = floor(Curve.Base × level ^ Curve.Exponent)
	  Normal monster XP = floor(MonsterXp.Base × monsterLevel ^ MonsterXp.Exponent)
	  Low-level penalty : no penalty up to FreeLevels below the player, then −PenaltyPerLevel
	                      per extra level, never below MinMultiplier; an eligible kill gives at
	                      least MinExperience. Monsters ABOVE the player give no extra bonus
	                      (their base XP is already higher).
]]

export type ExperienceConfig = {
	MaxLevel: number,
	AttributePointsPerLevel: number,
	SkillPointsPerLevel: number,
	Curve: { Base: number, Exponent: number },
	MonsterXp: { Base: number, Exponent: number },
	LowLevelPenalty: { FreeLevels: number, PenaltyPerLevel: number, MinMultiplier: number, MinExperience: number },
	RarityMultipliers: { [string]: number },
	DeathPenalty: number,
	KillCredit: string,
}

local Experience: ExperienceConfig = {
	MaxLevel = 255, -- [Approved]
	AttributePointsPerLevel = 3, -- [Approved] 762 at level 255
	SkillPointsPerLevel = 1, -- [Approved] 254 at level 255

	-- Prototype curve. Future campaign / endgame curves can be separate ExperienceConfig tables;
	-- every Util/Progression function takes the config as a parameter.
	Curve = { Base = 100, Exponent = 1.65 },
	MonsterXp = { Base = 25, Exponent = 1.3 },

	LowLevelPenalty = {
		FreeLevels = 10,
		PenaltyPerLevel = 0.05,
		MinMultiplier = 0.01,
		MinExperience = 1,
	},

	-- Future elite / boss multipliers (only Normal exists in Phase 1).
	RarityMultipliers = { Normal = 1, Elite = 1, Boss = 1 },

	-- Fraction of current-level XP lost on death. Phase 1 arena: 0 (no penalty) [Approved].
	DeathPenalty = 0,

	-- TEMPORARY multiplayer rule: the player who lands the killing blow receives the full XP.
	-- Final party XP distribution is NOT approved yet.
	KillCredit = "KillingBlow",
}

return table.freeze(Experience)
