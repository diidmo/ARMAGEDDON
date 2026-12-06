--!strict
--[[
	BeamController – cosmetic visuals for Flame of Judgment (never affects gameplay).

	BeamCast    -> a small golden celestial marker under each selected target (follows the
	               enemy as rendered) and divine energy gathering above it.
	BeamImpact  -> a bright white-gold column of light descends from the sky at the server's
	               impact position, a golden shockwave ring grows to EXACTLY the splash radius,
	               a short light flash and a burst of golden sparks.
	BeamCancel  -> markers removed (caster died / encounter reset).
	Everything is client-only, updated in ONE RenderStepped loop.
	M9: marker and strike parts are POOLED (reused, not destroyed); an impact flash at the
	ground; the strike light comes from VfxController's capped light pool at a lower
	brightness (Config/Effects.Beam) so many simultaneous beams stay readable; spark bursts
	are pooled emitters, at most Beam.maxSparkBursts per frame. Audio: FoJBuildup at cast,
	FoJImpact on impact (throttled by AudioController for many beams).
	Markers are a safety-timeout if an impact never arrives. Enemy telegraphs (red) stay
	visible: the beam's ground pieces are thin, gold and short-lived.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Arena)
local EffectsConfig = require(ReplicatedStorage.Shared.Config.Effects)
local Net = require(ReplicatedStorage.Shared.Net)
local AudioController = require(script.Parent.AudioController)
local EnemyController = require(script.Parent.EnemyController)
local VfxController = require(script.Parent.VfxController)

local FOLDER_NAME = "ClientBeams"
local FLOOR_Y = ArenaConfig.FloorY
local GOLD = Color3.fromRGB(255, 206, 92)
local WHITE_GOLD = Color3.fromRGB(255, 246, 214)
local SKY_HEIGHT = 90 -- beam column height above the floor
local DESCEND_TIME = 0.08
local BEAM_TIME = 0.42 -- total column lifetime after impact
local RING_TIME = 0.3
local MARKER_TIMEOUT = 2 -- seconds after expected impact before a marker is removed anyway
local FLAT = CFrame.Angles(0, 0, math.rad(90)) -- cylinder axis X -> vertical disc
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90)) -- cylinder axis X -> Y for columns
local PARKED = CFrame.new(0, -500, 0)
local BEAM = EffectsConfig.Beam
local MAX_POOLED = 40

type Marker = {
	targetId: number,
	position: Vector3,
	expiresAt: number,
	impactAt: number,
	ring: BasePart,
	cross: BasePart,
	orb: BasePart,
}

type Strike = {
	position: Vector3,
	radius: number,
	startedAt: number,
	core: BasePart,
	glow: BasePart,
	shockwave: BasePart,
	flash: BasePart,
}

type MarkerParts = { ring: BasePart, cross: BasePart, orb: BasePart }
type StrikeParts = { core: BasePart, glow: BasePart, shockwave: BasePart, flash: BasePart }

local BeamController = {}

local folder: Folder
local markersByCast: { [number]: { [number]: Marker } } = {}
local strikes: { Strike } = {}
local markerPool: { MarkerParts } = {}
local strikePool: { StrikeParts } = {}
local sparkFrame, sparksThisFrame = 0, 0

local function newPart(shape: Enum.PartType, size: Vector3, color: Color3, transparency: number): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Shape = shape
	part.Size = size
	part.Color = color
	part.Material = Enum.Material.Neon
	part.Transparency = transparency
	part.CFrame = CFrame.new(0, -500, 0) -- positioned by the render loop
	part.Parent = folder
	return part
end

local function acquireMarkerParts(): MarkerParts
	local parts = table.remove(markerPool)
	if parts then
		return parts
	end
	return {
		ring = newPart(Enum.PartType.Cylinder, Vector3.new(0.06, 3.6, 3.6), GOLD, 0.35),
		cross = newPart(Enum.PartType.Block, Vector3.new(4.4, 0.06, 0.35), WHITE_GOLD, 0.2),
		orb = newPart(Enum.PartType.Ball, Vector3.one * 0.5, WHITE_GOLD, 0.2),
	}
