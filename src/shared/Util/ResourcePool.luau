--!strict
--[[
	ResourcePool
	Pure health/mana state and rules. Used by the server (CharacterService) as the single source
	of truth. No Roblox APIs, so it is unit-tested with Lune.

	Invariants (enforced by every function):
	  0 <= health <= maxHealth, 0 <= mana <= maxMana
	  dead pools do not regenerate, take damage, heal or spend mana
	  invalid amounts (non-numbers, NaN, infinity, negatives) are ignored
]]

local ResourcePool = {}

export type Pool = {
	health: number,
	maxHealth: number,
	mana: number,
	maxMana: number,
	alive: boolean,
}

local function clamp(value: number, min: number, max: number): number
	return math.max(min, math.min(max, value))
end

-- True for finite, non-negative numbers. Rejects NaN (NaN ~= NaN) and +/- infinity.
function ResourcePool.isValidAmount(value: any): boolean
	return type(value) == "number" and value == value and value >= 0 and value ~= math.huge
end

-- New pool at full resources. Starts dead until a character spawns, unless alive is given.
function ResourcePool.new(maxHealth: number, maxMana: number, alive: boolean?): Pool
	assert(ResourcePool.isValidAmount(maxHealth) and maxHealth > 0, "maxHealth must be a positive number")
	assert(ResourcePool.isValidAmount(maxMana), "maxMana must be a non-negative number")
	return {
		health = maxHealth,
		maxHealth = maxHealth,
		mana = maxMana,
		maxMana = maxMana,
		alive = alive == true,
	}
end

-- Changes maximums and clamps current values into the new range.
function ResourcePool.setMax(pool: Pool, maxHealth: number, maxMana: number)
	assert(ResourcePool.isValidAmount(maxHealth) and maxHealth > 0, "maxHealth must be a positive number")
	assert(ResourcePool.isValidAmount(maxMana), "maxMana must be a non-negative number")
	pool.maxHealth = maxHealth
	pool.maxMana = maxMana
	pool.health = clamp(pool.health, 0, maxHealth)
	pool.mana = clamp(pool.mana, 0, maxMana)
end

-- Returns (damage actually applied, true if this damage killed the pool).
function ResourcePool.damage(pool: Pool, amount: number): (number, boolean)
	if not pool.alive or not ResourcePool.isValidAmount(amount) then
		return 0, false
	end
	local before = pool.health
	pool.health = clamp(before - amount, 0, pool.maxHealth)
	local died = pool.health <= 0
	if died then
		pool.alive = false
	end
	return before - pool.health, died
end

-- Returns health actually restored.
function ResourcePool.heal(pool: Pool, amount: number): number
	if not pool.alive or not ResourcePool.isValidAmount(amount) then
		return 0
	end
	local before = pool.health
	pool.health = clamp(before + amount, 0, pool.maxHealth)
	return pool.health - before
end

-- Spends mana only if alive and enough is available. Returns true on success.
function ResourcePool.spendMana(pool: Pool, amount: number): boolean
	if not pool.alive or not ResourcePool.isValidAmount(amount) or pool.mana < amount then
		return false
	end
	pool.mana = clamp(pool.mana - amount, 0, pool.maxMana)
	return true
end

-- Returns mana actually restored.
function ResourcePool.restoreMana(pool: Pool, amount: number): number
	if not pool.alive or not ResourcePool.isValidAmount(amount) then
		return 0
	end
	local before = pool.mana
	pool.mana = clamp(before + amount, 0, pool.maxMana)
	return pool.mana - before
end

-- Applies regeneration for dt seconds. Does nothing while dead.
function ResourcePool.regenerate(pool: Pool, dt: number, healthPerSecond: number, manaPerSecond: number)
	if not pool.alive or not ResourcePool.isValidAmount(dt) then
		return
	end
	if ResourcePool.isValidAmount(healthPerSecond) then
		pool.health = clamp(pool.health + healthPerSecond * dt, 0, pool.maxHealth)
	end
	if ResourcePool.isValidAmount(manaPerSecond) then
		pool.mana = clamp(pool.mana + manaPerSecond * dt, 0, pool.maxMana)
	end
end

function ResourcePool.kill(pool: Pool)
	pool.health = 0
	pool.alive = false
end

-- Full health and mana, alive. Used on (re)spawn.
function ResourcePool.revive(pool: Pool)
	pool.health = pool.maxHealth
	pool.mana = pool.maxMana
	pool.alive = true
end

--[[
	Whole numbers for the HUD. Health rounds UP so a living character never shows 0;
	mana rounds DOWN so the HUD never shows mana you cannot spend.
]]
function ResourcePool.displayHealth(health: number, alive: boolean): number
	if not alive then
		return 0
	end
	return math.max(math.ceil(health - 1e-9), if health > 0 then 1 else 0)
end

function ResourcePool.displayMana(mana: number): number
	return math.max(0, math.floor(mana + 1e-9))
end

return ResourcePool
