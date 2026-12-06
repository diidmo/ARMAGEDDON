--!strict
--[[
	BossController – boss telegraphs, impacts, summon vortices and the boss HUD (M8, M9 polish).
	Cosmetic only: the server decides every hit. Geometry comes from Config/Bosses and
	Util/BossMath, so the drawn shapes match the server's checks exactly.

	Boss messages arrive through EnemyController (EnemyEvents batches):
	  B  windup started  -> red telegraph: Infernal Slam circle (fill grows until impact),
	                        Crescent Cleave 120° cone, Infernal Nova ring + 16 lane lines
	  X  executed        -> slam shockwave + debris, cleave flash, nova burst
	  P  phase entered   -> crimson pulse around the boss + "PHASE II/III" notice
	  L  summon vortices -> M9 lava vortex at each ring position: a molten circle opens and
	                        swirls, brightens, erupts (fire column, sparks, embers) exactly when
	                        the server spawns the demon, then the glow and embers fade. Positions
	                        are fixed (never follow the boss); timings come from the message.
	  C  vortices cancelled (boss died / encounter reset) -> all vortices removed at once
	  K  boss killed (from EnemyController) -> collapse eruptions, shockwave, fading embers.
	     Cosmetic only: victory follows the server's EncounterState and never waits for this.
	M9 also: slam shockwave + rocks + rubble + embers, a cleave slash arc that sweeps across the
	cone in the attack direction, nova buildup rings contracting into the boss (lanes / gaps stay
	visible), a stronger phase III pulse. Audio hooks via AudioController.
	HUD: top-centre boss bar from ReplicatedStorage.BossState attributes (name, title, health
	percentage, phase, phase threshold markers), smoothed fill plus a trailing damage bar.
	Everything is parented to workspace.BossEffects (client-only) and removed when the boss is
	gone (Active = false), so repeated encounters never accumulate parts.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Arena)
local BossesConfig = require(ReplicatedStorage.Shared.Config.Bosses)
local HUDConfig = require(ReplicatedStorage.Shared.Config.HUD)
local EffectsConfig = require(ReplicatedStorage.Shared.Config.Effects)
local BossMath = require(ReplicatedStorage.Shared.Util.BossMath)
local AudioController = require(script.Parent.AudioController)
local EnemyController = require(script.Parent.EnemyController)
local VfxController = require(script.Parent.VfxController)

local FOLDER_NAME = "BossEffects"
local GUI_NAME = "ArmageddonBoss"
local FLOOR_Y = ArenaConfig.FloorY
local FLAT = CFrame.Angles(0, 0, math.rad(90))
local C = HUDConfig.Colors
local F = HUDConfig.Fonts

local TELEGRAPH = Color3.fromRGB(255, 40, 30)
local TELEGRAPH_DARK = Color3.fromRGB(120, 10, 10)
local FIRE = Color3.fromRGB(255, 110, 30)
local CRIMSON = Color3.fromRGB(196, 24, 34)
local ROCK = Color3.fromRGB(40, 34, 36)
local ROMAN = { "I", "II", "III", "IV", "V" }
local CONE_SLICES = 10
local PARKED = CFrame.new(0, -500, 0)
local UPRIGHT = CFrame.Angles(0, 0, math.rad(90))
local VORTEX = EffectsConfig.Vortex
local BOSS_FX = EffectsConfig.Boss
local MOLTEN = Color3.fromRGB(255, 140, 40)
local MOLTEN_DARK = Color3.fromRGB(70, 14, 8)
local MOLTEN_HOT = Color3.fromRGB(255, 226, 140)

type VortexParts = { disc: BasePart, rim: BasePart, arms: { BasePart }, column: BasePart }
type Vortex = {
	parts: VortexParts,
	position: Vector3,
	startedAt: number,
	timeline: BossMath.Timeline,
	erupted: boolean,
	faded: boolean,
	spin: number,
}

type Telegraph = {
	bossId: number,
	parts: { BasePart },
	fill: BasePart?, -- circle fill growing over the windup
	radius: number,
	startedAt: number,
	windup: number,
	expiresAt: number,
}

local BossController = {}

local folder: Folder
local telegraphs: { Telegraph } = {}
local vortices: { Vortex } = {}
local vortexPool: { VortexParts } = {}
local stateObject: Instance? = nil

-- HUD
local hud: Frame
local nameLabel: TextLabel
local titleLabel: TextLabel
local infoLabel: TextLabel
local fillBar: Frame
local trailBar: Frame
local markers: Frame
local noticeLabel: TextLabel
local shownFraction = 1
local trailFraction = 1
local lastActive = false
local markerKey = ""

local function bossAttribute(name: string, default: any): any
	local object = stateObject
	local value = if object then object:GetAttribute(name) else nil
	return if value == nil then default else value
end

local function bossDefinition(): BossesConfig.BossDefinition?
	return BossesConfig.Definitions[bossAttribute("BossId", "")]
end

-- Parts ----------------------------------------------------------------------------------------

local function newPart(size: Vector3, color: Color3, transparency: number, shape: Enum.PartType?): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = color
	part.Transparency = transparency
	part.Size = size
	if shape then
		part.Shape = shape
	end
	part.Parent = folder
	return part
end

local function newWedge(color: Color3, transparency: number): WedgePart
	local wedge = Instance.new("WedgePart")
	wedge.Anchored = true
	wedge.CanCollide = false
	wedge.CanQuery = false
	wedge.CanTouch = false
	wedge.CastShadow = false
	wedge.Material = Enum.Material.Neon
	wedge.Color = color
	wedge.Transparency = transparency
	wedge.Parent = folder
	return wedge
end

local function disc(x: number, z: number, diameter: number, color: Color3, transparency: number, y: number): Part
	local part = newPart(Vector3.new(0.05, diameter, diameter), color, transparency, Enum.PartType.Cylinder)
	part.CFrame = CFrame.new(x, FLOOR_Y + y, z) * FLAT
	return part
end

-- Flat triangle on the ground from two WedgeParts (a, b, c at the same height).
local function triangle(a: Vector3, b: Vector3, c: Vector3, color: Color3, transparency: number): { BasePart }
	local ab, ac, bc = b - a, c - a, c - b
	local abd, acd, bcd = ab:Dot(ab), ac:Dot(ac), bc:Dot(bc)
	if abd > acd and abd > bcd then
		c, a = a, c
	elseif acd > bcd and acd > abd then
		a, b = b, a
	end
	ab, ac, bc = b - a, c - a, c - b
	local right = ac:Cross(ab).Unit
	local up = bc:Cross(right).Unit
	local back = bc.Unit
	local height = math.abs(ab:Dot(up))
	local w1 = newWedge(color, transparency)
	w1.Size = Vector3.new(0.05, height, math.abs(ab:Dot(back)))
	w1.CFrame = CFrame.fromMatrix((a + b) / 2, right, up, back)
	local w2 = newWedge(color, transparency)
	w2.Size = Vector3.new(0.05, height, math.abs(ac:Dot(back)))
	w2.CFrame = CFrame.fromMatrix((a + c) / 2, -right, up, -back)
	return { w1, w2 }
end

local function fadeAndDestroy(part: BasePart, seconds: number, goal: { [string]: any })
	goal.Transparency = 1
	local tween =
		TweenService:Create(part, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), goal)
	tween.Completed:Once(function()
		part:Destroy()
	end)
	tween:Play()
