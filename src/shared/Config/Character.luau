--!strict
-- Character resource settings [Preliminary placeholder values]. Documented in docs/BALANCE.md.

return table.freeze({
	BaseMaxHealth = 100,
	BaseMaxMana = 100,
	HealthRegenPerSecond = 1,
	ManaRegenPerSecond = 5,

	RegenTickInterval = 0.1, -- seconds between server regeneration updates (10 Hz)
	RespawnDelay = 3, -- seconds from death to respawn (sets Players.RespawnTime)
})
