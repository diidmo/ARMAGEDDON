--!strict
-- Global combat / casting rules [Preliminary]. Documented in docs/BALANCE.md.

return table.freeze({
	-- Projectiles start at the HumanoidRootPart centre plus this height offset (studs).
	ProjectileHeightOffset = 0,

	-- Aim validation (server). Aim points outside these limits are rejected as malformed.
	MaxAimDistance = 400, -- horizontal studs from the caster
	MaxAimHeightDifference = 100,
	MinAimDistance = 0.5, -- closer than this: fire in the facing direction

	-- Cast timing: requests may arrive this many seconds early (network jitter).
	-- The long-run cast rate can never exceed the configured rate.
	CastTimingTolerance = 0.08,

	-- Per-player cast request rate limit (token bucket), independent of skill cooldowns.
	CastRequestBurst = 6,
	CastRequestsPerSecond = 6,

	-- Hard limits against runaway projectile counts.
	MaxProjectilesPerPlayer = 40,
	MaxProjectilesTotal = 600,
	MaxEnemyProjectiles = 200, -- M7: cap on enemy-owned projectiles in flight
	ProjectileLifetimeGrace = 1, -- extra seconds beyond maxDistance / speed before forced cleanup

	-- Client presentation
	FacingHoldTime = 0.3, -- keep facing the aim this long after the last cast
	PredictedConfirmTimeout = 1.5, -- remove a predicted visual the server never confirmed
	NoManaFlashInterval = 0.4, -- seconds between "not enough mana" slot flashes

	-- Skill resolution and beam strikes (M5).
	MaxResolvedTargets = 20, -- technical cap on beams per cast, whatever modifiers say
	MaxSplashTargetsPerBeam = 60, -- technical cap on splash hits per beam
	BeamStagger = 0.06, -- seconds between the impacts of successive beams of one cast
	-- true: splash from one beam may also hit enemies struck/splashed by other beams of the
	-- same cast (prototype rule). false: each enemy takes damage from at most one beam per cast.
	SplashOverlapBetweenBeams = true,
	NoTargetRetryDelay = 0.35, -- client: wait before retrying a skill refused for no targets

	-- M10: remote / traffic bounds (technical, not balance).
	MaxSkillIdLength = 32, -- CastRequest skill ids longer than this are rejected unread
	DamageFeedbackMaxPerBatch = 80, -- damage numbers sent per frame; the rest wait a frame
	DamageFeedbackQueueCapacity = 400, -- damage numbers waiting; beyond this they are dropped (cosmetic)
})
