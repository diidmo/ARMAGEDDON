--!strict
--[[
	Lightweight server-side movement validation (M7) [Preliminary, tuned to avoid false positives].
	Documented in docs/BALANCE.md and TECHNICAL_DESIGN.md. Pure data; logic in Util/MovementMath.

	Roblox replicates the character from the client, so the server cannot simulate movement
	exactly. Instead it keeps a "movement budget" per player: it refills at WalkSpeed ×
	SpeedTolerance per second (capped at BurstSeconds worth, which absorbs latency bursts) and
	each horizontal displacement spends it. Server-approved dashes and teleports add a one-time
	grant. The budget may go negative (debt); a correction happens only when the debt exceeds Slack + CorrectionThreshold
	(the character is put back at its last valid position).
	M10: vertical check – jumping is disabled, so a root part that stays more than
	VerticalMaxAboveFloor above the floor for VerticalSamples checks in a row (flying), or that is
	far below the floor, is corrected. Non-finite positions are corrected immediately.
]]

return table.freeze({
	Enabled = true,
	SampleInterval = 0.1, -- seconds between position checks
	SpeedTolerance = 1.5, -- allowed speed = WalkSpeed × this
	BurstSeconds = 0.75, -- budget cap in seconds of allowed speed (latency bursts)
	Slack = 3, -- studs always tolerated on top of the budget
	CorrectionThreshold = 6, -- studs of excess before a correction happens
	DashMargin = 3, -- studs added to each approved dash grant
	GrantSeconds = 1.25, -- approved dash/teleport grants expire after this (latency)
	SpawnGrace = 1.5, -- seconds after (re)spawn without checks
	BoundsMargin = 4, -- studs outside the walkable arena before a correction
	TunnelCheckDistance = 3, -- displacements longer than this are ray-checked against walls
	VerticalMaxAboveFloor = 9, -- M10: root height above the floor still treated as grounded (studs)
	VerticalMaxBelowFloor = 12, -- M10: root this far below the floor is corrected (fell through)
	VerticalSamples = 5, -- M10: consecutive airborne checks (0.5 s) before a correction
})
