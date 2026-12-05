--!strict
--[[
	DodgeMath – pure dodge rules (M7) [Preliminary]. Unit-tested with Lune.

	- resolve(): base config + future modifiers -> runtime parameters (the hook for increased
	  distance, cooldown recovery, extra charges, reduced duration). Clamped to Config limits.
	- normalizeDirection(): validates client input (numbers, finite, non-zero) -> unit vector.
	- Charges: each charge recharges after `cooldown`; one at a time (MaxCharges 1 = plain cooldown).
	- dashEnd(): clamps the dash along its direction so it stays inside the walkable square
	  (the world sweep against walls is done by the caller with a Spherecast).
]]

local DodgeMath = {}

export type Modifiers = {
	increasedDistance: number?, -- 0.2 = 20% further
	increasedCooldownRecovery: number?, -- 0.5 = recharges 50% faster
	additionalCharges: number?,
	reducedDuration: number?, -- 0.2 = 20% shorter
}

export type Resolved = {
	distance: number,
	duration: number,
	cooldown: number,
	maxCharges: number,
	manaCost: number,
}

export type ChargeState = {
	charges: number,
	nextChargeAt: number, -- time the next charge is restored (meaningless when full)
}

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

function DodgeMath.resolve(config: any, modifiers: Modifiers?): Resolved
	local base, limits = config.Base, config.Limits
	local mods: Modifiers = modifiers or {}
	local distance = base.Distance * (1 + math.max(-0.9, mods.increasedDistance or 0))
	local duration = base.Duration * (1 - math.clamp(mods.reducedDuration or 0, 0, 0.9))
	local cooldown = base.Cooldown / math.max(0.1, 1 + (mods.increasedCooldownRecovery or 0))
	local charges = base.MaxCharges + math.floor(mods.additionalCharges or 0)
	return {
		distance = math.clamp(distance, 0, limits.MaxDistance),
		duration = math.clamp(duration, limits.MinDuration, limits.MaxDuration),
		cooldown = math.max(limits.MinCooldown, cooldown),
		maxCharges = math.clamp(charges, 1, limits.MaxCharges),
		manaCost = base.ManaCost,
	}
end

-- Validates and normalizes a requested direction. Returns (ok, unitX, unitZ).
function DodgeMath.normalizeDirection(x: any, z: any): (boolean, number, number)
	if not isFinite(x) or not isFinite(z) then
		return false, 0, 0
	end
	local length = math.sqrt(x * x + z * z)
	if length < 1e-3 or length ~= length or length == math.huge then
		return false, 0, 0
	end
	return true, x / length, z / length
end

function DodgeMath.newCharges(resolved: Resolved): ChargeState
	return { charges = resolved.maxCharges, nextChargeAt = 0 }
end

-- Restores charges whose recharge time has passed (one charge per cooldown).
function DodgeMath.refresh(state: ChargeState, now: number, resolved: Resolved)
	if state.charges > resolved.maxCharges then
		state.charges = resolved.maxCharges
	end
	while state.charges < resolved.maxCharges and now >= state.nextChargeAt do
		state.charges += 1
		if state.charges < resolved.maxCharges then
			state.nextChargeAt += resolved.cooldown
		end
	end
end

--[[
	Uses a charge if one is available at `now` (tolerance lets a request arrive slightly early,
	e.g. clock jitter). Returns true on success. Starts the recharge timer when leaving full.
]]
function DodgeMath.tryConsume(state: ChargeState, now: number, resolved: Resolved, tolerance: number?): boolean
	DodgeMath.refresh(state, now + (tolerance or 0), resolved)
	if state.charges <= 0 then
		return false
	end
	if state.charges >= resolved.maxCharges then
		state.nextChargeAt = now + resolved.cooldown
	end
	state.charges -= 1
	return true
end

-- Time when at least one charge is available (now if one is available already).
function DodgeMath.readyAt(state: ChargeState, now: number, resolved: Resolved): number
	DodgeMath.refresh(state, now, resolved)
	return if state.charges > 0 then now else state.nextChargeAt
end

--[[
	End point of a dash from (x, z) along unit (dirX, dirZ) for up to `distance`, stopping at
	the walkable square |x|, |z| <= half. Returns (endX, endZ, travelled).
]]
function DodgeMath.dashEnd(
	x: number,
	z: number,
	dirX: number,
	dirZ: number,
	distance: number,
	half: number
): (number, number, number)
	local allowed = math.max(0, distance)
	local function limit(position: number, direction: number)
		if direction > 1e-9 then
			allowed = math.min(allowed, math.max(0, (half - position) / direction))
		elseif direction < -1e-9 then
			allowed = math.min(allowed, math.max(0, (-half - position) / direction))
		end
	end
	limit(x, dirX)
	limit(z, dirZ)
	return x + dirX * allowed, z + dirZ * allowed, allowed
end

return DodgeMath
