--!strict
--[[
	ArenaService – builds the Infernal Arena from code (src/shared/Config/Arena) at server start.

	The repository is the source of truth: no binary place file. On Init it removes the
	template Baseplate / SpawnLocations, then builds a 200x200 dark-stone arena with a central
	summoning circle (player spawn), low walls, a lava moat, glowing infernal crystals, four
	demonic portals (enemy spawn points) and crimson atmospheric lighting.

	Original low-poly geometry made of plain Parts and built-in materials. M9 polish: mixed
	stone materials, a stone border, wall spikes and glowing wall runes, lava crust and a
	cracked-lava bed in the moat, magenta-crimson crystals (red is reserved for telegraphs) and
	a little more contrast. Animation (flowing lava, bubbles, pulsing crystals, portal swirl,
	embers, ash) is client-side in EnvironmentController; it finds parts by the names used
	here. Dimensions, spawns and collisions are unchanged.
	Decoration is CanCollide = false so it never blocks movement or projectiles; the floor,
	walls and pillars are solid.
]]

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")

local ArenaConfig = require(game:GetService("ReplicatedStorage").Shared.Config.Arena)
local CharacterService = require(script.Parent.CharacterService)

local FOLDER_NAME = "InfernalArena"
local LAYOUT_SEED = 666 -- fixed seed: the decoration layout is identical every run

local ArenaService = {}

local rng = Random.new()
local folder: Folder

local function rgb(values: { number }): Color3
	return Color3.fromRGB(values[1], values[2], values[3])
end

local function vary(color: Color3, random: Random, amount: number): Color3
	local h, s, v = color:ToHSV()
	return Color3.fromHSV(h, s, math.clamp(v + (random:NextNumber() - 0.5) * amount, 0, 1))
end

type PartProps = {
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?,
	shape: Enum.PartType?,
	collide: boolean?,
	transparency: number?,
	parent: Instance?,
}

local function part(props: PartProps): Part
	local p = Instance.new("Part")
	p.Name = props.name
	p.Anchored = true
	p.Shape = props.shape or Enum.PartType.Block
	p.Size = props.size
	p.CFrame = props.cframe
	p.Color = props.color
	p.Material = props.material or Enum.Material.Slate
	p.CanCollide = if props.collide == nil then true else props.collide
	p.CanTouch = false
	p.CanQuery = p.CanCollide -- decoration is ignored by raycasts (aim, projectiles)
	p.Transparency = props.transparency or 0
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if p.Material == Enum.Material.Neon then
		p.CastShadow = false
	end
	p.Parent = props.parent or folder
	return p
end

local function light(parent: Instance, color: Color3, range: number, brightness: number)
	local l = Instance.new("PointLight")
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = parent
end

local function removeTemplateWorld()
	local baseplate = workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
	end
	for _, descendant in workspace:GetDescendants() do
		if descendant:IsA("SpawnLocation") then
			descendant:Destroy()
		end
	end
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
end

local function buildFloor(random: Random)
	local size, tile, y = ArenaConfig.Size, ArenaConfig.TileSize, ArenaConfig.FloorY
	local thickness = ArenaConfig.FloorThickness
	local tiles = math.ceil(size / tile)
	local start = -size / 2 + tile / 2
	local colors = ArenaConfig.Colors
	for ix = 0, tiles - 1 do
		for iz = 0, tiles - 1 do
			local base = if (ix + iz) % 2 == 0 then rgb(colors.Floor) else rgb(colors.FloorAlt)
			-- M9: a mix of stone materials (same size/height/collision as before).
			local roll = random:NextNumber()
			part({
				name = "FloorTile",
				size = Vector3.new(tile, thickness, tile),
				cframe = CFrame.new(start + ix * tile, y - thickness / 2, start + iz * tile),
				color = vary(base, random, 0.06),
				material = if roll < 0.6
					then Enum.Material.Slate
					elseif roll < 0.85 then Enum.Material.Basalt
					else Enum.Material.Cobblestone,
			})
		end
	end

	-- M9: worn stone border along the walls (flush decoration, no collision).
	local borderWidth = 3
	for _, side in { { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } } do
		local alongX = side[1] == 0
		local offset = size / 2 - borderWidth / 2
		part({
			name = "FloorBorder",
			size = if alongX then Vector3.new(size, 0.06, borderWidth) else Vector3.new(borderWidth, 0.06, size),
			cframe = CFrame.new(side[1] * offset, y + 0.03, side[2] * offset),
			color = rgb(colors.Border),
			material = Enum.Material.Cobblestone,
			collide = false,
		})
	end

	-- Summoning circle in the centre (player spawn): dark disc, glowing rim, rune spokes.
	local radius = ArenaConfig.CenterRadius
	local flat = CFrame.Angles(0, 0, math.rad(90))
	part({
		name = "CircleGlow",
		shape = Enum.PartType.Cylinder,
		size = Vector3.new(0.1, radius * 2, radius * 2),
		cframe = CFrame.new(0, y + 0.05, 0) * flat,
		color = rgb(colors.Crystal),
		material = Enum.Material.Neon,
		collide = false,
		transparency = 0.35,
	})
	part({
		name = "Circle",
		shape = Enum.PartType.Cylinder,
		size = Vector3.new(0.12, radius * 2 - 1.2, radius * 2 - 1.2),
		cframe = CFrame.new(0, y + 0.07, 0) * flat,
		color = rgb(colors.Circle),
		material = Enum.Material.Basalt,
		collide = false,
	})
	for i = 0, 2 do
		part({
			name = "Rune",
			size = Vector3.new(0.4, 0.06, radius * 1.6),
			cframe = CFrame.new(0, y + 0.14, 0) * CFrame.Angles(0, math.rad(i * 60), 0),
			color = rgb(colors.Crystal),
			material = Enum.Material.Neon,
			collide = false,
			transparency = 0.4,
		})
	end

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "ArenaSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(8, 0.2, 8)
	spawn.CFrame = CFrame.new(0, y + 0.1, 0)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.CanQuery = false
	spawn.Duration = 0 -- no spawn force field
	spawn.Neutral = true
	spawn.Parent = folder
