# ARMAGEDDON – Development Log

## Current status

- **Phase:** 1 – Core Prototype
- **Milestone:** M5 (revised Flame of Judgment + skill resolution layer + arena lighting fix) implemented, CI green, **awaiting Studio verification by the project owner**. M6 not started (requires approval).
- **M0–M3:** approved. **M4:** functionally approved (17 Studio tests passed). Not yet verified in Studio: training dummies, multiplayer / late join, quantitative performance benchmarks. The arena was too dark → small lighting fix in M5; further polish is in the ROADMAP visual-polish backlog.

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
| 2026-12-05 | M5 Flame of Judgment in Studio | Owner | **Pending** |

## Known issues

- Studio shows `ContentId: rbxassetid://203785492 failed due to: Asset type does not match requested type` (x2). No project code loads assets, so this comes from Studio or a plugin, not ARMAGEDDON. Harmless; ignored unless it starts affecting the game.
- M1: default Roblox keyboard controls are disabled, so mobile/gamepad movement does not work yet (PC-only for Phase 1; InputController abstraction comes with skills in M3).
- M1: WalkSpeed is applied on the client. Server-side movement validation is planned (M7 dash / M10).
- M1: the aim plane is the floor height under the character; on multi-level terrain the aim point uses the character's current floor (fine for the flat Phase 1 arena).
- M1: character still faces its movement direction; facing the aim point while casting is part of M3.
- M2: if a movement key is still held when chat closes, it must be pressed again to move (intentional: prevents stuck movement).
- M2: XP bar stays empty until the XP curve exists (M6). Level shows the profile value (1).
- M2: no death penalty applied yet (Phase 1 arena = 0%; XP is M6). Since M4 players respawn on the arena's summoning circle.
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
- Tools cannot be run inside Claude's cloud container; Claude relies on CI for automated checks.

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
