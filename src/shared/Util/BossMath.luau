--!strict
--[[
	BossMath – pure boss rules (M8): attack geometry and summon limits (phases and scheduling
	are in Server/Combat/BossBrain).
	No Roblox APIs; unit-tested with Lune and shared by server (authority) and client (telegraphs
	drawn from the same numbers).
]]

local BossMath = {}

export type Direction = { x: number, z: number }

-- True if a player circle (px, pz, playerRadius) overlaps the circle (cx, cz, radius).
function BossMath.insideCircle(
	cx: number,
	cz: number,
	radius: number,
	px: number,
	pz: number,
	playerRadius: number
): boolean
	local dx, dz = px - cx, pz - cz
	local reach = radius + playerRadius
	return dx * dx + dz * dz <= reach * reach
end

--[[
	Cone test (Crescent Cleave): the player's centre must be within radius + playerRadius of the
	origin AND within angleDegrees / 2 of the locked direction (dirX, dirZ unit vector).
	A player standing on the origin itself counts as inside. Players behind are never hit.
]]
function BossMath.insideCone(
	ox: number,
	oz: number,
	dirX: number,
	dirZ: number,
	radius: number,
	angleDegrees: number,
	px: number,
	pz: number,
	playerRadius: number
): boolean
	local dx, dz = px - ox, pz - oz
	local distanceSq = dx * dx + dz * dz
	local reach = radius + playerRadius
	if distanceSq > reach * reach then
		return false
	end
	local distance = math.sqrt(distanceSq)
	if distance < 1e-4 then
		return true
	end
	local cosine = (dx * dirX + dz * dirZ) / distance
	return cosine >= math.cos(math.rad(angleDegrees) / 2) - 1e-9
end

--[[
	Evenly spread unit directions on the ground plane. spread 360 = full ring (count steps of
	360/count, no duplicate at the end); a smaller spread is centred on startAngle.
	Angles are radians measured from +X towards +Z.
]]
function BossMath.radialDirections(count: number, startAngle: number, spreadDegrees: number): { Direction }
	local result: { Direction } = {}
	count = math.max(0, math.floor(count))
	if count == 0 then
		return result
	end
	local spread = math.rad(math.clamp(spreadDegrees, 0, 360))
	local step, first
	if spreadDegrees >= 360 then
		step, first = spread / count, startAngle
	elseif count == 1 then
		step, first = 0, startAngle
	else
		step, first = spread / (count - 1), startAngle - spread / 2
	end
	for i = 0, count - 1 do
		local angle = first + step * i
		table.insert(result, { x = math.cos(angle), z = math.sin(angle) })
	end
	return result
end

export type Point = { x: number, z: number }

export type FormationOptions = {
	half: number, -- arena half size (walls at ±half)
	edgeMargin: number, -- keep positions this far inside the walls
	minSeparation: number, -- between formation positions
	minPlayerDistance: number, -- from every living player
	players: { Point },
	isBlocked: ((number, number) -> boolean)?, -- optional world check (e.g. obstacles)
}

local RING_FACTORS = { 1, 0.8, 1.2, 0.6, 1.4, 0.45, 1.7, 2.1 }
local ANGLE_STEPS = { 0, 1, -1, 2, -2, 3, -3, 4, -4 }

