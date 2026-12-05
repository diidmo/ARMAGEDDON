--!strict
--[[
	HUDController
	Dark-fantasy ARPG HUD: health orb (left), skill hotbar (centre), mana orb (right),
	class name + level, thin golden XP bar, and a death/respawn message.

	- Reads ONLY server-replicated Player attributes (src/shared/PlayerAttributes).
	- Built once per session in a ScreenGui with ResetOnSpawn = false, so respawning never
	  duplicates or breaks it. Attributes live on the Player (not the character), so they
	  survive respawns.
	- One RenderStepped connection smooths orb/XP fills and updates the respawn countdown.
	- Scales with viewport height (UIScale), anchored bottom-centre for any aspect ratio.
	- SetSlotCooldown() is the hook for skill cooldown overlays (M3+).
	- M6: the level line shows XP progress in percent ("MAX LEVEL" at the cap); hovering the XP
	  bar shows current / required XP; a gold badge appears while attribute or skill points are
	  unspent (click it or press C to open the character panel, see OnPointsBadgeClicked).
	- M7: compact Space dodge indicator (not a skill slot) above the hotbar's right side:
	  cooldown fill, "READY" / seconds left, charges when more than one, hover tooltip.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TweenService = game:GetService("TweenService")

local HUDConfig = require(ReplicatedStorage.Shared.Config.HUD)
local PlayerAttributes = require(ReplicatedStorage.Shared.PlayerAttributes)
local IsoMath = require(ReplicatedStorage.Shared.Util.IsoMath)
local ResourcePool = require(ReplicatedStorage.Shared.Util.ResourcePool)

local GUI_NAME = "ArmageddonHUD"
local C = HUDConfig.Colors
local F = HUDConfig.Fonts

-- Layout (pixels at 1080p)
local HUD_WIDTH, HUD_HEIGHT = 780, 216
local ORB_SIZE, ORB_INNER = 156, 132
local PANEL_WIDTH, PANEL_HEIGHT, PANEL_TOP = 520, 100, 64
local SLOT_SIZE, SLOT_GAP, SLOT_LABEL_HEIGHT = 58, 10, 18
local XP_WIDTH, XP_HEIGHT, XP_TOP = 760, 9, 202

local HUDController = {}

type Fill = { frame: Frame, displayed: number, target: number }

local player = Players.LocalPlayer
local healthFill: Fill
local manaFill: Fill
local xpFill: Fill
local healthText: TextLabel
local manaText: TextLabel
local classText: TextLabel
local levelText: TextLabel
local deathFrame: Frame
local deathTimerText: TextLabel
local uiScales: { UIScale } = {}
local slotOverlays: { [string]: Frame } = {}
type SlotParts = { stroke: UIStroke, icon: TextLabel, unavailable: Frame, baseStrokeColor: Color3 }
local slotParts: { [string]: SlotParts } = {}
local FLASH_COLOR = Color3.fromRGB(230, 50, 50)
local FLASH_SECONDS = 0.18
local MESSAGE_SECONDS = 1.2
local slotTooltips: { [string]: { title: string, body: string } } = {}
local tooltipFrame: Frame
local tooltipTitle: TextLabel
local tooltipBody: TextLabel
local messageLabel: TextLabel
local messageTween: Tween? = nil
local pointsBadge: TextButton
local pointsBadgeHandler: (() -> ())? = nil
local xpHovered = false
local dodgeFill: Frame
local dodgeLabel: TextLabel
local dodgeStroke: UIStroke
local dodgeTooltip = { title = "Dodge", body = "" }

local function formatNumber(value: number): string
	local text = tostring(math.floor(value))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	return (formatted:gsub("^,", ""))
end

-- Instance helper ------------------------------------------------------------------------------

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

local function corner(radius: UDim): UICorner
	return create("UICorner", { CornerRadius = radius })
end

local function stroke(color: Color3, thickness: number, transparency: number?): UIStroke
	return create("UIStroke", {
		Color = color,
		Thickness = thickness,
		Transparency = transparency or 0,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

local function verticalGradient(top: Color3, bottom: Color3): UIGradient
	return create("UIGradient", { Color = ColorSequence.new(top, bottom), Rotation = 90 })
end

local function label(props: { [string]: any }): TextLabel
	local defaults: { [string]: any } = {
		BackgroundTransparency = 1,
		TextColor3 = C.Text,
		FontFace = F.Body,
		TextSize = 16,
	}
	for key, value in props do
		defaults[key] = value
	end
	return create("TextLabel", defaults)
end

local function scaled(): UIScale
	local scale = create("UIScale", {})
	table.insert(uiScales, scale)
	return scale
end

-- Building blocks ------------------------------------------------------------------------------

local CIRCLE = UDim.new(0.5, 0)

local function buildOrb(name: string, position: UDim2, fillColor: Color3, darkColor: Color3, emptyColor: Color3)
	local fillFrame = create("Frame", {
		Name = "Fill",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
	}, { verticalGradient(fillColor, darkColor) })

	-- CanvasGroup clips its children to the rounded (circular) corner.
	local liquid = create("CanvasGroup", {
		Name = "Liquid",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(ORB_INNER, ORB_INNER),
		BackgroundColor3 = emptyColor,
		BorderSizePixel = 0,
	}, {
		corner(CIRCLE),
		fillFrame,
		-- Glass highlight
		create("Frame", {
			Name = "Gloss",
			Position = UDim2.fromScale(0.2, 0.07),
			Size = UDim2.fromScale(0.6, 0.32),
			BackgroundColor3 = Color3.new(1, 1, 1),
			BackgroundTransparency = 0.82,
			BorderSizePixel = 0,
		}, {
			corner(CIRCLE),
			create("UIGradient", {
				Rotation = 90,
				Transparency = NumberSequence.new(0, 1),
			}),
		}),
	})

	local text = label({
		Name = "Value",
		Size = UDim2.fromScale(1, 1),
		FontFace = F.Numbers,
		TextSize = 22,
		TextStrokeTransparency = 0.4,
		Text = "",
		ZIndex = 3,
	})

	local orb = create("Frame", {
		Name = name,
		Position = position,
		Size = UDim2.fromOffset(ORB_SIZE, ORB_SIZE),
		BackgroundColor3 = C.Ring,
		BorderSizePixel = 0,
		ZIndex = 2,
	}, {
		corner(CIRCLE),
		verticalGradient(C.Ring, C.GoldDim),
		stroke(C.PanelDark, 2),
		liquid,
		-- Inner gold rim on top of the liquid
		create("Frame", {
			Name = "Rim",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(ORB_INNER, ORB_INNER),
			BackgroundTransparency = 1,
			ZIndex = 2,
		}, { corner(CIRCLE), stroke(C.Gold, 2) }),
		text,
	})

	return orb, { frame = fillFrame, displayed = 1, target = 1 } :: Fill, text
end

local function buildSlot(slot: any, order: number): Frame
	local hasSkill = slot.icon ~= nil
	local overlay = create("Frame", {
		Name = "Cooldown",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = Color3.new(0, 0, 0),
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 3,
	}, { corner(UDim.new(0, 6)) })
	slotOverlays[slot.key] = overlay

	-- Tint shown when the skill cannot be used (not enough mana or dead).
	local unavailable = create("Frame", {
		Name = "Unavailable",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.ManaDark,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 4,
	}, { corner(UDim.new(0, 6)) })
	local baseStrokeColor = if hasSkill then C.Gold else C.GoldDim
	local slotStroke = stroke(baseStrokeColor, 1.5, if hasSkill then 0 else 0.3)
	local icon = label({
		Name = "Icon",
		Size = UDim2.fromScale(1, 1),
		Text = if hasSkill then slot.icon else "+",
		TextColor3 = if hasSkill then slot.iconColor or C.Text else C.SlotEmptyIcon,
		FontFace = F.Numbers,
		TextSize = if hasSkill then 30 else 24,
		ZIndex = 2,
	})
	slotParts[slot.key] =
		{ stroke = slotStroke, icon = icon, unavailable = unavailable, baseStrokeColor = baseStrokeColor }

	local box = create("Frame", {
		Name = "Box",
		Size = UDim2.fromOffset(SLOT_SIZE, SLOT_SIZE),
		BackgroundColor3 = C.PanelDark,
		BorderSizePixel = 0,
	}, {
		corner(UDim.new(0, 6)),
		slotStroke,
		icon,
		overlay,
		unavailable,
	})
	-- Tooltip on hover (content set by SkillController via SetSlotTooltip).
	box.MouseEnter:Connect(function()
		local info = slotTooltips[slot.key]
		if info and tooltipFrame then
			tooltipTitle.Text = info.title
			tooltipBody.Text = info.body
			tooltipFrame.Visible = true
		end
	end)
	box.MouseLeave:Connect(function()
		if tooltipFrame then
			tooltipFrame.Visible = false
		end
	end)

	return create("Frame", {
		Name = "Slot_" .. slot.key,
		LayoutOrder = order,
		Size = UDim2.fromOffset(SLOT_SIZE, SLOT_SIZE + 4 + SLOT_LABEL_HEIGHT),
		BackgroundTransparency = 1,
	}, {
		box,
		label({
			Name = "Key",
			Position = UDim2.fromOffset(0, SLOT_SIZE + 4),
			Size = UDim2.fromOffset(SLOT_SIZE, SLOT_LABEL_HEIGHT),
			Text = slot.key,
			TextColor3 = C.TextDim,
			TextSize = 14,
		}),
	})
end

local function buildGui(): ScreenGui
	local healthOrb, health, hText = buildOrb(
		"HealthOrb",
		UDim2.fromOffset(0, PANEL_TOP + PANEL_HEIGHT / 2 - ORB_SIZE / 2),
		C.Health,
		C.HealthDark,
		C.HealthEmpty
	)
	local manaOrb, mana, mText = buildOrb(
		"ManaOrb",
		UDim2.fromOffset(HUD_WIDTH - ORB_SIZE, PANEL_TOP + PANEL_HEIGHT / 2 - ORB_SIZE / 2),
		C.Mana,
		C.ManaDark,
		C.ManaEmpty
	)
	healthFill, manaFill, healthText, manaText = health, mana, hText, mText

	local slots: { Instance } = {
		create("UIListLayout", {
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			Padding = UDim.new(0, SLOT_GAP),
			SortOrder = Enum.SortOrder.LayoutOrder,
		}),
	}
	for index, slot in HUDConfig.Slots do
		table.insert(slots, buildSlot(slot, index))
	end
	local slotCount = #HUDConfig.Slots

	local panel = create("Frame", {
		Name = "SkillPanel",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, PANEL_TOP),
		Size = UDim2.fromOffset(PANEL_WIDTH, PANEL_HEIGHT),
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
	}, {
		corner(UDim.new(0, 8)),
		stroke(C.GoldDim, 1.5),
		verticalGradient(C.Panel, C.PanelDark),
		create("Frame", {
			Name = "Slots",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(
				slotCount * SLOT_SIZE + (slotCount - 1) * SLOT_GAP,
				SLOT_SIZE + 4 + SLOT_LABEL_HEIGHT
			),
			BackgroundTransparency = 1,
		}, slots),
	})

	classText = label({
		Name = "ClassName",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 0),
		Size = UDim2.fromOffset(320, 28),
		FontFace = F.Title,
		TextSize = 24,
		TextColor3 = C.Gold,
		TextStrokeTransparency = 0.6,
		Text = "",
	})
	levelText = label({
		Name = "Level",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 29),
		Size = UDim2.fromOffset(320, 20),
		TextSize = 17,
		TextColor3 = C.TextDim,
		Text = "",
	})

	-- Celestial ornament: thin gold line with a centre star
	local ornament = create("Frame", {
		Name = "Ornament",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, 55),
		Size = UDim2.fromOffset(240, 1),
		BackgroundColor3 = C.Gold,
		BorderSizePixel = 0,
	}, {
		create("UIGradient", {
			Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.5, 0.2),
				NumberSequenceKeypoint.new(1, 1),
			}),
		}),
		label({
			Name = "Star",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(16, 16),
			Text = "✦",
			TextColor3 = C.Gold,
			TextSize = 14,
		}),
	})

	local xpFrame = create("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		BorderSizePixel = 0,
	}, { corner(UDim.new(0, 4)), verticalGradient(C.Gold, C.XpFill) })
	xpFill = { frame = xpFrame, displayed = 0, target = 0 }

	local xpBar = create("Frame", {
		Name = "ExperienceBar",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, XP_TOP),
		Size = UDim2.fromOffset(XP_WIDTH, XP_HEIGHT),
		BackgroundColor3 = C.XpTrack,
		BorderSizePixel = 0,
	}, { corner(UDim.new(0, 4)), stroke(C.GoldDim, 1, 0.3), xpFrame })

	-- Invisible, taller hover zone over the thin XP bar (tooltip: current / required XP).
	local xpHover = create("Frame", {
		Name = "ExperienceHover",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.5, 0, 0, XP_TOP + XP_HEIGHT / 2),
		Size = UDim2.fromOffset(XP_WIDTH, 22),
		BackgroundTransparency = 1,
	})

	-- Dodge indicator (M7): [SPACE | READY] pill, gold fill shows recharge progress.
	dodgeFill = create("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.GoldDim,
		BackgroundTransparency = 0.35,
		BorderSizePixel = 0,
	}, { corner(UDim.new(0, 5)) })
	dodgeLabel = label({
		Name = "Label",
		Size = UDim2.fromScale(1, 1),
		FontFace = F.Numbers,
		TextSize = 14,
		TextColor3 = C.Text,
		Text = "SPACE · READY",
		ZIndex = 2,
	})
	dodgeStroke = stroke(C.Gold, 1.5)
	local dodgeFrame = create("Frame", {
		Name = "Dodge",
		AnchorPoint = Vector2.new(0, 0),
		Position = UDim2.new(0.5, 104, 0, 30),
		Size = UDim2.fromOffset(112, 26),
		BackgroundColor3 = C.PanelDark,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		ClipsDescendants = true,
	}, { corner(UDim.new(0, 5)), dodgeStroke, dodgeFill, dodgeLabel })
	dodgeFrame.MouseEnter:Connect(function()
		if tooltipFrame and dodgeTooltip.body ~= "" then
			tooltipTitle.Text = dodgeTooltip.title
			tooltipBody.Text = dodgeTooltip.body
			tooltipFrame.Visible = true
		end
	end)
	dodgeFrame.MouseLeave:Connect(function()
		if tooltipFrame then
			tooltipFrame.Visible = false
		end
	end)

	pointsBadge = create("TextButton", {
		Name = "PointsBadge",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, -64),
		Size = UDim2.fromOffset(330, 26),
		BackgroundColor3 = C.PanelDark,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
		AutoButtonColor = true,
		FontFace = F.Numbers,
		TextSize = 16,
		TextColor3 = C.Gold,
		Text = "",
		Visible = false,
	}, { corner(UDim.new(0, 6)), stroke(C.Gold, 1.5) })
	pointsBadge.Activated:Connect(function()
		if pointsBadgeHandler then
			pointsBadgeHandler()
		end
	end)

	tooltipTitle = label({
		Name = "Title",
		Size = UDim2.new(1, 0, 0, 24),
		FontFace = F.Title,
		TextSize = 19,
		TextColor3 = C.Gold,
		TextXAlignment = Enum.TextXAlignment.Left,
		Text = "",
	})
	tooltipBody = label({
		Name = "Body",
		Position = UDim2.fromOffset(0, 26),
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		TextSize = 15,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		Text = "",
	})
	tooltipFrame = create("Frame", {
		Name = "Tooltip",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0, PANEL_TOP - 10),
		Size = UDim2.fromOffset(300, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = C.PanelDark,
		BackgroundTransparency = 0.05,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 20,
	}, {
		corner(UDim.new(0, 6)),
		stroke(C.GoldDim, 1.5),
		create("UIPadding", {
			PaddingTop = UDim.new(0, 8),
			PaddingBottom = UDim.new(0, 8),
			PaddingLeft = UDim.new(0, 10),
			PaddingRight = UDim.new(0, 10),
		}),
		tooltipTitle,
		tooltipBody,
	})
	messageLabel = label({
		Name = "SkillMessage",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0, -6),
		Size = UDim2.fromOffset(600, 26),
		FontFace = F.Numbers,
		TextSize = 20,
		TextColor3 = FLASH_COLOR,
		TextStrokeTransparency = 0.4,
		TextTransparency = 1,
		TextStrokeColor3 = Color3.new(0, 0, 0),
		Text = "",
	})

	local hud = create("Frame", {
		Name = "BottomHUD",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -HUDConfig.BottomMargin),
		Size = UDim2.fromOffset(HUD_WIDTH, HUD_HEIGHT),
		BackgroundTransparency = 1,
	}, {
		scaled(),
		classText,
		levelText,
		ornament,
		panel,
		healthOrb,
		manaOrb,
		xpBar,
		xpHover,
		dodgeFrame,
		pointsBadge,
		tooltipFrame,
		messageLabel,
	})
	xpHover.MouseEnter:Connect(function()
		xpHovered = true
		HUDController.RefreshExperienceTooltip()
	end)
	xpHover.MouseLeave:Connect(function()
		xpHovered = false
		tooltipFrame.Visible = false
	end)

	deathTimerText = label({
		Name = "Timer",
		Position = UDim2.fromOffset(0, 64),
		Size = UDim2.new(1, 0, 0, 30),
		TextSize = 22,
		TextColor3 = C.TextDim,
		Text = "",
	})
	deathFrame = create("Frame", {
		Name = "DeathMessage",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.38),
		Size = UDim2.fromOffset(640, 100),
		BackgroundTransparency = 1,
		Visible = false,
	}, {
		scaled(),
		label({
			Name = "Title",
			Size = UDim2.new(1, 0, 0, 60),
			FontFace = F.Title,
			TextSize = 46,
			TextColor3 = C.Death,
			TextStrokeTransparency = 0.3,
			Text = "YOU HAVE FALLEN",
		}),
		deathTimerText,
	})

	return create("ScreenGui", {
		Name = GUI_NAME,
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 10,
	}, { hud, deathFrame })