end

-- Telegraphs -----------------------------------------------------------------------------------

local function removeTelegraph(index: number)
	local telegraph = telegraphs[index]
	for _, part in telegraph.parts do
		part:Destroy()
	end
	telegraphs[index] = telegraphs[#telegraphs]
	telegraphs[#telegraphs] = nil
end

local function clearTelegraphs(bossId: number?)
	for index = #telegraphs, 1, -1 do
		if bossId == nil or telegraphs[index].bossId == bossId then
			removeTelegraph(index)
		end
	end
end

local function addTelegraph(bossId: number, parts: { BasePart }, fill: BasePart?, radius: number, windup: number)
	local now = os.clock()
	table.insert(telegraphs, {
		bossId = bossId,
		parts = parts,
		fill = fill,
		radius = radius,
		startedAt = now,
		windup = windup,
		expiresAt = now + windup + 1.5, -- fallback if the execute message is lost
	})
end

local function conePoints(x: number, z: number, dirX: number, dirZ: number, radius: number, angle: number): { Vector3 }
	local base = math.atan2(dirZ, dirX)
	local half = math.rad(angle) / 2
	local points = {}
	for i = 0, CONE_SLICES do
		local a = base - half + (2 * half) * i / CONE_SLICES
		table.insert(points, Vector3.new(x + math.cos(a) * radius, FLOOR_Y + 0.1, z + math.sin(a) * radius))
	end
	return points
end

local function showWindup(message: { any })
	local bossId, attackId = message[2], message[3]
	local x, z, dirX, dirZ = message[4], message[5], message[6], message[7]
	local windup, novaAngle = message[8], message[10]
	local def = bossDefinition()
	local attack = def and def.attacks[attackId]
	if type(bossId) ~= "number" or not attack or type(x) ~= "number" or type(windup) ~= "number" then
		return
	end
	if attack.kind == "Circle" then
		local radius = attack.radius or 0
		local outer = disc(x, z, radius * 2, TELEGRAPH, 0.72, 0.08)
		local rim = disc(x, z, radius * 2 + 0.6, TELEGRAPH_DARK, 0.55, 0.06)
		local fill = disc(x, z, 0.2, TELEGRAPH, 0.4, 0.11)
		addTelegraph(bossId, { outer, rim, fill }, fill, radius, windup)
	elseif attack.kind == "Cone" then
		local radius, angle = attack.radius or 0, attack.angle or 0
		local origin = Vector3.new(x, FLOOR_Y + 0.1, z)
		local points = conePoints(x, z, dirX, dirZ, radius, angle)
		local parts = {}
		for i = 1, #points - 1 do
			for _, wedge in triangle(origin, points[i], points[i + 1], TELEGRAPH, 0.62) do
				table.insert(parts, wedge)
			end
		end
		-- Edge markers along both sides make the cone's limits easy to read.
		for _, index in { 1, #points } do
			local edge = points[index] - origin
			local line = newPart(Vector3.new(0.3, 0.06, edge.Magnitude), TELEGRAPH, 0.2)
			line.CFrame =
				CFrame.lookAt(origin + edge / 2 + Vector3.new(0, 0.02, 0), points[index] + Vector3.new(0, 0.02, 0))
			table.insert(parts, line)
		end
		addTelegraph(bossId, parts, nil, radius, windup)
	elseif attack.kind == "Radial" then
		local parts = {}
		local ring = disc(x, z, 9, FIRE, 0.6, 0.08)
		table.insert(parts, ring)
		local laneLength = 16
		for _, direction in BossMath.radialDirections(attack.count or 0, novaAngle or 0, attack.spread or 360) do
			local from = Vector3.new(x + direction.x * 3, FLOOR_Y + 0.12, z + direction.z * 3)
			local to = from + Vector3.new(direction.x, 0, direction.z) * laneLength
			local lane = newPart(Vector3.new(0.35, 0.06, laneLength), FIRE, 0.35)
			lane.CFrame = CFrame.lookAt((from + to) / 2, to)
			table.insert(parts, lane)
		end
		addTelegraph(bossId, parts, ring, 4.5, windup)
		-- Buildup: fire rings contract into the boss over the windup (distinct from slam).
		for i = 1, BOSS_FX.novaBuildupRings do
			local delay = (i - 1) * windup / (BOSS_FX.novaBuildupRings + 1)
			task.delay(delay, function()
				local contract = disc(x, z, 26, Color3.fromRGB(255, 160, 60), 0.55, 0.13)
				fadeAndDestroy(contract, windup - delay, { Size = Vector3.new(0.05, 3, 3) })
			end)
		end
	end
end

local function slamImpact(x: number, z: number, radius: number)
	local wave = disc(x, z, 2, Color3.fromRGB(255, 120, 60), 0.15, 0.15)
	fadeAndDestroy(wave, 0.45, { Size = Vector3.new(0.05, radius * 2 + 6, radius * 2 + 6) })
	local wave2 = disc(x, z, 2, Color3.fromRGB(255, 200, 120), 0.3, 0.16)
	fadeAndDestroy(wave2, 0.3, { Size = Vector3.new(0.05, radius * 2, radius * 2) })
	local flash = disc(x, z, radius * 2, Color3.fromRGB(255, 70, 40), 0.25, 0.13)
	fadeAndDestroy(flash, 0.35, {})
	local center = Vector3.new(x, FLOOR_Y + 0.5, z)
	VfxController.Emit("Rubble", center, nil, true)
	VfxController.Emit("Embers", center, BOSS_FX.slamEmbers)
	VfxController.Flash(center + Vector3.new(0, 2, 0), FIRE, 2.5, radius * 2, 0.35)
	AudioController.Play("BossSlam", center)
	local rocks = math.max(4, VfxController.Count(BOSS_FX.slamRocks, true))
	for i = 1, rocks do
		local angle = i / rocks * math.pi * 2
		local rock = newPart(Vector3.new(0.9, 0.7, 0.8), ROCK, 0)
		rock.Material = Enum.Material.Slate
		rock.CFrame = CFrame.new(x + math.cos(angle) * 2, FLOOR_Y + 0.5, z + math.sin(angle) * 2)
		local target = CFrame.new(
			x + math.cos(angle) * radius * 0.6,
			FLOOR_Y + 3 + (i % 3),
			z + math.sin(angle) * radius * 0.6
		) * CFrame.Angles(i, i * 2, 0)
		fadeAndDestroy(rock, 0.55, { CFrame = target })
	end
end

local function cleaveImpact(x: number, z: number, dirX: number, dirZ: number, radius: number, angle: number)
	local origin = Vector3.new(x, FLOOR_Y + 0.15, z)
	local points = conePoints(x, z, dirX, dirZ, radius, angle)
	for i = 1, #points - 1 do
		for _, wedge in
			triangle(
				origin,
				points[i] + Vector3.new(0, 0.05, 0),
				points[i + 1] + Vector3.new(0, 0.05, 0),
				Color3.fromRGB(255, 160, 90),
				0.2
			)
		do
			fadeAndDestroy(wedge, 0.3, {})
		end
	end
	-- Axe slash trail: bright segments sweep across the arc in order (shows the direction).
	local segments = BOSS_FX.cleaveArcSegments
	local arc = conePoints(x, z, dirX, dirZ, radius * 0.85, angle)
	local step = math.max(1, math.floor(#arc / segments))
	for i = 1, #arc - step, step do
		local a, b = arc[i] + Vector3.new(0, 1.2, 0), arc[i + step] + Vector3.new(0, 1.2, 0)
		local length = (b - a).Magnitude
		task.delay((i / #arc) * 0.12, function()
			local slash = newPart(Vector3.new(0.5, 0.25, length + 0.4), Color3.fromRGB(255, 236, 200), 0.05)
			slash.CFrame = CFrame.lookAt((a + b) / 2, b)
			fadeAndDestroy(slash, 0.28, { Size = Vector3.new(0.1, 0.1, length + 0.4) })
		end)
	end
	AudioController.Play("BossCleave", Vector3.new(x, FLOOR_Y + 2, z))
end

local function novaBurst(x: number, z: number)
	local burst = newPart(Vector3.one * 3, FIRE, 0.2, Enum.PartType.Ball)
	burst.CFrame = CFrame.new(x, FLOOR_Y + 3, z)
	fadeAndDestroy(burst, 0.4, { Size = Vector3.one * 12 })
	local ring = disc(x, z, 4, FIRE, 0.3, 0.14)
	fadeAndDestroy(ring, 0.5, { Size = Vector3.new(0.05, 22, 22) })
	local center = Vector3.new(x, FLOOR_Y + 3, z)
	VfxController.Emit("MoltenSparks", center, 18)
	VfxController.Flash(center, FIRE, 2.5, 26, 0.4)
	AudioController.Play("BossNova", center)
end

local function onExecuted(message: { any })
	local bossId, attackId = message[2], message[3]
	local x, z, dirX, dirZ = message[4], message[5], message[6], message[7]
	local def = bossDefinition()
	local attack = def and def.attacks[attackId]
	if type(bossId) ~= "number" or not attack or type(x) ~= "number" then
		return
	end
	clearTelegraphs(bossId)
	if attack.kind == "Circle" then
		slamImpact(x, z, attack.radius or 0)
	elseif attack.kind == "Cone" then
		cleaveImpact(x, z, dirX, dirZ, attack.radius or 0, attack.angle or 0)
	elseif attack.kind == "Radial" then
		novaBurst(x, z)
	end
end

local function showNotice(text: string)
	noticeLabel.Text = text
	noticeLabel.TextTransparency = 0
	noticeLabel.TextStrokeTransparency = 0.4
	TweenService:Create(
		noticeLabel,
		TweenInfo.new(1, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, 1.4),
		{ TextTransparency = 1, TextStrokeTransparency = 1 }
	):Play()
end

local function onPhase(message: { any })
	local bossId, phase = message[2], message[3]
	if type(bossId) ~= "number" or type(phase) ~= "number" then
		return
	end
	local position = EnemyController.GetRenderedPosition(bossId)
	local final = phase >= 3
	if position then
		local size = if final then BOSS_FX.phase3PulseSize else BOSS_FX.phasePulseSize
		local pulse = disc(position.X, position.Z, 4, CRIMSON, 0.1, 0.16)
		fadeAndDestroy(pulse, 0.9, { Size = Vector3.new(0.05, size, size) })
		VfxController.Emit("Embers", position + Vector3.new(0, 2, 0), if final then 30 else 14)
		if final then
			-- Phase III: a second, hotter pulse and eruptions around the boss (no invulnerability).
			task.delay(0.25, function()
				local second = disc(position.X, position.Z, 4, FIRE, 0.2, 0.17)
				fadeAndDestroy(second, 1, { Size = Vector3.new(0.05, size * 0.8, size * 0.8) })
			end)
			for i = 1, 4 do
				local angle = i / 4 * math.pi * 2
				VfxController.Emit("Eruption", position + Vector3.new(math.cos(angle) * 6, 0, math.sin(angle) * 6), 8)
			end
			VfxController.Flash(position + Vector3.new(0, 5, 0), CRIMSON, 3, 40, 0.9)
		end
	end
	AudioController.Play("PhaseTransition")
	local roman = ROMAN[phase] or tostring(phase)
	showNotice(if final then string.format("PHASE %s — THE GATE BURNS", roman) else string.format("PHASE %s", roman))
end

-- Summon vortices ----------------------------------------------------------------------------

local function acquireVortexParts(): VortexParts
	local parts = table.remove(vortexPool)
	if parts then
		return parts
	end
	local arms = {}
	for i = 1, VORTEX.swirlArms do
		arms[i] = newPart(Vector3.new(VORTEX.radius * 1.7, 0.06, 0.32), MOLTEN_HOT, 1)
	end
	return {
		disc = newPart(Vector3.new(0.06, 1, 1), MOLTEN_DARK, 1, Enum.PartType.Cylinder),
		rim = newPart(Vector3.new(0.05, 1, 1), MOLTEN, 1, Enum.PartType.Cylinder),
		arms = arms,
		column = newPart(Vector3.new(1, 1, 1), MOLTEN, 1, Enum.PartType.Cylinder),
	}
end

local function releaseVortex(index: number)
	local parts = vortices[index].parts
	parts.disc.CFrame = PARKED
	parts.rim.CFrame = PARKED
	parts.column.CFrame = PARKED
	for _, arm in parts.arms do
		arm.CFrame = PARKED
	end
	if #vortexPool < 32 then
		table.insert(vortexPool, parts)
	else
		parts.disc:Destroy()
		parts.rim:Destroy()
		parts.column:Destroy()
		for _, arm in parts.arms do
			arm:Destroy()
		end
	end
	vortices[index] = vortices[#vortices]
	vortices[#vortices] = nil
end

local function clearVortices()
	for index = #vortices, 1, -1 do
		releaseVortex(index)
	end
end

local function onVortices(message: { any })
	local flat = message[3]
	local buildup, eruption, emergence, fade = message[4], message[5], message[6], message[7]
	if type(flat) ~= "table" or type(buildup) ~= "number" or type(eruption) ~= "number" then
		return
	end
	local timeline = BossMath.summonTimeline({
		buildup = buildup,
		eruption = eruption,
		emergence = if type(emergence) == "number" then emergence else 0.4,
		fade = if type(fade) == "number" then fade else 0.6,
	})
	local now = os.clock()
	for i = 1, #flat - 1, 2 do
		local x, z = flat[i], flat[i + 1]
		if type(x) == "number" and type(z) == "number" then
			local position = Vector3.new(x, FLOOR_Y, z)
			table.insert(vortices, {
				parts = acquireVortexParts(),
				position = position,
				startedAt = now,
				timeline = timeline,
				erupted = false,
				faded = false,
				spin = math.random() * math.pi * 2,
			})
			AudioController.Play("SummonVortex", position)
		end
	end
end

local function erupt(vortex: Vortex)
	local p = vortex.position + Vector3.new(0, 0.5, 0)
	VfxController.Emit("Eruption", p, nil, true)
	VfxController.Emit("MoltenSparks", p)
	VfxController.Emit("Embers", p + Vector3.new(0, 0.5, 0))
	if VORTEX.light then
		VfxController.Flash(p + Vector3.new(0, 2.5, 0), FIRE, 2.5, 16, 0.5)
	end
	AudioController.Play("SummonEruption", p)
end

local function stepVortices(now: number, dt: number)
	for index = #vortices, 1, -1 do
		local vortex = vortices[index]
		local timeline = vortex.timeline
		local t = now - vortex.startedAt
		if t >= timeline.finishedAt then
			releaseVortex(index)
			continue
		end
		local parts = vortex.parts
		local p = vortex.position
		local fadeStart = math.max(timeline.eruptionEnd, timeline.emergedAt)
		local build = math.clamp(t / math.max(timeline.spawnAt, 1e-3), 0, 1)
		local fadeT = math.clamp((t - fadeStart) / math.max(timeline.finishedAt - fadeStart, 1e-3), 0, 1)
		-- Molten circle opens (first 40 % of the buildup), heats from dark to molten, brightens.
		local open = math.clamp(build / 0.4, 0, 1)
		local radius = VORTEX.radius * (0.25 + 0.75 * (1 - (1 - open) ^ 2))
		local heat = build
		parts.disc.Size = Vector3.new(0.06, radius * 2, radius * 2)
		parts.disc.CFrame = CFrame.new(p + Vector3.new(0, 0.1, 0)) * FLAT
		parts.disc.Color = MOLTEN_DARK:Lerp(MOLTEN, heat)
		parts.disc.Transparency = 0.15 + 0.85 * fadeT
		parts.rim.Size = Vector3.new(0.05, radius * 2 + 0.8, radius * 2 + 0.8)
		parts.rim.CFrame = CFrame.new(p + Vector3.new(0, 0.08, 0)) * FLAT
		parts.rim.Color = MOLTEN:Lerp(MOLTEN_HOT, heat)
		parts.rim.Transparency = math.min(1, 0.35 - 0.2 * heat + 0.65 * fadeT)
		-- Swirl: the arms spin faster as the eruption approaches, slow down while cooling.
		vortex.spin += dt * VORTEX.swirlSpeed * (1 + 2.5 * heat) * (1 - fadeT * 0.7)
		for armIndex, arm in parts.arms do
			local angle = vortex.spin + armIndex / #parts.arms * math.pi * 2
			arm.Size = Vector3.new(radius * 1.7, 0.06, 0.25 + 0.15 * heat)
			arm.CFrame = CFrame.new(p + Vector3.new(0, 0.14, 0)) * CFrame.Angles(0, angle, 0)
			arm.Transparency = math.min(1, 0.6 - 0.45 * heat + 0.4 * fadeT)
		end
		-- Eruption: synchronised with the server spawn (both use timeline.spawnAt = buildup).
		if not vortex.erupted and t >= timeline.spawnAt then
			vortex.erupted = true
			erupt(vortex)
		end
		if vortex.erupted then
			local burstT = math.clamp(
				(t - timeline.spawnAt) / math.max(timeline.eruptionEnd - timeline.spawnAt, 0.05),
				0,
				1
			)
			local riseT = math.clamp(
				(t - timeline.spawnAt) / math.max(timeline.emergedAt - timeline.spawnAt, 0.05),
				0,
				1
			)
			local height = VORTEX.columnHeight * (0.3 + 0.7 * burstT)
			local width = radius * 1.4 * (1 - 0.6 * riseT)
			parts.column.Size = Vector3.new(height, width, width)
			parts.column.CFrame = CFrame.new(p + Vector3.new(0, height / 2, 0)) * UPRIGHT
			parts.column.Color = MOLTEN_HOT:Lerp(FIRE, riseT)
			parts.column.Transparency = 0.15 + 0.85 * riseT
		end
		if not vortex.faded and fadeT > 0 then
			vortex.faded = true -- lingering embers while the glow cools
			VfxController.Emit("Embers", p + Vector3.new(0, 0.5, 0), 6)
		end
	end
end

-- Boss death: collapse eruptions around the body, a shockwave, a flash and fading embers.
-- Purely cosmetic and self-limiting (BOSS_FX.deathEruptions delayed bursts; tweens clean up).
local function onBossKilled(message: { any })
	local x, z = message[3], message[4]
	if type(x) ~= "number" or type(z) ~= "number" then
		return
	end
	local center = Vector3.new(x, FLOOR_Y, z)
	AudioController.Play("BossDeath", center)
	VfxController.Flash(center + Vector3.new(0, 6, 0), FIRE, 3, 40, 1.2)
	local wave = disc(x, z, 4, Color3.fromRGB(255, 150, 70), 0.1, 0.18)
	fadeAndDestroy(wave, 1.1, { Size = Vector3.new(0.05, 60, 60) })
	local scorch = disc(x, z, 14, MOLTEN_DARK, 0.2, 0.09)
	scorch.Material = Enum.Material.CrackedLava
	fadeAndDestroy(scorch, BOSS_FX.deathCollapseTime + 1.5, {})
	for i = 1, BOSS_FX.deathEruptions do
		task.delay((i - 1) * BOSS_FX.deathCollapseTime / BOSS_FX.deathEruptions, function()
			local angle = i / BOSS_FX.deathEruptions * math.pi * 2
			local p = center + Vector3.new(math.cos(angle) * 3, 0.5, math.sin(angle) * 3)
			VfxController.Emit("Eruption", p, 12)
			VfxController.Emit("MoltenSparks", p, 10)
			VfxController.Emit("Ash", p + Vector3.new(0, 3, 0), 6)
		end)
	end
	task.delay(BOSS_FX.deathCollapseTime, function()
		VfxController.Emit("Embers", center + Vector3.new(0, 2, 0), 30)
	end)
end

local function onBossMessage(message: { any })
	local kind = message[1]
	if kind == "B" then
		showWindup(message)
	elseif kind == "X" then
		onExecuted(message)
	elseif kind == "P" then
		onPhase(message)
	elseif kind == "L" then
		onVortices(message)
	elseif kind == "C" then
		clearVortices()
	elseif kind == "K" then
		onBossKilled(message)
	end
end

local function stepTelegraphs(now: number)
	for index = #telegraphs, 1, -1 do
		local telegraph = telegraphs[index]
		if now >= telegraph.expiresAt then
			removeTelegraph(index)
		else
			local t = math.clamp((now - telegraph.startedAt) / telegraph.windup, 0, 1)
			local fill = telegraph.fill
			if fill and fill.Shape == Enum.PartType.Cylinder then
				local size = math.max(0.2, telegraph.radius * 2 * t)
				if fill.Size.Y < telegraph.radius * 2 - 0.01 then
					fill.Size = Vector3.new(0.05, size, size)
				end
			end
			-- Pulse faster as the impact approaches.
			local pulse = 0.5 + 0.5 * math.sin(now * (8 + 16 * t))
			for _, part in telegraph.parts do
				if part ~= fill and part:IsA("WedgePart") then
					part.Transparency = 0.7 - 0.25 * t - 0.08 * pulse
				end
			end
		end
	end
end

-- HUD ------------------------------------------------------------------------------------------

local function label(props: { [string]: any }): TextLabel
	local text = Instance.new("TextLabel")
	text.BackgroundTransparency = 1
	text.TextStrokeTransparency = 0.5
	for key, value in props do
		(text :: any)[key] = value
	end
	return text
end

local function buildHud(): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = GUI_NAME
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 6

	hud = Instance.new("Frame")
	hud.Name = "BossBar"
	hud.AnchorPoint = Vector2.new(0.5, 0)
	hud.Position = UDim2.new(0.5, 0, 0, 10)
	hud.Size = UDim2.fromOffset(620, 86)
	hud.BackgroundColor3 = C.PanelDark
	hud.BackgroundTransparency = 0.15
	hud.BorderSizePixel = 0
	hud.Visible = false
	hud.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = hud
	local stroke = Instance.new("UIStroke")
	stroke.Color = C.Gold
	stroke.Thickness = 1.5
	stroke.Parent = hud

	nameLabel = label({
		Position = UDim2.fromOffset(0, 4),
		Size = UDim2.new(1, 0, 0, 26),
		FontFace = F.Title,
		TextSize = 24,
		TextColor3 = C.Gold,
		Text = "",
		Parent = hud,
	})
	titleLabel = label({
		Position = UDim2.fromOffset(0, 29),
		Size = UDim2.new(1, 0, 0, 16),
		FontFace = F.Body,
		TextSize = 15,
		TextColor3 = C.TextDim,
		Text = "",
		Parent = hud,
	})

	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Position = UDim2.fromOffset(16, 50)
	track.Size = UDim2.new(1, -32, 0, 16)
	track.BackgroundColor3 = C.HealthEmpty
	track.BorderSizePixel = 0
	track.ClipsDescendants = true
	track.Parent = hud
	local trackStroke = Instance.new("UIStroke")
	trackStroke.Color = C.GoldDim
	trackStroke.Parent = track

	trailBar = Instance.new("Frame")
	trailBar.Size = UDim2.fromScale(1, 1)
	trailBar.BackgroundColor3 = Color3.fromRGB(240, 200, 170)
	trailBar.BorderSizePixel = 0
	trailBar.Parent = track
	fillBar = Instance.new("Frame")
	fillBar.Size = UDim2.fromScale(1, 1)
	fillBar.BackgroundColor3 = CRIMSON
	fillBar.BorderSizePixel = 0
	fillBar.ZIndex = 2
	fillBar.Parent = track
	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(150, 150, 150))
	gradient.Rotation = 90
	gradient.Parent = fillBar

	markers = Instance.new("Frame")
	markers.Name = "Markers"
	markers.BackgroundTransparency = 1
	markers.Size = UDim2.fromScale(1, 1)
	markers.ZIndex = 3
	markers.Parent = track

	infoLabel = label({
		Position = UDim2.fromOffset(0, 67),
		Size = UDim2.new(1, 0, 0, 16),
		FontFace = F.Numbers,
		TextSize = 14,
		TextColor3 = C.Text,
		Text = "",
		Parent = hud,
	})

	noticeLabel = label({
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 104),
		Size = UDim2.fromOffset(400, 40),
		FontFace = F.Title,
		TextSize = 34,
		TextColor3 = Color3.fromRGB(255, 70, 60),
		TextStrokeColor3 = Color3.new(0, 0, 0),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
		Text = "",
		Parent = gui,
	})

	local scale = Instance.new("UIScale")
	scale.Parent = hud
	local function rescale()
		local camera = workspace.CurrentCamera
		local height = if camera then camera.ViewportSize.Y else HUDConfig.ReferenceHeight
		scale.Scale = math.clamp(height / HUDConfig.ReferenceHeight, HUDConfig.MinScale, HUDConfig.MaxScale)
	end
	rescale()
	if workspace.CurrentCamera then
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(rescale)
	end
	return gui
end

local function rebuildMarkers(thresholds: string)
	if thresholds == markerKey then
		return
	end
	markerKey = thresholds
	for _, child in markers:GetChildren() do
		child:Destroy()
	end
	for value in string.gmatch(thresholds, "[^,]+") do
		local fraction = tonumber(value)
		if fraction then
			local marker = Instance.new("Frame")
			marker.AnchorPoint = Vector2.new(0.5, 0)
			marker.Position = UDim2.fromScale(fraction, 0)
			marker.Size = UDim2.new(0, 2, 1, 0)
			marker.BackgroundColor3 = C.Gold
			marker.BorderSizePixel = 0
			marker.ZIndex = 3
			marker.Parent = markers
		end
	end
end

local function updateHud(dt: number)
	local active = bossAttribute("Active", false) == true
	if active ~= lastActive then
		lastActive = active
		hud.Visible = active
		shownFraction, trailFraction = 1, 1
		if not active then
			clearTelegraphs(nil) -- boss gone: nothing may linger
			clearVortices()
		end
	end
	if not active then
		return
	end
	local health = bossAttribute("Health", 0)
	local maxHealth = math.max(bossAttribute("MaxHealth", 1), 1)
	local fraction = math.clamp(health / maxHealth, 0, 1)
	shownFraction += (fraction - shownFraction) * (1 - math.exp(-12 * dt))
	if fraction > trailFraction then
		trailFraction = fraction
	else
		trailFraction += (fraction - trailFraction) * (1 - math.exp(-2.5 * dt))
	end
	fillBar.Size = UDim2.fromScale(shownFraction, 1)
	trailBar.Size = UDim2.fromScale(math.max(trailFraction, shownFraction), 1)
	nameLabel.Text = string.upper(bossAttribute("Name", ""))
	titleLabel.Text = bossAttribute("Title", "")
	rebuildMarkers(bossAttribute("Thresholds", ""))
	local phase = bossAttribute("Phase", 1)
	local percent = if health > 0 then math.max(1, math.floor(fraction * 100 + 0.5)) else 0
	local xpNote = if bossAttribute("XpEligible", true) then "" else "   ·   NO XP (dev)"
	infoLabel.Text = string.format(
		"%d%%   ·   PHASE %s   ·   LEVEL %d%s",
		percent,
		ROMAN[phase] or tostring(phase),
		bossAttribute("Level", 1),
		xpNote
	)
end

-- Public ---------------------------------------------------------------------------------------

function BossController.IsBossBarVisible(): boolean
	return lastActive
end

function BossController.Start()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = workspace

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local oldGui = playerGui:FindFirstChild(GUI_NAME)
	if oldGui then
		oldGui:Destroy()
	end
	buildHud().Parent = playerGui

	EnemyController.SetBossHandler(onBossMessage)
	task.spawn(function()
		stateObject = ReplicatedStorage:WaitForChild("BossState")
	end)
	RunService.RenderStepped:Connect(function(dt)
		local now = os.clock()
		stepTelegraphs(now)
		stepVortices(now, dt)
		updateHud(dt)
	end)
end

return BossController
