--!strict
--[[
	PlayerDataService
	Owns every player's profile on the server.

	Phase 1: IN-MEMORY ONLY. Profiles are created on join and discarded on leave.
	DataStore persistence is intentionally not implemented yet (approved decision).
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SaveSchema = require(ReplicatedStorage.Shared.Data.SaveSchema)

-- Phase 1 has exactly one playable class.
local DEFAULT_CLASS_ID = "Archangel"
local DEFAULT_GAME_MODE: SaveSchema.GameMode = "Trade"

local PlayerDataService = {}

local profiles: { [Player]: SaveSchema.Profile } = {}

local function loadProfile(player: Player)
	if profiles[player] then
		return
	end

	-- Phase 1: no stored data, so migrate(nil) returns a fresh profile.
	local profile = SaveSchema.migrate(nil)
	local characterId = HttpService:GenerateGUID(false)
	profile.characters[characterId] = SaveSchema.createCharacter(characterId, DEFAULT_CLASS_ID, DEFAULT_GAME_MODE)
	profile.activeCharacterId = characterId

	profiles[player] = profile
	print(string.format("[PlayerDataService] Created in-memory profile for %s (%s)", player.Name, DEFAULT_CLASS_ID))
end

local function releaseProfile(player: Player)
	profiles[player] = nil
end

function PlayerDataService.GetProfile(player: Player): SaveSchema.Profile?
	return profiles[player]
end

function PlayerDataService.GetActiveCharacter(player: Player): SaveSchema.CharacterData?
	local profile = profiles[player]
	if not profile or not profile.activeCharacterId then
		return nil
	end
	return profile.characters[profile.activeCharacterId]
end

function PlayerDataService.Start()
	Players.PlayerAdded:Connect(loadProfile)
	Players.PlayerRemoving:Connect(releaseProfile)

	-- Players who joined before this connected (common in Studio play-testing).
	for _, player in Players:GetPlayers() do
		task.spawn(loadProfile, player)
	end
end

return PlayerDataService