end

-- Updates --------------------------------------------------------------------------------------

local function getNumber(name: string, default: number): number
	local value = player:GetAttribute(name)
	return if type(value) == "number" and value == value then value else default
end

local function ratio(current: number, max: number): number
	return if max > 0 then IsoMath.clamp(current / max, 0, 1) else 0
end

local function refresh()
	local alive = player:GetAttribute(PlayerAttributes.Alive) == true
	local health = getNumber(PlayerAttributes.Health, 0)
	local maxHealth = getNumber(PlayerAttributes.MaxHealth, 0)
	local mana = getNumber(PlayerAttributes.Mana, 0)
	local maxMana = getNumber(PlayerAttributes.MaxMana, 0)

	healthFill.target = if alive then ratio(health, maxHealth) else 0
	manaFill.target = ratio(mana, maxMana)
	healthText.Text = string.format("%d\n/ %d", ResourcePool.displayHealth(health, alive), math.floor(maxHealth + 0.5))
	manaText.Text = string.format("%d\n/ %d", ResourcePool.displayMana(mana), math.floor(maxMana + 0.5))

	local classId = player:GetAttribute(PlayerAttributes.ClassId)
	classText.Text = if type(classId) == "string" then string.upper(classId) else ""
	local level = getNumber(PlayerAttributes.Level, 1)
	local experience = getNumber(PlayerAttributes.Experience, 0)
	local toNext = getNumber(PlayerAttributes.ExperienceToNext, 0)
	local isMax = level >= getNumber(PlayerAttributes.MaxLevel, math.huge) or toNext <= 0
	if isMax then
		levelText.Text = string.format("LEVEL %d  ·  MAX LEVEL", level)
		xpFill.target = 1
	else
		local fraction = ratio(experience, toNext)
		levelText.Text = string.format("LEVEL %d  ·  %.1f%%", level, math.floor(fraction * 1000) / 10)
		xpFill.target = fraction
	end

	local attributePoints = getNumber(PlayerAttributes.UnspentAttributePoints, 0)
	local skillPoints = getNumber(PlayerAttributes.UnspentSkillPoints, 0)
	local parts = {}
	if attributePoints > 0 then
		table.insert(parts, string.format("%d attribute", attributePoints))
	end
	if skillPoints > 0 then
		table.insert(parts, string.format("%d skill", skillPoints))
	end
	pointsBadge.Visible = #parts > 0
	pointsBadge.Text = if #parts > 0 then "✦ " .. table.concat(parts, " · ") .. " points  [C]" else ""
	HUDController.RefreshExperienceTooltip()

	deathFrame.Visible = not alive and player:GetAttribute(PlayerAttributes.RespawnAt) ~= nil
