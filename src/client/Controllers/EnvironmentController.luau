--!strict
--[[
	EnvironmentController – client-side arena animation (M9). Cosmetic only, nothing replicates.

	Finds the parts ArenaService builds (by name, in workspace.InfernalArena) and animates them
	from ONE throttled loop (Config/Effects.Environment.UpdateHz, not every frame):
	  Lava          colour pulse between molten orange and bright yellow-orange
	  lava streams  bright streak parts flowing along each moat side (pooled, BulkMoveTo)
	  bubbles       pooled balls that swell and pop on the lava; occasional small eruptions
	                (VfxController bursts)
	  LavaCrack / WallRune / CircleGlow / Rune   slow glow pulse
	  crystals      shard and pillar crystal colour + their existing light brightness pulse
	  portals       surface shimmer, a rotating two-arm swirl in front of each portal and a
	                rotating floor glyph
	  embers / ash  a few rate-based emitters over the moat and the arena
	The Low / Medium / High preset scales the stream and bubble counts, eruption and particle
	rates (environment, ambientParticles). No physics fluid simulation. No extra lights.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Arena)
local EffectsConfig = require(ReplicatedStorage.Shared.Config.Effects)
local SettingsController = require(script.Parent.SettingsController)
local VfxController = require(script.Parent.VfxController)

local ENV = EffectsConfig.Environment
local FOLDER_NAME = "ArenaAnimation"
local PARKED = CFrame.new(0, -500, 0)
local LAVA_A = Color3.fromRGB(255, 84, 20)
local LAVA_B = Color3.fromRGB(255, 146, 40)
local STREAM = Color3.fromRGB(255, 214, 110)
local BUBBLE = Color3.fromRGB(255, 170, 60)

type Glow = { part: BasePart, base: Color3, phase: number, amount: number, speed: number }
type Moat = { cframe: CFrame, length: number, width: number, y: number }
type Stream = { part: Part, moat: Moat, offset: number, lane: number }
type Bubble = { part: Part, startedAt: number, life: number, size: number }
type Swirl = { pivot: CFrame, arms: { Part }, glyph: BasePart?, glyphBase: CFrame?, surface: BasePart? }

local EnvironmentController = {}

local folder: Folder
local lavaParts: { BasePart } = {}
local glows: { Glow } = {}
local crystalLights: { { light: PointLight, base: number, phase: number } } = {}
local moats: { Moat } = {}
local streams: { Stream } = {}
local bubbles: { Bubble } = {}
local swirls: { Swirl } = {}
local emitters: { { emitter: ParticleEmitter, rate: number } } = {}
local rng = Random.new()
local accumulator = 0
local nextBubble, nextEruption = 0, 0
local ready = false

local function newPart(name: string, size: Vector3, color: Color3, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Shape = shape or Enum.PartType.Block
	p.Size = size
	p.Color = color
	p.CFrame = PARKED
	p.Parent = folder
	return p
end

local function addGlow(part: BasePart, amount: number, speed: number)
	table.insert(
		glows,
		{ part = part, base = part.Color, phase = rng:NextNumber() * math.pi * 2, amount = amount, speed = speed }
	)
end

local function randomMoatPoint(): Vector3?
	local moat = moats[rng:NextInteger(1, math.max(1, #moats))]
	if not moat then
		return nil
	end
	local along = (rng:NextNumber() - 0.5) * (moat.length - 6)
	local across = (rng:NextNumber() - 0.5) * (moat.width - 3)
	return (moat.cframe * CFrame.new(along, 0, across)).Position + Vector3.new(0, moat.y, 0)
end

local function rebuildStreams()
	for _, stream in streams do
		stream.part:Destroy()
	end
	table.clear(streams)
	local preset = SettingsController.GetPreset()
	local perSide = math.floor(ENV.LavaStreams * preset.environment + 0.5)
	for _, moat in moats do
		for i = 1, perSide do
			local part =
				newPart("LavaStream", Vector3.new(rng:NextNumber(4, 9), 0.08, rng:NextNumber(0.35, 0.8)), STREAM)
			part.Transparency = 0.35
			table.insert(streams, {
				part = part,
				moat = moat,
				offset = (i / perSide) * moat.length + rng:NextNumber(0, 4),
				lane = (rng:NextNumber() - 0.5) * (moat.width - 2.5),
			})
		end
	end
end

local function applyPreset()
	local preset = SettingsController.GetPreset()
	rebuildStreams()
	for _, entry in emitters do
		entry.emitter.Enabled = preset.ambientParticles
		entry.emitter.Rate = entry.rate * preset.particles
	end
end

local function ambientEmitter(name: string, size: Vector3, cframe: CFrame, kindName: string, rate: number)
	local kind = EffectsConfig.Particles[kindName]
	local anchor = newPart(name, size, Color3.new(), nil)
	anchor.Transparency = 1
	anchor.CFrame = cframe
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = kind.texture
	emitter.Color = ColorSequence.new(VfxController.Color(kind.colors[1]), VfxController.Color(kind.colors[2]))
	emitter.Size = NumberSequence.new(kind.size[1], kind.size[2])
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.2, 0.3),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Lifetime = NumberRange.new(kind.lifetime[1] * 2.5, kind.lifetime[2] * 3)
	emitter.Speed = NumberRange.new(kind.speed[1] * 0.4, kind.speed[2] * 0.4)
	emitter.SpreadAngle = Vector2.new(kind.spread, kind.spread)
	emitter.Acceleration = Vector3.new(0, -kind.gravity * 0.4, 0)
	emitter.LightEmission = kind.lightEmission
	emitter.Drag = kind.drag
	emitter.Rate = rate
	emitter.Shape = Enum.ParticleEmitterShape.Box
	emitter.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
	emitter.Parent = anchor
	table.insert(emitters, { emitter = emitter, rate = rate })
end

local function collect(arena: Instance)
	local y = ArenaConfig.FloorY
	for _, descendant in arena:GetDescendants() do
		if not descendant:IsA("BasePart") then
			continue
		end
		local name = descendant.Name
		if name == "Lava" then
			table.insert(lavaParts, descendant)
			local size = descendant.Size
			local alongX = size.X > size.Z
			table.insert(moats, {
				cframe = if alongX
					then CFrame.new(descendant.Position.X, 0, descendant.Position.Z)
					else CFrame.new(descendant.Position.X, 0, descendant.Position.Z) * CFrame.Angles(
						0,
						math.rad(90),
						0
					),
				length = math.max(size.X, size.Z),
				width = math.min(size.X, size.Z),
				y = descendant.Position.Y + size.Y / 2 + 0.05,
			})
		elseif name == "LavaCrack" or name == "WallRune" or name == "Rune" or name == "CircleGlow" then
			addGlow(descendant, 0.35, ENV.CrackPulseSpeed)
		elseif name == "Shard" or name == "PillarCrystal" then
			addGlow(descendant, 0.25, ENV.CrystalPulseSpeed)
			local light = descendant:FindFirstChildOfClass("PointLight")
			if light then
				table.insert(crystalLights, { light = light, base = light.Brightness, phase = rng:NextNumber() * 6 })
			end
		end
	end
	for _, model in arena:GetChildren() do
		if model:IsA("Model") and string.match(model.Name, "^Portal%d") then
			local surface = model:FindFirstChild("PortalSurface") :: BasePart?
			local glyph = model:FindFirstChild("PortalGlyph") :: BasePart?
			if surface then
				local arms = {}
				for i = 1, 2 do
					local arm = newPart("PortalSwirl", Vector3.new(0.6, 9.5, 0.12), Color3.fromRGB(255, 200, 120))
					arm.Transparency = 0.45
					arms[i] = arm
				end
				table.insert(swirls, {
					pivot = surface.CFrame * CFrame.new(0, 0, -0.35),
					arms = arms,
					glyph = glyph,
					glyphBase = if glyph then glyph.CFrame else nil,
					surface = surface,
				})
			end
		end
	end
	-- Ambient embers above each moat side and slow ash over the arena.
	for _, moat in moats do
		ambientEmitter(
			"MoatEmbers",
			Vector3.new(moat.length, 0.5, moat.width),
			moat.cframe + Vector3.new(0, moat.y + 0.5, 0),
			"Embers",
			ENV.EmberRate
		)
	end
	local size = ArenaConfig.Size
	ambientEmitter("Ash", Vector3.new(size, 1, size), CFrame.new(0, y + 28, 0), "Ash", ENV.AshRate)
end

local function step(dt: number)
	local now = os.clock()
	local preset = SettingsController.GetPreset()
	-- Lava pulse (two slow waves so it never looks mechanical).
	local wave = 0.5 + 0.25 * math.sin(now * ENV.LavaPulseSpeed) + 0.25 * math.sin(now * ENV.LavaPulseSpeed * 2.3 + 1)
	local lavaColor = LAVA_A:Lerp(LAVA_B, wave)
	for _, lava in lavaParts do
		lava.Color = lavaColor
	end
	for _, glow in glows do
		local t = 0.5 + 0.5 * math.sin(now * glow.speed + glow.phase)
		glow.part.Color = glow.base:Lerp(Color3.new(1, 1, 1), glow.amount * t * 0.5)
	end
	for _, entry in crystalLights do
		entry.light.Brightness = entry.base * (0.75 + 0.35 * math.sin(now * ENV.CrystalPulseSpeed + entry.phase))
	end
	-- Flowing streams.
	if #streams > 0 then
		local parts, cframes = table.create(#streams), table.create(#streams)
		for index, stream in streams do
			local moat = stream.moat
			stream.offset = (stream.offset + ENV.LavaStreamSpeed * dt) % moat.length
			local along = stream.offset - moat.length / 2
			parts[index] = stream.part
			cframes[index] = moat.cframe * CFrame.new(along, moat.y, stream.lane)
		end
		workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
	-- Bubbles: swell, then pop.
	for index = #bubbles, 1, -1 do
		local bubble = bubbles[index]
		local t = (now - bubble.startedAt) / bubble.life
		if t >= 1 then
			bubble.part.CFrame = PARKED
			bubble.life = 0
		elseif bubble.life > 0 then
			local s = bubble.size * (0.3 + 0.7 * t)
			bubble.part.Size = Vector3.one * s
			bubble.part.Transparency = 0.2 + 0.7 * t * t
		end
	end
	if preset.environment > 0 and now >= nextBubble then
		nextBubble = now + ENV.BubbleInterval / preset.environment
		for _, bubble in bubbles do
			if bubble.life == 0 then
				local point = randomMoatPoint()
				if point then
					bubble.size = rng:NextNumber(0.8, 1.8)
					bubble.life = rng:NextNumber(0.5, 0.9)
					bubble.startedAt = now
					bubble.part.CFrame = CFrame.new(point)
				end
				break
			end
		end
	end
	if preset.environment > 0 and now >= nextEruption then
		nextEruption = now + ENV.SmallEruptionInterval / preset.environment * rng:NextNumber(0.7, 1.3)
		local point = randomMoatPoint()
		if point then
			VfxController.Emit("Eruption", point, 5)
			VfxController.Emit("Embers", point, 6)
		end
	end
	-- Portals: rotating swirl arms, shimmering surface, slowly turning floor glyph.
	for index, swirl in swirls do
		local angle = now * ENV.PortalSwirlSpeed * (if index % 2 == 0 then 1 else -1)
		for armIndex, arm in swirl.arms do
			arm.CFrame = swirl.pivot * CFrame.Angles(0, 0, angle + armIndex * math.pi / 2)
		end
		local surface = swirl.surface
		if surface then
			surface.Transparency = 0.2 + 0.12 * math.sin(now * 2.2 + index)
		end
		local glyph, base = swirl.glyph, swirl.glyphBase
		if glyph and base then
			glyph.CFrame = CFrame.new(base.Position)
				* CFrame.Angles(0, angle * 0.4, 0)
				* CFrame.Angles(0, 0, math.rad(90))
		end
	end
end

function EnvironmentController.Start()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = workspace
	task.spawn(function()
		local arena = workspace:WaitForChild("InfernalArena", 30)
		if not arena then
			warn("[EnvironmentController] InfernalArena not found; arena animation disabled")
			return
		end
		task.wait(1) -- let the arena's parts replicate
		collect(arena)
		for _ = 1, ENV.Bubbles do
			local part = newPart("LavaBubble", Vector3.one, BUBBLE, Enum.PartType.Ball)
			table.insert(bubbles, { part = part, startedAt = 0, life = 0, size = 1 })
		end
		applyPreset()
		ready = true
	end)
	SettingsController.OnChanged(function(kind)
		if kind == "Quality" and ready then
			applyPreset()
		end
	end)
	local interval = 1 / ENV.UpdateHz
	RunService.Heartbeat:Connect(function(dt)
		if not ready then
			return
		end
		accumulator += dt
		if accumulator < interval then
			return
		end
		local elapsed = math.min(accumulator, 0.25)
		accumulator = 0
		step(elapsed)
	end)
end

return EnvironmentController
