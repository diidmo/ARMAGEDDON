# ARMAGEDDON – Development Log

## Current status

- **Phase:** 1 – Core Prototype
- **Milestone:** M8 (The Gatekeeper boss encounter, reusable boss framework) implemented, CI green, **awaiting Studio verification by the project owner**. M9 not started (requires approval).
- **M0–M3:** approved. **M5:** approved (all 21 manual test categories passed).
- **M7:** functionally approved (32 of 33 manual test categories passed, no problems reported). **Still unverified:** the full dodge-direction test (M7 criterion 2: WASD screen-relative directions / facing fallback) – repeated in the M8 test steps. Multiplayer M7 behaviour is untested.
- **M6:** functionally approved. The outstanding XP-eligibility criterion (dummies and Studio stress-test enemies give no XP) **passed in the M7 test run – now verified**.
- **M4:** functionally approved (17 Studio tests passed). Training dummies were used successfully in the M7 XP-eligibility test. **Still unverified:** multiplayer / late join and quantitative performance benchmarks (M4 criteria 17–18 below). The arena was too dark → small lighting fix in M5; further polish is in the ROADMAP visual-polish backlog.

## Completed work

### M0 – Project setup and documentation (2026-12-05)

- Rojo project (`default.project.json`) mapping `src/shared`, `src/server`, `src/client`.
- Toolchain configs: `rokit.toml`, `stylua.toml`, `selene.toml`, `.luaurc`, `.gitignore`.
- CI workflow: StyLua check, Selene lint, Lune unit tests, `rojo build`.
- Server bootstrap with explicit service order (Init → Start) and `PlayerDataService` (in-memory profiles).
- Client bootstrap.
- Versioned save schema (`Shared/Data/SaveSchema`, version 1) with migration framework.
- Lune test runner (`tests/run.luau`) and SaveSchema tests.
- Documentation set and CLAUDE.md.

### M1 – Isometric camera, movement and aiming (2026-12-05)

- `Config/Camera` (pitch, yaw, FOV, default/min/max zoom, zoom step, follow and zoom smoothing, focus height, snap distance), `Config/Movement` (walk speed, jump toggle, keys), `Config/Debug` (aim marker).
- `Util/IsoMath`: pure camera/movement/aim math with unit tests.
- `CameraController`: Scriptable fixed-angle camera, smooth follow, mouse-wheel zoom, re-applied every frame (survives respawn, no right-click rotation).
- `MovementController`: replaces Roblox default keyboard controls; screen-relative WASD/arrow keys, normalized diagonals, jumping disabled, ignores keys while typing in chat.
- `AimController`: cursor ray onto the ground plane at the character's feet, computed after the camera each frame; `GetAimPoint()` for M3; Studio-only aim marker.
- StarterPlayer: shift-lock disabled, jump power 0, keyboard/mouse movement mode.
- Client bootstrap now loads controllers from `Client/Controllers`.

### M2 – Character resources and HUD (2026-12-05)

- **M1 chat fix:** `GetFocusedTextBox()` does not detect Roblox's TextChatService chat bar (CoreGui), so `IsKeyDown` polling moved the character while typing. Movement now only counts keys pressed while not captured by UI (`gameProcessed = false`), checks `ChatInputBarConfiguration.IsFocused`, and clears held keys on text-box focus and window focus loss.
- `Util/ResourcePool`: pure health/mana rules (clamping, invalid-amount rejection, death, regen only while alive, display rounding) with unit tests.
- `Config/Character`: base max health/mana 100, regen 1 HP/s and 5 MP/s, 10 Hz regen tick, 3 s respawn.
- `CharacterService` (server): one pool per player, one Heartbeat regen loop for all players, death (own pool, Reset Character, void) and respawn via `Players.RespawnTime`, replication through Player attributes (`Shared/PlayerAttributes`), public API: `ApplyDamage`, `Heal`, `SpendMana`, `RestoreMana`, `Kill`, `RestoreFull`, `IsAlive`, `GetResources`. No client remote can change resources.
- Default Roblox health regeneration replaced by an empty `StarterCharacterScripts.Health` script; Humanoid overhead health bar and CoreGui health bar hidden.
- `HUDController`: health orb, mana orb, 6-slot hotbar (LMB ⚡, RMB 🔥 placeholders; Q/E/R/F empty), class name, level, XP bar (empty until M6), "YOU HAVE FALLEN" with respawn countdown, smooth fills, UIScale by viewport height, `SetSlotCooldown()` hook. Built once (`ResetOnSpawn = false`), duplicates destroyed.
- `DevService` + `DevPanelController`: Studio-only test panel (Damage 10/50, Spend 20 Mana, Drain All Mana, Kill, Restore Full). The remote is only created when `RunService:IsStudio()`; commands are whitelisted and rate-limited.

### M3 – Holy Bolt and combat foundation (2026-12-05)