end

local function stepFill(fill: Fill, alpha: number, vertical: boolean)
	local delta = fill.target - fill.displayed
	if math.abs(delta) < 1e-4 then
		if fill.displayed == fill.target then
			return
		end
		fill.displayed = fill.target
	else
		fill.displayed += delta * alpha
	end
	fill.frame.Size = if vertical then UDim2.fromScale(1, fill.displayed) else UDim2.fromScale(fill.displayed, 1)
end

local function onRenderStepped(dt: number)
	local alpha = IsoMath.dampAlpha(HUDConfig.FillSharpness, dt)
	stepFill(healthFill, alpha, true)
	stepFill(manaFill, alpha, true)
	stepFill(xpFill, alpha, false)

	local camera = workspace.CurrentCamera
	if camera then
		local scale =
			IsoMath.clamp(camera.ViewportSize.Y / HUDConfig.ReferenceHeight, HUDConfig.MinScale, HUDConfig.MaxScale)
		for _, uiScale in uiScales do
			if uiScale.Scale ~= scale then
				uiScale.Scale = scale
			end
		end
	end

	if deathFrame.Visible then
		local respawnAt = getNumber(PlayerAttributes.RespawnAt, 0)
		local remaining = math.max(0, math.ceil(respawnAt - workspace:GetServerTimeNow()))
		deathTimerText.Text = if remaining > 0 then string.format("Respawning in %d...", remaining) else "Respawning..."
	end
