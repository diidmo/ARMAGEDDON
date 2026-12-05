--!strict
--[[
	FactionRules – who may damage whom (M7). Pure; unit-tested.
	Projectiles and area effects never hit their own faction: player bolts never hit players,
	demon projectiles never hit demons (no friendly fire). Faction names match
	Combat/TargetRegistry.Factions.
]]

local FactionRules = {}

FactionRules.Players = "Players"
FactionRules.Enemies = "Enemies"

function FactionRules.canHit(attackerFaction: string, targetFaction: string): boolean
	return attackerFaction ~= targetFaction
end

return FactionRules
