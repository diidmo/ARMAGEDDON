--!strict
--[[
	Lune test runner. Run from the repository root:
	    lune run tests/run
	Add new spec files to SPECS. Exits with code 1 if any test fails.
]]

local process = require("@lune/process")
local TestKit = require("./TestKit")

local SPECS: { { name: string, spec: (any) -> () } } = {
	{ name = "SaveSchema", spec = require("./SaveSchema.spec") },
	{ name = "IsoMath", spec = require("./IsoMath.spec") },
	{ name = "ResourcePool", spec = require("./ResourcePool.spec") },
	{ name = "DamageMath", spec = require("./DamageMath.spec") },
	{ name = "CastMath", spec = require("./CastMath.spec") },
	{ name = "RateLimiter", spec = require("./RateLimiter.spec") },
	{ name = "SpatialGrid", spec = require("./SpatialGrid.spec") },
	{ name = "EnemySnapshot", spec = require("./EnemySnapshot.spec") },
	{ name = "EnemyBrain", spec = require("./EnemyBrain.spec") },
	{ name = "SkillResolver", spec = require("./SkillResolver.spec") },
	{ name = "TargetSelection", spec = require("./TargetSelection.spec") },
	{ name = "Progression", spec = require("./Progression.spec") },
	{ name = "CharacterStats", spec = require("./CharacterStats.spec") },
	{ name = "EnemyScaling", spec = require("./EnemyScaling.spec") },
	{ name = "Dodge", spec = require("./Dodge.spec") },
	{ name = "MovementValidation", spec = require("./MovementValidation.spec") },
	{ name = "RangedEnemy", spec = require("./RangedEnemy.spec") },
	{ name = "Boss", spec = require("./Boss.spec") },
	{ name = "Summon", spec = require("./Summon.spec") },
	{ name = "Audio", spec = require("./Audio.spec") },
	{ name = "AudioMix", spec = require("./AudioMix.spec") },
	{ name = "VisualEffects", spec = require("./VisualEffects.spec") },
	{ name = "Security", spec = require("./Security.spec") },
	{ name = "Lifecycle", spec = require("./Lifecycle.spec") },
	{ name = "Performance", spec = require("./Performance.spec") },
	{ name = "ItemDefinitions", spec = require("./ItemDefinitions.spec") },
	{ name = "ItemGeneration", spec = require("./ItemGeneration.spec") },
	{ name = "ItemCalc", spec = require("./ItemCalc.spec") },
	{ name = "ItemSerialization", spec = require("./ItemSerialization.spec") },
	{ name = "DevTools", spec = require("./DevTools.spec") },
	{ name = "UIMath", spec = require("./UIMath.spec") },
	{ name = "Inventory", spec = require("./Inventory.spec") },
	{ name = "Equipment", spec = require("./Equipment.spec") },
	{ name = "InventorySave", spec = require("./InventorySave.spec") },
	{ name = "EquipmentStats", spec = require("./EquipmentStats.spec") },
	{ name = "InventoryRequest", spec = require("./InventoryRequest.spec") },
	{ name = "DevLoadouts", spec = require("./DevLoadouts.spec") },
	{ name = "InventoryView", spec = require("./InventoryView.spec") },
	{ name = "InventorySecurity", spec = require("./InventorySecurity.spec") },
	{ name = "Hotkeys", spec = require("./Hotkeys.spec") },
}

local t = TestKit.new()

for _, entry in SPECS do
	print(entry.name)
	t.suite = entry.name
	entry.spec(t)
end

print(string.format("\n%d passed, %d failed", t.passed, t.failed))

if t.failed > 0 then
	print("\nFailures:")
	for _, failure in t.failures do
		print("  " .. failure)
	end
	process.exit(1)
end
