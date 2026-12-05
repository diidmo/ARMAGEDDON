--!strict
--[[
	EffectsController – client-side cosmetic combat effects (never affects gameplay).

	Projectile visuals
	- Own casts: SpawnPredicted() creates the visual instantly (no round-trip wait), keyed by castSeq.
	  ProjectileSpawned with our castSeq links it to the server id (no duplicate is created);
	  CastRejected removes it immediately; an unconfirmed visual is removed after a timeout.
	- Other players' projectiles are created from ProjectileSpawned.
	- Visuals also collide locally with world geometry/target models so impacts look instant.
	  The server stays authoritative: if the server reports an earlier end (ProjectileEnded),
	  the visual stops there instead.
	- ONE RenderStepped loop updates all visuals and damage numbers. Everything is destroyed
	  when it ends, and all state tables are cleaned up (no persistent effects).

	- M7: enemy projectiles (ids listed in Config/Enemies.Projectiles, e.g. the Infernal Imp
	  fireball) use an orange-red fire style, are never stopped by demon models, and end where
	  the server says (hit on a player, wall, or range).
	Also: cast flash, impact burst, critical-hit burst and floating damage numbers.
	Placeholder visuals only (final VFX in M9).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local CombatConfig = require(ReplicatedStorage.Shared.Config.Combat)
local EnemiesConfig = require(ReplicatedStorage.Shared.Config.Enemies)
local SkillsConfig = require(ReplicatedStorage.Shared.Config.Skills)
local Net = require(ReplicatedStorage.Shared.Net)

local FOLDER_NAME = "ClientEffects"
local CORE_COLOR = Color3.fromRGB(255, 248, 225)
local GLOW_COLOR = Color3.fromRGB(255, 196, 80)
local CRIT_COLOR = Color3.fromRGB(255, 214, 60)
local FIRE_CORE = Color3.fromRGB(255, 196, 96)
local FIRE_GLOW = Color3.fromRGB(255, 72, 18)
local MAX_DAMAGE_NUMBERS = 60
local TOMBSTONE_SECONDS = 5

local EffectsController = {}

type Visual = {
	core: BasePart,
	glow: BasePart,
	origin: Vector3,
	direction: Vector3,
	speed: number,
	maxDistance: number,
	radius: number,
	traveled: number,
	endDistance: number?, -- set from the server's ProjectileEnded
	endReason: string?,
	serverId: number?,
	castSeq: number?,
	confirmed: boolean,
	finished: boolean,
	createdAt: number,
	hostile: boolean, -- enemy projectile (fire style, passes demon models)
}

type DamageNumber = {
	anchor: Attachment,
	gui: BillboardGui,
	label: TextLabel,
	age: number,
	lifetime: number,
}

local player = Players.LocalPlayer
local folder: Folder
local raycastParams = RaycastParams.new()
raycastParams.FilterType = Enum.RaycastFilterType.Exclude
raycastParams.RespectCanCollide = true

local visuals: { Visual } = {}
local byServerId: { [number]: Visual } = {}
local predictedBySeq: { [number]: Visual } = {}
local damageNumbers: { DamageNumber } = {}
local lastSweep = 0
-- Optional cosmetic hit test against client-rendered enemies (set by EnemyController).
type TargetProbe = (Vector3, Vector3, number) -> number?
local targetProbe: TargetProbe? = nil

-- Helpers --------------------------------------------------------------------------------------

local function effectPart(shape: Enum.PartType, size: Vector3, color: Color3, transparency: number): Part
	local part = Instance.new("Part")
	part.Shape = shape
	part.Size = size
	part.Color = color
	part.Material = Enum.Material.Neon
	part.Transparency = transparency
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	return part
end

-- Expanding, fading sphere. Destroys itself when done.
local function burst(position: Vector3, color: Color3, fromSize: number, toSize: number, duration: number)
	local part = effectPart(Enum.PartType.Ball, Vector3.one * fromSize, color, 0.15)
	part.CFrame = CFrame.new(position)
	part.Parent = folder
	local tween = TweenService:Create(
		part,
		TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.one * toSize, Transparency = 1 }
	)
	tween.Completed:Once(function()
		part:Destroy()
	end)
	tween:Play()
end

-- Flat expanding ring on the ground plane (critical hits).
local function ring(position: Vector3, color: Color3, toSize: number, duration: number)
	local part = effectPart(Enum.PartType.Cylinder, Vector3.new(0.15, 1, 1), color, 0.1)
	part.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
	part.Parent = folder
	local tween = TweenService:Create(
		part,
		TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.new(0.15, toSize, toSize), Transparency = 1 }
	)
	tween.Completed:Once(function()
		part:Destroy()
	end)
	tween:Play()
