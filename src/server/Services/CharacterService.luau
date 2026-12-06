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
	- M6: maximum life/mana and regeneration come from Util/CharacterStats (level + attributes),
	  the single derived-stat calculation. RefreshStats() recalculates after a level-up or an
	  attribute change: maxima change, CURRENT values keep their absolute amount (clamped), and
	  only a level-up refills. This service also publishes progression (level, XP, points,
	  attributes, derived stats) as Player attributes for the HUD and character panel.
	- M7: each living character is registered in Combat/TargetRegistry (faction "Players") so
	  enemy projectiles hit players through the same swept-collision path as player projectiles.
	  Positions are updated every Heartbeat; the target is removed on respawn/leave.
	- P2.2: equipment enters through ONE stats provider (InventoryService.SetStatsProvider ->
	  CharacterService.SetStatsProvider): bonus attributes + global item totals of ACTIVE
	  equipment, recomputed from scratch on every RefreshStats (equip/unequip, level-up,
	  attribute change, respawn) – never per frame, so bonuses can never accumulate.
	  Equipment changes keep the absolute current life/mana (clamped), never refill.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local HttpService = game:GetService("HttpService")

local AttributesConfig = require(ReplicatedStorage.Shared.Config.Attributes)
local CharacterConfig = require(ReplicatedStorage.Shared.Config.Character)
local InventoryConfig = require(ReplicatedStorage.Shared.Config.Inventory)
local ItemStatsConfig = require(ReplicatedStorage.Shared.Config.Items.Stats)
local ExperienceConfig = require(ReplicatedStorage.Shared.Config.Experience)
local PlayerAttributes = require(ReplicatedStorage.Shared.PlayerAttributes)
local CharacterStats = require(ReplicatedStorage.Shared.Util.CharacterStats)
local Progression = require(ReplicatedStorage.Shared.Util.Progression)
local ResourcePool = require(ReplicatedStorage.Shared.Util.ResourcePool)
local TargetRegistry = require(script.Parent.Parent.Combat.TargetRegistry)
local PlayerDataService = require(script.Parent.PlayerDataService)

local PLAYER_TARGET_RADIUS = 1.2 -- studs (body cylinder for enemy projectiles)
local PLAYER_TARGET_HEIGHT = 5.5

local STAT_CONFIG: CharacterStats.StatConfig = {
	Attributes = AttributesConfig,
	Character = CharacterConfig,
	ItemStats = ItemStatsConfig,
	Inventory = InventoryConfig,
}

-- P2.2: equipment contribution for a player (set by InventoryService).
export type EquipmentContribution = {
	attributes: { [string]: number }, -- bonus attribute points from active equipment
	totals: { [string]: any }, -- global item stat accumulators (functional + reserved)
	reserved: { [string]: number }, -- reserved stats (display only), stat -> total
}
local statsProvider: ((Player) -> EquipmentContribution?)? = nil
local contributions: { [Player]: EquipmentContribution } = {}