end

local function buildWalls()
	local size, y = ArenaConfig.Size, ArenaConfig.FloorY
	local height, thickness = ArenaConfig.WallHeight, ArenaConfig.WallThickness
	local colors = ArenaConfig.Colors
	local offset = size / 2 + thickness / 2
	local length = size + thickness * 2
	for _, side in { { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } } do
		local alongX = side[1] == 0
		local wallSize = if alongX
			then Vector3.new(length, height, thickness)
			else Vector3.new(thickness, height, length)
		local center = Vector3.new(side[1] * offset, y + height / 2, side[2] * offset)
		part({ name = "Wall", size = wallSize, cframe = CFrame.new(center), color = rgb(colors.Wall) })
		part({
			name = "WallTrim",
			size = wallSize * Vector3.new(1, 0, 1)
				+ Vector3.new(if alongX then 0 else 0.6, 0.6, if alongX then 0.6 else 0),
			cframe = CFrame.new(center + Vector3.new(0, height / 2 + 0.3, 0)),
			color = rgb(colors.Trim),
			material = Enum.Material.Basalt,
			collide = false,
		})
		-- M9: spikes along the top of the wall and glowing rune plates on the inner face.
		local spacing = ArenaConfig.WallSpikeSpacing
		local count = math.floor(size / spacing)
		for i = 0, count do
			local along = -size / 2 + i * spacing
			local position = center
				+ Vector3.new(if alongX then along else 0, height / 2 + 1.4, if alongX then 0 else along)
			part({
				name = "WallSpike",
				size = Vector3.new(0.8, 2.2, 0.8),
				cframe = CFrame.new(position) * CFrame.Angles(0, math.rad(45), 0),
				color = rgb(colors.Spike),
				material = Enum.Material.Basalt,
				collide = false,
			})
		end
		local runeSpacing = ArenaConfig.WallRuneSpacing
		local inward = Vector3.new(-side[1], 0, -side[2])
		for i = 1, math.floor(size / runeSpacing) - 1 do
			local along = -size / 2 + i * runeSpacing
			local face = center + inward * (thickness / 2 + 0.06)
			local position = face
				+ Vector3.new(if alongX then along else 0, -height / 2 + 2.6, if alongX then 0 else along)
			part({
				name = "WallRune",
				size = Vector3.new(if alongX then 1.6 else 0.1, 1.6, if alongX then 0.1 else 1.6),
				cframe = CFrame.new(position) * CFrame.Angles(
					if alongX then 0 else math.rad(45),
					0,
					if alongX then math.rad(45) else 0
				),
				color = rgb(colors.Rune),
				material = Enum.Material.Neon,
				collide = false,
				transparency = 0.3,
			})
		end
	end

	-- Corner pillars topped with crystals.
	local pillarHeight = ArenaConfig.PillarHeight
	for _, corner in { { -1, -1 }, { -1, 1 }, { 1, -1 }, { 1, 1 } } do
		local x, z = corner[1] * offset, corner[2] * offset
		part({
			name = "Pillar",
			size = Vector3.new(thickness + 2, pillarHeight, thickness + 2),
			cframe = CFrame.new(x, y + pillarHeight / 2, z),
			color = rgb(colors.Wall),
		})
		local crystal = part({
			name = "PillarCrystal",
			size = Vector3.new(2.2, 5, 2.2),
			cframe = CFrame.new(x, y + pillarHeight + 2.2, z) * CFrame.Angles(0, math.rad(45), math.rad(8)),
			color = rgb(colors.Crystal),
			material = Enum.Material.Neon,
			collide = false,
		})
		light(crystal, rgb(colors.Crystal), 22, 2)
	end

	-- Lava moat and outer rocky rim (decoration, below floor level).
	local lavaWidth = ArenaConfig.LavaWidth
	local moatOffset = size / 2 + thickness + lavaWidth / 2
	local moatLength = size + (thickness + lavaWidth) * 2
	local rimOffset = moatOffset + lavaWidth / 2 + 10
	local rimLength = moatLength + 40
	for _, side in { { 0, -1 }, { 0, 1 }, { -1, 0 }, { 1, 0 } } do
		local alongX = side[1] == 0
		part({
			name = "Lava",
			size = if alongX then Vector3.new(moatLength, 1, lavaWidth) else Vector3.new(lavaWidth, 1, moatLength),
			cframe = CFrame.new(side[1] * moatOffset, y - 2.5, side[2] * moatOffset),
			color = rgb(colors.Lava),
			material = Enum.Material.Neon,
			collide = false,
		})
		-- M9: cracked molten bed under a translucent glow layer gives the lava depth.
		part({
			name = "LavaBed",
			size = if alongX then Vector3.new(moatLength, 1, lavaWidth) else Vector3.new(lavaWidth, 1, moatLength),
			cframe = CFrame.new(side[1] * moatOffset, y - 3.2, side[2] * moatOffset),
			color = rgb(colors.Lava),
			material = Enum.Material.CrackedLava,
			collide = false,
		})
		part({
			name = "Rim",
			size = if alongX then Vector3.new(rimLength, 6, 20) else Vector3.new(20, 6, rimLength),
			cframe = CFrame.new(side[1] * rimOffset, y - 3, side[2] * rimOffset),
			color = rgb(colors.Wall),
			material = Enum.Material.Basalt,
			collide = false,
		})
	end
	-- M9: dark crust plates drifting on the lava (static; the glow pulses around them).
	local crustRandom = Random.new(LAYOUT_SEED + 1)
	for _ = 1, ArenaConfig.LavaCrustPieces do
		local side = crustRandom:NextInteger(1, 4)
		local along = crustRandom:NextNumber(-moatLength / 2 + 4, moatLength / 2 - 4)
		local across = crustRandom:NextNumber(-lavaWidth / 2 + 2, lavaWidth / 2 - 2)
		local x, z
		if side == 1 then
			x, z = along, -moatOffset + across
		elseif side == 2 then
			x, z = along, moatOffset + across
		elseif side == 3 then
			x, z = -moatOffset + across, along
		else
			x, z = moatOffset + across, along
		end
		part({
			name = "LavaCrust",
			size = Vector3.new(crustRandom:NextNumber(2, 5), 0.4, crustRandom:NextNumber(1.5, 4)),
			cframe = CFrame.new(x, y - 1.95, z) * CFrame.Angles(0, crustRandom:NextNumber(0, math.pi), 0),
			color = rgb(colors.LavaCrust),
			material = Enum.Material.Basalt,
			collide = false,
		})
	end
