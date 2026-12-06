--!strict
--[[
	Studio-only developer commands (ids, labels, dashboard layout and argument rules).
	The server only creates the DevRemotes folder when RunService:IsStudio() is true, so these
	can never be triggered in a published game.

	P2.1 dashboard layout: every command has a tab, a section and a description (tooltip).
	  client = true   runs only on the client (DevPanelController handlers) – never sent
	  arg             optional argument rule, validated on the server (validateArg):
	                    { kind = "option", options = { … }, labels = { [option] = text }? }
	                      → rendered as a dropdown; choosing an option runs the command
	                    { kind = "int", min, max, default, presets = { … }? }
	                      → rendered as a number input with preset chips and a Run button
	                  Commands without `arg` accept no argument (anything sent is rejected).
	Pure data + pure validation (no Roblox APIs) – unit-tested (tests/DevTools.spec.luau).
]]

export type ArgSpec = {
	kind: string,
	options: { any }?,
	labels: { [any]: string }?,
	min: number?,
	max: number?,
	default: number?,
	presets: { number }?,
}

export type DevCommand = {
	id: string,
	label: string,
	tab: string,
	section: string,
	description: string,
	client: boolean?,
	arg: ArgSpec?,
}

local TABS = {
	"Character & Progression",
	"Combat & Skills",
	"Enemies & Encounters",
	"Boss Testing",
	"Items & Equipment",
	"Audio Mixer",
	"Performance & Benchmarks",
	"Diagnostics",
}

local CHAR, COMBAT, ENEMY, BOSS = TABS[1], TABS[2], TABS[3], TABS[4]
local AUDIO, PERF, DIAG = TABS[6], TABS[7], TABS[8]

local function cmd(
	id: string,
	label: string,
	tab: string,
	section: string,
	description: string,
	extra: { [string]: any }?
): DevCommand
	local entry: any = { id = id, label = label, tab = tab, section = section, description = description }
	for key, value in extra or {} do
		entry[key] = value
	end
	return table.freeze(entry)
end

