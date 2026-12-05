--!strict
--[[
	Dodge (Space dash) [Preliminary, experimental]. Documented in docs/BALANCE.md.
	Pure data (Lune-testable). Base values are resolved by Util/DodgeMath.resolve, which is
	where future modifiers (increased distance, cooldown recovery, extra charges, reduced
	duration) plug in. Dodge is a movement ability: no mana, no damage, NO invulnerability.
]]

return table.freeze({
	Base = table.freeze({
		Distance = 15, -- studs in unobstructed space
		Duration = 0.15, -- seconds
		Cooldown = 2, -- seconds per charge
		ManaCost = 0,
		MaxCharges = 1,
		Invulnerable = false, -- no i-frames (documented; not implemented by design)
	}),

	-- Technical limits applied after modifiers.
	Limits = table.freeze({
		MaxDistance = 40,
		MinDuration = 0.05,
		MaxDuration = 1,
		MinCooldown = 0.25,
		MaxCharges = 5,
	}),

	CollisionRadius = 1.1, -- sphere swept along the dash path against solid world geometry
	WallMargin = 0.3, -- stop this far before a wall
	TimingTolerance = 0.15, -- server accepts a dodge this early (latency / clock jitter)
	RequestBurst = 3,
	RequestsPerSecond = 4,
})
