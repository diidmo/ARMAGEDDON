--!strict
--[[
	BossBrain – reusable boss behaviour framework (M8). Pure: no Roblox APIs, unit-tested with Lune.
	Definitions come from Config/Bosses; EnemyService steps the boss in its fixed-rate loop (the
	boss is an enemy record with attackKind "Boss"), so there are no per-boss or per-attack loops.

	States (same codes as EnemyBrain / EnemySnapshot, so replication and rendering are shared):
	  Spawning  rising; untargetable and harmless for spawnTime
	  Idle      no living target
	  Chasing   moves towards the target (stops at stopDistance) and runs the attack SCHEDULER
	  Windup    telegraph; the attack's location/direction was committed when it started
	  Recovery  after the attack executed (damage or projectiles, exactly once)
	  Dead      nothing ever happens again (pending summons are dropped)

	Scheduler (Chasing, when the post-attack gap has passed): valid attacks = attacks of the
	current phase whose cooldown is ready and whose [minRange, maxRange] contains the target's
	distance. The attack used last is excluded after `maxRepeats` uses in a row when another is
	valid. One is picked by weight with ctx.random(). Only one attack runs at a time, so attacks
	never overlap; a dev-forced attack waits until the current one has finished.

	Phases: updatePhase(boss, fraction) is called whenever health changes. Phases only move
	forward and each is entered exactly once; one hit can cross several thresholds (each entered
	in order, each summon queued once, staggered). Summons are queued with a delay and dropped
	if the boss dies first. There is no invulnerability, damage cap or forced pause.
	Phase modifiers: increasedAttackSpeed divides windups, recoveries, cooldowns and the gap;
	increasedMoveSpeed multiplies movement. They apply from the next attack started.
]]

local BossBrain = {}

local STATES = table.freeze({
	Spawning = 1,
	Chasing = 2,
	Windup = 3,
	Attacking = 4,
	Recovery = 5,
	Dead = 6,
	Idle = 7,
})
BossBrain.States = STATES

export type Attack = {
	id: string,
	kind: string,
	windup: number,
	recovery: number,
	cooldown: number,
	weight: number,
	minRange: number,
	maxRange: number,
	offset: number?,
	count: number?,
}

export type Phase = {
	threshold: number,
	attacks: { string },
	summon: string?,
	increasedAttackSpeed: number,
	increasedMoveSpeed: number,
}

export type Definition = {
	moveSpeed: number,
	stopDistance: number,
	attackGap: number,
	maxRepeats: number,
	phases: { Phase },
	attacks: { [string]: Attack },
	summons: { [string]: { delay: number, stagger: number } },
}

export type PendingSummon = { summon: string, timeLeft: number }

export type Boss = {
	id: number,
	def: Definition,
	x: number,
	z: number,
	yaw: number,
	state: number,
	stateElapsed: number,
	spawnTime: number,
	phase: number,
	cooldowns: { [string]: number },
	gap: number, -- seconds until the scheduler may start another attack
	lastAttack: string?,
	repeats: number,
	attack: string?, -- current (or last) attack id
	attackX: number, -- committed centre (Circle) / origin (Cone, Radial)
	attackZ: number,
	dirX: number, -- committed direction (unit)
	dirZ: number,
	windup: number, -- effective durations of the current attack (phase modifiers applied)
	recovery: number,
	novaAngle: number, -- Radial start angle (radians from +X towards +Z)
	castCount: number,
	forced: string?,
	pendingSummons: { PendingSummon },
}

export type Context = {
	-- Nearest living target: (found, x, z).
	findTarget: (Boss) -> (boolean, number, number),
	clamp: (number, number) -> (number, number),
	onAttackStarted: (Boss, Attack) -> (),
	onAttackExecuted: (Boss, Attack) -> (),
	onSummon: (Boss, string) -> (),
	random: () -> number, -- [0, 1)
}

function BossBrain.yawFromDirection(dirX: number, dirZ: number): number
	return math.atan2(-dirX, -dirZ)
end

function BossBrain.new(id: number, def: Definition, x: number, z: number, yaw: number, spawnTime: number): Boss
	return {
		id = id,
		def = def,
		x = x,
		z = z,
		yaw = yaw,
		state = STATES.Spawning,
		stateElapsed = 0,
		spawnTime = spawnTime,
		phase = 1,
		cooldowns = {},
		gap = def.attackGap,
		lastAttack = nil,
		repeats = 0,
		attack = nil,
		attackX = x,
		attackZ = z,
		dirX = 0,
		dirZ = -1,
		windup = 0,
		recovery = 0,
		novaAngle = 0,
		castCount = 0,
		forced = nil,
		pendingSummons = {},
	}
