--!strict
--[[
	EnemyBrain – pure enemy behaviour state machine (no Roblox APIs; unit-tested with Lune).

	States (codes in Shared/Util/EnemySnapshot.States):
	  Spawning  rising from the ground; harmless and untargetable for def.spawnTime
	  Idle      no living target; stands still
	  Chasing   moves straight towards the nearest living target, with separation
	  Windup    attack telegraph; the attack area is LOCKED at windup start
	  Attacking strike; damage is applied once, at the end, to targets INSIDE the locked area
	  Recovery  short pause, then back to Chasing (or Idle)
	  Dead      does nothing (removed by EnemyService)

	EnemyService owns positions/collections and passes a Context with callbacks, so this module
	only decides behaviour. Movement is straight-line chasing (open arena; no pathfinding).
]]

local EnemyBrain = {}

local STATES = {
	Spawning = 1,
	Chasing = 2,
	Windup = 3,
	Attacking = 4,
	Recovery = 5,
	Dead = 6,
	Idle = 7,
}
EnemyBrain.States = table.freeze(STATES)

export type Definition = {
	moveSpeed: number,
	attackInterval: number,
	attackWindup: number,
	attackImpactTime: number,
	attackRecovery: number,
	attackRange: number,
	attackOffset: number,
	attackRadius: number,
	radius: number,
	spawnTime: number,
	separationRadius: number,
	separationStrength: number,
}

export type Enemy = {
	id: number,
	def: Definition,
	x: number,
	z: number,
	yaw: number,
	state: number,
	stateElapsed: number, -- seconds in the current state
	attackCooldown: number, -- seconds until another attack may start
	attackX: number, -- locked attack area centre (valid from Windup to impact)
	attackZ: number,
}

export type Context = {
	-- Nearest living target: returns (found, x, z).
	findTarget: (Enemy) -> (boolean, number, number),
	-- Calls callback(x, z) for other living enemies within radius (excluding this one).
	forEachNeighbor: (Enemy, number, (number, number) -> ()) -> (),
	-- Keeps a position inside the walkable area.
	clamp: (number, number) -> (number, number),
	onAttackStarted: (Enemy) -> (),
	-- Damage step: called once per attack with the locked area (centre x, z, radius).
	onAttackImpact: (Enemy, number, number, number) -> (),
}

-- Yaw so that CFrame.Angles(0, yaw, 0).LookVector points along (dirX, 0, dirZ).
function EnemyBrain.yawFromDirection(dirX: number, dirZ: number): number
	return math.atan2(-dirX, -dirZ)
end

-- True if a target body (centre px, pz, radius r) overlaps the attack circle.
function EnemyBrain.isInsideAttack(
	attackX: number,
	attackZ: number,
	attackRadius: number,
	px: number,
	pz: number,
	bodyRadius: number
): boolean
	local dx, dz = px - attackX, pz - attackZ
	local reach = attackRadius + bodyRadius
	return dx * dx + dz * dz <= reach * reach
end

function EnemyBrain.new(id: number, def: Definition, x: number, z: number, yaw: number): Enemy
	return {
		id = id,
		def = def,
		x = x,
		z = z,
		yaw = yaw,
		state = STATES.Spawning,
		stateElapsed = 0,
		attackCooldown = 0,
		attackX = x,
		attackZ = z,
	}
end

local function setState(enemy: Enemy, state: number)
	enemy.state = state
	enemy.stateElapsed = 0
end

function EnemyBrain.kill(enemy: Enemy)
	setState(enemy, STATES.Dead)
end

