# ARMAGEDDON – Technical Design

Status: Phase 1 architecture **approved** 2026-12-05. Sections marked *(planned)* describe milestones not yet implemented.

## 1. Toolchain and workflow

| Tool | Version | Purpose |
|---|---|---|
| Rojo | 7.7.1 | Syncs `src/` into Roblox Studio (`default.project.json`) |
| Lune | 0.10.4 | Runs pure-Luau unit tests outside Studio (`tests/`) |
| StyLua | 2.0.2 | Formatting (`stylua.toml`) |
| Selene | 0.28.0 | Linting (`selene.toml`, Roblox std) |
| Rokit | any | Optional: installs the pinned tools from `rokit.toml` |

- Source of truth is the **Git repository**. Studio is only a sync target. Never edit synced scripts inside Studio; edit the files.
- The arena and other world geometry are created **from code** in later milestones, so the repo stays the source of truth (no binary place file in Git).
- CI (`.github/workflows/ci.yml`) runs format check, lint, unit tests and `rojo build` on every push and pull request.

## 2. Project layout

```
default.project.json        Rojo tree
src/shared/   -> ReplicatedStorage.Shared          (shared config, pure logic)
src/server/   -> ServerScriptService.Server        (Script; init.server.luau bootstraps services)
src/client/   -> StarterPlayer.StarterPlayerScripts.Client (LocalScript; init.client.luau bootstraps controllers)
tests/        -> Lune unit tests (not synced to Roblox)
docs/         -> design documents
```

Folders in `src/` with an `init.*.luau` become the script itself; other files become ModuleScripts.

## 3. Runtime architecture

### Services (server) and controllers (client)

- A service/controller is a ModuleScript table with optional `Init()` and `Start()` functions.
- The bootstrap requires modules in an **explicit order list**, calls every `Init()` first, then every `Start()`. `Init` must not yield or depend on other services being started; `Start` may.
- Only create a service when a milestone needs it. No empty placeholder services.

| Service / controller | Milestone | Responsibility |
|---|---|---|
| PlayerDataService | M0 ✅ | In-memory player profiles, versioned schema |
| CameraController, MovementController, AimController | M1 ✅ | Fixed isometric camera + zoom; screen-relative movement (replaces default controls); mouse ground aim (`GetAimPoint()`) |
| CharacterService, HUDController | M2 ✅ | Server-owned HP/mana/regen, death, respawn (Player attributes); HUD |
| DevService, DevPanelController | M2 ✅ | Studio-only test commands (remote only exists in Studio) |
| CombatService, ProjectileService, TargetRegistry | M3 ✅ | Cast validation, central projectile simulation, damageable-target interface, damage rolls |
| InputController, SkillController, EffectsController | M3 ✅ | Raw input ownership, casting/facing/HUD slot state, cosmetic combat effects |
| TrainingDummyService | M3 ✅ | Studio-only damageable test targets |
| EnemyService, EnemyRenderer | M4 *(planned)* | Central enemy simulation; client rendering |
| ExperienceService | M6 *(planned)* | XP, level-ups, point grants |
| EffectsController | M9 *(planned)* | VFX/audio, damage numbers |

