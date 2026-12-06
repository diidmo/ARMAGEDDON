--!strict
--[[
	CharacterPanelController – character sheet (M6), toggled with C (or the HUD points badge).

	- DISPLAY ONLY: every number comes from server-published Player attributes (level, XP,
	  points, attributes, derived stats) or from SkillController's resolved skills (which use
	  the same CharacterStats/SkillResolver pipeline as the server). Nothing is recalculated
	  here and no statistic is invented.
	- "+1" / "+10" buttons send AllocateAttribute(attributeId, amount) intent; the server
	  validates and applies. "+10" becomes "+N" when fewer than 10 points remain.
	- Every frame is Active and the buttons are GuiButtons, so clicks on the panel are
	  "gameProcessed" and never cast skills. The panel never pauses the server.
	- Built once (ResetOnSpawn = false): respawning never duplicates it.
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local AttributesConfig = require(ReplicatedStorage.Shared.Config.Attributes)
local ClassesConfig = require(ReplicatedStorage.Shared.Config.Classes)
local HUDConfig = require(ReplicatedStorage.Shared.Config.HUD)
local SkillsConfig = require(ReplicatedStorage.Shared.Config.Skills)
local Net = require(ReplicatedStorage.Shared.Net)
local PlayerAttributes = require(ReplicatedStorage.Shared.PlayerAttributes)
local IsoMath = require(ReplicatedStorage.Shared.Util.IsoMath)
local SkillResolver = require(ReplicatedStorage.Shared.Util.SkillResolver)
local HUDController = require(script.Parent.HUDController)
local InputController = require(script.Parent.InputController)
local SkillController = require(script.Parent.SkillController)
local AudioController = require(script.Parent.AudioController)

local GUI_NAME = "ArmageddonCharacterPanel"
local TOGGLE_KEY = Enum.KeyCode.C
local PANEL_WIDTH, PANEL_HEIGHT = 440, 700 -- pixels at 1080p (scaled like the HUD)
local ROW_HEIGHT, BUTTON_WIDTH = 30, 46
local BULK_AMOUNT = 10
local C = HUDConfig.Colors
local F = HUDConfig.Fonts

-- How each derived stat is described (per-point descriptions and the stats list).
local STAT_TEXT: { [string]: { label: string, percent: boolean, suffix: string? } } = {
	maxLife = { label = "Maximum Life", percent = false },
	maxMana = { label = "Maximum Mana", percent = false },
	lifeRegen = { label = "Life Regeneration", percent = false, suffix = "/s" },
	manaRegen = { label = "Mana Regeneration", percent = false, suffix = "/s" },
	increasedPhysicalAttackDamage = { label = "increased Physical Attack Damage", percent = true },
	increasedSpellDamage = { label = "increased Spell Damage", percent = true },
	increasedAttackSpeed = { label = "increased Attack Speed", percent = true },
	-- P2.2 equipment stats
	increasedHolyDamage = { label = "increased Holy Damage", percent = true },
	increasedCritChance = { label = "increased Critical Strike Chance", percent = true },
	addedCritMultiplier = { label = "to Critical Strike Multiplier", percent = true },
	increasedCastSpeed = { label = "increased Cast Speed (cast time only, not cooldowns)", percent = true },
	movementSpeedMultiplier = { label = "Movement Speed", percent = false, suffix = "×" },
}
-- P2.2 resistances: shown, capped at 75%, NO damage mitigation yet (display only).
local RESISTANCE_ORDER = {
	{ "fireResistance", "Fire" },
	{ "coldResistance", "Cold" },
	{ "lightningResistance", "Lightning" },
	{ "holyResistance", "Holy" },
	{ "chaosResistance", "Chaos" },
}
local STAT_ORDER = {
	"maxLife",
	"maxMana",
	"lifeRegen",
	"manaRegen",
	"increasedPhysicalAttackDamage",
	"increasedSpellDamage",
	"increasedAttackSpeed",
	"increasedHolyDamage",
	"increasedCritChance",
	"addedCritMultiplier",
	"increasedCastSpeed",
	"movementSpeedMultiplier",
}
-- Stats published under other attribute names.
local STAT_ATTRIBUTE: { [string]: string } = {
	maxLife = PlayerAttributes.MaxHealth,
	maxMana = PlayerAttributes.MaxMana,
}
for statKey, attributeName in PlayerAttributes.Stats do
	STAT_ATTRIBUTE[statKey] = attributeName
end

local REASON_TEXT: { [string]: string } = {
	NotEnoughPoints = "Not enough attribute points",
	InvalidAmount = "Invalid amount",
	InvalidAttribute = "Unknown attribute",
	NoProfile = "Character not loaded",
}

local CharacterPanelController = {}

type AttributeRow = { value: TextLabel, plusOne: TextButton, plusBulk: TextButton }

local player = Players.LocalPlayer
local gui: ScreenGui
local panel: Frame
local uiScale: UIScale
local headerInfo: TextLabel
local pointsText: TextLabel
local statusText: TextLabel
local statsText: TextLabel
local skillsText: TextLabel
local attributeRows: { [string]: AttributeRow } = {}
local allocateEvent: RemoteEvent

local function create(className: string, props: { [string]: any }, children: { Instance }?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if children then
		for _, child in children do
			child.Parent = instance
		end
	end
	return instance
end

local function text(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		FontFace = F.Body,
		TextColor3 = C.Text,
		TextSize = 16,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, 20),
	}
	for key, value in props do
		defaults[key] = value
	end
	return create("TextLabel", defaults)
end

local function getNumber(name: string, default: number): number
	local value = player:GetAttribute(name)
	return if type(value) == "number" and value == value then value else default
end

local function formatNumber(value: number): string
	local whole = tostring(math.floor(value))
	local formatted = whole:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

local function formatStat(statKey: string, value: number): string
	local info = STAT_TEXT[statKey]
	if info.percent then
		return string.format("%.1f%% %s", value * 100, info.label)
	end
	if info.suffix == "×" then
		return string.format("%s: ×%.2f", info.label, value)
	end
	local number = if value % 1 == 0 then formatNumber(value) else string.format("%.2f", value)
	return string.format("%s: %s%s", info.label, number, info.suffix or "")
end

-- "+0.5% increased Spell Damage, +1 Maximum Mana" built from Config/Attributes.PerPoint.
local function perPointDescription(attributeId: string): string
	local parts = {}
	for _, statKey in STAT_ORDER do
		local amount = AttributesConfig.PerPoint[attributeId][statKey]
		if amount then
			local info = STAT_TEXT[statKey]
			if info.percent then
				table.insert(parts, string.format("+%g%% %s", amount * 100, info.label))
			else
				table.insert(parts, string.format("+%g %s%s", amount, info.label, info.suffix or ""))
			end
		end
	end
	return "Per point: " .. table.concat(parts, ", ")
end

local function sectionTitle(title: string, order: number): TextLabel
	return text({
		Name = "Section_" .. title,
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 26),
		FontFace = F.Title,
		TextSize = 18,
		TextColor3 = C.Gold,
		Text = title,
	})
