--!strict
--[[
	Visual quality presets (M9) [Preliminary]. Documented in docs/BALANCE.md and
	docs/TECHNICAL_DESIGN.md. Pure data, validated by unit tests (Util/VisualQuality).

	COSMETIC ONLY: presets change particle counts, trails, afterimages, decorative lights and
	environment animation. They never change gameplay, hitboxes, timings or telegraph
	geometry, and essential warnings (boss / enemy telegraphs, Flame of Judgment markers,
	projectiles) stay visible at every level (VisualQuality.scaledCount essential = at least 1).
]]

export type Preset = {
	particles: number, -- multiplier on particle counts (bursts, embers, sparks)
	trails: boolean, -- projectile / dodge trails
	trailLength: number, -- multiplier on trail lifetime
	afterimages: number, -- dodge afterimage count
	projectileLights: boolean, -- PointLight on projectiles
	maxDynamicLights: number, -- cap on short-lived effect lights alive at once
	environment: number, -- 0 = static arena, 1 = full animation (lava streams, bubbles, embers)
	ambientParticles: boolean, -- arena embers and ash
	damageNumberScale: number, -- crit pop strength
}

local Presets: { [string]: Preset } = {
	Low = {
		particles = 0.35,
		trails = false,
		trailLength = 0.5,
		afterimages = 1,
		projectileLights = false,
		maxDynamicLights = 4,
		environment = 0.35,
		ambientParticles = false,
		damageNumberScale = 0.8,
	},
	Medium = {
		particles = 0.7,
		trails = true,
		trailLength = 0.75,
		afterimages = 2,
		projectileLights = false,
		maxDynamicLights = 10,
		environment = 0.7,
		ambientParticles = true,
		damageNumberScale = 1,
	},
	High = {
		particles = 1,
		trails = true,
		trailLength = 1,
		afterimages = 3,
		projectileLights = true,
		maxDynamicLights = 18,
		environment = 1,
		ambientParticles = true,
		damageNumberScale = 1.15,
	},
}

return table.freeze({
	Order = table.freeze({ "Low", "Medium", "High" }),
	Default = "High",
	Presets = table.freeze(Presets),
})
