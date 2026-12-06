--!strict
local Arena = require("../src/shared/Config/Arena")
local Bosses = require("../src/shared/Config/Bosses")
local BossBrain = require("../src/server/Combat/BossBrain")
local BossMath = require("../src/shared/Util/BossMath")
local Enemies = require("../src/shared/Config/Enemies")
local EnemyScaling = require("../src/shared/Util/EnemyScaling")
local Experience = require("../src/shared/Config/Experience")
local Progression = require("../src/shared/Util/Progression")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue
	local S = BossBrain.States
	local gk = Bosses.Definitions.Gatekeeper
	local body = Enemies.Definitions.Gatekeeper
	local DT = 1 / Enemies.Simulation.TickRate

	local function near(a: number, b: number, tolerance: number?): boolean
		return math.abs(a - b) <= (tolerance or 1e-6)
	end

	-- Deterministic test world: one player at (px, pz); records every callback.
	local function world(px: number, pz: number)
		local w = {
			px = px,
			pz = pz,
			alive = true,
			roll = 0,
			started = {} :: { string },
			executed = {} :: { string },
			summons = {} :: { string },
		}
		w.ctx = {
			findTarget = function(_boss)
				return w.alive, w.px, w.pz
			end,
			clamp = function(x, z)
				return math.clamp(x, -98, 98), math.clamp(z, -98, 98)
			end,
			onAttackStarted = function(_boss, attack)
				table.insert(w.started, attack.id)
			end,
			onAttackExecuted = function(_boss, attack)
				table.insert(w.executed, attack.id)
			end,
			onSummon = function(_boss, summonId)
				table.insert(w.summons, summonId)
			end,
			random = function()
				return w.roll
			end,
		}
		return w
	end

	local function ready(x: number?, z: number?)
		local boss = BossBrain.new(1, gk :: any, x or 0, z or 0, 0, body.spawnTime)
		boss.state = S.Chasing
		boss.gap = 0
		return boss
	end

	local function run(boss, w, seconds: number)
		for _ = 1, math.floor(seconds / DT + 0.5) do
			BossBrain.step(boss, DT, w.ctx)
		end
	end

	t:test("Gatekeeper configuration matches the M8 spec", function()
		expectEqual(gk.displayName, "The Gatekeeper")
		expectEqual(gk.title, "Guardian of the Infernal Gate")
		expectEqual(gk.level, 10)
		expectEqual(body.maxHealth, 2000)
		expectEqual(body.level, 10)
		expectEqual(gk.moveSpeed, 7)
		expectEqual(body.moveSpeed, 7)
		expectEqual(gk.experienceMultiplier, 10)
		expectEqual(#gk.phases, 3)
		expectEqual(gk.enrageTime, nil, "no enrage timer")
		expectEqual(body.attackKind, "Boss")
		local slam, cleave, nova = gk.attacks.InfernalSlam, gk.attacks.CrescentCleave, gk.attacks.InfernalNova
		expectTrue(slam.damage.min == 25 and slam.damage.max == 35 and slam.damage.damageType == "Physical")
		expectTrue(slam.radius == 12 and slam.windup == 1.2 and slam.recovery == 0.8)
		expectTrue(cleave.damage.min == 15 and cleave.damage.max == 25 and cleave.damage.damageType == "Physical")
		expectTrue(cleave.radius == 10 and cleave.angle == 120 and cleave.windup == 0.7 and cleave.recovery == 0.6)
		expectTrue(nova.damage.min == 12 and nova.damage.max == 18 and nova.damage.damageType == "Fire")
		expectTrue(nova.count == 16 and nova.windup == 1 and nova.recovery == 1 and nova.spread == 360)
		local projectile = Enemies.Projectiles[nova.projectileId :: string]
		expectTrue(projectile.speed == 30 and projectile.maxDistance == 80 and projectile.damageType == "Fire")
		local legion = gk.summons.Legion
		expectEqual(legion.enemies[1].id, "LesserDemon")
		expectEqual(legion.enemies[1].count, 6)
		expectEqual(legion.enemies[2].id, "InfernalImp")
		expectEqual(legion.enemies[2].count, 2)
		expectEqual(legion.experience, false, "summons award no XP")
		expectEqual(Arena.Waves.BossAfterWave, 10)
		expectEqual(Arena.Waves.BossId, "Gatekeeper")
	end)

	t:test("boss stats are final at level 10 (wave scaling not applied twice)", function()
		local scaling = Enemies.Scaling
		local relative = EnemyScaling.relativeLevel(scaling, 10, body.level)
		expectEqual(relative, 1)
		expectEqual(EnemyScaling.health(scaling, body.maxHealth, relative), 2000)
		local low, high = EnemyScaling.damage(scaling, 25, 35, relative)
		expectTrue(low == 25 and high == 35)
		-- Normal enemies (authored at level 1) keep the M6 rule.
		expectEqual(EnemyScaling.relativeLevel(scaling, 10, 1), 10)
		expectEqual(EnemyScaling.health(scaling, 40, EnemyScaling.relativeLevel(scaling, 10, 1)), 94)
		-- A future encounter two levels higher grows from the authored values.
		expectEqual(EnemyScaling.health(scaling, body.maxHealth, EnemyScaling.relativeLevel(scaling, 12, 10)), 2420)
	end)

	t:test("phase thresholds: II at 70%, III at 30%, entered once each", function()
		local boss = ready()
		expectEqual(#BossBrain.updatePhase(boss, 0.75), 0)
		expectEqual(boss.phase, 1)
		local entered = BossBrain.updatePhase(boss, 0.7)
		expectEqual(#entered, 1)
		expectEqual(entered[1], 2)
		expectEqual(#boss.pendingSummons, 1)
		expectEqual(#BossBrain.updatePhase(boss, 0.65), 0, "no repeat")
		expectEqual(#BossBrain.updatePhase(boss, 0.9), 0, "healing never goes back")
		expectEqual(#BossBrain.updatePhase(boss, 0.7), 0, "re-crossing 70% does not repeat")
		expectEqual(boss.phase, 2)
		local third = BossBrain.updatePhase(boss, 0.3)
		expectEqual(third[1], 3)
		expectEqual(#boss.pendingSummons, 2)
		expectEqual(#BossBrain.updatePhase(boss, 0.1), 0)
		expectEqual(BossBrain.phaseForFraction(gk :: any, 0.71), 1)
		expectEqual(BossBrain.phaseForFraction(gk :: any, 0.31), 2)
		expectEqual(BossBrain.phaseForFraction(gk :: any, 0.3), 3)
	end)

	t:test("one large hit crossing both thresholds enters II and III with two staggered summons", function()
		local boss = ready()
		local entered = BossBrain.updatePhase(boss, 0.25)
		expectEqual(#entered, 2)
		expectTrue(entered[1] == 2 and entered[2] == 3, "in order")
		expectEqual(#boss.pendingSummons, 2)
		local legion = gk.summons.Legion
		expectTrue(near(boss.pendingSummons[1].timeLeft, legion.delay))
		expectTrue(near(boss.pendingSummons[2].timeLeft, legion.delay + legion.stagger))
		local w = world(0, -30)
		run(boss, w, legion.delay + 0.05)
		expectEqual(#w.summons, 1, "first summon after the delay")
		run(boss, w, legion.stagger)
		expectEqual(#w.summons, 2, "second summon staggered")
		run(boss, w, 5)
		expectEqual(#w.summons, 2, "never repeated")
	end)

	t:test("boss killed before pending phase effects run: summons are cancelled", function()
		local boss = ready()
		BossBrain.updatePhase(boss, 0.2)
		BossBrain.kill(boss)
		local w = world(0, -10)
		run(boss, w, 10)
		expectEqual(#w.summons, 0)
		expectEqual(#w.started, 0, "never attacks after death")
		expectEqual(#BossBrain.updatePhase(boss, 0.1), 0, "dead bosses never change phase")
		expectEqual(BossBrain.queueSummon(boss, "Legion"), false)
		expectEqual(BossBrain.force(boss, "InfernalSlam"), false)
	end)

	t:test("scheduler: phase I never uses Infernal Nova; range filters attacks", function()
		local boss = ready()
		local close = BossBrain.validAttacks(boss, 6)
		expectTrue(table.find(close, "InfernalSlam") ~= nil and table.find(close, "CrescentCleave") ~= nil)
		expectEqual(table.find(close, "InfernalNova"), nil, "no nova in phase I")
		local mid = BossBrain.validAttacks(boss, 14)
		expectEqual(#mid, 1)
		expectEqual(mid[1], "InfernalSlam", "cleave needs <= 9 studs")
		expectEqual(#BossBrain.validAttacks(boss, 30), 0, "phase I: too far for anything -> walk")
		BossBrain.updatePhase(boss, 0.5)
		local far = BossBrain.validAttacks(boss, 30)
		expectEqual(#far, 1)
		expectEqual(far[1], "InfernalNova")
	end)

	t:test("scheduler: cooldowns, no back-to-back repeats, weighted choice", function()
		local boss = ready()
		expectEqual(BossBrain.chooseAttack(boss, 6, 0), "InfernalSlam", "roll 0 -> first by weight")
		expectEqual(BossBrain.chooseAttack(boss, 6, 0.99), "CrescentCleave")
		boss.lastAttack, boss.repeats = "CrescentCleave", 1
		local list = BossBrain.validAttacks(boss, 6)
		expectEqual(#list, 1)
		expectEqual(list[1], "InfernalSlam", "the last attack is excluded while another is valid")
		boss.cooldowns.InfernalSlam = 2
		local only = BossBrain.validAttacks(boss, 6)
		expectEqual(only[1], "CrescentCleave", "repeat allowed when it is the only valid attack")
		boss.cooldowns.CrescentCleave = 1
		expectEqual(BossBrain.chooseAttack(boss, 6, 0.5), nil, "everything on cooldown")
	end)

	t:test("attack timeline: windup, execute once, recovery, gap; never overlapping", function()
		local w = world(0, -6)
		local boss = ready()
		w.roll = 0 -- Infernal Slam
		BossBrain.step(boss, DT, w.ctx)
		expectEqual(boss.state, S.Windup)
		expectEqual(w.started[1], "InfernalSlam")
		-- Committed location: target at 6 studs -> centre on the target (offset 6), not following.
		expectTrue(near(boss.attackX, 0) and near(boss.attackZ, -6))
		w.px, w.pz = 20, 20
		BossBrain.force(boss, "CrescentCleave") -- forced while busy: waits
		run(boss, w, 1.2 - DT * 2)
		expectEqual(#w.executed, 0, "nothing during the windup")
		expectTrue(near(boss.attackX, 0) and near(boss.attackZ, -6), "area never follows the player")
		expectEqual(#w.started, 1, "no overlapping attack")
		run(boss, w, DT * 3)
		expectEqual(#w.executed, 1)
		expectEqual(w.executed[1], "InfernalSlam")
		expectEqual(boss.state, S.Recovery)
		run(boss, w, 1)
		expectEqual(#w.started, 2, "forced attack starts after the recovery")
		expectEqual(w.started[2], "CrescentCleave")
		expectEqual(#w.executed, 1, "slam executed exactly once")
	end)

	t:test("phase III: 25% increased attack speed and 20% increased movement speed", function()
		local boss = ready()
		BossBrain.updatePhase(boss, 0.2)
		expectTrue(near(BossBrain.moveSpeed(boss), 8.4))
		local w = world(0, -6)
		w.roll = 0
		BossBrain.step(boss, DT, w.ctx)
		expectEqual(w.started[1], "InfernalSlam")
		expectTrue(near(boss.windup, 1.2 / 1.25))
		expectTrue(near(boss.recovery, 0.8 / 1.25))
		expectTrue(near(boss.cooldowns.InfernalSlam, 4 / 1.25))
		local slow = ready()
		expectTrue(near(BossBrain.moveSpeed(slow), 7))
	end)

	t:test("movement: approaches to the stop distance, stays inside the arena", function()
		local w = world(0, -60)
		local boss = ready()
		run(boss, w, 1)
		expectTrue(near(boss.z, -7, 0.01), "7 studs/s")
		run(boss, w, 20)
		local distance = math.sqrt((boss.x - w.px) ^ 2 + (boss.z - w.pz) ^ 2)
		expectTrue(distance >= gk.stopDistance - 1e-6, "never walks into the player")
	end)

	t:test("circle collision: inside hit, outside miss (player radius counted)", function()
		expectTrue(BossMath.insideCircle(0, 0, 12, 12.5, 0, 1))
		expectEqual(BossMath.insideCircle(0, 0, 12, 13.2, 0, 1), false)
		expectTrue(BossMath.insideCircle(5, 5, 12, 5, 5, 1))
	end)

	t:test("cone collision: 120 degrees in front, nobody behind", function()
		local function hit(px: number, pz: number): boolean
			return BossMath.insideCone(0, 0, 0, -1, 10, 120, px, pz, 1)
		end
		expectTrue(hit(0, -5), "straight ahead")
		expectTrue(hit(0, -10.5), "edge of the radius + body")
		expectEqual(hit(0, -11.5), false, "too far")
		local a59 = math.rad(59)
		expectTrue(hit(math.sin(a59) * 6, -math.cos(a59) * 6), "59° off-centre")
		local a61 = math.rad(61)
		expectEqual(hit(math.sin(a61) * 6, -math.cos(a61) * 6), false, "61° off-centre")
		expectEqual(hit(0, 5), false, "behind")
		expectEqual(hit(6, 0.5), false, "beside, slightly behind")
		expectTrue(hit(0, 0), "standing on the boss")
	end)

	t:test("radial directions: 16 even unit vectors", function()
		local directions = BossMath.radialDirections(16, 0, 360)
		expectEqual(#directions, 16)
		local sumX, sumZ = 0, 0
		for i, d in directions do
			expectTrue(near(d.x * d.x + d.z * d.z, 1))
			local expected = (i - 1) * math.pi * 2 / 16
			expectTrue(near(d.x, math.cos(expected)) and near(d.z, math.sin(expected)))
			sumX += d.x
			sumZ += d.z
		end
		expectTrue(near(sumX, 0) and near(sumZ, 0), "evenly spread")
		local fan = BossMath.radialDirections(3, 0, 90)
		expectTrue(near(math.deg(math.atan2(fan[1].z, fan[1].x)), -45) and near(fan[2].x, 1))
		expectEqual(#BossMath.radialDirections(0, 0, 360), 0)
	end)

	t:test("nova lanes alternate by half a step between casts", function()
		local boss = ready()
		BossBrain.updatePhase(boss, 0.5)
		local w = world(30, 0)
		BossBrain.force(boss, "InfernalNova")
		BossBrain.step(boss, DT, w.ctx)
		expectTrue(near(boss.novaAngle, 0), "first nova: a lane points at the target")
		run(boss, w, 1 + 1 + 0.3)
		BossBrain.force(boss, "InfernalNova")
		run(boss, w, DT)
		expectTrue(near(boss.novaAngle, math.pi / 16), "second nova: shifted half a lane")
	end)

	t:test("summon limits respect the boss cap and the enemy cap", function()
		expectEqual(BossMath.summonAllowance(8, 0, 24, 400), 8)
		expectEqual(BossMath.summonAllowance(8, 20, 24, 400), 4)
		expectEqual(BossMath.summonAllowance(8, 0, 24, 3), 3)
		expectEqual(BossMath.summonAllowance(8, 30, 24, 400), 0)
		expectEqual(BossMath.summonAllowance(8, 0, 24, 0), 0)
	end)

	t:test("boss XP: monster level 10 × multiplier 10", function()
		local base = Progression.monsterExperience(Experience, 10)
		expectEqual(base, 498)
		expectEqual(Progression.killExperience(Experience, 8, 10, "Normal", 0, gk.experienceMultiplier), 4980)
		expectEqual(Progression.killExperience(Experience, 8, 10, "Normal", 0, nil), 498, "default multiplier 1")
		expectEqual(Progression.killExperience(Experience, 8, 10, "Normal", 0, 0 / 0), 498, "invalid -> 1")
		expectEqual(Progression.killExperience(Experience, 255, 10, "Normal", 0, 10), 0, "max level")
	end)

	t:test("boss XP eligibility: encounter boss yes; dev boss, summons and resets no", function()
		expectTrue(Progression.isRewardableRemoval("Killed", true, true), "encounter boss")
		expectEqual(Progression.isRewardableRemoval("Killed", false, true), false, "dev-spawned boss / summons")
		expectEqual(Progression.isRewardableRemoval("Reset", true, true), false, "encounter reset")
		expectEqual(Progression.isRewardableRemoval("Cleared", true, true), false, "cleared by dev")
	end)
end
