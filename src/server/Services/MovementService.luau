--!strict
--[[
	MovementService – server-authoritative dodge and lightweight movement validation (M7).

	Dodge (Space dash):
	  Client sends intent DodgeRequest(seq, dirX, dirZ) and predicts the dash locally.
	  Server validates: rate limit -> sequence -> alive + character -> direction (finite,
	  non-zero, normalized here) -> not already dashing -> charge/cooldown (Util/DodgeMath, small
	  timing tolerance). It then computes the authoritative path: dash distance from the
	  resolved config (never from the client), clamped to the walkable arena square and swept
	  with a Spherecast against solid world geometry (enemies have no server parts, so dashes
	  pass through them; characters and training dummies are ignored). The approved distance is
	  granted to the movement validator, DodgeResult(seq, true, travel) answers the caller
	  and DodgePerformed is broadcast for visuals. No invulnerability, no mana.

	Movement validation (Util/MovementMath "budget", Config/MovementValidation):
	  Every SampleInterval each living character's horizontal displacement is checked against a
	  budget that refills at WalkSpeed × tolerance (capped, absorbs latency bursts) plus approved
	  dash/teleport grants. Long displacements are ray-checked against walls (no tunnelling) and
	  positions far outside the arena are rejected. Only clear violations are corrected (the
	  character is put back at its last valid position); small excesses are tolerated.
	  Grace after (re)spawn and after corrections. Teleport() is the API for server-approved
	  repositioning. Limitations are documented in TECHNICAL_DESIGN.md.
	  M10: non-finite positions are corrected at once; vertical check (Util/MovementMath
	  .checkVertical) – sustained height above the floor (flying; jumping is disabled) or falling
	  below it is corrected. Corrections restore the last valid position, clamped to the arena
	  and to grounded height. This is a deterrent, not an exploit-proof anti-cheat: Roblox gives
	  each client network ownership of its character, so the server only sees the results.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Arena)
local DodgeConfig = require(ReplicatedStorage.Shared.Config.Dodge)
local MovementConfig = require(ReplicatedStorage.Shared.Config.Movement)
local ValidationConfig = require(ReplicatedStorage.Shared.Config.MovementValidation)
local Net = require(ReplicatedStorage.Shared.Net)
local PlayerAttributes = require(ReplicatedStorage.Shared.PlayerAttributes)
local CastMath = require(ReplicatedStorage.Shared.Util.CastMath)
local DodgeMath = require(ReplicatedStorage.Shared.Util.DodgeMath)
local MovementMath = require(ReplicatedStorage.Shared.Util.MovementMath)
local RateLimiter = require(ReplicatedStorage.Shared.Util.RateLimiter)
local InventoryConfig = require(ReplicatedStorage.Shared.Config.Inventory)
local CharacterService = require(script.Parent.CharacterService)

-- Folders that never block dashes or count as walls (targets are not solid for dodging).
local NON_BLOCKING_FOLDERS = { "CombatTargets" }

type PlayerState = {
	lastSeq: number,
	charges: DodgeMath.ChargeState,
	dashUntil: number,
	budget: MovementMath.Budget,
	lastPosition: Vector3?,
	graceUntil: number,
	corrections: number,
	tolerated: number,
	airborne: number, -- M10: consecutive checks above the grounded height
	speedMultiplier: number, -- P2.2: equipment movement speed multiplier last seen
	speedHigh: number, -- P2.2: previous higher multiplier kept during the grace window
	speedGraceUntil: number,
}

local MovementService = {}

local states: { [Player]: PlayerState } = {}
local limiter = RateLimiter.new(DodgeConfig.RequestBurst, DodgeConfig.RequestsPerSecond)
local worldParams = RaycastParams.new()
worldParams.FilterType = Enum.RaycastFilterType.Exclude
worldParams.RespectCanCollide = true

local resultEvent: RemoteEvent
local performedEvent: RemoteEvent
local sampleAccumulator = 0

local VALIDATION: MovementMath.Params = MovementMath.paramsFor(MovementConfig.WalkSpeed, 1, ValidationConfig)

--[[
	P2.2: validation parameters follow the server-resolved movement speed multiplier
	(CharacterService stats from equipment; the client only applies the published value).
	After a DECREASE the previous higher speed stays allowed for MovementSpeedGraceSeconds so
	the client has time to apply the new WalkSpeed (no false corrections).
]]
local paramsCache: { [number]: MovementMath.Params } = { [1] = VALIDATION }

local function paramsForMultiplier(multiplier: number): MovementMath.Params
	local key = math.floor(multiplier * 1000 + 0.5) / 1000
	local cached = paramsCache[key]
	if not cached then
		cached = MovementMath.paramsFor(MovementConfig.WalkSpeed, key, ValidationConfig)
		paramsCache[key] = cached
	end
	return cached
end

local function validationFor(player: Player, state: PlayerState, now: number): MovementMath.Params
	local stats = CharacterService.GetStats(player)
	local multiplier = if stats then stats.movementSpeedMultiplier else 1
	if multiplier ~= state.speedMultiplier then
		if multiplier < state.speedMultiplier then
			state.speedHigh = math.max(state.speedHigh, state.speedMultiplier)
			state.speedGraceUntil = now + InventoryConfig.MovementSpeedGraceSeconds
		end
		state.speedMultiplier = multiplier
	end
	local effective = multiplier
	if now < state.speedGraceUntil then
		effective = math.max(multiplier, state.speedHigh)
	else
		state.speedHigh = multiplier
	end
	return paramsForMultiplier(effective)
end

local function walkableHalf(): number
	return ArenaConfig.Size / 2 - ArenaConfig.WalkableInset
end

-- Dodge parameters for a player. Future dodge modifiers (passives, equipment) plug in here.
local function resolveDodge(_player: Player): DodgeMath.Resolved
	return DodgeMath.resolve(DodgeConfig, nil)
end

local function refreshWorldFilter()
	local ignore: { Instance } = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	for _, name in NON_BLOCKING_FOLDERS do
		local folder = workspace:FindFirstChild(name)
		if folder then
			table.insert(ignore, folder)
		end
	end
	worldParams.FilterDescendantsInstances = ignore
end

local function getRoot(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function horizontalDistance(a: Vector3, b: Vector3): number
	local dx, dz = a.X - b.X, a.Z - b.Z
	return math.sqrt(dx * dx + dz * dz)
end

local function publishDodge(player: Player, state: PlayerState, resolved: DodgeMath.Resolved)
	local now = os.clock()
	local readyAt = DodgeMath.readyAt(state.charges, now, resolved)
	local serverReadyAt = if readyAt > now then workspace:GetServerTimeNow() + (readyAt - now) else 0
	player:SetAttribute(PlayerAttributes.DodgeReadyAt, serverReadyAt)
	player:SetAttribute(PlayerAttributes.DodgeCharges, state.charges.charges)
	player:SetAttribute(PlayerAttributes.DodgeMaxCharges, resolved.maxCharges)
end

--[[
	Authoritative dash path from `start` along (dirX, dirZ): arena clamp, then a sphere sweep
	against solid world geometry. Returns the end position (same height as start).
]]
function MovementService.ComputeDashEnd(start: Vector3, dirX: number, dirZ: number, distance: number): Vector3
	local endX, endZ, travel = DodgeMath.dashEnd(start.X, start.Z, dirX, dirZ, distance, walkableHalf())
	if travel <= 0 then
		return start
	end
	refreshWorldFilter()
	local direction = Vector3.new(dirX, 0, dirZ)
	local hit = workspace:Spherecast(start, DodgeConfig.CollisionRadius, direction * travel, worldParams)
	if hit then
		travel = math.max(0, hit.Distance - DodgeConfig.WallMargin)
		endX, endZ = start.X + dirX * travel, start.Z + dirZ * travel
	end
	return Vector3.new(endX, start.Y, endZ)
end

local function reject(player: Player, seq: number, reason: string)
	resultEvent:FireClient(player, seq, false, reason)
end

local function onDodgeRequest(player: Player, seq: unknown, dirX: unknown, dirZ: unknown)
	if not limiter:allow(player) then
		return
	end
	local state = states[player]
	if not state or not CastMath.isValidCastSeq(seq, state.lastSeq) then
		return
	end
	local sequence = seq :: number
	state.lastSeq = sequence

	local root = getRoot(player)
	if not root or not CharacterService.IsAlive(player) then
		return reject(player, sequence, "Dead")
	end
	local ok, unitX, unitZ = DodgeMath.normalizeDirection(dirX, dirZ)
	if not ok then
		return reject(player, sequence, "InvalidDirection")
	end
	local resolved = resolveDodge(player)
	local now = os.clock()
	if now < state.dashUntil - DodgeConfig.TimingTolerance then
		return reject(player, sequence, "Busy")
	end
	if not DodgeMath.tryConsume(state.charges, now, resolved, DodgeConfig.TimingTolerance) then
		publishDodge(player, state, resolved)
		return reject(player, sequence, "Cooldown")
	end

	local start = root.Position
	local finish = MovementService.ComputeDashEnd(start, unitX, unitZ, resolved.distance)
	state.dashUntil = now + resolved.duration
	MovementMath.grant(
		state.budget,
		horizontalDistance(start, finish) + ValidationConfig.DashMargin,
		now,
		ValidationConfig.GrantSeconds + resolved.duration
	)
	publishDodge(player, state, resolved)
	resultEvent:FireClient(player, sequence, true, horizontalDistance(start, finish))
	performedEvent:FireAllClients(player.UserId, start, finish, resolved.duration)
end

-- Movement validation ----------------------------------------------------------------------------

local function correct(player: Player, state: PlayerState, root: BasePart, reason: string)
	local target = state.lastPosition
	if not target then
		return
	end
	local half = walkableHalf()
	local maxY = ArenaConfig.FloorY + ValidationConfig.VerticalMaxAboveFloor
	local minY = ArenaConfig.FloorY - ValidationConfig.VerticalMaxBelowFloor
	target = Vector3.new(
		math.clamp(target.X, -half, half),
		math.clamp(target.Y, minY + 1, maxY),
		math.clamp(target.Z, -half, half)
	)
	local rotation = root.CFrame - root.CFrame.Position
	root.CFrame = CFrame.new(target) * rotation
	root.AssemblyLinearVelocity = Vector3.zero
	state.lastPosition = target
	state.budget = MovementMath.newBudget(VALIDATION)
	state.airborne = 0
	state.graceUntil = os.clock() + 0.3 -- let the correction replicate
	state.corrections += 1
	if RunService:IsStudio() then
		warn(
			string.format(
				"[MovementService] Corrected %s (%s); corrections: %d",
				player.Name,
				reason,
				state.corrections
			)
		)
	end
end

local function validatePlayer(player: Player, state: PlayerState, dt: number, now: number)
	local root = getRoot(player)
	if not root then
		state.lastPosition = nil
		return
	end
	local position = root.Position
	local last = state.lastPosition
	if not MovementMath.isFinitePosition(position.X, position.Y, position.Z) then
		if last then
			return correct(player, state, root, "non-finite position")
		end
		return
	end
	if not last or now < state.graceUntil or not CharacterService.IsAlive(player) then
		state.lastPosition = position
		state.airborne = 0
		return
	end

	local verticalReason, airborne = MovementMath.checkVertical(
		position.Y,
		ArenaConfig.FloorY,
		ValidationConfig.VerticalMaxAboveFloor,
		ValidationConfig.VerticalMaxBelowFloor,
		state.airborne,
		ValidationConfig.VerticalSamples
	)
	state.airborne = airborne
	if verticalReason then
		return correct(player, state, root, verticalReason)
	end

	if MovementMath.outOfBounds(position.X, position.Z, walkableHalf(), ValidationConfig.BoundsMargin) then
		return correct(player, state, root, "outside arena")
	end

	local displacement = horizontalDistance(position, last)
	if displacement > ValidationConfig.TunnelCheckDistance then
		local from = Vector3.new(last.X, position.Y, last.Z)
		local hit = workspace:Raycast(from, position - from, worldParams)
		if hit then
			return correct(player, state, root, "passed through a wall")
		end
	end

	local params = validationFor(player, state, now)
	local ok, excess = MovementMath.check(state.budget, displacement, dt, now, params)
	if not ok and MovementMath.shouldCorrect(excess, params) then
		return correct(player, state, root, string.format("moved %.1f studs, %.1f over budget", displacement, excess))
	end
	if not ok then
		state.tolerated += 1 -- small excess (latency): accepted
	end
	state.lastPosition = position
end

local function onHeartbeat(dt: number)
	sampleAccumulator += dt
	if sampleAccumulator < ValidationConfig.SampleInterval then
		return
	end
	local step = sampleAccumulator
	sampleAccumulator = 0
	if not ValidationConfig.Enabled then
		return
	end
	refreshWorldFilter()
	local now = os.clock()
	for player, state in states do
		validatePlayer(player, state, step, now)
	end
end

local function onCharacterAdded(player: Player)
	local state = states[player]
	if state then
		state.lastPosition = nil
		state.graceUntil = os.clock() + ValidationConfig.SpawnGrace
		state.budget = MovementMath.newBudget(VALIDATION)
		state.dashUntil = 0
		state.airborne = 0
	end
end

local function onPlayerAdded(player: Player)
	if states[player] then
		return
	end
	local resolved = resolveDodge(player)
	local state: PlayerState = {
		lastSeq = 0,
		charges = DodgeMath.newCharges(resolved),
		dashUntil = 0,
		budget = MovementMath.newBudget(VALIDATION),
		lastPosition = nil,
		graceUntil = os.clock() + ValidationConfig.SpawnGrace,
		corrections = 0,
		tolerated = 0,
		airborne = 0,
		speedMultiplier = 1,
		speedHigh = 1,
		speedGraceUntil = 0,
	}
	states[player] = state
	publishDodge(player, state, resolved)
	player.CharacterAdded:Connect(function()
		onCharacterAdded(player)
	end)
	if player.Character then
		onCharacterAdded(player)
	end
end

function MovementService.Init()
	assert(DodgeConfig.Base.ManaCost == 0, "Dodge must not cost mana (approved M7 rule)")
	resultEvent = Net.event("DodgeResult")
	performedEvent = Net.event("DodgePerformed")
	Net.event("DodgeRequest").OnServerEvent:Connect(onDodgeRequest)
end

function MovementService.Start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
		limiter:remove(player)
	end)
	RunService.Heartbeat:Connect(onHeartbeat)
end

-- Server-approved repositioning (future: portals, encounter transitions). Never corrected.
function MovementService.Teleport(player: Player, cframe: CFrame)
	local root = getRoot(player)
	local state = states[player]
	if not root then
		return
	end
	root.CFrame = cframe
	root.AssemblyLinearVelocity = Vector3.zero
	if state then
		state.lastPosition = cframe.Position
		state.graceUntil = os.clock() + 0.5
		state.airborne = 0
	end
end

-- Studio dev: restores all dodge charges immediately.
function MovementService.ResetDodge(player: Player)
	local state = states[player]
	if not state then
		return
	end
	local resolved = resolveDodge(player)
	state.charges = DodgeMath.newCharges(resolved)
	state.dashUntil = 0
	publishDodge(player, state, resolved)
end

-- Studio diagnostics: corrections and tolerated excesses so far.
function MovementService.GetStats(player: Player): (number, number)
	local state = states[player]
	if not state then
		return 0, 0
	end
	return state.corrections, state.tolerated
end

return MovementService
