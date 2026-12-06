--!strict
--[[
	Net – every gameplay RemoteEvent is declared here.
	Server: Net.event(name) creates the remote on first use (services call it in Init).
	Client: Net.event(name) waits for the server-created remote.

	Direction and payloads:
	  CastRequest       client -> server  (skillId: string, aimPoint: Vector3, castSeq: number)
	  CastRejected      server -> caster  (castSeq: number, reason: string)
	  ProjectileSpawned server -> all     (id, ownerUserId, castSeq, skillId, origin: Vector3, direction: Vector3, speed, maxDistance)
	  ProjectileEnded   server -> all     (id, position: Vector3, reason: "Hit" | "Blocked" | "Expired")
	  DamageDealt       server -> all     (batch: { { targetId, position: Vector3, amount, isCrit, damageType, isSplash } })
	  BeamCast          server -> all     (casterUserId, castId, castSeq, skillId, splashRadius, beams: { { targetId, position, impactIn } })
	  BeamImpact        server -> all     (castId, beamIndex, position: Vector3, splashRadius)
	  BeamCancel        server -> all     (castId) pending strikes removed (caster died / encounter reset)
	  AllocateAttribute client -> server  (attributeId: string, amount: number) validated + rate limited
	  AllocateResult    server -> caller  (ok: boolean, reason: string?)
	  LevelUp           server -> all     (userId, newLevel, levelsGained) one event per reward (aggregated)
	  DodgeRequest      client -> server  (seq: number, dirX: number, dirZ: number) intent only, validated
	  DodgeResult       server -> caller  (seq, ok: boolean, reasonOrTravel: string | number)
	  DodgePerformed    server -> all     (userId, start: Vector3, finish: Vector3, duration) visuals
	  InventoryRequest  client -> server  (request: { action, seq, rev, ... }) intent only; shape validated
	                                      by Shared/Inventory/InventoryRequest, rate limited (P2.2)
	  InventorySync     server -> owner   ({ kind = "full" | "delta" | "result", rev, ... }) authoritative
	                                      inventory/equipment state + per-request results (P2.2)

	Clients only ever send intent (CastRequest). Every server handler validates its arguments.
	Dev-only remotes are NOT here (see DevService).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FOLDER_NAME = "Remotes"

local EVENTS: { [string]: boolean } = {
	CastRequest = true,
	CastRejected = true,
	ProjectileSpawned = true,
	ProjectileEnded = true,
	DamageDealt = true,
	BeamCast = true,
	BeamImpact = true,
	BeamCancel = true,
	EnemyEvents = true,
	EnemySyncRequest = true,
	AllocateAttribute = true,
	AllocateResult = true,
	LevelUp = true,
	DodgeRequest = true,
	DodgeResult = true,
	DodgePerformed = true,
	InventoryRequest = true,
	InventorySync = true,
}

local UNRELIABLE_EVENTS: { [string]: boolean } = {
	EnemySnapshot = true,
}

local Net = {}

function Net.event(name: string): RemoteEvent
	assert(EVENTS[name], "Unknown remote event: " .. name)

	if RunService:IsServer() then
		local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = FOLDER_NAME
			folder.Parent = ReplicatedStorage
		end
		local remote = (folder :: Instance):FindFirstChild(name)
		if not remote then
			remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
		return remote :: RemoteEvent
	end

	return ReplicatedStorage:WaitForChild(FOLDER_NAME):WaitForChild(name) :: RemoteEvent
end

-- UnreliableRemoteEvent: may be dropped or reordered; payload must stay under ~900 bytes.
function Net.unreliableEvent(name: string): UnreliableRemoteEvent
	assert(UNRELIABLE_EVENTS[name], "Unknown unreliable remote event: " .. name)

	if RunService:IsServer() then
		local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = FOLDER_NAME
			folder.Parent = ReplicatedStorage
		end
		local remote = (folder :: Instance):FindFirstChild(name)
		if not remote then
			remote = Instance.new("UnreliableRemoteEvent")
			remote.Name = name
			remote.Parent = folder
		end
		return remote :: UnreliableRemoteEvent
	end

	return ReplicatedStorage:WaitForChild(FOLDER_NAME):WaitForChild(name) :: UnreliableRemoteEvent
end

return Net