end

local function refreshRaycastFilter()
	local ignore: { Instance } = { folder }
	for _, other in Players:GetPlayers() do
		if other.Character then
			table.insert(ignore, other.Character)
		end
	end
	raycastParams.FilterDescendantsInstances = ignore
end

-- Projectile visuals ---------------------------------------------------------------------------

local function createVisual(
	origin: Vector3,
	direction: Vector3,
	speed: number,
	maxDistance: number,
	radius: number,
	hostile: boolean?
): Visual
	local coreColor = if hostile then FIRE_CORE else CORE_COLOR
	local glowColor = if hostile then FIRE_GLOW else GLOW_COLOR
	local core = effectPart(Enum.PartType.Ball, Vector3.one * (if hostile then 1 else 0.8), coreColor, 0)
	local glow = effectPart(Enum.PartType.Ball, Vector3.one * (if hostile then 2.2 else 1.8), glowColor, 0.55)

	local light = Instance.new("PointLight")
	light.Color = glowColor
	light.Range = 10
	light.Brightness = 2
	light.Parent = core

	local top = Instance.new("Attachment")
	top.Position = Vector3.new(0, 0.35, 0)
	top.Parent = core
	local bottom = Instance.new("Attachment")
	bottom.Position = Vector3.new(0, -0.35, 0)
	bottom.Parent = core
	local trail = Instance.new("Trail")
	trail.Attachment0 = top
	trail.Attachment1 = bottom
	trail.Lifetime = 0.16
	trail.FaceCamera = true
	trail.LightEmission = 1
	trail.Color = ColorSequence.new(coreColor, glowColor)
	if hostile then
		trail.Lifetime = 0.25
	end
	trail.Transparency = NumberSequence.new(0.1, 1)
	trail.WidthScale = NumberSequence.new(1, 0.1)
	trail.Parent = core

	local cframe = CFrame.lookAt(origin, origin + direction)
	core.CFrame = cframe
	glow.CFrame = cframe
	core.Parent = folder
	glow.Parent = folder

	local visual: Visual = {
		core = core,
		glow = glow,
		origin = origin,
		direction = direction,
		speed = speed,
		maxDistance = maxDistance,
		radius = radius,
		traveled = 0,
		endDistance = nil,
		endReason = nil,
		serverId = nil,
		castSeq = nil,
		confirmed = false,
		finished = false,
		createdAt = os.clock(),
		hostile = hostile == true,
	}
	table.insert(visuals, visual)
	return visual
end

-- Ends a visual: destroys its parts, optionally plays an impact. Map entries are cleaned
-- by the caller / tombstone sweep.
local function finishVisual(visual: Visual, impactAt: Vector3?)
	if visual.finished then
		return
	end
	visual.finished = true
	if impactAt then
		burst(impactAt, if visual.hostile then FIRE_GLOW else GLOW_COLOR, 0.6, 3.2, 0.22)
	end
	visual.core:Destroy()
	visual.glow:Destroy()
end

local function forget(visual: Visual)
	if visual.serverId and byServerId[visual.serverId] == visual then
		byServerId[visual.serverId] = nil
	end
	if visual.castSeq and predictedBySeq[visual.castSeq] == visual then
		predictedBySeq[visual.castSeq] = nil
	end
end

