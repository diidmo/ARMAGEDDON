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
})
