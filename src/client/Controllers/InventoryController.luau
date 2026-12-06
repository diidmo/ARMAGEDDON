--!strict
--[[
	InventoryController – inventory and equipment window (P2.2), toggled with I.

	DISPLAY + INTENT ONLY. The server (InventoryService) owns every item and slot:
	  - the client mirrors the last authoritative snapshot ("full") and applies "delta"
	    messages in revision order; a gap or a stale reply triggers a full re-sync, so the view
	    can never show duplicated or ghost items for long
	  - actions (move, equip, unequip, swap, sort) are sent as InventoryRequest intents with a
	    sequence number, the revision they were made against and the item id at the source;
	    one request is in flight at a time and the view only changes when the server answers
	  - drag-and-drop previews validity with the same Loadout transaction on a throwaway copy
	    (InventoryView.dropAllowed); the server repeats every check

	Window: equipment (silhouette, 10 slots + Wings placeholder, character summary) on the
	left; 6 × 10 grid, capacity, search, category filter and Sort on the right.
	Mouse: left-drag moves / equips / unequips / swaps; right-click equips (inventory) or
	unequips (equipment); hover shows the tooltip; hold Shift to compare with equipped items,
	Alt for advanced modifier info (both together work).
	Input safety: the window is Active and registers an InputController pointer blocker, so
	clicks, right-clicks and the mouse wheel over it (or while dragging) never cast skills,
	dodge or zoom. Esc cancels a drag or closes the window and never consumes Roblox's menu key.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local InventoryConfig = require(ReplicatedStorage.Shared.Config.Inventory)
local ItemsConfig = require(ReplicatedStorage.Shared.Config.Items.Items)
local ClassesConfig = require(ReplicatedStorage.Shared.Config.Classes)
local InventoryMessages = require(ReplicatedStorage.Shared.Inventory.InventoryMessages)
local InventoryView = require(ReplicatedStorage.Shared.Inventory.InventoryView)
local Loadout = require(ReplicatedStorage.Shared.Inventory.Loadout)
local ItemCalc = require(ReplicatedStorage.Shared.Items.ItemCalc)
local ItemDb = require(ReplicatedStorage.Shared.Items.ItemDb)
local ItemNames = require(ReplicatedStorage.Shared.Items.ItemNames)
local ItemSerialize = require(ReplicatedStorage.Shared.Items.ItemSerialize)
local Net = require(ReplicatedStorage.Shared.Net)
local PlayerAttributes = require(ReplicatedStorage.Shared.PlayerAttributes)
local UIKit = require(script.Parent.Parent.UI.UIKit)
local AudioController = require(script.Parent.AudioController)
local InputController = require(script.Parent.InputController)

local Theme = UIKit.Theme
local C = Theme.Colors
local F = Theme.Fonts
local TS = Theme.TextSize
local SP = Theme.Spacing
local R = Theme.Radius
local new = UIKit.new

local GUI_NAME = "ArmageddonInventory"
local SLOT = InventoryConfig.SlotSize
local GAP = InventoryConfig.SlotGap
local COLUMNS = InventoryConfig.Columns
local DRAG_THRESHOLD = 4 -- pixels before a press becomes a drag
local REQUEST_TIMEOUT = 3 -- seconds before an unanswered request is dropped (then re-sync)
local TOOLTIP_WIDTH = 300

local RARITY_BORDER: { [string]: Color3 } = {}
for rarity, rgb in ItemsConfig.RarityColors do
	RARITY_BORDER[rarity] = Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end
RARITY_BORDER.Normal = Color3.fromRGB(128, 126, 122) -- grey border (text stays light)

local LINE_COLORS: { [string]: Color3 } = {
	base = C.Text,
	meta = C.TextMuted,
	prop = C.Text,
	req = C.TextMuted,
	reqBad = C.Danger,
	implicit = Color3.fromRGB(170, 190, 230),
	unique = Color3.fromRGB(214, 150, 90),
	mod = Color3.fromRGB(140, 170, 255),
	reserved = C.TextFaint,
	advanced = C.TextFaint,
	flavour = Color3.fromRGB(190, 140, 80),
}

type SlotRef = { kind: string, index: number?, slot: string? }
type SlotWidget = {
	ref: SlotRef,
	button: TextButton,
	stroke: UIStroke,
	icon: TextLabel,
	image: ImageLabel,
	tag: TextLabel,
	placeholder: TextLabel?,
	redTint: Frame,
}

local InventoryController = {}

local player = Players.LocalPlayer
local db = ItemDb.default()
local requestEvent: RemoteEvent

-- Authoritative mirror.
local state: Loadout.State = Loadout.newState(InventoryConfig.Capacity)
local inactive: { [string]: any } = {}
local synced = false

-- Requests.
local seq = 0
local pending: { seq: number, sentAt: number }? = nil

-- UI.
local window: UIKit.Window
local gui: ScreenGui
local inventoryWidgets: { SlotWidget } = {}
local equipmentWidgets: { [string]: SlotWidget } = {}
local capacityLabel: TextLabel
local summaryLabel: TextLabel
local noticeLabel: TextLabel
local tooltipHost: Frame
local dragGhost: Frame
local searchText = ""
local categoryFilter = "All"
local hovered: SlotWidget? = nil
local selected: SlotRef? = nil
local press: { widget: SlotWidget, at: Vector2 }? = nil
local dragging: SlotWidget? = nil

-- Helpers ------------------------------------------------------------------------------------

local function getNumber(name: string, default: number): number
	local value = player:GetAttribute(name)
	return if type(value) == "number" and value == value then value else default
end

local function allocated(): { [string]: number }
	local out = {}
	for id, name in PlayerAttributes.Attributes do
		out[id] = getNumber(name, 0)
	end
	return out
end

local function totalAttributes(): { [string]: number }
	local out = allocated()
	for id, name in PlayerAttributes.BonusAttributes do
		out[id] = (out[id] or 0) + getNumber(name, 0)
	end
	return out
end

local function context(): Loadout.Context
	return {
		db = db,
		items = ItemsConfig,
		config = InventoryConfig,
		level = getNumber(PlayerAttributes.Level, 1),
		attributes = allocated(),
	}
end

local function itemAt(ref: SlotRef): any
	if ref.kind == "inventory" then
		return state.inventory.slots[ref.index :: number]
	end
	return state.equipment[ref.slot :: string]
end

local function sameRef(a: SlotRef?, b: SlotRef?): boolean
	return a ~= nil and b ~= nil and a.kind == b.kind and a.index == b.index and a.slot == b.slot
end

local function isAlive(): boolean
	return player:GetAttribute(PlayerAttributes.Alive) ~= false
end

local function notice(text: string, kind: string?)
	noticeLabel.Text = text
	noticeLabel.TextColor3 = if kind == "error" then C.Danger elseif kind == "success" then C.Success else C.TextMuted
	local shown = text
	task.delay(InventoryConfig.NoticeSeconds, function()
		if noticeLabel.Text == shown then
			noticeLabel.Text = ""
		end
	end)
end

-- Requests -----------------------------------------------------------------------------------

local function send(action: string, fields: { [string]: any }): boolean
	if not synced then
		notice(InventoryMessages.text("NotReady"), "error")
		return false
	end
	if pending and os.clock() - pending.sentAt < REQUEST_TIMEOUT then
		return false -- one request at a time; the view changes only when the server answers
	end
	seq += 1
	local request = table.clone(fields)
	request.action = action
	request.seq = seq
	request.rev = state.revision
	pending = { seq = seq, sentAt = os.clock() }
	requestEvent:FireServer(request)
	return true
end

local function requestSync()
	seq += 1
	pending = nil
	requestEvent:FireServer({ action = "Sync", seq = seq, rev = state.revision })
end

-- Builds the intent for moving `from` onto `to` (same rules as InventoryView.dropAllowed).
local function sendMove(from: SlotRef, to: SlotRef)
	local item = itemAt(from)
	if not item then
		return
	end
	if from.kind == "inventory" and to.kind == "inventory" then
		send("Move", { from = from.index, to = to.index, itemId = item.id })
	elseif from.kind == "inventory" and to.kind == "equipment" then
		send("Equip", { index = from.index, slot = to.slot, itemId = item.id })
	elseif from.kind == "equipment" and to.kind == "inventory" then
		send("Unequip", { slot = from.slot, index = to.index, itemId = item.id })
	else
		send("SwapEquip", { fromSlot = from.slot, toSlot = to.slot, itemId = item.id })
	end
end

local function quickAction(ref: SlotRef)
	local item = itemAt(ref)
	if not item then
		return
	end
	if ref.kind == "inventory" then
		send("Equip", { index = ref.index, itemId = item.id })
	else
		send("Unequip", { slot = ref.slot, itemId = item.id })
	end
end

-- Rendering ----------------------------------------------------------------------------------

local function iconFor(item: any): (string, Color3, string?)
	local base = db.bases[item.baseId]
	local icon = InventoryConfig.CategoryIcons[if base then base.category else ""]
	local tint = if icon then Color3.fromRGB(icon.tint[1], icon.tint[2], icon.tint[3]) else C.Text
	local image = base and base.visual and base.visual.icon
	return if icon then icon.glyph else "?", tint, if type(image) == "string" and image ~= "" then image else nil
end

local function strokeFor(widget: SlotWidget, item: any?): (Color3, number, number)
	if dragging and hovered == widget and dragging ~= widget then
		local ok = InventoryView.dropAllowed(state, context(), dragging.ref, widget.ref)
		return if ok then C.Success else C.Danger, 0, 2
	end
	if sameRef(selected, widget.ref) then
		return C.GoldBright, 0, 2
	end
	local isHovered = hovered == widget
	if item then
		return RARITY_BORDER[item.rarity] or C.Border, if isHovered then 0 else 0.15, if isHovered then 2 else 1.5
	end
	return if isHovered then C.BorderStrong else C.Border, 0.2, 1
end

local function unmetFor(widget: SlotWidget, item: any): boolean
	if widget.ref.kind == "equipment" then
		return inactive[widget.ref.slot :: string] ~= nil
	end
	local req = ItemCalc.requirements(db, item)
	local attrs = totalAttributes()
	return req.level > getNumber(PlayerAttributes.Level, 1)
		or req.str > (attrs.strength or 0)
		or req.dex > (attrs.dexterity or 0)
		or req.int > (attrs.intelligence or 0)
end

local function renderSlot(widget: SlotWidget)
	local item = itemAt(widget.ref)
	local button = widget.button
	if item then
		local glyph, tint, image = iconFor(item)
		widget.icon.Text = if image then "" else glyph
		widget.icon.TextColor3 = tint
		widget.image.Image = image or ""
		widget.image.Visible = image ~= nil
		widget.tag.Text = if item.rarity == "Normal" then "" else string.sub(item.rarity, 1, 1)
		widget.tag.TextColor3 = RARITY_BORDER[item.rarity] or C.Text
		widget.redTint.Visible = unmetFor(widget, item)
		local filteredOut = widget.ref.kind == "inventory"
			and not InventoryView.matches(db, item, searchText, categoryFilter)
		local lifted = dragging == widget
		local fade = if filteredOut then 0.75 elseif lifted then 0.55 else 0
		widget.icon.TextTransparency = fade
		widget.image.ImageTransparency = fade
		button.BackgroundColor3 = if hovered == widget then C.SurfaceHover else C.SurfaceRaised
		if widget.placeholder then
			(widget.placeholder :: TextLabel).Visible = false
		end
	else
		widget.icon.Text = ""
		widget.image.Visible = false
		widget.tag.Text = ""
		widget.redTint.Visible = false
		button.BackgroundColor3 = if hovered == widget then C.SurfaceRaised else C.Surface
		if widget.placeholder then
			(widget.placeholder :: TextLabel).Visible = true
		end
	end
	local color, transparency, thickness = strokeFor(widget, item)
	widget.stroke.Color = color
	widget.stroke.Transparency = transparency
	widget.stroke.Thickness = thickness
end

local function renderAll()
	if not window then
		return
	end
	for _, widget in inventoryWidgets do
		renderSlot(widget)
	end
	for _, widget in equipmentWidgets do
		renderSlot(widget)
	end
	local used = 0
	for index = 1, state.inventory.capacity do
		if state.inventory.slots[index] then
			used += 1
		end
	end
	capacityLabel.Text = string.format("%d / %d", used, state.inventory.capacity)
	capacityLabel.TextColor3 = if used >= state.inventory.capacity then C.Warning else C.TextMuted
end

local function renderSummary()
	if not summaryLabel then
		return
	end
	local classId = player:GetAttribute(PlayerAttributes.ClassId)
	local class = if type(classId) == "string" then ClassesConfig[classId] else nil
	local attrs = allocated()
	local parts = {}
	for _, entry in { { "strength", "Str" }, { "dexterity", "Dex" }, { "intelligence", "Int" }, { "vitality", "Vit" } } do
		local bonus = getNumber(PlayerAttributes.BonusAttributes[entry[1]], 0)
		local total = (attrs[entry[1]] or 0) + bonus
		table.insert(
			parts,
			string.format(
				"%s <font color='#ECE6DA'>%d</font>%s",
				entry[2],
				total,
				if bonus > 0 then string.format(" <font color='#78C478'>(+%d)</font>", bonus) else ""
			)
		)
	end
	summaryLabel.Text = string.format(
		"<font color='#D4B26C'>%s</font>  ·  Level %d\nLife %d   Mana %d\n%s",
		if class then class.displayName else "—",
		getNumber(PlayerAttributes.Level, 1),
		math.floor(getNumber(PlayerAttributes.MaxHealth, 0) + 0.5),
		math.floor(getNumber(PlayerAttributes.MaxMana, 0) + 0.5),
		table.concat(parts, "   ")
	)
end

-- Tooltip ------------------------------------------------------------------------------------

local function modifierHeld(a: Enum.KeyCode, b: Enum.KeyCode): boolean
	return not InputController.IsTyping() and (UserInputService:IsKeyDown(a) or UserInputService:IsKeyDown(b))
end

local function tooltipPanel(parent: Instance, order: number, header: string?, lines: { InventoryView.Line }, item: any)
	local panel = new("Frame", {
		Size = UDim2.fromOffset(TOOLTIP_WIDTH, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = C.Window,
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		LayoutOrder = order,
		ZIndex = 60,
	}, parent)
	UIKit.corner(panel, R.M)
	UIKit.stroke(panel, RARITY_BORDER[item.rarity] or C.BorderStrong, 0.1, 1.5)
	UIKit.padding(panel, SP.M)
	local list = UIKit.list(panel, false, 2)
	list.HorizontalAlignment = Enum.HorizontalAlignment.Center
	local function label(text: string, color: Color3, font: Font?, size: number?, alignCenter: boolean?)
		local object = UIKit.label(panel, text, {
			color = color,
			font = font,
			size = size,
			wrap = true,
			align = if alignCenter then Enum.TextXAlignment.Center else Enum.TextXAlignment.Left,
		})
		object.ZIndex = 61
		object.RichText = false
		return object
	end
	if header then
		label(header, C.TextFaint, F.Heading, TS.Small, true)
	end
	local nameColor = RARITY_BORDER[item.rarity] or C.Text
	if item.rarity == "Normal" then
		nameColor = C.Text
	end
	for _, line in lines do
		if line.kind == "divider" then
			local divider = new("Frame", {
				Size = UDim2.new(1, 0, 0, 1),
				BackgroundColor3 = C.Border,
				BorderSizePixel = 0,
				ZIndex = 61,
			}, panel)
			divider.BackgroundTransparency = 0.3
		elseif line.kind == "name" then
			label(line.text, nameColor, F.Title, TS.Heading + 1, true)
		elseif line.kind == "base" then
			label(line.text, nameColor, F.Heading, TS.Body, true)
		elseif line.kind == "meta" then
			label(line.text, C.TextMuted, F.Body, TS.Small, true)
		elseif line.kind == "better" or line.kind == "worse" then
			label(line.text, if line.kind == "better" then C.Success else C.Danger, F.Body, TS.Body)
		else
			local isMod = line.kind == "mod"
				or line.kind == "implicit"
				or line.kind == "unique"
				or line.kind == "reserved"
			label(
				line.text,
				LINE_COLORS[line.kind] or C.Text,
				if line.kind == "advanced" then F.Mono else F.Body,
				if line.kind == "advanced" then TS.Small - 1 else TS.Body,
				isMod or line.kind == "flavour"
			)
		end
	end
	return panel
end

local function hideTooltip()
	for _, child in tooltipHost:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	tooltipHost.Visible = false
end

local function positionTooltip()
	if not tooltipHost.Visible then
		return
	end
	local mouse = UserInputService:GetMouseLocation()
	local camera = workspace.CurrentCamera
	local viewport = if camera then camera.ViewportSize else Vector2.new(1920, 1080)
	local size = tooltipHost.AbsoluteSize
	local x = mouse.X + 18
	if x + size.X > viewport.X - 8 then
		x = mouse.X - size.X - 18
	end
	local y = mouse.Y + 12
	if y + size.Y > viewport.Y - 8 then
		y = viewport.Y - size.Y - 8
	end
	tooltipHost.Position = UDim2.fromOffset(math.max(8, x), math.max(8, y))
end

local function showTooltip(widget: SlotWidget)
	hideTooltip()
	local item = itemAt(widget.ref)
	if not item or dragging then
		return
	end
	local advanced = modifierHeld(Enum.KeyCode.LeftAlt, Enum.KeyCode.RightAlt)
	local compare = modifierHeld(Enum.KeyCode.LeftShift, Enum.KeyCode.RightShift)
	local opts = {
		level = getNumber(PlayerAttributes.Level, 1),
		attributes = totalAttributes(),
		advanced = advanced,
		inactive = widget.ref.kind == "equipment" and inactive[widget.ref.slot :: string] ~= nil,
	}
	local order = 10
	if compare and widget.ref.kind == "inventory" then
		-- Side by side: one panel per comparison target (rings: both ring slots).
		for _, target in InventoryView.compareTargets(db, ItemsConfig, state.equipment, item) do
			local olds = {}
			for _, slot in target.slots do
				local equipped = state.equipment[slot]
				if equipped then
					table.insert(olds, equipped)
				end
			end
			local lines: { InventoryView.Line } = {}
			if olds[1] then
				local equippedOpts = table.clone(opts)
				equippedOpts.inactive = inactive[target.slots[1]] ~= nil
				lines = InventoryView.tooltip(db, olds[1], equippedOpts)
				for index = 2, #olds do
					table.insert(lines, { kind = "divider", text = "" })
					table.insert(lines, { kind = "base", text = "+ " .. ItemNames.displayName(db, olds[index]) })
				end
			else
				lines = { { kind = "meta", text = "(empty slot)" } }
			end
			table.insert(lines, { kind = "divider", text = "" })
			table.insert(lines, { kind = "meta", text = "If you equip the hovered item here:" })
			local diff = InventoryView.compare(db, item, olds)
			if #diff == 0 then
				table.insert(lines, { kind = "meta", text = "No stat difference" })
			end
			for _, entry in diff do
				table.insert(lines, { kind = if entry.better then "better" else "worse", text = entry.text })
			end
			tooltipPanel(tooltipHost, order, "EQUIPPED · " .. target.label, lines, olds[1] or item)
			order += 1
		end
	end
	local header = if compare and widget.ref.kind == "inventory" then "HOVERED" else nil
	tooltipPanel(tooltipHost, order, header, InventoryView.tooltip(db, item, opts), item)
	tooltipHost.Visible = true
	positionTooltip()
end

local function refreshTooltip()
	if hovered and not dragging then
		showTooltip(hovered :: SlotWidget)
	else
		hideTooltip()
	end
end

-- Drag and drop ------------------------------------------------------------------------------

local function cancelDrag()
	local was = dragging
	press = nil
	dragging = nil
	dragGhost.Visible = false
	if was then
		renderAll()
	end
end

local function beginDrag(widget: SlotWidget)
	local item = itemAt(widget.ref)
	if not item then
		return
	end
	dragging = widget
	hideTooltip()
	local glyph, tint = iconFor(item)
	local icon = dragGhost:FindFirstChild("Icon") :: TextLabel
	icon.Text = glyph
	icon.TextColor3 = tint
	local stroke = dragGhost:FindFirstChildOfClass("UIStroke") :: UIStroke
	stroke.Color = RARITY_BORDER[item.rarity] or C.Border
	dragGhost.Visible = true
	renderAll()
end

local function finishDrag()
	local source = dragging
	local target = hovered
	cancelDrag()
	if not source or not target or target == source then
		return -- released outside a slot (or on itself): nothing changes
	end
	if not isAlive() then
		notice(InventoryMessages.text("Dead"), "error")
		return
	end
	local ok, reason = InventoryView.dropAllowed(state, context(), source.ref, target.ref)
	if not ok then
		notice(InventoryMessages.text(reason), "error")
		AudioController.Play("UIClick")
		return
	end
	sendMove(source.ref, target.ref)
end

-- Sync ---------------------------------------------------------------------------------------

local function decode(data: any): any
	local item = ItemSerialize.deserialize(db, data)
	return item
end

local function applyFull(message: any)
	local slots = {}
	for _, entry in message.inventory or {} do
		local item = decode(entry.item)
		if item then
			slots[entry.slot] = item
		end
	end
	local equipment = {}
	for _, entry in message.equipment or {} do
		local item = decode(entry.item)
		if item then
			equipment[entry.slot] = item
		end
	end
	state = {
		inventory = { capacity = message.capacity or InventoryConfig.Capacity, slots = slots },
		equipment = equipment,
		revision = message.rev or 0,
	}
	inactive = message.inactive or {}
	synced = true
end

local function applyDelta(message: any): boolean
	if message.rev == state.revision then
		inactive = message.inactive or inactive -- same revision: requirement status only
		return true
	end
	if message.rev ~= state.revision + 1 then
		return false -- missed a change: ask for a full snapshot
	end
	local slots = table.clone(state.inventory.slots)
	for _, entry in message.inventory or {} do
		slots[entry.slot] = if entry.item then decode(entry.item) else nil
	end
	local equipment = table.clone(state.equipment)
	for _, entry in message.equipment or {} do
		equipment[entry.slot] = if entry.item then decode(entry.item) else nil
	end
	state = {
		inventory = { capacity = state.inventory.capacity, slots = slots },
		equipment = equipment,
		revision = message.rev,
	}
	inactive = message.inactive or {}
	return true
end

local function onSync(message: any)
	if type(message) ~= "table" then
		return
	end
	if message.kind == "full" then
		applyFull(message)
	elseif message.kind == "delta" then
		if type(message.rev) ~= "number" or message.rev < state.revision then
			return -- older than what we show
		end
		if not applyDelta(message) then
			requestSync()
			return
		end
	elseif message.kind == "result" then
		if pending and (message.seq == nil or message.seq == pending.seq) then
			pending = nil
		end
		if message.ok == false then
			notice(message.message or InventoryMessages.text(message.reason), "error")
			cancelDrag()
		end
		return
	end
	-- The dragged item moved or vanished on the server: drop the drag.
	if dragging and not itemAt((dragging :: SlotWidget).ref) then
		cancelDrag()
	end
	if selected and not itemAt(selected :: SlotRef) then
		selected = nil
	end
	renderAll()
	refreshTooltip()
end

-- Building -----------------------------------------------------------------------------------

local function makeSlot(
	parent: Instance,
	ref: SlotRef,
	size: Vector2,
	position: UDim2?,
	placeholderText: string?
): SlotWidget
	local button = new("TextButton", {
		Size = UDim2.fromOffset(size.X, size.Y),
		Position = position or UDim2.new(),
		BackgroundColor3 = C.Surface,
		AutoButtonColor = false,
		BorderSizePixel = 0,
		Text = "",
		Active = true,
		LayoutOrder = ref.index or 0,
	}, parent)
	UIKit.corner(button, R.S)
	local stroke = UIKit.stroke(button, C.Border, 0.2, 1)
	new("UIGradient", {
		Rotation = 90,
		Transparency = NumberSequence.new(0, 0.35),
	}, button)
	local icon = new("TextLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		FontFace = F.Strong,
		TextScaled = false,
		TextSize = math.floor(math.min(size.X, size.Y) * 0.55),
		Text = "",
		TextColor3 = C.Text,
	}, button)
	local image = new("ImageLabel", {
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(0.8, 0.8),
		Position = UDim2.fromScale(0.1, 0.1),
		Visible = false,
		ScaleType = Enum.ScaleType.Fit,
	}, button)
	local tag = new("TextLabel", {
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -3, 0, 1),
		Size = UDim2.fromOffset(12, 12),
		FontFace = F.Strong,
		TextSize = 10,
		Text = "",
		TextXAlignment = Enum.TextXAlignment.Right,
	}, button)
	local redTint = new("Frame", {
		BackgroundColor3 = C.Danger,
		BackgroundTransparency = 0.72,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		Visible = false,
	}, button)
	UIKit.corner(redTint, R.S)
	local placeholder = nil
	if placeholderText then
		placeholder = new("TextLabel", {
			BackgroundTransparency = 1,
			Size = UDim2.fromScale(1, 1),
			FontFace = F.Body,
			TextSize = TS.Small - 1,
			TextColor3 = C.TextFaint,
			TextWrapped = true,
			Text = placeholderText,
		}, button)
	end
	local widget: SlotWidget = {
		ref = ref,
		button = button,
		stroke = stroke,
		icon = icon,
		image = image,
		tag = tag,
		placeholder = placeholder,
		redTint = redTint,
	}
	button.MouseEnter:Connect(function()
		hovered = widget
		renderAll()
		refreshTooltip()
	end)
	button.MouseLeave:Connect(function()
		if hovered == widget then
			hovered = nil
			renderAll()
			refreshTooltip()
		end
	end)
	button.MouseButton1Down:Connect(function()
		if itemAt(ref) then
			press = { widget = widget, at = UserInputService:GetMouseLocation() }
		end
	end)
	button.MouseButton2Click:Connect(function()
		if dragging then
			return
		end
		if not isAlive() then
			notice(InventoryMessages.text("Dead"), "error")
			return
		end
		quickAction(ref)
	end)
	return widget
end

local function buildEquipment(parent: Frame)
	local unit = SLOT + GAP
	local silhouette = new("Frame", {
		Name = "Silhouette",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(SP.M, 84),
		Size = UDim2.fromOffset(unit * 4.2, unit * 5.8),
	}, parent)
	-- Stylised figure behind the slots (placeholder art: simple shapes, no assets).
	local figure = { { 1.85, 0.05, 0.7, 0.7, 0.5 }, { 1.7, 0.85, 1.0, 2.5, 0.12 }, { 1.85, 3.4, 0.7, 1.9, 0.12 } }
	for _, part in figure do
		local shape = new("Frame", {
			BackgroundColor3 = C.Bronze,
			BackgroundTransparency = 0.88,
			BorderSizePixel = 0,
			Position = UDim2.fromOffset(part[1] * unit - 8, part[2] * unit),
			Size = UDim2.fromOffset(part[3] * unit, part[4] * unit),
		}, silhouette)
		UIKit.corner(shape, math.floor(part[5] * unit))
	end
	for slotId, layout in InventoryConfig.EquipmentLayout do
		local size = Vector2.new(SLOT, if layout.tall then SLOT * 2 + GAP else SLOT)
		local position = UDim2.fromOffset(layout.x * unit, layout.y * unit)
		if slotId == "Wings" then
			local wings = new("Frame", {
				Size = UDim2.fromOffset(size.X, size.Y),
				Position = position,
				BackgroundColor3 = C.Sidebar,
				BorderSizePixel = 0,
			}, silhouette)
			UIKit.corner(wings, R.S)
			UIKit.stroke(wings, C.Border, 0.55, 1)
			new("TextLabel", {
				BackgroundTransparency = 1,
				Size = UDim2.fromScale(1, 1),
				FontFace = F.Body,
				TextSize = TS.Small - 1,
				TextColor3 = C.TextFaint,
				TextWrapped = true,
				Text = "Wings\n(soon)",
			}, wings)
			UIKit.tooltip(wings, "Wings – permanent progression slot (not an item). Coming later.")
		else
			equipmentWidgets[slotId] =
				makeSlot(silhouette, { kind = "equipment", slot = slotId }, size, position, layout.label)
		end
	end
end

local function build()
	local gridWidth = COLUMNS * SLOT + (COLUMNS - 1) * GAP
	local rows = math.ceil(InventoryConfig.Capacity / COLUMNS)
	local gridHeight = rows * SLOT + (rows - 1) * GAP
	local leftWidth = math.floor((SLOT + GAP) * 4.2) + SP.M * 2
	local width = leftWidth + gridWidth + SP.XL * 2 + SP.M
	local height = Theme.Size.HeaderHeight + 48 + gridHeight + 56

	window = UIKit.window({
		name = GUI_NAME,
		title = "INVENTORY",
		subtitle = "I to close · Shift compare · Alt details",
		width = width,
		height = height,
		displayOrder = Theme.DisplayOrder.Hud + 8,
		anchor = Vector2.new(1, 0.5),
		position = UDim2.new(1, -24, 0.5, 0),
		onClose = function()
			cancelDrag()
			hovered = nil
			selected = nil
			if tooltipHost then
				hideTooltip()
			end
		end,
	})
	gui = window.gui
	local body = window.body

	-- Left: character summary + equipment.
	local left = new("Frame", {
		Name = "Equipment",
		BackgroundColor3 = C.Surface,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		Position = UDim2.fromOffset(SP.M, SP.M),
		Size = UDim2.new(0, leftWidth, 1, -SP.M * 2),
	}, body)
	UIKit.corner(left, R.M)
	UIKit.stroke(left, C.Border, 0.5, 1)
	summaryLabel = UIKit.label(left, "", { size = TS.Small + 1, wrap = true, color = C.TextMuted })
	summaryLabel.Position = UDim2.fromOffset(SP.M, SP.S)
	summaryLabel.Size = UDim2.new(1, -SP.M * 2, 0, 0)
	summaryLabel.LineHeight = 1.1
	buildEquipment(left)

	-- Right: toolbar + grid + footer.
	local right = new("Frame", {
		Name = "Grid",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(leftWidth + SP.XL, SP.M),
		Size = UDim2.new(0, gridWidth, 1, -SP.M * 2),
	}, body)
	local toolbar = new("Frame", { BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 30) }, right)
	UIKit.list(toolbar, true, SP.S)
	local search = UIKit.textInput(toolbar, "Search…", UDim.new(0, 140), function(text)
		searchText = text
		renderAll()
	end)
	search.LayoutOrder = 1
	local categories = { "All" }
	for _, category in ItemsConfig.CategoryOrder do
		table.insert(categories, category)
	end
	local dropdown = UIKit.dropdown(toolbar, {
		options = categories,
		selected = "All",
		width = UDim.new(0, 118),
		onChange = function(value)
			categoryFilter = value
			renderAll()
		end,
	})
	dropdown.frame.LayoutOrder = 2
	UIKit.button(toolbar, "Sort", {
		width = UDim.new(0, 60),
		order = 3,
		tooltip = "Sort: category → rarity → item level → name",
		onClick = function()
			send("Sort", {})
		end,
	})

	local grid = new("Frame", {
		Name = "Slots",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 40),
		Size = UDim2.fromOffset(gridWidth, gridHeight),
	}, right)
	local layout = new("UIGridLayout", {
		CellSize = UDim2.fromOffset(SLOT, SLOT),
		CellPadding = UDim2.fromOffset(GAP, GAP),
		SortOrder = Enum.SortOrder.LayoutOrder,
		FillDirectionMaxCells = COLUMNS,
	}, grid)
	local _ = layout
	for index = 1, InventoryConfig.Capacity do
		inventoryWidgets[index] = makeSlot(grid, { kind = "inventory", index = index }, Vector2.new(SLOT, SLOT))
	end

	local footer = new("Frame", {
		BackgroundTransparency = 1,
		Position = UDim2.new(0, 0, 1, -26),
		Size = UDim2.new(1, 0, 0, 24),
	}, right)
	capacityLabel = UIKit.label(footer, "0 / 60", { size = TS.Small, width = UDim.new(0, 70) })
	capacityLabel.Size = UDim2.new(0, 70, 1, 0)
	noticeLabel = UIKit.label(footer, "", { size = TS.Small, align = Enum.TextXAlignment.Right })
	noticeLabel.Position = UDim2.fromOffset(70, 0)
	noticeLabel.Size = UDim2.new(1, -70, 1, 0)

	-- Tooltip host (above the window) and the drag ghost.
	tooltipHost = new("Frame", {
		Name = "ItemTooltip",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
		Visible = false,
		ZIndex = 60,
	}, gui)
	local tooltipLayout = UIKit.list(tooltipHost, true, SP.S)
	tooltipLayout.VerticalAlignment = Enum.VerticalAlignment.Top
	UIKit.autoScale(tooltipHost)

	dragGhost = new("Frame", {
		Name = "DragGhost",
		Size = UDim2.fromOffset(SLOT, SLOT),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = C.SurfaceRaised,
		BackgroundTransparency = 0.2,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 70,
		Active = false,
	}, gui)
	UIKit.corner(dragGhost, R.S)
	UIKit.stroke(dragGhost, C.Border, 0, 2)
	new("TextLabel", {
		Name = "Icon",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		FontFace = F.Strong,
		TextSize = math.floor(SLOT * 0.55),
		ZIndex = 71,
		Text = "",
	}, dragGhost)
	UIKit.autoScale(dragGhost)
