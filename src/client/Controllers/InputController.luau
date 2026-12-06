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
	7. UI hotkeys (P2.2 input fix): BindHotkey(id, callback) for the toggle keys in
	   Config/Hotkeys (I inventory, O settings, C character sheet, F4 dashboard). They are bound
	   with ContextActionService at Hotkeys.Priority, NOT read from UserInputService.InputBegan:
	   keys that another ContextActionService action binds (Roblox's default camera binds I and
	   O for zoom) reach InputBegan with gameProcessed = true, so a "return if gameProcessed"
	   listener never sees them – the cause of "I / O do nothing". Ignored while typing
	   (TextBox or chat focus). Studio: every press and decision is recorded (and logged) for
	   the diagnostics panel; conflicting bindings are reported at startup.
]]

local ContextActionService = game:GetService("ContextActionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local UserInputService = game:GetService("UserInputService")

local HotkeysConfig = require(ReplicatedStorage.Shared.Config.Hotkeys)
local HotkeyRules = require(ReplicatedStorage.Shared.Util.HotkeyRules)

local HOTKEY_ACTION_PREFIX = "ArmageddonHotkey_"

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

export type HotkeyStatus = {
	id: string,
	key: string,
	label: string,
	bound: boolean,
	presses: number,
	lastResult: string?,
	lastAt: number?,
	error: string?,
}
local hotkeyStatus: { [string]: HotkeyStatus } = {}
local hotkeyOrder: { string } = {}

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

local function hotkeyDefinition(id: string): any
	for _, binding in HotkeysConfig.Bindings do
		if binding.id == id then
			return binding
		end
	end
	return nil
end

local function statusFor(id: string, definition: any): HotkeyStatus
	local status = hotkeyStatus[id]
	if not status then
		status = {
			id = id,
			key = if definition then definition.key else "?",
			label = if definition then definition.label else id,
			bound = false,
			presses = 0,
		}
		hotkeyStatus[id] = status
		table.insert(hotkeyOrder, id)
	end
	return status
end

--[[
	Binds the Config/Hotkeys key of `id` to `callback` (one call per press, never while typing).
	Returns false (and records why) if the id or key is unknown.
]]
function InputController.BindHotkey(id: string, callback: () -> ()): boolean
	local definition = hotkeyDefinition(id)
	local status = statusFor(id, definition)
	local keyCode = definition and (Enum.KeyCode :: any)[definition.key]
	if not definition or not keyCode then
		status.error = "unknown hotkey id or key name"
		warn("[InputController] cannot bind hotkey " .. id .. ": " .. status.error)
		return false
	end
	local function handler(_: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
		local decision = HotkeyRules.decide(state.Name, InputController.IsTyping())
		if decision == "IgnoredState" then
			return Enum.ContextActionResult.Sink -- release of a handled key: keep it ours
		end
		status.presses += 1
		status.lastResult = decision
		status.lastAt = os.clock()
		if RunService:IsStudio() and HotkeysConfig.LogPressesInStudio then
			print(string.format("[Input] %s → %s: %s", definition.key, id, HotkeyRules.Reasons[decision]))
		end
		if decision ~= "Handled" then
			return Enum.ContextActionResult.Pass
		end
		local ok, err = pcall(callback)
		if not ok then
			status.lastResult = "Error"
			status.error = tostring(err)
			warn(string.format("[InputController] hotkey %s (%s) failed: %s", id, definition.key, tostring(err)))
		end
		return Enum.ContextActionResult.Sink
	end
	ContextActionService:BindActionAtPriority(
		HOTKEY_ACTION_PREFIX .. id,
		handler,
		false,
		HotkeysConfig.Priority,
		keyCode
	)
	status.bound = true
	status.error = nil
	return true
end

-- Hotkey diagnostics (bound?, presses received, last decision), in binding order.
function InputController.GetHotkeyStatus(): { HotkeyStatus }
	local list = {}
	for _, id in hotkeyOrder do
		table.insert(list, table.clone(hotkeyStatus[id]))
	end
	return list
end

-- Other ContextActionService actions that bind a hotkey key (e.g. Roblox's camera on I / O).
function InputController.GetHotkeyConflicts(): { HotkeyRules.Conflict }
	local bound = {}
	local ok, infos = pcall(function()
		return ContextActionService:GetAllBoundActionInfo()
	end)
	if not ok or type(infos) ~= "table" then
		return {}
	end
	for action, info in infos :: any do
		local keys = {}
		for _, inputType in (info.inputTypes or {}) :: any do
			if typeof(inputType) == "EnumItem" then
				table.insert(keys, inputType.Name)
			end
		end
		bound[action] = { keys = keys, priority = info.priorityLevel }
	end
	return HotkeyRules.conflicts(bound, HotkeysConfig.Bindings, HOTKEY_ACTION_PREFIX)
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