end

-- Lifecycle ------------------------------------------------------------------------------------

function HUDController.Start()
	-- Hide Roblox's default health bar; our orb replaces it.
	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Health, false)
	end)

	local playerGui = player:WaitForChild("PlayerGui")
	-- Never allow two HUDs (e.g. after a Rojo hot-reload of this script).
	local existing = playerGui:FindFirstChild(GUI_NAME)
	if existing then
		existing:Destroy()
	end

	local gui = buildGui()
	gui.Parent = playerGui

	local watched = {
		PlayerAttributes.Health,
		PlayerAttributes.MaxHealth,
		PlayerAttributes.Mana,
		PlayerAttributes.MaxMana,
		PlayerAttributes.Alive,
		PlayerAttributes.RespawnAt,
		PlayerAttributes.ClassId,
		PlayerAttributes.Level,
		PlayerAttributes.Experience,
		PlayerAttributes.ExperienceToNext,
		PlayerAttributes.MaxLevel,
		PlayerAttributes.UnspentAttributePoints,
		PlayerAttributes.UnspentSkillPoints,
	}
	for _, name in watched do
		player:GetAttributeChangedSignal(name):Connect(refresh)
	end
	refresh()
	-- Start fills at their real values instead of animating from defaults.
	for _, fill in { healthFill, manaFill, xpFill } do
		fill.displayed = fill.target
	end
	healthFill.frame.Size = UDim2.fromScale(1, healthFill.displayed)
	manaFill.frame.Size = UDim2.fromScale(1, manaFill.displayed)
	xpFill.frame.Size = UDim2.fromScale(xpFill.displayed, 1)

	RunService.RenderStepped:Connect(onRenderStepped)
