--!strict
--[[
	ProgressionService – experience, levels and attribute allocation (M6) [Preliminary formulas].

	Experience (server only):
	  - EnemyService.OnRemoved reports every removal exactly once (a removed enemy can never be
	    removed again), so a kill can never pay out twice.
	  - Only reason "Killed" with info.xpEligible = true pays out. Wave enemies are eligible;
	    dev-spawned demons (unless Config/Debug.DevEnemiesAwardXp) and training dummies (not
	    enemies at all) are not.
	  - Temporary multiplayer rule (Config/Experience.KillCredit = "KillingBlow"): the player
	    whose hit killed the enemy receives the full reward. Party sharing comes later.
	  - Amount: Util/Progression.killExperience (monster level, low-level penalty, rarity).
	  - Death keeps all experience (Config/Experience.DeathPenalty = 0 in the arena).

	Level-up: Progression.addExperience may grant several levels from one reward. Then
	CharacterService.RefreshStats(player, true) recalculates stats and refills health/mana, and
	ONE LevelUp event (userId, newLevel, levelsGained) goes to every client.

	Allocation: AllocateAttribute(attributeId, amount) is rate limited and fully validated by
	Progression.allocate (known attribute, finite positive whole amount ≤ max, enough points).
	The change is atomic; stats update immediately without refilling.

	Grant / level APIs below are the hooks future quest and campaign rewards will call.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local AttributesConfig = require(ReplicatedStorage.Shared.Config.Attributes)
local ExperienceConfig = require(ReplicatedStorage.Shared.Config.Experience)
local Net = require(ReplicatedStorage.Shared.Net)
local Progression = require(ReplicatedStorage.Shared.Util.Progression)
local RateLimiter = require(ReplicatedStorage.Shared.Util.RateLimiter)
local RemoteGuard = require(ReplicatedStorage.Shared.Util.RemoteGuard)
local CharacterService = require(script.Parent.CharacterService)
local EnemyService = require(script.Parent.EnemyService)
local PlayerDataService = require(script.Parent.PlayerDataService)

local ProgressionService = {}

local limiter = RateLimiter.new(AttributesConfig.AllocationRequestBurst, AttributesConfig.AllocationRequestsPerSecond)
local levelUpEvent: RemoteEvent
local allocateResultEvent: RemoteEvent

-- The profile's active character, typed for Util/Progression (same fields).
local function getCharacter(player: Player): Progression.Character?
	return PlayerDataService.GetActiveCharacter(player) :: any
end

local function afterLevelChange(player: Player, levelsGained: number)
	local character = getCharacter(player)
	if levelsGained > 0 and character then
		CharacterService.RefreshStats(player, true)
		levelUpEvent:FireAllClients(player.UserId, character.level, levelsGained)
	else
		CharacterService.RefreshStats(player, false)
	end
end

-- Adds experience (quests/campaign rewards will call this too). Returns levels gained.
function ProgressionService.GrantExperience(player: Player, amount: number): number
	local character = getCharacter(player)
	if not character then
		return 0
	end
	local gained = Progression.addExperience(ExperienceConfig, character, amount)
	afterLevelChange(player, gained)
	return gained
end

-- Exactly enough experience for the next level (keeps current progress into the level).
function ProgressionService.GainLevel(player: Player): number
	local character = getCharacter(player)
	if not character then
		return 0
	end
	local needed = Progression.experienceToNext(ExperienceConfig, character.level) - character.experience
	if needed <= 0 then
		return 0
	end
	return ProgressionService.GrantExperience(player, needed)
end

-- Studio/test: set an exact level. Attributes are reset so earned = allocated + unspent holds.
function ProgressionService.SetLevel(player: Player, level: number)
	local character = getCharacter(player)
	if not character then
		return
	end
	local before = character.level
	Progression.setLevel(ExperienceConfig, character, level)
	local gained = math.max(0, character.level - before)
	afterLevelChange(player, gained)
end

function ProgressionService.ResetAttributes(player: Player)
	local character = getCharacter(player)
	if not character then
		return
	end
	Progression.resetAttributes(ExperienceConfig, character)
	CharacterService.RefreshStats(player, false)
end

function ProgressionService.ResetProgression(player: Player)
	local character = getCharacter(player)
	if not character then
		return
	end
	Progression.resetProgression(ExperienceConfig, character)
	CharacterService.RefreshStats(player, true)
end

local function onEnemyRemoved(_id: number, _tag: string, reason: string, info: EnemyService.RemovedInfo)
	local killer = info.killer
	local hasKiller = killer ~= nil and killer.Parent == Players
	if not killer or not Progression.isRewardableRemoval(reason, info.xpEligible, hasKiller) then
		return
	end
	local character = getCharacter(killer)
	if not character then
		return
	end
	-- M8: bosses carry an experience multiplier (The Gatekeeper ×10); normal enemies 1.
	local amount = Progression.killExperience(
		ExperienceConfig,
		character.level,
		info.level,
		"Normal",
		0,
		info.experienceMultiplier
	)
	if amount > 0 then
		ProgressionService.GrantExperience(killer, amount)
	end
end

local function onAllocate(player: Player, attributeId: unknown, amount: unknown)
	if not limiter:allow(player) then
		return
	end
	-- M10: cheap shape checks before any lookup (oversized ids are rejected unread).
	if not RemoteGuard.isShortString(attributeId, AttributesConfig.MaxAttributeIdLength) then
		allocateResultEvent:FireClient(player, false, "InvalidAttribute")
		return
	end
	local character = getCharacter(player)
	if not character then
		allocateResultEvent:FireClient(player, false, "NoProfile")
		return
	end
	local ok, reason = Progression.allocate(character, attributeId, amount, AttributesConfig.MaxPointsPerRequest)
	if ok then
		CharacterService.RefreshStats(player, false)
	end
	allocateResultEvent:FireClient(player, ok, reason)
end

function ProgressionService.Init()
	levelUpEvent = Net.event("LevelUp")
	allocateResultEvent = Net.event("AllocateResult")
	Net.event("AllocateAttribute").OnServerEvent:Connect(onAllocate)
	EnemyService.OnRemoved(onEnemyRemoved)
end

function ProgressionService.Start()
	Players.PlayerRemoving:Connect(function(player)
		limiter:remove(player)
	end)
end

return ProgressionService