- **Data:** `Config/Skills` (Holy Bolt), `Config/Classes` (owned skills + hotbar), `Config/Combat` (aim limits, timing tolerance, rate limits, projectile caps), `Config/Debug.TrainingDummies`.
- **Pure logic (unit-tested):** `Util/DamageMath` (integer base roll, crits, increased/more hook), `Util/CastMath` (finite checks, cast interval, cooldown gate, cast-sequence validation, direction, swept segment-vs-circle, skill validation), `Util/RateLimiter` (token bucket).
- **Networking:** `Shared/Net` declares all gameplay remotes (CastRequest, CastRejected, ProjectileSpawned, ProjectileEnded, DamageDealt).
- **Server:** `Combat/TargetRegistry` (damageable-target interface), `ProjectileService` (one Heartbeat loop, data-only projectiles, swept collision vs world raycast and targets, limits), `CombatService` (validation pipeline, damage rolls), `TrainingDummyService` (Studio only: dummies at 25 / 85 / 100 studs, 5000 HP, auto reset, dev reset).
- **Client:** `InputController` now owns all raw input (keys + mouse, chat-safe; MovementController uses it), `SkillController` (hold LMB, local gating, facing, HUD slot state), `EffectsController` (predicted projectile visuals with reconciliation, cast flash, impacts, crit burst, damage numbers).
- **HUD:** LMB slot shows the cooldown sweep, a blue tint when Holy Bolt cannot be used (dead; originally also mana < 3) and a red flash when a cast is refused.
- **Dev panel:** new "Reset Dummies" button.

### M4 – Enemy system, Lesser Demon and Infernal Arena (2026-12-05)

- **Holy Bolt change (M3 approval):** `manaCost = 0`. CombatService skips mana entirely for zero-cost skills (no spend, no refund, never `NoMana`); cast interval, alive state, validation and rate limits unchanged. SkillController/HUD only check mana for skills with `manaCost > 0` (LMB never greys out or flashes for mana). Mana validation remains for future mana-costing skills. Unit test: every class's LMB skill costs 0 mana.
- **Config:** `Config/Enemies` (Lesser Demon, simulation and rendering settings), `Config/Arena` (layout, colours, lighting, waves), `Debug.TrainingDummies.AutoSpawn = false`.
- **Pure logic (unit-tested):** `Util/SpatialGrid`, `Util/EnemySnapshot` (buffer codec, chunking, sequence wrap), `Util/WaveMath`, `Combat/EnemyBrain` (state machine).
- **Server:** `EnemyService` (data enemies, fixed 20 Hz loop, TargetRegistry integration, batched reliable events, unreliable snapshots, sync requests, Studio perf stats), `TargetRegistry` spatial grid + `ProjectileService` grid queries, `ArenaService` (arena from code, spawn picking), `WaveService` (waves, reset on death, dev restart/pause), `DevService` new commands.
- **Client:** `EnemyController` (pooled original demon models, interpolation, telegraphs, hit flash, health bars, spawn/death animation, resync, cosmetic projectile probe), `EncounterController` (wave panel + banner), `EffectsController` projectile visuals stop at rendered enemies, dev panel performance readout.
- **Dev panel:** Spawn Dummies, Spawn 25 / 50 / 100 Demons, Clear Enemies, Restart Encounter, Pause/Resume Waves; FPS / server enemies / sim ms / snapshot KB/s readout.

### M5 – Flame of Judgment (revised) and skill resolution (2026-12-05)

- **Arena visibility:** configurable lighting pass in `Config/Arena.Lighting` (dusk ClockTime, brighter ambient, lighter atmosphere, exposure compensation). No redesign.
- **Config:** `Skills.FlameOfJudgment` (beam spec), `cooldown` field on every skill, Archangel owns FoJ and binds it to RMB, new `Combat` keys (MaxResolvedTargets, MaxSplashTargetsPerBeam, BeamStagger, SplashOverlapBetweenBeams, NoTargetRetryDelay), `Debug.SkillModifierTests`, HUD RMB icon ☀.
- **Pure logic (unit-tested):** `Util/SkillResolver` (base → resolved, √ area rule, splash points vs increased, target cap), `Util/TargetSelection` (uniform pick without replacement, radius test), `CastMath.validateSkill` (beams, cooldown).
- **Server:** generic cast pipeline in `CombatService` (resolver, beam branch, `NoTargets` before any cost), `BeamService` (tracking, impact, primary + splash, cancellation), `Combat/SkillModifiers`, `Combat/DamageFeedback` (batched numbers), `WaveService` cancels pending strikes on reset, `DevService` FoJ presets.
- **Client:** `SkillController` rewritten around resolved skills (LMB + RMB independent, local prechecks, rejection handling, tooltips), `BeamController` (marker, gathering light, sky beam, shockwave, sparks), `HUDController` tooltip + refusal message, batched damage numbers (splash numbers smaller), `EnemyController.GetRenderedPosition/AnyWithin`.

### M6 – Experience, leveling, attributes and character statistics (2026-12-05)

