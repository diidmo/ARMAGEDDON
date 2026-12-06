--!strict
-- M10 lifecycle and network: reentrant-safe lists, bounded cosmetic queues, reset integrity,
-- snapshot ordering, multiplayer targeting rules.
local BossMath = require("../src/shared/Util/BossMath")
local BoundedQueue = require("../src/shared/Util/BoundedQueue")
local Combat = require("../src/shared/Config/Combat")
local Enemies = require("../src/shared/Config/Enemies")
local EnemySnapshot = require("../src/shared/Util/EnemySnapshot")
local LiveList = require("../src/shared/Util/LiveList")
local SpatialGrid = require("../src/shared/Util/SpatialGrid")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue

	local function item(name: string, faction: string?): any
		return { name = name, faction = faction or "Players", alive = false }
	end

	t:test("LiveList: removal of OTHER items during iteration never skips or repeats items", function()
		-- Models the M10 bug: a Holy Bolt hit kills the boss, whose cleanup clears every enemy
		-- projectile while the projectile loop is still running.
		local list = LiveList.new()
		local items = {
			item("nova1", "Enemies"),
			item("bolt"),
			item("nova2", "Enemies"),
			item("bolt2"),
			item("nova3", "Enemies"),
		}
		for _, it in items do
			LiveList.add(list, it)
		end
		local visits: { [string]: number } = {}
		local ended: { [string]: number } = {}
		local function finish(it: any)
			if LiveList.kill(list, it) then
				ended[it.name] = (ended[it.name] or 0) + 1
			end
		end
		LiveList.beginIteration(list)
		for index = 1, #list.items do
			local it = list.items[index]
			if not it.alive then
				continue
			end
			visits[it.name] = (visits[it.name] or 0) + 1
			if it.name == "bolt" then
				for _, other in table.clone(list.items) do
					if other.faction == "Enemies" then
						finish(other) -- boss cleanup from inside the hit callback
					end
				end
				finish(it) -- the bolt itself ends on the hit
			end
		end
		LiveList.endIteration(list)
		expectEqual(visits.bolt, 1, "bolt processed once")
		expectEqual(visits.bolt2, 1, "later item still processed")
		expectEqual(visits.nova2, nil, "removed item not processed")
		for _, name in { "nova1", "nova2", "nova3", "bolt" } do
			expectEqual(ended[name], 1, name .. " ended exactly once")
		end
		expectEqual(#list.items, 1)
		expectEqual(list.items[1].name, "bolt2")
		expectEqual(list.aliveCount, 1)
	end)

	t:test("LiveList: kill outside iteration compacts immediately; double kill is a no-op", function()
		local list = LiveList.new()
		local a, b, c = item("a"), item("b"), item("c")
		LiveList.add(list, a)
		LiveList.add(list, b)
		LiveList.add(list, c)
		expectTrue(LiveList.kill(list, b))
		expectEqual(LiveList.kill(list, b), false)
		expectEqual(#list.items, 2)
		expectEqual(list.items[1], a)
		expectEqual(list.items[2], c)
		expectEqual(list.aliveCount, 2)
	end)

	t:test("LiveList: items added during iteration are kept and counted", function()
		local list = LiveList.new()
		LiveList.add(list, item("a"))
		LiveList.beginIteration(list)
		LiveList.add(list, item("spawned"))
		LiveList.endIteration(list)
		expectEqual(#list.items, 2)
		expectEqual(list.aliveCount, 2)
	end)

	t:test("BoundedQueue: batches are capped, the rest follows in order", function()
		local q = BoundedQueue.new(10)
		for i = 1, 7 do
			BoundedQueue.push(q, i)
		end
		local first = BoundedQueue.take(q, 3)
		expectEqual(#first, 3)
		expectEqual(first[1], 1)
		expectEqual(BoundedQueue.size(q), 4)
		local rest = BoundedQueue.take(q, 100)
		expectEqual(#rest, 4)
		expectEqual(rest[1], 4)
		expectEqual(rest[4], 7)
		expectEqual(BoundedQueue.size(q), 0)
		expectEqual(#BoundedQueue.take(q, 5), 0)
	end)

	t:test("BoundedQueue: overflow drops new cosmetic entries and counts them", function()
		local q = BoundedQueue.new(5)
		for i = 1, 9 do
			BoundedQueue.push(q, i)
		end
		expectEqual(BoundedQueue.size(q), 5)
		expectEqual(q.dropped, 4)
		local batch = BoundedQueue.take(q, 10)
		expectEqual(batch[1], 1)
		expectEqual(batch[5], 5)
	end)

	t:test("BoundedQueue: memory stays bounded over many frames", function()
		local q = BoundedQueue.new(400)
		for _ = 1, 2000 do
			for i = 1, 30 do
				BoundedQueue.push(q, i)
			end
			BoundedQueue.take(q, 80)
		end
		expectEqual(BoundedQueue.size(q), 0)
		expectTrue(#q.items <= 400, "internal storage reclaimed")
	end)

	t:test("damage feedback limits are sane", function()
		expectTrue(Combat.DamageFeedbackMaxPerBatch >= 20)
		expectTrue(Combat.DamageFeedbackQueueCapacity >= Combat.DamageFeedbackMaxPerBatch * 2)
	end)

	t:test("snapshots: late, duplicated and reordered packets are ignored (incl. wrap-around)", function()
		local last = 100
		expectEqual(EnemySnapshot.isNewer(99, last), false, "late")
		expectEqual(EnemySnapshot.isNewer(100, last), false, "duplicate")
		expectTrue(EnemySnapshot.isNewer(101, last), "next")
		expectTrue(EnemySnapshot.isNewer(0, 4294967295), "wrap-around")
		expectEqual(EnemySnapshot.isNewer(4294967295, 0), false, "old across wrap")
	end)

	t:test("snapshots: chunked packets stay under the unreliable payload limit at the enemy cap", function()
		local entries = {}
		for i = 1, Enemies.Simulation.MaxEnemies do
			table.insert(entries, { id = i, x = i, z = -i, yaw = 0, state = 1 })
		end
		local packets = EnemySnapshot.encodeChunked(1, entries, Enemies.Simulation.MaxEntriesPerPacket)
		expectEqual(#packets, math.ceil(Enemies.Simulation.MaxEnemies / Enemies.Simulation.MaxEntriesPerPacket))
		for _, packet in packets do
			expectTrue(buffer.len(packet) <= 900)
		end
	end)

	t:test("reset integrity: pending summons of an old encounter never spawn", function()
		local pending = {
			{ at = 1, token = 3, entry = "old" },
			{ at = 1, token = 4, entry = "current" },
		}
		local due = BossMath.takeDueSpawns(pending, 2, 4)
		expectEqual(#due, 1)
		expectEqual(due[1], "current")
		expectEqual(#pending, 0, "old entry dropped, not kept forever")
	end)

	t:test("spatial grid: removed targets disappear from queries (no ghost targets)", function()
		local grid = SpatialGrid.new(8)
		for id = 1, 50 do
			grid:update(id, id, 0)
		end
		for id = 1, 50, 2 do
			grid:remove(id)
		end
		local seen = 0
		grid:query(25, 0, 100, function(id)
			expectTrue(id % 2 == 0, "only living ids")
			seen += 1
		end)
		expectEqual(seen, 25)
		expectEqual(grid.count, 25)
	end)

	t:test("multiplayer: enemies chase the nearest living player within range", function()
		-- Mirrors EnemyService.findTarget (dead players are not sampled at all).
		local players = {
			{ name = "A", x = 30, z = 0, alive = true },
			{ name = "B", x = 10, z = 0, alive = false },
			{ name = "C", x = -20, z = 0, alive = true },
		}
		local function nearest(x: number, z: number): string?
			local best, bestSq = nil, Enemies.Simulation.TargetSearchRadius ^ 2
			for _, p in players do
				if p.alive then
					local d = (p.x - x) ^ 2 + (p.z - z) ^ 2
					if d <= bestSq then
						best, bestSq = p.name, d
					end
				end
			end
			return best
		end
		expectEqual(nearest(0, 0), "C", "dead B ignored")
		players[3].alive = false
		expectEqual(nearest(0, 0), "A", "retarget when C dies")
		players[1].alive = false
		expectEqual(nearest(0, 0), nil, "all dead -> no target")
	end)
end
