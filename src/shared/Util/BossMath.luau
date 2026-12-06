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
