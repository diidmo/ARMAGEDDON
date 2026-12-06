--!strict
--[[
	DamageFeedback – batches damage-number events. Every hit in a frame (projectiles, beams,
	splash) is queued and sent in ONE DamageDealt FireAllClients at the next Heartbeat.

	Batch entry: { targetId, position: Vector3, amount, isCrit, damageType, isSplash }
	Cosmetic only: damage has already been applied on the server.

	M10: the queue is bounded (Util/BoundedQueue, Config/Combat): at most
	DamageFeedbackMaxPerBatch entries per frame, the rest follow on the next frames, and beyond
	DamageFeedbackQueueCapacity waiting entries new numbers are dropped (counted for the
	profiler). Huge AoE frames can therefore never produce unbounded reliable traffic that
	would delay essential events (spawns, deaths, boss state).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CombatConfig = require(ReplicatedStorage.Shared.Config.Combat)
local Net = require(ReplicatedStorage.Shared.Net)
local BoundedQueue = require(ReplicatedStorage.Shared.Util.BoundedQueue)

local DamageFeedback = {}

local queue = BoundedQueue.new(CombatConfig.DamageFeedbackQueueCapacity)
local remote: RemoteEvent? = nil

-- Studio profiler counters (cumulative; the profiler turns them into rates).
local counters = { entries = 0, batches = 0 }

function DamageFeedback.Init()
	remote = Net.event("DamageDealt")
	RunService.Heartbeat:Connect(function()
		local event = remote
		if not event or BoundedQueue.size(queue) == 0 then
			return
		end
		local batch = BoundedQueue.take(queue, CombatConfig.DamageFeedbackMaxPerBatch)
		counters.entries += #batch
		counters.batches += 1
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
	BoundedQueue.push(queue, { targetId, position, amount, isCrit, damageType, isSplash })
end

-- Cumulative counters: entries sent, batches sent, entries dropped, entries waiting.
function DamageFeedback.GetCounters(): (number, number, number, number)
	return counters.entries, counters.batches, queue.dropped, BoundedQueue.size(queue)
end

return DamageFeedback