type State = {
	pool: ResourcePool.Pool,
	stats: CharacterStats.Stats,
	character: Model?,
	connections: { RBXScriptConnection },
	diedConnection: RBXScriptConnection?,
	targetId: number?, -- TargetRegistry id of the current character (M7)
	root: BasePart?,
	invulnerable: boolean, -- M10: Studio benchmarks only (never set outside Studio)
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

local function computeStats(player: Player): CharacterStats.Stats
	local character = PlayerDataService.GetActiveCharacter(player)
	local input = if character then character else { level = 1, attributes = {} }
	local equipment = if statsProvider and character then statsProvider(player) else nil
	if equipment then
		contributions[player] = equipment
		return CharacterStats.compute(STAT_CONFIG, input, equipment.attributes, equipment.totals)
	end
	contributions[player] = nil
	-- Same functional fields (resistances 0, speed ×1) without equipment.
	return CharacterStats.compute(STAT_CONFIG, input, nil, {})
end

-- Level, XP, points, attributes and derived stats from the in-memory profile.
local function syncProgress(player: Player, state: State?)
	local character = PlayerDataService.GetActiveCharacter(player)
	if not character then
		return
	end
	setAttribute(player, PlayerAttributes.ClassId, character.classId)
	setAttribute(player, PlayerAttributes.Level, character.level)
	setAttribute(player, PlayerAttributes.MaxLevel, ExperienceConfig.MaxLevel)
	setAttribute(player, PlayerAttributes.Experience, character.experience)
	setAttribute(
		player,
		PlayerAttributes.ExperienceToNext,
		Progression.experienceToNext(ExperienceConfig, character.level)
	)
	setAttribute(player, PlayerAttributes.UnspentAttributePoints, character.unspentAttributePoints)
	setAttribute(player, PlayerAttributes.UnspentSkillPoints, character.unspentSkillPoints)
	for attributeId, attributeName in PlayerAttributes.Attributes do
		setAttribute(player, attributeName, character.attributes[attributeId] or 0)
	end
	if state then
		for statKey, attributeName in PlayerAttributes.Stats do
			setAttribute(player, attributeName, (state.stats :: any)[statKey])
		end
	end
	local equipment = contributions[player]
	for attributeId, attributeName in PlayerAttributes.BonusAttributes do
		setAttribute(player, attributeName, if equipment then equipment.attributes[attributeId] or 0 else 0)
	end
	local reserved = if equipment then equipment.reserved else {}
	local ok, encoded = pcall(HttpService.JSONEncode, HttpService, reserved)
	setAttribute(player, PlayerAttributes.ReservedItemStats, if ok then encoded else "{}")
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

local function unregisterTarget(state: State)
	if state.targetId then
		TargetRegistry.unregister(state.targetId)
		state.targetId = nil
	end
	state.root = nil
end

-- Registers the character as a "Players" target (hit by enemy projectiles).
local function registerTarget(player: Player, state: State, character: Model)
	unregisterTarget(state)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if not root or not root:IsA("BasePart") or state.character ~= character then
		return
	end
	local id = TargetRegistry.allocateId()
	local target: TargetRegistry.Target = {
		id = id,
		faction = TargetRegistry.Factions.Players,
		radius = PLAYER_TARGET_RADIUS,
		height = PLAYER_TARGET_HEIGHT,
		getPosition = function()
			return root.Position
		end,
		isAlive = function()
			return state.pool.alive and state.character == character and root.Parent ~= nil
		end,
		applyDamage = function(info)
			local applied = CharacterService.ApplyDamage(player, info.amount)
			return { applied = applied, killed = not state.pool.alive }
		end,
	}
	TargetRegistry.register(target)
	state.targetId = id
	state.root = root
end

local function onCharacterAdded(player: Player, state: State, character: Model)
	if state.diedConnection then
		state.diedConnection:Disconnect()
		state.diedConnection = nil
	end
	unregisterTarget(state)
	state.character = character

	state.stats = computeStats(player)
	ResourcePool.setMax(state.pool, state.stats.maxLife, state.stats.maxMana)
	ResourcePool.revive(state.pool)
	setAttribute(player, PlayerAttributes.RespawnAt, nil)
	syncProgress(player, state)
	syncResources(player, state)

	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") or state.character ~= character then
		return
	end
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	task.spawn(registerTarget, player, state, character)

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
	local stats = computeStats(player)
	local state: State = {
		pool = ResourcePool.new(stats.maxLife, stats.maxMana, false),
		stats = stats,
		character = nil,
		connections = {},
		diedConnection = nil,
		targetId = nil,
		root = nil,
		invulnerable = false,
	}
	states[player] = state
	syncProgress(player, state)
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
	unregisterTarget(state)
	states[player] = nil
	contributions[player] = nil
end

local function onHeartbeat(dt: number)
	-- Player targets follow their characters every frame (enemy projectile accuracy).
	for _, state in states do
		local root = state.root
		if state.targetId and root then
			local position = root.Position
			TargetRegistry.updatePosition(state.targetId, position.X, position.Z)
		end
	end

	regenAccumulator += dt
	if regenAccumulator < CharacterConfig.RegenTickInterval then
		return
	end
	local step = regenAccumulator
	regenAccumulator = 0

	for player, state in states do
		if state.pool.alive then
			ResourcePool.regenerate(state.pool, step, state.stats.lifeRegen, state.stats.manaRegen)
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
	if not state or state.invulnerable then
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

-- M10 Studio benchmarks: damage to this player is ignored while enabled. No effect outside Studio.
function CharacterService.SetInvulnerable(player: Player, enabled: boolean)
	local state = states[player]
	if state then
		state.invulnerable = enabled and RunService:IsStudio()
	end
end

function CharacterService.IsAlive(player: Player): boolean
	local state = states[player]
	return state ~= nil and state.pool.alive
end

--[[
	Recalculates derived stats after a level/attribute change and republishes progression.
	refill = true (level-up): restore health and mana to the new maxima, if alive.
	refill = false (attribute allocation/reset): keep the absolute current values, clamped.
]]
function CharacterService.RefreshStats(player: Player, refill: boolean)
	local state = states[player]
	if not state then
		return
	end
	state.stats = computeStats(player)
	ResourcePool.setMax(state.pool, state.stats.maxLife, state.stats.maxMana)
	if refill and state.pool.alive then
		ResourcePool.revive(state.pool)
	end
	syncProgress(player, state)
	syncResources(player, state)
end

-- P2.2: InventoryService registers the equipment contribution provider (one source).
function CharacterService.SetStatsProvider(provider: (Player) -> EquipmentContribution?)
	statsProvider = provider
end

-- P2.2: last equipment contribution used for the player's stats (Studio diagnostics).
function CharacterService.GetEquipmentContribution(player: Player): EquipmentContribution?
	return contributions[player]
end

-- Current derived stats (a copy).
function CharacterService.GetStats(player: Player): CharacterStats.Stats?
	local state = states[player]
	return if state then table.clone(state.stats) else nil
end

-- Snapshot of the current resources (a copy; modifying it has no effect).
function CharacterService.GetResources(player: Player): ResourcePool.Pool?
	local state = states[player]
	return if state then table.clone(state.pool) else nil
end

return CharacterService
