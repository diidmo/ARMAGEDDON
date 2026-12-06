--!strict
--[[
	Cosmetic effect configuration (M9) [Preliminary]. Documented in docs/BALANCE.md (Visual
	effects). Pure data (colours as { r, g, b } 0..255, textures as strings) so unit tests can
	validate it. Nothing here affects gameplay: hit radii and timings come from the gameplay
	configs (Skills, Bosses, Enemies) and are only READ by the effects.

	Textures: only engine-bundled particle textures (rbxasset://textures/particles/...) that
	ship with every Roblox client (the ones the built-in Fire / Smoke / Sparkles objects use).
	No uploaded asset ids.
]]

export type RGB = { number }

local Textures = table.freeze({
	Spark = "rbxasset://textures/particles/sparkles_main.dds",
	Fire = "rbxasset://textures/particles/fire_main.dds",
	Smoke = "rbxasset://textures/particles/smoke_main.dds",
})

-- Particle presets used by VfxController.Emit(kind, position, count?). `count` is the High
-- quality burst size; Medium/Low scale it (Config/Quality particles).
export type ParticleKind = {
	texture: string,
	colors: { RGB }, -- start, end
	size: { number }, -- start, end (studs)
	lifetime: { number }, -- min, max seconds
	speed: { number }, -- min, max studs/s
	spread: number, -- degrees
	count: number,
	gravity: number, -- studs/s² (negative = rises)
	lightEmission: number,
	drag: number,
}

local Particles: { [string]: ParticleKind } = {
	HolySpark = {
		texture = Textures.Spark,
		colors = { { 255, 248, 210 }, { 255, 196, 90 } },
		size = { 0.6, 0 },
		lifetime = { 0.2, 0.45 },
		speed = { 8, 18 },
		spread = 180,
		count = 10,
		gravity = 10,
		lightEmission = 1,
		drag = 4,
	},
	GoldenDust = {
		texture = Textures.Spark,
		colors = { { 255, 230, 150 }, { 255, 180, 60 } },
		size = { 0.9, 0 },
		lifetime = { 0.4, 0.8 },
		speed = { 4, 12 },
		spread = 180,
		count = 16,
		gravity = -4,
		lightEmission = 0.8,
		drag = 3,
	},
	Embers = {
		texture = Textures.Spark,
		colors = { { 255, 150, 60 }, { 200, 40, 20 } },
		size = { 0.45, 0 },
		lifetime = { 0.6, 1.3 },
		speed = { 3, 9 },
		spread = 70,
		count = 12,
		gravity = -6,
		lightEmission = 0.9,
		drag = 1.5,
	},
	Ash = {
		texture = Textures.Smoke,
		colors = { { 60, 52, 52 }, { 30, 26, 26 } },
		size = { 1.4, 2.6 },
		lifetime = { 0.6, 1.1 },
		speed = { 1, 4 },
		spread = 80,
		count = 6,
		gravity = -2,
		lightEmission = 0,
		drag = 2,
	},
	Eruption = {
		texture = Textures.Fire,
		colors = { { 255, 200, 90 }, { 220, 50, 20 } },
		size = { 2.4, 0.4 },
		lifetime = { 0.35, 0.7 },
		speed = { 14, 26 },
		spread = 25,
		count = 14,
		gravity = 18,
		lightEmission = 1,
		drag = 2,
	},
	MoltenSparks = {
		texture = Textures.Spark,
		colors = { { 255, 220, 120 }, { 255, 80, 20 } },
		size = { 0.5, 0 },
		lifetime = { 0.4, 0.9 },
		speed = { 12, 24 },
		spread = 60,
		count = 14,
		gravity = 30,
		lightEmission = 1,
		drag = 0.5,
	},
	Rubble = {
		texture = Textures.Smoke,
		colors = { { 90, 70, 64 }, { 40, 34, 34 } },
		size = { 1.8, 3.4 },
		lifetime = { 0.5, 0.9 },
		speed = { 6, 14 },
		spread = 85,
		count = 10,
		gravity = 4,
		lightEmission = 0,
		drag = 3,
	},
	DodgeDust = {
		texture = Textures.Spark,
		colors = { { 255, 240, 200 }, { 230, 190, 120 } },
		size = { 0.6, 0 },
		lifetime = { 0.25, 0.5 },
		speed = { 4, 10 },
		spread = 180,
		count = 12,
		gravity = 0,
		lightEmission = 0.7,
		drag = 3,
	},
}

return table.freeze({
	Textures = Textures,
	Particles = table.freeze(Particles),
	EmittersPerKind = 3, -- reusable emitters per particle kind (created on first use, never more)
	LightPoolSize = 18, -- pooled effect lights (the quality preset caps how many are lit at once)

	Colors = table.freeze({
		Holy = { 255, 236, 170 },
		HolyCore = { 255, 255, 235 },
		Gold = { 255, 196, 70 },
		Fire = { 255, 110, 30 },
		Molten = { 255, 140, 40 },
		MoltenDark = { 70, 14, 8 },
		Crimson = { 196, 24, 34 },
		Crit = { 255, 214, 64 },
		Ash = { 42, 36, 36 },
	}),

	-- Summon lava vortex (timings come from Config/Bosses summon vortex; sizes here).
	Vortex = table.freeze({
		radius = 2.8, -- molten circle radius (studs)
		swirlArms = 3,
		swirlSpeed = 7, -- radians/s at the start of buildup (accelerates)
		columnHeight = 9, -- eruption column height
		light = true, -- one short light per vortex at the eruption (counted in the light cap)
	}),

	-- Holy Bolt (player projectile) look; projectile size/speed come from Config/Skills.
	HolyBolt = table.freeze({
		coreScale = 0.55, -- core ball diameter relative to the projectile glow
		trailLifetime = 0.16,
		castFlashSize = 2.2,
		impactFlashSize = 4.5,
	}),

	-- Flame of Judgment beam look; the shockwave always ends at the EXACT splash radius.
	Beam = table.freeze({
		lightBrightness = 3, -- was 6 in M5: readable with many beams, never blinding
		flashSize = 3,
		maxSparkBursts = 6, -- per batch of simultaneous impacts
	}),

	-- Enemy death.
	Death = table.freeze({
		dissolveTime = 0.5,
		ashCount = 6,
		emberCount = 8,
	}),

	-- Boss.
	Boss = table.freeze({
		slamRocks = 10,
		slamEmbers = 22,
		cleaveArcSegments = 14,
		novaBuildupRings = 3,
		phasePulseSize = 46,
		phase3PulseSize = 70,
		deathEruptions = 5,
		deathCollapseTime = 2.2,
	}),

	-- Level-up (pillar + rings).
	LevelUp = table.freeze({
		rings = 2,
		dust = 24,
	}),

	-- Arena animation (EnvironmentController). Cosmetic only; one throttled loop.
	Environment = table.freeze({
		UpdateHz = 20, -- arena animation update rate (not every frame)
		LavaPulseSpeed = 0.9, -- radians/s
		LavaStreams = 10, -- flowing bright streaks per moat side (High quality)
		LavaStreamSpeed = 6, -- studs/s along the moat
		Bubbles = 10, -- bubble parts reused around the moat
		BubbleInterval = 0.35, -- seconds between bubble pops (High)
		SmallEruptionInterval = 2.5, -- seconds between small lava eruptions (High)
		CrystalPulseSpeed = 1.6,
		PortalSwirlSpeed = 0.8, -- radians/s
		CrackPulseSpeed = 1.2,
		EmberRate = 6, -- ambient embers per second per emitter (High)
		AshRate = 2,
	}),
})
