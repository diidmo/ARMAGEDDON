--!strict
--[[
	CharacterSoundController – keeps Roblox's default character sounds silent (fix after P2.1).

	Primary fix: the empty StarterPlayerScripts.RbxCharacterSounds LocalScript (src/player)
	replaces the engine's default sound script, so footsteps, jump, land, fall, climb, swim,
	splash, getting-up and death sounds are never created. This controller is the safety net:
	for every character on this client (local and remote players, existing and joining, after
	every respawn) it destroys any Sound directly under HumanoidRootPart/Head whose name is one
	of Config/Audio.DefaultCharacterSounds.Names.

	It never touches movement, animations or ARMAGEDDON's own sounds (AudioController never
	parents sounds to characters). No replacement footsteps are played.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AudioConfig = require(ReplicatedStorage.Shared.Config.Audio)
local AudioMath = require(ReplicatedStorage.Shared.Util.AudioMath)

local CharacterSoundController = {}

local SPEC = AudioConfig.DefaultCharacterSounds

local removedCount = 0
local warned = false

local function consider(instance: Instance)
	if not instance:IsA("Sound") then
		return
	end
	local parent = instance.Parent
	if not parent or not AudioMath.isDefaultCharacterSound(instance.Name, parent.Name, SPEC) then
		return
	end
	removedCount += 1
	if RunService:IsStudio() and not warned then
		-- Only expected if the RbxCharacterSounds override is missing; printed once per session.
		warned = true
		warn("[ARMAGEDDON] Removed a default character sound (" .. instance.Name .. "); override script missing?")
	end
	-- Deferred: destroying inside the DescendantAdded callback that reported it is unsafe.
	task.defer(function()
		instance:Destroy()
	end)
end

local function watchCharacter(character: Model)
	for _, descendant in character:GetDescendants() do
		consider(descendant)
	end
	-- The connection is cleaned up automatically when the character is destroyed.
	character.DescendantAdded:Connect(consider)
end

local function watchPlayer(player: Player)
	if player.Character then
		watchCharacter(player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
end

-- Number of default character sounds removed this session (diagnostics).
function CharacterSoundController.GetRemovedCount(): number
	return removedCount
end

function CharacterSoundController.Start()
	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in Players:GetPlayers() do
		watchPlayer(player)
	end
end

return CharacterSoundController