All new formulas are **[Preliminary]** prototype values (see BALANCE.md).
- **Config:** `Config/Experience` (max level 255, 3 attribute + 1 skill point per level, XP curve, monster XP, low-level penalty, rarity multipliers, death penalty 0, killing-blow credit), `Config/Attributes` (per-point bonuses, per-level life/mana, allocation limits), `Enemies.Scaling` (health ×1.10 / damage ×1.06 per monster level, caps), `Arena.Waves.MonsterLevelPerWave` + `AwardExperience`, `Debug.DevEnemiesAwardXp = false`, `HUD.LevelUp` (banner, beam/ring, empty sound id).
- **Pure logic (unit-tested):** `Util/Progression` (XP curve, monster XP, penalty, multi-level rewards, cap, points, validated atomic allocation, reset, set level, reward eligibility), `Util/CharacterStats` (the single derived-stat calculation + conversion to skill modifiers by tag), `Util/EnemyScaling`, `SkillResolver.combine` + `increasedSpeed`, save schema v2 (bonus point counters, skills table) with v1→v2 migration.
- **Server:** `ProgressionService` (XP from eligible kills, level-ups, `AllocateAttribute` validation + rate limit, dev/quest hooks), `CharacterService` (stats from CharacterStats, `RefreshStats`, progression attributes), `EnemyService` (monster level, scaled health/damage, XP-eligibility flag, killer recorded once), `WaveService` (monster level = wave, Studio test waves), `CombatService.resolveFor` (character stats enter SkillResolver once), dev commands.
- **Client:** `CharacterPanelController` (C), `LevelUpController` (banner, beam, ring), HUD XP percentage / tooltip / MAX LEVEL / points badge, `SkillController` uses stat-modified resolved skills (tooltips), encounter panel shows monster level, scrolling dev panel.

### M7 – Dodge, movement validation and ranged enemies (2026-12-05)

All new numbers are **[Preliminary]** (see BALANCE.md).
- **Config:** `Config/Dodge` (base 15 studs / 0.15 s / 2 s cooldown / 0 mana / 1 charge / no i-frames, limits, collision radius, request rate limit), `Config/MovementValidation` (movement budget model), `Enemies.Definitions.InfernalImp` + `Enemies.Projectiles.ImpFireball`, `attackKind` on every enemy, `Arena.Waves.Composition` (100% Lesser Demons in waves 1–2, 80/20 from wave 3), `Combat.MaxEnemyProjectiles`, `Debug.MixedGroup`.
- **Pure logic (unit-tested):** `Util/DodgeMath` (base → resolved parameters with future modifier hooks, direction validation/normalization, charges/cooldown, arena clamp along the dash), `Util/MovementMath` (movement budget with debt, grants, bounds), `Util/FactionRules` (no friendly fire), `WaveMath.composition` / `spawnOrder`, ranged behaviour in `EnemyBrain` (hysteresis move modes, standing wind-up, fire once at the end).
- **Server:** `MovementService` (dodge request validation chain, swept dash end, authoritative result + broadcast, movement sampler with corrections, `Teleport` / `ResetDodge` hooks), `CharacterService` registers players as combat targets (faction Players), `ProjectileService` factions, per-faction cap, `ClearFaction`, pre-rolled damage, `EnemyService` ranged fire, `WaveService` mixed spawn queue and enemy-projectile cleanup on reset, dev commands.
- **Client:** `DodgeController` (Space, WASD/facing direction, prediction + reconciliation, trail/afterimage/golden particles, also for other players), HUD dodge indicator with tooltip, `InputController.OnKeyPressed`, `MovementController.GetMoveDirection`, Infernal Imp model with charge orb and aim line, fire-style hostile projectiles in `EffectsController`.

### M8 – The Gatekeeper boss encounter (2026-12-06)

All boss numbers are **[Preliminary]** prototype values (see BALANCE.md).
- **Config:** `Config/Bosses` (boss framework data: identity, level 10, ×10 XP, move speed 7, stop distance, attack gap, repetition limit, summon cap, 3 phases with thresholds 70% / 30% and phase III modifiers, attacks Infernal Slam / Crescent Cleave / Infernal Nova, summon group Legion), `Enemies.Definitions.Gatekeeper` (body: 2,000 HP authored at level 10, radius 2.6, height 10, `attackKind = "Boss"`), `Enemies.Projectiles.GatekeeperNova`, `Arena.Waves.BossAfterWave = 10` / `BossId` / `BossIntroSeconds`.
- **Pure logic (unit-tested):** `Server/Combat/BossBrain` (boss state machine, scheduler with phase/range/cooldown/repetition rules and weighted choice, one attack at a time, phase transitions once each incl. multiple thresholds per hit, staggered summons cancelled on death, phase modifiers, dev-forced attacks queued after the current one), `Util/BossMath` (circle and cone hit tests, radial directions, summon allowance), `EnemyScaling.relativeLevel` (stats authored at a level are not scaled twice), `Progression.killExperience` experience multiplier.
- **Server:** `BossService` (registers the "Boss" brain with EnemyService, executes attacks once on the server, radial projectiles through ProjectileService, phases from health changes, summon portals and spawns with limits, boss HUD state, cleanup on death/reset, dev hooks), `EnemyService` (custom brains, experience multiplier, health-changed callback, `SetHealth`, `FireProjectile`, `Broadcast`, `ForEachLivingPlayer`, relative-level scaling), `WaveService` (wave 10 → BossIntro → Boss → Victory, reset rules, Start/Reset boss encounter), `ProgressionService` (multiplier), `DevService` boss commands.
- **Client:** Gatekeeper model and boss attack poses in `EnemyController`; `BossController` (red circle/cone/nova-lane telegraphs, slam shockwave + debris, cleave flash, nova burst, phase pulse + "PHASE II/III" notice, summon portals, top-centre boss bar with phase markers and smooth health); `EncounterController` boss introduction and victory banners.