end

-- Public -------------------------------------------------------------------------------------

function InventoryController.IsOpen(): boolean
	return window ~= nil and window.isVisible()
end

function InventoryController.SetOpen(open: boolean)
	if not window or window.isVisible() == open then
		return
	end
	window.setVisible(open)
	if open then
		renderSummary()
		renderAll()
		if not synced then
			requestSync()
		end
	end
	AudioController.Play(if open then "UIOpen" else "UIClick")
end

function InventoryController.Toggle()
	InventoryController.SetOpen(not InventoryController.IsOpen())
end

-- Read-only mirror for other client UI (character panel, dev tools).
function InventoryController.GetState(): Loadout.State
	return state
end

-- Clickable HUD button (top-right, left of the settings gear): opening the inventory never
-- depends on the keyboard shortcut alone.
local function buildHudButton()
	local hudGui = UIKit.screen(GUI_NAME .. "Button", Theme.DisplayOrder.Hud + 5)
	local button = UIKit.button(hudGui, "INVENTORY  [I]", {
		width = UDim.new(0, 132),
		height = 36,
		tooltip = "Inventory & equipment (I)",
		onClick = InventoryController.Toggle,
	})
	button.Name = "InventoryButton"
	button.AnchorPoint = Vector2.new(1, 0)
	button.Position = UDim2.new(1, -56, 0, 12)
	button.TextColor3 = C.Gold
	UIKit.autoScale(button)