end

-- XP tooltip text while the XP bar is hovered.
function HUDController.RefreshExperienceTooltip()
	if not xpHovered or not tooltipFrame then
		return
	end
	local level = getNumber(PlayerAttributes.Level, 1)
	local toNext = getNumber(PlayerAttributes.ExperienceToNext, 0)
	tooltipTitle.Text = "Experience"
	if level >= getNumber(PlayerAttributes.MaxLevel, math.huge) or toNext <= 0 then
		tooltipBody.Text = string.format("Level %d\nMAX LEVEL", level)
	else
		local experience = getNumber(PlayerAttributes.Experience, 0)
		tooltipBody.Text = string.format(
			"Level %d\n%s / %s XP\n%s XP to level %d",
			level,
			formatNumber(experience),
			formatNumber(toNext),
			formatNumber(toNext - experience),
			level + 1
		)
	end
	tooltipFrame.Visible = true
end

--[[
	Dodge indicator (DodgeController, every frame). fraction: 1 = just used, 0 = ready.
	secondsLeft until the next charge; charges / maxCharges (count shown only if max > 1).
]]
function HUDController.SetDodgeState(fraction: number, secondsLeft: number, charges: number, maxCharges: number)
	if not dodgeFill then
		return
	end
	local f = IsoMath.clamp(fraction, 0, 1)
	local ready = charges > 0
	dodgeFill.Size = UDim2.fromScale(1 - f, 1)
	dodgeFill.BackgroundColor3 = if ready then C.GoldDim else C.XpTrack
	local text
	if ready then
		text = if maxCharges > 1 then string.format("SPACE · READY ×%d", charges) else "SPACE · READY"
	else
		text = string.format("SPACE · %.1fs", math.max(0, secondsLeft))
	end
	if dodgeLabel.Text ~= text then
		dodgeLabel.Text = text
	end
	dodgeLabel.TextColor3 = if ready then C.Text else C.TextDim
	dodgeStroke.Color = if ready then C.Gold else C.GoldDim