end

local function smallButton(name: string, position: UDim2): TextButton
	return create("TextButton", {
		Name = name,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = position,
		Size = UDim2.fromOffset(BUTTON_WIDTH, ROW_HEIGHT - 6),
		BackgroundColor3 = C.Panel,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		FontFace = F.Numbers,
		TextSize = 15,
		TextColor3 = C.Gold,
		Text = "",
	}, {
		create("UICorner", { CornerRadius = UDim.new(0, 4) }),
		create("UIStroke", { Color = C.GoldDim, Thickness = 1, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
	})
end

local function showStatus(message: string)
	statusText.Text = message
	local shown = message
	task.delay(2.5, function()
		if statusText.Text == shown then
			statusText.Text = ""
		end
	end)
end

local function allocate(attributeId: string, amount: number)
	if amount <= 0 then
		return
	end
	allocateEvent:FireServer(attributeId, amount)
end

local function buildAttributeRow(attributeId: string, order: number): Frame
	local value = text({
		Name = "Value",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -(BUTTON_WIDTH * 2 + 16), 0, 0),
		Size = UDim2.fromOffset(110, ROW_HEIGHT),
		FontFace = F.Numbers,
		TextSize = 18,
		TextXAlignment = Enum.TextXAlignment.Right,
		Text = "0",
	})
	local plusOne = smallButton("PlusOne", UDim2.new(1, -(BUTTON_WIDTH + 6), 0, ROW_HEIGHT / 2))
	plusOne.Text = "+1"
	local plusBulk = smallButton("PlusBulk", UDim2.new(1, 0, 0, ROW_HEIGHT / 2))
	plusBulk.Text = "+10"
	attributeRows[attributeId] = { value = value, plusOne = plusOne, plusBulk = plusBulk }

	plusOne.Activated:Connect(function()
		allocate(attributeId, math.min(1, getNumber(PlayerAttributes.UnspentAttributePoints, 0)))
	end)
	plusBulk.Activated:Connect(function()
		allocate(attributeId, math.min(BULK_AMOUNT, getNumber(PlayerAttributes.UnspentAttributePoints, 0)))
	end)

	return create("Frame", {
		Name = "Attribute_" .. attributeId,
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, ROW_HEIGHT + 18),
		BackgroundTransparency = 1,
		Active = true,
	}, {
		text({
			Name = "Name",
			Size = UDim2.new(1, -(BUTTON_WIDTH * 2 + 130), 0, ROW_HEIGHT),
			FontFace = F.Numbers,
			TextSize = 18,
			Text = AttributesConfig.DisplayNames[attributeId],
		}),
		value,
		plusOne,
		plusBulk,
		text({
			Name = "Description",
			Position = UDim2.fromOffset(0, ROW_HEIGHT - 2),
			Size = UDim2.new(1, 0, 0, 18),
			TextSize = 13,
			TextColor3 = C.TextDim,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = perPointDescription(attributeId),
		}),
	})
