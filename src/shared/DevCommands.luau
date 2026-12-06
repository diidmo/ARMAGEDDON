--!strict
--[[
	Studio-only developer test commands (ids and button labels).
	The server only creates the DevCommand remote when RunService:IsStudio() is true,
	so these can never be triggered in a published game.
]]

export type DevCommand = { id: string, label: string }

local commands: { DevCommand } = {
	{ id = "Damage10", label = "Damage 10" },
	{ id = "Damage50", label = "Damage 50" },
	{ id = "SpendMana20", label = "Spend 20 Mana" },
	{ id = "DrainMana", label = "Drain All Mana" },
	{ id = "Kill", label = "Kill" },
	{ id = "RestoreFull", label = "Restore Full" },
	{ id = "SpawnDummies", label = "Spawn Dummies" },
	{ id = "ResetDummies", label = "Reset Dummies" },
	{ id = "Spawn25", label = "Spawn 25 Demons" },
	{ id = "Spawn50", label = "Spawn 50 Demons" },
	{ id = "Spawn100", label = "Spawn 100 Demons" },
	{ id = "SpawnImps10", label = "Spawn 10 Imps" },
	{ id = "SpawnImps25", label = "Spawn 25 Imps" },
	{ id = "SpawnMixed", label = "Spawn Mixed (12+6)" },
	{ id = "ClearEnemies", label = "Clear Enemies" },
	{ id = "RestartEncounter", label = "Restart Encounter" },
	{ id = "ToggleWaves", label = "Pause/Resume Waves" },
	{ id = "ResetDodge", label = "Reset Dodge Cooldown" },
	{ id = "Grant100Xp", label = "Grant 100 XP" },
	{ id = "Grant1000Xp", label = "Grant 1,000 XP" },
	{ id = "GainLevel", label = "Gain 1 Level" },
	{ id = "SetLevel60", label = "Set Level 60" },
	{ id = "SetLevel150", label = "Set Level 150" },
	{ id = "SetLevel254", label = "Set Level 254" },
	{ id = "SetLevel255", label = "Set Level 255 (max)" },
	{ id = "ResetAttributes", label = "Reset Attributes" },
	{ id = "ResetProgression", label = "Reset Character Progression" },
	{ id = "TestWave3", label = "Test Wave 3 (Imps)" },
	{ id = "TestWave10", label = "Test Wave 10 (Lv 10)" },
	{ id = "TestWave50", label = "Test Wave 50 (Lv 50)" },
	{ id = "TestWave150", label = "Test Wave 150 (Lv 150)" },
	-- M8 boss
	{ id = "SpawnGatekeeper", label = "Spawn Gatekeeper (no XP)" },
	{ id = "StartBossEncounter", label = "Start Boss Encounter (XP)" },
	{ id = "BossHp75", label = "Set Boss HP to 75%" },
	{ id = "BossHp65", label = "Set Boss HP to 65%" },
	{ id = "BossHp25", label = "Set Boss HP to 25%" },
	{ id = "ResetBossEncounter", label = "Reset Boss Encounter" },
	{ id = "ForceSlam", label = "Force Infernal Slam" },
	{ id = "ForceCleave", label = "Force Crescent Cleave" },
	{ id = "ForceNova", label = "Force Infernal Nova" },
	{ id = "ForceSummon", label = "Force Summon Legion" },
	{ id = "FoJBase", label = "FoJ: Base (clear mods)" },
	{ id = "FoJTargets2", label = "FoJ: +2 Targets" },
	{ id = "FoJTargets5", label = "FoJ: +5 Targets" },
	{ id = "FoJArea100", label = "FoJ: 100% inc. AoE" },
	{ id = "FoJArea300", label = "FoJ: 300% inc. AoE" },
	{ id = "FoJSplash60", label = "FoJ: 60% Splash" },
}

return table.freeze(commands)
