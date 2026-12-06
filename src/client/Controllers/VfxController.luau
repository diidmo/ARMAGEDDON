--!strict
--[[
	VfxController – shared, pooled cosmetic effects (M9).

	- Emit(kind, position, count?, essential?): particle bursts from Config/Effects.Particles.
	  Each kind owns at most Config/Effects.EmittersPerKind emitters (created on first use and
	  reused round-robin; never reconfigured, never destroyed). Emitted particles live in world
	  space, so moving an emitter for the next burst does not move earlier particles. Counts are
	  scaled by the visual quality preset (Util/VisualQuality.scaledCount); `essential` bursts
	  never drop to zero.
	- Flash(position, color, brightness, range, duration): short PointLight from a fixed pool,
	  capped by the preset's maxDynamicLights (lights are the most expensive effect).
	- Count / Preset helpers for other controllers.
	All parts live in workspace.VfxPool (client-only, never replicated).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local EffectsConfig = require(ReplicatedStorage.Shared.Config.Effects)
local QualityConfig = require(ReplicatedStorage.Shared.Config.Quality)
local VisualQuality = require(ReplicatedStorage.Shared.Util.VisualQuality)
local SettingsController = require(script.Parent.SettingsController)

local FOLDER_NAME = "VfxPool"
local PARKED = CFrame.new(0, -500, 0)

type EmitterSet = { anchors: { Part }, emitters: { ParticleEmitter }, nextIndex: number }
type LightEntry = { part: Part, light: PointLight, busyUntil: number, startedAt: number, duration: number, peak: number }

local VfxController = {}

local folder: Folder
local sets: { [string]: EmitterSet } = {}
local lights: { LightEntry } = {}

function VfxController.Color(rgb: { number }): Color3
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end

function VfxController.Preset(): QualityConfig.Preset
	return SettingsController.GetPreset()
end

-- base × quality particle multiplier (essential = at least 1).
function VfxController.Count(base: number, essential: boolean?): number
	return VisualQuality.scaledCount(base, SettingsController.GetPreset().particles, essential)
end

local function newAnchor(name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.one * 0.2
	part.CFrame = PARKED
	part.Parent = folder
	return part
end

local function buildSet(kindName: string, kind: EffectsConfig.ParticleKind): EmitterSet
	local set: EmitterSet = { anchors = {}, emitters = {}, nextIndex = 1 }
	local c1, c2 = VfxController.Color(kind.colors[1]), VfxController.Color(kind.colors[2])
	for i = 1, EffectsConfig.EmittersPerKind do
		local anchor = newAnchor(kindName .. i)
		local emitter = Instance.new("ParticleEmitter")
		emitter.Texture = kind.texture
		emitter.Color = ColorSequence.new(c1, c2)
		emitter.Size = NumberSequence.new(kind.size[1], kind.size[2])
		emitter.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.1),
			NumberSequenceKeypoint.new(0.7, 0.4),
			NumberSequenceKeypoint.new(1, 1),
		})
		emitter.Lifetime = NumberRange.new(kind.lifetime[1], kind.lifetime[2])
		emitter.Speed = NumberRange.new(kind.speed[1], kind.speed[2])
		emitter.SpreadAngle = Vector2.new(kind.spread, kind.spread)
		emitter.Acceleration = Vector3.new(0, -kind.gravity, 0)
		emitter.LightEmission = kind.lightEmission
		emitter.Drag = kind.drag
		emitter.Rotation = NumberRange.new(0, 360)
		emitter.RotSpeed = NumberRange.new(-90, 90)
		emitter.EmissionDirection = Enum.NormalId.Top
		emitter.Rate = 0
		emitter.Enabled = false
		emitter.Parent = anchor
		table.insert(set.anchors, anchor)
		table.insert(set.emitters, emitter)
	end
	return set
end

