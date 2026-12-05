--!strict
--[[
	SkillModifiers – the server's source of each player's skill modifiers.

	M5: the only source is the Studio-only test presets set by DevService. Later, skill levels,
	passive trees, equipment affixes, uniques and Divine Runes will be collected here into one
	SkillResolver.Modifiers table per skill. Clients never send modifiers; the server publishes
	them (JSON attribute) only so the client tooltip can show resolved values.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local PlayerAttributes = require(ReplicatedStorage.Shared.PlayerAttributes)
local SkillResolver = require(ReplicatedStorage.Shared.Util.SkillResolver)

local SkillModifiers = {}

local byPlayer: { [Player]: { [string]: SkillResolver.Modifiers } } = {}

local function publish(player: Player)
	local ok, encoded = pcall(HttpService.JSONEncode, HttpService, byPlayer[player] or {})
	if ok then
		player:SetAttribute(PlayerAttributes.SkillModifiers, encoded)
	end
end

function SkillModifiers.Get(player: Player, skillId: string): SkillResolver.Modifiers?
	local skills = byPlayer[player]
	return skills and skills[skillId]
end

--[[
	Merges fields into the player's modifiers for skillId. An empty table clears them.
	Only called from Studio-only dev commands in M5.
]]
function SkillModifiers.SetTestFields(player: Player, skillId: string, fields: { [string]: any })
	local skills = byPlayer[player]
	if not skills then
		skills = {}
		byPlayer[player] = skills
	end
	if next(fields) == nil then
		skills[skillId] = nil
	else
		local current = table.clone(skills[skillId] or {}) :: { [string]: any }
		for key, value in fields do
			current[key] = value
		end
		skills[skillId] = current :: any
	end
	publish(player)
end

Players.PlayerRemoving:Connect(function(player)
	byPlayer[player] = nil
end)

return SkillModifiers
