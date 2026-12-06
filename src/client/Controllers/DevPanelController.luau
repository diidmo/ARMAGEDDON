--!strict
--[[
	DevPanelController – STUDIO ONLY.
	Small panel (top-left) with buttons that send whitelisted test commands to DevService.
	M6: the button list scrolls (capped panel height) so it fits small screens.
	Does nothing outside Studio, and nothing if the server did not create the DevCommand remote.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local DevCommands = require(ReplicatedStorage.Shared.DevCommands)
local HUDConfig = require(ReplicatedStorage.Shared.Config.HUD)

local GUI_NAME = "ArmageddonDevPanel"
local BUTTON_HEIGHT, PANEL_WIDTH, PADDING = 24, 190, 6
local PANEL_HEIGHT_SCALE = 0.62 -- fraction of the screen height
local HEADER_HEIGHT = 22
local C = HUDConfig.Colors

local DevPanelController = {}

-- M9: client-local commands (DevCommands entries with client = true), registered by other
-- controllers in their Init (e.g. SettingsController: quality presets, AudioController: test).
local clientHandlers: { [string]: () -> () } = {}

function DevPanelController.SetClientHandler(id: string, handler: () -> ())
	clientHandlers[id] = handler
end

local function build(remote: RemoteEvent): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = GUI_NAME
	gui.ResetOnSpawn = false
	gui.DisplayOrder = 20

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Position = UDim2.fromOffset(12, 64)
	panel.Size = UDim2.new(0, PANEL_WIDTH, PANEL_HEIGHT_SCALE, 0)
	panel.BackgroundColor3 = C.PanelDark
	panel.BackgroundTransparency = 0.15
	panel.BorderSizePixel = 0
	panel.Parent = gui

	local stroke = Instance.new("UIStroke")
	stroke.Color = C.GoldDim
	stroke.Parent = panel
	local padding = Instance.new("UIPadding")
	for _, side in { "PaddingTop", "PaddingBottom", "PaddingLeft", "PaddingRight" } do
		(padding :: any)[side] = UDim.new(0, PADDING)
	end
	padding.Parent = panel

	local header = Instance.new("TextButton")
	header.Name = "Header"
	header.Size = UDim2.new(1, 0, 0, HEADER_HEIGHT)
	header.BackgroundTransparency = 1
	header.FontFace = HUDConfig.Fonts.Numbers
	header.TextSize = 14
	header.TextColor3 = C.Gold
	header.Text = "▼ DEV (Studio only)"
	header.Parent = panel

	local body = Instance.new("ScrollingFrame")
	body.Name = "Body"
	body.Position = UDim2.fromOffset(0, HEADER_HEIGHT + 4)
	body.Size = UDim2.new(1, 0, 1, -(HEADER_HEIGHT + 4))
	body.BackgroundTransparency = 1
	body.BorderSizePixel = 0
	body.ScrollBarThickness = 5
	body.ScrollBarImageColor3 = C.GoldDim
	body.CanvasSize = UDim2.new()
	body.AutomaticCanvasSize = Enum.AutomaticSize.Y
	body.ScrollingDirection = Enum.ScrollingDirection.Y
	body.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 4)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = body

	for index, command in DevCommands do
		local button = Instance.new("TextButton")
		button.Name = command.id
		button.LayoutOrder = index
		button.Size = UDim2.new(1, -8, 0, BUTTON_HEIGHT)
		button.BackgroundColor3 = C.Panel
		button.BorderSizePixel = 0
		button.FontFace = HUDConfig.Fonts.Body
		button.TextSize = 14
		button.TextColor3 = C.Text
		button.Text = command.label
		button.AutoButtonColor = true
		button.Parent = body
		button.Activated:Connect(function()
			if command.client then
				local handler = clientHandlers[command.id]
				if handler then
					handler()
				else
					print("[DevPanel] no client handler for " .. command.id)
				end
			else
				remote:FireServer(command.id)
			end
		end)
	end

	-- Performance readout (client FPS + server enemy simulation numbers).
	local statsLabel = Instance.new("TextLabel")
	statsLabel.Name = "Stats"
	statsLabel.LayoutOrder = #DevCommands + 1
	statsLabel.Size = UDim2.new(1, -8, 0, 0)
	statsLabel.AutomaticSize = Enum.AutomaticSize.Y
	statsLabel.BackgroundTransparency = 1
	statsLabel.FontFace = HUDConfig.Fonts.Body
	statsLabel.TextSize = 13
	statsLabel.TextColor3 = C.TextDim
	statsLabel.TextXAlignment = Enum.TextXAlignment.Left
	statsLabel.TextWrapped = true
	statsLabel.Text = "..."
	statsLabel.Parent = body

	local frames, windowStart = 0, os.clock()
	RunService.RenderStepped:Connect(function()
		frames += 1
		local now = os.clock()
		if now - windowStart < 0.5 then
			return
		end
		local fps = frames / (now - windowStart)
		frames, windowStart = 0, now
		local state = ReplicatedStorage:FindFirstChild("EncounterState")
		local function attr(name: string): any
			return if state then state:GetAttribute(name) or 0 else 0
		end
		statsLabel.Text = string.format(
			"FPS %d\nServer enemies %d\nServer sim %.3f ms/tick\nSnapshots %.1f KB/s (%d pkt/s)",
			math.floor(fps + 0.5),
			attr("DevEnemies"),
			attr("DevSimMs"),
			attr("DevSnapshotKBps"),
			attr("DevPacketsPerSec")
		)
	end)

	local expanded = true
	header.Activated:Connect(function()
		expanded = not expanded
		header.Text = (if expanded then "▼" else "►") .. " DEV (Studio only)"
		body.Visible = expanded
		panel.Size = if expanded
			then UDim2.new(0, PANEL_WIDTH, PANEL_HEIGHT_SCALE, 0)
			else UDim2.fromOffset(PANEL_WIDTH, HEADER_HEIGHT + PADDING * 2)
	end)

	return gui
end

function DevPanelController.Start()
	if not RunService:IsStudio() then
		return
	end
	local folder = ReplicatedStorage:WaitForChild("DevRemotes", 10)
	local remote = folder and folder:FindFirstChild("DevCommand")
	if not remote or not remote:IsA("RemoteEvent") then
		warn("[DevPanelController] DevCommand remote not found; dev panel disabled")
		return
	end

	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild(GUI_NAME)
	if existing then
		existing:Destroy()
	end
	build(remote).Parent = playerGui
end

return DevPanelController
