--!strict
--[[
	DevPanelController – STUDIO ONLY developer dashboard (P2.1 redesign of the M2 dev panel).

	A draggable window (UIKit) with eight tabs (Shared/DevCommands.Tabs), a search box that
	finds commands across every tab, collapsible sections, dropdowns for value choices, number
	inputs with presets, tooltips (command descriptions), visible feedback for every command,
	a live status bar, minimize and close. Open / close: the "DEV" button (top-left) or F4.

	Server commands go through the Studio-only DevCommand remote with at most one argument
	(validated by the server with DevCommands.check). Client commands run handlers registered
	with SetClientHandler. Other Studio-only controllers add custom sections to a tab with
	RegisterPanel (Item Inspector → Items & Equipment, Audio Mixer → Audio Mixer).
	Does nothing outside Studio, and nothing if the server did not create the DevCommand remote.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local DevCommands = require(ReplicatedStorage.Shared.DevCommands)
local UIKit = require(script.Parent.Parent.UI.UIKit)

local Theme = UIKit.Theme
local C = Theme.Colors
local SP = Theme.Spacing
local SZ = Theme.Size

local GUI_NAME = "ArmageddonDevDashboard"
local LAUNCHER_NAME = "ArmageddonDevLauncher"
local TOGGLE_KEY = Enum.KeyCode.F4
local WIDTH, HEIGHT = 900, 620
local STATUS_HEIGHT = 28

export type PanelContext = {
	feedback: (text: string, kind: string?) -> (),
	run: (id: string, arg: any) -> (),
}
type Panel = { tab: string, title: string, order: number, build: (Frame, PanelContext) -> () }

local DevPanelController = {}

local clientHandlers: { [string]: (any) -> () } = {}
local panels: { Panel } = {}
local window: UIKit.Window? = nil

-- Client-local commands (DevCommands entries with client = true). The handler receives the
-- command's argument (dropdown option) when it has one.
function DevPanelController.SetClientHandler(id: string, handler: (any) -> ())
	clientHandlers[id] = handler
end

-- Custom dashboard sections (call in Init).
function DevPanelController.RegisterPanel(tab: string, title: string, order: number, build: (Frame, PanelContext) -> ())
	assert(table.find(DevCommands.Tabs, tab) ~= nil, "DevPanelController: unknown tab " .. tab)
	table.insert(panels, { tab = tab, title = title, order = order, build = build })
end

function DevPanelController.Toggle()
	local current = window
	if current then
		current.toggle()
	end
end

local function build(remote: RemoteEvent)
	local statusLabel: TextLabel
	local liveLabel: TextLabel
	local win: UIKit.Window

	local function feedback(text: string, kind: string?)
		local color = if kind == "error" then C.Danger elseif kind == "success" then C.Success else C.Text
		statusLabel.Text = text
		statusLabel.TextColor3 = color
		UIKit.toast(win.frame, text, kind)
	end

	local function describe(command: DevCommands.DevCommand, arg: any): string
		if arg == nil then
			return command.label
		end
		local labels = command.arg and command.arg.labels
		return command.label .. ": " .. ((labels and labels[arg]) or tostring(arg))
	end

	local function runCommand(command: DevCommands.DevCommand, arg: any)
		if command.client then
			local handler = clientHandlers[command.id]
			if handler then
				handler(arg)
				feedback("✓ " .. describe(command, arg), "success")
			else
				feedback("No client handler for " .. command.id, "error")
			end
		else
			remote:FireServer(command.id, arg)
			feedback("▶ " .. describe(command, arg) .. " – sent (result in Output)", "info")
		end
	end

	local context: PanelContext = {
		feedback = feedback,
		run = function(id: string, arg: any)
			local command = DevCommands.ById[id]
			if command then
				runCommand(command, arg)
			end
		end,
	}

	local searchBox: TextBox
	win = UIKit.window({
		name = GUI_NAME,
		title = "Developer Dashboard",
		subtitle = "Studio only · never available in a published game",
		width = WIDTH,
		height = HEIGHT,
		displayOrder = Theme.DisplayOrder.DevDashboard,
		anchor = Vector2.new(0, 0.5),
		position = UDim2.new(0, 70, 0.5, 0),
		minimizable = true,
		headerExtra = function(controls: Frame)
			searchBox = UIKit.textInput(controls, "Search commands…", UDim.new(0, 240))
			searchBox.LayoutOrder = 1
		end,
	})
	window = win

	-- Layout: sidebar | content, status bar at the bottom.
	local sidebar = UIKit.new("Frame", {
		BackgroundColor3 = C.Sidebar,
		BorderSizePixel = 0,
		Size = UDim2.new(0, SZ.SidebarWidth, 1, -STATUS_HEIGHT),
	}, win.body)
	UIKit.padding(sidebar, SP.M, SP.S)
	UIKit.list(sidebar, false, 2)
	local content = UIKit.new("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(SZ.SidebarWidth, 0),
		Size = UDim2.new(1, -SZ.SidebarWidth, 1, -STATUS_HEIGHT),
	}, win.body)
	UIKit.padding(content, SP.L)
	local status = UIKit.new("Frame", {
		BackgroundColor3 = C.Sidebar,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 0, 1, -STATUS_HEIGHT),
		Size = UDim2.new(1, 0, 0, STATUS_HEIGHT),
	}, win.body)
	UIKit.padding(status, 0, SP.L)
	statusLabel = UIKit.label(status, "Ready.", {
		size = Theme.TextSize.Small,
		color = C.TextMuted,
		width = UDim.new(0.6, 0),
		height = STATUS_HEIGHT,
	})
	liveLabel = UIKit.label(status, "", {
		size = Theme.TextSize.Small,
		color = C.TextFaint,
		width = UDim.new(0.4, 0),
		height = STATUS_HEIGHT,
		align = Enum.TextXAlignment.Right,
	})
	liveLabel.Position = UDim2.new(0.6, 0, 0, 0)

	-- Command controls -----------------------------------------------------------------------
	local function buildCommandList(parent: Frame, list: { DevCommands.DevCommand })
		local buttons = {}
		local others = {}
		for _, command in list do
			table.insert(if command.arg then others else buttons, command)
		end
		if #buttons > 0 then
			local grid = UIKit.new("Frame", {
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				LayoutOrder = 1,
			}, parent)
			UIKit.new("UIGridLayout", {
				CellSize = UDim2.new(0.333, -SP.S, 0, SZ.ControlHeight),
				CellPadding = UDim2.fromOffset(SP.S, SP.S),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}, grid)
			for index, command in buttons do
				UIKit.button(grid, command.label, {
					order = index,
					tooltip = command.description,
					onClick = function()
						runCommand(command, nil)
					end,
				})
			end
		end
		for index, command in others do
			local spec = command.arg :: DevCommands.ArgSpec
			local control = UIKit.row(parent, command.label, command.description, 10 + index)
			if spec.kind == "option" then
				UIKit.dropdown(control, {
					options = spec.options :: { any },
					labels = spec.labels,
					placeholder = "Choose…",
					width = UDim.new(1, 0),
					onChange = function(option)
						runCommand(command, option)
					end,
				})
			else
				local input = UIKit.numberInput(control, {
					min = spec.min :: number,
					max = spec.max :: number,
					value = spec.default or (spec.min :: number),
					width = UDim.new(0, 60),
				})
				for presetIndex, preset in spec.presets or {} do
					local chip = UIKit.button(control, tostring(preset), {
						variant = "ghost",
						width = UDim.new(0, 40),
						order = presetIndex,
						tooltip = "Set " .. tostring(preset),
						onClick = function()
							input.set(preset)
						end,
					})
					chip.TextSize = Theme.TextSize.Small
				end
				local runButton = UIKit.button(control, "Run", {
					variant = "primary",
					width = UDim.new(0, 56),
					order = 50,
					onClick = function()
						runCommand(command, input.get())
					end,
				})
				runButton.LayoutOrder = 50
			end
		end
	end

	-- Groups commands of one tab by section, keeping definition order.
	local function sectionsOf(
		tab: string,
		filter: ((DevCommands.DevCommand) -> boolean)?
	): { { name: string, list: { any } } }
		local order = {}
		local byName = {}
		for _, command in DevCommands.List do
			if command.tab == tab and (filter == nil or filter(command)) then
				if not byName[command.section] then
					byName[command.section] = {}
					table.insert(order, command.section)
				end
				table.insert(byName[command.section], command)
			end
		end
		local out = {}
		for _, name in order do
			table.insert(out, { name = name, list = byName[name] })
		end
		return out
	end

	-- Tabs -----------------------------------------------------------------------------------
	local pages: { [string]: ScrollingFrame } = {}
	local tabButtons: { [string]: TextButton } = {}
	local currentTab = DevCommands.Tabs[1]
	local searchPage = UIKit.scroll(content)
	searchPage.Visible = false

	local function showTab(tab: string)
		currentTab = tab
		for name, page in pages do
			page.Visible = name == tab and searchBox.Text == ""
		end
		for name, button in tabButtons do
			local active = name == tab
			button.BackgroundColor3 = if active then C.SurfaceRaised else C.Sidebar
			button.TextColor3 = if active then C.GoldBright else C.TextMuted
			button.FontFace = if active then Theme.Fonts.Strong else Theme.Fonts.Body
			local bar = button:FindFirstChild("ActiveBar") :: Frame?
			if bar then
				bar.Visible = active
			end
		end
	end

	for index, tab in DevCommands.Tabs do
		local button = UIKit.new("TextButton", {
			LayoutOrder = index,
			Size = UDim2.new(1, 0, 0, 34),
			BackgroundColor3 = C.Sidebar,
			BorderSizePixel = 0,
			AutoButtonColor = false,
			TextSize = Theme.TextSize.Body,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = "    " .. tab,
		}, sidebar)
		UIKit.corner(button, Theme.Radius.S)
		UIKit.new("Frame", {
			Name = "ActiveBar",
			BackgroundColor3 = C.Gold,
			BorderSizePixel = 0,
			Size = UDim2.new(0, 3, 0.6, 0),
			Position = UDim2.new(0, 2, 0.2, 0),
			Visible = false,
		}, button)
		button.MouseEnter:Connect(function()
			if currentTab ~= tab then
				button.BackgroundColor3 = C.Surface
			end
		end)
		button.MouseLeave:Connect(function()
			if currentTab ~= tab then
				button.BackgroundColor3 = C.Sidebar
			end
		end)
		button.Activated:Connect(function()
			searchBox.Text = ""
			showTab(tab)
		end)
		tabButtons[tab] = button

		local page = UIKit.scroll(content)
		page.Visible = false
		pages[tab] = page
		local order = 0
		table.sort(panels, function(a, b)
			return a.order < b.order
		end)
		for _, panel in panels do
			if panel.tab == tab then
				order += 1
				local section = UIKit.section(page, panel.title, { order = order })
				local ok, err = pcall(panel.build, section, context)
				if not ok then
					UIKit.label(section, "Panel failed: " .. tostring(err), { color = C.Danger, wrap = true })
				end
			end
		end
		for _, group in sectionsOf(tab) do
			order += 1
			local section = UIKit.section(page, group.name, { order = order })
			buildCommandList(section, group.list)
		end
		if order == 0 then
			UIKit.label(page, "No tools in this tab yet.", { color = C.TextMuted })
		end
	end

	-- Search ---------------------------------------------------------------------------------
	local function renderSearch(query: string)
		for _, child in searchPage:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
		local count = 0
		for tabIndex, tab in DevCommands.Tabs do
			for sectionIndex, group in
				sectionsOf(tab, function(command)
					return DevCommands.matches(command, query)
				end)
			do
				count += #group.list
				local section = UIKit.section(searchPage, tab .. "  ›  " .. group.name, {
					order = tabIndex * 100 + sectionIndex,
				})
				buildCommandList(section, group.list)
			end
		end
		if count == 0 then
			UIKit.label(searchPage, "No commands match “" .. query .. "”.", { color = C.TextMuted })
		end
	end
	local searchToken = 0
	searchBox:GetPropertyChangedSignal("Text"):Connect(function()
		searchToken += 1
		local token = searchToken
		task.delay(0.15, function()
			if token ~= searchToken then
				return
			end
			local query = searchBox.Text
			searchPage.Visible = query ~= ""
			if query ~= "" then
				renderSearch(query)
			end
			showTab(currentTab)
		end)
	end)

	showTab(currentTab)

	-- Launcher (visible while the dashboard is closed or minimized).
	local launcherGui = UIKit.screen(LAUNCHER_NAME, Theme.DisplayOrder.DevDashboard)
	local launcher = UIKit.button(launcherGui, "DEV", {
		variant = "secondary",
		width = UDim.new(0, 52),
		height = 28,
		tooltip = "Developer dashboard (F4) – Studio only",
		onClick = DevPanelController.Toggle,
	})
	launcher.Position = UDim2.fromOffset(12, 64)
	launcher.FontFace = Theme.Fonts.Strong
	launcher.TextColor3 = C.Gold

	-- Live readout (client FPS + server numbers published on EncounterState).
	local frames, windowStart = 0, os.clock()
	RunService.RenderStepped:Connect(function()
		frames += 1
		local now = os.clock()
		if now - windowStart < 0.5 then
			return
		end
		local fps = frames / (now - windowStart)
		frames, windowStart = 0, now
		if not win.isVisible() then
			return
		end
		local state = ReplicatedStorage:FindFirstChild("EncounterState")
		local function attr(name: string): any
			return if state then state:GetAttribute(name) or 0 else 0
		end
		liveLabel.Text = string.format(
			"FPS %d · enemies %d · sim %.2f ms · snapshots %.1f KB/s",
			math.floor(fps + 0.5),
			attr("DevEnemies"),
			attr("DevSimMs"),
			attr("DevSnapshotKBps")
		)
	end)
end

function DevPanelController.Start()
	if not RunService:IsStudio() then
		return
	end
	local folder = ReplicatedStorage:WaitForChild("DevRemotes", 10)
	local remote = folder and folder:FindFirstChild("DevCommand")
	if not remote or not remote:IsA("RemoteEvent") then
		warn("[DevPanelController] DevCommand remote not found; developer dashboard disabled")
		return
	end
	build(remote)
	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if not gameProcessed and input.KeyCode == TOGGLE_KEY then
			DevPanelController.Toggle()
		end
	end)
end

return DevPanelController
