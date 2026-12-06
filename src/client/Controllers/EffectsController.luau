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

	- M9: projectile visuals and damage numbers are POOLED (parts, lights, trails, billboards
	  are reused, never created per shot once the pool is warm). Holy Bolt = white-hot core,
	  golden glow, golden trail, holy sparks and a golden cast/impact flash; the imp fireball
	  keeps the orange-red fire style with embers, so the two never look alike.
	  Projectile lights and trails follow the visual quality preset (cosmetic only). Crits pop
	  (scale-in) in gold with "!". Audio hooks: HolyBoltCast, HolyBoltImpact, ImpFireballCast,
	  EnemyProjectileImpact, CriticalHit (AudioController throttles repeats).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local CombatConfig = require(ReplicatedStorage.Shared.Config.Combat)
local EnemiesConfig = require(ReplicatedStorage.Shared.Config.Enemies)
local SkillsConfig = require(ReplicatedStorage.Shared.Config.Skills)
local Net = require(ReplicatedStorage.Shared.Net)
local EffectsConfig = require(ReplicatedStorage.Shared.Config.Effects)
local AudioController = require(script.Parent.AudioController)
local SettingsController = require(script.Parent.SettingsController)
local VfxController = require(script.Parent.VfxController)

local FOLDER_NAME = "ClientEffects"
local CORE_COLOR = Color3.fromRGB(255, 248, 225)
local GLOW_COLOR = Color3.fromRGB(255, 196, 80)
local CRIT_COLOR = Color3.fromRGB(255, 214, 60)
local FIRE_CORE = Color3.fromRGB(255, 196, 96)
local FIRE_GLOW = Color3.fromRGB(255, 72, 18)
local MAX_DAMAGE_NUMBERS = 60
local MAX_POOLED_VISUALS = 48 -- per style
local PARKED = CFrame.new(0, -500, 0)
local HOLY = EffectsConfig.HolyBolt
local TOMBSTONE_SECONDS = 5

local EffectsController = {}

type Bundle = { core: BasePart, glow: BasePart, light: PointLight, trail: Trail, hostile: boolean }

