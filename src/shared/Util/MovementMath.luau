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

-- P2.2: validation parameters for a walk speed × equipment movement speed multiplier.
-- validation = Config/MovementValidation.
function MovementMath.paramsFor(walkSpeed: number, multiplier: number, validation: any): Params
	local speed = walkSpeed * math.max(0, multiplier) * validation.SpeedTolerance
	return {
		maxSpeed = speed,
		maxBudget = speed * validation.BurstSeconds,
		slack = validation.Slack,
		correctionThreshold = validation.CorrectionThreshold,
	}
end

function MovementMath.shouldCorrect(excess: number, params: Params): boolean
	return excess > params.correctionThreshold
end

--[[
	M10 vertical rule (jumping is disabled in the arena). y = root height.
	Returns (reason?, airborneCount):
	  "below floor"  y < floorY − maxBelow (fell through the floor) – immediate
	  "airborne"     y > floorY + maxAbove for `samplesNeeded` checks in a row (flying)
	  nil            otherwise; airborneCount carries the consecutive airborne checks
	Non-finite heights count as "non-finite" (immediate).
]]
function MovementMath.checkVertical(
	y: number,
	floorY: number,
	maxAbove: number,
	maxBelow: number,
	airborne: number,
	samplesNeeded: number
): (string?, number)
	if y ~= y or y == math.huge or y == -math.huge then
		return "non-finite", 0
	end
	if y < floorY - maxBelow then
		return "below floor", 0
	end
	if y > floorY + maxAbove then
		airborne += 1
		if airborne >= samplesNeeded then
			return "airborne", 0
		end
		return nil, airborne
	end
	return nil, 0
end

-- True if every component is a finite number (positions replicated from the client).
function MovementMath.isFinitePosition(x: number, y: number, z: number): boolean
	for _, v in { x, y, z } do
		if v ~= v or v == math.huge or v == -math.huge then
			return false
		end
	end
	return true
end

-- True if (x, z) is outside the walkable square |x|, |z| <= half by more than margin.
function MovementMath.outOfBounds(x: number, z: number, half: number, margin: number): boolean
	local limit = half + margin
	return math.abs(x) > limit or math.abs(z) > limit
end

return MovementMath
