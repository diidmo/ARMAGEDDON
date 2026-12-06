--!strict
--[[
	Client bootstrap.
	Requires controllers in a fixed order, calls every Init() first, then every Start().
	Add new controllers (ModuleScripts in ./Controllers) to CONTROLLER_ORDER.
]]

local Players = game:GetService("Players")

local Controllers = script:WaitForChild("Controllers")
local ClientDiagnostics = require(script:WaitForChild("ClientDiagnostics"))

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
	"InputDiagnosticsController", -- P2.2 fix: Studio-only controller/hotkey diagnostics panel
}

type Controller = {
	Init: (() -> ())?,
	Start: (() -> ())?,
}

local loaded: { { name: string, module: Controller } } = {}

-- P2.2 input fix: every phase runs in xpcall. A failing controller is reported (Output +
-- ClientDiagnostics, shown in the Studio diagnostics panel) and skipped; the others still
-- start. Before, one error stopped the bootstrap and every later controller (and its
-- shortcuts) silently never started.
local function run(name: string, phase: string, fn: () -> ()): boolean
	local ok, err = xpcall(fn, debug.traceback)
	if not ok then
		ClientDiagnostics.fail(name, phase, err)
		warn(string.format("[ARMAGEDDON] Controller %s failed in %s: %s", name, phase, tostring(err)))
	end
	return ok
end

for _, name in CONTROLLER_ORDER do
	local entry = ClientDiagnostics.entry(name)
	run(name, "require", function()
		local moduleScript = Controllers:WaitForChild(name, 10)
		assert(moduleScript and moduleScript:IsA("ModuleScript"), "Controller is not a ModuleScript: " .. name)
		table.insert(loaded, { name = name, module = require(moduleScript) :: any })
		entry.required = true
	end)
end

for _, item in loaded do
	local entry = ClientDiagnostics.entry(item.name)
	entry.initialized = run(item.name, "Init", function()
		if item.module.Init then
			item.module.Init()
		end
	end)
end

for _, item in loaded do
	local entry = ClientDiagnostics.entry(item.name)
	if entry.initialized then
		entry.started = run(item.name, "Start", function()
			if item.module.Start then
				item.module.Start()
			end
		end)
		if entry.started then
			print("[ARMAGEDDON] Controller started: " .. item.name)
		end
	end
end

local failures = ClientDiagnostics.failures()
print(
	string.format(
		"[ARMAGEDDON] Client ready for %s (%d controllers%s)",
		Players.LocalPlayer.Name,
		#loaded,
		if failures > 0 then string.format(", %d FAILED – see warnings above", failures) else ""
	)
)
