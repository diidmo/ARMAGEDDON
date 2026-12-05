# ARMAGEDDON – Development Log

## Current status

- **Phase:** 1 – Core Prototype
- **Milestone:** M3 (Holy Bolt and combat foundation) implemented, CI green, **awaiting Studio verification by the project owner**. M4 not started (requires approval).
- **M0, M1, M2:** approved by the owner (M2: all 16 Studio tests passed, including the M1 chat re-test).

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
- **HUD:** LMB slot shows the cooldown sweep, a blue tint when Holy Bolt cannot be used (mana < 3 or dead) and a red flash when a cast is refused.
- **Dev panel:** new "Reset Dummies" button.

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
| 2026-12-05 | M3 Holy Bolt in Studio | Owner | **Pending** |

## Known issues

- Studio shows `ContentId: rbxassetid://203785492 failed due to: Asset type does not match requested type` (x2). No project code loads assets, so this comes from Studio or a plugin, not ARMAGEDDON. Harmless; ignored unless it starts affecting the game.
- M1: default Roblox keyboard controls are disabled, so mobile/gamepad movement does not work yet (PC-only for Phase 1; InputController abstraction comes with skills in M3).
- M1: WalkSpeed is applied on the client. Server-side movement validation is planned (M7 dash / M10).
- M1: the aim plane is the floor height under the character; on multi-level terrain the aim point uses the character's current floor (fine for the flat Phase 1 arena).
- M1: character still faces its movement direction; facing the aim point while casting is part of M3.
- M2: if a movement key is still held when chat closes, it must be pressed again to move (intentional: prevents stuck movement).
- M2: XP bar stays empty until the XP curve exists (M6). Level shows the profile value (1).
- M2: no death penalty applied yet (Phase 1 arena = 0%; XP is M6). Respawn uses the place's default spawn until the arena exists.
- M2: skill icons are emoji placeholders; final icons in M9.
- M3: the server spawns projectiles from its own (slightly older) view of the character, so with network latency the authoritative bolt can start up to ~1–2 studs behind the predicted visual. Invisible in Studio solo testing; acceptable for now.
- M3: target collision is a vertical cylinder test on the horizontal plane (flat arena); good enough until varied terrain exists.
- M3: projectiles are released at the start of the cast (cast time = time between casts); no cast wind-up animation yet.
- M3: damage numbers are sent one event per hit; batching is planned for M9/M10 hordes.
- M3: the "refused" flash on server rejection always targets the LMB slot (only one skill exists).
- M3: walking into a training dummy is blocked (it is solid); bolts pass through player characters.
- Tools cannot be run inside Claude's cloud container; Claude relies on CI for automated checks.

## Performance measurements

None yet (M10).
