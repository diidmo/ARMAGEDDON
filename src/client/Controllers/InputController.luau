--!strict
--[[
	InputController – the single owner of raw keyboard/mouse input state.
	Other controllers ask it questions (IsKeyHeld, IsActionHeld, IsTyping) instead of
	listening to UserInputService themselves, so input rules are consistent everywhere.

	Rules (moved here from MovementController's M2 chat fix):
	  1. A key/button only counts if it was pressed while NOT captured by UI or a text box
	     (gameProcessed = false). Clicking HUD buttons or typing never casts or moves.
	  2. While the Roblox chat bar or any TextBox is focused, everything reads as released and
	     held state is cleared.
	  3. Held state is cleared when a text box gains focus or the game window loses focus.
	  4. IsKeyDown / IsMouseButtonPressed are checked too, guarding against a missed release.
	A cleared key or button must be pressed again, so input can never get stuck.
	5. OnKeyPressed(key, callback) (M7): one call per physical press (holding never repeats),
	   with the same rules (ignored when UI captured the key or while typing).
	6. Pointer blockers (P2.2): AddPointerBlocker(fn) – while any blocker returns true (e.g. the
	   pointer is over the inventory window, or an item is being dragged), mouse buttons and
	   the wheel count as captured by UI: right-click never casts Flame of Judgment there.
]]

local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local RENDER_STEP_NAME = "ArmageddonInput"
-- Before MovementController (Input + 1) and SkillController.
local RENDER_PRIORITY = Enum.RenderPriority.Input.Value

-- Mouse actions. Keyboard skill keys (Q/E/R/F) are added with their skills.
local ACTION_BUTTONS: { [string]: Enum.UserInputType } = {
	PrimarySkill = Enum.UserInputType.MouseButton1, -- LMB
	SecondarySkill = Enum.UserInputType.MouseButton2, -- RMB (Flame of Judgment, M5)
}

local InputController = {}

local pressedKeys: { [Enum.KeyCode]: boolean } = {}
local pressedButtons: { [Enum.UserInputType]: boolean } = {}
local chatInputBar: Instance? = nil
local pressCallbacks: { [Enum.KeyCode]: { () -> () } } = {}
local pointerBlockers: { () -> boolean } = {}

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

local function clearAll()
	table.clear(pressedKeys)
	table.clear(pressedButtons)
end

local function isMouseButton(inputType: Enum.UserInputType): boolean
	return inputType == Enum.UserInputType.MouseButton1 or inputType == Enum.UserInputType.MouseButton2
end

local function onInputBegan(input: InputObject, gameProcessed: boolean)
	if gameProcessed then
		return
	end
	if isMouseButton(input.UserInputType) and InputController.IsPointerBlocked() then
		return
	end
	if input.UserInputType == Enum.UserInputType.Keyboard then
		pressedKeys[input.KeyCode] = true
		local callbacks = pressCallbacks[input.KeyCode]
		if callbacks and not InputController.IsTyping() then
			for _, callback in callbacks do
				task.spawn(callback)
			end
		end
	elseif isMouseButton(input.UserInputType) then
		pressedButtons[input.UserInputType] = true
	end
end

local function onInputEnded(input: InputObject)
	-- Always release, even if the release happened over UI or while typing.
	if input.UserInputType == Enum.UserInputType.Keyboard then
		pressedKeys[input.KeyCode] = nil
	elseif isMouseButton(input.UserInputType) then
		pressedButtons[input.UserInputType] = nil
	end
end

function InputController.IsTyping(): boolean
	return UserInputService:GetFocusedTextBox() ~= nil or isChatBarFocused()
end

function InputController.IsKeyHeld(key: Enum.KeyCode): boolean
	return pressedKeys[key] == true and UserInputService:IsKeyDown(key)
end

function InputController.IsActionHeld(action: string): boolean
	local button = ACTION_BUTTONS[action]
	return button ~= nil and pressedButtons[button] == true and UserInputService:IsMouseButtonPressed(button)
end

-- Calls `callback` once per press of `key` (not while typing / when UI captured the key).
function InputController.OnKeyPressed(key: Enum.KeyCode, callback: () -> ())
	local callbacks = pressCallbacks[key]
	if not callbacks then
		callbacks = {}
		pressCallbacks[key] = callbacks
	end
	table.insert(callbacks, callback)
end

-- True while a registered UI (inventory) owns the mouse pointer.
function InputController.IsPointerBlocked(): boolean
	for _, blocker in pointerBlockers do
		if blocker() then
			return true
		end
	end
	return false
end

function InputController.AddPointerBlocker(blocker: () -> boolean)
	table.insert(pointerBlockers, blocker)
end

function InputController.Start()
	UserInputService.InputBegan:Connect(onInputBegan)
	UserInputService.InputEnded:Connect(onInputEnded)
	UserInputService.TextBoxFocused:Connect(clearAll)
	UserInputService.WindowFocusReleased:Connect(clearAll)
	RunService:BindToRenderStep(RENDER_STEP_NAME, RENDER_PRIORITY, function()
		if InputController.IsTyping() then
			clearAll()
		end
	end)
end

return InputController
