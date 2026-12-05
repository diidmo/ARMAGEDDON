--!strict
--[[
	CastMath
	Pure helpers for cast validation and projectile collision. Plain numbers only (no Vector3)
	so everything is unit-tested with Lune.
]]

local CastMath = {}

local EPSILON = 1e-6
local MAX_CAST_SEQ = 2 ^ 31

function CastMath.isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Seconds between casts. castSpeedMultiplier: 1 = 100% cast speed (future stat).
function CastMath.castInterval(castTime: number, castSpeedMultiplier: number?): number
	return castTime / math.max(castSpeedMultiplier or 1, EPSILON)
end

--[[
	Cast gate. Accepts if now >= nextAllowed - tolerance.
	On success returns the next allowed time: max(now, nextAllowed) + interval, so arriving
	early (within tolerance) never raises the long-run cast rate above 1 / interval.
	Returns (accepted, newNextAllowed). On rejection newNextAllowed is unchanged.
]]
function CastMath.tryConsumeCooldown(
	nextAllowed: number,
	now: number,
	interval: number,
	tolerance: number
): (boolean, number)
	if now + tolerance < nextAllowed then
		return false, nextAllowed
	end
	return true, math.max(now, nextAllowed) + interval
end

-- Cast sequence numbers must be whole, positive, increasing and below 2^31.
function CastMath.isValidCastSeq(seq: any, lastSeq: number): boolean
	return CastMath.isFiniteNumber(seq) and seq % 1 == 0 and seq > lastSeq and seq < MAX_CAST_SEQ
end

-- Normalized horizontal direction and distance from (fromX, fromZ) to (toX, toZ).
-- Returns nil if the points are (almost) the same.
function CastMath.horizontalDirection(
	fromX: number,
	fromZ: number,
	toX: number,
	toZ: number
): (number?, number?, number)
	local dx, dz = toX - fromX, toZ - fromZ
	local distance = math.sqrt(dx * dx + dz * dz)
	if distance < EPSILON then
		return nil, nil, 0
	end
	return dx / distance, dz / distance, distance
end

--[[
	Swept collision: first point where segment (x0,z0)->(x1,z1) enters a circle at (cx,cz)
	with radius r. Returns t in [0, 1] (0 if the segment starts inside), or nil if no hit.
]]
function CastMath.segmentCircleT(
	x0: number,
	z0: number,
	x1: number,
	z1: number,
	cx: number,
	cz: number,
	r: number
): number?
	local fx, fz = x0 - cx, z0 - cz
	local c = fx * fx + fz * fz - r * r
	if c <= 0 then
		return 0
	end
	local dx, dz = x1 - x0, z1 - z0
	local a = dx * dx + dz * dz
	if a < EPSILON then
		return nil
	end
	local b = 2 * (fx * dx + fz * dz)
	local discriminant = b * b - 4 * a * c
	if discriminant < 0 then
		return nil
	end
	local t = (-b - math.sqrt(discriminant)) / (2 * a)
	if t >= 0 and t <= 1 then
		return t
	end
	return nil
end

-- Validates a skill definition (src/shared/Config/Skills). Returns true or false + reason.
function CastMath.validateSkill(skill: any): (boolean, string?)
	if type(skill) ~= "table" or type(skill.id) ~= "string" then
		return false, "skill must have an id"
	end
	local damage = skill.damage
	if type(damage) ~= "table" or not (damage.min >= 0 and damage.max >= damage.min) then
		return false, skill.id .. ": damage must satisfy 0 <= min <= max"
	end
	if not (CastMath.isFiniteNumber(skill.castTime) and skill.castTime > 0) then
		return false, skill.id .. ": castTime must be > 0"
	end
	if not (CastMath.isFiniteNumber(skill.cooldown) and skill.cooldown >= 0) then
		return false, skill.id .. ": cooldown must be >= 0"
	end
	if not (CastMath.isFiniteNumber(skill.manaCost) and skill.manaCost >= 0) then
		return false, skill.id .. ": manaCost must be >= 0"
	end
	if not (skill.critChance >= 0 and skill.critChance <= 1 and skill.critMultiplier >= 1) then
		return false, skill.id .. ": critChance must be 0..1 and critMultiplier >= 1"
	end
	local projectile = skill.projectile
	if projectile ~= nil then
		if not (projectile.speed > 0 and projectile.maxDistance > 0 and projectile.radius >= 0) then
			return false, skill.id .. ": projectile speed/maxDistance must be > 0, radius >= 0"
		end
		if projectile.count ~= 1 then
			return false, skill.id .. ": only projectile count 1 is supported (M3)"
		end
		if not (projectile.pierce >= 0 and projectile.chain >= 0) then
			return false, skill.id .. ": pierce/chain must be >= 0"
		end
	end
	local beam = skill.beam
	if beam ~= nil then
		if not (beam.targetCount >= 1 and beam.additionalTargets >= 0 and beam.targetCount % 1 == 0) then
			return false, skill.id .. ": beam targetCount must be a whole number >= 1, additionalTargets >= 0"
		end
		if not (beam.range > 0 and beam.splashRadius >= 0 and beam.splashPercent >= 0 and beam.impactDelay >= 0) then
			return false, skill.id .. ": beam range must be > 0; splash radius/percent and delay >= 0"
		end
	end
	if projectile == nil and beam == nil then
		return false, skill.id .. ": a skill needs a projectile or beam spec"
	end
	return true, nil
end

return CastMath
