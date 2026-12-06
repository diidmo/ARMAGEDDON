--!strict
-- M9 Summon Legion: ring formation, wall handling, separation, timeline and cancellation.
local Arena = require("../src/shared/Config/Arena")
local Bosses = require("../src/shared/Config/Bosses")
local BossMath = require("../src/shared/Util/BossMath")
local WaveMath = require("../src/shared/Util/WaveMath")

return function(t)
	local expectEqual, expectTrue = t.expectEqual, t.expectTrue
	local legion = Bosses.Definitions.Gatekeeper.summons.Legion
	local F = legion.formation
	local HALF = Arena.Size / 2

	local function options(players: { BossMath.Point }?): BossMath.FormationOptions
		return {
			half = HALF,
			edgeMargin = F.edgeMargin,
			minSeparation = F.minSeparation,
			minPlayerDistance = F.minPlayerDistance,
			players = players or {},
		}
	end

	local function minPairDistance(points: { BossMath.Point }): number
		local best = math.huge
		for i = 1, #points do
			for j = i + 1, #points do
				best = math.min(best, math.sqrt((points[i].x - points[j].x) ^ 2 + (points[i].z - points[j].z) ^ 2))
			end
		end
		return best
	end

	local function allInside(points: { BossMath.Point }): boolean
		local limit = HALF - F.edgeMargin + 1e-6
		for _, p in points do
			if math.abs(p.x) > limit or math.abs(p.z) > limit then
				return false
			end
		end
		return true
	end

	t:test("Legion config: 6 Lesser Demons + 2 Infernal Imps, radius 18, vortex timings", function()
		local counts = {}
		for _, group in legion.enemies do
			counts[group.id] = (counts[group.id] or 0) + group.count
		end
		expectEqual(counts.LesserDemon, 6)
		expectEqual(counts.InfernalImp, 2)
		expectEqual(#WaveMath.spawnOrder(legion.enemies), 8)
		expectEqual(F.radius, 18)
		expectEqual(legion.vortex.buildup, 0.8)
		expectEqual(legion.vortex.eruption, 0.2)
		expectEqual(legion.vortex.emergence, 0.4)
		expectEqual(legion.vortex.fade, 0.6)
		expectEqual(legion.experience, false, "summons never award XP")
	end)

	t:test("open floor: 8 positions evenly spaced on the radius-18 circle around the boss", function()
		local points = BossMath.formationPositions(10, -5, 8, 18, 0, options())
		expectEqual(#points, 8)
		for i, p in points do
			local distance = math.sqrt((p.x - 10) ^ 2 + (p.z + 5) ^ 2)
			expectTrue(math.abs(distance - 18) < 1e-6, "on the ring")
			local angle = math.atan2(p.z + 5, p.x - 10)
			local expected = (i - 1) * math.pi * 2 / 8
			local diff = math.abs(((angle - expected + math.pi) % (math.pi * 2)) - math.pi)
			expectTrue(diff < 1e-6, "evenly spaced")
		end
	end)

	t:test("random start angle rotates the ring but keeps spacing", function()
		local a = BossMath.formationPositions(0, 0, 8, 18, 0.7, options())
		expectEqual(#a, 8)
		expectTrue(math.abs(math.atan2(a[1].z, a[1].x) - 0.7) < 1e-6)
		expectTrue(math.abs(minPairDistance(a) - 2 * 18 * math.sin(math.pi / 8)) < 1e-6)
	end)

	t:test("boss next to a wall: all 8 placed inside the arena, separated", function()
		local x = HALF - Bosses.DevWallOffset
		local points = BossMath.formationPositions(x, 0, 8, 18, 0, options())
		expectEqual(#points, 8)
		expectTrue(allInside(points), "inside walls (edge margin)")
		expectTrue(minPairDistance(points) >= F.minSeparation - 1e-6, "separated")
	end)

	t:test("boss in a corner: relocated (not clamped onto one spot), inside and separated", function()
		local c = HALF - Bosses.DevWallOffset
		local points = BossMath.formationPositions(c, -c, 8, 18, 0.3, options())
		expectEqual(#points, 8)
		expectTrue(allInside(points))
		expectTrue(minPairDistance(points) >= F.minSeparation - 1e-6, "no stacked positions")
	end)

	t:test("positions keep away from living players", function()
		local players = { { x = 18, z = 0 }, { x = -18, z = 0 } } -- standing on two ideal spots
		local points = BossMath.formationPositions(0, 0, 8, 18, 0, options(players))
		expectEqual(#points, 8)
		for _, p in points do
			for _, pl in players do
				expectTrue(math.sqrt((p.x - pl.x) ^ 2 + (p.z - pl.z) ^ 2) >= F.minPlayerDistance - 1e-6)
			end
		end
	end)

	t:test("blocked spots (world check) are avoided", function()
		local o = options()
		o.isBlocked = function(x: number, _z: number)
			return x > 0 -- the whole +X half is blocked
		end
		local points = BossMath.formationPositions(0, 0, 8, 18, 0, o)
		expectEqual(#points, 8)
		for _, p in points do
			expectTrue(p.x <= 0)
		end
	end)

	t:test("count limits: 0 -> none, smaller allowance -> that many", function()
		expectEqual(#BossMath.formationPositions(0, 0, 0, 18, 0, options()), 0)
		expectEqual(#BossMath.formationPositions(0, 0, 3, 18, 0, options()), 3)
		expectEqual(BossMath.summonAllowance(8, 20, 24, 100), 4)
	end)

	t:test("impossible space: unplaceable positions are left out, never stacked", function()
		local o = options()
		o.half = 8
		o.edgeMargin = 6 -- a 4x4 usable square
		o.minSeparation = 3
		local points = BossMath.formationPositions(0, 0, 8, 18, 0, o)
		expectTrue(#points < 8)
		expectTrue(#points >= 1)
		expectTrue(minPairDistance(points) >= 3 - 1e-6)
	end)

	t:test("timeline: spawn at the eruption (end of buildup), emerged after emergence", function()
		local tl = BossMath.summonTimeline(legion.vortex)
		expectTrue(math.abs(tl.spawnAt - 0.8) < 1e-9)
		expectTrue(math.abs(tl.eruptionEnd - 1.0) < 1e-9)
		expectTrue(math.abs(tl.emergedAt - 1.2) < 1e-9)
		expectTrue(math.abs(tl.finishedAt - 1.8) < 1e-9)
		local zero = BossMath.summonTimeline({ buildup = -1, eruption = 0, emergence = 0, fade = 0 })
		expectEqual(zero.spawnAt, 0)
		expectEqual(zero.finishedAt, 0)
	end)

	t:test("pending spawns: due entries spawn once, early ones wait", function()
		local pending = {
			{ at = 1, token = 5, entry = "a" },
			{ at = 2, token = 5, entry = "b" },
		}
		local due = BossMath.takeDueSpawns(pending, 1.5, 5)
		expectEqual(#due, 1)
		expectEqual(due[1], "a")
		expectEqual(#pending, 1)
		expectEqual(#BossMath.takeDueSpawns(pending, 1.6, 5), 0)
		expectEqual(BossMath.takeDueSpawns(pending, 2, 5)[1], "b")
		expectEqual(#pending, 0)
	end)

	t:test("cancellation: boss died / reset (token changed or nil) drops pending spawns", function()
		local pending = {
			{ at = 1, token = 5, entry = "a" },
			{ at = 9, token = 5, entry = "b" },
		}
		expectEqual(#BossMath.takeDueSpawns(pending, 10, nil), 0, "no boss -> nothing spawns")
		expectEqual(#pending, 0)
		pending = { { at = 1, token = 5, entry = "a" } }
		expectEqual(#BossMath.takeDueSpawns(pending, 10, 6), 0, "new encounter -> old summons dropped")
		expectEqual(#pending, 0)
	end)

	t:test("formation radius and margins fit inside the arena", function()
		expectTrue(F.radius > 0 and F.radius * 2 < Arena.Size)
		expectTrue(F.edgeMargin >= Arena.WalkableInset)
		expectTrue(F.minSeparation > 0 and F.minPlayerDistance > 0)
		expectTrue(Bosses.DevWallOffset > 0 and Bosses.DevWallOffset < HALF)
	end)
end
