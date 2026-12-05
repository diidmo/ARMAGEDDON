--!strict
--[[
	BeamService – pending auto-targeted beam strikes (Flame of Judgment, M5).

	CombatService validates the cast, picks targets and calls Cast(). Each beam tracks its
	target until impact (impactDelay + index × BeamStagger). If the target dies first, the beam
	strikes its last valid position (no reroll, unless the skill sets retargetOnDeath).

	At impact (server, ONE Heartbeat loop for all pending casts):
	  - one damage roll per beam (base roll, increased/more, crit);
	  - the primary target takes 100% if still alive;
	  - other living enemies whose centre is within the splash radius take splashFraction of
	    that beam's final damage, inheriting damage type and crit; never the beam's own
	    primary target; each enemy at most once per beam; capped per beam;
	  - Combat.SplashOverlapBetweenBeams = false makes every enemy take damage from at most
	    one beam of the same cast.
	Splash never triggers further splash (no recursion / proc chains).

	Pending strikes are cancelled when the caster dies or leaves, and by CancelAll() (encounter
	reset / restart). Clients get BeamCast / BeamImpact / BeamCancel for cosmetic rendering.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CombatConfig = require(ReplicatedStorage.Shared.Config.Combat)
local Net = require(ReplicatedStorage.Shared.Net)
local DamageMath = require(ReplicatedStorage.Shared.Util.DamageMath)
local SkillResolver = require(ReplicatedStorage.Shared.Util.SkillResolver)
local TargetSelection = require(ReplicatedStorage.Shared.Util.TargetSelection)
local DamageFeedback = require(script.Parent.Parent.Combat.DamageFeedback)
local TargetRegistry = require(script.Parent.Parent.Combat.TargetRegistry)
local CharacterService = require(script.Parent.CharacterService)

type Beam = {
	target: TargetRegistry.Target,
	lastPosition: Vector3,
	impactAt: number,
	struck: boolean,
}

type PendingCast = {
	id: number,
	caster: Player,
	resolved: SkillResolver.Resolved,
	beams: { Beam },
	damagedByCast: { [number]: boolean }, -- used when SplashOverlapBetweenBeams is false
}

local BeamService = {}

local rng = Random.new()
local pending: { PendingCast } = {}
local lastCastId = 0

local castEvent: RemoteEvent
local impactEvent: RemoteEvent
local cancelEvent: RemoteEvent

local function randomNumber(): number
	return rng:NextNumber()
end

local function applyHit(
	target: TargetRegistry.Target,
	position: Vector3,
	amount: number,
	roll: any,
	cast: PendingCast,
	isSplash: boolean
)
	target.applyDamage({
		amount = amount,
		isCrit = roll.isCrit,
		damageType = roll.damageType,
		sourcePlayer = cast.caster,
		skillId = cast.resolved.skillId,
	})
	DamageFeedback.Push(target.id, position, amount, roll.isCrit, roll.damageType, isSplash)
end

local function strike(cast: PendingCast, index: number, beam: Beam)
	beam.struck = true
	local resolved = cast.resolved
	local position = beam.lastPosition
	local hitThisBeam: { [number]: boolean } = {}
	local overlap = CombatConfig.SplashOverlapBetweenBeams

	local roll = DamageMath.rollHit({
		min = resolved.damageMin,
		max = resolved.damageMax,
		damageType = resolved.damageType,
		critChance = resolved.critChance,
		critMultiplier = resolved.critMultiplier,
		increased = resolved.increasedDamage,
		more = resolved.moreDamage,
	}, randomNumber)

	-- Primary target: full damage if it is still alive.
	local primary = beam.target
	hitThisBeam[primary.id] = true
	if primary.isAlive() and (overlap or not cast.damagedByCast[primary.id]) then
		cast.damagedByCast[primary.id] = true
		applyHit(primary, primary.getPosition(), roll.amount, roll, cast, false)
	end

	-- Splash: collect first (applying damage may unregister targets), then apply.
	local splashAmount = SkillResolver.splashDamage(roll.amount, resolved.splashFraction)
	if splashAmount > 0 and resolved.splashRadius > 0 then
		local victims: { TargetRegistry.Target } = {}
		TargetRegistry.forEachNear(position.X, position.Z, resolved.splashRadius, function(target)
			if
				#victims < CombatConfig.MaxSplashTargetsPerBeam
				and target.faction ~= TargetRegistry.Factions.Players
				and not hitThisBeam[target.id]
				and (overlap or not cast.damagedByCast[target.id])
				and target.isAlive()
			then
				local center = target.getPosition()
				if TargetSelection.inRadius(position.X, position.Z, resolved.splashRadius, center.X, center.Z) then
					hitThisBeam[target.id] = true
					table.insert(victims, target)
				end
			end
		end)
		for _, target in victims do
			cast.damagedByCast[target.id] = true
			if target.isAlive() then
				applyHit(target, target.getPosition(), splashAmount, roll, cast, true)
			end
		end
	end

	impactEvent:FireAllClients(cast.id, index, position, resolved.splashRadius)
end

local function cancelAt(index: number)
	local cast = pending[index]
	pending[index] = pending[#pending]
	pending[#pending] = nil
	cancelEvent:FireAllClients(cast.id)
end

local function onHeartbeat()
	if #pending == 0 then
		return
	end
	local now = os.clock()
	for castIndex = #pending, 1, -1 do
		local cast = pending[castIndex]
		if cast.caster.Parent == nil or not CharacterService.IsAlive(cast.caster) then
			cancelAt(castIndex)
			continue
		end
		local remaining = 0
		for index, beam in cast.beams do
			if not beam.struck then
				if beam.target.isAlive() then
					beam.lastPosition = beam.target.getPosition()
				end
				if now >= beam.impactAt then
					strike(cast, index, beam)
				else
					remaining += 1
				end
			end
		end
		if remaining == 0 then
			pending[castIndex] = pending[#pending]
			pending[#pending] = nil
		end
	end
end

function BeamService.Init()
	castEvent = Net.event("BeamCast")
	impactEvent = Net.event("BeamImpact")
	cancelEvent = Net.event("BeamCancel")
end

function BeamService.Start()
	RunService.Heartbeat:Connect(onHeartbeat)
	Players.PlayerRemoving:Connect(function(player)
		for index = #pending, 1, -1 do
			if pending[index].caster == player then
				cancelAt(index)
			end
		end
	end)
end

-- Schedules the beams of one accepted cast. targets: distinct, already validated.
function BeamService.Cast(
	caster: Player,
	castSeq: number,
	resolved: SkillResolver.Resolved,
	targets: { TargetRegistry.Target }
)
	lastCastId += 1
	local now = os.clock()
	local cast: PendingCast = {
		id = lastCastId,
		caster = caster,
		resolved = resolved,
		beams = {},
		damagedByCast = {},
	}
	local beamInfo = {}
	for index, target in targets do
		local impactIn = resolved.impactDelay + (index - 1) * CombatConfig.BeamStagger
		local position = target.getPosition()
		table.insert(
			cast.beams,
			{ target = target, lastPosition = position, impactAt = now + impactIn, struck = false }
		)
		table.insert(beamInfo, { target.id, position, impactIn })
	end
	table.insert(pending, cast)
	castEvent:FireAllClients(caster.UserId, cast.id, castSeq, resolved.skillId, resolved.splashRadius, beamInfo)
end

-- Cancels every pending strike (encounter reset / restart). Nothing pending deals damage later.
function BeamService.CancelAll()
	for index = #pending, 1, -1 do
		cancelAt(index)
	end
end

function BeamService.GetPendingCount(): number
	return #pending
end

return BeamService
