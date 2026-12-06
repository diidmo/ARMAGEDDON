--!strict
--[[
	ItemInspectorController – STUDIO ONLY Item Inspector (P2.1), a section of the developer
	dashboard's "Items & Equipment" tab. A temporary development tool, not the inventory UI.

	Controls: item level (number input + presets 1/20/40/60/100/150/200/255), equipment
	category, base type, rarity (Random / Normal / Magic / Rare / Unique) and quality (0–20).
	Actions: Generate Item, Generate Another, Generate 100 / 1,000 Items, Inspect Generated
	Item (tier / group / range details), Print Item Data, Print Generation Statistics,
	Validate Item, Test Serialize and Deserialize, Clear Preview.

	Everything is generated, validated and serialized on the SERVER (ItemDevService through the
	Studio-only ItemInspect RemoteFunction). The client only sends the chosen parameters; it
	never sends item data. Batch results are aggregate counts (no per-item UI or Output lines).
	Preview items (origin "Dev") are never given, persisted or equipped and grant no power.
]]

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local ItemDb = require(ReplicatedStorage.Shared.Items.ItemDb)
local ItemPresent = require(ReplicatedStorage.Shared.Items.ItemPresent)
local UIKit = require(script.Parent.Parent.UI.UIKit)
local DevPanelController = require(script.Parent.DevPanelController)

local Theme = UIKit.Theme
local C = Theme.Colors
local SP = Theme.Spacing

local LEVEL_PRESETS = { 1, 20, 40, 60, 100, 150, 200, 255 }
local ANY = "Any"
local CATEGORY_LABELS = {
	Any = "Any category",
	OneHandWeapon = "One-handed weapon",
	TwoHandWeapon = "Two-handed weapon",
	Shield = "Shield",
	Focus = "Focus",
	Quiver = "Quiver",
	Helmet = "Helmet",
	BodyArmour = "Body Armour",
	Gloves = "Gloves",
	Boots = "Boots",
	Belt = "Belt",
	Amulet = "Amulet",
	Ring = "Ring",
}

local ItemInspectorController = {}

local function invoke(request: { [string]: any }, remoteName: string?): { [string]: any }
	local name = remoteName or "ItemInspect"
	local folder = ReplicatedStorage:FindFirstChild("DevRemotes")
	local remote = folder and folder:FindFirstChild(name)
	if not remote or not remote:IsA("RemoteFunction") then
		return { ok = false, error = name .. " remote not found (Studio only)" }
	end
	local ok, result = pcall(function()
		return remote:InvokeServer(request)
	end)
	if not ok or type(result) ~= "table" then
		return { ok = false, error = "request failed: " .. tostring(result) }
	end
	return result
end

local function color3(rgb: { number }?): Color3
	if type(rgb) ~= "table" then
		return C.Text
	end
	return Color3.fromRGB(rgb[1] or 255, rgb[2] or 255, rgb[3] or 255)
end

