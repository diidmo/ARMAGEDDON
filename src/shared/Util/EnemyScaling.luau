--!strict
--[[
	EnemyScaling – prototype monster-level scaling (Config/Enemies.Scaling) [Preliminary].
	Pure, unit-tested. Health, damage and level are scaled separately; XP comes from
	Util/Progression using the monster level.
]]

local EnemyScaling = {}

export type ScalingConfig = {
	HealthGrowth: number,
	DamageGrowth: number,
	MinLevel: number,
	MaxLevel: number,
	MaxHealth: number,
	MaxDamage: number,
}

local function finiteOr(value: number, fallback: number): number
	if value ~= value or value == math.huge or value == -math.huge then
		return fallback
	end
	return value
end

function EnemyScaling.clampLevel(config: ScalingConfig, level: any): number
	if type(level) ~= "number" or level ~= level then
		return config.MinLevel
	end
	return math.clamp(math.floor(level), config.MinLevel, config.MaxLevel)
end

--[[
	M8: level to feed health()/damage() for stats authored at `baseLevel` (normal enemies: 1).
	A boss authored at level 10 and spawned at level 10 -> 1 (unscaled, final values); at level
	12 -> 3 (two levels of growth). Never below MinLevel (no down-scaling yet).
]]
function EnemyScaling.relativeLevel(config: ScalingConfig, level: number, baseLevel: number?): number
	local clamped = EnemyScaling.clampLevel(config, level)
	return EnemyScaling.clampLevel(config, clamped - ((baseLevel or 1) - 1))
end

-- Whole-number max health at a level (at least 1, at most MaxHealth).
function EnemyScaling.health(config: ScalingConfig, baseHealth: number, level: number): number
	local value = baseHealth * config.HealthGrowth ^ (EnemyScaling.clampLevel(config, level) - 1)
	return math.clamp(math.floor(finiteOr(value, config.MaxHealth) + 0.5), 1, config.MaxHealth)
end

-- Whole-number damage range at a level (min <= max, each within 0..MaxDamage).
function EnemyScaling.damage(config: ScalingConfig, min: number, max: number, level: number): (number, number)
	local factor = config.DamageGrowth ^ (EnemyScaling.clampLevel(config, level) - 1)
	local low = math.clamp(math.floor(finiteOr(min * factor, config.MaxDamage) + 0.5), 0, config.MaxDamage)
	local high = math.clamp(math.floor(finiteOr(max * factor, config.MaxDamage) + 0.5), low, config.MaxDamage)
	return low, high
end

return EnemyScaling
