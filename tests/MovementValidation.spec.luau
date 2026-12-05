--!strict
local Movement = require("../src/shared/Config/MovementValidation")
local MovementMath = require("../src/shared/Util/MovementMath")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue
	local WALK = 20 -- Config/Movement.WalkSpeed (that module uses Roblox Enums, so not required here)
	local P: MovementMath.Params = {
		maxSpeed = WALK * Movement.SpeedTolerance,
		maxBudget = WALK * Movement.SpeedTolerance * Movement.BurstSeconds,
		slack = Movement.Slack,
		correctionThreshold = Movement.CorrectionThreshold,
	}
	local DT = Movement.SampleInterval

	-- Feeds `samples` displacements of `perSample` studs; returns the number of corrections.
	local function simulate(state, perSample: number, samples: number, startTime: number): number
		local corrections = 0
		local now = startTime
		for _ = 1, samples do
			now += DT
			local ok, excess = MovementMath.check(state, perSample, DT, now, P)
			if not ok and MovementMath.shouldCorrect(excess, P) then
				corrections += 1
				state.budget = P.maxBudget
			end
		end
		return corrections
	end

	t:test("normal walking (and standing) is never corrected", function()
		local state = MovementMath.newBudget(P)
		expectEqual(simulate(state, WALK * DT, 600, 0), 0, "1 minute at walk speed")
		expectEqual(simulate(state, 0, 50, 60), 0)
	end)

	t:test("a speed hack (3x walk speed) is corrected within about a second", function()
		local state = MovementMath.newBudget(P)
		local corrections = simulate(state, 3 * WALK * DT, 12, 0)
		expectTrue(corrections >= 1, "corrected")
	end)

	t:test("a latency burst (0.75 s of movement arriving at once) is tolerated", function()
		local state = MovementMath.newBudget(P)
		simulate(state, 0, 7, 0) -- no updates for 0.7 s
		local ok, excess = MovementMath.check(state, WALK * 0.75, DT, 0.8, P)
		expectTrue(ok or not MovementMath.shouldCorrect(excess, P))
	end)

	t:test("an approved dash grant allows the 15-stud dash; without it the jump is corrected", function()
		local granted = MovementMath.newBudget(P)
		simulate(granted, WALK * DT, 20, 0) -- walking: budget near the cap
		MovementMath.grant(granted, 15 + Movement.DashMargin, 2, Movement.GrantSeconds)
		local ok = MovementMath.check(granted, 15, DT, 2.1, P)
		expectTrue(ok)

		local ungranted = MovementMath.newBudget(P)
		simulate(ungranted, WALK * DT, 20, 0)
		local worst = 0
		for i = 1, 3 do
			local _, excess = MovementMath.check(ungranted, 15, DT, 2 + i * DT, P)
			worst = math.max(worst, excess)
		end
		expectTrue(MovementMath.shouldCorrect(worst, P), "repeated 15-stud jumps without a dash")
	end)

	t:test("unused grants expire", function()
		local state = MovementMath.newBudget(P)
		MovementMath.grant(state, 100, 0, 1)
		MovementMath.check(state, 0, DT, 2, P)
		expectEqual(state.budget, P.maxBudget)
	end)

	t:test("invalid displacements fail; out-of-bounds positions are detected", function()
		local state = MovementMath.newBudget(P)
		local ok = MovementMath.check(state, 0 / 0, DT, 1, P)
		expectEqual(ok, false)
		expectEqual(MovementMath.outOfBounds(97, 0, 98, 4), false)
		expectEqual(MovementMath.outOfBounds(101, 0, 98, 4), false)
		expectTrue(MovementMath.outOfBounds(103, 0, 98, 4))
		expectTrue(MovementMath.outOfBounds(0, -150, 98, 4))
	end)
end
