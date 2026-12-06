--!strict
--[[
	UIKit – reusable ARMAGEDDON UI components (P2.1 design system). Client only.
	All colours, fonts, spacing and sizes come from Shared/Config/UITheme (design tokens);
	pure maths (slider snapping, number parsing, scaling) from Shared/Util/UIMath.

	Components:
	  screen(name, displayOrder)          ScreenGui (IgnoreGuiInset, no reset on spawn)
	  window(opts)                        draggable window: title, subtitle, minimize, close,
	                                      viewport-based UIScale
	  label, button, iconButton           text and buttons (primary / secondary / ghost / danger)
	  tooltip(object, text)               shared hover tooltip per ScreenGui
	  toggle, slider, numberInput,        input controls (each returns { set, get } handles)
	  textInput, dropdown, segmented
	  section(parent, title, opts)        collapsible card section
	  row(parent, label, description)     labelled setting row with a right-hand control area
	  scroll(parent)                      vertical scrolling list (auto canvas)
	  toast(gui, text, kind)              transient feedback notice
	Popups (dropdown lists) and tooltips live in the ScreenGui root above windows, so they are
	never clipped by scrolling frames.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local Theme = require(ReplicatedStorage.Shared.Config.UITheme)
local UIMath = require(ReplicatedStorage.Shared.Util.UIMath)

local C = Theme.Colors
local F = Theme.Fonts
local TS = Theme.TextSize
local SP = Theme.Spacing
local R = Theme.Radius
local SZ = Theme.Size
local M = Theme.Motion

local UIKit = {}
UIKit.Theme = Theme

local POPUP_Z = 50
local TOOLTIP_Z = 100

-- Helpers -------------------------------------------------------------------------------------

local function new(className: string, props: { [string]: any }, parent: Instance?): any
	local object = Instance.new(className) :: any
	for key, value in props do
		object[key] = value
	end
	if parent then
		object.Parent = parent
	end
	return object
end
UIKit.new = new

function UIKit.corner(object: Instance, radius: number?): UICorner
	return new("UICorner", { CornerRadius = UDim.new(0, radius or R.M) }, object)
end

function UIKit.stroke(object: Instance, color: Color3?, transparency: number?, thickness: number?): UIStroke
	return new("UIStroke", {
		Color = color or C.Border,
		Transparency = transparency or 0,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, object)
end

function UIKit.padding(object: Instance, all: number, horizontal: number?): UIPadding
	return new("UIPadding", {
		PaddingTop = UDim.new(0, all),
		PaddingBottom = UDim.new(0, all),
		PaddingLeft = UDim.new(0, horizontal or all),
		PaddingRight = UDim.new(0, horizontal or all),
	}, object)
end

function UIKit.list(object: Instance, horizontal: boolean?, gap: number?): UIListLayout
	return new("UIListLayout", {
		FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical,
		Padding = UDim.new(0, gap or SP.S),
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = if horizontal then Enum.VerticalAlignment.Center else Enum.VerticalAlignment.Top,
	}, object)
end

function UIKit.tween(object: Instance, props: { [string]: any }, seconds: number?)
	TweenService:Create(object, TweenInfo.new(seconds or M.Fast, Enum.EasingStyle.Quad), props):Play()
end

local function screenGuiOf(object: Instance): ScreenGui?
	local gui = object:FindFirstAncestorWhichIsA("ScreenGui")
	if gui then
		return gui
	end
	return if object:IsA("ScreenGui") then object else nil
end

-- Screen --------------------------------------------------------------------------------------

function UIKit.screen(name: string, displayOrder: number): ScreenGui
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local old = playerGui:FindFirstChild(name)
	if old then
		old:Destroy()
	end
	return new("ScreenGui", {
		Name = name,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = displayOrder,
	}, playerGui)
end

-- Keeps a UIScale in step with the viewport height.
function UIKit.autoScale(object: Instance): UIScale
	local scale = new("UIScale", {}, object)
	local function update()
		local camera = workspace.CurrentCamera
		local height = if camera then camera.ViewportSize.Y else Theme.ReferenceHeight
		scale.Scale = UIMath.screenScale(height, Theme.ReferenceHeight, Theme.MinScale, Theme.MaxScale)
	end
	update()
	local camera = workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
	end
	return scale
end

-- Text and buttons ----------------------------------------------------------------------------

export type LabelOpts = {
	size: number?,
	color: Color3?,
	font: Font?,
	align: Enum.TextXAlignment?,
	wrap: boolean?,
	height: number?,
	width: UDim?,
	order: number?,
}

function UIKit.label(parent: Instance, text: string, opts: LabelOpts?): TextLabel
	local o: LabelOpts = opts or {}
	local wrap = o.wrap == true
	return new("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(o.width or UDim.new(1, 0), UDim.new(0, o.height or (if wrap then 0 else SZ.ControlHeight))),
		AutomaticSize = if wrap then Enum.AutomaticSize.Y else Enum.AutomaticSize.None,
		FontFace = o.font or F.Body,
		TextSize = o.size or TS.Body,
		TextColor3 = o.color or C.Text,
		TextXAlignment = o.align or Enum.TextXAlignment.Left,
		TextYAlignment = if wrap then Enum.TextYAlignment.Top else Enum.TextYAlignment.Center,
		TextWrapped = wrap,
		TextTruncate = if wrap then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd,
		RichText = true,
		Text = text,
		LayoutOrder = o.order or 0,
	}, parent)
end

local VARIANTS = {
	primary = { bg = C.Gold, hover = C.GoldBright, text = C.TextOnAccent, stroke = C.Gold },
	secondary = { bg = C.SurfaceRaised, hover = C.SurfaceHover, text = C.Text, stroke = C.Border },
	ghost = { bg = C.Surface, hover = C.SurfaceRaised, text = C.TextMuted, stroke = C.Surface },
	danger = { bg = Color3.fromRGB(70, 28, 26), hover = Color3.fromRGB(96, 36, 32), text = C.Text, stroke = C.Danger },
}

export type ButtonOpts = {
	variant: string?,
	width: UDim?,
	height: number?,
	onClick: (() -> ())?,
	tooltip: string?,
	order: number?,
	textSize: number?,
}

function UIKit.button(parent: Instance, text: string, opts: ButtonOpts?): TextButton
	local o: ButtonOpts = opts or {}
	local style = VARIANTS[o.variant or "secondary"] or VARIANTS.secondary
	local button = new("TextButton", {
		Size = UDim2.new(o.width or UDim.new(1, 0), UDim.new(0, o.height or SZ.ControlHeight)),
		BackgroundColor3 = style.bg,
		AutoButtonColor = false,
		BorderSizePixel = 0,
		FontFace = F.Heading,
		TextSize = o.textSize or TS.Body,
		TextColor3 = style.text,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Text = text,
		LayoutOrder = o.order or 0,
	}, parent)
	UIKit.corner(button, R.S)
	local stroke = UIKit.stroke(button, style.stroke, 0.2)
	button.MouseEnter:Connect(function()
		UIKit.tween(button, { BackgroundColor3 = style.hover })
		stroke.Color = C.BorderStrong
	end)
	button.MouseLeave:Connect(function()
		UIKit.tween(button, { BackgroundColor3 = style.bg })
		stroke.Color = style.stroke
	end)
	button.MouseButton1Down:Connect(function()
		UIKit.tween(button, { BackgroundColor3 = C.SurfacePressed })
	end)
	button.MouseButton1Up:Connect(function()
		UIKit.tween(button, { BackgroundColor3 = style.hover })
	end)
	local onClick = o.onClick
	if onClick then
		button.Activated:Connect(onClick)
	end
	if o.tooltip then
		UIKit.tooltip(button, o.tooltip)
	end
	return button
end

function UIKit.iconButton(parent: Instance, glyph: string, tooltip: string?, onClick: (() -> ())?): TextButton
	local button = UIKit.button(parent, glyph, {
		variant = "ghost",
		width = UDim.new(0, SZ.IconButton),
		height = SZ.IconButton,
		onClick = onClick,
		tooltip = tooltip,
		textSize = 16,
	})
	button.FontFace = F.Strong
	return button
end

-- Tooltip (one per ScreenGui) -------------------------------------------------------------------

local tooltipToken = 0

local function tooltipFrame(gui: ScreenGui): (Frame, TextLabel)
	local existing = gui:FindFirstChild("UIKitTooltip")
	if existing then
		return existing :: Frame, (existing :: any).Text
	end
	local frame = new("Frame", {
		Name = "UIKitTooltip",
		BackgroundColor3 = C.Window,
		BorderSizePixel = 0,
		AutomaticSize = Enum.AutomaticSize.XY,
		Visible = false,
		ZIndex = TOOLTIP_Z,
	}, gui)
	UIKit.corner(frame, R.S)
	UIKit.stroke(frame, C.BorderStrong)
	UIKit.padding(frame, SP.S, SP.M)
	new("UISizeConstraint", { MaxSize = Vector2.new(320, math.huge) }, frame)
	local text = new("TextLabel", {
		Name = "Text",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.new(),
		FontFace = F.Body,
		TextSize = TS.Small,
		TextColor3 = C.Text,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = TOOLTIP_Z,
	}, frame)
	new("UISizeConstraint", { MaxSize = Vector2.new(300, math.huge) }, text)
	return frame, text
end

function UIKit.tooltip(object: GuiObject, text: string)
	object.MouseEnter:Connect(function()
		local gui = screenGuiOf(object)
		if not gui then
			return
		end
		tooltipToken += 1
		local token = tooltipToken
		task.delay(0.35, function()
			if token ~= tooltipToken or not object.Parent then
				return
			end
			local frame, label = tooltipFrame(gui)
			label.Text = text
			local mouse = UserInputService:GetMouseLocation()
			frame.Position = UDim2.fromOffset(mouse.X + 14, mouse.Y + 18)
			frame.Visible = true
		end)
	end)
	object.MouseLeave:Connect(function()
		tooltipToken += 1
		local gui = screenGuiOf(object)
		local frame = gui and gui:FindFirstChild("UIKitTooltip")
		if frame then
			(frame :: Frame).Visible = false
		end
	end)
end

-- Controls ------------------------------------------------------------------------------------

export type Handle = { frame: GuiObject, set: (any) -> (), get: () -> any }

function UIKit.toggle(parent: Instance, value: boolean, onChange: (boolean) -> ()): Handle
	local current = value
	local track = new("TextButton", {
		Size = UDim2.fromOffset(SZ.ToggleWidth, SZ.ToggleHeight),
		BackgroundColor3 = C.Track,
		AutoButtonColor = false,
		Text = "",
		BorderSizePixel = 0,
	}, parent)
	UIKit.corner(track, SZ.ToggleHeight // 2)
	UIKit.stroke(track, C.Border, 0.3)
	local knob = new("Frame", {
		Size = UDim2.fromOffset(SZ.ToggleHeight - 6, SZ.ToggleHeight - 6),
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundColor3 = C.Text,
		BorderSizePixel = 0,
	}, track)
	UIKit.corner(knob, SZ.ToggleHeight)
	local function render(animate: boolean)
		local x = if current then SZ.ToggleWidth - SZ.ToggleHeight + 3 else 3
		local props = { Position = UDim2.new(0, x, 0.5, 0) }
		local color = if current then C.Gold else C.Track
		if animate then
			UIKit.tween(knob, props, M.Normal)
			UIKit.tween(track, { BackgroundColor3 = color }, M.Normal)
		else
			knob.Position = props.Position
			track.BackgroundColor3 = color
		end
	end
	render(false)
	track.Activated:Connect(function()
		current = not current
		render(true)
		onChange(current)
	end)
	return {
		frame = track,
		set = function(v: any)
			current = v == true
			render(false)
		end,
		get = function(): any
			return current
		end,
	}
end

export type SliderOpts = {
	min: number,
	max: number,
	step: number,
	value: number,
	format: ((number) -> string)?,
	onChange: (number) -> (),
	width: UDim?,
}

function UIKit.slider(parent: Instance, opts: SliderOpts): Handle
	local current = UIMath.snap(opts.value, opts.min, opts.max, opts.step)
	local format = opts.format or UIMath.percentText
	local frame = new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(opts.width or UDim.new(1, 0), UDim.new(0, SZ.ControlHeight)),
	}, parent)
	local track = new("TextButton", {
		Text = "",
		AutoButtonColor = false,
		BackgroundColor3 = C.Track,
		BorderSizePixel = 0,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 0, 0.5, 0),
		Size = UDim2.new(1, -60, 0, SZ.SliderTrack),
	}, frame)
	UIKit.corner(track, SZ.SliderTrack)
	local fill = new("Frame", { BackgroundColor3 = C.Gold, BorderSizePixel = 0, Size = UDim2.fromScale(0, 1) }, track)
	UIKit.corner(fill, SZ.SliderTrack)
	local knob = new("Frame", {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(SZ.SliderKnob, SZ.SliderKnob),
		BackgroundColor3 = C.GoldBright,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, track)
	UIKit.corner(knob, SZ.SliderKnob)
	UIKit.stroke(knob, C.Window, 0, 2)
	local valueLabel = new("TextLabel", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.new(0, 52, 1, 0),
		FontFace = F.Strong,
		TextSize = TS.Body,
		TextColor3 = C.Text,
		TextXAlignment = Enum.TextXAlignment.Right,
	}, frame)
	local function render()
		local fraction = UIMath.valueToFraction(current, opts.min, opts.max)
		fill.Size = UDim2.fromScale(fraction, 1)
		knob.Position = UDim2.fromScale(fraction, 0.5)
		valueLabel.Text = format(current)
	end
	render()
	local dragging = false
	local function updateFromX(x: number)
		local fraction = (x - track.AbsolutePosition.X) / math.max(1, track.AbsoluteSize.X)
		local value = UIMath.fractionToValue(fraction, opts.min, opts.max, opts.step)
		if value ~= current then
			current = value
			render()
			opts.onChange(current)
		end
	end
	track.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = true
			updateFromX(input.Position.X)
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if dragging and input.UserInputType == Enum.UserInputType.MouseMovement then
			updateFromX(input.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = false
		end
	end)
	return {
		frame = frame,
		set = function(v: any)
			current = UIMath.snap(v, opts.min, opts.max, opts.step)
			render()
		end,
		get = function(): any
			return current
		end,
	}
