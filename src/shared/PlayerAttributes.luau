--!strict
--[[
	Names of the attributes the server sets on each Player instance.
	The server is the only writer. Clients read them (e.g. the HUD); a client changing its own
	copy has no effect on the server.
]]

return table.freeze({
	Health = "Health",
	MaxHealth = "MaxHealth",
	Mana = "Mana",
	MaxMana = "MaxMana",
	Alive = "Alive",
	RespawnAt = "RespawnAt", -- workspace:GetServerTimeNow() of the next respawn, nil while alive

	ClassId = "ClassId",
	Level = "Level",
	Experience = "Experience",
	ExperienceToNext = "ExperienceToNext", -- set from M6 (XP curve); HUD shows an empty bar until then

	-- JSON { [skillId]: Modifiers } of the player's active skill modifiers (M5: Studio test
	-- presets only). Clients use it for tooltips/local gating; the server never reads it back.
	SkillModifiers = "SkillModifiers",
})