### Camera, movement and aim (M1)
- Render-step order each frame: movement input (`Input + 1`) → Roblox default camera (`Camera`) → CameraController (`Camera + 1`, overrides) → AimController (`Camera + 2`, uses this frame's camera).
- Camera is `Scriptable`, re-applied every frame, so respawns and camera resets cannot restore default behaviour.
- Movement direction is derived from the configured camera yaw (not the live camera), normalized, and passed to `Humanoid:Move`.
- Aim = cursor ray (`GetMouseLocation` + `ViewportPointToRay`) intersected with the horizontal plane at the character's feet.

### Character resources (M2)
- `ResourcePool` (pure) holds health, mana and alive state; `CharacterService` owns one per player.
- Replication: server writes Player attributes listed in `Shared/PlayerAttributes` (only when values change); clients only read them.
- One `Heartbeat` connection regenerates all living players every `RegenTickInterval`; respawn creates no new loops.
- Death sources: pool reaching 0 (`ApplyDamage`/`Kill`) or `Humanoid.Died` (Reset Character, void). Roblox respawns after `Players.RespawnTime`; `CharacterAdded` revives the pool at full resources.
- Roblox's default Health script is replaced with an empty one, so the Humanoid never regenerates on its own.
- Dev tools: `DevService` creates `ReplicatedStorage.DevRemotes.DevCommand` only in Studio; whitelisted ids, rate-limited, affect only the sender.

### Combat foundation (M3)

**Cast pipeline** (`CombatService.onCastRequest`), in order – the first failure stops the cast:
1. Rate limit (token bucket per player) – excess requests dropped silently.
2. Cast sequence: whole, increasing, < 2^31 – replays/malformed dropped silently.
3. Skill id exists (`Config/Skills`) → else `InvalidSkill`.
4. Ownership: skill listed in the character's class (`Config/Classes`) → else `NotOwned`.
5. Aim is a `Vector3` with finite components → else `InvalidAim`.
6. Alive with a HumanoidRootPart → else `Dead`.
7. Aim within MaxAimDistance / MaxAimHeightDifference → else `OutOfRange`. Server computes origin and direction.
8. Cast interval (`CastMath.tryConsumeCooldown`, jitter tolerance) → else `Cooldown`.
9. Mana via `CharacterService.SpendMana` (last, so nothing else can cost mana) → else `NoMana`.
10. Execute the skill (projectile). If a projectile cap blocks it, mana is refunded → `Limit`.
Rejections are sent to the caster (`CastRejected`) so predicted visuals disappear.

**Projectiles** (`ProjectileService`): plain data, one Heartbeat loop. Each step tests the whole segment travelled against world geometry (`workspace:Raycast`, characters and `CombatTargets` excluded, `RespectCanCollide`) and against every registered target (`CastMath.segmentCircleT` + vertical extent). Earliest hit wins; each target is hit at most once; pierce is supported by the data model. Ends: Hit, Blocked, Expired (max distance or lifetime cap).

**Targets** (`Combat/TargetRegistry`): `{ id, faction, radius, height, getPosition, isAlive, applyDamage }`. Ids are never reused. Dummies use it now; M4 server-simulated enemies will register the same way (a spatial grid can be added behind the registry for hordes).

**Damage** (`DamageMath`): integer base roll, increased/more modifier hook (unused yet), crit roll. Damage numbers come from `DamageDealt`.

**Client prediction and reconciliation** (`SkillController` + `EffectsController`): the client gates locally (alive, cooldown, mana) and shows a visual immediately keyed by castSeq. `ProjectileSpawned` with that castSeq links it to the server id (no duplicate), `CastRejected` removes it, an unconfirmed visual times out. Visuals collide locally for instant impacts; a server `ProjectileEnded` that comes earlier stops the visual at the server position. Finished visuals keep a short tombstone mapping so late server events never create duplicates.

**Input** (`InputController`): the single owner of raw keyboard/mouse state. Presses only count when not captured by UI/text boxes; chat or text-box focus and window focus loss clear all state; real device state is double-checked. MovementController and SkillController read from it.

### Data-driven configuration
All balancing values live in `src/shared/Config/` modules (created as milestones need them) and are documented in BALANCE.md: XP, enemy stats, skill damage/cooldowns/mana costs, attribute conversions, modifier tiers, drop rates, rarity weights, encounter and Abyss scaling, death penalties. No balancing numbers hardcoded in gameplay scripts.

### Player data
- `Shared/Data/SaveSchema` defines the versioned profile (`schemaVersion`, characters, per-mode stash) and `migrate()`.
- Phase 1: profiles are created fresh on join and kept in memory only. **No DataStore.**
- Future persistence (Phase 8, likely ProfileStore): session locking, retries, autosave, `BindToClose`, transaction validation. `migrate()` refuses data from a newer schema version so it is never overwritten.

## 4. Networking *(planned, approved design)*

- All remotes defined in one shared `Net` module; server creates them, client waits for them.
- **Client sends intent, never results.** E.g. `Cast(skillId, aimPoint, castSeq)`, `Dodge(direction)`.
- Server validates: types, finite numbers (reject NaN/inf), ranges, alive state, cooldowns, mana, per-remote rate limits.
- **Enemies:** reliable `EnemySpawned` / `EnemyDespawned` events (id, type, state); **unreliable** position snapshots (`UnreliableRemoteEvent`, packed with `buffer`) at ~15 Hz. Snapshots are replaceable: dropped packets are harmless, the next one corrects state.
  - Recovery: a snapshot entry for an unknown id is ignored (client may request a resync); a despawn for an unknown id is ignored; ids are never reused within a server session → no ghosts or duplicates.
  - Late joiners receive a full reliable state sync of all live enemies before snapshots are applied.
- **Projectiles:** simulated on the server as points with swept (segment) collision per step, so fast projectiles cannot tunnel through enemies. Caster's client predicts the visual immediately.
- **Player movement:** Roblox replicates character movement from the client (network ownership). The server sanity-checks position deltas against max speed (+ dash allowance) and corrects violations. Dash: client plays it instantly; server validates cooldown and distance and clamps against walls.

## 5. Security (approved principles)

The server is authoritative. Never trust client-provided damage, XP, currency, item stats, item generation, loot ownership, cooldown completion, attribute/skill allocation, trade results or encounter completion. Validate ability usage, cooldowns, resources, range, targets, item ownership, inventory transactions, progression, remote frequency and encounter state. Inventory/trade transactions must be designed against duplication.

## 6. Performance

- One central update loop for enemies (fixed tick ~20 Hz), no per-enemy loops, no server Humanoids on enemies.
- Spatial grid for hit queries; batched damage numbers; client-only cosmetic effects; object pooling; distance culling; limited particles; cleanup of connections.
- Test at 25, 50, 100 enemies; optional developer-only stress at 200 and 300.
- **Engineering targets (not guaranteed limits):** enemy simulation < 2 ms per server frame and < 30 KB/s enemy network traffic per client at 100 enemies; 60 FPS on a mid-range PC.
- Avoid premature optimization: measure first.

## 7. Coding conventions

- Luau, `--!strict` in every file where practical.
- PascalCase modules/services, camelCase locals and functions, UPPER_SNAKE constants.
- Use current APIs: `task.*` (not `wait`/`spawn`/`delay`), `GetAttribute`, `UnreliableRemoteEvent`, `buffer`.
- Pure logic (formulas, validation, schema) goes in dependency-free modules so it can be unit-tested with Lune.
