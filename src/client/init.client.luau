--!strict
--[[
	Client bootstrap.
	Requires controllers in a fixed order, calls every Init() first, then every Start().
	Add new controllers (ModuleScripts in ./Controllers) to CONTROLLER_ORDER.
]]

local Players = game:GetService("Players")

local Controllers = script:WaitForChild("Controllers")

local CONTROLLER_ORDER: { string } = {
	"InputController",
	"SettingsController", -- M9/P2.1: settings window (gear button / O)
	"AudioController", -- M9: sound groups, pooled one-shots, ambience, music
	"CharacterSoundController", -- removes Roblox default character sounds (footsteps etc.)
	"VfxController", -- M9: pooled particle bursts and effect lights
	"EnvironmentController", -- M9: animated lava, portals, crystals, embers
	"CameraController",
	"MovementController",
	"AimController",
	"HUDController",
	"EffectsController",
	"EnemyController",
	"BossController", -- M8/M9: boss telegraphs, impacts, summon vortices, boss HUD
	"BeamController",
	"EncounterController",
	"SkillController",
	"DodgeController", -- Space dash, prediction and visuals (M7)
	"CharacterPanelController", -- C: character sheet and attribute allocation (M6)
	"InventoryController", -- P2.2: I: inventory + equipment window (server-authoritative)
	"LevelUpController", -- level-up banner, beam and ring (M6)
	"DevPanelController", -- P2.1 developer dashboard, inert outside Studio
	"AudioMixerController", -- M9.1: Studio-only Audio Mixer (dashboard tab)
	"ItemInspectorController", -- P2.1: Studio-only Item Inspector (dashboard tab)
	"PerfController", -- M10: Studio-only performance panel, report, benchmark frame capture
}

type Controller = {
	Init: (() -> ())?,
	Start: (() -> ())?,
}

local loaded: { { name: string, module: Controller } } = {}

for _, name in CONTROLLER_ORDER do
	local moduleScript = Controllers:WaitForChild(name)
	assert(moduleScript:IsA("ModuleScript"), "Controller is not a ModuleScript: " .. name)
	table.insert(loaded, { name = name, module = require(moduleScript) :: any })
end

for _, entry in loaded do
	if entry.module.Init then
		entry.module.Init()
	end
end

for _, entry in loaded do
	if entry.module.Start then
		entry.module.Start()
	end
	print("[ARMAGEDDON] Controller started: " .. entry.name)
end

print(string.format("[ARMAGEDDON] Client ready for %s (%d controllers)", Players.LocalPlayer.Name, #loaded))