end

local function buildPortals()
	local y = ArenaConfig.FloorY
	local colors = ArenaConfig.Colors
	local half = ArenaConfig.Size / 2
	for index, portal in ArenaConfig.Portals do
		-- The arch stands against the nearest wall, facing the arena centre.
		local px, pz = portal.x, portal.z
		local outward = if math.abs(px) > math.abs(pz)
			then Vector3.new(math.sign(px), 0, 0)
			else Vector3.new(0, 0, math.sign(pz))
		local archPos = Vector3.new(px, y, pz) * Vector3.new(1, 0, 1)
		archPos = Vector3.new(
			if outward.X ~= 0 then outward.X * (half - 3) else archPos.X,
			y,
			if outward.Z ~= 0 then outward.Z * (half - 3) else archPos.Z
		)
		local frame = CFrame.lookAt(archPos, archPos - outward)
		local model = Instance.new("Model")
		model.Name = "Portal" .. index
		model.Parent = folder

		for _, sideX in { -5, 5 } do
			part({
				name = "ArchPillar",
				size = Vector3.new(2.2, 13, 2.2),
				cframe = frame * CFrame.new(sideX, 6.5, 0),
				color = rgb(colors.Wall),
				parent = model,
			})
			part({
				name = "Horn",
				size = Vector3.new(1, 4, 1),
				cframe = frame * CFrame.new(sideX * 1.15, 14.5, 0) * CFrame.Angles(0, 0, math.rad(-sideX * 5)),
				color = Color3.fromRGB(18, 14, 16),
				material = Enum.Material.Basalt,
				collide = false,
				parent = model,
			})
		end
		part({
			name = "ArchTop",
			size = Vector3.new(13, 2.2, 2.6),
			cframe = frame * CFrame.new(0, 13.6, 0),
			color = rgb(colors.Trim),
			material = Enum.Material.Basalt,
			collide = false,
			parent = model,
		})
		local surface = part({
			name = "PortalSurface",
			size = Vector3.new(7.6, 11.6, 0.3),
			cframe = frame * CFrame.new(0, 6.6, 0.3),
			color = rgb(colors.Portal),
			material = Enum.Material.Neon,
			collide = false,
			transparency = 0.2,
			parent = model,
		})
		light(surface, rgb(colors.Portal), 30, 3)
		part({
			name = "PortalGlyph",
			shape = Enum.PartType.Cylinder,
			size = Vector3.new(0.1, 14, 14),
			cframe = CFrame.new(px, y + 0.06, pz) * CFrame.Angles(0, 0, math.rad(90)),
			color = rgb(colors.Portal),
			material = Enum.Material.Neon,
			collide = false,
			transparency = 0.7,
			parent = model,
		})
	end
