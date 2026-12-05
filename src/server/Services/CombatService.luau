--!strict
--[[
	CombatService – server-authoritative casting pipeline.

	Client sends intent: CastRequest(skillId, aimPoint, castSeq). The server validates, in order:
	  rate limit -> cast sequence -> skill id -> ownership -> aim vector -> alive/character
	  -> aim range -> cast interval -> mana (spent last, only when everything else passed)
	then decides origin and direction itself and spawns the effect (projectile for M3).
	Rejections are reported to the caster (CastRejected) so predicted visuals can be removed;
	rejected casts never spend mana or create projectiles.

	On hit, damage is rolled here (DamageMath) and applied through the TargetRegistry interface.
	Future skill kinds (AoE, melee, minions) plug into executeSkill(); on-hit / on-kill effects
	will hook into onProjectileHit().
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClassesConfig = require(ReplicatedStorage.Shared.Config.Classes)
local CombatConfig = require(ReplicatedStorage.Shared.Config.Combat)
local SkillsConfig = require(ReplicatedStorage.Shared.Config.Skills)
local Net = require(ReplicatedStorage.Shared.Net)
local CastMath = require(ReplicatedStorage.Shared.Util.CastMath)
local DamageMath = require(ReplicatedStorage.Shared.Util.DamageMath)
local RateLimiter = require(ReplicatedStorage.Shared.Util.RateLimiter)
local TargetRegistry = require(script.Parent.Parent.Combat.TargetRegistry)
local CharacterService = require(script.Parent.CharacterService)
local PlayerDataService = require(script.Parent.PlayerDataService)
local ProjectileService = require(script.Parent.ProjectileService)

type CastState = {
	lastSeq: number,
	nextAllowed: { [string]: number },
}

local CombatService = {}

local rng = Random.new()
local limiter = RateLimiter.new(CombatConfig.CastRequestBurst, CombatConfig.CastRequestsPerSecond)
local castStates: { [Player]: CastState } = {}

local castRejectedEvent: RemoteEvent
local damageDealtEvent: RemoteEvent

local function randomNumber(): number
	return rng:NextNumber()
end

local function reject(player: Player, castSeq: number, reason: string)
	castRejectedEvent:FireClient(player, castSeq, reason)
end

local function ownsSkill(player: Player, skillId: string): boolean
	local character = PlayerDataService.GetActiveCharacter(player)
	local class = character and ClassesConfig[character.classId]
	return class ~= nil and table.find(class.skills, skillId) ~= nil
end

local function isFiniteVector(value: Vector3): boolean
	return CastMath.isFiniteNumber(value.X) and CastMath.isFiniteNumber(value.Y) and CastMath.isFiniteNumber(value.Z)
end

local function getRootPart(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function onProjectileHit(
	projectile: ProjectileService.Projectile,
	target: TargetRegistry.Target,
	hitPosition: Vector3
)
	local skill = SkillsConfig[projectile.skillId]
	if not skill then
		return
	end
	local roll = DamageMath.rollHit({
		min = skill.damage.min,
		max = skill.damage.max,
		damageType = skill.damage.damageType,
		critChance = skill.critChance,
		critMultiplier = skill.critMultiplier,
	}, randomNumber)

	target.applyDamage({
		amount = roll.amount,
		isCrit = roll.isCrit,
		damageType = roll.damageType,
		sourcePlayer = projectile.owner,
		skillId = skill.id,
	})
	damageDealtEvent:FireAllClients(target.id, hitPosition, roll.amount, roll.isCrit, roll.damageType)
end

-- Spawns the skill's effect. Returns false if it could not be created (e.g. projectile limit).
local function executeSkill(
	player: Player,
	skill: SkillsConfig.SkillDefinition,
	castSeq: number,
	origin: Vector3,
	direction: Vector3
): boolean
	local spec = skill.projectile
	if spec then
		local id = ProjectileService.Spawn({
			owner = player,
			ownerFaction = TargetRegistry.Factions.Players,
			skillId = skill.id,
			castSeq = castSeq,
			origin = origin,
			direction = direction,
			speed = spec.speed,
			maxDistance = spec.maxDistance,
			radius = spec.radius,
			pierce = spec.pierce,
			onHit = onProjectileHit,
		})
		return id ~= nil
	end
	return false
end

local function onCastRequest(player: Player, skillId: unknown, aimPoint: unknown, castSeq: unknown)
	-- 1. Rate limit and sequence: malformed, replayed or spammed requests are dropped silently.
	if not limiter:allow(player) then
		return
	end
	local state = castStates[player]
	if not state or not CastMath.isValidCastSeq(castSeq, state.lastSeq) then
		return
	end
	local seq = castSeq :: number
	state.lastSeq = seq

	-- 2. Skill identity and ownership.
	if type(skillId) ~= "string" or SkillsConfig[skillId] == nil then
		return reject(player, seq, "InvalidSkill")
	end
	local skill = SkillsConfig[skillId]
	if not ownsSkill(player, skillId) then
		return reject(player, seq, "NotOwned")
	end

	-- 3. Aim vector.
	if typeof(aimPoint) ~= "Vector3" or not isFiniteVector(aimPoint) then
		return reject(player, seq, "InvalidAim")
	end

	-- 4. Character state.
	local root = getRootPart(player)
	if not CharacterService.IsAlive(player) or not root then
		return reject(player, seq, "Dead")
	end

	-- 5. Range and direction (server decides origin).
	local origin = root.Position + Vector3.new(0, CombatConfig.ProjectileHeightOffset, 0)
	local dirX, dirZ, distance = CastMath.horizontalDirection(origin.X, origin.Z, aimPoint.X, aimPoint.Z)
	if
		distance > CombatConfig.MaxAimDistance
		or math.abs(aimPoint.Y - origin.Y) > CombatConfig.MaxAimHeightDifference
	then
		return reject(player, seq, "OutOfRange")
	end
	local direction: Vector3
	if dirX and dirZ and distance >= CombatConfig.MinAimDistance then
		direction = Vector3.new(dirX, 0, dirZ)
	else
		local look = root.CFrame.LookVector
		local flat = Vector3.new(look.X, 0, look.Z)
		direction = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
	end

	-- 6. Cast interval.
	local interval = CastMath.castInterval(skill.castTime)
	local now = os.clock()
	local ready, nextAllowed =
		CastMath.tryConsumeCooldown(state.nextAllowed[skillId] or 0, now, interval, CombatConfig.CastTimingTolerance)
	if not ready then
		return reject(player, seq, "Cooldown")
	end

	-- 7. Mana last, so no other rejection can cost mana. Zero-cost skills (LMB basic attacks)
	-- skip mana entirely: they work at 0 mana and never change it.
	local manaCost = skill.manaCost
	if manaCost > 0 and not CharacterService.SpendMana(player, manaCost) then
		return reject(player, seq, "NoMana")
	end

	if not executeSkill(player, skill, seq, origin, direction) then
		if manaCost > 0 then
			CharacterService.RestoreMana(player, manaCost) -- refund: nothing was created
		end
		return reject(player, seq, "Limit")
	end
	state.nextAllowed[skillId] = nextAllowed
end

function CombatService.Init()
	for id, skill in SkillsConfig do
		local ok, reason = CastMath.validateSkill(skill)
		assert(ok, "Invalid skill config " .. id .. ": " .. tostring(reason))
	end
	castRejectedEvent = Net.event("CastRejected")
	damageDealtEvent = Net.event("DamageDealt")
	Net.event("CastRequest").OnServerEvent:Connect(onCastRequest)
end

function CombatService.Start()
	local function onPlayerAdded(player: Player)
		castStates[player] = { lastSeq = 0, nextAllowed = {} }
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		castStates[player] = nil
		limiter:remove(player)
	end)
end

return CombatService