end

local function destroyMarker(marker: Marker)
	marker.ring.CFrame = PARKED
	marker.cross.CFrame = PARKED
	marker.orb.CFrame = PARKED
	if #markerPool < MAX_POOLED then
		table.insert(markerPool, { ring = marker.ring, cross = marker.cross, orb = marker.orb })
	else
		marker.ring:Destroy()
		marker.cross:Destroy()
		marker.orb:Destroy()
	end
end

local function acquireStrikeParts(): StrikeParts
	local parts = table.remove(strikePool)
	if parts then
		return parts
	end
	return {
		core = newPart(Enum.PartType.Cylinder, Vector3.new(0.1, 2.4, 2.4), WHITE_GOLD, 0),
		glow = newPart(Enum.PartType.Cylinder, Vector3.new(0.1, 5.5, 5.5), GOLD, 0.55),
		shockwave = newPart(Enum.PartType.Cylinder, Vector3.new(0.08, 1, 1), GOLD, 0.25),
		flash = newPart(Enum.PartType.Ball, Vector3.one, WHITE_GOLD, 0.1),
	}
end

local function releaseStrike(strike: Strike)
	for _, part in { strike.core, strike.glow, strike.shockwave, strike.flash } do
		part.CFrame = PARKED
	end
	if #strikePool < MAX_POOLED then
		table.insert(strikePool, {
			core = strike.core,
			glow = strike.glow,
			shockwave = strike.shockwave,
			flash = strike.flash,
		})
	else
		strike.core:Destroy()
		strike.glow:Destroy()
		strike.shockwave:Destroy()
		strike.flash:Destroy()
	end
end

-- Golden sparks, at most BEAM.maxSparkBursts per frame (many beams at once stay cheap).
local function sparks(position: Vector3)
	local frame = os.clock()
	if frame - sparkFrame > 0.03 then
		sparkFrame, sparksThisFrame = frame, 0
	end
	if sparksThisFrame >= BEAM.maxSparkBursts then
		return
	end
	sparksThisFrame += 1
	VfxController.Emit("HolySpark", position + Vector3.new(0, 1, 0), 14)
	VfxController.Emit("GoldenDust", position + Vector3.new(0, 0.5, 0), 8)
end

local function onBeamCast(
	_casterUserId: number,
	castId: number,
	_castSeq: number,
	_skillId: string,
	_splashRadius: number,
	beams: unknown
)
	if type(beams) ~= "table" then
		return
	end
	local now = os.clock()
	local markers: { [number]: Marker } = {}
	for index, info in beams :: { any } do
		local targetId, position, impactIn = info[1], info[2], info[3]
		if type(targetId) == "number" and typeof(position) == "Vector3" and type(impactIn) == "number" then
			local ground = Vector3.new(position.X, FLOOR_Y, position.Z)
			local parts = acquireMarkerParts()
			markers[index] = {
				targetId = targetId,
				position = ground,
				impactAt = now + impactIn,
				expiresAt = now + impactIn + MARKER_TIMEOUT,
				ring = parts.ring,
				cross = parts.cross,
				orb = parts.orb,
			}
			AudioController.Play("FoJBuildup", ground)
		end
	end
	markersByCast[castId] = markers
end

local function onBeamImpact(castId: number, index: number, position: Vector3, radius: number)
	local markers = markersByCast[castId]
	local marker = markers and markers[index]
	if markers and marker then
		destroyMarker(marker)
		markers[index] = nil
		if next(markers) == nil then
			markersByCast[castId] = nil
		end
	end
	if typeof(position) ~= "Vector3" or type(radius) ~= "number" then
		return
	end
	local ground = Vector3.new(position.X, FLOOR_Y, position.Z)
	local parts = acquireStrikeParts()
	parts.shockwave.CFrame = CFrame.new(ground + Vector3.new(0, 0.16, 0)) * FLAT
	parts.flash.CFrame = CFrame.new(ground + Vector3.new(0, 0.6, 0))
	table.insert(strikes, {
		position = ground,
		radius = radius,
		startedAt = os.clock(),
		core = parts.core,
		glow = parts.glow,
		shockwave = parts.shockwave,
		flash = parts.flash,
	})
	VfxController.Flash(
		ground + Vector3.new(0, 3, 0),
		GOLD,
		BEAM.lightBrightness,
		math.max(16, radius * 2.5),
		RING_TIME
	)
	sparks(ground)
	AudioController.Play("FoJImpact", ground)