end

local function buildDecoration(random: Random)
	local colors = ArenaConfig.Colors
	local y = ArenaConfig.FloorY
	local half = ArenaConfig.Size / 2
	local placed = 0
	local attempts = 0
	while placed < ArenaConfig.Crystals and attempts < 200 do
		attempts += 1
		-- Along the walls, away from the portals and the centre.
		local along = (random:NextNumber() * 2 - 1) * (half - 8)
		local inset = half - random:NextNumber(3, 7)
		local side = random:NextInteger(1, 4)
		local x, z
		if side == 1 then
			x, z = along, -inset
		elseif side == 2 then
			x, z = along, inset
		elseif side == 3 then
			x, z = -inset, along
		else
			x, z = inset, along
		end
		local nearPortal = false
		for _, portal in ArenaConfig.Portals do
			if (Vector2.new(x, z) - Vector2.new(portal.x, portal.z)).Magnitude < 20 then
				nearPortal = true
			end
		end
		if not nearPortal then
			placed += 1
			local cluster = Instance.new("Model")
			cluster.Name = "InfernalCrystal"
			cluster.Parent = folder
			local base = CFrame.new(x, y, z) * CFrame.Angles(0, random:NextNumber(0, math.pi * 2), 0)
			for i = 1, 3 do
				local height = random:NextNumber(2.5, 6)
				local crystal = part({
					name = "Shard",
					size = Vector3.new(1.2, height, 1.2),
					cframe = base
						* CFrame.new((i - 2) * 1.1, height / 2 - 0.4, random:NextNumber(-0.6, 0.6))
						* CFrame.Angles(math.rad(random:NextNumber(-18, 18)), math.rad(45), math.rad((i - 2) * 16)),
					color = vary(rgb(colors.Crystal), random, 0.15),
					material = Enum.Material.Neon,
					collide = false,
					parent = cluster,
				})
				if i == 2 then
					light(crystal, rgb(colors.Crystal), 16, 1.6)
				end
			end
			part({
				name = "Rock",
				size = Vector3.new(3.2, 1.2, 2.6),
				cframe = base * CFrame.new(0, 0.3, 0) * CFrame.Angles(0, math.rad(20), math.rad(6)),
				color = rgb(colors.Wall),
				material = Enum.Material.Basalt,
				collide = false,
				parent = cluster,
			})
		end
	end

	-- Scattered rubble and cracks on the floor.
	for _ = 1, 26 do
		local x = random:NextNumber(-half + 6, half - 6)
		local z = random:NextNumber(-half + 6, half - 6)
		if math.sqrt(x * x + z * z) > ArenaConfig.CenterRadius + 6 then
			part({
				name = "Rubble",
				size = Vector3.new(random:NextNumber(0.8, 2), random:NextNumber(0.3, 0.8), random:NextNumber(0.8, 2)),
				cframe = CFrame.new(x, y + 0.15, z) * CFrame.Angles(0, random:NextNumber(0, math.pi), 0),
				color = rgb(colors.FloorAlt),
				material = Enum.Material.Basalt,
				collide = false,
			})
		end
	end
	for _ = 1, 10 do
		local x = random:NextNumber(-half + 10, half - 10)
		local z = random:NextNumber(-half + 10, half - 10)
		if math.sqrt(x * x + z * z) > ArenaConfig.CenterRadius + 6 then
			part({
				name = "LavaCrack",
				size = Vector3.new(random:NextNumber(4, 10), 0.05, 0.35),
				cframe = CFrame.new(x, y + 0.03, z) * CFrame.Angles(0, random:NextNumber(0, math.pi), 0),
				color = rgb(colors.Lava),
				material = Enum.Material.Neon,
				collide = false,
				transparency = 0.25,
			})
		end
	end
