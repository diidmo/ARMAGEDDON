--!strict
local EnemyBrain = require("../src/server/Combat/EnemyBrain")
local Enemies = require("../src/shared/Config/Enemies")
local WaveMath = require("../src/shared/Util/WaveMath")
local Arena = require("../src/shared/Config/Arena")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue
	local S = EnemyBrain.States
	local def = Enemies.Definitions.LesserDemon
	local DT = 1 / Enemies.Simulation.TickRate

	-- Test world: one target (player) at a mutable position; records attack events.
	local function world(px: number, pz: number)
		local w = {
			px = px,
			pz = pz,
			targetAlive = true,
			started = 0,
			impacts = {} :: { { x: number, z: number, r: number } },
			neighbors = {} :: { { number } },
		}
		w.ctx = {
			findTarget = function(_enemy)
				return w.targetAlive, w.px, w.pz
			end,
			forEachNeighbor = function(_enemy, _radius, callback)
				for _, n in w.neighbors do
					callback(n[1], n[2])
				end
			end,
			clamp = function(x, z)
				return math.clamp(x, -98, 98), math.clamp(z, -98, 98)
			end,
			onAttackStarted = function(_enemy)
				w.started += 1
			end,
			onAttackImpact = function(_enemy, x, z, r)
				table.insert(w.impacts, { x = x, z = z, r = r })
			end,
		}
		return w
	end

	local function run(enemy, w, seconds: number)
		for _ = 1, math.floor(seconds / DT + 0.5) do
			EnemyBrain.step(enemy, DT, w.ctx)
		end
	end

	-- Steps until predicate() is true (or maxSeconds pass). Returns true if it became true.
	local function runUntil(enemy, w, predicate: () -> boolean, maxSeconds: number): boolean
		for _ = 1, math.floor(maxSeconds / DT + 0.5) do
			if predicate() then
				return true
			end
			EnemyBrain.step(enemy, DT, w.ctx)
		end
		return predicate()
	end

	t:test("Lesser Demon matches the approved M4 values", function()
		expectEqual(def.level, 1)
		expectEqual(def.maxHealth, 40)
		expectEqual(def.damage.min, 5)
		expectEqual(def.damage.max, 8)
		expectEqual(def.moveSpeed, 10)
		expectEqual(def.attackInterval, 1.5)
		expectEqual(def.attackWindup, 0.5)
		expectEqual(def.attackRange, 4)
		-- Holy Bolt 15-25: two average hits (40) or at most three hits kill it.
		expectTrue(def.maxHealth <= 3 * 15 and def.maxHealth > 25)
		expectTrue(def.attackWindup + def.attackImpactTime + def.attackRecovery <= def.attackInterval)
	end)

	t:test("spawns harmless and untargetable, then chases", function()
		local w = world(0, -50)
		local enemy = EnemyBrain.new(1, def, 0, 0, 0)
		expectEqual(enemy.state, S.Spawning)
		expectEqual(EnemyBrain.isTargetable(enemy), false)
		run(enemy, w, def.spawnTime - 0.1)
		expectEqual(enemy.z, 0, "does not move while spawning")
		run(enemy, w, 0.2)
		expectEqual(enemy.state, S.Chasing)
		expectTrue(EnemyBrain.isTargetable(enemy))
		local z0 = enemy.z
		run(enemy, w, 1)
		local moved = z0 - enemy.z
		expectTrue(moved > 9 and moved < 11, "moves at ~10 studs/s towards the target: " .. moved)
	end)

	t:test("windup locks the attack area; stepping out avoids the hit", function()
		local w = world(0, -3)
		local enemy = EnemyBrain.new(1, def, 0, 0, 0)
		expectTrue(runUntil(enemy, w, function()
			return enemy.state == S.Windup
		end, def.spawnTime + 0.5))
		expectEqual(w.started, 1)
		local lockedX, lockedZ = enemy.attackX, enemy.attackZ
		expectTrue(math.abs(lockedZ - -def.attackOffset) < 1e-6, "area in front of the enemy")
		-- Player dodges sideways during the windup.
		w.px, w.pz = 8, -3
		expectTrue(runUntil(enemy, w, function()
			return #w.impacts > 0
		end, def.attackWindup + def.attackImpactTime + 0.2))
		expectEqual(#w.impacts, 1, "exactly one impact")
		expectEqual(w.impacts[1].x, lockedX)
		expectEqual(w.impacts[1].z, lockedZ)
		expectEqual(
			EnemyBrain.isInsideAttack(lockedX, lockedZ, def.attackRadius, w.px, w.pz, 1),
			false,
			"dodged player is outside the locked area"
		)
		expectTrue(EnemyBrain.isInsideAttack(lockedX, lockedZ, def.attackRadius, 0, -3, 1), "standing still is hit")
	end)

	t:test("does not move during windup/attack and respects the attack interval", function()
		local w = world(0, -3)
		local enemy = EnemyBrain.new(1, def, 0, 0, 0)
		runUntil(enemy, w, function()
			return enemy.state == S.Windup
		end, def.spawnTime + 0.5)
		local x, z = enemy.x, enemy.z
		w.px, w.pz = 0, -3.5
		run(enemy, w, def.attackWindup)
		expectEqual(enemy.x, x)
		expectEqual(enemy.z, z)
		-- Over 6 seconds in range: about 6 / attackInterval attacks.
		local before = w.started
		run(enemy, w, 6)
		local attacks = w.started - before
		expectTrue(attacks >= 3 and attacks <= 4, "attacks in 6 s: " .. attacks)
	end)

	t:test("idles without a living target and resumes when one appears", function()
		local w = world(0, -40)
		w.targetAlive = false
		local enemy = EnemyBrain.new(1, def, 0, 0, 0)
		run(enemy, w, def.spawnTime + 0.5)
		expectEqual(enemy.state, S.Idle)
		expectEqual(enemy.z, 0)
		w.targetAlive = true
		run(enemy, w, 0.5)
		expectEqual(enemy.state, S.Chasing)
		expectTrue(enemy.z < 0)
	end)

	t:test("separation pushes overlapping enemies apart; clamp keeps them inside", function()
		local w = world(0, 0)
		w.targetAlive = false
		w.neighbors = { { 0.5, 0 } }
		local enemy = EnemyBrain.new(1, def, 0, 0, 0)
		run(enemy, w, def.spawnTime + 0.3)
		expectTrue(enemy.x < 0, "pushed away from the neighbour on +X")
		local edge = EnemyBrain.new(2, def, 97.9, 0, 0)
		w.neighbors = { { 96, 0 } } -- pushes towards +X, into the clamp
		run(edge, w, def.spawnTime + 1)
		expectTrue(edge.x <= 98)
	end)

	t:test("dead enemies do nothing", function()
		local w = world(0, -3)
		local enemy = EnemyBrain.new(1, def, 0, 0, 0)
		runUntil(enemy, w, function()
			return enemy.state == S.Windup
		end, def.spawnTime + 0.5)
		EnemyBrain.kill(enemy)
		run(enemy, w, 3)
		expectEqual(#w.impacts, 0)
		expectEqual(EnemyBrain.isTargetable(enemy), false)
	end)

	t:test("yaw convention matches Roblox LookVector", function()
		-- LookVector of CFrame.Angles(0, yaw, 0) is (-sin yaw, 0, -cos yaw).
		for _, dir in { { 0, -1 }, { 1, 0 }, { -0.6, 0.8 } } do
			local yaw = EnemyBrain.yawFromDirection(dir[1], dir[2])
			expectTrue(math.abs(-math.sin(yaw) - dir[1]) < 1e-9 and math.abs(-math.cos(yaw) - dir[2]) < 1e-9)
		end
	end)

	t:test("wave sizes: 5, 10, 15 ... wave 10 = 50", function()
		local waves = Arena.Waves
		expectEqual(WaveMath.enemiesForWave(waves, 1), 5)
		expectEqual(WaveMath.enemiesForWave(waves, 2), 10)
		expectEqual(WaveMath.enemiesForWave(waves, 3), 15)
		expectEqual(WaveMath.enemiesForWave(waves, 10), 50)
		expectEqual(WaveMath.enemiesForWave(waves, 0), 0)
	end)

	t:test("spawn allowance respects queue, batch and active cap", function()
		expectEqual(WaveMath.spawnAllowance(10, 0, 60, 4), 4)
		expectEqual(WaveMath.spawnAllowance(2, 0, 60, 4), 2)
		expectEqual(WaveMath.spawnAllowance(10, 58, 60, 4), 2)
		expectEqual(WaveMath.spawnAllowance(10, 60, 60, 4), 0)
		expectEqual(WaveMath.spawnAllowance(10, 70, 60, 4), 0)
	end)
end