end

local function onBeamCancel(castId: number)
	local markers = markersByCast[castId]
	if markers then
		for _, marker in markers do
			destroyMarker(marker)
		end
		markersByCast[castId] = nil
	end
end

local function stepMarkers(now: number)
	for castId, markers in markersByCast do
		for index, marker in markers do
			if now >= marker.expiresAt then
				destroyMarker(marker)
				markers[index] = nil
				continue
			end
			local tracked = EnemyController.GetRenderedPosition(marker.targetId)
			if tracked then
				marker.position = tracked
			end
			local p = marker.position
			marker.ring.CFrame = CFrame.new(p + Vector3.new(0, 0.12, 0)) * FLAT
			marker.cross.CFrame = CFrame.new(p + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, now * 4, 0)
			-- Divine energy gathers above the target until impact.
			local charge = math.clamp(1 - (marker.impactAt - now) / 0.3, 0, 1)
			marker.orb.Size = Vector3.one * (0.5 + charge * 2.5)
			marker.orb.CFrame = CFrame.new(p + Vector3.new(0, 9 + math.sin(now * 20) * 0.2, 0))
		end
		if next(markers) == nil then
			markersByCast[castId] = nil
		end
	end
end

local function stepStrikes(now: number)
	for index = #strikes, 1, -1 do
		local strike = strikes[index]
		local t = now - strike.startedAt
		if t >= BEAM_TIME and t >= RING_TIME then
			releaseStrike(strike)
			strikes[index] = strikes[#strikes]
			strikes[#strikes] = nil
			continue
		end
		-- Column: grows downward from the sky, then thins and fades.
		local descend = math.clamp(t / DESCEND_TIME, 0, 1)
		local length = SKY_HEIGHT * descend
		local fade = math.clamp((t - DESCEND_TIME) / (BEAM_TIME - DESCEND_TIME), 0, 1)
		local width = 1 - fade * 0.7
		local center = strike.position + Vector3.new(0, SKY_HEIGHT - length / 2, 0)
		strike.core.Size = Vector3.new(math.max(length, 0.1), 2.4 * width, 2.4 * width)
		strike.core.CFrame = CFrame.new(center) * UPRIGHT
		strike.core.Transparency = fade
		strike.glow.Size = Vector3.new(math.max(length, 0.1), 5.5 * width, 5.5 * width)
		strike.glow.CFrame = CFrame.new(center) * UPRIGHT
		strike.glow.Transparency = 0.55 + fade * 0.45
		-- Shockwave: expands to exactly the splash radius (readable damage area).
		local ringT = math.clamp(t / RING_TIME, 0, 1)
		local diameter = math.max(0.5, strike.radius * 2 * (1 - (1 - ringT) ^ 3))
		strike.shockwave.Size = Vector3.new(0.08, diameter, diameter)
		strike.shockwave.Transparency = 0.25 + ringT * 0.75
		-- Impact flash: a quick white-gold pop at the ground.
		local flashT = math.clamp(t / 0.16, 0, 1)
		strike.flash.Size = Vector3.one * (BEAM.flashSize * (0.4 + flashT))
		strike.flash.Transparency = 0.1 + flashT * 0.9
	end
end

function BeamController.Start()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = workspace -- client-only

	RunService.RenderStepped:Connect(function()
		local now = os.clock()
		stepMarkers(now)
		stepStrikes(now)
	end)

	task.spawn(function()
		Net.event("BeamCast").OnClientEvent:Connect(onBeamCast)
		Net.event("BeamImpact").OnClientEvent:Connect(onBeamImpact)
		Net.event("BeamCancel").OnClientEvent:Connect(onBeamCancel)
	end)
end

return BeamController