end

local function inputBox(parent: Instance, width: UDim, placeholder: string): TextBox
	local box = new("TextBox", {
		Size = UDim2.new(width, UDim.new(0, SZ.ControlHeight)),
		BackgroundColor3 = C.SurfacePressed,
		BorderSizePixel = 0,
		ClearTextOnFocus = false,
		FontFace = F.Body,
		TextSize = TS.Body,
		TextColor3 = C.Text,
		PlaceholderText = placeholder,
		PlaceholderColor3 = C.TextFaint,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	}, parent)
	UIKit.corner(box, R.S)
	local stroke = UIKit.stroke(box, C.Border, 0.2)
	UIKit.padding(box, 0, SP.M)
	box.Focused:Connect(function()
		stroke.Color = C.Gold
	end)
	box.FocusLost:Connect(function()
		stroke.Color = C.Border
	end)
	return box
end

export type NumberOpts = { min: number, max: number, value: number, width: UDim?, onChange: ((number) -> ())? }

function UIKit.numberInput(parent: Instance, opts: NumberOpts): Handle
	local current = opts.value
	local box = inputBox(parent, opts.width or UDim.new(0, 70), tostring(opts.min) .. "–" .. tostring(opts.max))
	box.TextXAlignment = Enum.TextXAlignment.Center
	box.Text = tostring(current)
	box.FocusLost:Connect(function()
		local parsed = UIMath.parseWhole(box.Text, opts.min, opts.max)
		if parsed then
			current = parsed
			local onChange = opts.onChange
			if onChange then
				onChange(current)
			end
		end
		box.Text = tostring(current)
	end)
	return {
		frame = box,
		set = function(v: any)
			current = UIMath.clamp(math.floor(v), opts.min, opts.max)
			box.Text = tostring(current)
		end,
		get = function(): any
			-- read typed text even before focus is lost
			local parsed = UIMath.parseWhole(box.Text, opts.min, opts.max)
			return parsed or current
		end,
	}