--[[
	Emits a burst of `kind` at position. count defaults to the kind's count; the result is
	scaled by the quality preset. direction (optional) points the emission (default up).
]]
function VfxController.Emit(
	kindName: string,
	position: Vector3,
	count: number?,
	essential: boolean?,
	direction: Vector3?
)
	local kind = EffectsConfig.Particles[kindName]
	if not kind or not folder then
		return
	end
	local amount = VfxController.Count(count or kind.count, essential)
	if amount <= 0 then
		return
	end
	local set = sets[kindName]
	if not set then
		set = buildSet(kindName, kind)
		sets[kindName] = set
	end
	local index = set.nextIndex
	set.nextIndex = index % #set.anchors + 1
	local anchor = set.anchors[index]
	if direction and direction.Magnitude > 1e-3 then
		anchor.CFrame = CFrame.lookAt(position, position + direction) * CFrame.Angles(-math.pi / 2, 0, 0)
	else
		anchor.CFrame = CFrame.new(position)
	end
	set.emitters[index]:Emit(amount)
end

-- Short light flash from the pool; skipped when the preset's light cap is reached.
function VfxController.Flash(position: Vector3, color: Color3, brightness: number, range: number, duration: number)
	if not folder then
		return
	end
	local now = os.clock()
	local alive = 0
	local free: LightEntry? = nil
	for _, entry in lights do
		if now < entry.busyUntil then
			alive += 1
		elseif not free then
			free = entry
		end
	end
	local item = free
	if not item or VisualQuality.lightAllowance(alive, SettingsController.GetPreset().maxDynamicLights) <= 0 then
		return
	end
	item.part.CFrame = CFrame.new(position)
	item.light.Color = color
	item.light.Range = range
	item.light.Brightness = brightness
	item.light.Enabled = true
	item.peak = brightness
	item.startedAt = now
	item.duration = math.max(0.05, duration)
	item.busyUntil = now + item.duration
end

local function stepLights()
	local now = os.clock()
	for _, entry in lights do
		if entry.light.Enabled then
			if now >= entry.busyUntil then
				entry.light.Enabled = false
				entry.part.CFrame = PARKED
			else
				local t = (now - entry.startedAt) / entry.duration
				entry.light.Brightness = entry.peak * (1 - t)
			end
		end
	end
end

-- Tween helper used by several controllers: fades a temporary part out and destroys it.
function VfxController.FadeOut(part: BasePart, seconds: number, goal: { [string]: any }?)
	local properties = goal or {}
	properties.Transparency = 1
	local tween =
		TweenService:Create(part, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), properties)
	tween.Completed:Once(function()
		part:Destroy()
	end)
	tween:Play()
end

-- Studio showcase: every particle kind and a light near the local character.
local function showcase()
	local player = game:GetService("Players").LocalPlayer
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local names = {}
	for name in EffectsConfig.Particles do
		table.insert(names, name)
	end
	table.sort(names)
	for index, name in names do
		task.delay(index * 0.4, function()
			local angle = index / #names * math.pi * 2
			local position = root.Position + Vector3.new(math.cos(angle) * 8, 0, math.sin(angle) * 8)
			VfxController.Emit(name, position)
			print("[VFX] " .. name)
		end)
	end
	VfxController.Flash(root.Position + Vector3.new(0, 4, 0), Color3.fromRGB(255, 220, 140), 2, 14, 0.6)
end

function VfxController.Init()
	local DevPanelController = require(script.Parent.DevPanelController)
	DevPanelController.SetClientHandler("VfxTest", showcase)
end

function VfxController.Start()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = workspace
	for i = 1, EffectsConfig.LightPoolSize do
		local part = newAnchor("Light" .. i)
		local light = Instance.new("PointLight")
		light.Enabled = false
		light.Shadows = false
		light.Parent = part
		table.insert(lights, { part = part, light = light, busyUntil = 0, startedAt = 0, duration = 1, peak = 0 })
	end
	RunService.Heartbeat:Connect(stepLights)
end

-- M10 Studio profiler: effect lights in use / pooled, and particle anchor sets.
function VfxController.GetStats(): { [string]: number }
	local now = os.clock()
	local busy = 0
	for _, entry in lights do
		if now < entry.busyUntil then
			busy += 1
		end
	end
	local anchors = 0
	for _, set in sets do
		anchors += #set.anchors
	end
	return { lightsBusy = busy, lightsPooled = #lights, emitterAnchors = anchors }
end

return VfxController