## Testing record

| Date | What | How | Result |
|---|---|---|---|
| 2026-12-05 | StyLua format check, Selene lint, Lune unit tests (8 SaveSchema tests), `rojo build` | GitHub Actions CI | **Passed** (first two runs failed on one formatting issue and a missing `build/` folder; both fixed) |
| 2026-12-05 | Studio sync and bootstrap (M0) | Owner, Roblox Studio + Rojo 7.7.1 | **Passed** – all four startup messages, no script errors |
| 2026-12-05 | M1: StyLua, Selene, Lune (SaveSchema + IsoMath tests), `rojo build` | GitHub Actions CI | **Passed** – 18/18 tests, 0 lint errors, format clean, place builds |
| 2026-12-05 | M1 camera/movement/aim in Studio | Owner | **9/10 passed**; chat movement test failed (fixed in M2) |
| 2026-12-05 | M2: StyLua, Selene, Lune (29 tests: SaveSchema, IsoMath, ResourcePool), `rojo build` | GitHub Actions CI | **Passed** (first run failed on one formatting line; fixed) |
| 2026-12-05 | M2 resources/HUD/dev panel + M1 chat re-test in Studio | Owner | **Passed** – 16/16 |
| 2026-12-05 | M3: StyLua, Selene, Lune (48 tests: + DamageMath, CastMath, RateLimiter, skill/class config), `rojo build` | GitHub Actions CI | **Passed** (first run: formatting only – lint, tests and build already passed) |
| 2026-12-05 | M3 Holy Bolt in Studio | Owner | **Passed** – approved, with the mandatory change Holy Bolt mana cost → 0 (done in M4) |
| 2026-12-05 | M4: StyLua, Selene, Lune (68 tests: + SpatialGrid, EnemySnapshot, EnemyBrain/WaveMath, LMB-zero-mana rule), `rojo build` | GitHub Actions CI | **Passed** (first run: formatting only – lint, tests and build already passed) |
| 2026-12-05 | M4 enemies/arena/waves in Studio | Owner | **17 passed – functionally approved.** Arena too dark (fixed in M5). **Not tested:** training dummies, multiplayer/late join, quantitative performance benchmarks. |
| 2026-12-05 | M5: StyLua, Selene, Lune (80 tests: + SkillResolver, TargetSelection incl. statistical uniformity, FoJ config), `rojo build` | GitHub Actions CI | **Passed** (first run: formatting, and one uniformity test failed because the test's own LCG random generator was too correlated → replaced by xorshift32) |
| 2026-12-05 | M5 Flame of Judgment in Studio | Owner | **Passed – all 21 manual test categories. Approved.** |
| 2026-12-05 | M6: StyLua, Selene, Lune (+ Progression, CharacterStats, EnemyScaling, SaveSchema v2 migration), `rojo build` | GitHub Actions CI | **Passed** – 108 tests, 0 lint errors/warnings, place builds (first run: formatting only) |
| 2026-12-05 | M6 progression in Studio | Owner | **22 of 23 categories passed – functionally approved.** **Not tested:** XP eligibility of training dummies and Studio stress-test enemies. |
| 2026-12-05 | M7: StyLua, Selene, Lune (+ Dodge, MovementValidation, RangedEnemy specs), `rojo build` | GitHub Actions CI | **Passed** – 133 tests (108 previous + 25 new), 0 lint errors/warnings, place builds (first run: formatting only) |
| 2026-12-05 | M7 dodge, imps, mixed waves in Studio | Owner | **32 of 33 categories passed – functionally approved**, no problems reported. M6 XP eligibility (dummies, stress-test enemies) passed → verified. **Not fully tested:** dodge direction. |
| 2026-12-06 | M8: StyLua, Selene, Lune (+ Boss spec), `rojo build` | GitHub Actions CI | **Passed** – 150 tests (133 previous + 17 new), 0 lint errors/warnings, place builds (first run: formatting and one Selene argument-count error, fixed) |
| 2026-12-06 | M8 boss encounter in Studio | Owner | **Pending** |

## Known issues

- Studio shows `ContentId: rbxassetid://203785492 failed due to: Asset type does not match requested type` (x2). No project code loads assets, so this comes from Studio or a plugin, not ARMAGEDDON. Harmless; ignored unless it starts affecting the game.
- M1: default Roblox keyboard controls are disabled, so mobile/gamepad movement does not work yet (PC-only for Phase 1; InputController abstraction comes with skills in M3).
- M1: WalkSpeed is applied on the client. Since M7 the server validates movement with a tolerant budget model (see M7 notes); full hardening is M10.
- M1: the aim plane is the floor height under the character; on multi-level terrain the aim point uses the character's current floor (fine for the flat Phase 1 arena).
- M1: character still faces its movement direction; facing the aim point while casting is part of M3.
- M2: if a movement key is still held when chat closes, it must be pressed again to move (intentional: prevents stuck movement).
- M2: no death penalty (Phase 1 arena = 0%, M6 keeps all XP on death). Since M4 players respawn on the arena's summoning circle.
- M2: skill icons are emoji placeholders; final icons in M9.
- M3: the server spawns projectiles from its own (slightly older) view of the character, so with network latency the authoritative bolt can start up to ~1–2 studs behind the predicted visual. Invisible in Studio solo testing; acceptable for now.
- M3: target collision is a vertical cylinder test on the horizontal plane (flat arena); good enough until varied terrain exists.
- M3: projectiles are released at the start of the cast (cast time = time between casts); no cast wind-up animation yet.
- M3: damage numbers are sent one event per hit; batching is planned for M9/M10 hordes.
- M3: the "refused" flash for `NoMana` now targets whichever bound skill costs mana (none yet, since Holy Bolt is free).
- M3: walking into a training dummy is blocked (it is solid); bolts pass through player characters.
- M4: enemies chase in a straight line (no pathfinding) – correct for the open arena; obstacles would need pathing later.
- M4: enemies are rendered ~0.11 s in the past. The local projectile visual stops at the enemy you see; the server decides the real hit with its current positions, so at a fast-moving edge a visual impact can occasionally differ from a server miss/hit (damage numbers always come from the server).
- M4: snapshot traffic grows with moving enemies (~806 bytes per 80 enemies per snapshot). Estimated ~12 KB/s at 100 moving enemies, ~48 KB/s at 400 – to be measured (see below).
- M4: enemy positions use the flat arena floor height (no terrain heights).
- M4: client-side damage numbers are still one event per hit (batching in M9/M10).
- M4: the wave reset rule (everyone dead → wave 1) is temporary until the encounter design is final.
- M4: "Clear Enemies" removes wave enemies too; the wave then continues with the enemies still queued, or counts down to the next wave if none are left.
- M4: the arena replaces Lighting effects/sky of the open place at runtime (the repo is the source of truth); Studio edit mode still shows the template Baseplate until you press Play.
- M5: beam targets and splash use enemy *centres* (not body edges); an enemy whose centre is 8.1 studs away is not splashed even if its body visibly overlaps the ring.
- M5: beams strike the server position of the target; markers follow the client-rendered enemy (~0.1 s behind), so the column can appear a fraction of a stud from the model of a fast-moving demon.
- M5: training dummies are valid Flame of Judgment targets (Studio only).
- M5: the client precheck ("any enemy in range") uses rendered positions; at the edge of the 60-stud range the server may still answer "No enemies in range" – no mana or cooldown is lost.
- M5: modifier presets are per player and reset when the player leaves; they are Studio test tools only and are not saved.
- M5: no cast animation for Flame of Judgment yet (the character keeps moving/facing normally).
- M6: all XP, attribute and monster-scaling numbers are preliminary prototype values; the curve is not tuned for campaign/endgame pacing.
- M6: XP goes entirely to the player who lands the killing blow (temporary rule, `Config/Experience.KillCredit`). In multiplayer, assisting players receive nothing until party sharing exists (Phase 8). Multiplayer XP has not been tested.
- M6: progression is in memory only – leaving the game loses levels and points (no DataStore yet, by design).
- M6: high test waves are effectively unkillable with current skills (monster health ×1.10 per level: level 50 ≈ 4,270 HP, level 150 ≈ 59 million HP, capped at 1,000,000,000). Test waves are for checking scaling and XP values, not balance. Wave 150 also keeps the normal count rule (750 enemies, max 60 active).
- M6: Strength (physical attack damage) and Dexterity (attack speed) show their totals in the panel but no current Archangel skill uses them (both skills are Holy spells) – correct per the design.
- M6: skill points are stored and shown but cannot be spent yet (no skill tree).
- M6: the level-up sound hook plays nothing (no verified audio asset; `Config/HUD.LevelUp.SoundId = ""`).
- M6: dev "Set Level" commands reset allocated attributes (keeps earned = allocated + unspent exact) and do not show the level-up banner when lowering the level.
- M6: the client also receives the enemy level in spawn messages but does not display it per enemy yet (the encounter panel shows the wave's monster level).
- M7: movement validation is a **foundation**, not an anti-cheat. It is tuned to avoid false positives: it allows 1.5× walk speed, absorbs 0.75 s lag bursts and only corrects clearly impossible movement (debt beyond 9 studs). Small speed boosts (< 1.5×), vertical movement (flying, the floor is flat and jumping is disabled), noclip through thin walls shorter than the 3-stud tunnel check, and exploits by a modified client that also fakes its network timing are **not** caught. Full hardening is M10.
- M7: the dodge is client-predicted. With latency the server's dash start is slightly behind the predicted start; the client reconciles only the travel distance (shortened when the server's sweep stops more than 2 studs earlier), so a small positional difference can remain and is replicated normally afterwards.
- M7: dashes pass through enemies, training dummies and other players, but not through walls or out of the arena. A dash that ends inside a demon simply leaves the player overlapping it (enemies are data, not physical).
- M7: imps aim at the player's position at the end of the wind-up (no leading). Projectiles fly straight, no homing; they hit any living player in their path (not only the target).
- M7: imp projectiles hit at the player's centre with a 1.2-stud body radius on the horizontal plane (flat arena); visual and server hit can differ by a fraction of a stud at the edge.
- M7: imps can shoot over/through other demons (no line-of-sight check against enemies); arena walls stop projectiles.
- M7: no dodge or imp sounds yet (audio is M9). No i-frames by design; future modifiers (distance, recovery, charges, duration) exist only as resolver hooks.
- M7: the dodge HUD indicator shows charges only when more than one charge exists (currently never).
- M7: multiplayer behaviour (other players' dodge visuals, imps choosing between players) has not been tested yet.
- M8: the boss scales relative to its authored level 10; spawning it below level 10 does not reduce its stats (no down-scaling yet). The arena boss always uses level 10, even after a Studio test wave such as Test Wave 50.
- M8: "25% increased attack execution rate" in phase III is implemented as attack speed: windups, recoveries, cooldowns and the gap between attacks are divided by 1.25 (so telegraphs are 20% shorter in phase III).
- M8: Infernal Slam is centred towards the target, at most 6 studs from the boss (the 12-stud circle reaches 18 studs in front); targets beyond 16 studs are not slammed. Crescent Cleave tests the player's centre against the 120° angle (body radius only extends the range).
- M8: the boss chases the nearest living player (multiplayer target choice untested). It ignores separation (summons can overlap its model).
- M8: Infernal Nova's 16 lanes are 22.5° apart: at close range (under ~12 studs) the gaps are narrower than a player, so standing next to the boss during a nova means a hit – move outward (lanes are shown on the ground) or out of reach. Consecutive novas alternate by half a lane.
- M8: dev "Clear Enemies" also removes the boss; during the boss fight the encounter then restarts from the boss introduction (not a defeat, no XP).
- M8: after Victory the encounter stays completed until Restart Encounter / Reset Boss Encounter, or until every player has died (normal reset rule → back to the start wave).
- M8: Set Boss HP above the current value heals the boss but never undoes a phase (phases only move forward).
- M8: one boss at a time (prototype). Multiplayer boss fights, late join during a boss fight (the joining client receives the boss through the normal enemy sync and the HUD through attributes) and boss performance are not tested.
- M8: no boss sounds or music yet (M9). Boss model and effects are placeholder low-poly parts.
- Tools cannot be run inside Claude's cloud container; Claude relies on CI for automated checks.

## M8 acceptance criteria

1. The Gatekeeper spawns correctly (after wave 10, Start Boss Encounter, or Spawn Gatekeeper).
2. The boss has 2,000 health (level 10).
3. Boss visuals are distinct and readable (large horned obsidian silhouette, crimson cracks, glowing eyes, massive axe).
4. The boss health bar works (name, title, percentage, phase, 70% / 30% markers, smooth animation).
5. The boss moves (7 studs/s) and selects appropriate attacks (phase, distance, cooldowns, no excessive repetition).
6. Infernal Slam is correctly telegraphed (raised axe, red circle filling over 1.2 s, committed location).
7. Infernal Slam damage (25–35) matches its 12-stud area; players outside take nothing.
8. Crescent Cleave validates its 10-stud, 120° cone; players behind the boss are not hit.
9. Infernal Nova launches 16 non-homing projectiles evenly around the boss.
10. Nova projectiles can be avoided.
11. Phase II activates at 70% health.
12. Phase III activates at 30% health.
13. Summons (6 Lesser Demons + 2 Infernal Imps) spawn exactly once per phase transition, through visible portals, away from the player.
14. Phase III modifiers work (faster attacks, 20% faster movement).
15. Large hits crossing multiple phase thresholds work (both phases, both summons, once each).
16. Holy Bolt and Flame of Judgment damage the boss normally.
17. Existing skill modifiers work (Intelligence, FoJ test presets).
18. Flame of Judgment keeps uniform random targeting (no boss priority).
19. Boss death awards XP only when eligible (encounter boss 4,980 XP at player level ≤ 20; dev boss and summons 0).
20. Boss death and victory are processed once.
21. Wave 10 transitions into the boss encounter.
22. Player death resets the encounter correctly.
23. Pending attacks, summons and projectiles are cleaned up.
24. All Studio-only boss testing commands work.
25. No duplicate boss models or HUD elements.
26. Previously approved gameplay remains functional.
27. No red script errors.
28. All automated checks pass.
29. (Outstanding from M7) Dodge direction: WASD screen-relative directions and the facing fallback.

## M7 acceptance criteria

> Owner result: 32 of 33 manual categories passed (functionally approved). Criterion 2 (dodge direction) was **not fully tested** – it is repeated as M8 criterion 29.

1. Space performs a dodge.
2. The dodge direction follows WASD (screen-relative) or, with no movement input, the character's facing – never the mouse.
3. Diagonal dodges are not longer than straight dodges.
4. A dodge travels about 15 studs in open space.
5. The cooldown is 2 seconds.
6. Holding Space does not repeat the dodge.
7. Dodging works at zero mana.
8. Dead players cannot dodge.
9. Dodging cannot pass arena walls or leave the arena.
10. Dodging gives no invulnerability.
11. Dodge visuals (white-gold trail, afterimage, golden particles, no screen shake) and the HUD Space indicator work.
12. Movement validation does not interfere with legitimate walking, dodging, respawning or dev repositioning.
13. Infernal Imps spawn (waves 3+ and dev commands).
14. Imps keep a ranged distance (approach, hold around 25 studs, retreat when the player is too close).
15. Ranged attacks are clearly telegraphed (0.6 s casting pose, gathering fire orb, aim line).
16. Projectiles visibly travel (35 studs/s).
17. Projectiles can be avoided by walking or dodging.
18. Projectile damage is correct (8–12 Fire at level 1, scaled by monster level).
19. Imp projectiles cannot damage demons or imps.
20. Both enemy types take Holy Bolt, Flame of Judgment and splash damage.
21. Flame of Judgment selects both types uniformly (no type priority).
22. Mixed waves progress normally (both types count towards completion).
23. Both types award XP (once per kill).
24. Training dummies and Studio stress-test enemies give no XP (includes the unverified M6 check).
25. Death, respawn and encounter resets clean up enemy attacks and projectiles.
26. The new dev commands (Spawn 10 Imps, Spawn 25 Imps, Spawn Mixed, Test Wave 3, Reset Dodge Cooldown) work.
27. All previous gameplay (M1–M6) still works.
28. No red script errors.
29. Automated checks (format, lint, tests, build) pass.

## M6 acceptance criteria

> Owner result: 22 of 23 manual categories passed (functionally approved). Criterion 9 is only **partly verified**: wave demons award XP; dummies and dev-spawned enemies giving no XP has **not** been tested yet (re-checked in the M7 test run).

1. M5 is marked approved in DEVELOPMENT.md and ROADMAP.md; the untested M4 items (dummies, multiplayer, performance) are still listed as unverified.
2. A new character starts at level 1 with 0 XP, 0 attribute points, 0 skill points, 100 life, 100 mana, 1 life/s and 5 mana/s regeneration.
3. Killing a normal wave demon awards XP (wave 1 demon = 25 XP at level 1) exactly once per kill; the XP bar fills smoothly and the level line shows the percentage.
4. Hovering the XP bar shows current / required XP (100 at level 1, 313 at level 2).
5. XP carries over; one large reward can grant several levels at once with ONE aggregated "LEVEL UP" notification.
6. Each level grants exactly 3 attribute points and 1 skill point; level 255 totals 762 and 254.
7. Level 255 is the cap: the HUD shows "MAX LEVEL", no further XP is gained, and no level is ever lost.
8. Monsters more than 10 levels below the player give less XP (−5 percentage points per extra level, minimum 1% and at least 1 XP); higher-level monsters give no extra bonus.
9. Training dummies and dev-spawned demons (Spawn 25/50/100) give no XP; wave demons always do.
10. Dying keeps all XP and levels.
11. Monster level = wave number; health ×1.10 and damage ×1.06 per level; the encounter panel shows the monster level; Test Wave 10/50/150 change it; the enemy count rule is unchanged.
12. Level-up raises maximum life (+2) and mana (+1), refills health and mana, and shows the white-gold beam and golden ring (also visible on other players).
13. C toggles the character panel (dark charcoal, antique gold borders), which shows class, level, XP, unspent attribute/skill points, the four attributes, the calculated stats and current skill damage – no invented statistics.
14. +1 / +10 buttons allocate points (+10 shows the remaining number when fewer than 10 remain); buttons disappear at 0 points.
15. Clicking the panel never casts Holy Bolt or Flame of Judgment; gameplay keeps running while the panel is open.
16. Vitality: +3 maximum life and +0.02 life/s per point; Intelligence: +1 maximum mana and +0.5% increased spell damage per point – the panel and orbs update immediately.
17. Allocating never refills health or mana (current values keep their absolute amount).
18. Intelligence raises Holy Bolt and Flame of Judgment damage (tooltip, panel and real damage numbers agree); FoJ splash stays 30% of the boosted strike (not boosted twice).
19. Strength and Dexterity do not change Holy Bolt or Flame of Judgment damage or cast speed.
20. The server rejects invalid allocation requests (unknown attribute, 0 / negative / fractional / NaN / infinite / too large amounts, more than available points) without changing anything; earned = allocated + unspent always holds.
21. Studio dev commands (Grant 100 / 1,000 XP, Gain 1 Level, Set Level 60/150/254/255, Reset Attributes, Reset Character Progression, Test Wave 10/50/150) work and keep point totals consistent; the "points available" HUD badge appears/disappears correctly; nothing duplicates after respawn.
22. All M1–M5 behaviour still works, no red script errors, CI passes.

## M5 acceptance criteria

1. Arena visibility is improved (brighter, still crimson/infernal).
2. RMB activates Flame of Judgment.
3. By default one random nearby enemy (within 60 studs) is struck.
4. All eligible enemies have equal selection probability (unit-tested statistically).
5. It does not prioritize the nearest enemy.
6. It does not use the cursor position.
7. A golden marker appears under the target, then a white-gold beam visibly descends from the sky.
8. The primary target takes the full rolled damage (45–65, crits 68–98).
9. Enemies around it take 30% of that beam's damage (smaller numbers).
10. The primary target does not also take its own splash.
11. Enemies outside the splash radius (shockwave ring) take nothing.
12. "FoJ: +2 / +5 Targets" produce 3 / 6 beams on distinct enemies (fewer if fewer enemies are in range).
13. "FoJ: 100% / 300% inc. AoE" enlarge the shockwave/splash area (radius 11.3 / 16 studs); the tooltip shows the new radius.
14. Pressing RMB with no enemy in range shows "No enemies in range" and costs no mana and no cooldown.
15. Each cast costs 20 mana and starts a 2 s cooldown (sweep on the RMB slot); below 20 mana the slot is tinted and refuses with "Not enough mana".
16. Holy Bolt remains mana-free (works at 0 mana).
17. Holding LMB and RMB together casts both.
18. HUD feedback (cooldown, tint, flash, message, tooltip) is independent per slot.
19. Dying (or Restart Encounter / wave reset) during the 0.25 s delay removes pending markers and deals no damage later.
20. All M1–M4 behaviour still works (camera, movement, HUD, Holy Bolt, enemies, waves, dev panel).
21. No red script errors.
22. CI passes.

## M4 acceptance criteria

1. Holy Bolt casts at 0 mana, never changes mana, never shows the "no mana" state, and still respects its cast interval, alive state and validation.
2. Play starts in the Infernal Arena (dark stone floor, summoning circle, low walls, lava moat, crystals, four portals, crimson lighting); the template Baseplate is gone; camera and aiming work as before.
3. The player spawns and respawns on the summoning circle.
4. After ~5 s wave 1 starts with 5 Lesser Demons from the portals, at least 30 studs away; later waves have 10, 15 … (wave 10 = 50).
5. Wave UI shows the wave number, demons remaining and the countdown between waves; a "WAVE N" banner appears at wave start.
6. Demons rise from the ground (harmless, cannot be hit), then chase the nearest living player.
7. Demons separate instead of stacking into one point.
8. Demons stop when attacking; a red ground telegraph appears ~0.5 s before the strike (windup pose: raised arms).
9. Standing in the telegraph at impact deals 5–8 damage; leaving it before impact avoids all damage.
10. Demons ignore dead players and resume chasing after respawn.
11. Holy Bolt hits demons; damage numbers and crits appear; demons flash when hit; a health bar appears once damaged.
12. A demon dies after 2–3 bolts with a death animation and burst, exactly once; it immediately stops attacking and can no longer be hit.
13. When the last demon of a wave dies the next wave counts down and starts.
14. When the player dies, wave enemies are removed and the encounter restarts from wave 1 after respawn.
15. Dev panel (Studio only): Spawn 25 / 50 / 100 Demons, Clear Enemies, Restart Encounter, Pause/Resume Waves, Spawn/Reset Dummies all work; dev spawns do not count towards the wave.
16. Training dummies no longer appear automatically, but can be spawned from the dev panel and still work.
17. Late join (2-player Studio test): the second player sees every existing demon in the right place; no ghosts or duplicates for either player.
18. With 100 demons, enemies move smoothly and the game stays playable; the dev readout values are recorded below.
19. No red errors in Output during any test; no enemy models remain after Clear Enemies / reset.
20. CI passes (format, lint, unit tests, build).

## Performance measurements

Still not measured (M4 benchmarks were not part of the owner's test run). M4 numbers must be read from the Studio dev panel readout (FPS, server sim ms/tick, snapshot KB/s) by the owner. Nothing has been measured yet; full measurements are M10.

| Date | Enemies | Client FPS | Server sim (ms/tick) | Snapshot traffic (KB/s) | Machine / notes |
|---|---|---|---|---|---|
| – | 25 | – | – | – | pending |
| – | 50 | – | – | – | pending |
| – | 100 | – | – | – | pending |
