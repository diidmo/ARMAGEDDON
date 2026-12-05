--!strict
--[[
	CharacterService
	Server-authoritative health, mana, regeneration, death and respawn.

	- One ResourcePool per player (src/shared/Util/ResourcePool) is the source of truth.
	- Values are replicated to clients as Player attributes (src/shared/PlayerAttributes).
	- ONE Heartbeat loop regenerates every living player at a fixed tick, so respawning can never
	  create duplicate regeneration loops.
	- Roblox's default health regen is replaced (src/character/Health.server.luau); the Humanoid is
	  only used to play the death and trigger Roblox's normal respawn after Players.RespawnTime.
	- Other server systems (combat from M3) call the public API below. There is deliberately
	  no RemoteEvent that lets clients change resources.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local CharacterConfig = require(ReplicatedStorage.Shared.Config.Character)
local PlayerAttributes = require(ReplicatedStorage.Shared.PlayerAttributes)
local ResourcePool = require(ReplicatedStorage.Shared.Util.ResourcePool)
local PlayerDataService = require(script.Parent.PlayerDataService)

type State = {
	pool: ResourcePool.Pool,
	character: Model?,
	connections: { RBXScriptConnection },
	diedConnection: RBXScriptConnection?,
}

local CharacterService = {}

local states: { [Player]: State } = {}
local regenAccumulator = 0

local function setAttribute(player: Player, name: string, value: any)
	if player:GetAttribute(name) ~= value then
		player:SetAttribute(name, value)
	end
end

local function syncResources(player: Player, state: State)
	local pool = state.pool
	setAttribute(player, PlayerAttributes.Health, pool.health)
	setAttribute(player, PlayerAttributes.MaxHealth, pool.maxHealth)
	setAttribute(player, PlayerAttributes.Mana, pool.mana)
	setAttribute(player, PlayerAttributes.MaxMana, pool.maxMana)
	setAttribute(player, PlayerAttributes.Alive, pool.alive)
end

-- Level / class / XP from the in-memory profile (XP gain arrives in M6).
local function syncProgress(player: Player)
	local character = PlayerDataService.GetActiveCharacter(player)
	if not character then
		return
	end
	setAttribute(player, PlayerAttributes.ClassId, character.classId)
	setAttribute(player, PlayerAttributes.Level, character.level)
	setAttribute(player, PlayerAttributes.Experience, character.experience)
end

local function getHumanoid(character: Model?): Humanoid?
	return if character then character:FindFirstChildOfClass("Humanoid") else nil
end

local function handleDeath(player: Player, state: State)
	ResourcePool.kill(state.pool)
	setAttribute(player, PlayerAttributes.RespawnAt, workspace:GetServerTimeNow() + Players.RespawnTime)
	syncResources(player, state)

	-- Play the Roblox death; CharacterAutoLoads respawns the player after Players.RespawnTime.
	local humanoid = getHumanoid(state.character)
	if humanoid and humanoid.Health > 0 then
		humanoid.Health = 0
	end
end

local function onCharacterAdded(player: Player, state: State, character: Model)
	if state.diedConnection then
		state.diedConnection:Disconnect()
		state.diedConnection = nil
	end
	state.character = character

	ResourcePool.setMax(state.pool, CharacterConfig.BaseMaxHealth, CharacterConfig.BaseMaxMana)
	ResourcePool.revive(state.pool)
	setAttribute(player, PlayerAttributes.RespawnAt, nil)
	syncProgress(player)
	syncResources(player, state)

	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") or state.character ~= character then
		return
	end
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff

	-- Deaths from outside our pool (Reset Character, falling out of the world) still count.
	state.diedConnection = humanoid.Died:Connect(function()
		if state.character == character and state.pool.alive then
			handleDeath(player, state)
		end
	end)
end

local function onPlayerAdded(player: Player)
	if states[player] then
		return
	end
	local state: State = {
		pool = ResourcePool.new(CharacterConfig.BaseMaxHealth, CharacterConfig.BaseMaxMana, false),
		character = nil,
		connections = {},
		diedConnection = nil,
	}
	states[player] = state
	syncProgress(player)
	syncResources(player, state)

	table.insert(
		state.connections,
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, state, character)
		end)
	)
	if player.Character then
		task.spawn(onCharacterAdded, player, state, player.Character)
	end
end

local function onPlayerRemoving(player: Player)
	local state = states[player]
	if not state then
		return
	end
	for _, connection in state.connections do
		connection:Disconnect()
	end
	if state.diedConnection then
		state.diedConnection:Disconnect()
	end
	states[player] = nil
end

local function onHeartbeat(dt: number)
	regenAccumulator += dt
	if regenAccumulator < CharacterConfig.RegenTickInterval then
		return
	end
	local step = regenAccumulator
	regenAccumulator = 0

	for player, state in states do
		if state.pool.alive then
			ResourcePool.regenerate(
				state.pool,
				step,
				CharacterConfig.HealthRegenPerSecond,
				CharacterConfig.ManaRegenPerSecond
			)
			syncResources(player, state)
		end
	end
end

function CharacterService.Init()
	assert(CharacterConfig.BaseMaxHealth > 0, "Config.Character.BaseMaxHealth must be > 0")
	assert(CharacterConfig.BaseMaxMana >= 0, "Config.Character.BaseMaxMana must be >= 0")
	assert(CharacterConfig.RegenTickInterval > 0, "Config.Character.RegenTickInterval must be > 0")
	assert(CharacterConfig.RespawnDelay >= 0, "Config.Character.RespawnDelay must be >= 0")
	Players.RespawnTime = CharacterConfig.RespawnDelay
end

function CharacterService.Start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	RunService.Heartbeat:Connect(onHeartbeat)
end

-- Public server API --------------------------------------------------------------------------

-- Returns damage actually applied. Kills the character when health reaches 0.
function CharacterService.ApplyDamage(player: Player, amount: number): number
	local state = states[player]
	if not state then
		return 0
	end
	local applied, died = ResourcePool.damage(state.pool, amount)
	if died then
		handleDeath(player, state)
	elseif applied > 0 then
		syncResources(player, state)
	end
	return applied
end

function CharacterService.Heal(player: Player, amount: number): number
	local state = states[player]
	if not state then
		return 0
	end
	local applied = ResourcePool.heal(state.pool, amount)
	syncResources(player, state)
	return applied
end

-- Spends mana if alive and enough is available. Returns true on success.
function CharacterService.SpendMana(player: Player, amount: number): boolean
	local state = states[player]
	if not state then
		return false
	end
	local ok = ResourcePool.spendMana(state.pool, amount)
	if ok then
		syncResources(player, state)
	end
	return ok
end

function CharacterService.RestoreMana(player: Player, amount: number): number
	local state = states[player]
	if not state then
		return 0
	end
	local applied = ResourcePool.restoreMana(state.pool, amount)
	syncResources(player, state)
	return applied
end

function CharacterService.Kill(player: Player)
	local state = states[player]
	if state and state.pool.alive then
		handleDeath(player, state)
	end
end

-- Restores full health and mana for a living character.
function CharacterService.RestoreFull(player: Player)
	local state = states[player]
	if state and state.pool.alive then
		ResourcePool.revive(state.pool)
		syncResources(player, state)
	end
end

function CharacterService.IsAlive(player: Player): boolean
	local state = states[player]
	return state ~= nil and state.pool.alive
end

-- Snapshot of the current resources (a copy; modifying it has no effect).
function CharacterService.GetResources(player: Player): ResourcePool.Pool?
	local state = states[player]
	return if state then table.clone(state.pool) else nil
end

return CharacterService
