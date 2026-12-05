--!strict
--[[
	SkillController – turns held skill input into cast requests (client side).

	- Hotbar bindings come from the class definition (Config/Classes) using the ClassId attribute.
	- Holding a bound button casts repeatedly whenever the skill is ready; releasing stops.
	  LMB (Holy Bolt) and RMB (Flame of Judgment) have independent timers and work together.
	- Skill values are RESOLVED with Util/SkillResolver from the base definition and the
	  modifiers the server publishes (SkillModifiers attribute). Local checks (alive, reuse
	  interval, mana, any enemy in range) only avoid pointless requests – the server decides
	  everything, including which enemies a beam strikes.
	- Projectile skills: predicted visual immediately; character faces the aim while casting.
	  Beam skills: no prediction (the server picks the targets); BeamController draws them.
	- Rejections (CastRejected) undo the optimistic cooldown and show skill-specific feedback.
	- Drives the HUD slots: cooldown sweep, unavailable tint, refusal flash/message, tooltip.
	- M6: the character's derived stats (published by the server as attributes) are turned into
	  modifiers with CharacterStats.skillModifiers and combined exactly like the server does, so
	  tooltips and the character panel show the same resolved damage the server will use.
	  GetResolved()/OnResolvedChanged() share the result with CharacterPanelController.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ClassesConfig = require(ReplicatedStorage.Shared.Config.Classes)
local CombatConfig = require(ReplicatedStorage.Shared.Config.Combat)
local SkillsConfig = require(ReplicatedStorage.Shared.Config.Skills)
local Net = require(ReplicatedStorage.Shared.Net)
local PlayerAttributes = require(ReplicatedStorage.Shared.PlayerAttributes)
local CastMath = require(ReplicatedStorage.Shared.Util.CastMath)
local CharacterStats = require(ReplicatedStorage.Shared.Util.CharacterStats)
local DamageMath = require(ReplicatedStorage.Shared.Util.DamageMath)
local SkillResolver = require(ReplicatedStorage.Shared.Util.SkillResolver)
local AimController = require(script.Parent.AimController)
local EffectsController = require(script.Parent.EffectsController)
local EnemyController = require(script.Parent.EnemyController)
local HUDController = require(script.Parent.HUDController)
local InputController = require(script.Parent.InputController)

local RENDER_STEP_NAME = "ArmageddonSkills"
-- After AimController (Camera + 2) so the aim point is from this frame.
local RENDER_PRIORITY = Enum.RenderPriority.Camera.Value + 3
local PENDING_TIMEOUT = 5

-- Which input action triggers each hotbar slot.
local SLOT_ACTIONS: { [string]: string } = {
	LMB = "PrimarySkill",
	RMB = "SecondarySkill",
}

local REFUSAL_TEXT: { [string]: string } = {
	NoMana = "Not enough mana",
	NoTargets = "No enemies in range",
	Dead = "You are dead",
}

local SkillController = {}

type Pending = { skillId: string, slotKey: string, sentAt: number }

local player = Players.LocalPlayer
local castRequest: RemoteEvent? = nil
local castSeq = 0
local nextReadyAt: { [string]: number } = {}
local lastCastAt = -math.huge
local lastRefusalFlash: { [string]: number } = {}
local pendingBySeq: { [number]: Pending } = {}
local resolvedCache: { [string]: SkillResolver.Resolved } = {}
local lastPendingSweep = 0
local resolvedListeners: { () -> () } = {}

local function getHotbar(): { [string]: string }
	local classId = player:GetAttribute(PlayerAttributes.ClassId)
	local class = if type(classId) == "string" then ClassesConfig[classId] else nil
	return if class then class.hotbar else {}
end

local function getNumberAttribute(name: string): number
	local value = player:GetAttribute(name)
	return if type(value) == "number" then value else 0
end

local function decodeModifiers(): { [string]: any }
	local raw = player:GetAttribute(PlayerAttributes.SkillModifiers)
	if type(raw) ~= "string" then
		return {}
	end
	local ok, decoded = pcall(HttpService.JSONDecode, HttpService, raw)
	return if ok and type(decoded) == "table" then decoded else {}
end

-- Derived stats as published by the server (display only; the server uses its own copy).
local function readPublishedStats(): { [string]: number }
	local stats: { [string]: number } = {}
	for statKey, attributeName in PlayerAttributes.Stats do
		stats[statKey] = getNumberAttribute(attributeName)
	end
	return stats
end

-- Effective (modified) damage range of a resolved skill, before critical strikes.
function SkillController.DamageRange(r: SkillResolver.Resolved): (number, number)
	-- Rounded like DamageMath.rollHit rounds a real hit.
	local low = DamageMath.applyModifiers(r.damageMin, r.increasedDamage, r.moreDamage)
	local high = DamageMath.applyModifiers(r.damageMax, r.increasedDamage, r.moreDamage)
	return math.floor(low + 0.5), math.floor(high + 0.5)
end

local function tooltipFor(skill: SkillsConfig.SkillDefinition, r: SkillResolver.Resolved): string
	local low, high = SkillController.DamageRange(r)
	local lines = {
		string.format("Damage: %d–%d %s", low, high, r.damageType),
		if r.manaCost > 0 then string.format("Mana cost: %d", r.manaCost) else "Mana cost: 0 (basic attack)",
	}
	if r.cooldown > 0 then
		table.insert(lines, string.format("Cooldown: %.1f s", r.cooldown))
	else
		table.insert(lines, string.format("Casts per second: %.1f", 1 / r.castInterval))
	end
	if r.increasedDamage ~= 0 then
		table.insert(
			lines,
			string.format("  (base %d–%d, %+.1f%% increased)", r.damageMin, r.damageMax, r.increasedDamage * 100)
		)
	end
	if skill.beam then
		table.insert(
			lines,
			string.format("Targets: %d random enem%s", r.targetCount, if r.targetCount == 1 then "y" else "ies")
		)
		table.insert(lines, string.format("Targeting range: %d studs", r.range))
		table.insert(
			lines,
			string.format(
				"Splash: %d%% damage, %.1f stud radius",
				math.floor(r.splashFraction * 100 + 0.5),
				r.splashRadius
			)
		)
	elseif skill.projectile then
		table.insert(lines, string.format("Range: %d studs", skill.projectile.maxDistance))
	end
	table.insert(
		lines,
		string.format("Critical strike: %d%% ×%.1f", math.floor(r.critChance * 100 + 0.5), r.critMultiplier)
	)
	return table.concat(lines, "\n")
end

-- Re-resolves every skill (on start and when the server changes our modifiers).
local function refreshResolved()
	local modifiers = decodeModifiers()
	local stats = readPublishedStats()
	table.clear(resolvedCache)
	for id, skill in SkillsConfig do
		local combined = SkillResolver.combine(modifiers[id], CharacterStats.skillModifiers(stats, skill) :: any)
		resolvedCache[id] = SkillResolver.resolve(skill, combined, CombatConfig.MaxResolvedTargets)
	end
	for slotKey, skillId in getHotbar() do
		local skill = SkillsConfig[skillId]
		if skill then
			HUDController.SetSlotTooltip(slotKey, skill.displayName, tooltipFor(skill, resolvedCache[skillId]))
		end
	end
	for _, listener in resolvedListeners do
		task.spawn(listener)
	end
end

-- Resolved parameters (display copy) for one skill, including character stat bonuses.
function SkillController.GetResolved(skillId: string): SkillResolver.Resolved?
	return resolvedCache[skillId]
end

-- Called after skills are re-resolved (modifiers or stats changed).
function SkillController.OnResolvedChanged(listener: () -> ())
	table.insert(resolvedListeners, listener)
end

local function refuse(slotKey: string, skillName: string, reason: string, now: number)
	if now - (lastRefusalFlash[slotKey] or -math.huge) >= CombatConfig.NoManaFlashInterval then
		lastRefusalFlash[slotKey] = now
		HUDController.FlashSlot(slotKey)
		local text = REFUSAL_TEXT[reason]
		if text then
			HUDController.ShowMessage(skillName .. ": " .. text)
		end
	end
end

local function aimDirection(root: BasePart, aim: Vector3?): Vector3
	if aim then
		local dx, dz, distance = CastMath.horizontalDirection(root.Position.X, root.Position.Z, aim.X, aim.Z)
		if dx and dz and distance >= CombatConfig.MinAimDistance then
			return Vector3.new(dx, 0, dz)
		end
	end
	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	return if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
end

-- Client-side precheck for beams: any rendered enemy or training dummy within range.
local function anyTargetNearby(position: Vector3, range: number): boolean
	if EnemyController.AnyWithin(position.X, position.Z, range) then
		return true
	end
	local dummies = workspace:FindFirstChild("CombatTargets")
	if dummies then
		for _, model in dummies:GetChildren() do
			if model:IsA("Model") and model.PrimaryPart then
				local offset = model.PrimaryPart.Position - position
				if Vector3.new(offset.X, 0, offset.Z).Magnitude <= range then
					return true
				end
			end
		end
	end
	return false
end

local function tryCast(slotKey: string, skill: SkillsConfig.SkillDefinition, root: BasePart, mana: number, now: number)
	if now < (nextReadyAt[skill.id] or 0) then
		return
	end
	local resolved = resolvedCache[skill.id]
	if not resolved then
		return
	end
	if resolved.manaCost > 0 and mana < resolved.manaCost then
		refuse(slotKey, skill.displayName, "NoMana", now)
		return
	end
	if skill.beam and not anyTargetNearby(root.Position, resolved.range) then
		refuse(slotKey, skill.displayName, "NoTargets", now)
		nextReadyAt[skill.id] = now + CombatConfig.NoTargetRetryDelay
		return
	end
	local remote = castRequest
	local aim = AimController.GetAimPoint()
	if not remote or not aim then
		return
	end

	castSeq += 1
	-- Optimistic: assume success; a rejection undoes this.
	nextReadyAt[skill.id] = math.max(now, nextReadyAt[skill.id] or 0) + resolved.reuseInterval
	pendingBySeq[castSeq] = { skillId = skill.id, slotKey = slotKey, sentAt = now }
	remote:FireServer(skill.id, aim, castSeq)

	local spec = skill.projectile
	if spec then
		lastCastAt = now
		local origin = root.Position + Vector3.new(0, CombatConfig.ProjectileHeightOffset, 0)
		EffectsController.SpawnPredicted(
			castSeq,
			origin,
			aimDirection(root, aim),
			spec.speed,
			spec.maxDistance,
			spec.radius
		)
	end
end

local function updateFacing(humanoid: Humanoid, root: BasePart, facing: boolean)
	if facing then
		humanoid.AutoRotate = false
		local direction = aimDirection(root, AimController.GetAimPoint())
		root.CFrame = CFrame.lookAt(root.Position, root.Position + direction)
	elseif not humanoid.AutoRotate then
		humanoid.AutoRotate = true
	end
end

local function sweepPending(now: number)
	if now - lastPendingSweep < 1 then
		return
	end
	lastPendingSweep = now
	for seq, pending in pendingBySeq do
		if now - pending.sentAt > PENDING_TIMEOUT then
			pendingBySeq[seq] = nil
		end
	end
end

local function onRenderStep()
	local now = os.clock()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local rootPart = if root and root:IsA("BasePart") then root else nil
	local alive = player:GetAttribute(PlayerAttributes.Alive) == true
		and humanoid ~= nil
		and humanoid.Health > 0
		and rootPart ~= nil
	local mana = getNumberAttribute(PlayerAttributes.Mana)

	local facing = false
	for slotKey, skillId in getHotbar() do
		local skill = SkillsConfig[skillId]
		local resolved = resolvedCache[skillId]
		if skill and resolved then
			local remaining = math.max(0, (nextReadyAt[skillId] or 0) - now)
			HUDController.SetSlotCooldown(slotKey, remaining / resolved.reuseInterval)
			HUDController.SetSlotUnavailable(slotKey, not alive or (resolved.manaCost > 0 and mana < resolved.manaCost))

			local action = SLOT_ACTIONS[slotKey]
			if action and alive and rootPart and InputController.IsActionHeld(action) then
				if skill.projectile then
					facing = true
				end
				tryCast(slotKey, skill, rootPart, mana, now)
			end
		end
	end

	if humanoid and rootPart and alive then
		updateFacing(humanoid, rootPart, facing or now - lastCastAt <= CombatConfig.FacingHoldTime)
	end
	sweepPending(now)
end

local function onCastRejected(seq: number, reason: string)
	local pending = pendingBySeq[seq]
	if not pending then
		return
	end
	pendingBySeq[seq] = nil
	local now = os.clock()
	local skill = SkillsConfig[pending.skillId]
	if reason ~= "Cooldown" then
		-- Nothing was spent and no cooldown started on the server: allow a retry soon.
		nextReadyAt[pending.skillId] = now + CombatConfig.NoTargetRetryDelay
	end
	if skill then
		refuse(pending.slotKey, skill.displayName, reason, now)
	end
end

local function onConfirmed(castSeqConfirmed: number)
	pendingBySeq[castSeqConfirmed] = nil
end

function SkillController.Start()
	refreshResolved()
	player:GetAttributeChangedSignal(PlayerAttributes.SkillModifiers):Connect(refreshResolved)
	player:GetAttributeChangedSignal(PlayerAttributes.ClassId):Connect(refreshResolved)
	for _, attributeName in PlayerAttributes.Stats do
		player:GetAttributeChangedSignal(attributeName):Connect(refreshResolved)
	end
	RunService:BindToRenderStep(RENDER_STEP_NAME, RENDER_PRIORITY, onRenderStep)
	task.spawn(function()
		castRequest = Net.event("CastRequest")
		Net.event("CastRejected").OnClientEvent:Connect(onCastRejected)
		Net.event("ProjectileSpawned").OnClientEvent:Connect(function(_id, ownerUserId, seq)
			if ownerUserId == player.UserId then
				onConfirmed(seq)
			end
		end)
		Net.event("BeamCast").OnClientEvent:Connect(function(casterUserId, _castId, seq)
			if casterUserId == player.UserId then
				onConfirmed(seq)
			end
		end)
	end)
end

return SkillController