end

local function build(): ScreenGui
	uiScale = create("UIScale", {})
	local content = create("ScrollingFrame", {
		Name = "Content",
		Position = UDim2.fromOffset(0, 44),
		Size = UDim2.new(1, 0, 1, -44),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 5,
		ScrollBarImageColor3 = C.GoldDim,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Active = true,
	}, {
		create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }),
		create("UIPadding", { PaddingRight = UDim.new(0, 10) }),
	})

	headerInfo = text({
		Name = "Info",
		LayoutOrder = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		Text = "",
	})
	headerInfo.Parent = content
	pointsText = text({
		Name = "Points",
		LayoutOrder = 2,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		FontFace = F.Numbers,
		TextColor3 = C.Gold,
		TextWrapped = true,
		Text = "",
	})
	pointsText.Parent = content

	sectionTitle("Attributes", 10).Parent = content
	for index, attributeId in AttributesConfig.Order do
		buildAttributeRow(attributeId, 10 + index).Parent = content
	end
	statusText = text({
		Name = "Status",
		LayoutOrder = 19,
		TextSize = 14,
		TextColor3 = C.Death,
		Text = "",
	})
	statusText.Parent = content

	sectionTitle("Statistics", 20).Parent = content
	statsText = text({
		Name = "Stats",
		LayoutOrder = 21,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		LineHeight = 1.15,
		Text = "",
	})
	statsText.Parent = content

	sectionTitle("Skills", 30).Parent = content
	skillsText = text({
		Name = "Skills",
		LayoutOrder = 31,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		LineHeight = 1.15,
		Text = "",
	})
	skillsText.Parent = content

	local closeButton = create("TextButton", {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 0, 0, 0),
		Size = UDim2.fromOffset(32, 32),
		BackgroundColor3 = C.Panel,
		BorderSizePixel = 0,
		FontFace = F.Numbers,
		TextSize = 18,
		TextColor3 = C.Gold,
		Text = "✕",
	}, { create("UICorner", { CornerRadius = UDim.new(0, 4) }) })
	closeButton.Activated:Connect(function()
		CharacterPanelController.SetOpen(false)
	end)

	panel = create("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 24, 0.5, 0),
		Size = UDim2.fromOffset(PANEL_WIDTH, PANEL_HEIGHT),
		BackgroundColor3 = C.PanelDark,
		BackgroundTransparency = 0.04,
		BorderSizePixel = 0,
		Active = true, -- sinks clicks: interacting with the panel never casts
		Visible = false,
	}, {
		uiScale,
		create("UICorner", { CornerRadius = UDim.new(0, 8) }),
		create("UIStroke", { Color = C.Gold, Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
		create("UIGradient", { Color = ColorSequence.new(C.Panel, C.PanelDark), Rotation = 90 }),
		create("UIPadding", {
			PaddingTop = UDim.new(0, 12),
			PaddingBottom = UDim.new(0, 12),
			PaddingLeft = UDim.new(0, 16),
			PaddingRight = UDim.new(0, 12),
		}),
		text({
			Name = "Title",
			Size = UDim2.new(1, -40, 0, 32),
			FontFace = F.Title,
			TextSize = 24,
			TextColor3 = C.Gold,
			Text = "CHARACTER  [C]",
		}),
		closeButton,
		content,
	})

	return create("ScreenGui", {
		Name = GUI_NAME,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 15,
	}, { panel })
end

local function skillLines(): string
	local classId = player:GetAttribute(PlayerAttributes.ClassId)
	local class = if type(classId) == "string" then ClassesConfig[classId] else nil
	if not class then
		return ""
	end
	local lines = {}
	for _, skillId in class.skills do
		local skill = SkillsConfig[skillId]
		local resolved = SkillController.GetResolved(skillId)
		if skill and resolved then
			local low, high = SkillController.DamageRange(resolved)
			local line = string.format(
				"%s: %d–%d %s\n   Crit %.1f%% ×%.2f · cooldown %.2fs",
				skill.displayName,
				low,
				high,
				resolved.damageType,
				resolved.critChance * 100,
				resolved.critMultiplier,
				resolved.cooldown
			)
			if skill.beam and resolved.splashFraction > 0 then
				line ..= string.format(
					"\n   Splash (%d%%): %d–%d",
					math.floor(resolved.splashFraction * 100 + 0.5),
					SkillResolver.splashDamage(low, resolved.splashFraction),
					SkillResolver.splashDamage(high, resolved.splashFraction)
				)
			end
			table.insert(lines, line)
		end
	end
	return table.concat(lines, "\n")
end

local function refresh()
	if not panel then
		return
	end
	local classId = player:GetAttribute(PlayerAttributes.ClassId)
	local class = if type(classId) == "string" then ClassesConfig[classId] else nil
	local level = getNumber(PlayerAttributes.Level, 1)
	local experience = getNumber(PlayerAttributes.Experience, 0)
	local toNext = getNumber(PlayerAttributes.ExperienceToNext, 0)
	local isMax = level >= getNumber(PlayerAttributes.MaxLevel, math.huge) or toNext <= 0
	headerInfo.Text = string.format(
		"%s  ·  Level %d\n%s",
		if class then class.displayName else "—",
		level,
		if isMax
			then "Experience: MAX LEVEL"
			else string.format("Experience: %s / %s", formatNumber(experience), formatNumber(toNext))
	)

	local unspent = getNumber(PlayerAttributes.UnspentAttributePoints, 0)
	pointsText.Text = string.format(
		"Attribute points: %d    Skill points: %d",
		unspent,
		getNumber(PlayerAttributes.UnspentSkillPoints, 0)
	)

	for attributeId, row in attributeRows do
		-- P2.2: allocated points + bonus points from active equipment (shown separately).
		local base = getNumber(PlayerAttributes.Attributes[attributeId], 0)
		local bonus = getNumber(PlayerAttributes.BonusAttributes[attributeId], 0)
		row.value.Text = if bonus ~= 0
			then string.format("%d <font color='#78C478'>(+%d)</font>", base + bonus, bonus)
			else tostring(base)
		row.value.RichText = true
		local canSpend = unspent > 0
		row.plusOne.Visible = canSpend
		row.plusBulk.Visible = canSpend
		row.plusBulk.Text = "+" .. tostring(math.min(BULK_AMOUNT, unspent))
	end

	local statLines = {}
	for _, statKey in STAT_ORDER do
		table.insert(statLines, formatStat(statKey, getNumber(STAT_ATTRIBUTE[statKey], 0)))
	end
	local resistances = {}
	for _, entry in RESISTANCE_ORDER do
		table.insert(
			resistances,
			string.format("%s %d%%", entry[2], math.floor(getNumber(PlayerAttributes.Stats[entry[1]], 0) + 0.5))
		)
	end
	table.insert(statLines, "Resistances: " .. table.concat(resistances, ", "))
	table.insert(statLines, "   (cap 75%; resistances do not reduce damage yet)")
	-- Reserved equipment stats: aggregated from items but without a gameplay effect yet.
	local okJson, reserved = pcall(function()
		return HttpService:JSONDecode(tostring(player:GetAttribute(PlayerAttributes.ReservedItemStats) or "{}"))
	end)
	if okJson and type(reserved) == "table" and next(reserved) then
		local names = {}
		for stat, value in reserved do
			table.insert(names, string.format("%s %s", stat, tostring(math.floor(value * 1000 + 0.5) / 1000)))
		end
		table.sort(names)
		table.insert(statLines, "Reserved (no effect yet): " .. table.concat(names, ", "))
	end
	statsText.Text = table.concat(statLines, "\n")
	skillsText.Text = skillLines()
end

function CharacterPanelController.IsOpen(): boolean
	return panel ~= nil and panel.Visible
end

function CharacterPanelController.SetOpen(open: boolean)
	if not panel then
		return
	end
	local changed = panel.Visible ~= open
	panel.Visible = open
	if open then
		refresh()
	end
	if changed then
		AudioController.Play(if open then "UIOpen" else "UIClick") -- M9 UI sounds
	end
end

function CharacterPanelController.Toggle()
	CharacterPanelController.SetOpen(not CharacterPanelController.IsOpen())
end

function CharacterPanelController.Start()
	allocateEvent = Net.event("AllocateAttribute")
	local playerGui = player:WaitForChild("PlayerGui")
	local existing = playerGui:FindFirstChild(GUI_NAME)
	if existing then
		existing:Destroy()
	end
	gui = build()
	gui.Parent = playerGui

	Net.event("AllocateResult").OnClientEvent:Connect(function(ok: boolean, reason: string?)
		if not ok then
			showStatus(REASON_TEXT[reason or ""] or "Allocation refused")
		end
	end)

	local watched = {
		PlayerAttributes.ClassId,
		PlayerAttributes.Level,
		PlayerAttributes.MaxLevel,
		PlayerAttributes.Experience,
		PlayerAttributes.ExperienceToNext,
		PlayerAttributes.UnspentAttributePoints,
		PlayerAttributes.UnspentSkillPoints,
	}
	for _, attributeName in PlayerAttributes.Attributes do
		table.insert(watched, attributeName)
	end
	for _, attributeName in STAT_ATTRIBUTE do
		table.insert(watched, attributeName)
	end
	for _, attributeName in PlayerAttributes.BonusAttributes do
		table.insert(watched, attributeName)
	end
	table.insert(watched, PlayerAttributes.ReservedItemStats)
	for _, attributeName in watched do
		player:GetAttributeChangedSignal(attributeName):Connect(function()
			if panel.Visible then
				refresh()
			end
		end)
	end
	SkillController.OnResolvedChanged(function()
		if panel.Visible then
			refresh()
		end
	end)

	UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if gameProcessed or InputController.IsTyping() then
			return
		end
		if input.KeyCode == TOGGLE_KEY then
			CharacterPanelController.Toggle()
		end
	end)
	HUDController.OnPointsBadgeClicked(function()
		CharacterPanelController.SetOpen(true)
	end)

	-- Same viewport scaling as the HUD.
	RunService.RenderStepped:Connect(function()
		local camera = workspace.CurrentCamera
		if camera and panel.Visible then
			local scale =
				IsoMath.clamp(camera.ViewportSize.Y / HUDConfig.ReferenceHeight, HUDConfig.MinScale, HUDConfig.MaxScale)
			if uiScale.Scale ~= scale then
				uiScale.Scale = scale
			end
		end
	end)
end

return CharacterPanelController
