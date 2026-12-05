--!strict
--[[
	TargetRegistry – the damageable-target interface.

	Anything that can be hit by player attacks registers a Target: training dummies now,
	server-simulated enemies from M4 (as plain data, no Humanoids). Combat code only talks to
	this interface, so projectiles and future AoE/melee/minions are not coupled to any
	specific enemy implementation.

	Positions are the target's centre at mid-height. Collision is a vertical cylinder
	(radius, height).

	Spatial grid (M4): every target is also stored in a uniform X/Z grid so combat code can ask
	"which targets are near this point" (forEachNear) instead of scanning all of them.
	Moving targets must call updatePosition() after they move (EnemyService does, once per tick).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EnemiesConfig = require(ReplicatedStorage.Shared.Config.Enemies)
local SpatialGrid = require(ReplicatedStorage.Shared.Util.SpatialGrid)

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
local grid = SpatialGrid.new(EnemiesConfig.Simulation.GridCellSize)
local maxRadius = 0 -- largest registered target radius (query padding)
local lastId = 0

-- Ids are never reused within a server session (prevents ghost/duplicate targets on clients).
function TargetRegistry.allocateId(): number
	lastId += 1
	return lastId
end

function TargetRegistry.register(target: Target)
	assert(targets[target.id] == nil, "Target id already registered: " .. target.id)
	targets[target.id] = target
	maxRadius = math.max(maxRadius, target.radius)
	local position = target.getPosition()
	grid:update(target.id, position.X, position.Z)
end

function TargetRegistry.unregister(id: number)
	targets[id] = nil
	grid:remove(id)
end

-- Moves a registered target in the spatial grid (call after the target moved).
function TargetRegistry.updatePosition(id: number, x: number, z: number)
	if targets[id] then
		grid:update(id, x, z)
	end
end

--[[
	Calls callback(target) for every registered target whose collision circle may overlap
	the circle (x, z, radius). Callers still do their own exact test. Do not register or
	unregister targets from inside the callback.
]]
function TargetRegistry.forEachNear(x: number, z: number, radius: number, callback: (Target) -> ())
	grid:query(x, z, radius + maxRadius, function(id)
		local target = targets[id]
		if target then
			callback(target)
		end
	end)
end

function TargetRegistry.count(): number
	return grid.count
end

function TargetRegistry.get(id: number): Target?
	return targets[id]
end

-- Read-only view; do not modify the returned table.
function TargetRegistry.getAll(): { [number]: Target }
	return targets
end

return TargetRegistry