local commands: { DevCommand } = {
	-- Character & Progression
	cmd("Damage10", "Damage 10", CHAR, "Resources", "Deal 10 damage to your character."),
	cmd("Damage50", "Damage 50", CHAR, "Resources", "Deal 50 damage to your character."),
	cmd("SpendMana20", "Spend 20 Mana", CHAR, "Resources", "Spend 20 mana (refused when not enough)."),
	cmd("DrainMana", "Drain All Mana", CHAR, "Resources", "Set mana to 0."),
	cmd("Kill", "Kill", CHAR, "Resources", "Kill your character (death and respawn flow)."),
	cmd("RestoreFull", "Restore Full", CHAR, "Resources", "Restore life and mana to maximum."),
	cmd("ResetDodge", "Reset Dodge Cooldown", CHAR, "Resources", "Refill dodge charges immediately."),
	cmd("Grant100Xp", "Grant 100 XP", CHAR, "Experience", "Grant 100 experience (server-validated)."),
	cmd("Grant1000Xp", "Grant 1,000 XP", CHAR, "Experience", "Grant 1,000 experience."),
	cmd("GainLevel", "Gain 1 Level", CHAR, "Experience", "Advance exactly one level."),
	cmd("SetLevel", "Set Level", CHAR, "Experience", "Set your character level (1–255).", {
		arg = table.freeze({ kind = "int", min = 1, max = 255, default = 60, presets = { 1, 60, 150, 254, 255 } }),
	}),
	cmd("ResetAttributes", "Reset Attributes", CHAR, "Reset", "Refund every allocated attribute point."),
	cmd("ResetProgression", "Reset Character Progression", CHAR, "Reset", "Back to level 1, 0 XP, no attributes."),

	-- Combat & Skills
	cmd("FoJPreset", "Flame of Judgment test modifiers", COMBAT, "Skill modifiers", "Studio-only modifier presets.", {
		arg = table.freeze({
			kind = "option",
			options = { "FoJBase", "FoJTargets2", "FoJTargets5", "FoJArea100", "FoJArea300", "FoJSplash60" },
			labels = {
				FoJBase = "Base (clear modifiers)",
				FoJTargets2 = "+2 Targets",
				FoJTargets5 = "+5 Targets",
				FoJArea100 = "100% increased AoE",
				FoJArea300 = "300% increased AoE",
				FoJSplash60 = "60% Splash",
			},
		}),
	}),
	cmd("SpawnDummies", "Spawn Dummies", COMBAT, "Training dummies", "Spawn the training dummies."),
	cmd("ResetDummies", "Reset Dummies", COMBAT, "Training dummies", "Reset dummy health."),
	cmd("VfxTest", "Play Effects Showcase", COMBAT, "Effects", "Play every combat effect once.", { client = true }),

	-- Enemies & Encounters
	cmd("Spawn25", "Spawn 25 Demons", ENEMY, "Spawn", "Dev enemies: no XP, not part of the wave."),
	cmd("Spawn50", "Spawn 50 Demons", ENEMY, "Spawn", "Dev enemies: no XP, not part of the wave."),
	cmd("Spawn100", "Spawn 100 Demons", ENEMY, "Spawn", "Dev enemies: no XP, not part of the wave."),
	cmd("SpawnImps10", "Spawn 10 Imps", ENEMY, "Spawn", "Ranged Infernal Imps."),
	cmd("SpawnImps25", "Spawn 25 Imps", ENEMY, "Spawn", "Ranged Infernal Imps."),
	cmd("SpawnMixed", "Spawn Mixed (12+6)", ENEMY, "Spawn", "12 demons and 6 imps."),
	cmd("ClearEnemies", "Clear Enemies", ENEMY, "Encounter", "Remove every enemy and enemy projectile."),
	cmd("RestartEncounter", "Restart Encounter", ENEMY, "Encounter", "Back to wave 1."),
	cmd("ToggleWaves", "Pause / Resume Waves", ENEMY, "Encounter", "Toggle the wave timer."),
	cmd("TestWave", "Test Wave", ENEMY, "Encounter", "Start from this wave number (monster level).", {
		arg = table.freeze({ kind = "int", min = 1, max = 255, default = 10, presets = { 3, 10, 50, 150 } }),
	}),

	-- Boss Testing
	cmd("SpawnGatekeeper", "Spawn Gatekeeper (no XP)", BOSS, "Encounter", "Full boss flow without boss XP."),
	cmd("StartBossEncounter", "Start Boss Encounter (XP)", BOSS, "Encounter", "The normal XP-eligible encounter."),
	cmd("ResetBossEncounter", "Reset Boss Encounter", BOSS, "Encounter", "Remove the boss and reset."),
	cmd("BossHp", "Set Boss HP", BOSS, "Health & phases", "Set the active boss's health.", {
		arg = table.freeze({
			kind = "option",
			options = { 75, 69, 65, 29, 25 },
			labels = { [75] = "75%", [69] = "69% (Phase II)", [65] = "65%", [29] = "29% (Phase III)", [25] = "25%" },
		}),
	}),
	cmd("ForceSlam", "Force Infernal Slam", BOSS, "Attacks", "Runs after the current attack."),
	cmd("ForceCleave", "Force Crescent Cleave", BOSS, "Attacks", "Runs after the current attack."),
	cmd("ForceNova", "Force Infernal Nova", BOSS, "Attacks", "Runs after the current attack."),
	cmd("ForceSummon", "Force Summon Legion", BOSS, "Attacks", "Summon cap still applies."),
	cmd("SummonNearWall", "Summon Near Wall", BOSS, "Summons", "Move the boss near a wall, then summon."),
	cmd("SummonInCorner", "Summon In Corner", BOSS, "Summons", "Move the boss into a corner, then summon."),
	cmd("SummonRepeat3", "Summon Legion ×3", BOSS, "Summons", "Three summons in a row (cap applies)."),

	-- Audio Mixer (the mixer itself is embedded in the tab)
	cmd(
		"AudioTest",
		"Play All Audio Hooks",
		AUDIO,
		"Diagnostics",
		"Play every configured sound once.",
		{ client = true }
	),
	cmd("AudioDebugToggle", "Toggle Live Audio Log", AUDIO, "Diagnostics", "Log every sound start.", { client = true }),
	cmd(
		"AudioPrintRecent",
		"Print Recent + Counters",
		AUDIO,
		"Diagnostics",
		"Recent sounds and counters → Output.",
		{
			client = true,
		}
	),

	-- Performance & Benchmarks
	cmd("PerfPanel", "Performance Panel", PERF, "Live panel", "Open / close the live overlay.", { client = true }),
	cmd(
		"PerfReport",
		"Performance Report → Output",
		PERF,
		"Live panel",
		"Print a full report once.",
		{ client = true }
	),
	cmd("BenchType", "Benchmark enemy type", PERF, "Benchmark settings", "Enemy composition.", {
		arg = table.freeze({ kind = "option", options = { "Demons", "Imps", "Mixed" } }),
	}),
	cmd("BenchCount", "Benchmark enemy count", PERF, "Benchmark settings", "Constant enemy count.", {
		arg = table.freeze({ kind = "option", options = { 50, 100, 200, 400 } }),
	}),
	cmd("BenchCombat", "Benchmark combat load", PERF, "Benchmark settings", "Automatic Flame of Judgment load.", {
		arg = table.freeze({
			kind = "option",
			options = { "None", "FoJTargets5", "FoJArea300" },
			labels = { None = "None", FoJTargets5 = "FoJ +5 targets", FoJArea300 = "FoJ +300% AoE" },
		}),
	}),
	cmd("BenchWindow", "Benchmark window", PERF, "Benchmark settings", "Measurement window in seconds.", {
		arg = table.freeze({ kind = "option", options = { 30, 60 } }),
	}),
	cmd("BenchStart", "Start Benchmark", PERF, "Run", "Run with the settings above."),
	cmd("BenchSummons", "Boss Summons Benchmark", PERF, "Run", "Repeated boss summons."),
	cmd("BenchLifecycle", "Run Lifecycle Cycles", PERF, "Run", "Repeated encounter cleanup cycles."),
	cmd("BenchStop", "Stop + Clean Up", PERF, "Run", "Stop the running benchmark."),

	-- Diagnostics
	cmd("Quality", "Visual quality preset", DIAG, "Visuals", "Cosmetic only (same as Settings → Graphics).", {
		client = true,
		arg = table.freeze({ kind = "option", options = { "Low", "Medium", "High" } }),
	}),
}

