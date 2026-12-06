--!strict
--[[
	Studio-only developer test commands (ids and button labels).
	The server only creates the DevCommand remote when RunService:IsStudio() is true,
	so these can never be triggered in a published game.
	M9: commands with `client = true` run only on the client (DevPanelController: audio test,
	visual quality presets) and are never sent to the server.
]]

export type DevCommand = { id: string, label: string, client: boolean? }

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
	-- M9 summon / effects tests
	{ id = "SummonNearWall", label = "Summon Legion Near Wall" },
	{ id = "SummonInCorner", label = "Summon Legion In Corner" },
	{ id = "SummonRepeat3", label = "Summon Legion x3" },
	{ id = "BossPhase2", label = "Boss Phase II (HP 69%)" },
	{ id = "BossPhase3", label = "Boss Phase III (HP 29%)" },
	{ id = "QualityLow", label = "Visual Quality: Low", client = true },
	{ id = "QualityMedium", label = "Visual Quality: Medium", client = true },
	{ id = "QualityHigh", label = "Visual Quality: High", client = true },
	{ id = "AudioTest", label = "Play All Audio Hooks", client = true },
	{ id = "AudioMixer", label = "Audio Mixer (open/close)", client = true },
	{ id = "AudioDebugToggle", label = "Audio Debug: Toggle Live Log", client = true },
	{ id = "AudioPrintRecent", label = "Audio Debug: Print Recent + Counters", client = true },
	{ id = "VfxTest", label = "Play Effects Showcase", client = true },
	{ id = "FoJBase", label = "FoJ: Base (clear mods)" },
	{ id = "FoJTargets2", label = "FoJ: +2 Targets" },
	{ id = "FoJTargets5", label = "FoJ: +5 Targets" },
	{ id = "FoJArea100", label = "FoJ: 100% inc. AoE" },
	{ id = "FoJArea300", label = "FoJ: 300% inc. AoE" },
	{ id = "FoJSplash60", label = "FoJ: 60% Splash" },
}

return table.freeze(commands)
