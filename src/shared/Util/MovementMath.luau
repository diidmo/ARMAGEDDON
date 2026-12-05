--!strict
--[[
	MovementMath – pure server movement-validation rules (M7). Unit-tested with Lune.
	See Config/MovementValidation for the model ("movement budget").
]]

local MovementMath = {}

export type Params = {
	maxSpeed: number, -- allowed studs/second (WalkSpeed × SpeedTolerance)
	maxBudget: number, -- refill cap (studs)
	slack: number, -- always tolerated (studs)
	correctionThreshold: number, -- excess (studs) before a correction
}

export type Budget = {
	budget: number,
	grantExpiresAt: number, -- while now < this, the budget may exceed maxBudget (approved grant)
}

function MovementMath.newBudget(params: Params): Budget
	return { budget = params.maxBudget, grantExpiresAt = 0 }
end

-- Adds a one-time allowance (approved dash or teleport) that expires after `seconds`.
function MovementMath.grant(state: Budget, amount: number, now: number, seconds: number)
	state.budget += math.max(0, amount)
	state.grantExpiresAt = math.max(state.grantExpiresAt, now + seconds)
end

--[[
	Checks one horizontal displacement over dt seconds. The budget refills at maxSpeed (capped)
	and every displacement spends it; it may go NEGATIVE (debt), so sustained overspeed keeps
	accumulating instead of being forgiven each sample. Returns (ok, excess):
	  ok = true   budget >= -slack
	  ok = false  excess = studs of debt beyond slack; the caller corrects only when
	              shouldCorrect(excess) (excess > correctionThreshold) – small excesses
	              (latency bursts) are tolerated and recover as the budget refills.
	Example (WalkSpeed 20 × 1.5 = 30 studs/s): walking 20 studs/s never fails; a 60 studs/s
	speed hack is corrected after about 1 s; a 0.75 s lag burst is absorbed by the cap.
]]
function MovementMath.check(
	state: Budget,
	displacement: number,
	dt: number,
	now: number,
	params: Params
): (boolean, number)
	if now >= state.grantExpiresAt and state.budget > params.maxBudget then
		state.budget = params.maxBudget -- unused grant expired
	end
	local cap = if now < state.grantExpiresAt then math.max(params.maxBudget, state.budget) else params.maxBudget
	state.budget = math.min(state.budget + params.maxSpeed * math.max(0, dt), cap)

	if displacement ~= displacement or displacement == math.huge or displacement < 0 then
		return false, math.huge
	end
	state.budget -= displacement
	if state.budget >= -params.slack then
		return true, 0
	end
	return false, -state.budget - params.slack
end

function MovementMath.shouldCorrect(excess: number, params: Params): boolean
	return excess > params.correctionThreshold
end

-- True if (x, z) is outside the walkable square |x|, |z| <= half by more than margin.
function MovementMath.outOfBounds(x: number, z: number, half: number, margin: number): boolean
	local limit = half + margin
	return math.abs(x) > limit or math.abs(z) > limit
end

return MovementMath