-- Separation push (studs/second) away from nearby enemies so hordes do not stack.
local function separation(enemy: Enemy, ctx: Context): (number, number)
	local def = enemy.def
	local range = def.separationRadius
	local pushX, pushZ = 0, 0
	ctx.forEachNeighbor(enemy, range, function(ox, oz)
		local dx, dz = enemy.x - ox, enemy.z - oz
		local distance = math.sqrt(dx * dx + dz * dz)
		local strength = (range - distance) / range
		if strength > 0 then
			if distance < 1e-4 then
				-- Exactly on top of each other: push in a direction derived from the id.
				local angle = enemy.id * 2.399963
				dx, dz, distance = math.cos(angle), math.sin(angle), 1
			end
			pushX += dx / distance * strength
			pushZ += dz / distance * strength
		end
	end)
	local speed = def.moveSpeed * def.separationStrength
	local magnitude = math.sqrt(pushX * pushX + pushZ * pushZ)
	if magnitude > 1 then
		pushX, pushZ = pushX / magnitude, pushZ / magnitude
	end
	return pushX * speed, pushZ * speed
end

local function startAttack(enemy: Enemy, ctx: Context, dirX: number, dirZ: number)
	local def = enemy.def
	enemy.yaw = EnemyBrain.yawFromDirection(dirX, dirZ)
	enemy.attackX = enemy.x + dirX * def.attackOffset
	enemy.attackZ = enemy.z + dirZ * def.attackOffset
	enemy.attackCooldown = def.attackInterval
	setState(enemy, STATES.Windup)
	ctx.onAttackStarted(enemy)
end

local function chase(enemy: Enemy, dt: number, ctx: Context)
	local def = enemy.def
	local found, tx, tz = ctx.findTarget(enemy)
	if not found then
		if enemy.state ~= STATES.Idle then
			setState(enemy, STATES.Idle)
		end
	elseif enemy.state == STATES.Idle then
		setState(enemy, STATES.Chasing)
	end

	local moveX, moveZ = 0, 0
	if found then
		local dx, dz = tx - enemy.x, tz - enemy.z
		local distance = math.sqrt(dx * dx + dz * dz)
		local dirX, dirZ = 0, -1
		if distance > 1e-4 then
			dirX, dirZ = dx / distance, dz / distance
		end
		if distance <= def.attackRange and enemy.attackCooldown <= 0 then
			startAttack(enemy, ctx, dirX, dirZ)
			return
		end
		enemy.yaw = EnemyBrain.yawFromDirection(dirX, dirZ)
		-- Close the gap but stop slightly inside attack range instead of pushing into the target.
		local stopDistance = def.attackRange * 0.75
		if distance > stopDistance then
			local speed = math.min(def.moveSpeed, (distance - stopDistance) / math.max(dt, 1e-4))
			moveX, moveZ = dirX * speed, dirZ * speed
		end
	end

	local sepX, sepZ = separation(enemy, ctx)
	enemy.x, enemy.z = ctx.clamp(enemy.x + (moveX + sepX) * dt, enemy.z + (moveZ + sepZ) * dt)
end

-- Advances one enemy by dt seconds.
function EnemyBrain.step(enemy: Enemy, dt: number, ctx: Context)
	local def = enemy.def
	local state = enemy.state
	if state == STATES.Dead then
		return
	end
	enemy.stateElapsed += dt
	enemy.attackCooldown = math.max(0, enemy.attackCooldown - dt)

	if state == STATES.Spawning then
		if enemy.stateElapsed >= def.spawnTime then
			setState(enemy, STATES.Chasing)
		end
	elseif state == STATES.Chasing or state == STATES.Idle then
		chase(enemy, dt, ctx)
	elseif state == STATES.Windup then
		if enemy.stateElapsed >= def.attackWindup then
			setState(enemy, STATES.Attacking)
		end
	elseif state == STATES.Attacking then
		if enemy.stateElapsed >= def.attackImpactTime then
			ctx.onAttackImpact(enemy, enemy.attackX, enemy.attackZ, def.attackRadius)
			setState(enemy, STATES.Recovery)
		end
	elseif state == STATES.Recovery then
		if enemy.stateElapsed >= def.attackRecovery then
			setState(enemy, STATES.Chasing)
		end
	end
end

-- Spawning enemies cannot be hit yet; dead ones never.
function EnemyBrain.isTargetable(enemy: Enemy): boolean
	return enemy.state ~= STATES.Dead and enemy.state ~= STATES.Spawning
end

return EnemyBrain
