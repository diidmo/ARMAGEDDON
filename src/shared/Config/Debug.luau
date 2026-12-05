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
})