end

local function setState(boss: Boss, state: number)
	boss.state = state
	boss.stateElapsed = 0
end

local function currentPhase(boss: Boss): Phase
	return boss.def.phases[boss.phase] or boss.def.phases[1]
end

-- Divisor for "increased attack speed" of the current phase (0.25 -> ÷ 1.25).
function BossBrain.speedDivisor(boss: Boss): number
	return math.max(0.1, 1 + currentPhase(boss).increasedAttackSpeed)
end

function BossBrain.moveSpeed(boss: Boss): number
	return boss.def.moveSpeed * (1 + currentPhase(boss).increasedMoveSpeed)
end

-- Phase index for a health fraction (thresholds descending; phase 1 has threshold 1).
function BossBrain.phaseForFraction(def: Definition, fraction: number): number
	local phase = 1
	for index, entry in def.phases do
		if fraction <= entry.threshold then
			phase = index
		end
	end
	return phase
end

function BossBrain.isTargetable(boss: Boss): boolean
	return boss.state ~= STATES.Dead and boss.state ~= STATES.Spawning
end

function BossBrain.isBusy(boss: Boss): boolean
	return boss.state == STATES.Windup or boss.state == STATES.Attacking or boss.state == STATES.Recovery
end

function BossBrain.kill(boss: Boss)
	setState(boss, STATES.Dead)
	table.clear(boss.pendingSummons) -- pending phase effects are cancelled
	boss.forced = nil
end

-- Queues a summon (phase transition or dev). Each further queued summon is staggered.
function BossBrain.queueSummon(boss: Boss, summonId: string, extraDelay: number?): boolean
	local group = boss.def.summons[summonId]
	if not group or boss.state == STATES.Dead then
		return false
	end
	local delay = group.delay + group.stagger * #boss.pendingSummons + (extraDelay or 0)
	table.insert(boss.pendingSummons, { summon = summonId, timeLeft = delay })
	return true
end

--[[
	Applies a health change. Returns the phases newly entered (in order; empty if none).
	Each phase is entered once; one call may enter several. Dead bosses never change phase.
]]
function BossBrain.updatePhase(boss: Boss, fraction: number): { number }
	local entered: { number } = {}
	if boss.state == STATES.Dead or fraction ~= fraction then
		return entered
	end
	local phases = boss.def.phases
	for index = boss.phase + 1, #phases do
		local phase = phases[index]
		if fraction > phase.threshold then
			break
		end
		boss.phase = index
		table.insert(entered, index)
		if phase.summon then
			BossBrain.queueSummon(boss, phase.summon)
		end
	end
	return entered
end

-- Attacks the scheduler may start now at `distance` (phase, cooldown, range, repetition).
function BossBrain.validAttacks(boss: Boss, distance: number): { string }
	local def = boss.def
	local list: { string } = {}
	for _, attackId in currentPhase(boss).attacks do
		local attack = def.attacks[attackId]
		if
			attack
			and (boss.cooldowns[attackId] or 0) <= 0
			and distance >= attack.minRange
			and distance <= attack.maxRange
		then
			table.insert(list, attackId)
		end
	end
	if #list > 1 and boss.lastAttack and boss.repeats >= def.maxRepeats then
		local index = table.find(list, boss.lastAttack)
		if index then
			table.remove(list, index)
		end
	end
	return list
end

