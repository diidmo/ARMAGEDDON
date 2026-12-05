--!strict
--[[
	SkillController – turns held skill input into cast requests (client side).

	- Hotbar bindings come from the class definition (Config/Classes) using the ClassId attribute.
	- Holding the bound button casts repeatedly at the skill's cast interval; releasing stops.
	- Local checks (alive, cooldown, mana) only avoid pointless requests – the server decides.
	- Sends CastRequest(skillId, aimPoint, castSeq) and shows a predicted visual immediately.
	- While casting (and briefly after), the character faces the horizontal aim direction;
	  otherwise Humanoid.AutoRotate faces the movement direction as before.
	- Drives the HUD slot: cooldown sweep, "not enough mana / dead" state, refusal flash.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ClassesConfig = require(ReplicatedStorage.Shared.Config.Classes)
local CombatConfig = require(ReplicatedStorage.Shared.Config.Combat)
local SkillsConfig = require(ReplicatedStorage.Shared.Config.Skills)
local Net = require(ReplicatedStorage.Shared.Net)
local PlayerAttributes = require(ReplicatedStorage.Shared.PlayerAttributes)
local CastMath = require(ReplicatedStorage.Shared.Util.CastMath)
local AimController = require(script.Parent.AimController)
local EffectsController = require(script.Parent.EffectsController)
local HUDController = require(script.Parent.HUDController)
local InputController = require(script.Parent.InputController)

local RENDER_STEP_NAME = "ArmageddonSkills"
-- After AimController (Camera + 2) so the aim point is from this frame.
local RENDER_PRIORITY = Enum.RenderPriority.Camera.Value + 3

-- Which input action triggers each hotbar slot.
local SLOT_ACTIONS: { [string]: string } = {
	LMB = "PrimarySkill",
	RMB = "SecondarySkill",
}

local SkillController = {}

local player = Players.LocalPlayer
local castRequest: RemoteEvent? = nil
local castSeq = 0
local nextReadyAt: { [string]: number } = {}
local lastCastAt = -math.huge
local lastRefusalFlash = -math.huge

local function getHotbar(): { [string]: string }
	local classId = player:GetAttribute(PlayerAttributes.ClassId)
	local class = if type(classId) == "string" then ClassesConfig[classId] else nil
	return if class then class.hotbar else {}
end

local function getNumberAttribute(name: string): number
	local value = player:GetAttribute(name)
	return if type(value) == "number" then value else 0
end

local function flashRefusal(slotKey: string, now: number)
	if now - lastRefusalFlash >= CombatConfig.NoManaFlashInterval then
		lastRefusalFlash = now
		HUDController.FlashSlot(slotKey)
	end
end

local function aimDirection(root: BasePart, aim: Vector3?): Vector3
	if aim then
		local dx, dz, distance = CastMath.horizontalDirection(root.Position.X, root.Position.Z, aim.X, aim.Z)
		if dx and dz and distance >= CombatConfig.MinAimDistance then
			return Vector3.new(dx, 0, dz)
		end
	end
	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	return if flat.Magnitude > 1e-3 then flat.Unit else Vector3.new(0, 0, -1)
end

local function tryCast(slotKey: string, skill: SkillsConfig.SkillDefinition, root: BasePart, mana: number, now: number)
	if now < (nextReadyAt[skill.id] or 0) then
		return
	end
	if skill.manaCost > 0 and mana < skill.manaCost then
		flashRefusal(slotKey, now)
		return
	end
	local remote = castRequest
	local aim = AimController.GetAimPoint()
	if not remote or not aim then
		return
	end

	local origin = root.Position + Vector3.new(0, CombatConfig.ProjectileHeightOffset, 0)
	local direction = aimDirection(root, aim)
	local interval = CastMath.castInterval(skill.castTime)

	castSeq += 1
	nextReadyAt[skill.id] = math.max(now, nextReadyAt[skill.id] or 0) + interval
	lastCastAt = now
	remote:FireServer(skill.id, aim, castSeq)

	local spec = skill.projectile
	if spec then
		EffectsController.SpawnPredicted(castSeq, origin, direction, spec.speed, spec.maxDistance, spec.radius)
	end
end

local function updateFacing(humanoid: Humanoid, root: BasePart, facing: boolean)
	if facing then
		humanoid.AutoRotate = false
		local direction = aimDirection(root, AimController.GetAimPoint())
		root.CFrame = CFrame.lookAt(root.Position, root.Position + direction)
	elseif not humanoid.AutoRotate then
		humanoid.AutoRotate = true
	end
end

local function onRenderStep()
	local now = os.clock()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local rootPart = if root and root:IsA("BasePart") then root else nil
	local alive = player:GetAttribute(PlayerAttributes.Alive) == true
		and humanoid ~= nil
		and humanoid.Health > 0
		and rootPart ~= nil
	local mana = getNumberAttribute(PlayerAttributes.Mana)

	local holdingCast = false
	for slotKey, skillId in getHotbar() do
		local skill = SkillsConfig[skillId]
		if skill then
			local interval = CastMath.castInterval(skill.castTime)
			local remaining = math.max(0, (nextReadyAt[skillId] or 0) - now)
			HUDController.SetSlotCooldown(slotKey, remaining / interval)
			HUDController.SetSlotUnavailable(slotKey, not alive or (skill.manaCost > 0 and mana < skill.manaCost))

			local action = SLOT_ACTIONS[slotKey]
			if action and alive and rootPart and InputController.IsActionHeld(action) then
				holdingCast = true
				tryCast(slotKey, skill, rootPart, mana, now)
			end
		end
	end

	if humanoid and rootPart and alive then
		updateFacing(humanoid, rootPart, holdingCast or now - lastCastAt <= CombatConfig.FacingHoldTime)
	end
end

local function onCastRejected(_seq: number, reason: string)
	if reason ~= "NoMana" then
		return
	end
	-- Flash the slot of whichever mana-costing skill is bound (LMB skills cost no mana).
	for slotKey, skillId in getHotbar() do
		local skill = SkillsConfig[skillId]
		if skill and skill.manaCost > 0 then
			flashRefusal(slotKey, os.clock())
		end
	end
end

function SkillController.Start()
	RunService:BindToRenderStep(RENDER_STEP_NAME, RENDER_PRIORITY, onRenderStep)
	task.spawn(function()
		castRequest = Net.event("CastRequest")
		Net.event("CastRejected").OnClientEvent:Connect(onCastRejected)
	end)
end

return SkillController