local function buildPanel(parent: Frame, context: any)
	local db = ItemDb.default()
	local state = {
		itemLevel = 60,
		category = ANY,
		baseId = ANY,
		rarity = "Random",
		quality = 0,
		inspect = false,
	}
	local lastRequest: { [string]: any }? = nil
	local lastView: { [string]: any }? = nil
	local lastData: { [string]: any }? = nil
	local lastStats: { string }? = nil
	local busy = false

	-- Parameters -----------------------------------------------------------------------------
	local levelRow = UIKit.row(parent, "Item level", "1–255. Unlocks bases and affix tiers.", 1)
	local level = UIKit.numberInput(levelRow, {
		min = 1,
		max = 255,
		value = state.itemLevel,
		width = UDim.new(0, 56),
		onChange = function(v)
			state.itemLevel = v
		end,
	})
	local presets = UIKit.new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 26),
		LayoutOrder = 2,
	}, parent)
	local presetLayout = UIKit.list(presets, true, 4)
	presetLayout.HorizontalAlignment = Enum.HorizontalAlignment.Right
	for index, preset in LEVEL_PRESETS do
		local chip = UIKit.button(presets, tostring(preset), {
			variant = "ghost",
			width = UDim.new(0, 44),
			height = 24,
			order = index,
			textSize = Theme.TextSize.Small,
			tooltip = "Item level " .. preset,
			onClick = function()
				state.itemLevel = preset
				level.set(preset)
			end,
		})
		chip.TextColor3 = C.GoldBright
	end

	local categoryOptions = { ANY }
	for _, category in db.config.CategoryOrder do
		table.insert(categoryOptions, category)
	end
	local baseDropdown: any
	local function baseOptions(): ({ string }, { [string]: string })
		local options, labels = { ANY }, { [ANY] = "Any base" }
		for _, base in db.baseList do
			if state.category == ANY or base.category == state.category then
				table.insert(options, base.id)
				labels[base.id] = string.format("%s  (%s, ilvl %d+)", base.name, base.type, base.minItemLevel)
			end
		end
		return options, labels
	end
	local categoryRow = UIKit.row(parent, "Equipment category", nil, 3)
	UIKit.dropdown(categoryRow, {
		options = categoryOptions,
		labels = CATEGORY_LABELS,
		selected = ANY,
		onChange = function(option)
			state.category = option
			state.baseId = ANY
			local options = baseOptions()
			baseDropdown.setOptions(options, ANY)
		end,
	})
	local baseRow = UIKit.row(parent, "Base type", "Forced base must be eligible at the item level.", 4)
	local initialOptions, baseLabels = baseOptions()
	baseDropdown = UIKit.dropdown(baseRow, {
		options = initialOptions,
		labels = setmetatable({}, {
			__index = function(_, key)
				local base = db.bases[key]
				if base then
					return string.format("%s  (%s, ilvl %d+)", base.name, base.type, base.minItemLevel)
				end
				return baseLabels[key] or tostring(key)
			end,
		}) :: any,
		selected = ANY,
		onChange = function(option)
			state.baseId = option
		end,
	})
	local rarityRow = UIKit.row(parent, "Rarity", "Random uses the preliminary rarity weights.", 5)
	UIKit.dropdown(rarityRow, {
		options = { "Random", "Normal", "Magic", "Rare", "Unique" },
		labels = { Unique = "Unique (fixture only)" },
		selected = "Random",
		onChange = function(option)
			state.rarity = option
		end,
	})
	local qualityRow = UIKit.row(parent, "Quality", "0–20%. Weapons: physical damage; armour: defences.", 6)
	UIKit.slider(qualityRow, {
		min = 0,
		max = 20,
		step = 1,
		value = 0,
		format = function(v)
			return string.format("+%d%%", v)
		end,
		onChange = function(v)
			state.quality = v
		end,
	})

	-- Preview card ---------------------------------------------------------------------------
	local card = UIKit.new("Frame", {
		BackgroundColor3 = C.SurfacePressed,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 20,
	}, parent)
	UIKit.corner(card, Theme.Radius.M)
	local cardStroke = UIKit.stroke(card, C.Border, 0.2)
	UIKit.padding(card, SP.M, SP.L)
	UIKit.list(card, false, 2)
	local statsCard = UIKit.new("Frame", {
		BackgroundColor3 = C.SurfacePressed,
		BorderSizePixel = 0,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 21,
		Visible = false,
	}, parent)
	UIKit.corner(statsCard, Theme.Radius.M)
	UIKit.stroke(statsCard, C.Border, 0.2)
	UIKit.padding(statsCard, SP.M, SP.L)
	UIKit.list(statsCard, false, 2)

	local function clearChildren(frame: Instance)
		for _, child in frame:GetChildren() do
			if child:IsA("GuiObject") then
				child:Destroy()
			end
		end
	end

	local function line(text: string, opts: { [string]: any }?)
		local o = opts or {}
		local labelObject = UIKit.label(card, text, {
			size = o.size or Theme.TextSize.Body,
			color = o.color or C.Text,
			font = o.font,
			align = Enum.TextXAlignment.Center,
			wrap = true,
		})
		labelObject.LayoutOrder = #card:GetChildren()
	end

	local function separator()
		local bar = UIKit.new("Frame", {
			BackgroundColor3 = C.Border,
			BorderSizePixel = 0,
			Size = UDim2.new(0.8, 0, 0, 1),
			BackgroundTransparency = 0.3,
		}, card)
		bar.LayoutOrder = #card:GetChildren()
	end

	local function renderCard()
		clearChildren(card)
		local view = lastView
		if not view then
			cardStroke.Color = C.Border
			line("No preview item. Choose parameters and press Generate Item.", { color = C.TextMuted })
			return
		end
		local rarityColor = color3(view.color)
		cardStroke.Color = rarityColor
		line(view.name, { color = rarityColor, font = Theme.Fonts.Title, size = Theme.TextSize.Title })
		if view.name ~= view.baseName then
			line(view.baseName, { color = rarityColor })
		end
		line(
			string.format(
				"%s%s · Item Level %d · Quality +%d%%",
				view.rarity,
				if view.uniqueTier then " T" .. view.uniqueTier else "",
				view.itemLevel,
				view.quality
			),
			{ color = C.TextMuted, size = Theme.TextSize.Small }
		)
		separator()
		for _, text in view.properties do
			line(text)
		end
		local req = view.requirements
		line(
			string.format("Requires Level %d · %d Str · %d Dex · %d Int", req.level, req.str, req.dex, req.int),
			{ color = C.TextMuted, size = Theme.TextSize.Small }
		)
		local function modBlock(list: { any }, kind: string?)
			for _, entry in list do
				local text = entry.text
				if state.inspect then
					local details = {}
					if kind then
						table.insert(details, kind .. " T" .. tostring(entry.tier))
					end
					if entry.range then
						table.insert(details, entry.range)
					end
					if entry.group then
						table.insert(details, "group " .. entry.group)
					end
					if entry.minItemLevel then
						table.insert(details, "ilvl " .. entry.minItemLevel .. "+")
					end
					text ..= '   <font color="#8a857c">[' .. table.concat(details, " · ") .. "]</font>"
				end
				line(text, { color = Color3.fromRGB(150, 170, 255) })
			end
		end
		if #view.implicits > 0 then
			separator()
			modBlock(view.implicits, nil)
		end
		if #view.uniqueMods > 0 or #view.prefixes > 0 or #view.suffixes > 0 then
			separator()
		end
		modBlock(view.uniqueMods, nil)
		modBlock(view.prefixes, "Prefix")
		modBlock(view.suffixes, "Suffix")
		if view.flavour then
			separator()
			line(view.flavour, { color = color3({ 175, 96, 37 }), size = Theme.TextSize.Small })
		end
		if state.inspect then
			separator()
			line(
				string.format(
					"id %s · origin %s · %d prefixes / %d suffixes",
					view.id,
					view.origin,
					#view.prefixes,
					#view.suffixes
				),
				{ color = C.TextFaint, size = Theme.TextSize.Small }
			)
		end
	end

	local function renderStats()
		clearChildren(statsCard)
		local lines = lastStats
		statsCard.Visible = lines ~= nil
		for index, text in lines or {} do
			local labelObject = UIKit.label(statsCard, text, {
				size = Theme.TextSize.Small,
				color = if index == 1 then C.GoldBright else C.Text,
				font = if index == 1 then Theme.Fonts.Strong else Theme.Fonts.Mono,
				wrap = true,
			})
			labelObject.LayoutOrder = index
		end
	end

	-- Actions --------------------------------------------------------------------------------
	local function currentRequest(action: string, count: number?): { [string]: any }
		state.itemLevel = level.get()
		return {
			action = action,
			itemLevel = state.itemLevel,
			category = if state.category ~= ANY then state.category else nil,
			baseId = if state.baseId ~= ANY then state.baseId else nil,
			rarity = if state.rarity ~= "Random" then state.rarity else nil,
			quality = state.quality,
			count = count,
		}
	end

	local function send(request: { [string]: any }, onOk: ({ [string]: any }) -> ())
		if busy then
			context.feedback("Still working on the previous request…", "warning")
			return
		end
		busy = true
		context.feedback("Working…", "info")
		task.spawn(function()
			local result = invoke(request)
			busy = false
			if result.ok then
				onOk(result)
			else
				context.feedback("Item Inspector: " .. tostring(result.error), "error")
			end
		end)
	end

	local function generate(request: { [string]: any })
		lastRequest = request
		send(request, function(result)
			lastView = result.view
			lastData = result.data
			renderCard()
			local view = result.view
			context.feedback(
				string.format("Generated %s (%s, item level %d)", view.name, view.rarity, view.itemLevel)
					.. (if result.exhausted then " – affix pool exhausted" else ""),
				"success"
			)
		end)
	end

	local function batch(count: number)
		send(currentRequest("Batch", count), function(result)
			lastStats = result.lines
			renderStats()
			context.feedback(string.format("Generated %d items – statistics below", count), "success")
		end)
	end

	local actions = UIKit.new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 10,
	}, parent)
	UIKit.new("UIGridLayout", {
		CellSize = UDim2.new(0.2, -SP.S, 0, Theme.Size.ControlHeight),
		CellPadding = UDim2.fromOffset(SP.S, SP.S),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, actions)
	local function action(text: string, order: number, tooltip: string, onClick: () -> (), variant: string?)
		UIKit.button(actions, text, {
			variant = variant,
			order = order,
			tooltip = tooltip,
			textSize = Theme.TextSize.Small,
			onClick = onClick,
		})
	end
	action("Generate Item", 1, "Generate one item with the parameters above.", function()
		generate(currentRequest("Generate"))
	end, "primary")
	action("Generate Another", 2, "Repeat the last generation request.", function()
		generate(lastRequest or currentRequest("Generate"))
	end)
	action("Generate 100", 3, "100 items: aggregate statistics only.", function()
		batch(100)
	end)
	action("Generate 1,000", 4, "1,000 items: aggregate statistics only.", function()
		batch(1000)
	end)
	action("Inspect Item", 5, "Show affix tiers, roll ranges, groups and ids.", function()
		state.inspect = not state.inspect
		renderCard()
		context.feedback("Inspect details " .. (if state.inspect then "on" else "off"), "info")
	end)
	action("Print Item Data", 6, "Tooltip text and serialized data → Output.", function()
		local view, data = lastView, lastData
		if not view or not data then
			context.feedback("Generate an item first", "warning")
			return
		end
		print("[ItemInspector]\n" .. ItemPresent.toText(view) .. "\n" .. HttpService:JSONEncode(data))
		context.feedback("Item data printed to Output", "success")
	end)
	action("Print Statistics", 7, "Last batch statistics → Output (once).", function()
		local lines = lastStats
		if not lines then
			context.feedback("Run Generate 100 or 1,000 first", "warning")
			return
		end
		print("[ItemInspector] Generation statistics\n  " .. table.concat(lines, "\n  "))
		context.feedback("Statistics printed to Output", "success")
	end)
	action("Validate Item", 8, "Full server-side validation of the preview item.", function()
		send({ action = "Validate" }, function(result)
			if result.valid then
				context.feedback("✓ Item is valid", "success")
			else
				context.feedback("✗ Invalid: " .. tostring(result.problems[1]), "error")
				print("[ItemInspector] Validation problems:\n  " .. table.concat(result.problems, "\n  "))
			end
		end)
	end)
	action("Serialize Round Trip", 9, "Serialize, deserialize and compare on the server.", function()
		send({ action = "RoundTrip" }, function(result)
			if result.roundTrip then
				context.feedback("✓ Round trip exact (no reroll)", "success")
			else
				context.feedback("✗ Round trip failed: " .. tostring(result.error), "error")
			end
		end)
	end)
	action("Clear Preview", 10, "Discard the preview item.", function()
		send({ action = "Clear" }, function()
			lastView, lastData, lastStats = nil, nil, nil
			renderCard()
			renderStats()
			context.feedback("Preview cleared", "info")
		end)
	end, "ghost")

	-- P2.2 Inventory & Equipment tools (Studio-only InventoryDev remote). Granted items get a
	-- fresh server id and origin "DevGrant"; the client never sends item data.
	UIKit.label(parent, "Inventory & Equipment (Studio test tools)", {
		color = C.Gold,
		font = Theme.Fonts.Heading,
		size = Theme.TextSize.Heading,
		order = 30,
	})
	local inventoryActions = UIKit.new("Frame", {
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 31,
	}, parent)
	UIKit.new("UIGridLayout", {
		CellSize = UDim2.new(0.2, -SP.S, 0, Theme.Size.ControlHeight),
		CellPadding = UDim2.fromOffset(SP.S, SP.S),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, inventoryActions)
	local function inventoryTool(
		text: string,
		order: number,
		tooltip: string,
		request: () -> { [string]: any },
		variant: string?
	)
		UIKit.button(inventoryActions, text, {
			variant = variant,
			order = order,
			tooltip = tooltip,
			textSize = Theme.TextSize.Small,
			onClick = function()
				if busy then
					context.feedback("Still working on the previous request…", "warning")
					return
				end
				busy = true
				task.spawn(function()
					local result = invoke(request(), "InventoryDev")
					busy = false
					if not result.ok then
						context.feedback("Inventory tools: " .. tostring(result.error or "failed"), "error")
						return
					end
					local lines = result.lines or {}
					print("[InventoryDev] " .. text .. "\n  " .. table.concat(lines, "\n  "))
					context.feedback(text .. ": " .. tostring(lines[1] or "done"), "success")
				end)
			end,
		})
	end
	local function simple(toolAction: string): () -> { [string]: any }
		return function()
			return { action = toolAction }
		end
	end
	inventoryTool(
		"Add Preview to Inv.",
		1,
		"Copy the inspected item into your inventory (new id).",
		simple("GrantPreview"),
		"primary"
	)
	inventoryTool("Generate + Grant", 2, "Generate with the parameters above and grant it.", function()
		local request = currentRequest("GenerateGrant")
		request.count = nil
		return request
	end)
	inventoryTool("Grant Starter Set", 3, "Level-1 friendly kit (Normal/Magic).", simple("GrantStarter"))
	inventoryTool("Grant Caster Set", 4, "Archangel caster kit: spell, crit, cast speed, mana.", simple("GrantCaster"))
	inventoryTool("Grant High-Level", 5, "T1 rolls with late requirements (red when unmet).", simple("GrantHighLevel"))
	inventoryTool("Fill Inventory", 6, "Random items into every free slot.", simple("Fill"))
	inventoryTool("Unequip All", 7, "Move equipped items to free inventory slots.", simple("UnequipAll"))
	inventoryTool("Print Inventory", 8, "Inventory slots → Output.", simple("PrintInventory"))
	inventoryTool("Print Equipment", 9, "Equipment (and inactive items) → Output.", simple("PrintEquipment"))
	inventoryTool(
		"Validate Ownership",
		10,
		"Check one-location / owner-registry invariants.",
		simple("ValidateOwnership")
	)
	inventoryTool("Print Stat Contrib.", 11, "Per-item global stat contributions → Output.", simple("PrintStats"))
	inventoryTool("Save Round Trip", 12, "Serialize and restore the session save; compare.", simple("RoundTrip"))
	inventoryTool(
		"Clear Inventory",
		13,
		"Delete every inventory item (Studio test only).",
		simple("ClearInventory"),
		"danger"
	)
	inventoryTool(
		"Clear Equipment",
		14,
		"Delete every equipped item (Studio test only).",
		simple("ClearEquipment"),
		"danger"
	)

	renderCard()
	renderStats()
end

function ItemInspectorController.Init()
	if not RunService:IsStudio() then
		return
	end
	DevPanelController.RegisterPanel(
		"Items & Equipment",
		"Item Inspector (preview only – no gameplay power)",
		1,
		buildPanel
	)
end

return ItemInspectorController