end

local function applyLighting()
	local settings = ArenaConfig.Lighting
	for _, child in Lighting:GetChildren() do
		if child:IsA("PostEffect") or child:IsA("Atmosphere") or child:IsA("Sky") or child:IsA("Clouds") then
			child:Destroy()
		end
	end
	Lighting.ClockTime = settings.ClockTime
	Lighting.Brightness = settings.Brightness
	Lighting.ExposureCompensation = settings.ExposureCompensation
	Lighting.Ambient = rgb(settings.Ambient)
	Lighting.OutdoorAmbient = rgb(settings.OutdoorAmbient)
	Lighting.GlobalShadows = true
	Lighting.EnvironmentDiffuseScale = 0.2
	Lighting.EnvironmentSpecularScale = 0.2

	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Density = settings.AtmosphereDensity
	atmosphere.Offset = 0.1
	atmosphere.Color = rgb(settings.FogColor)
	atmosphere.Decay = Color3.fromRGB(20, 4, 6)
	atmosphere.Glare = 0
	atmosphere.Haze = 2
	atmosphere.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = settings.BloomIntensity
	bloom.Size = 28
	bloom.Threshold = 0.9
	bloom.Parent = Lighting

	local grading = Instance.new("ColorCorrectionEffect")
	grading.TintColor = rgb(settings.ColorTint)
	grading.Contrast = ArenaConfig.Contrast
	grading.Saturation = 0.05
	grading.Parent = Lighting
end

function ArenaService.Init()
	removeTemplateWorld()
	folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	local random = Random.new(LAYOUT_SEED)
	buildFloor(random)
	buildWalls()
	buildPortals()
	buildDecoration(random)
	applyLighting()
	folder.Parent = workspace
end

function ArenaService.Start()
	-- Characters that already exist (rare at startup) are moved onto the new floor.
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			character:PivotTo(CFrame.new(0, ArenaConfig.FloorY + 4, 0))
		end
	end
	print(string.format("[ArenaService] Infernal Arena built (%d parts)", #folder:GetDescendants()))
end

local function livingPlayerPositions(): { Vector3 }
	local positions = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if CharacterService.IsAlive(player) and root and root:IsA("BasePart") then
			table.insert(positions, root.Position)
		end
	end
	return positions
end

local function distanceToNearest(x: number, z: number, positions: { Vector3 }): number
	local best = math.huge
	for _, p in positions do
		local dx, dz = p.X - x, p.Z - z
		best = math.min(best, math.sqrt(dx * dx + dz * dz))
	end
	return best
end

--[[
	Picks an enemy spawn point near a random portal, at least MinSpawnDistance from every
	living player. Falls back to the portal farthest from the players.
]]
function ArenaService.PickSpawnPosition(): (number, number)
	local positions = livingPlayerPositions()
	local portals = ArenaConfig.Portals
	local limit = ArenaConfig.Size / 2 - ArenaConfig.SpawnEdgeMargin
	local jitter = ArenaConfig.PortalSpawnJitter
	for _ = 1, 8 do
		local portal = portals[rng:NextInteger(1, #portals)]
		local x = math.clamp(portal.x + rng:NextNumber(-jitter, jitter), -limit, limit)
		local z = math.clamp(portal.z + rng:NextNumber(-jitter, jitter), -limit, limit)
		if distanceToNearest(x, z, positions) >= ArenaConfig.MinSpawnDistance then
			return x, z
		end
	end
	local bestX, bestZ, bestDistance = portals[1].x, portals[1].z, -1
	for _, portal in portals do
		local distance = distanceToNearest(portal.x, portal.z, positions)
		if distance > bestDistance then
			bestX, bestZ, bestDistance = portal.x, portal.z, distance
		end
	end
	return bestX, bestZ
end

return ArenaService
