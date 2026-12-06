--!strict
--[[
	Progression – pure XP, leveling and attribute-allocation rules (unit-tested with Lune).
	Every function takes the experience config (Config/Experience) so future campaign or
	endgame curves can reuse the same code. Character tables follow SaveSchema.CharacterData.

	Point invariant (checked by isConsistent):
	  earned = (level − 1) × pointsPerLevel + bonus points (future quests/campaign)
	  earned = sum of allocated attributes + unspent points
]]

local Progression = {}

export type Config = {
	MaxLevel: number,
	AttributePointsPerLevel: number,
	SkillPointsPerLevel: number,
	Curve: { Base: number, Exponent: number },
	MonsterXp: { Base: number, Exponent: number },
	LowLevelPenalty: { FreeLevels: number, PenaltyPerLevel: number, MinMultiplier: number, MinExperience: number },
	RarityMultipliers: { [string]: number },
}

export type Character = {
	level: number,
	experience: number,
	attributes: { [string]: number },
	unspentAttributePoints: number,
	unspentSkillPoints: number,
	bonusAttributePoints: number?,
	bonusSkillPoints: number?,
}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

local function isWholeAtLeast(value: any, minimum: number): boolean
	return isFinite(value) and value % 1 == 0 and value >= minimum
end

-- XP needed to go from `level` to level + 1. 0 at (or above) the maximum level.
function Progression.experienceToNext(config: Config, level: number): number
	if level >= config.MaxLevel then
		return 0
	end
	return math.floor(config.Curve.Base * level ^ config.Curve.Exponent)
end

function Progression.monsterExperience(config: Config, monsterLevel: number): number
	return math.floor(config.MonsterXp.Base * math.max(1, monsterLevel) ^ config.MonsterXp.Exponent)
end

-- XP multiplier for killing a monster `monsterLevel` as a `playerLevel` character (0.01..1).
function Progression.levelPenaltyMultiplier(config: Config, playerLevel: number, monsterLevel: number): number
	local rule = config.LowLevelPenalty
	local below = playerLevel - monsterLevel
	if below <= rule.FreeLevels then
		return 1 -- includes monsters above the player: no extra bonus
	end
	return math.max(rule.MinMultiplier, 1 - rule.PenaltyPerLevel * (below - rule.FreeLevels))
end

--[[
	XP for one eligible kill. rarity defaults to "Normal"; increasedExperience is a future
	modifier hook (0.2 = 20% increased); multiplier is the monster's own experience multiplier
	(M8 bosses: The Gatekeeper ×10; normal enemies 1). Returns 0 at the maximum level.
]]
function Progression.killExperience(
	config: Config,
	playerLevel: number,
	monsterLevel: number,
	rarity: string?,
	increasedExperience: number?,
	multiplier: number?
): number
	if playerLevel >= config.MaxLevel then
		return 0
	end
	local base = Progression.monsterExperience(config, monsterLevel)
	local extra = multiplier or 1
	if extra ~= extra or extra == math.huge or extra < 0 then
		extra = 1
	end
	local value = base
		* Progression.levelPenaltyMultiplier(config, playerLevel, monsterLevel)
		* (config.RarityMultipliers[rarity or "Normal"] or 1)
		* (1 + math.max(0, increasedExperience or 0))
		* extra
	return math.max(config.LowLevelPenalty.MinExperience, math.floor(value))
end

--[[
	Whether an enemy removal pays experience: only real kills ("Killed") of XP-eligible enemies
	with a credited player. Clears, resets, dev spawns (by default) and dummies never pay.
]]
function Progression.isRewardableRemoval(reason: string, xpEligible: boolean, hasKiller: boolean): boolean
	return reason == "Killed" and xpEligible == true and hasKiller
end

function Progression.earnedAttributePoints(config: Config, character: Character): number
	return (character.level - 1) * config.AttributePointsPerLevel + (character.bonusAttributePoints or 0)
end

function Progression.earnedSkillPoints(config: Config, character: Character): number
	return (character.level - 1) * config.SkillPointsPerLevel + (character.bonusSkillPoints or 0)
end

function Progression.allocatedAttributePoints(character: Character): number
	local total = 0
	for _, value in character.attributes do
		total += value
	end
	return total
end

function Progression.isConsistent(config: Config, character: Character): boolean
	return character.level >= 1
		and character.level <= config.MaxLevel
		and character.unspentAttributePoints >= 0
		and character.unspentSkillPoints >= 0
		and Progression.allocatedAttributePoints(character) + character.unspentAttributePoints == Progression.earnedAttributePoints(
			config,
			character
		)
		and character.unspentSkillPoints == Progression.earnedSkillPoints(config, character)
end

--[[
	Adds XP (whole, positive amounts only; others are ignored). XP carries over between levels,
	one reward may grant several levels, the level never exceeds MaxLevel (XP is 0 there).
	Each level grants AttributePointsPerLevel and SkillPointsPerLevel.
	Returns the number of levels gained.
]]
function Progression.addExperience(config: Config, character: Character, amount: number): number
	if not isFinite(amount) or amount <= 0 or character.level >= config.MaxLevel then
		return 0
	end
	local gained = 0
	local experience = character.experience + math.floor(amount)
	local level = character.level
	while level < config.MaxLevel do
		local required = Progression.experienceToNext(config, level)
		if experience < required then
			break
		end
		experience -= required
		level += 1
		gained += 1
	end
	if level >= config.MaxLevel then
		level = config.MaxLevel
		experience = 0
	end
	character.level = level
	character.experience = experience
	character.unspentAttributePoints += gained * config.AttributePointsPerLevel
	character.unspentSkillPoints += gained * config.SkillPointsPerLevel
	return gained
end

-- Validates an allocation request. Returns (true, nil) or (false, reason).
function Progression.validateAllocation(
	character: Character,
	attributeId: any,
	amount: any,
	maxPerRequest: number
): (boolean, string?)
	if type(attributeId) ~= "string" or character.attributes[attributeId] == nil then
		return false, "InvalidAttribute"
	end
	if not isWholeAtLeast(amount, 1) or amount > maxPerRequest then
		return false, "InvalidAmount"
	end
	if amount > character.unspentAttributePoints then
		return false, "NotEnoughPoints"
	end
	return true, nil
end

-- Atomic: either everything changes or nothing does.
function Progression.allocate(
	character: Character,
	attributeId: any,
	amount: any,
	maxPerRequest: number
): (boolean, string?)
	local ok, reason = Progression.validateAllocation(character, attributeId, amount, maxPerRequest)
	if not ok then
		return false, reason
	end
	character.unspentAttributePoints -= amount
	character.attributes[attributeId] += amount
	return true, nil
end

-- Returns every allocated attribute point to the unspent pool.
function Progression.resetAttributes(config: Config, character: Character)
	for id in character.attributes do
		character.attributes[id] = 0
	end
	character.unspentAttributePoints = Progression.earnedAttributePoints(config, character)
end

-- Test helper (Studio dev commands): sets a level with consistent points (attributes reset).
function Progression.setLevel(config: Config, character: Character, level: number)
	character.level = math.clamp(math.floor(level), 1, config.MaxLevel)
	character.experience = 0
	Progression.resetAttributes(config, character)
	character.unspentSkillPoints = Progression.earnedSkillPoints(config, character)
end

-- Back to a fresh level-1 character (bonus points included in the reset).
function Progression.resetProgression(config: Config, character: Character)
	character.bonusAttributePoints = 0
	character.bonusSkillPoints = 0
	Progression.setLevel(config, character, 1)
end

return Progression
