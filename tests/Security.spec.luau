--!strict
-- M10 security: remote payload validation, replay / rate limits, rewards, movement rules.
local Attributes = require("../src/shared/Config/Attributes")
local CastMath = require("../src/shared/Util/CastMath")
local Combat = require("../src/shared/Config/Combat")
local Experience = require("../src/shared/Config/Experience")
local FactionRules = require("../src/shared/Util/FactionRules")
local MovementMath = require("../src/shared/Util/MovementMath")
local Progression = require("../src/shared/Util/Progression")
local RateLimiter = require("../src/shared/Util/RateLimiter")
local RemoteGuard = require("../src/shared/Util/RemoteGuard")
local ResourcePool = require("../src/shared/Util/ResourcePool")
local SaveSchema = require("../src/shared/Data/SaveSchema")
local Validation = require("../src/shared/Config/MovementValidation")

local NAN = 0 / 0
local INF = math.huge

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	local function newCharacter(): any
		return SaveSchema.createCharacter("c", "Archangel", "Trade")
	end

	t:test("RemoteGuard rejects NaN, infinities and non-numbers", function()
		for _, bad in { NAN, INF, -INF, "1", true, nil, {} } do
			expectEqual(RemoteGuard.isFiniteNumber(bad), false, tostring(bad))
		end
		expectTrue(RemoteGuard.isFiniteNumber(0) and RemoteGuard.isFiniteNumber(-12.5))
		expectEqual(RemoteGuard.isFiniteXYZ(1, NAN, 3), false)
		expectEqual(RemoteGuard.isFiniteXYZ(1, 2, INF), false)
		expectTrue(RemoteGuard.isFiniteXYZ(1, 2, 3))
	end)

	t:test("RemoteGuard string length: empty, oversized and non-strings rejected", function()
		expectTrue(RemoteGuard.isShortString("HolyBolt", Combat.MaxSkillIdLength))
		expectEqual(RemoteGuard.isShortString("", 32), false)
		expectEqual(RemoteGuard.isShortString(string.rep("x", 33), 32), false)
		expectEqual(RemoteGuard.isShortString(string.rep("x", 100000), 32), false, "huge string")
		expectEqual(RemoteGuard.isShortString(42, 32), false)
		expectEqual(RemoteGuard.isShortString({ "HolyBolt" }, 32), false)
		expectTrue(Combat.MaxSkillIdLength >= 16 and Attributes.MaxAttributeIdLength >= 16)
	end)

	t:test("RemoteGuard whole-number range", function()
		expectTrue(RemoteGuard.isWholeInRange(5, 1, 10))
		expectEqual(RemoteGuard.isWholeInRange(5.5, 1, 10), false)
		expectEqual(RemoteGuard.isWholeInRange(0, 1, 10), false)
		expectEqual(RemoteGuard.isWholeInRange(11, 1, 10), false)
		expectEqual(RemoteGuard.isWholeInRange(NAN, 1, 10), false)
	end)

	t:test("cast sequence: replayed, old, fractional, NaN and huge sequences rejected", function()
		expectTrue(CastMath.isValidCastSeq(6, 5))
		expectEqual(CastMath.isValidCastSeq(5, 5), false, "replay")
		expectEqual(CastMath.isValidCastSeq(4, 5), false, "old")
		expectEqual(CastMath.isValidCastSeq(6.5, 5), false, "fraction")
		expectEqual(CastMath.isValidCastSeq(NAN, 5), false, "NaN")
		expectEqual(CastMath.isValidCastSeq(INF, 5), false, "inf")
		expectEqual(CastMath.isValidCastSeq("6", 5), false, "string")
		expectEqual(CastMath.isValidCastSeq(2 ^ 53, 5), false, "huge")
	end)

	t:test("request spam is capped per player and players are independent", function()
		local now = 0
		local limiter = RateLimiter.new(Combat.CastRequestBurst, Combat.CastRequestsPerSecond, function()
			return now
		end)
		local allowed = 0
		for _ = 1, 1000 do
			if limiter:allow("attacker") then
				allowed += 1
			end
		end
		expectEqual(allowed, Combat.CastRequestBurst, "burst only within the same instant")
		expectTrue(limiter:allow("other"), "another player is unaffected")
		now += 1
		allowed = 0
		for _ = 1, 1000 do
			if limiter:allow("attacker") then
				allowed += 1
			end
		end
		expectTrue(allowed <= math.ceil(Combat.CastRequestsPerSecond), "refill rate bounds sustained spam")
	end)

	t:test("attribute allocation: overspend, NaN, negative, fractional, unknown ids change nothing", function()
		local c = newCharacter()
		Progression.setLevel(Experience, c, 5) -- 4 levels × points
		local before = c.unspentAttributePoints
		for _, case in
			{
				{ "Strength", before + 1 },
				{ "Strength", NAN },
				{ "Strength", INF },
				{ "Strength", -1 },
				{ "Strength", 0.5 },
				{ "Strength", 0 },
				{ "NotAnAttribute", 1 },
				{ 123, 1 },
				{ string.rep("S", 1000), 1 },
			}
		do
			local ok = Progression.allocate(c, case[1], case[2], Attributes.MaxPointsPerRequest)
			expectEqual(ok, false, tostring(case[1]) .. " / " .. tostring(case[2]))
		end
		expectEqual(c.unspentAttributePoints, before)
		expectTrue(Progression.isConsistent(Experience, c))
	end)

	t:test("level 255 is the maximum; XP cannot push past it", function()
		local c = newCharacter()
		Progression.setLevel(Experience, c, 255)
		expectEqual(Progression.addExperience(Experience, c, 10 ^ 9), 0)
		expectEqual(c.level, 255)
		Progression.setLevel(Experience, c, 9999)
		expectEqual(c.level, 255)
		expectTrue(Progression.isConsistent(Experience, c))
	end)

	t:test("XP sources: only killed, eligible enemies with a killer pay out", function()
		expectTrue(Progression.isRewardableRemoval("Killed", true, true), "wave enemy killed by a player")
		expectEqual(Progression.isRewardableRemoval("Killed", false, true), false, "dev spawn / summon / bench")
		expectEqual(Progression.isRewardableRemoval("Killed", true, false), false, "no player killer")
		for _, reason in { "Cleared", "Reset", "Despawned" } do
			expectEqual(Progression.isRewardableRemoval(reason, true, true), false, reason)
		end
	end)

	t:test("duplicate rewards: one removal = at most one reward (killing blow)", function()
		-- EnemyService.remove() is guarded by record.alive; model it: the second removal of the
		-- same record must not reach the reward path.
		local record = { alive = true }
		local rewards = 0
		local function remove()
			if not record.alive then
				return
			end
			record.alive = false
			if Progression.isRewardableRemoval("Killed", true, true) then
				rewards += 1
			end
		end
		remove()
		remove()
		remove()
		expectEqual(rewards, 1)
	end)

	t:test("damage cannot heal or crash: invalid amounts are ignored by the resource pool", function()
		local pool = ResourcePool.new(100, 50, true)
		for _, bad in { NAN, INF, -INF, -50 } do
			ResourcePool.damage(pool, bad)
		end
		expectEqual(pool.health, 100)
		expectTrue(pool.alive)
	end)

	t:test("faction rules: player projectiles never hit players, enemy projectiles never hit enemies", function()
		expectEqual(FactionRules.canHit("Players", "Players"), false)
		expectEqual(FactionRules.canHit("Enemies", "Enemies"), false)
		expectTrue(FactionRules.canHit("Players", "Enemies"))
		expectTrue(FactionRules.canHit("Enemies", "Players"))
	end)

	t:test("movement: vertical rule tolerates walking, corrects sustained flying and falling", function()
		local above, below, need =
			Validation.VerticalMaxAboveFloor, Validation.VerticalMaxBelowFloor, Validation.VerticalSamples
		local reason, air = MovementMath.checkVertical(3, 0, above, below, 0, need)
		expectEqual(reason, nil)
		expectEqual(air, 0, "grounded")
		air = 0
		for index = 1, need - 1 do
			reason, air = MovementMath.checkVertical(above + 5, 0, above, below, air, need)
			expectEqual(reason, nil, "brief airborne sample " .. index)
		end
		reason, air = MovementMath.checkVertical(above + 5, 0, above, below, air, need)
		expectEqual(reason, "airborne")
		expectEqual(air, 0)
		reason = MovementMath.checkVertical(-(below + 1), 0, above, below, 0, need)
		expectEqual(reason, "below floor")
		reason = MovementMath.checkVertical(NAN, 0, above, below, 0, need)
		expectEqual(reason, "non-finite")
		-- landing resets the counter
		local _, count = MovementMath.checkVertical(above + 5, 0, above, below, 0, need)
		expectEqual(count, 1)
		_, count = MovementMath.checkVertical(3, 0, above, below, count, need)
		expectEqual(count, 0)
	end)

	t:test("movement: non-finite positions are detected", function()
		expectTrue(MovementMath.isFinitePosition(1, 2, 3))
		expectEqual(MovementMath.isFinitePosition(NAN, 2, 3), false)
		expectEqual(MovementMath.isFinitePosition(1, INF, 3), false)
		expectEqual(MovementMath.isFinitePosition(1, 2, -INF), false)
	end)

	t:test("movement budget: NaN / infinite / negative displacements are violations", function()
		local params = {
			maxSpeed = 30,
			maxBudget = 22.5,
			slack = Validation.Slack,
			correctionThreshold = Validation.CorrectionThreshold,
		}
		for _, bad in { NAN, INF, -1 } do
			local budget = MovementMath.newBudget(params)
			local ok, excess = MovementMath.check(budget, bad, 0.1, 0, params)
			expectEqual(ok, false, tostring(bad))
			expectTrue(MovementMath.shouldCorrect(excess, params))
		end
	end)

	t:test("movement: an unauthorized teleport is corrected, an approved grant is not", function()
		local params = {
			maxSpeed = 30,
			maxBudget = 22.5,
			slack = Validation.Slack,
			correctionThreshold = Validation.CorrectionThreshold,
		}
		local budget = MovementMath.newBudget(params)
		local ok, excess = MovementMath.check(budget, 80, 0.1, 0, params)
		expectEqual(ok, false)
		expectTrue(MovementMath.shouldCorrect(excess, params), "80-stud jump corrected")
		budget = MovementMath.newBudget(params)
		MovementMath.grant(budget, 80 + Validation.DashMargin, 0, Validation.GrantSeconds)
		ok = MovementMath.check(budget, 80, 0.1, 0.1, params)
		expectTrue(ok, "server-approved repositioning tolerated")
	end)
end