end

function UIKit.textInput(parent: Instance, placeholder: string, width: UDim?, onChanged: ((string) -> ())?): TextBox
	local box = inputBox(parent, width or UDim.new(1, 0), placeholder)
	if onChanged then
		box:GetPropertyChangedSignal("Text"):Connect(function()
			onChanged(box.Text)
		end)
	end
	return box
end

-- Dropdown --------------------------------------------------------------------------------------

export type DropdownOpts = {
	options: { any },
	labels: { [any]: string }?,
	selected: any?,
	placeholder: string?,
	width: UDim?,
	onChange: (any) -> (),
}

local MAX_VISIBLE_OPTIONS = 9

function UIKit.dropdown(parent: Instance, opts: DropdownOpts): Handle & { setOptions: ({ any }, any?) -> () }
	local options = opts.options
	local selected = opts.selected
	local function text(option: any): string
		if option == nil then
			return opts.placeholder or "Select…"
		end
		return (opts.labels and opts.labels[option]) or tostring(option)
	end
	local button = UIKit.button(parent, "", { width = opts.width or UDim.new(1, 0) })
	button.TextXAlignment = Enum.TextXAlignment.Left
	UIKit.padding(button, 0, SP.M)
	local arrow = new("TextLabel", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.fromOffset(14, 14),
		FontFace = F.Strong,
		TextSize = 12,
		TextColor3 = C.Gold,
		Text = "▾",
	}, button)
	local function render()
		button.Text = text(selected)
		button.TextColor3 = if selected == nil then C.TextMuted else C.Text
	end
	render()

	local function close(gui: ScreenGui)
		local popup = gui:FindFirstChild("UIKitPopup")
		if popup then
			popup:Destroy()
		end
		local blocker = gui:FindFirstChild("UIKitBlocker")
		if blocker then
			blocker:Destroy()
		end
		arrow.Text = "▾"
	end

	button.Activated:Connect(function()
		local gui = screenGuiOf(button)
		if not gui then
			return
		end
		if gui:FindFirstChild("UIKitPopup") then
			close(gui)
			return
		end
		arrow.Text = "▴"
		local scale = button.AbsoluteSize.Y / SZ.ControlHeight
		local itemHeight = math.floor(SZ.ControlHeight * scale)
		local visible = math.min(#options, MAX_VISIBLE_OPTIONS)
		local height = visible * itemHeight + 8
		local camera = workspace.CurrentCamera
		local screenHeight = if camera then camera.ViewportSize.Y else 1080
		local y = button.AbsolutePosition.Y + button.AbsoluteSize.Y + 2
		if y + height > screenHeight - 8 then
			y = button.AbsolutePosition.Y - height - 2
		end
		local blocker = new("TextButton", {
			Name = "UIKitBlocker",
			BackgroundTransparency = 1,
			Active = true,
			Text = "",
			Size = UDim2.fromScale(1, 1),
			ZIndex = POPUP_Z - 1,
		}, gui)
		blocker.Activated:Connect(function()
			close(gui)
		end)
		local popup = new("ScrollingFrame", {
			Name = "UIKitPopup",
			Position = UDim2.fromOffset(button.AbsolutePosition.X, y),
			Size = UDim2.fromOffset(button.AbsoluteSize.X, height),
			BackgroundColor3 = C.Window,
			BorderSizePixel = 0,
			ScrollBarThickness = 4,
			ScrollBarImageColor3 = C.Bronze,
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			ZIndex = POPUP_Z,
		}, gui)
		UIKit.corner(popup, R.S)
		UIKit.stroke(popup, C.BorderStrong)
		UIKit.padding(popup, 4)
		UIKit.list(popup, false, 0)
		for index, option in options do
			local item = new("TextButton", {
				LayoutOrder = index,
				Size = UDim2.new(1, 0, 0, itemHeight),
				BackgroundColor3 = if option == selected then C.SurfaceRaised else C.Window,
				BackgroundTransparency = 0,
				BorderSizePixel = 0,
				AutoButtonColor = false,
				FontFace = if option == selected then F.Strong else F.Body,
				TextSize = math.floor(TS.Body * scale),
				TextColor3 = if option == selected then C.GoldBright else C.Text,
				TextXAlignment = Enum.TextXAlignment.Left,
				Text = "   " .. text(option),
				ZIndex = POPUP_Z,
			}, popup)
			UIKit.corner(item, R.S)
			item.MouseEnter:Connect(function()
				item.BackgroundColor3 = C.SurfaceHover
			end)
			item.MouseLeave:Connect(function()
				item.BackgroundColor3 = if option == selected then C.SurfaceRaised else C.Window
			end)
			item.Activated:Connect(function()
				selected = option
				render()
				close(gui)
				opts.onChange(option)
			end)
		end
	end)

	return {
		frame = button,
		set = function(v: any)
			selected = v
			render()
		end,
		get = function(): any
			return selected
		end,
		setOptions = function(list: { any }, keep: any?)
			options = list
			selected = keep
			render()
		end,
	}
end

-- Segmented control (small fixed option sets, e.g. Low / Medium / High).
function UIKit.segmented(parent: Instance, options: { string }, selected: string, onChange: (string) -> ()): Handle
	local current = selected
	local frame = new("Frame", {
		BackgroundColor3 = C.SurfacePressed,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, SZ.ControlHeight),
	}, parent)
	UIKit.corner(frame, R.S)
	UIKit.stroke(frame, C.Border, 0.2)
	UIKit.padding(frame, 2)
	UIKit.list(frame, true, 2)
	local buttons: { [string]: TextButton } = {}
	local function render()
		for name, button in buttons do
			local active = name == current
			button.BackgroundColor3 = if active then C.Gold else C.SurfacePressed
			button.TextColor3 = if active then C.TextOnAccent else C.TextMuted
			button.FontFace = if active then F.Strong else F.Body
		end
	end
	for index, name in options do
		local button = new("TextButton", {
			LayoutOrder = index,
			Size = UDim2.new(1 / #options, -2, 1, 0),
			BorderSizePixel = 0,
			AutoButtonColor = false,
			TextSize = TS.Body,
			Text = name,
		}, frame)
		UIKit.corner(button, R.S)
		buttons[name] = button
		button.Activated:Connect(function()
			if current ~= name then
				current = name
				render()
				onChange(name)
			end
		end)
	end
	render()
	return {
		frame = frame,
		set = function(v: any)
			current = v
			render()
		end,
		get = function(): any
			return current
		end,
	}
end

-- Layout --------------------------------------------------------------------------------------

export type SectionOpts = { collapsed: boolean?, description: string?, order: number? }

-- Collapsible card. Returns the content frame (vertical list) and the outer card.
function UIKit.section(parent: Instance, title: string, opts: SectionOpts?): (Frame, Frame)
	local o: SectionOpts = opts or {}
	local card = new("Frame", {
		BackgroundColor3 = C.Surface,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = o.order or 0,
	}, parent)
	UIKit.corner(card, R.M)
	UIKit.stroke(card, C.Border, 0.4)
	UIKit.list(card, false, 0)
	local header = new("TextButton", {
		Size = UDim2.new(1, 0, 0, 32),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = 1,
	}, card)
	UIKit.padding(header, 0, SP.M)
	local arrow = new("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 14, 1, 0),
		FontFace = F.Strong,
		TextSize = 12,
		TextColor3 = C.Gold,
		Text = "▾",
	}, header)
	new("TextLabel", {
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(20, 0),
		Size = UDim2.new(1, -20, 1, 0),
		FontFace = F.Heading,
		TextSize = TS.Heading,
		TextColor3 = C.GoldBright,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = string.upper(title),
	}, header)
	local content = new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 2,
	}, card)
	new("UIPadding", {
		PaddingLeft = UDim.new(0, SP.M),
		PaddingRight = UDim.new(0, SP.M),
		PaddingBottom = UDim.new(0, SP.M),
	}, content)
	UIKit.list(content, false, SP.S)
	if o.description then
		UIKit.label(content, o.description, { size = TS.Small, color = C.TextMuted, wrap = true, order = -1 })
	end
	local collapsed = o.collapsed == true
	local function render()
		content.Visible = not collapsed
		arrow.Text = if collapsed then "▸" else "▾"
	end
	render()
	header.Activated:Connect(function()
		collapsed = not collapsed
		render()
	end)
	return content, card
