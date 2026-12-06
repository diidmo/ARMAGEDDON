--!strict
--[[
	Studio-only performance benchmarks and lifecycle test (M10) [technical, not balance].
	Documented in docs/BALANCE.md (Benchmarks) and docs/DEVELOPMENT.md (Performance).
	Used by Server/Services/BenchmarkService and Client/Controllers/PerfController. Nothing here
	runs in a published game.

	Benchmark enemies are tagged "Bench", spawned at a fixed monster level at deterministic
	positions (Seed), never award XP, and are refilled to the target count once per second so
	the load stays constant while Flame of Judgment kills them. Waves are paused and the
	benchmark player is invulnerable while a benchmark runs; both are restored afterwards.
]]

return table.freeze({
	Counts = table.freeze({ 50, 100, 200, 400 }),
	Types = table.freeze({ "Demons", "Imps", "Mixed" }),
	-- Combat load: None, FoJ with +5 targets (FoJTargets5), or FoJ with +300% area (FoJArea300).
	Combat = table.freeze({ "None", "FoJTargets5", "FoJArea300" }),
	Windows = table.freeze({ 30, 60 }), -- measurement window choices (seconds)
	WarmupSeconds = 5, -- discarded before measuring (spawning, model creation, pool warm-up)
	Seed = 20261206, -- deterministic positions
	MonsterLevel = 1,
	MixedImpFraction = 1 / 3, -- same 2:1 ratio as the dev "Spawn Mixed" group
	SpawnMargin = 8, -- studs from the walkable edge
	ClearRadius = 25, -- no enemy spawns within this distance of the arena centre
	RefillInterval = 1, -- seconds between refills of killed benchmark enemies
	AutoCastSkill = "FlameOfJudgment",
	AutoCastInterval = 1.0, -- seconds between automatic casts (combat load scenarios)
	SummonInterval = 6, -- boss-summon scenario: forced Summon Legion this often
	BossId = "Gatekeeper",

	Lifecycle = table.freeze({
		Cycles = 6,
		WarmupCycles = 1, -- ignored by the growth verdict (pools fill on the first cycle)
		GroupSize = 60, -- mixed enemies spawned per cycle
		CombatSeconds = 6, -- auto-cast Flame of Judgment into the group
		BossSeconds = 10, -- boss alive: phase II and III summons are triggered
		SettleSeconds = 4, -- after the reset, before the cycle's sample is taken
		RelTolerance = 0.05, -- growth verdict: total increase must exceed 5 % …
		AbsTolerance = 2, -- … and this many units (instances, KB, …)
	}),

	PublishInterval = 1, -- server statistics are published to clients this often (seconds)
	FrameSamples = 600, -- client live frame-time ring (≈ 5–10 s)
	MaxBenchFrames = 20000, -- client frame samples kept for one measurement window
	PanelRefresh = 0.5, -- seconds between performance panel updates
})
