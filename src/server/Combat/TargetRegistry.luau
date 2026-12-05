--!strict
--[[
	TargetRegistry – the damageable-target interface.

	Anything that can be hit by player attacks registers a Target: training dummies now,
	server-simulated enemies from M4 (as plain data, no Humanoids). Combat code only talks to
	this interface, so projectiles and future AoE/melee/minions are not coupled to any
	specific enemy implementation.

	Positions are the target's centre at mid-height. Collision is a vertical cylinder
	(radius, height). M4 may add a spatial grid behind the same API for large hordes.
]]

local TargetRegistry = {}

export type DamageInfo = {
	amount: number,
	isCrit: boolean,
	damageType: string,
	sourcePlayer: Player?,
	skillId: string?,
}

export type DamageResult = {
	applied: number, -- health actually removed
	killed: boolean,
}

export type Target = {
	id: number,
	faction: string, -- see TargetRegistry.Factions
	radius: number,
	height: number,
	getPosition: () -> Vector3,
	isAlive: () -> boolean,
	applyDamage: (DamageInfo) -> DamageResult,
}

TargetRegistry.Factions = table.freeze({
	Players = "Players",
	Enemies = "Enemies",
})

local targets: { [number]: Target } = {}
local lastId = 0

-- Ids are never reused within a server session (prevents ghost/duplicate targets on clients).
function TargetRegistry.allocateId(): number
	lastId += 1
	return lastId
end

function TargetRegistry.register(target: Target)
	assert(targets[target.id] == nil, "Target id already registered: " .. target.id)
	targets[target.id] = target
end

function TargetRegistry.unregister(id: number)
	targets[id] = nil
end

function TargetRegistry.get(id: number): Target?
	return targets[id]
end

-- Read-only view; do not modify the returned table.
function TargetRegistry.getAll(): { [number]: Target }
	return targets
end

return TargetRegistry