end

-- Labelled row: label (left 45%) + control area (right 55%). Returns the control area.
function UIKit.row(parent: Instance, labelText: string, description: string?, order: number?): Frame
	local row = new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, SZ.RowHeight),
		LayoutOrder = order or 0,
	}, parent)
	local left = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(0.45, -SP.M, 1, 0) }, row)
	local title = UIKit.label(left, labelText, { height = if description then 18 else SZ.RowHeight })
	if description then
		title.Position = UDim2.fromOffset(0, 0)
		local sub = UIKit.label(left, description, { size = TS.Small, color = C.TextMuted, height = 16 })
		sub.Position = UDim2.fromOffset(0, 18)
	end
	local control = new("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0.45, 0, 0, 0),
		Size = UDim2.new(0.55, 0, 1, 0),
	}, row)
	new("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, SP.S),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, control)
	return control
end

function UIKit.scroll(parent: Instance, gap: number?): ScrollingFrame
	local frame = new("ScrollingFrame", {
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 5,
		ScrollBarImageColor3 = C.Bronze,
		VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar,
	}, parent)
	UIKit.list(frame, false, gap or SP.M)
	new("UIPadding", { PaddingRight = UDim.new(0, SP.S), PaddingBottom = UDim.new(0, SP.M) }, frame)
	return frame
end

-- Window --------------------------------------------------------------------------------------

export type WindowOpts = {
	name: string,
	title: string,
	subtitle: string?,
	width: number,
	height: number,
	displayOrder: number,
	anchor: Vector2?,
	position: UDim2?,
	minimizable: boolean?,
	onClose: (() -> ())?,
	headerExtra: ((Frame) -> ())?, -- adds controls (e.g. a search box) to the header
}

export type Window = {
	gui: ScreenGui,
	frame: Frame,
	header: Frame,
	body: Frame,
	setVisible: (boolean) -> (),
	isVisible: () -> boolean,
	toggle: () -> (),
	setMinimized: (boolean) -> (),
}

function UIKit.window(opts: WindowOpts): Window
	local gui = UIKit.screen(opts.name, opts.displayOrder)
	local frame = new("Frame", {
		Name = "Window",
		AnchorPoint = opts.anchor or Vector2.new(0.5, 0.5),
		Position = opts.position or UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(opts.width, opts.height),
		BackgroundColor3 = C.Window,
		BorderSizePixel = 0,
		Visible = false,
		Active = true, -- sinks clicks: using a window never casts skills
	}, gui)
	UIKit.corner(frame, R.L)
	UIKit.stroke(frame, C.BorderStrong, 0.25)
	new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(C.WindowTop, C.Window),
	}, frame)
	UIKit.autoScale(frame)

	local header = new("Frame", {
		Name = "Header",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, SZ.HeaderHeight),
	}, frame)
	UIKit.padding(header, 0, SP.L)
	new("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.new(0, 260, 1, if opts.subtitle then -12 else 0),
		FontFace = F.Title,
		TextSize = TS.Title,
		TextColor3 = C.Gold,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = opts.title,
	}, header)
	if opts.subtitle then
		new("TextLabel", {
			BackgroundTransparency = 1,
			Position = UDim2.new(0, 0, 1, -16),
			Size = UDim2.new(0, 260, 0, 14),
			FontFace = F.Body,
			TextSize = TS.Small,
			TextColor3 = C.TextFaint,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = opts.subtitle,
		}, header)
	end
	local controls = new("Frame", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, 0, 0.5, 0),
		Size = UDim2.new(0, 520, 0, SZ.IconButton),
	}, header)
	local controlsLayout = UIKit.list(controls, true, SP.S)
	controlsLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	local headerExtra = opts.headerExtra
	if headerExtra then
		headerExtra(controls)
	end
	new("Frame", {
		BackgroundColor3 = C.Border,
		BorderSizePixel = 0,
		Position = UDim2.new(0, 0, 0, SZ.HeaderHeight),
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundTransparency = 0.3,
	}, frame)

	local body = new("Frame", {
		Name = "Body",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, SZ.HeaderHeight + 1),
		Size = UDim2.new(1, 0, 1, -(SZ.HeaderHeight + 1)),
		ClipsDescendants = true,
	}, frame)

	local minimized = false
	local function setMinimized(value: boolean)
		minimized = value
		body.Visible = not value
		frame.Size = if value
			then UDim2.fromOffset(opts.width, SZ.HeaderHeight)
			else UDim2.fromOffset(opts.width, opts.height)
	end
	local function closePopups()
		for _, name in { "UIKitPopup", "UIKitBlocker" } do
			local child = gui:FindFirstChild(name)
			if child then
				child:Destroy()
			end
		end
		local tooltip = gui:FindFirstChild("UIKitTooltip")
		if tooltip then
			(tooltip :: Frame).Visible = false
		end
	end
	local window: Window
	local function setVisible(value: boolean)
		frame.Visible = value
		if not value then
			closePopups()
			local onClose = opts.onClose
			if onClose then
				onClose()
			end
		end
	end
	if opts.minimizable then
		local minimize = UIKit.iconButton(controls, "–", "Minimize", function()
			closePopups()
			setMinimized(not minimized)
		end)
		minimize.LayoutOrder = 98
	end
	local close = UIKit.iconButton(controls, "×", "Close", function()
		setVisible(false)
	end)
	close.LayoutOrder = 99
	close.TextSize = 20

	-- Drag by the header.
	local dragStart: Vector2? = nil
	local startPosition = frame.Position
	header.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragStart = Vector2.new(input.Position.X, input.Position.Y)
			startPosition = frame.Position
			closePopups()
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		local start = dragStart
		if start and input.UserInputType == Enum.UserInputType.MouseMovement then
			local delta = Vector2.new(input.Position.X, input.Position.Y) - start
			frame.Position = UDim2.new(
				startPosition.X.Scale,
				startPosition.X.Offset + delta.X,
				startPosition.Y.Scale,
				startPosition.Y.Offset + delta.Y
			)
		end
	end)
	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragStart = nil
		end
	end)

	window = {
		gui = gui,
		frame = frame,
		header = controls,
		body = body,
		setVisible = setVisible,
		isVisible = function(): boolean
			return frame.Visible
		end,
		toggle = function()
			setVisible(not frame.Visible)
		end,
		setMinimized = setMinimized,
	}
	return window
end

-- Feedback ------------------------------------------------------------------------------------

local TOAST_COLORS = { info = C.Info, success = C.Success, warning = C.Warning, error = C.Danger }

-- Transient notice at the bottom centre of `host` (a window frame or ScreenGui).
function UIKit.toast(host: Instance, text: string, kind: string?)
	local color = TOAST_COLORS[kind or "info"] or C.Info
	local existing = host:FindFirstChild("UIKitToast")
	if existing then
		existing:Destroy()
	end
	local toast = new("Frame", {
		Name = "UIKitToast",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -12),
		Size = UDim2.fromOffset(0, 30),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = C.Window,
		BorderSizePixel = 0,
		ZIndex = 20,
	}, host)
	UIKit.corner(toast, R.M)
	UIKit.stroke(toast, color, 0.1)
	UIKit.padding(toast, 0, SP.L)
	new("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(0, 1),
		AutomaticSize = Enum.AutomaticSize.X,
		FontFace = F.Body,
		TextSize = TS.Body,
		TextColor3 = C.Text,
		Text = text,
		ZIndex = 20,
	}, toast)
	task.delay(2.6, function()
		if toast.Parent then
			toast:Destroy()
		end
	end)
end

return UIKit
