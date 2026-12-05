--!strict
local CastMath = require("../src/shared/Util/CastMath")
local Skills = require("../src/shared/Config/Skills")
local Classes = require("../src/shared/Config/Classes")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	t:test("isFiniteNumber rejects NaN, infinities and non-numbers", function()
		expectTrue(CastMath.isFiniteNumber(0))
		expectTrue(CastMath.isFiniteNumber(-12.5))
		expectEqual(CastMath.isFiniteNumber(0 / 0), false)
		expectEqual(CastMath.isFiniteNumber(math.huge), false)
		expectEqual(CastMath.isFiniteNumber(-math.huge), false)
		expectEqual(CastMath.isFiniteNumber("1"), false)
		expectEqual(CastMath.isFiniteNumber(nil), false)
	end)

	t:test("castInterval: Holy Bolt casts twice per second", function()
		expectEqual(CastMath.castInterval(0.5), 0.5)
		expectEqual(1 / CastMath.castInterval(Skills.HolyBolt.castTime), 2)
		expectEqual(CastMath.castInterval(0.5, 2), 0.25) -- 200% cast speed
	end)

	t:test("cooldown gate rejects early casts and accepts within tolerance", function()
		local ok, nextAllowed = CastMath.tryConsumeCooldown(0, 10, 0.5, 0.08)
		expectTrue(ok)
		expectEqual(nextAllowed, 10.5)
		local early, unchanged = CastMath.tryConsumeCooldown(10.5, 10.3, 0.5, 0.08)
		expectEqual(early, false)
		expectEqual(unchanged, 10.5)
		local jitter, after = CastMath.tryConsumeCooldown(10.5, 10.45, 0.5, 0.08)
		expectTrue(jitter, "within tolerance")
		expectEqual(after, 11.0, "schedule keeps cadence")
	end)

	t:test("spamming within tolerance can never exceed the cast rate", function()
		-- A cheater sends a request every 1 ms for 10 seconds.
		local nextAllowed, accepted = 0, 0
		local now = 0
		while now < 10 do
			local ok, n = CastMath.tryConsumeCooldown(nextAllowed, now, 0.5, 0.08)
			if ok then
				accepted += 1
				nextAllowed = n
			end
			now += 0.001
		end
		expectTrue(accepted <= 21, "accepted " .. accepted .. " casts in 10 s at 2/s")
	end)

	t:test("cast sequence must be whole, increasing and bounded", function()
		expectTrue(CastMath.isValidCastSeq(1, 0))
		expectTrue(CastMath.isValidCastSeq(10, 9))
		expectEqual(CastMath.isValidCastSeq(9, 9), false, "replay")
		expectEqual(CastMath.isValidCastSeq(5, 9), false, "old")
		expectEqual(CastMath.isValidCastSeq(1.5, 0), false, "fraction")
		expectEqual(CastMath.isValidCastSeq(0 / 0, 0), false, "NaN")
		expectEqual(CastMath.isValidCastSeq(math.huge, 0), false, "inf")
		expectEqual(CastMath.isValidCastSeq(2 ^ 31, 0), false, "too large")
		expectEqual(CastMath.isValidCastSeq("1", 0), false, "string")
	end)

	t:test("horizontalDirection normalizes and handles zero distance", function()
		local dx, dz, distance = CastMath.horizontalDirection(0, 0, 3, 4)
		expectEqual(distance, 5)
		expectTrue(math.abs((dx :: number) - 0.6) < 1e-9 and math.abs((dz :: number) - 0.8) < 1e-9)
		local nx, nz, zero = CastMath.horizontalDirection(1, 1, 1, 1)
		expectEqual(nx, nil)
		expectEqual(nz, nil)
		expectEqual(zero, 0)
	end)

	t:test("segmentCircleT: swept hit, miss, start inside, no tunneling", function()
		-- Segment along +X through a circle at x=5 radius 1: enters at x=4 -> t=0.4
		local t1 = CastMath.segmentCircleT(0, 0, 10, 0, 5, 0, 1)
		expectTrue(t1 ~= nil and math.abs((t1 :: number) - 0.4) < 1e-9)
		expectEqual(CastMath.segmentCircleT(0, 0, 10, 0, 5, 3, 1), nil, "miss")
		expectEqual(CastMath.segmentCircleT(5, 0, 10, 0, 5, 0, 1), 0, "starts inside")
		expectEqual(CastMath.segmentCircleT(0, 0, 3, 0, 5, 0, 1), nil, "ends before circle")
		-- A very fast step (1000 studs in one frame) still hits a thin target in between.
		local fast = CastMath.segmentCircleT(0, 0, 1000, 0, 500, 0, 0.5)
		expectTrue(fast ~= nil, "no tunneling")
	end)

	t:test("all skill definitions are valid; Holy Bolt matches approved values", function()
		for id, skill in Skills do
			local ok, reason = CastMath.validateSkill(skill)
			expectTrue(ok, id .. ": " .. tostring(reason))
			expectEqual(skill.id, id)
		end
		local bolt = Skills.HolyBolt
		expectEqual(bolt.damage.min, 15)
		expectEqual(bolt.damage.max, 25)
		expectEqual(bolt.damage.damageType, "Holy")
		expectEqual(bolt.castTime, 0.5)
		expectEqual(bolt.manaCost, 0)
		expectEqual(bolt.critChance, 0.05)
		expectEqual(bolt.critMultiplier, 1.5)
		local projectile = bolt.projectile :: any
		expectEqual(projectile.speed, 100)
		expectEqual(projectile.maxDistance, 90)
		expectEqual(projectile.count, 1)
		expectEqual(projectile.pierce, 0)
		expectEqual(projectile.chain, 0)
	end)

	t:test("validateSkill rejects broken definitions", function()
		local broken = table.clone(Skills.HolyBolt) :: any
		broken.castTime = 0
		expectEqual((CastMath.validateSkill(broken)), false)
		broken = table.clone(Skills.HolyBolt) :: any
		broken.critChance = 2
		expectEqual((CastMath.validateSkill(broken)), false)
		broken = table.clone(Skills.HolyBolt) :: any
		broken.damage = { min = 30, max = 10, damageType = "Holy" }
		expectEqual((CastMath.validateSkill(broken)), false)
	end)

	t:test("class skills and hotbar reference existing skills of that class", function()
		for classId, class in Classes do
			for _, skillId in class.skills do
				expectTrue(Skills[skillId] ~= nil, classId .. " owns unknown skill " .. skillId)
				expectEqual(Skills[skillId].classId, classId)
			end
			for slot, skillId in class.hotbar do
				expectTrue(table.find(class.skills, skillId) ~= nil, classId .. " hotbar " .. slot .. " not owned")
			end
		end
		expectEqual(Classes.Archangel.hotbar.LMB, "HolyBolt")
		expectEqual(Classes.Archangel.hotbar.RMB, nil, "RMB reserved for M5")
	end)

	t:test("LMB basic attacks never cost mana (every class hotbar)", function()
		for classId, class in Classes do
			local skillId = class.hotbar.LMB
			if skillId then
				local skill = Skills[skillId]
				expectTrue(skill ~= nil, classId .. ": unknown LMB skill " .. tostring(skillId))
				expectEqual(skill.manaCost, 0, classId .. " LMB skill " .. skillId .. " must cost 0 mana")
			end
		end
	end)
end
