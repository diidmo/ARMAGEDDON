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
	ProjectileLifetimeGrace = 1, -- extra seconds beyond maxDistance / speed before forced cleanup

	-- Client presentation
	FacingHoldTime = 0.3, -- keep facing the aim this long after the last cast
	PredictedConfirmTimeout = 1.5, -- remove a predicted visual the server never confirmed
	NoManaFlashInterval = 0.4, -- seconds between "not enough mana" slot flashes
})