local function stepVisuals(dt: number, now: number)
	if #visuals == 0 then
		return
	end
	refreshRaycastFilter()

	for index = #visuals, 1, -1 do
		local visual = visuals[index]
		local done = visual.finished
		if not done then
			local limit = math.min(visual.endDistance or visual.maxDistance, visual.maxDistance)
			local from = visual.origin + visual.direction * visual.traveled
			local nextTraveled = math.min(visual.traveled + visual.speed * dt, limit)
			local to = visual.origin + visual.direction * nextTraveled

			local moving = nextTraveled > visual.traveled
			local hit = if moving then workspace:Raycast(from, to - from, raycastParams) else nil
			local hitPosition = if hit then hit.Position else nil
			-- Enemies are client-rendered without collidable parts: test them separately.
			local probe = if visual.hostile then nil else targetProbe
			if moving and probe then
				local t = probe(from, to, visual.radius)
				if t then
					local enemyHit = from:Lerp(to, t)
					if not hitPosition or (enemyHit - from).Magnitude < (hitPosition - from).Magnitude then
						hitPosition = enemyHit
					end
				end
			end
			if hitPosition then
				-- Local impact for instant feedback; the server result remains authoritative.
				finishVisual(visual, hitPosition)
				done = true
			elseif visual.traveled >= limit - 1e-6 or nextTraveled >= limit - 1e-6 then
				local reason = visual.endReason
				local impact = if reason == "Hit" or reason == "Blocked" then to else nil
				finishVisual(visual, impact)
				done = true
			elseif not visual.confirmed and now - visual.createdAt > CombatConfig.PredictedConfirmTimeout then
				finishVisual(visual, nil)
				done = true
			else
				visual.traveled = nextTraveled
				local cframe = CFrame.lookAt(to, to + visual.direction)
				visual.core.CFrame = cframe
				visual.glow.CFrame = cframe
			end
		end

		if done then
			visuals[index] = visuals[#visuals]
			visuals[#visuals] = nil
			-- Keep mappings while the server still has to answer, so a late ProjectileSpawned
			-- does not create a duplicate projectile and a late ProjectileEnded does not create
			-- a second impact. The tombstone sweep removes anything never answered.
			local awaitingSpawn = not visual.confirmed and visual.castSeq ~= nil
			local awaitingEnd = visual.serverId ~= nil and visual.endReason == nil
			if not awaitingSpawn and not awaitingEnd then
				forget(visual)
			end
		end
	end
end

-- Removes mappings for visuals that finished long ago but never got a server end event.
local function sweepTombstones(now: number)
	if now - lastSweep < 1 then
		return
	end
	lastSweep = now
	for id, visual in byServerId do
		if visual.finished and now - visual.createdAt > TOMBSTONE_SECONDS then
			byServerId[id] = nil
		end
	end
	for seq, visual in predictedBySeq do
		if visual.finished and now - visual.createdAt > TOMBSTONE_SECONDS then
			predictedBySeq[seq] = nil
		end
	end
end

-- Damage numbers -------------------------------------------------------------------------------

local function removeDamageNumber(index: number)
	local number = damageNumbers[index]
	table.remove(damageNumbers, index)
	number.anchor:Destroy()
end

local function showDamageNumber(position: Vector3, amount: number, isCrit: boolean, isSplash: boolean)
	if #damageNumbers >= MAX_DAMAGE_NUMBERS then
		removeDamageNumber(1)
	end
	local anchor = Instance.new("Attachment")
	anchor.WorldPosition = position + Vector3.new((math.random() - 0.5) * 1.5, 1.5, 0)
	anchor.Parent = workspace.Terrain

	local gui = Instance.new("BillboardGui")
	gui.Size = UDim2.fromOffset(140, 48)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = 200
	gui.Parent = anchor

	local label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Size = UDim2.fromScale(1, 1)
	label.Font = Enum.Font.BuilderSansExtraBold
	label.TextSize = (if isCrit then 34 else 24) * (if isSplash then 0.75 else 1)
	label.TextColor3 = if isCrit then CRIT_COLOR else Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.2
	label.Text = if isCrit then string.format("%d!", amount) else tostring(amount)
	label.Parent = gui

	table.insert(damageNumbers, {
		anchor = anchor,
		gui = gui,
		label = label,
		age = 0,
		lifetime = if isCrit then 1.1 else 0.8,
	})
end

local function stepDamageNumbers(dt: number)
	for index = #damageNumbers, 1, -1 do
		local number = damageNumbers[index]
		number.age += dt
		local t = number.age / number.lifetime
		if t >= 1 then
			removeDamageNumber(index)
		else
			number.gui.StudsOffsetWorldSpace = Vector3.new(0, t * 3, 0)
			local fade = math.max(0, (t - 0.6) / 0.4)
			number.label.TextTransparency = fade
			number.label.TextStrokeTransparency = 0.2 + fade * 0.8
		end
	end
end

-- Server events --------------------------------------------------------------------------------

local function onProjectileSpawned(
	id: number,
	ownerUserId: number,
	castSeq: number,
	skillId: string,
	origin: Vector3,
	direction: Vector3,
	speed: number,
	maxDistance: number
)
	if ownerUserId == player.UserId then
		local predicted = predictedBySeq[castSeq]
		if predicted then
			predictedBySeq[castSeq] = nil
			predicted.confirmed = true
			predicted.serverId = id
			byServerId[id] = predicted
			return
		end
	end
	local enemyProjectile = EnemiesConfig.Projectiles[skillId]
	local skill = SkillsConfig[skillId]
	local radius = if enemyProjectile
		then enemyProjectile.radius
		elseif skill and skill.projectile then skill.projectile.radius
		else 0
	local visual = createVisual(origin, direction, speed, maxDistance, radius, enemyProjectile ~= nil)
	visual.confirmed = true
	visual.serverId = id
	byServerId[id] = visual
end

local function onProjectileEnded(id: number, position: Vector3, reason: string)
	local visual = byServerId[id]
	if not visual then
		if reason ~= "Expired" then
			burst(position, GLOW_COLOR, 0.6, 3.2, 0.22)
		end
		return
	end
	byServerId[id] = nil
	visual.endReason = reason
	if not visual.finished then
		-- Stop where the server says (measured along the visual's own path).
		visual.endDistance = math.max(0, (position - visual.origin):Dot(visual.direction))
	end
end

local function onCastRejected(castSeq: number, _reason: string)
	local visual = predictedBySeq[castSeq]
	if visual then
		predictedBySeq[castSeq] = nil
		finishVisual(visual, nil)
	end
end

-- Batched: { { targetId, position, amount, isCrit, damageType, isSplash } } (one event per frame).
local function onDamageDealt(batch: unknown)
	if type(batch) ~= "table" then
		return
	end
	for _, entry in batch :: { any } do
		local position, amount, isCrit, isSplash = entry[2], entry[3], entry[4] == true, entry[6] == true
		if typeof(position) == "Vector3" and type(amount) == "number" then
			showDamageNumber(position, amount, isCrit, isSplash)
			if isCrit and not isSplash then
				burst(position, CRIT_COLOR, 1, 5, 0.3)
				ring(position, CRIT_COLOR, 7, 0.35)
			end
		end
	end
end

-- Public API -----------------------------------------------------------------------------------

-- Instant visual for the local player's own cast (prediction).
function EffectsController.SpawnPredicted(
	castSeq: number,
	origin: Vector3,
	direction: Vector3,
	speed: number,
	maxDistance: number,
	radius: number
)
	burst(origin + direction * 1.5, CORE_COLOR, 0.5, 2.4, 0.14) -- cast flash
	local visual = createVisual(origin, direction, speed, maxDistance, radius)
	visual.castSeq = castSeq
	predictedBySeq[castSeq] = visual
end

-- Registers the cosmetic enemy hit test (EnemyController.ProbeSegment).
function EffectsController.SetTargetProbe(probe: TargetProbe)
	targetProbe = probe
end

function EffectsController.Start()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = workspace -- client-only, never replicated

	RunService.RenderStepped:Connect(function(dt)
		local now = os.clock()
		stepVisuals(dt, now)
		stepDamageNumbers(dt)
		sweepTombstones(now)
	end)

	-- Remote lookups wait for the server; do not block other controllers.
	task.spawn(function()
		Net.event("ProjectileSpawned").OnClientEvent:Connect(onProjectileSpawned)
		Net.event("ProjectileEnded").OnClientEvent:Connect(onProjectileEnded)
		Net.event("CastRejected").OnClientEvent:Connect(onCastRejected)
		Net.event("DamageDealt").OnClientEvent:Connect(onDamageDealt)
	end)
end

return EffectsController