type Visual = {
	bundle: Bundle,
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
	baseSize: number,
	pop: number, -- crit scale-in strength (0 = none)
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
local damageNumberPool: { DamageNumber } = {}
local bundlePool: { [boolean]: { Bundle } } = { [true] = {}, [false] = {} }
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

local function buildBundle(hostile: boolean): Bundle
	local coreColor = if hostile then FIRE_CORE else CORE_COLOR
	local glowColor = if hostile then FIRE_GLOW else GLOW_COLOR
	local core =
		effectPart(Enum.PartType.Ball, Vector3.one * (if hostile then 1 else 1.8 * HOLY.coreScale), coreColor, 0)
	local glow = effectPart(Enum.PartType.Ball, Vector3.one * (if hostile then 2.2 else 1.8), glowColor, 0.55)

	local light = Instance.new("PointLight")
	light.Color = glowColor
	light.Range = 10
	light.Brightness = 2
	light.Shadows = false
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
	trail.FaceCamera = true
	trail.LightEmission = 1
	trail.Color = if hostile
		then ColorSequence.new(FIRE_CORE, FIRE_GLOW)
		else ColorSequence.new(CORE_COLOR, Color3.fromRGB(255, 214, 120))
	trail.Transparency = NumberSequence.new(0.1, 1)
	trail.WidthScale = NumberSequence.new(1, 0.1)
	trail.Parent = core
	core.CFrame = PARKED
	glow.CFrame = PARKED
	core.Parent = folder
	glow.Parent = folder
	return { core = core, glow = glow, light = light, trail = trail, hostile = hostile }
end

local function acquireBundle(hostile: boolean): Bundle
	local bundle = table.remove(bundlePool[hostile]) or buildBundle(hostile)
	local preset = SettingsController.GetPreset()
	bundle.light.Enabled = preset.projectileLights
	bundle.trail.Lifetime = (if hostile then 0.25 else HOLY.trailLifetime) * preset.trailLength
	bundle.trail.Enabled = false
	bundle.trail:Clear()
	return bundle
end

local function releaseBundle(bundle: Bundle)
	bundle.trail.Enabled = false
	bundle.light.Enabled = false
	bundle.core.CFrame = PARKED
	bundle.glow.CFrame = PARKED
	local pool = bundlePool[bundle.hostile]
	if #pool < MAX_POOLED_VISUALS then
		table.insert(pool, bundle)
	else
		bundle.core:Destroy()
		bundle.glow:Destroy()
	end
end

local function createVisual(
	origin: Vector3,
	direction: Vector3,
	speed: number,
	maxDistance: number,
	radius: number,
	hostile: boolean?
): Visual
	local bundle = acquireBundle(hostile == true)
	local cframe = CFrame.lookAt(origin, origin + direction)
	bundle.core.CFrame = cframe
	bundle.glow.CFrame = cframe
	bundle.trail.Enabled = SettingsController.GetPreset().trails

	local visual: Visual = {
		bundle = bundle,
		core = bundle.core,
		glow = bundle.glow,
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

-- Impact look per style (essential flash + quality-scaled sparks) and its sound.
local function impactEffect(position: Vector3, hostile: boolean)
	if hostile then
		burst(position, FIRE_GLOW, 0.8, 3.6, 0.25)
		VfxController.Emit("Embers", position, 8)
		AudioController.Play("EnemyProjectileImpact", position)
	else
		burst(position, CORE_COLOR, 0.5, HOLY.impactFlashSize * 0.6, 0.12)
		burst(position, GLOW_COLOR, 0.8, HOLY.impactFlashSize, 0.24)
		VfxController.Emit("HolySpark", position)
		VfxController.Flash(position, GLOW_COLOR, 1.6, 10, 0.18)
		AudioController.Play("HolyBoltImpact", position)
	end
end

-- Ends a visual: destroys its parts, optionally plays an impact. Map entries are cleaned
-- by the caller / tombstone sweep.
local function finishVisual(visual: Visual, impactAt: Vector3?)
	if visual.finished then
		return
	end
	visual.finished = true
	if impactAt then
		impactEffect(impactAt, visual.hostile)
	end
	releaseBundle(visual.bundle)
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
	number.gui.Enabled = false
	table.insert(damageNumberPool, number)
end

local function acquireDamageNumber(): DamageNumber
	local pooled = table.remove(damageNumberPool)
	if pooled then
		pooled.gui.Enabled = true
		return pooled
	end
	local anchor = Instance.new("Attachment")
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
	label.TextStrokeTransparency = 0.2
	label.Parent = gui
	return { anchor = anchor, gui = gui, label = label, age = 0, lifetime = 1, baseSize = 24, pop = 0 }
end

local function showDamageNumber(position: Vector3, amount: number, isCrit: boolean, isSplash: boolean)
	-- P2.1: Settings → Interface (display only; damage itself is unaffected).
	if
		SettingsController.Get("DamageNumbers") == false
		or (isSplash and SettingsController.Get("SplashNumbers") == false)
	then
		return
	end
	if #damageNumbers >= MAX_DAMAGE_NUMBERS then
		removeDamageNumber(1)
	end
	local number = acquireDamageNumber()
	number.anchor.WorldPosition = position + Vector3.new((math.random() - 0.5) * 1.5, 1.5, 0)
	number.gui.StudsOffsetWorldSpace = Vector3.zero
	local scale = SettingsController.GetPreset().damageNumberScale
	number.baseSize = (if isCrit then 34 * scale else 24) * (if isSplash then 0.75 else 1)
	number.pop = if isCrit then 0.6 else 0
	number.label.TextSize = number.baseSize
	number.label.TextColor3 = if isCrit then CRIT_COLOR else Color3.new(1, 1, 1)
	number.label.TextStrokeColor3 = if isCrit then Color3.fromRGB(90, 30, 0) else Color3.new(0, 0, 0)
	number.label.TextTransparency = 0
	number.label.TextStrokeTransparency = 0.2
	-- The amount shown is exactly the server's applied damage (rounded for display only).
	local shown = math.floor(amount + 0.5)
	number.label.Text = if isCrit then string.format("%d!", shown) else tostring(shown)
	number.age = 0
	number.lifetime = if isCrit then 1.1 else 0.8
	table.insert(damageNumbers, number)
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
			if number.pop > 0 then
				local popT = math.clamp(number.age / 0.15, 0, 1)
				number.label.TextSize = number.baseSize * (1 + number.pop * (1 - popT))
			end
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
	if enemyProjectile then
		if skillId ~= "GatekeeperNova" then
			AudioController.Play("ImpFireballCast", origin)
		end
	else
		AudioController.Play("HolyBoltCast", origin)
	end
	visual.confirmed = true
	visual.serverId = id
	byServerId[id] = visual
end

local function onProjectileEnded(id: number, position: Vector3, reason: string)
	local visual = byServerId[id]
	if not visual then
		if reason ~= "Expired" then
			impactEffect(position, false)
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
				AudioController.Play("CriticalHit")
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
	local flashAt = origin + direction * 1.5
	burst(flashAt, CORE_COLOR, 0.5, HOLY.castFlashSize, 0.14) -- cast flash
	ring(flashAt, GLOW_COLOR, HOLY.castFlashSize * 1.6, 0.2)
	VfxController.Emit("HolySpark", flashAt, 6)
	AudioController.Play("HolyBoltCast")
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

-- M10 Studio profiler: projectile visuals, damage numbers (active / pooled), pooled bundles and
-- transient effect parts currently in the effects folder.
function EffectsController.GetStats(): { [string]: number }
	return {
		projectileVisuals = #visuals,
		damageNumbers = #damageNumbers,
		damageNumbersPooled = #damageNumberPool,
		bundlesPooled = #bundlePool[true] + #bundlePool[false],
		effectInstances = if folder then #folder:GetChildren() else 0,
	}
end

return EffectsController
