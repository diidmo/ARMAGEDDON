--!strict
--[[
	UI keyboard shortcuts (P2.2 input fix). Pure data (KeyCode NAMES, not Enum values, so Lune
	can test it). Documented in docs/TECHNICAL_DESIGN.md (Keyboard shortcuts) and BALANCE.md.

	Every UI toggle key is registered through InputController.BindHotkey, which binds it with
	ContextActionService at `Priority` – above Roblox's default PlayerModule bindings. Do NOT
	listen for these keys with UserInputService.InputBegan + `if gameProcessed then return`:
	keys that another ContextActionService action has bound (Roblox's default camera binds I
	and O for zoom) always arrive with gameProcessed = true, so such a listener never fires.
]]

return table.freeze({
	-- ContextActionService priority (Enum.ContextActionPriority.High = 3000; the default
	-- camera uses Default = 2000).
	Priority = 3000,

	Bindings = table.freeze({
		{ id = "Inventory", key = "I", label = "Inventory" },
		{ id = "Settings", key = "O", label = "Settings" },
		{ id = "CharacterPanel", key = "C", label = "Character sheet" },
		{ id = "DevDashboard", key = "F4", label = "Developer dashboard (Studio only)", studioOnly = true },
	}),

	-- Keys Roblox's default PlayerModule binds with ContextActionService (camera keyboard
	-- input: rotate with the arrow keys, zoom with I / O). Studio diagnostics explain any
	-- conflict with a hotkey; listed here so a regression test can keep them in mind.
	EngineBoundKeys = table.freeze({
		I = "Roblox default camera: zoom in (RbxCameraKeypress)",
		O = "Roblox default camera: zoom out (RbxCameraKeypress)",
		Left = "Roblox default camera: rotate (RbxCameraKeypress)",
		Right = "Roblox default camera: rotate (RbxCameraKeypress)",
	}),

	-- Studio only: print one Output line per hotkey press (handled / ignored + reason).
	LogPressesInStudio = true,
})
