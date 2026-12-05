--!strict
-- Developer-only tools. Not balancing values.

return table.freeze({
	AimMarker = table.freeze({
		Enabled = true,
		StudioOnly = true, -- if true, the marker never appears in a live (published) game
		Diameter = 2, -- studs
		Color = Color3.fromRGB(255, 70, 40),
		Transparency = 0.25,
	}),

	-- Studio-only stationary combat targets (M3). Placed from Origin along Direction
	-- (default: "up" on screen from the spawn point) at each distance in studs.
	-- Holy Bolt range is 90: the 85-stud dummy is in range, the 100-stud dummy is not.
	-- M4: not spawned automatically any more (they would distract the wave encounter);
	-- use the dev panel button "Spawn Dummies", or set AutoSpawn = true.
	TrainingDummies = table.freeze({
		Enabled = true,
		AutoSpawn = false,
		StudioOnly = true,
		MaxHealth = 5000,
		ResetDelay = 1.5, -- seconds after defeat
		Radius = 2,
		Height = 7,
		Origin = Vector3.new(0, 0, 0),
		Direction = Vector3.new(-1, 0, -1),
		Distances = { 25, 85, 100 },
	}),

	-- Studio-only progression tests (M6). Dev-spawned demons ("Spawn 25/50/100") do NOT award
	-- XP unless this is true (stress tests must not level the tester). Wave enemies always do.
	DevEnemiesAwardXp = false,

	-- M7: dev panel "Spawn Mixed Group" (tagged "Dev": no XP, not part of the wave).
	MixedGroup = {
		{ id = "LesserDemon", count = 12 },
		{ id = "InfernalImp", count = 6 },
	},

	-- Studio-only skill modifier tests (M5). NOT player progression: they only prove the
	-- resolver supports future passives/equipment/Divine Runes. Each preset sets ONE field of
	-- the Flame of Judgment test modifiers; presets of different fields combine. "Base" clears.
	SkillModifierTests = table.freeze({
		SkillId = "FlameOfJudgment",
		Presets = table.freeze({
			FoJBase = table.freeze({}),
			FoJTargets2 = table.freeze({ additionalTargets = 2 }),
			FoJTargets5 = table.freeze({ additionalTargets = 5 }),
			FoJArea100 = table.freeze({ increasedAreaOfEffect = 1 }),
			FoJArea300 = table.freeze({ increasedAreaOfEffect = 3 }),
			FoJSplash60 = table.freeze({ splashDamagePoints = 30 }), -- 30% base + 30 points = 60%
		}),
	}),
})
