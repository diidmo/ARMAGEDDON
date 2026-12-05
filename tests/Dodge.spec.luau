--!strict
local DodgeConfig = require("../src/shared/Config/Dodge")
local DodgeMath = require("../src/shared/Util/DodgeMath")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	local function near(a: number, b: number, tolerance: number?): boolean
		return math.abs(a - b) <= (tolerance or 1e-6)
	end

	t:test("base dodge values match the M7 spec", function()
		local r = DodgeMath.resolve(DodgeConfig, nil)
		expectEqual(r.distance, 15)
		expectEqual(r.duration, 0.15)
		expectEqual(r.cooldown, 2)
		expectEqual(r.maxCharges, 1)
		expectEqual(r.manaCost, 0, "dodge works at zero mana")
		expectEqual(DodgeConfig.Base.Invulnerable, false, "no i-frames")
	end)

	t:test("future modifiers resolve and are clamped", function()
		local r = DodgeMath.resolve(DodgeConfig, {
			increasedDistance = 0.2,
			increasedCooldownRecovery = 1,
			additionalCharges = 1,
			reducedDuration = 0.2,
		})
		expectTrue(near(r.distance, 18))
		expectTrue(near(r.cooldown, 1))
		expectEqual(r.maxCharges, 2)
		expectTrue(near(r.duration, 0.12))
		local capped = DodgeMath.resolve(DodgeConfig, { increasedDistance = 100, additionalCharges = 50 })
		expectEqual(capped.distance, DodgeConfig.Limits.MaxDistance)
		expectEqual(capped.maxCharges, DodgeConfig.Limits.MaxCharges)
	end)

	t:test("direction normalization: diagonals become unit length", function()
		local ok, x, z = DodgeMath.normalizeDirection(1, 1)
		expectTrue(ok)
		expectTrue(near(x * x + z * z, 1))
		expectTrue(near(x, math.sqrt(0.5)))
		local ok2, x2, z2 = DodgeMath.normalizeDirection(0, -5)
		expectTrue(ok2)
		expectEqual(x2, 0)
		expectEqual(z2, -1)
	end)

	t:test("invalid dodge directions are rejected", function()
		local cases: { { any } } = {
			{ 0, 0 },
			{ 0 / 0, 1 },
			{ 1, 0 / 0 },
			{ math.huge, 0 },
			{ -math.huge, 1 },
			{ "1", 0 },
			{ nil, 1 },
			{ {}, 1 },
			{ 1e-6, 0 },
		}
		for _, case in cases do
			local ok = DodgeMath.normalizeDirection(case[1], case[2])
			expectEqual(ok, false, tostring(case[1]) .. "," .. tostring(case[2]))
		end
	end)

	t:test("cooldown: one dodge, then refused until 2 s have passed", function()
		local r = DodgeMath.resolve(DodgeConfig, nil)
		local state = DodgeMath.newCharges(r)
		expectTrue(DodgeMath.tryConsume(state, 10, r, 0))
		expectEqual(DodgeMath.tryConsume(state, 10.5, r, 0), false)
		expectEqual(DodgeMath.tryConsume(state, 11.9, r, 0), false)
		expectEqual(DodgeMath.readyAt(state, 11, r), 12)
		expectTrue(DodgeMath.tryConsume(state, 12, r, 0))
		expectEqual(DodgeMath.tryConsume(state, 13, r, 0), false)
	end)

	t:test("timing tolerance accepts a request slightly early, not much earlier", function()
		local r = DodgeMath.resolve(DodgeConfig, nil)
		local state = DodgeMath.newCharges(r)
		DodgeMath.tryConsume(state, 0, r, 0)
		expectEqual(DodgeMath.tryConsume(state, 1.5, r, DodgeConfig.TimingTolerance), false)
		expectTrue(DodgeMath.tryConsume(state, 1.9, r, DodgeConfig.TimingTolerance))
	end)

	t:test("extra charges recharge one at a time", function()
		local r = DodgeMath.resolve(DodgeConfig, { additionalCharges = 1 })
		local state = DodgeMath.newCharges(r)
		expectTrue(DodgeMath.tryConsume(state, 0, r, 0))
		expectTrue(DodgeMath.tryConsume(state, 0.1, r, 0))
		expectEqual(DodgeMath.tryConsume(state, 0.2, r, 0), false)
		DodgeMath.refresh(state, 2, r)
		expectEqual(state.charges, 1)
		DodgeMath.refresh(state, 4, r)
		expectEqual(state.charges, 2)
	end)

	t:test("dash distance: 15 studs straight or diagonal, clamped at the arena edge", function()
		local x, z, travel = DodgeMath.dashEnd(0, 0, 1, 0, 15, 98)
		expectEqual(travel, 15)
		expectEqual(x, 15)
		expectEqual(z, 0)
		local d = math.sqrt(0.5)
		local dx, dz, dTravel = DodgeMath.dashEnd(0, 0, d, d, 15, 98)
		expectTrue(near(dTravel, 15))
		expectTrue(near(math.sqrt(dx * dx + dz * dz), 15), "diagonal is not longer")
		local ex, _, eTravel = DodgeMath.dashEnd(90, 0, 1, 0, 15, 98)
		expectEqual(eTravel, 8)
		expectEqual(ex, 98)
		local _, _, cornerTravel = DodgeMath.dashEnd(95, 95, d, d, 15, 98)
		expectTrue(near(cornerTravel, 3 / d))
		local _, _, none = DodgeMath.dashEnd(98, 0, 1, 0, 15, 98)
		expectEqual(none, 0)
	end)
end
