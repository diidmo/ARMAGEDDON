--!strict
--[[
	DevService – STUDIO ONLY developer test commands.

	In a published game RunService:IsStudio() is false, so this service does nothing:
	the DevCommand RemoteEvent is never created and no handler exists.
	In Studio, commands are whitelisted by id (src/shared/DevCommands) and only affect the
	player who sent them.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local DevCommands = require(ReplicatedStorage.Shared.DevCommands)
local CharacterService = require(script.Parent.CharacterService)
local TrainingDummyService = require(script.Parent.TrainingDummyService)

local REMOTE_FOLDER_NAME = "DevRemotes"
local REMOTE_NAME = "DevCommand"
local MIN_SECONDS_BETWEEN_COMMANDS = 0.1

local DevService = {}

local HANDLERS: { [string]: (Player) -> () } = {
	Damage10 = function(player)
		CharacterService.ApplyDamage(player, 10)
	end,
	Damage50 = function(player)
		CharacterService.ApplyDamage(player, 50)
	end,
	SpendMana20 = function(player)
		if not CharacterService.SpendMana(player, 20) then
			print("[DevService] SpendMana20 refused (not enough mana or dead)")
		end
	end,
	DrainMana = function(player)
		local resources = CharacterService.GetResources(player)
		if resources then
			CharacterService.SpendMana(player, resources.mana)
		end
	end,
	Kill = function(player)
		CharacterService.Kill(player)
	end,
	RestoreFull = function(player)
		CharacterService.RestoreFull(player)
	end,
	ResetDummies = function()
		TrainingDummyService.ResetAll()
	end,
}

local lastCommandTime: { [Player]: number } = {}

function DevService.Init()
	-- Every listed command must have a handler (catches typos early).
	for _, command in DevCommands do
		assert(HANDLERS[command.id], "DevService: no handler for dev command " .. command.id)
	end
end

function DevService.Start()
	if not RunService:IsStudio() then
		return
	end

	local folder = Instance.new("Folder")
	folder.Name = REMOTE_FOLDER_NAME
	local remote = Instance.new("RemoteEvent")
	remote.Name = REMOTE_NAME
	remote.Parent = folder
	folder.Parent = ReplicatedStorage

	remote.OnServerEvent:Connect(function(player: Player, commandId: unknown)
		if not RunService:IsStudio() or type(commandId) ~= "string" then
			return
		end
		local handler = HANDLERS[commandId]
		if not handler then
			return
		end
		local now = os.clock()
		if now - (lastCommandTime[player] or 0) < MIN_SECONDS_BETWEEN_COMMANDS then
			return
		end
		lastCommandTime[player] = now

		handler(player)
		print(string.format("[DevService] %s ran %s", player.Name, commandId))
	end)

	print("[DevService] Studio-only developer commands enabled")
end

return DevService
