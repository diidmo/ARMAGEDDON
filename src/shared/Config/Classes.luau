--!strict
--[[
	Class definitions. skills = abilities the class owns (server validates casts against this).
	hotbar = default slot bindings (slot key -> skill id). Pure data.
]]

export type ClassDefinition = {
	displayName: string,
	skills: { string },
	hotbar: { [string]: string },
}

local Classes: { [string]: ClassDefinition } = {
	Archangel = {
		displayName = "Archangel",
		skills = { "HolyBolt" },
		hotbar = { LMB = "HolyBolt" }, -- RMB reserved for Flame of Judgment (M5)
	},
}

return Classes