end

function InventoryController.Start()
	requestEvent = Net.event("InventoryRequest")
	build()
	buildHudButton()
	Net.event("InventorySync").OnClientEvent:Connect(onSync)

	-- The pointer belongs to the inventory while it is over the window or dragging.
	InputController.AddPointerBlocker(function(): boolean
		if dragging or press then
			return true
		end
		if not window or not window.isVisible() then
			return false
		end
		-- The window's ScreenGui ignores the GUI inset, so mouse and Absolute* share one space.
		local point = UserInputService:GetMouseLocation()
		local frame = window.frame
		local position, size = frame.AbsolutePosition, frame.AbsoluteSize
		local insideWindow = point.X >= position.X
			and point.X <= position.X + size.X
			and point.Y >= position.Y
			and point.Y <= position.Y + size.Y
		return insideWindow or tooltipHost.Visible
	end)

	-- Escape and the Shift / Alt modifiers are read regardless of gameProcessed (they only
	-- cancel / close / refresh the tooltip); the I toggle is a ContextActionService hotkey.
	UserInputService.InputBegan:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Escape then
			-- Never sinks the key: Roblox's own menu keeps working.
			if dragging or press then
				cancelDrag()
			elseif InventoryController.IsOpen() then
				InventoryController.SetOpen(false)
			end
			return
		end
		if InputController.IsTyping() then
			return
		end
		local key = input.KeyCode
		if
			key == Enum.KeyCode.LeftShift
			or key == Enum.KeyCode.RightShift
			or key == Enum.KeyCode.LeftAlt
			or key == Enum.KeyCode.RightAlt
		then
			refreshTooltip()
			return
		end
	end)
	-- I is also bound by Roblox's default camera (zoom), so UserInputService reports it as
	-- gameProcessed: the toggle goes through InputController's ContextActionService hotkeys.
	InputController.BindHotkey("Inventory", InventoryController.Toggle)
	UserInputService.InputEnded:Connect(function(input)
		local key = input.KeyCode
		if
			key == Enum.KeyCode.LeftShift
			or key == Enum.KeyCode.RightShift
			or key == Enum.KeyCode.LeftAlt
			or key == Enum.KeyCode.RightAlt
		then
			refreshTooltip()
		elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
			if dragging then
				finishDrag()
			elseif press then
				local widget = (press :: any).widget :: SlotWidget
				press = nil
				selected = if sameRef(selected, widget.ref) then nil else widget.ref
				renderAll()
			end
		end
	end)
	UserInputService.InputChanged:Connect(function(input)
		if input.UserInputType ~= Enum.UserInputType.MouseMovement then
			return
		end
		local mouse = UserInputService:GetMouseLocation()
		local current = press
		if current and not dragging then
			if (mouse - current.at).Magnitude >= DRAG_THRESHOLD then
				beginDrag(current.widget)
			end
		end
		if dragging then
			dragGhost.Position = UDim2.fromOffset(mouse.X, mouse.Y)
		end
		positionTooltip()
	end)

	-- Death / respawn: drop any drag; the server keeps every item (death never removes items).
	player:GetAttributeChangedSignal(PlayerAttributes.Alive):Connect(function()
		if not isAlive() then
			cancelDrag()
		end
	end)
	player.CharacterAdded:Connect(function()
		cancelDrag()
	end)

	-- Requirement colours and the summary follow level / attribute / stat changes.
	local watched =
		{ PlayerAttributes.Level, PlayerAttributes.ClassId, PlayerAttributes.MaxHealth, PlayerAttributes.MaxMana }
	for _, name in PlayerAttributes.Attributes do
		table.insert(watched, name)
	end
	for _, name in PlayerAttributes.BonusAttributes do
		table.insert(watched, name)
	end
	for _, name in watched do
		player:GetAttributeChangedSignal(name):Connect(function()
			if InventoryController.IsOpen() then
				renderSummary()
				renderAll()
			end
		end)
	end

	-- A request the server never answered (should not happen): re-sync after the timeout.
	task.spawn(function()
		while true do
			task.wait(1)
			local current = pending
			if current and os.clock() - current.sentAt > REQUEST_TIMEOUT then
				requestSync()
			end
		end
	end)

	requestSync() -- initial snapshot (the server also pushes one when the profile loads)
end

return InventoryController
