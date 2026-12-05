--!strict
local Arena = require("../src/shared/Config/Arena")
local CastMath = require("../src/shared/Util/CastMath")
local Enemies = require("../src/shared/Config/Enemies")
local EnemyBrain = require("../src/server/Combat/EnemyBrain")
local FactionRules = require("../src/shared/Util/FactionRules")
local Progression = require("../src/shared/Util/Progression")
local WaveMath = require("../src/shared/Util/WaveMath")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue
	local S = EnemyBrain.States
	local M = EnemyBrain.MoveModes
	local imp = Enemies.Definitions.InfernalImp
	local DT = 1 / Enemies.Simulation.TickRate

	local function world(px: number, pz: number)
		local w = {
			px = px,
			pz = pz,
			alive = true,
			started = 0,
			shots = {} :: { { x: number, z: number, dirX: number, dirZ: number } },
		}
		w.ctx = {
			findTarget = function(_enemy)
				return w.alive, w.px, w.pz
			end,
			forEachNeighbor = function() end,
			clamp = function(x, z)
				return math.clamp(x, -98, 98), math.clamp(z, -98, 98)
			end,
			onAttackStarted = function()
				w.started += 1
			end,
			onAttackImpact = function()
				error("ranged enemies must not use melee impacts")
			end,
			onRangedAttack = function(enemy, dirX, dirZ)
				table.insert(w.shots, { x = enemy.x, z = enemy.z, dirX = dirX, dirZ = dirZ })
			end,
		}
		return w
	end

	local function spawned(x: number, z: number)
		local enemy = EnemyBrain.new(1, imp, x, z, 0)
		enemy.state = S.Chasing
		return enemy
	end

	local function run(enemy, w, seconds: number)
		for _ = 1, math.floor(seconds / DT + 0.5) do
			EnemyBrain.step(enemy, DT, w.ctx)
		end
	end

	local function distance(enemy, w): number
		return math.sqrt((enemy.x - w.px) ^ 2 + (enemy.z - w.pz) ^ 2)
	end

	t:test("Infernal Imp matches the M7 spec", function()
		expectEqual(imp.maxHealth, 25)
		expectEqual(imp.damage.min, 8)
		expectEqual(imp.damage.max, 12)
		expectEqual(imp.damage.damageType, "Fire")
		expectEqual(imp.moveSpeed, 8)
		expectEqual(imp.attackInterval, 2.5)
		expectEqual(imp.attackWindup, 0.6)
		expectEqual(imp.attackRange, 45)
		expectEqual(imp.preferredDistance, 25)
		expectEqual(imp.attackKind, "Ranged")
		local projectile = Enemies.Projectiles[imp.projectileId :: string]
		expectEqual(projectile.speed, 35)
		expectEqual(projectile.damageType, "Fire")
		expectTrue(projectile.maxDistance > imp.attackRange, "reaches targets at max attack range")
		expectEqual(Enemies.Definitions.LesserDemon.attackKind, "Melee", "Lesser Demon unchanged")
	end)

	t:test("hysteresis: approach far, hold in the band, retreat when close", function()
		expectEqual(EnemyBrain.rangedMoveMode(imp, M.Hold, 40), M.Approach)
		expectEqual(EnemyBrain.rangedMoveMode(imp, M.Approach, 27), M.Approach, "keeps approaching to 25")
		expectEqual(EnemyBrain.rangedMoveMode(imp, M.Approach, 25), M.Hold)
		expectEqual(EnemyBrain.rangedMoveMode(imp, M.Hold, 27), M.Hold, "no flip-flop at 27")
		expectEqual(EnemyBrain.rangedMoveMode(imp, M.Hold, 18), M.Hold)
		expectEqual(EnemyBrain.rangedMoveMode(imp, M.Hold, 10), M.Retreat)
		expectEqual(EnemyBrain.rangedMoveMode(imp, M.Retreat, 18), M.Retreat, "keeps retreating to 21")
		expectEqual(EnemyBrain.rangedMoveMode(imp, M.Retreat, 21), M.Hold)
	end)

	t:test("approaches when out of range and attacks from at most 45 studs", function()
		local w = world(0, -80)
		local enemy = spawned(0, 0)
		local before = distance(enemy, w)
		run(enemy, w, 1)
		expectTrue(distance(enemy, w) < before, "moved closer")
		for _ = 1, 200 do
			if w.started > 0 then
				break
			end
			EnemyBrain.step(enemy, DT, w.ctx)
		end
		expectEqual(w.started, 1)
		expectEqual(enemy.state, S.Windup)
		expectTrue(distance(enemy, w) <= imp.attackRange + 1e-6)
	end)

	t:test("retreats when the player is too close and stops at a safe distance", function()
		local w = world(0, -8)
		local enemy = spawned(0, 0)
		enemy.attackCooldown = 1000 -- isolate movement
		run(enemy, w, 0.5)
		expectTrue(distance(enemy, w) > 8, "backs away")
		run(enemy, w, 4)
		local d = distance(enemy, w)
		expectTrue(d >= imp.retreatStopDistance :: number - 0.5 and d <= imp.approachDistance :: number, tostring(d))
		local x, z = enemy.x, enemy.z
		run(enemy, w, 3)
		expectTrue(math.abs(enemy.x - x) < 1e-6 and math.abs(enemy.z - z) < 1e-6, "holds without oscillating")
	end)

	t:test("windup: stands still, fires ONCE at the target's position at the end", function()
		local w = world(0, -30)
		local enemy = spawned(0, 0)
		EnemyBrain.step(enemy, DT, w.ctx)
		expectEqual(enemy.state, S.Windup)
		local x, z = enemy.x, enemy.z
		w.px, w.pz = 20, -30 -- target moves during the windup
		run(enemy, w, imp.attackWindup - DT * 2)
		expectEqual(#w.shots, 0, "nothing during the windup")
		expectTrue(enemy.x == x and enemy.z == z, "no movement during the windup")
		run(enemy, w, DT * 3)
		expectEqual(#w.shots, 1)
		local shot = w.shots[1]
		local ex, ez = 20 / math.sqrt(20 ^ 2 + 30 ^ 2), -30 / math.sqrt(20 ^ 2 + 30 ^ 2)
		expectTrue(math.abs(shot.dirX - ex) < 1e-6 and math.abs(shot.dirZ - ez) < 1e-6, "aimed at the final position")
		run(enemy, w, imp.attackImpactTime + imp.attackRecovery + DT)
		expectEqual(enemy.state, S.Chasing, "recovers")
		expectEqual(#w.shots, 1, "no second shot before the interval")
		run(enemy, w, imp.attackInterval)
		expectEqual(#w.shots, 2, "next attack after the interval")
	end)

	t:test("an imp killed during its windup never fires", function()
		local w = world(0, -30)
		local enemy = spawned(0, 0)
		EnemyBrain.step(enemy, DT, w.ctx)
		expectEqual(enemy.state, S.Windup)
		EnemyBrain.kill(enemy)
		run(enemy, w, 2)
		expectEqual(#w.shots, 0)
	end)

	t:test("faction rules: no friendly fire", function()
		expectEqual(FactionRules.canHit(FactionRules.Enemies, FactionRules.Enemies), false, "demons never hit demons")
		expectEqual(FactionRules.canHit(FactionRules.Players, FactionRules.Players), false)
		expectTrue(FactionRules.canHit(FactionRules.Enemies, FactionRules.Players))
		expectTrue(FactionRules.canHit(FactionRules.Players, FactionRules.Enemies))
	end)

	t:test("fireball collision is swept; expiry after range / speed", function()
		local projectile = Enemies.Projectiles.ImpFireball
		-- 35 studs/s at 60 FPS moves ~0.58 studs per step; even a long 0.5 s step is swept.
		local reach = projectile.radius + 1.2 -- + player body radius
		local hitT = CastMath.segmentCircleT(0, 0, 0, -17.5, 0.5, -10, reach)
		expectTrue(hitT ~= nil, "player on the path is hit")
		local missT = CastMath.segmentCircleT(0, 0, 0, -17.5, 4, -10, reach)
		expectEqual(missT, nil, "4 studs to the side (one dodge) is a miss")
		expectTrue(math.abs(projectile.maxDistance / projectile.speed - 55 / 35) < 1e-9)
	end)

	t:test("wave composition: 5, 10, then 12+3, 16+4, 20+5 and ~20% imps later", function()
		local composition = Arena.Waves.Composition
		local function counts(wave: number): (number, number)
			local total = WaveMath.enemiesForWave(Arena.Waves, wave)
			local demons, imps = 0, 0
			for _, entry in WaveMath.composition(composition, wave, total) do
				if entry.id == "LesserDemon" then
					demons = entry.count
				elseif entry.id == "InfernalImp" then
					imps = entry.count
				end
			end
			expectEqual(demons + imps, total, "wave " .. wave .. " total preserved")
			return demons, imps
		end
		local expected = { { 5, 0 }, { 10, 0 }, { 12, 3 }, { 16, 4 }, { 20, 5 } }
		for wave, pair in expected do
			local demons, imps = counts(wave)
			expectEqual(demons, pair[1], "wave " .. wave .. " demons")
			expectEqual(imps, pair[2], "wave " .. wave .. " imps")
		end
		for wave = 6, 40 do
			local demons, imps = counts(wave)
			expectTrue(math.abs(imps / (demons + imps) - 0.2) <= 0.5 / (demons + imps) + 1e-9, "wave " .. wave)
		end
	end)

	t:test("composition supports more enemy types; spawn order spreads them", function()
		local custom = {
			{
				fromWave = 1,
				shares = { { id = "A", share = 0.5 }, { id = "B", share = 0.3 }, { id = "C", share = 0.2 } },
			},
		}
		local result = WaveMath.composition(custom, 1, 10)
		expectEqual(result[1].count + result[2].count + result[3].count, 10)
		expectEqual(result[3].count, 2)
		local order = WaveMath.spawnOrder({ { id = "LesserDemon", count = 12 }, { id = "InfernalImp", count = 3 } })
		expectEqual(#order, 15)
		local impPositions = {}
		for index, id in order do
			if id == "InfernalImp" then
				table.insert(impPositions, index)
			end
		end
		expectEqual(#impPositions, 3)
		expectTrue(impPositions[1] > 1 and impPositions[1] <= 6, "first imp is not at the very start")
		expectTrue(impPositions[3] >= 12, "imps spread to the end")
	end)

	t:test("both enemy types award XP when eligible; dev spawns and dummies never", function()
		expectTrue(Progression.isRewardableRemoval("Killed", true, true), "wave demon or imp")
		expectEqual(Progression.isRewardableRemoval("Killed", false, true), false, "dev-spawned (stress test)")
		expectEqual(Progression.isRewardableRemoval("Reset", true, true), false, "encounter reset is not a kill")
	end)
end
