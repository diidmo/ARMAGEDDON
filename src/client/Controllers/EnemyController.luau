--!strict
--[[
	EnemyController – renders server-simulated enemies (cosmetic only, never gameplay).

	- Reliable EnemyEvents create/remove/update enemies; unreliable EnemySnapshot packets give
	  positions. Each enemy keeps a few timestamped samples and is drawn InterpolationDelay
	  seconds in the past, interpolating between samples (smooth at 15 Hz updates, tolerant of
	  lost or reordered packets: older sequences are ignored).
	- Full sync: requested on start (late join) and whenever snapshots keep naming an enemy we
	  do not know. Snapshots of enemies removed moments ago are ignored (no ghosts).
	- Models are original low-poly placeholder demons built from plain Parts, POOLED (reused,
	  never destroyed) and moved with ONE workspace:BulkMoveTo call per frame. All parts are
	  anchored, non-collidable and non-queryable, so they never affect physics or aiming.
	- Feedback: spawn rise, chase bob, windup (arms raised + ground telegraph), strike, hit
	  flash, health bar when damaged, death collapse + burst.
	- ProbeSegment() lets EffectsController stop projectile visuals at the enemy the player sees.
	- M7: one model definition per enemy type (MODELS), pooled per type. Infernal Imp: small
	  original low-poly imp (big head, glowing orange eyes, pale curved horns, thin clawed arms);
	  ranged windup = arms forward + a growing fire orb with light + a short ground aim line.
	- M8: The Gatekeeper – original low-poly boss (~11 studs): black obsidian armour plates with
	  glowing crimson cracks, large curved horns, glowing eyes, a massive two-handed infernal axe.
	  Boss poses follow the current boss attack ("B" messages): Infernal Slam raises the axe
	  overhead and smashes it down, Crescent Cleave winds the body back and sweeps the axe,
	  Infernal Nova raises the arms and gathers a fire orb above the head. Boss messages
	  (B/X/P/L) are forwarded to BossController (telegraphs, impacts, portals, HUD). The boss has
	  no floating health bar (the boss HUD shows it).
	- M9: deaths add pooled ash + ember bursts (VfxController) at the start and midway through
	  the collapse; a killed boss forwards { "K", id, x, z } to BossController (death
	  eruption) – purely cosmetic, victory is driven by the server state. Summon vortex
	  messages L / C are forwarded too. Audio hooks: DemonAttack (melee telegraph), DemonDeath.
	To replace a placeholder model later, change its MODELS entry only.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local ArenaConfig = require(ReplicatedStorage.Shared.Config.Arena)
local EnemiesConfig = require(ReplicatedStorage.Shared.Config.Enemies)
local Net = require(ReplicatedStorage.Shared.Net)
local CastMath = require(ReplicatedStorage.Shared.Util.CastMath)
local EnemySnapshot = require(ReplicatedStorage.Shared.Util.EnemySnapshot)
local SpatialGrid = require(ReplicatedStorage.Shared.Util.SpatialGrid)
local EffectsController = require(script.Parent.EffectsController)
local AudioController = require(script.Parent.AudioController)
local VfxController = require(script.Parent.VfxController)

local R = EnemiesConfig.Rendering
local STATES = EnemySnapshot.States
local FOLDER_NAME = "ClientEnemies"
local PARKED = CFrame.new(0, -500, 0)
local MAX_SAMPLES = 4
local FLOOR_Y = ArenaConfig.FloorY

local SKIN = Color3.fromRGB(158, 26, 30)
local SKIN_DARK = Color3.fromRGB(92, 14, 18)
local HORN = Color3.fromRGB(22, 17, 19)
local EYE = Color3.fromRGB(255, 196, 64)
local FLASH = Color3.fromRGB(255, 226, 214)
local TELEGRAPH = Color3.fromRGB(255, 52, 36)
local DEATH = Color3.fromRGB(255, 70, 40)
local IMP_SKIN = Color3.fromRGB(196, 72, 40)
local IMP_DARK = Color3.fromRGB(118, 34, 22)
local IMP_BONE = Color3.fromRGB(222, 204, 168)
local IMP_EYE = Color3.fromRGB(255, 138, 28)
local IMP_CLOTH = Color3.fromRGB(58, 40, 32)
local FIRE = Color3.fromRGB(255, 112, 28)
local OBSIDIAN = Color3.fromRGB(24, 21, 25)
local OBSIDIAN_LIGHT = Color3.fromRGB(44, 38, 43)
local CRACK = Color3.fromRGB(255, 44, 26)
local GK_EYE = Color3.fromRGB(255, 150, 40)
local GK_HORN = Color3.fromRGB(34, 28, 30)
local HANDLE = Color3.fromRGB(46, 32, 28)

-- Placeholder demon model ----------------------------------------------------------------------

type PartSpec = {
	size: Vector3,
	offset: CFrame, -- relative to the model origin (feet), or to the shoulder for arm parts
	color: Color3,
	neon: boolean?,
	arm: number?, -- -1 left arm, 1 right arm (rotates around the shoulder)
	root: boolean?,
	shape: Enum.PartType?,
	charge: boolean?, -- ranged windup fire orb (hidden otherwise)
	aimLine: boolean?, -- ranged windup ground line (hidden otherwise)
}

local DEMON_SPECS: { PartSpec } = {
	{ size = Vector3.new(1, 1, 1), offset = CFrame.new(0, 2.5, 0), color = SKIN, root = true },
	{ size = Vector3.new(0.75, 1.9, 0.8), offset = CFrame.new(-0.5, 0.95, 0.1), color = SKIN_DARK },
	{ size = Vector3.new(0.75, 1.9, 0.8), offset = CFrame.new(0.5, 0.95, 0.1), color = SKIN_DARK },
	{ size = Vector3.new(0.85, 0.35, 1.05), offset = CFrame.new(-0.5, 0.17, -0.05), color = HORN },
	{ size = Vector3.new(0.85, 0.35, 1.05), offset = CFrame.new(0.5, 0.17, -0.05), color = HORN },
	{ size = Vector3.new(2.1, 1.9, 1.25), offset = CFrame.new(0, 2.85, 0) * CFrame.Angles(-0.18, 0, 0), color = SKIN },
	{
		size = Vector3.new(0.35, 1, 0.35),
		offset = CFrame.new(-0.7, 3.85, 0.45) * CFrame.Angles(0.6, 0, 0.35),
		color = HORN,
	},
	{
		size = Vector3.new(0.35, 1, 0.35),
		offset = CFrame.new(0.7, 3.85, 0.45) * CFrame.Angles(0.6, 0, -0.35),
		color = HORN,
	},
	{ size = Vector3.new(1.25, 1.1, 1.15), offset = CFrame.new(0, 4.2, -0.3), color = SKIN },
	{ size = Vector3.new(1, 0.35, 0.95), offset = CFrame.new(0, 3.62, -0.4), color = SKIN_DARK },
	{
		size = Vector3.new(0.3, 1.3, 0.3),
		offset = CFrame.new(-0.58, 4.95, -0.15) * CFrame.Angles(-0.4, 0, 0.6),
		color = HORN,
	},
	{
		size = Vector3.new(0.3, 1.3, 0.3),
		offset = CFrame.new(0.58, 4.95, -0.15) * CFrame.Angles(-0.4, 0, -0.6),
		color = HORN,
	},
	{ size = Vector3.new(0.3, 0.15, 0.1), offset = CFrame.new(-0.28, 4.32, -0.9), color = EYE, neon = true },
	{ size = Vector3.new(0.3, 0.15, 0.1), offset = CFrame.new(0.28, 4.32, -0.9), color = EYE, neon = true },
	{ size = Vector3.new(0.55, 2, 0.6), offset = CFrame.new(0, -1, 0), color = SKIN, arm = -1 },
	{ size = Vector3.new(0.7, 0.6, 0.55), offset = CFrame.new(0, -2.25, -0.15), color = HORN, arm = -1 },
	{ size = Vector3.new(0.55, 2, 0.6), offset = CFrame.new(0, -1, 0), color = SKIN, arm = 1 },
	{ size = Vector3.new(0.7, 0.6, 0.55), offset = CFrame.new(0, -2.25, -0.15), color = HORN, arm = 1 },
	{
		size = Vector3.new(0.3, 0.3, 1.9),
		offset = CFrame.new(0, 1.85, 1.25) * CFrame.Angles(0.55, 0, 0),
		color = SKIN_DARK,
	},
}

-- Infernal Imp (M7): original design, ~3.6 studs tall, distinct from the Lesser Demon.
local IMP_SPECS: { PartSpec } = {
	{ size = Vector3.new(0.8, 0.8, 0.8), offset = CFrame.new(0, 1.8, 0), color = IMP_SKIN, root = true },
	{ size = Vector3.new(0.32, 1, 0.38), offset = CFrame.new(-0.3, 0.55, 0.05), color = IMP_DARK },
	{ size = Vector3.new(0.32, 1, 0.38), offset = CFrame.new(0.3, 0.55, 0.05), color = IMP_DARK },
	{ size = Vector3.new(0.42, 0.2, 0.62), offset = CFrame.new(-0.3, 0.1, -0.08), color = IMP_BONE },
	{ size = Vector3.new(0.42, 0.2, 0.62), offset = CFrame.new(0.3, 0.1, -0.08), color = IMP_BONE },
	{ size = Vector3.new(1.05, 0.38, 0.72), offset = CFrame.new(0, 1.08, 0), color = IMP_CLOTH },
	{
		size = Vector3.new(0.95, 0.95, 0.62),
		offset = CFrame.new(0, 1.62, 0) * CFrame.Angles(-0.12, 0, 0),
		color = IMP_SKIN,
	},
	{ size = Vector3.new(1.5, 1.25, 1.3), offset = CFrame.new(0, 2.6, -0.12), color = IMP_SKIN },
	{ size = Vector3.new(0.4, 0.32, 0.12), offset = CFrame.new(-0.34, 2.7, -0.8), color = IMP_EYE, neon = true },
	{ size = Vector3.new(0.4, 0.32, 0.12), offset = CFrame.new(0.34, 2.7, -0.8), color = IMP_EYE, neon = true },
	{ size = Vector3.new(0.62, 0.14, 0.1), offset = CFrame.new(0, 2.2, -0.78), color = IMP_DARK },
	{
		size = Vector3.new(0.14, 0.32, 0.75),
		offset = CFrame.new(-0.86, 2.72, 0) * CFrame.Angles(0.15, -0.5, 0.9),
		color = IMP_SKIN,
	},
	{
		size = Vector3.new(0.14, 0.32, 0.75),
		offset = CFrame.new(0.86, 2.72, 0) * CFrame.Angles(0.15, 0.5, -0.9),
		color = IMP_SKIN,
	},
	{
		size = Vector3.new(0.22, 0.55, 0.22),
		offset = CFrame.new(-0.45, 3.4, -0.05) * CFrame.Angles(-0.25, 0, 0.55),
		color = IMP_BONE,
	},
	{
		size = Vector3.new(0.22, 0.55, 0.22),
		offset = CFrame.new(0.45, 3.4, -0.05) * CFrame.Angles(-0.25, 0, -0.55),
		color = IMP_BONE,
	},
	{
		size = Vector3.new(0.14, 0.36, 0.14),
		offset = CFrame.new(-0.66, 3.68, 0.05) * CFrame.Angles(-0.5, 0, 1.05),
		color = IMP_BONE,
	},
	{
		size = Vector3.new(0.14, 0.36, 0.14),
		offset = CFrame.new(0.66, 3.68, 0.05) * CFrame.Angles(-0.5, 0, -1.05),
		color = IMP_BONE,
	},
	{
		size = Vector3.new(0.14, 0.14, 1.1),
		offset = CFrame.new(0, 1.05, 0.7) * CFrame.Angles(0.5, 0, 0),
		color = IMP_DARK,
	},
	{ size = Vector3.new(0.24, 1.3, 0.24), offset = CFrame.new(0, -0.65, 0), color = IMP_SKIN, arm = -1 },
	{ size = Vector3.new(0.34, 0.36, 0.3), offset = CFrame.new(0, -1.42, -0.1), color = IMP_BONE, arm = -1 },
	{ size = Vector3.new(0.24, 1.3, 0.24), offset = CFrame.new(0, -0.65, 0), color = IMP_SKIN, arm = 1 },
	{ size = Vector3.new(0.34, 0.36, 0.3), offset = CFrame.new(0, -1.42, -0.1), color = IMP_BONE, arm = 1 },
	{
		size = Vector3.new(1, 1, 1),
		offset = CFrame.new(0, 1.9, -1.35),
		color = FIRE,
		neon = true,
		shape = Enum.PartType.Ball,
		charge = true,
	},
	{
		size = Vector3.new(0.25, 0.05, 9),
		offset = CFrame.new(0, 0.08, -5.5),
		color = FIRE,
		neon = true,
		aimLine = true,
	},
}

-- The Gatekeeper (M8): original boss design, ~11 studs tall with horns. Origin at the feet,
-- facing -Z. Arm parts (arm = ±1) hang from the shoulders; the axe is held in both hands.
local GATEKEEPER_SPECS: { PartSpec } = {
	{ size = Vector3.new(1, 1, 1), offset = CFrame.new(0, 5.5, 0), color = OBSIDIAN, root = true },
	-- Torso, skirt, cape
	{
		size = Vector3.new(4.2, 3.3, 2.6),
		offset = CFrame.new(0, 6.1, 0) * CFrame.Angles(-0.08, 0, 0),
		color = OBSIDIAN,
	},
	{ size = Vector3.new(3.2, 1.2, 2.8), offset = CFrame.new(0, 7.4, -0.15), color = OBSIDIAN_LIGHT },
	{ size = Vector3.new(3.7, 1.3, 2.5), offset = CFrame.new(0, 4, 0), color = OBSIDIAN_LIGHT },
	{ size = Vector3.new(3.8, 0.2, 2.6), offset = CFrame.new(0, 4.6, 0), color = CRACK, neon = true },
	{
		size = Vector3.new(3.4, 4.6, 0.35),
		offset = CFrame.new(0, 4.6, 1.45) * CFrame.Angles(0.12, 0, 0),
		color = OBSIDIAN,
	},
	-- Glowing cracks on the chest plate
	{
		size = Vector3.new(0.2, 2.2, 0.06),
		offset = CFrame.new(0.5, 6.1, -1.36) * CFrame.Angles(0, 0, 0.35),
		color = CRACK,
		neon = true,
	},
	{
		size = Vector3.new(1.3, 0.16, 0.06),
		offset = CFrame.new(-0.4, 6.7, -1.36) * CFrame.Angles(0, 0, -0.25),
		color = CRACK,
		neon = true,
	},
	{
		size = Vector3.new(0.16, 1.1, 0.06),
		offset = CFrame.new(-0.9, 5.5, -1.36) * CFrame.Angles(0, 0, -0.5),
		color = CRACK,
		neon = true,
	},
	-- Legs, knee plates, feet, leg cracks
	{ size = Vector3.new(1.5, 3.6, 1.6), offset = CFrame.new(-0.95, 1.8, 0.1), color = OBSIDIAN },
	{ size = Vector3.new(1.5, 3.6, 1.6), offset = CFrame.new(0.95, 1.8, 0.1), color = OBSIDIAN },
	{ size = Vector3.new(1.6, 1, 0.5), offset = CFrame.new(-0.95, 2.4, -0.75), color = OBSIDIAN_LIGHT },
	{ size = Vector3.new(1.6, 1, 0.5), offset = CFrame.new(0.95, 2.4, -0.75), color = OBSIDIAN_LIGHT },
	{ size = Vector3.new(1.7, 0.7, 2.3), offset = CFrame.new(-0.95, 0.35, -0.25), color = OBSIDIAN_LIGHT },
	{ size = Vector3.new(1.7, 0.7, 2.3), offset = CFrame.new(0.95, 0.35, -0.25), color = OBSIDIAN_LIGHT },
	{
		size = Vector3.new(0.14, 1.6, 0.06),
		offset = CFrame.new(-0.8, 1.3, -0.84) * CFrame.Angles(0, 0, 0.3),
		color = CRACK,
		neon = true,
	},
	{
		size = Vector3.new(0.14, 1.6, 0.06),
		offset = CFrame.new(1.05, 1.3, -0.84) * CFrame.Angles(0, 0, -0.3),
		color = CRACK,
		neon = true,
	},
	-- Helmet, visor slit, eyes
	{ size = Vector3.new(1.9, 2, 1.9), offset = CFrame.new(0, 8.7, -0.15), color = OBSIDIAN },
	{
		size = Vector3.new(1.3, 0.5, 0.3),
		offset = CFrame.new(0, 9.5, -1.15) * CFrame.Angles(-0.3, 0, 0),
		color = OBSIDIAN_LIGHT,
	},
	{ size = Vector3.new(0.2, 1, 0.08), offset = CFrame.new(0, 8.25, -1.13), color = CRACK, neon = true },
	{ size = Vector3.new(0.46, 0.2, 0.1), offset = CFrame.new(-0.42, 8.85, -1.13), color = GK_EYE, neon = true },
	{ size = Vector3.new(0.46, 0.2, 0.1), offset = CFrame.new(0.42, 8.85, -1.13), color = GK_EYE, neon = true },
	-- Large curved horns (two segments each)
	{
		size = Vector3.new(0.55, 2.1, 0.55),
		offset = CFrame.new(-1.15, 10.1, 0) * CFrame.Angles(-0.25, 0, 0.55),
		color = GK_HORN,
	},
	{
		size = Vector3.new(0.55, 2.1, 0.55),
		offset = CFrame.new(1.15, 10.1, 0) * CFrame.Angles(-0.25, 0, -0.55),
		color = GK_HORN,
	},
	{
		size = Vector3.new(0.36, 1.6, 0.36),
		offset = CFrame.new(-1.85, 11.6, 0.3) * CFrame.Angles(-0.55, 0, 0.05),
		color = GK_HORN,
	},
	{
		size = Vector3.new(0.36, 1.6, 0.36),
		offset = CFrame.new(1.85, 11.6, 0.3) * CFrame.Angles(-0.55, 0, -0.05),
		color = GK_HORN,
	},
	-- Spiked pauldrons
	{
		size = Vector3.new(2, 1.4, 2.5),
		offset = CFrame.new(-2.75, 7.45, 0) * CFrame.Angles(0, 0, 0.3),
		color = OBSIDIAN_LIGHT,
	},
	{
		size = Vector3.new(2, 1.4, 2.5),
		offset = CFrame.new(2.75, 7.45, 0) * CFrame.Angles(0, 0, -0.3),
		color = OBSIDIAN_LIGHT,
	},
	{
		size = Vector3.new(0.4, 1.5, 0.4),
		offset = CFrame.new(-3.2, 8.4, 0) * CFrame.Angles(0, 0, 0.6),
		color = GK_HORN,
	},
	{
		size = Vector3.new(0.4, 1.5, 0.4),
		offset = CFrame.new(3.2, 8.4, 0) * CFrame.Angles(0, 0, -0.6),
		color = GK_HORN,
	},
	{
		size = Vector3.new(1.9, 0.14, 0.06),
		offset = CFrame.new(-2.75, 7.3, -1.27) * CFrame.Angles(0, 0, 0.3),
		color = CRACK,
		neon = true,
	},
	{
		size = Vector3.new(1.9, 0.14, 0.06),
		offset = CFrame.new(2.75, 7.3, -1.27) * CFrame.Angles(0, 0, -0.3),
		color = CRACK,
		neon = true,
	},
	-- Arms: upper arm, gauntlet with a crack
	{ size = Vector3.new(1.2, 2.6, 1.2), offset = CFrame.new(0, -1.3, 0), color = OBSIDIAN, arm = -1 },
	{ size = Vector3.new(1.45, 1.9, 1.45), offset = CFrame.new(0, -3.3, -0.1), color = OBSIDIAN_LIGHT, arm = -1 },
	{ size = Vector3.new(0.12, 1.2, 0.06), offset = CFrame.new(0, -3.3, -0.84), color = CRACK, neon = true, arm = -1 },
	{ size = Vector3.new(1.2, 2.6, 1.2), offset = CFrame.new(0, -1.3, 0), color = OBSIDIAN, arm = 1 },
	{ size = Vector3.new(1.45, 1.9, 1.45), offset = CFrame.new(0, -3.3, -0.1), color = OBSIDIAN_LIGHT, arm = 1 },
	{ size = Vector3.new(0.12, 1.2, 0.06), offset = CFrame.new(0, -3.3, -0.84), color = CRACK, neon = true, arm = 1 },
	-- Massive infernal axe (right hand): handle forward from the fist, blade below its tip
	{ size = Vector3.new(0.4, 0.4, 7.4), offset = CFrame.new(-1.2, -4.3, -2.6), color = HANDLE, arm = 1 },
	{ size = Vector3.new(0.5, 0.5, 0.5), offset = CFrame.new(-1.2, -4.3, 1.15), color = OBSIDIAN_LIGHT, arm = 1 },
	{ size = Vector3.new(0.34, 2.8, 2.3), offset = CFrame.new(-1.2, -5.4, -5.2), color = OBSIDIAN, arm = 1 },
	{ size = Vector3.new(0.36, 1.5, 1.2), offset = CFrame.new(-1.2, -3.6, -5.5), color = OBSIDIAN, arm = 1 },
	{
		size = Vector3.new(0.38, 3.2, 0.22),
		offset = CFrame.new(-1.2, -5.2, -6.4) * CFrame.Angles(0.15, 0, 0),
		color = CRACK,
		neon = true,
		arm = 1,
	},
	{ size = Vector3.new(0.38, 0.16, 1.6), offset = CFrame.new(-1.2, -5.3, -5.1), color = CRACK, neon = true, arm = 1 },
	-- Infernal Nova charge orb above the head (hidden unless charging)
	{
		size = Vector3.new(1, 1, 1),
		offset = CFrame.new(0, 13.2, -0.3),
		color = FIRE,
		neon = true,
		shape = Enum.PartType.Ball,
		charge = true,
	},
}

type ModelDef = {
	specs: { PartSpec },
	shoulderX: number,
	shoulderY: number,
	healthBarOffset: number,
	hideHealthBar: boolean?, -- bosses: the boss HUD shows health
	chargeScale: number?, -- size multiplier of the charge orb
	deathTime: number?, -- seconds (default Rendering.DeathTime)
	sinkDepth: number?, -- studs the corpse sinks while dying
	coreLight: Color3?, -- optional glow light on the root (one per model)
}

local MODELS: { [string]: ModelDef } = {
	LesserDemon = { specs = DEMON_SPECS, shoulderX = 1.35, shoulderY = 3.55, healthBarOffset = 3.6 },
	InfernalImp = { specs = IMP_SPECS, shoulderX = 0.62, shoulderY = 1.98, healthBarOffset = 2.6 },
	Gatekeeper = {
		specs = GATEKEEPER_SPECS,
		shoulderX = 2.75,
		shoulderY = 7.1,
		healthBarOffset = 7,
		hideHealthBar = true,
		chargeScale = 3,
		deathTime = 1.6,
		sinkDepth = 11,
		coreLight = CRACK,
	},
}

type Visual = {
	typeId: string,
	modelDef: ModelDef,
	charge: BasePart?,
	chargeLight: PointLight?,
	model: Model,
	parts: { BasePart },
	healthGui: BillboardGui,
	healthFill: Frame,
	flashing: boolean,
}

-- M8: forwarded boss messages (B/X/P/L) – see BossController.
type BossHandler = (message: { any }) -> ()

type Sample = { t: number, x: number, z: number, yaw: number }

type ClientEnemy = {
	id: number,
	def: EnemiesConfig.EnemyDefinition,
	visual: Visual,
	samples: { Sample },
	lastSeq: number,
	state: number,
	stateAt: number, -- os.clock() when the current state started (client view)
	spawnStartedAt: number,
	health: number,
	maxHealth: number,
	flashUntil: number,
	x: number, -- last rendered position (for ProbeSegment / death)
	z: number,
	yaw: number,
	bossAttack: string?, -- M8: current boss attack (pose)
	bossWindup: number,
	bossRecovery: number,
}

type Dying = { visual: Visual, startedAt: number, base: CFrame, ashed: boolean, height: number }

type Telegraph = {
	outer: BasePart,
	inner: BasePart,
	x: number,
	z: number,
	radius: number,
	startedAt: number,
	windup: number,
}

local EnemyController = {}

local folder: Folder
local enemies: { [number]: ClientEnemy } = {}
local enemyCount = 0
local pools: { [string]: { Visual } } = {}
local dying: { Dying } = {}
local telegraphs: { Telegraph } = {}
local telegraphPool: { { outer: BasePart, inner: BasePart } } = {}
local recentlyRemoved: { [number]: number } = {}
local pendingUnknown: { [number]: number } = {}
local grid = SpatialGrid.new(EnemiesConfig.Simulation.GridCellSize)
local maxEnemyRadius = 0
local syncRemote: RemoteEvent? = nil
local lastSyncRequest = -math.huge
local lastSweep = 0
local bossHandler: BossHandler? = nil

local moveParts: { BasePart } = {}
local moveCFrames: { CFrame } = {}

for _, def in EnemiesConfig.Definitions do
	maxEnemyRadius = math.max(maxEnemyRadius, def.radius)
end

local function newPart(size: Vector3, color: Color3, neon: boolean?): Part
	local part = Instance.new("Part")
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Size = size
	part.Color = color
	part.Material = if neon then Enum.Material.Neon else Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.CFrame = PARKED
	return part
end

local function buildModel(typeId: string): Visual
	local modelDef = MODELS[typeId] or MODELS.LesserDemon
	local model = Instance.new("Model")
	model.Name = typeId
	local parts = {}
	local root: BasePart? = nil
	local charge: BasePart? = nil
	local chargeLight: PointLight? = nil
	for _, spec in modelDef.specs do
		local part = newPart(spec.size, spec.color, spec.neon)
		if spec.shape then
			part.Shape = spec.shape
		end
		if spec.root then
			part.Name = "Root"
			part.Transparency = 1
			root = part
		end
		if spec.charge then
			part.Name = "FireCharge"
			part.Transparency = 0.1
			charge = part
			local light = Instance.new("PointLight")
			light.Color = FIRE
			light.Range = 10
			light.Brightness = 2.5
			light.Enabled = false
			light.Parent = part
			chargeLight = light
		end
		if spec.aimLine then
			part.Name = "AimLine"
			part.Transparency = 0.55
		end
		part.Parent = model
		table.insert(parts, part)
	end

	local gui = Instance.new("BillboardGui")
	gui.Name = "Health"
	gui.Size = UDim2.fromOffset(56, 7)
	gui.StudsOffsetWorldSpace = Vector3.new(0, modelDef.healthBarOffset, 0)
	gui.AlwaysOnTop = true
	gui.LightInfluence = 0
	gui.MaxDistance = R.HealthBarMaxDistance
	gui.Enabled = false
	local back = Instance.new("Frame")
	back.Size = UDim2.fromScale(1, 1)
	back.BackgroundColor3 = Color3.fromRGB(20, 6, 8)
	back.BorderSizePixel = 0
	back.Parent = gui
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(0, 0, 0)
	stroke.Parent = back
	local fill = Instance.new("Frame")
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = Color3.fromRGB(214, 34, 40)
	fill.BorderSizePixel = 0
	fill.Parent = back
	gui.Parent = root
	if modelDef.coreLight and root then
		local light = Instance.new("PointLight")
		light.Color = modelDef.coreLight
		light.Range = 14
		light.Brightness = 1.6
		light.Parent = root
	end

	model.Parent = folder
	return {
		typeId = typeId,
		modelDef = modelDef,
		charge = charge,
		chargeLight = chargeLight,
		model = model,
		parts = parts,
		healthGui = gui,
		healthFill = fill,
		flashing = false,
	}
end

local function setFlash(visual: Visual, on: boolean)
	if visual.flashing == on then
		return
	end
	visual.flashing = on
	for index, part in visual.parts do
		local spec = visual.modelDef.specs[index]
		if not spec.neon and not spec.root then
			part.Color = if on then FLASH else spec.color
		end
	end
end

local function acquireVisual(typeId: string): Visual
	local pool = pools[typeId]
	local visual = pool and table.remove(pool)
	return visual or buildModel(typeId)
end

local function releaseVisual(visual: Visual)
	setFlash(visual, false)
	visual.healthGui.Enabled = false
	local cframes = table.create(#visual.parts, PARKED)
	workspace:BulkMoveTo(visual.parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	if visual.chargeLight then
		visual.chargeLight.Enabled = false
	end
	local pool = pools[visual.typeId]
	if not pool then
		pool = {}
		pools[visual.typeId] = pool
	end
	if #pool < R.MaxPooledModels then
		table.insert(pool, visual)
	else
		visual.model:Destroy()
	end
end

-- Effects --------------------------------------------------------------------------------------

local function deathBurst(position: Vector3)
	local part = newPart(Vector3.one, DEATH, true)
	part.Shape = Enum.PartType.Ball
	part.Transparency = 0.2
	part.CFrame = CFrame.new(position)
	part.Parent = folder
	local tween = TweenService:Create(
		part,
		TweenInfo.new(0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
		{ Size = Vector3.one * 6, Transparency = 1 }
	)
	tween.Completed:Once(function()
		part:Destroy()
	end)
	tween:Play()
end

local function acquireTelegraph(): { outer: BasePart, inner: BasePart }
	local pair = table.remove(telegraphPool)
	if pair then
		return pair
	end
	local outer = newPart(Vector3.new(0.05, 1, 1), TELEGRAPH, true)
	outer.Shape = Enum.PartType.Cylinder
	outer.Transparency = 0.75
	outer.Parent = folder
	local inner = newPart(Vector3.new(0.06, 1, 1), TELEGRAPH, true)
	inner.Shape = Enum.PartType.Cylinder
	inner.Transparency = 0.45
	inner.Parent = folder
	return { outer = outer, inner = inner }
end

local FLAT = CFrame.Angles(0, 0, math.rad(90))

local function showTelegraph(x: number, z: number, radius: number, windup: number)
	local pair = acquireTelegraph()
	pair.outer.Size = Vector3.new(0.05, radius * 2, radius * 2)
	pair.outer.CFrame = CFrame.new(x, FLOOR_Y + 0.08, z) * FLAT
	pair.inner.Size = Vector3.new(0.06, 0.1, 0.1)
	pair.inner.CFrame = CFrame.new(x, FLOOR_Y + 0.1, z) * FLAT
	pair.inner.Transparency = 0.45
	table.insert(telegraphs, {
		outer = pair.outer,
		inner = pair.inner,
		x = x,
		z = z,
		radius = radius,
		startedAt = os.clock(),
		windup = windup,
	})
end

local function stepTelegraphs(now: number)
	for index = #telegraphs, 1, -1 do
		local telegraph = telegraphs[index]
		local t = (now - telegraph.startedAt) / telegraph.windup
		if t >= 1.35 then
			telegraph.outer.CFrame = PARKED
			telegraph.inner.CFrame = PARKED
			table.insert(telegraphPool, { outer = telegraph.outer, inner = telegraph.inner })
			telegraphs[index] = telegraphs[#telegraphs]
			telegraphs[#telegraphs] = nil
		else
			local fill = math.min(t, 1) * telegraph.radius * 2
			telegraph.inner.Size = Vector3.new(0.06, math.max(fill, 0.1), math.max(fill, 0.1))
			telegraph.inner.Transparency = if t >= 1 then 0.15 else 0.45 -- impact flash
		end
	end
end

-- Enemy bookkeeping ----------------------------------------------------------------------------

local function setState(enemy: ClientEnemy, state: number, now: number)
	if enemy.state ~= state then
		enemy.state = state
		enemy.stateAt = now
	end
end

local function updateHealthBar(enemy: ClientEnemy)
	local visual = enemy.visual
	local fraction = math.clamp(enemy.health / math.max(enemy.maxHealth, 1), 0, 1)
	visual.healthGui.Enabled = fraction < 1 and not visual.modelDef.hideHealthBar
	visual.healthFill.Size = UDim2.fromScale(fraction, 1)
end

local function pushSample(enemy: ClientEnemy, t: number, x: number, z: number, yaw: number)
	local samples = enemy.samples
	if #samples >= MAX_SAMPLES then
		table.remove(samples, 1)
	end
	table.insert(samples, { t = t, x = x, z = z, yaw = yaw })
end

local function upsert(message: { any }, now: number)
	local id, typeId = message[2], message[3]
	local x, z, yaw = message[4], message[5], message[6]
	local health, maxHealth, state, stateElapsed = message[7], message[8], message[9], message[10]
	local def = EnemiesConfig.Definitions[typeId]
	if type(id) ~= "number" or not def then
		return
	end
	local enemy = enemies[id]
	if not enemy then
		enemy = {
			id = id,
			def = def,
			visual = acquireVisual(typeId),
			samples = {},
			lastSeq = 0,
			state = state,
			stateAt = now - stateElapsed,
			spawnStartedAt = if state == STATES.Spawning then now - stateElapsed else now - def.spawnTime,
			health = health,
			maxHealth = maxHealth,
			flashUntil = 0,
			x = x,
			z = z,
			yaw = yaw,
			bossAttack = nil,
			bossWindup = 1,
			bossRecovery = 1,
		}
		enemies[id] = enemy
		enemyCount += 1
		pushSample(enemy, now, x, z, yaw)
	else
		enemy.health, enemy.maxHealth = health, maxHealth
		setState(enemy, state, now)
	end
	recentlyRemoved[id] = nil
	pendingUnknown[id] = nil
	updateHealthBar(enemy)
end

local function removeEnemy(id: number, reason: string, now: number)
	local enemy = enemies[id]
	recentlyRemoved[id] = now
	pendingUnknown[id] = nil
	if not enemy then
		return
	end
	enemies[id] = nil
	enemyCount -= 1
	grid:remove(id)
	local visual = enemy.visual
	visual.healthGui.Enabled = false
	if reason == "Killed" then
		setFlash(visual, false)
		local center = Vector3.new(enemy.x, FLOOR_Y + enemy.def.height * 0.5, enemy.z)
		local isBoss = enemy.def.attackKind == "Boss"
		if not isBoss then
			deathBurst(center)
			VfxController.Emit("Embers", center, 8)
			AudioController.Play("DemonDeath", center)
		else
			local handler = bossHandler
			if handler then
				handler({ "K", id, enemy.x, enemy.z })
			end
		end
		table.insert(dying, {
			visual = visual,
			startedAt = now,
			base = CFrame.new(enemy.x, FLOOR_Y, enemy.z) * CFrame.Angles(0, enemy.yaw, 0),
			ashed = isBoss, -- the boss death effect is BossController's
			height = enemy.def.height,
		})
	else
		releaseVisual(visual)
	end
end

local function onEnemyEvents(batch: unknown)
	if type(batch) ~= "table" then
		return
	end
	local now = os.clock()
	for _, message in batch :: { any } do
		if type(message) ~= "table" then
			continue
		end
		local kind = message[1]
		if kind == "S" then
			upsert(message, now)
		elseif kind == "D" then
			removeEnemy(message[2], tostring(message[3]), now)
		elseif kind == "H" then
			local enemy = enemies[message[2]]
			if enemy then
				enemy.health = message[3]
				updateHealthBar(enemy)
			end
		elseif kind == "R" then
			local enemy = enemies[message[2]]
			if enemy then
				setState(enemy, STATES.Windup, now)
			end
		elseif kind == "A" then
			local enemy = enemies[message[2]]
			if enemy then
				setState(enemy, STATES.Windup, now)
			end
			showTelegraph(message[3], message[4], message[5], message[6])
			if type(message[3]) == "number" and type(message[4]) == "number" then
				AudioController.Play("DemonAttack", Vector3.new(message[3], FLOOR_Y + 2, message[4]))
			end
		elseif kind == "B" or kind == "X" or kind == "P" or kind == "L" or kind == "C" then
			-- M8 boss messages: pose here, telegraphs/effects/portals in BossController.
			if kind == "B" then
				local enemy = enemies[message[2]]
				if enemy then
					enemy.bossAttack = message[3]
					enemy.bossWindup = math.max(tonumber(message[8]) or 1, 0.05)
					enemy.bossRecovery = math.max(tonumber(message[9]) or 1, 0.05)
					setState(enemy, STATES.Windup, now)
				end
			elseif kind == "X" then
				local enemy = enemies[message[2]]
				if enemy then
					setState(enemy, STATES.Recovery, now)
				end
			end
			local handler = bossHandler
			if handler then
				handler(message)
			end
		elseif kind == "Y" then
			local present: { [number]: boolean } = {}
			for _, record in message[2] do
				present[record[2]] = true
				upsert(record, now)
			end
			for id in enemies do
				if not present[id] then
					removeEnemy(id, "Sync", now)
				end
			end
		end
	end
end

local function requestSync(now: number)
	if syncRemote and now - lastSyncRequest >= R.SyncRequestCooldown then
		lastSyncRequest = now
		syncRemote:FireServer()
	end
end

local function onSnapshot(packet: unknown)
	if type(packet) ~= "buffer" or buffer.len(packet) < EnemySnapshot.HEADER_SIZE then
		return
	end
	local now = os.clock()
	local sequence = buffer.readu32(packet, 0)
	EnemySnapshot.decode(packet, function(id, x, z, yaw, state)
		local enemy = enemies[id]
		if not enemy then
			if not recentlyRemoved[id] and not pendingUnknown[id] then
				pendingUnknown[id] = now
			end
			return
		end
		if enemy.lastSeq ~= 0 and not EnemySnapshot.isNewer(sequence, enemy.lastSeq) then
			return -- out-of-order or duplicate packet
		end
		enemy.lastSeq = sequence
		pushSample(enemy, now, x, z, yaw)
		setState(enemy, state, now)
	end)
end

local function onDamageDealt(batch: unknown)
	if type(batch) ~= "table" then
		return
	end
	local flashUntil = os.clock() + R.HitFlashTime
	for _, entry in batch :: { any } do
		local enemy = enemies[entry[1]]
		if enemy then
			enemy.flashUntil = flashUntil
		end
	end
end

-- Rendering ------------------------------------------------------------------------------------

local function lerpAngle(a: number, b: number, t: number): number
	local diff = (b - a + math.pi) % (2 * math.pi) - math.pi
	return a + diff * t
end

local function sampleAt(enemy: ClientEnemy, renderTime: number): (number, number, number)
	local samples = enemy.samples
	local newest = samples[#samples]
	if renderTime >= newest.t then
		return newest.x, newest.z, newest.yaw
	end
	for i = #samples - 1, 1, -1 do
		local a = samples[i]
		if renderTime >= a.t then
			local b = samples[i + 1]
			local t = (renderTime - a.t) / math.max(b.t - a.t, 1e-4)
			return a.x + (b.x - a.x) * t, a.z + (b.z - a.z) * t, lerpAngle(a.yaw, b.yaw, t)
		end
	end
	local oldest = samples[1]
	return oldest.x, oldest.z, oldest.yaw
end

local function smooth(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- Ranged pose (Infernal Imp): (lean, arm angle, vertical offset, charge 0..1 or nil).
local function rangedPose(enemy: ClientEnemy, now: number, elapsed: number): (number, number, number, number?)
	local def = enemy.def
	local state = enemy.state
	if state == STATES.Windup then
		local t = math.clamp(elapsed / def.attackWindup, 0, 1)
		return -0.12 * t, 0.3 + 1.2 * smooth(t), 0, t
	elseif state == STATES.Attacking then
		local t = smooth(elapsed / math.max(def.attackImpactTime, 0.05))
		return 0.25 * (1 - t), 1.7 - 0.6 * t, 0, nil
	elseif state == STATES.Recovery then
		local t = smooth(elapsed / def.attackRecovery)
		return 0, 1.1 - 0.8 * t, 0, nil
	elseif state == STATES.Chasing then
		local hop = math.abs(math.sin(now * 7 + enemy.id))
		return -0.05, 0.35 + math.sin(now * 7 + enemy.id) * 0.25, hop * 0.18, nil
	end
	return 0, 0.3 + math.sin(now * 2.5 + enemy.id) * 0.08, math.abs(math.sin(now * 2.5 + enemy.id)) * 0.05, nil
end

-- Boss pose (M8): (lean, arm angle, vertical offset, charge 0..1 or nil, body twist).
local function bossPose(enemy: ClientEnemy, now: number, elapsed: number): (number, number, number, number?, number)
	local state = enemy.state
	local attack = enemy.bossAttack
	if state == STATES.Windup then
		local t = smooth(elapsed / enemy.bossWindup)
		if attack == "InfernalSlam" then
			return -0.18 * t, 0.35 + 2.55 * t, 0, nil, 0 -- axe raised overhead
		elseif attack == "CrescentCleave" then
			return 0.08, 0.35 + 1.05 * t, 0, nil, 1.0 * t -- body wound back, axe level
		elseif attack == "InfernalNova" then
			return -0.12 * t, 0.35 + 2.0 * t, 0.3 * t, t, 0 -- arms raised, orb gathering
		end
		return 0, 0.35 + 1.5 * t, 0, nil, 0
	elseif state == STATES.Recovery then
		local strike = math.clamp(elapsed / 0.14, 0, 1)
		local settle = smooth((elapsed - 0.14) / math.max(enemy.bossRecovery - 0.14, 0.05))
		if attack == "InfernalSlam" then
			local arm = 2.9 - 2.5 * smooth(strike)
			return 0.32 * (1 - settle), arm - 0.05 * settle, 0, nil, 0
		elseif attack == "CrescentCleave" then
			local twist = 1.0 - 2.0 * smooth(strike)
			return 0.08 * (1 - settle), 1.4 - 1.05 * settle, 0, nil, twist * (1 - settle)
		elseif attack == "InfernalNova" then
			return 0.1 * (1 - settle), 2.35 - 2.0 * settle, 0.3 * (1 - settle), nil, 0
		end
		return 0, 0.35, 0, nil, 0
	elseif state == STATES.Chasing then
		local step = now * 3.2 + enemy.id
		return -0.04, 0.38 + math.sin(step) * 0.08, math.abs(math.sin(step)) * 0.18, nil, math.sin(step) * 0.05
	end
	return 0, 0.36 + math.sin(now * 1.6) * 0.04, 0, nil, 0
end

-- Pose for the current state: (lean, arm angle, vertical offset, ranged charge 0..1 or nil).
local function pose(enemy: ClientEnemy, now: number): (number, number, number, number?)
	local def = enemy.def
	local elapsed = now - enemy.stateAt
	local state = enemy.state
	local spawnT = (now - enemy.spawnStartedAt) / def.spawnTime
	if state == STATES.Spawning or spawnT < 1 then
		local t = smooth(spawnT)
		return 0.4 * (1 - t), 0.3, (t - 1) * def.height, nil
	elseif def.attackKind == "Ranged" then
		return rangedPose(enemy, now, elapsed)
	elseif state == STATES.Windup then
		local t = smooth(elapsed / def.attackWindup)
		return 0.22 * t, 0.2 + 2.4 * t, 0
	elseif state == STATES.Attacking then
		local t = smooth(elapsed / math.max(def.attackImpactTime, 0.05))
		return 0.22 - 0.6 * t, 2.6 - 2.0 * t, 0
	elseif state == STATES.Recovery then
		local t = smooth(elapsed / def.attackRecovery)
		return -0.38 * (1 - t), 0.6 - 0.4 * t, 0
	elseif state == STATES.Chasing then
		local swing = math.sin(now * 9 + enemy.id) * 0.35
		return -0.08, 0.2 + swing, math.abs(math.sin(now * 9 + enemy.id)) * 0.12
	end
	return 0, 0.15 + math.sin(now * 2 + enemy.id) * 0.05, 0
end

local function appendModel(visual: Visual, base: CFrame, armAngle: number, charge: number?)
	local modelDef = visual.modelDef
	local armLeft = CFrame.Angles(armAngle, 0, 0)
	local armRight = CFrame.Angles(armAngle * 0.92, 0, 0)
	local leftShoulder = CFrame.new(-modelDef.shoulderX, modelDef.shoulderY, -0.05)
	local rightShoulder = CFrame.new(modelDef.shoulderX, modelDef.shoulderY, -0.05)
	for index, part in visual.parts do
		local spec = modelDef.specs[index]
		local cframe
		if spec.charge or spec.aimLine then
			cframe = if charge then base * spec.offset else PARKED
			if spec.charge and charge then
				local size = (0.3 + 1.1 * charge) * (modelDef.chargeScale or 1)
				if math.abs(part.Size.X - size) > 0.02 then
					part.Size = Vector3.one * size
				end
			end
		elseif spec.arm == -1 then
			cframe = base * leftShoulder * armLeft * spec.offset
		elseif spec.arm == 1 then
			cframe = base * rightShoulder * armRight * spec.offset
		else
			cframe = base * spec.offset
		end
		table.insert(moveParts, part)
		table.insert(moveCFrames, cframe)
	end
end

local function sweep(now: number)
	if now - lastSweep < 0.5 then
		return
	end
	lastSweep = now
	for id, removedAt in recentlyRemoved do
		if now - removedAt > R.RecentlyRemovedMemory then
			recentlyRemoved[id] = nil
		end
	end
	-- An id still unknown after 0.5 s (its reliable spawn should have arrived) means we are
	-- out of sync: ask the server for a full sync.
	for id, firstSeen in pendingUnknown do
		if enemies[id] or recentlyRemoved[id] then
			pendingUnknown[id] = nil
		elseif now - firstSeen > 0.5 then
			table.clear(pendingUnknown)
			requestSync(now)
			break
		end
	end
end

local function onRenderStepped()
	local now = os.clock()
	local renderTime = now - R.InterpolationDelay
	table.clear(moveParts)
	table.clear(moveCFrames)

	for id, enemy in enemies do
		local x, z, yaw = sampleAt(enemy, renderTime)
		enemy.x, enemy.z, enemy.yaw = x, z, yaw
		grid:update(id, x, z)
		local lean, armAngle, lift, charge, twist
		local spawnT = (now - enemy.spawnStartedAt) / enemy.def.spawnTime
		if enemy.def.attackKind == "Boss" and enemy.state ~= STATES.Spawning and spawnT >= 1 then
			lean, armAngle, lift, charge, twist = bossPose(enemy, now, now - enemy.stateAt)
		else
			lean, armAngle, lift, charge = pose(enemy, now)
			twist = 0
		end
		local base = CFrame.new(x, FLOOR_Y + lift, z) * CFrame.Angles(0, yaw + twist, 0) * CFrame.Angles(lean, 0, 0)
		appendModel(enemy.visual, base, armAngle, charge)
		local light = enemy.visual.chargeLight
		if light and light.Enabled ~= (charge ~= nil) then
			light.Enabled = charge ~= nil
		end
		setFlash(enemy.visual, now < enemy.flashUntil)
	end

	for index = #dying, 1, -1 do
		local entry = dying[index]
		local modelDef = entry.visual.modelDef
		local t = (now - entry.startedAt) / (modelDef.deathTime or R.DeathTime)
		if t >= 1 then
			releaseVisual(entry.visual)
			dying[index] = dying[#dying]
			dying[#dying] = nil
		else
			if not entry.ashed and t >= 0.45 then
				entry.ashed = true -- the body crumbles into ash while it sinks
				VfxController.Emit("Ash", entry.base.Position + Vector3.new(0, entry.height * 0.3, 0))
			end
			local eased = smooth(t)
			local base = entry.base
				* CFrame.new(0, -eased * (modelDef.sinkDepth or 3.5), 0)
				* CFrame.Angles(eased * 1.2, 0, 0)
			appendModel(entry.visual, base, 0.3 + eased)
		end
	end

	if #moveParts > 0 then
		workspace:BulkMoveTo(moveParts, moveCFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end
	stepTelegraphs(now)
	sweep(now)
end

-- Public API -----------------------------------------------------------------------------------

--[[
	Cosmetic hit test against rendered enemies for projectile visuals: returns t in [0, 1]
	along from -> to where a circle of `radius` first touches an enemy, or nil.
]]
function EnemyController.ProbeSegment(from: Vector3, to: Vector3, radius: number): number?
	if enemyCount == 0 then
		return nil
	end
	local best: number? = nil
	local midX, midZ = (from.X + to.X) / 2, (from.Z + to.Z) / 2
	local reach = (to - from).Magnitude / 2 + radius + maxEnemyRadius
	grid:query(midX, midZ, reach, function(id, x, z)
		local enemy = enemies[id]
		if not enemy or enemy.state == STATES.Spawning then
			return
		end
		local def = enemy.def
		if math.abs(from.Y - (FLOOR_Y + def.height / 2)) > def.height / 2 + radius then
			return
		end
		local t = CastMath.segmentCircleT(from.X, from.Z, to.X, to.Z, x, z, def.radius + radius)
		if t and (best == nil or t < best) then
			best = t
		end
	end)
	return best
end

-- Rendered (interpolated) ground position of an enemy, or nil if it is not known/alive.
function EnemyController.GetRenderedPosition(id: number): Vector3?
	local enemy = enemies[id]
	if not enemy then
		return nil
	end
	return Vector3.new(enemy.x, FLOOR_Y, enemy.z)
end

-- True if any rendered, targetable enemy is within range of (x, z) (client-side precheck only).
function EnemyController.AnyWithin(x: number, z: number, range: number): boolean
	local found = false
	grid:query(x, z, range, function(id)
		local enemy = enemies[id]
		if enemy and enemy.state ~= STATES.Spawning then
			found = true
		end
	end)
	return found
end

-- M8: BossController receives boss messages (B/X/P/L) after this controller handled poses.
function EnemyController.SetBossHandler(handler: BossHandler)
	bossHandler = handler
end

function EnemyController.GetCount(): number
	return enemyCount
end

-- M10 Studio profiler: rendered enemies, pooled models, dying models, telegraphs (active / pooled).
function EnemyController.GetStats(): { [string]: number }
	local pooled = 0
	for _, pool in pools do
		pooled += #pool
	end
	return {
		enemies = enemyCount,
		modelsPooled = pooled,
		dying = #dying,
		telegraphs = #telegraphs,
		telegraphsPooled = #telegraphPool,
	}
end

function EnemyController.Start()
	local existing = workspace:FindFirstChild(FOLDER_NAME)
	if existing then
		existing:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = FOLDER_NAME
	folder.Parent = workspace -- client-only, never replicated

	RunService.RenderStepped:Connect(onRenderStepped)
	EffectsController.SetTargetProbe(EnemyController.ProbeSegment)

	task.spawn(function()
		Net.event("EnemyEvents").OnClientEvent:Connect(onEnemyEvents)
		Net.unreliableEvent("EnemySnapshot").OnClientEvent:Connect(onSnapshot)
		Net.event("DamageDealt").OnClientEvent:Connect(onDamageDealt)
		syncRemote = Net.event("EnemySyncRequest")
		requestSync(os.clock()) -- initial / late-join full sync
	end)
end

return EnemyController