-- Weighted pick among valid attacks; roll in [0, 1). nil if none is valid.
function BossBrain.chooseAttack(boss: Boss, distance: number, roll: number): string?
	local list = BossBrain.validAttacks(boss, distance)
	if #list == 0 then
		return nil
	end
	local total = 0
	for _, attackId in list do
		total += math.max(0, boss.def.attacks[attackId].weight)
	end
	if total <= 0 then
		return list[1]
	end
	local pick = math.clamp(roll, 0, 0.999999) * total
	for _, attackId in list do
		pick -= math.max(0, boss.def.attacks[attackId].weight)
		if pick < 0 then
			return attackId
		end
	end
	return list[#list]
end

-- Dev: run `attackId` next (after the current attack, if any). Ignores phase/range/cooldown.
function BossBrain.force(boss: Boss, attackId: string): boolean
	if not boss.def.attacks[attackId] or boss.state == STATES.Dead then
		return false
	end
	boss.forced = attackId
	return true
end

local function directionTo(boss: Boss, tx: number, tz: number): (number, number, number)
	local dx, dz = tx - boss.x, tz - boss.z
	local distance = math.sqrt(dx * dx + dz * dz)
	if distance > 1e-4 then
		return dx / distance, dz / distance, distance
	end
	return -math.sin(boss.yaw), -math.cos(boss.yaw), 0
end

local function startAttack(boss: Boss, ctx: Context, attack: Attack, dirX: number, dirZ: number, distance: number)
	local divisor = BossBrain.speedDivisor(boss)
	boss.attack = attack.id
	boss.windup = attack.windup / divisor
	boss.recovery = attack.recovery / divisor
	boss.cooldowns[attack.id] = attack.cooldown / divisor
	if boss.lastAttack == attack.id then
		boss.repeats += 1
	else
		boss.lastAttack, boss.repeats = attack.id, 1
	end
	boss.dirX, boss.dirZ = dirX, dirZ
	boss.yaw = BossBrain.yawFromDirection(dirX, dirZ)
	boss.attackX, boss.attackZ = boss.x, boss.z
	if attack.kind == "Circle" then
		local reach = math.clamp(distance, 0, attack.offset or 0)
		boss.attackX, boss.attackZ = boss.x + dirX * reach, boss.z + dirZ * reach
	elseif attack.kind == "Radial" then
		boss.castCount += 1
		-- Alternate by half a lane each cast so consecutive novas do not repeat the same gaps.
		local half = if boss.castCount % 2 == 0 then math.pi / math.max(1, attack.count or 1) else 0
		boss.novaAngle = math.atan2(dirZ, dirX) + half
	end
	setState(boss, STATES.Windup)
	ctx.onAttackStarted(boss, attack)
end

local function chase(boss: Boss, dt: number, ctx: Context)
	local found, tx, tz = ctx.findTarget(boss)
	if not found then
		if boss.state ~= STATES.Idle then
			setState(boss, STATES.Idle)
		end
		return
	elseif boss.state == STATES.Idle then
		setState(boss, STATES.Chasing)
	end

	local dirX, dirZ, distance = directionTo(boss, tx, tz)
	boss.yaw = BossBrain.yawFromDirection(dirX, dirZ)

	local attackId: string? = nil
	if boss.forced then
		attackId = boss.forced
		boss.forced = nil
	elseif boss.gap <= 0 then
		attackId = BossBrain.chooseAttack(boss, distance, ctx.random())
	end
	local attack = attackId and boss.def.attacks[attackId]
	if attack then
		startAttack(boss, ctx, attack, dirX, dirZ, distance)
		return
	end

	local stop = boss.def.stopDistance
	if distance > stop then
		local step = math.min(BossBrain.moveSpeed(boss) * dt, distance - stop)
		boss.x, boss.z = ctx.clamp(boss.x + dirX * step, boss.z + dirZ * step)
	end
end

function BossBrain.step(boss: Boss, dt: number, ctx: Context)
	if boss.state == STATES.Dead then
		return
	end
	boss.stateElapsed += dt
	for attackId, remaining in boss.cooldowns do
		boss.cooldowns[attackId] = math.max(0, remaining - dt)
	end
	boss.gap = math.max(0, boss.gap - dt)

	-- Pending summons (phase effects), oldest first.
	local pending = boss.pendingSummons
	local index = 1
	while index <= #pending do
		local entry = pending[index]
		entry.timeLeft -= dt
		if entry.timeLeft <= 0 then
			table.remove(pending, index)
			ctx.onSummon(boss, entry.summon)
			if boss.state == STATES.Dead then
				return
			end
		else
			index += 1
		end
	end

	local state = boss.state
	if state == STATES.Spawning then
		if boss.stateElapsed >= boss.spawnTime then
			setState(boss, STATES.Chasing)
		end
	elseif state == STATES.Chasing or state == STATES.Idle then
		chase(boss, dt, ctx)
	elseif state == STATES.Windup then
		if boss.stateElapsed >= boss.windup then
			local attack = boss.def.attacks[boss.attack or ""]
			setState(boss, STATES.Recovery)
			if attack then
				ctx.onAttackExecuted(boss, attack)
			end
		end
	elseif state == STATES.Recovery then
		if boss.stateElapsed >= boss.recovery then
			setState(boss, STATES.Chasing)
			boss.gap = boss.def.attackGap / BossBrain.speedDivisor(boss)
		end
	end
end

return BossBrain
