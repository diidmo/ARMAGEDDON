--!strict
--[[
	MovementController
	Screen-relative WASD movement for the fixed isometric camera.
	- Replaces Roblox's default keyboard controls (which are camera-relative and allow jumping).
	- W always moves "up" on screen; diagonals are normalized (not faster).
	- Movement only: aiming is independent (AimController).
	- Re-applies character setup on every spawn.
	- Ignores movement while typing (Roblox chat or any TextBox), see "Typing / chat" below.

	Note: WalkSpeed is applied on the client in M1. Server-side movement validation
	is planned for M7/M10 (see TECHNICAL_DESIGN.md).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local CameraConfig = require(ReplicatedStorage.Shared.Config.Camera)
local MovementConfig = require(ReplicatedStorage.Shared.Config.Movement)
local IsoMath = require(ReplicatedStorage.Shared.Util.IsoMath)

local RENDER_STEP_NAME = "ArmageddonMovement"
local RENDER_PRIORITY = Enum.RenderPriority.Input.Value + 1

local MovementController = {}

local player = Players.LocalPlayer
local humanoid: Humanoid? = nil
local defaultControls: any = nil

--[[
	Typing / chat
	UserInputService:GetFocusedTextBox() does NOT see Roblox's chat bar (TextChatService lives in
	CoreGui), so polling IsKeyDown alone moved the character while typing in chat (M1 bug).
	Defence in depth:
	  1. A key only counts if it was pressed while NOT captured by a text box / UI (gameProcessed = false).
	  2. While any text box or the chat bar is focused, movement is zero and held keys are cleared.
	  3. Held keys are cleared when a text box gains focus or the game window loses focus.
	A key that was cleared must be pressed again to move, so nothing can get stuck.
]]
local pressedKeys: { [Enum.KeyCode]: boolean } = {}
local chatInputBar: Instance? = nil

local function isChatBarFocused(): boolean
	if not chatInputBar or chatInputBar.Parent == nil then
		chatInputBar = TextChatService:FindFirstChildOfClass("ChatInputBarConfiguration")
	end
	local bar = chatInputBar
	if not bar then
		return false
	end
	local ok, focused = pcall(function()
		return (bar :: any).IsFocused
	end)
	return ok and focused == true
end

local function isTyping(): boolean
	return UserInputService:GetFocusedTextBox() ~= nil or isChatBarFocused()
end

local function onInputBegan(input: InputObject, gameProcessed: boolean)
	if input.UserInputType == Enum.UserInputType.Keyboard and not gameProcessed then
		pressedKeys[input.KeyCode] = true
	end
end

local function onInputEnded(input: InputObject)
	-- Always release, even if the release happened while typing.
	if input.UserInputType == Enum.UserInputType.Keyboard then
		pressedKeys[input.KeyCode] = nil
	end
end

local function clearPressedKeys()
	table.clear(pressedKeys)
end

local function disableDefaultControls()
	if not defaultControls then
		local playerScripts = player:WaitForChild("PlayerScripts")
		local playerModule = playerScripts:WaitForChild("PlayerModule") :: ModuleScript
		defaultControls = (require(playerModule) :: any):GetControls()
	end
	defaultControls:Disable()
end

local function setupCharacter(character: Model)
	local found = character:WaitForChild("Humanoid", 10)
	if not found or not found:IsA("Humanoid") then
		warn("[MovementController] Character has no Humanoid")
		return
	end
	if player.Character ~= character then
		return -- a newer character spawned while we were waiting
	end

	found.WalkSpeed = MovementConfig.WalkSpeed
	if not MovementConfig.JumpEnabled then
		found.UseJumpPower = true
		found.JumpPower = 0
		found:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	end

	humanoid = found
	-- Default controls can re-enable themselves when a character spawns.
	disableDefaultControls()
end

local function isAnyKeyDown(keys: { Enum.KeyCode }): boolean
	for _, key in keys do
		-- IsKeyDown also guards against a missed InputEnded.
		if pressedKeys[key] and UserInputService:IsKeyDown(key) then
			return true
		end
	end
	return false
end

local function onRenderStep()
	local current = humanoid
	if not current or current.Parent ~= player.Character or current.Health <= 0 then
		return
	end

	local right, up = 0, 0
	if isTyping() then
		clearPressedKeys()
	else
		local keys = MovementConfig.Keys
		if isAnyKeyDown(keys.Up) then
			up += 1
		end
		if isAnyKeyDown(keys.Down) then
			up -= 1
		end
		if isAnyKeyDown(keys.Right) then
			right += 1
		end
		if isAnyKeyDown(keys.Left) then
			right -= 1
		end
	end

	local x, z = IsoMath.screenMoveToWorld(right, up, CameraConfig.Yaw)
	current:Move(Vector3.new(x, 0, z), false)
end

function MovementController.Start()
	UserInputService.InputBegan:Connect(onInputBegan)
	UserInputService.InputEnded:Connect(onInputEnded)
	UserInputService.TextBoxFocused:Connect(clearPressedKeys)
	UserInputService.WindowFocusReleased:Connect(clearPressedKeys)
	player.CharacterAdded:Connect(setupCharacter)
	if player.Character then
		task.spawn(setupCharacter, player.Character)
	end
	RunService:BindToRenderStep(RENDER_STEP_NAME, RENDER_PRIORITY, onRenderStep)
end

return MovementController
