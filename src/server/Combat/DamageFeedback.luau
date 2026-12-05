--!strict
--[[
	DamageFeedback – batches damage-number events. Every hit in a frame (projectiles, beams,
	splash) is queued and sent in ONE DamageDealt FireAllClients at the next Heartbeat.

	Batch entry: { targetId, position: Vector3, amount, isCrit, damageType, isSplash }
	Cosmetic only: damage has already been applied on the server.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = require(ReplicatedStorage.Shared.Net)

local DamageFeedback = {}

local queue: { any } = {}
local remote: RemoteEvent? = nil

function DamageFeedback.Init()
	remote = Net.event("DamageDealt")
	RunService.Heartbeat:Connect(function()
		local event = remote
		if #queue == 0 or not event then
			return
		end
		local batch = queue
		queue = {}
		event:FireAllClients(batch)
	end)
end

function DamageFeedback.Push(
	targetId: number,
	position: Vector3,
	amount: number,
	isCrit: boolean,
	damageType: string,
	isSplash: boolean
)
	table.insert(queue, { targetId, position, amount, isCrit, damageType, isSplash })
end

return DamageFeedback
