--!strict
--[[
	CombatService – server-authoritative casting pipeline.

	Client sends intent: CastRequest(skillId, aimPoint, castSeq). The server validates, in order:
	  rate limit -> cast sequence -> skill id -> ownership -> (aim vector, projectile skills only)
	  -> alive/character -> resolve parameters -> (aim range) -> reuse interval (cast time and
	  cooldown) -> mana available -> (targets, beam skills) -> spend mana -> execute
	Rejections are reported to the caster (CastRejected) so the client can react; rejected casts
	never spend mana, never start cooldowns and never create effects.

	Skill parameters always come from SkillResolver (base definition + the player's modifiers,
	server-side only): clients never send damage, targets, counts or radii.
	M6: modifiers = SkillModifiers (test/future sources) combined with the character's derived
	stats (CharacterStats.skillModifiers: increased spell damage for Spell skills, attack
	speed/physical damage for Attack skills). resolveFor() is the ONLY place they are combined,
	so a stat bonus is applied exactly once; beam splash derives from the resolved strike.

	Skill kinds:
	  projectile  Holy Bolt: ProjectileService; damage rolled on hit.
	  beam        Flame of Judgment: the SERVER picks distinct random living enemies within range
	              (spatial grid, uniform, no priority, aim point ignored); BeamService resolves
	              impacts. No eligible enemy -> "NoTargets" (no mana, no cooldown).
	Damage numbers are batched through Combat/DamageFeedback.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ClassesConfig = require(ReplicatedStorage.Shared.Config.Classes)
local CombatConfig = require(ReplicatedStorage.Shared.Config.Combat)
local SkillsConfig = require(ReplicatedStorage.Shared.Config.Skills)
local Net = require(ReplicatedStorage.Shared.Net)
local CastMath = require(ReplicatedStorage.Shared.Util.CastMath)
local CharacterStats = require(ReplicatedStorage.Shared.Util.CharacterStats)
local DamageMath = require(ReplicatedStorage.Shared.Util.DamageMath)
local RemoteGuard = require(ReplicatedStorage.Shared.Util.RemoteGuard)
local RateLimiter = require(ReplicatedStorage.Shared.Util.RateLimiter)
local SkillResolver = require(ReplicatedStorage.Shared.Util.SkillResolver)
local TargetSelection = require(ReplicatedStorage.Shared.Util.TargetSelection)
local DamageFeedback = require(script.Parent.Parent.Combat.DamageFeedback)
local SkillModifiers = require(script.Parent.Parent.Combat.SkillModifiers)
local TargetRegistry = require(script.Parent.Parent.Combat.TargetRegistry)
local BeamService = require(script.Parent.BeamService)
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

local function randomNumber(): number
	return rng:NextNumber()
end

local function randomInt(low: number, high: number): number
	return rng:NextInteger(low, high)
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

-- Resolved runtime parameters for one player's skill: base + modifiers + character stats.
local function resolveFor(player: Player?, skill: SkillsConfig.SkillDefinition): SkillResolver.Resolved
	if not player then
		return SkillResolver.resolve(skill, nil, CombatConfig.MaxResolvedTargets)
	end
	local stats = CharacterService.GetStats(player)
	local statModifiers = if stats then CharacterStats.skillModifiers(stats :: any, skill) :: any else nil
	local modifiers = SkillResolver.combine(SkillModifiers.Get(player, skill.id), statModifiers)
	return SkillResolver.resolve(skill, modifiers, CombatConfig.MaxResolvedTargets)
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
	local owner = projectile.owner
	local resolved = resolveFor(owner, skill)
	local roll = DamageMath.rollHit({
		min = resolved.damageMin,
		max = resolved.damageMax,
		damageType = resolved.damageType,
		critChance = resolved.critChance,
		critMultiplier = resolved.critMultiplier,
		increased = resolved.increasedDamage,
		more = resolved.moreDamage,
	}, randomNumber)

	target.applyDamage({
		amount = roll.amount,
		isCrit = roll.isCrit,
		damageType = roll.damageType,
		sourcePlayer = owner,
		skillId = skill.id,
	})
	DamageFeedback.Push(target.id, hitPosition, roll.amount, roll.isCrit, roll.damageType, false)
end

local function spawnProjectile(
	player: Player,
	skill: SkillsConfig.SkillDefinition,
	castSeq: number,
	origin: Vector3,
	direction: Vector3
): boolean
	local spec = skill.projectile
	if not spec then
		return false
	end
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

-- Every living enemy within range of (x, z): spatial-grid query + exact centre-distance check.
-- The result order is whatever the grid yields; selection below is uniform random anyway.
local function findBeamCandidates(x: number, z: number, range: number): { TargetRegistry.Target }
	local candidates: { TargetRegistry.Target } = {}
	TargetRegistry.forEachNear(x, z, range, function(target)
		if target.faction ~= TargetRegistry.Factions.Players and target.isAlive() then
			local center = target.getPosition()
			if TargetSelection.inRadius(x, z, range, center.X, center.Z) then
				table.insert(candidates, target)
			end
		end
	end)
	return candidates
end

local function hasMana(player: Player, cost: number): boolean
	if cost <= 0 then
		return true
	end
	local resources = CharacterService.GetResources(player)
	return resources ~= nil and resources.mana >= cost
end

local handleCast: (Player, CastState, unknown, unknown, number) -> ()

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
	handleCast(player, state, skillId, aimPoint, seq)
end

function handleCast(player: Player, state: CastState, rawSkillId: unknown, aimPoint: unknown, seq: number)
	-- 2. Skill identity and ownership (M10: length checked before any table lookup).
	if not RemoteGuard.isShortString(rawSkillId, CombatConfig.MaxSkillIdLength) then
		return reject(player, seq, "InvalidSkill")
	end
	local skillId = rawSkillId :: string
	local skill = SkillsConfig[skillId]
	if skill == nil then
		return reject(player, seq, "InvalidSkill")
	end
	if not ownsSkill(player, skillId) then
		return reject(player, seq, "NotOwned")
	end

	-- 3. Aim vector (only skills that are aimed use it; beams ignore the aim point entirely).
	local isProjectile = skill.projectile ~= nil
	if isProjectile and (typeof(aimPoint) ~= "Vector3" or not isFiniteVector(aimPoint :: Vector3)) then
		return reject(player, seq, "InvalidAim")
	end

	-- 4. Character state.
	local root = getRootPart(player)
	if not CharacterService.IsAlive(player) or not root then
		return reject(player, seq, "Dead")
	end

	-- 5. Resolved parameters (base skill + server-side modifiers).
	local resolved = resolveFor(player, skill)

	-- 6. Range and direction for aimed skills (server decides origin).
	local origin = root.Position + Vector3.new(0, CombatConfig.ProjectileHeightOffset, 0)
	local direction = Vector3.new(0, 0, -1)
	if isProjectile then
		local aim = aimPoint :: Vector3
		local dirX, dirZ, distance = CastMath.horizontalDirection(origin.X, origin.Z, aim.X, aim.Z)
		if
			distance > CombatConfig.MaxAimDistance
			or math.abs(aim.Y - origin.Y) > CombatConfig.MaxAimHeightDifference
		then
			return reject(player, seq, "OutOfRange")
		end
		if dirX and dirZ and distance >= CombatConfig.MinAimDistance then
			direction = Vector3.new(dirX, 0, dirZ)
		else
			local look = root.CFrame.LookVector
			local flat = Vector3.new(look.X, 0, look.Z)
			direction = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
		end
	end

	-- 7. Reuse interval: max(cast interval, cooldown). Only committed when the cast succeeds.
	local now = os.clock()
	local ready, nextAllowed = CastMath.tryConsumeCooldown(
		state.nextAllowed[skillId] or 0,
		now,
		resolved.reuseInterval,
		CombatConfig.CastTimingTolerance
	)
	if not ready then
		return reject(player, seq, "Cooldown")
	end

	-- 8. Mana must be available (zero-cost skills such as LMB basic attacks skip mana entirely).
	local manaCost = resolved.manaCost
	if not hasMana(player, manaCost) then
		return reject(player, seq, "NoMana")
	end

	-- 9a. Beam: pick distinct random targets BEFORE spending anything.
	if skill.beam then
		local candidates = findBeamCandidates(root.Position.X, root.Position.Z, resolved.range)
		if #candidates == 0 then
			return reject(player, seq, "NoTargets")
		end
		local targets = TargetSelection.pickRandomDistinct(candidates, resolved.targetCount, randomInt)
		if manaCost > 0 and not CharacterService.SpendMana(player, manaCost) then
			return reject(player, seq, "NoMana")
		end
		state.nextAllowed[skillId] = nextAllowed
		BeamService.Cast(player, seq, resolved, targets)
		return
	end

	-- 9b. Projectile.
	if manaCost > 0 and not CharacterService.SpendMana(player, manaCost) then
		return reject(player, seq, "NoMana")
	end
	if not spawnProjectile(player, skill, seq, origin, direction) then
		if manaCost > 0 then
			CharacterService.RestoreMana(player, manaCost) -- refund: nothing was created
		end
		return reject(player, seq, "Limit")
	end
	state.nextAllowed[skillId] = nextAllowed
end

--[[
	M10 Studio benchmarks: casts `skillId` for `player` through the SAME validation as a client
	request (ownership, alive, cooldown, mana, targets) but without touching the client's cast
	sequence (castSeq 0), so the player's own casts keep working. Does nothing outside Studio.
]]
function CombatService.DevCast(player: Player, skillId: string)
	local state = castStates[player]
	if not state or not RunService:IsStudio() then
		return
	end
	handleCast(player, state, skillId, nil, 0)
end

function CombatService.Init()
	for id, skill in SkillsConfig do
		local ok, reason = CastMath.validateSkill(skill)
		assert(ok, "Invalid skill config " .. id .. ": " .. tostring(reason))
	end
	castRejectedEvent = Net.event("CastRejected")
	DamageFeedback.Init()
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