end

function HUDController.SetDodgeTooltip(title: string, body: string)
	dodgeTooltip.title = title
	dodgeTooltip.body = body
end

-- Called when the "points available" badge is clicked (CharacterPanelController opens itself).
function HUDController.OnPointsBadgeClicked(handler: () -> ())
	pointsBadgeHandler = handler
end

-- Cooldown overlay hook for skills (M3+). fraction: 0 = ready, 1 = full cooldown.
function HUDController.SetSlotCooldown(slotKey: string, fraction: number)
	local overlay = slotOverlays[slotKey]
	if not overlay then
		return
	end
	local f = IsoMath.clamp(fraction, 0, 1)
	overlay.Visible = f > 0
	overlay.Size = UDim2.fromScale(1, f)
end

-- Dims the slot (blue tint) when the skill cannot be used: not enough mana or dead.
function HUDController.SetSlotUnavailable(slotKey: string, unavailable: boolean)
	local parts = slotParts[slotKey]
	if parts and parts.unavailable.Visible ~= unavailable then
		parts.unavailable.Visible = unavailable
		parts.icon.TextTransparency = if unavailable then 0.45 else 0
	end
end

-- Brief red border flash: a cast was refused (e.g. not enough mana).
function HUDController.FlashSlot(slotKey: string)
	local parts = slotParts[slotKey]
	if not parts then
		return
	end
	parts.stroke.Color = FLASH_COLOR
	parts.stroke.Thickness = 3
	task.delay(FLASH_SECONDS, function()
		parts.stroke.Color = parts.baseStrokeColor
		parts.stroke.Thickness = 1.5
	end)
end

-- Tooltip content for a hotbar slot (shown while the mouse hovers the slot).
function HUDController.SetSlotTooltip(slotKey: string, title: string, body: string)
	slotTooltips[slotKey] = { title = title, body = body }
	if tooltipFrame and tooltipFrame.Visible and tooltipTitle.Text == title then
		tooltipBody.Text = body
	end
end

-- Short red message above the HUD, e.g. "Flame of Judgment: No enemies in range".
function HUDController.ShowMessage(text: string)
	if not messageLabel then
		return
	end
	if messageTween then
		messageTween:Cancel()
	end
	messageLabel.Text = text
	messageLabel.TextTransparency = 0
	messageLabel.TextStrokeTransparency = 0.4
	local tween = TweenService:Create(
		messageLabel,
		TweenInfo.new(0.4, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, MESSAGE_SECONDS),
		{ TextTransparency = 1, TextStrokeTransparency = 1 }
	)
	messageTween = tween
	tween:Play()
end

return HUDController