--[[
	M9 Summon Legion formation: `count` positions on a ring of `radius` around (cx, cz), evenly
	spaced from startAngle. A position that is outside the arena (edgeMargin), blocked, too close
	to a player or to another position is RELOCATED to the nearest valid candidate (other ring
	radii and nearby angles, nearest to the ideal point first; then a wider spiral search) –
	never blindly clamped onto an edge where positions would overlap. Positions that cannot be
	placed at all are left out (the result may be shorter than count).
]]
function BossMath.formationPositions(
	cx: number,
	cz: number,
	count: number,
	radius: number,
	startAngle: number,
	options: FormationOptions
): { Point }
	local limit = options.half - options.edgeMargin
	local placed: { Point } = {}
	local sepSq = options.minSeparation * options.minSeparation
	local playerSq = options.minPlayerDistance * options.minPlayerDistance

	local function valid(x: number, z: number): boolean
		if math.abs(x) > limit or math.abs(z) > limit then
			return false
		end
		for _, p in options.players do
			if (p.x - x) ^ 2 + (p.z - z) ^ 2 < playerSq then
				return false
			end
		end
		for _, p in placed do
			if (p.x - x) ^ 2 + (p.z - z) ^ 2 < sepSq then
				return false
			end
		end
		local blocked = options.isBlocked
		return not (blocked and blocked(x, z))
	end

	count = math.max(0, math.floor(count))
	local step = if count > 0 then math.pi * 2 / count else 0
	for i = 1, count do
		local angle = startAngle + step * (i - 1)
		local idealX, idealZ = cx + math.cos(angle) * radius, cz + math.sin(angle) * radius
		local candidates: { { x: number, z: number, d: number } } = {}
		for _, factor in RING_FACTORS do
			for _, k in ANGLE_STEPS do
				local a = angle + k * step * 0.3
				local x, z = cx + math.cos(a) * radius * factor, cz + math.sin(a) * radius * factor
				table.insert(candidates, { x = x, z = z, d = (x - idealX) ^ 2 + (z - idealZ) ^ 2 })
			end
		end
		table.sort(candidates, function(a, b)
			return a.d < b.d
		end)
		local chosen: Point? = nil
		for _, c in candidates do
			if valid(c.x, c.z) then
				chosen = { x = c.x, z = c.z }
				break
			end
		end
		if not chosen then
			-- Wider search: spiral outward from the ideal point.
			for r = 2, radius * 3, 2 do
				for j = 0, 15 do
					local a = j / 16 * math.pi * 2
					local x, z = idealX + math.cos(a) * r, idealZ + math.sin(a) * r
					if valid(x, z) then
						chosen = { x = x, z = z }
						break
					end
				end
				if chosen then
					break
				end
			end
		end
		if chosen then
			table.insert(placed, chosen)
		end
	end
	return placed
end

-- Summon vortex timeline (seconds from the vortex appearing).
export type Timeline = { spawnAt: number, eruptionEnd: number, emergedAt: number, finishedAt: number }

function BossMath.summonTimeline(
	vortex: { buildup: number, eruption: number, emergence: number, fade: number }
): Timeline
	local spawnAt = math.max(0, vortex.buildup)
	local eruptionEnd = spawnAt + math.max(0, vortex.eruption)
	local emergedAt = spawnAt + math.max(0, vortex.emergence)
	local finishedAt = math.max(eruptionEnd, emergedAt) + math.max(0, vortex.fade)
	return { spawnAt = spawnAt, eruptionEnd = eruptionEnd, emergedAt = emergedAt, finishedAt = finishedAt }
end

--[[
	Pending summon spawns: returns the entries due at `now` that still belong to the active
	boss (token), and removes due or stale entries from `pending`. Entries of an older token
	(boss died / encounter reset) are dropped without spawning.
]]
function BossMath.takeDueSpawns<T>(
	pending: { { at: number, token: number, entry: T } },
	now: number,
	activeToken: number?
): { T }
	local due: { T } = {}
	local index = 1
	while index <= #pending do
		local item = pending[index]
		if item.token ~= activeToken then
			table.remove(pending, index)
		elseif now >= item.at then
			table.remove(pending, index)
			table.insert(due, item.entry)
		else
			index += 1
		end
	end
	return due
end

-- How many of `requested` summons may spawn: limited by the boss's summon cap and the global
-- enemy capacity (EnemyService MaxEnemies). Never negative.
function BossMath.summonAllowance(
	requested: number,
	activeSummons: number,
	maxSummons: number,
	capacity: number
): number
	return math.max(0, math.min(requested, maxSummons - activeSummons, capacity))
end

return BossMath
