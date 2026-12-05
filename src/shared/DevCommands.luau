--!strict
--[[
	Studio-only developer test commands (ids and button labels).
	The server only creates the DevCommand remote when RunService:IsStudio() is true,
	so these can never be triggered in a published game.
]]

export type DevCommand = { id: string, label: string }

local commands: { DevCommand } = {
	{ id = "Damage10", label = "Damage 10" },
	{ id = "Damage50", label = "Damage 50" },
	{ id = "SpendMana20", label = "Spend 20 Mana" },
	{ id = "DrainMana", label = "Drain All Mana" },
	{ id = "Kill", label = "Kill" },
	{ id = "RestoreFull", label = "Restore Full" },
	{ id = "ResetDummies", label = "Reset Dummies" },
}

return table.freeze(commands)