local byId: { [string]: DevCommand } = {}
for _, command in commands do
	assert(byId[command.id] == nil, "duplicate dev command " .. command.id)
	assert(table.find(TABS, command.tab) ~= nil, "unknown tab for " .. command.id)
	byId[command.id] = command
end

local DevCommands = {}

DevCommands.Tabs = table.freeze(TABS)
DevCommands.List = table.freeze(commands)
DevCommands.ById = table.freeze(byId)
DevCommands.MaxIdLength = 32

-- Validates a client-sent argument for a command. Returns (ok, normalized argument).
function DevCommands.validateArg(command: DevCommand, arg: any): (boolean, any)
	local spec = command.arg
	if not spec then
		return arg == nil, nil
	end
	if spec.kind == "option" then
		for _, option in spec.options or {} do
			if option == arg and type(option) == type(arg) then
				return true, option
			end
		end
		return false, nil
	elseif spec.kind == "int" then
		if type(arg) ~= "number" or arg ~= arg or arg % 1 ~= 0 then
			return false, nil
		end
		if arg < (spec.min :: number) or arg > (spec.max :: number) then
			return false, nil
		end
		return true, arg
	end
	return false, nil
end

-- Full request check: (commandId, arg) -> (command?, normalized arg).
function DevCommands.check(commandId: any, arg: any): (DevCommand?, any)
	if type(commandId) ~= "string" or #commandId == 0 or #commandId > DevCommands.MaxIdLength then
		return nil, nil
	end
	local command = byId[commandId]
	if not command or command.client then
		return nil, nil
	end
	local ok, value = DevCommands.validateArg(command, arg)
	if not ok then
		return nil, nil
	end
	return command, value
end

-- Search: case-insensitive match on label, description, section and tab.
function DevCommands.matches(command: DevCommand, query: string): boolean
	if query == "" then
		return true
	end
	local needle = string.lower(query)
	for _, field in { command.label, command.description, command.section, command.tab } do
		if string.find(string.lower(field), needle, 1, true) then
			return true
		end
	end
	return false
end

return table.freeze(DevCommands)
