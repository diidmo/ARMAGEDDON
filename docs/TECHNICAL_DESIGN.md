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
| EnemyService, EnemyBrain, EnemyController | M4 ✅ | Central data-only enemy simulation and behaviour; client rendering (pooled models, interpolation) |
| ArenaService, WaveService, EncounterController | M4 ✅ | Infernal Arena built from code; wave encounter; wave UI |
| BeamService, SkillModifiers, DamageFeedback, SkillResolver, BeamController | M5 | Pending beam strikes; server modifier source; batched damage numbers; base → resolved skill parameters; beam visuals |
| ExperienceService | M6 *(planned)* | XP, level-ups, point grants |
| ProgressionService, CharacterPanelController, LevelUpController | M6 ✅ | XP, level-ups, attributes; character sheet; level-up feedback |
| DodgeController, MovementService | M7 ✅ | Dash prediction/validation; movement budget |
| BossService, BossBrain, BossController | M8 ✅ | Boss framework, The Gatekeeper, telegraphs, boss HUD |
| SettingsController, AudioController, VfxController, EnvironmentController | M9 | Volumes/quality panel; audio architecture; pooled particles and lights; arena animation |
| AudioMixerController | M9.1 | Studio-only Audio Mixer (dev panel); never built outside Studio |
| PerfService, BenchmarkService, PerfController | M10 | Studio-only profiler sampling, benchmarks + lifecycle test, performance panel / report |
| CharacterSoundController (+ empty `RbxCharacterSounds` override in StarterPlayerScripts) | after P2.1 | Disables Roblox's default character sounds (footsteps, jump, land, death …) for all characters; safety net that removes any that still appear |
| ItemService | P2.1 | Builds and validates the item database at startup; server-side item generation API (`Generate`, `GetDb`) – no remote |
| ItemDevService, ItemInspectorController | P2.1 | Studio-only Item Inspector (RemoteFunction `ItemInspect`, per-player preview items, batch statistics) |
| UIKit (client module), DevPanelController (rewritten), SettingsController (rewritten) | P2.1 | Shared UI design system; 8-tab developer dashboard; 5-category settings window |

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

**Targets** (`Combat/TargetRegistry`): `{ id, faction, radius, height, getPosition, isAlive, applyDamage }`. Ids are never reused. Dummies use it now; M4 server-simulated enemies will register the same way – done in M4, see below.

**Damage** (`DamageMath`): integer base roll, increased/more modifier hook (unused yet), crit roll. Damage numbers come from `DamageDealt`.

**Client prediction and reconciliation** (`SkillController` + `EffectsController`): the client gates locally (alive, cooldown, mana) and shows a visual immediately keyed by castSeq. `ProjectileSpawned` with that castSeq links it to the server id (no duplicate), `CastRejected` removes it, an unconfirmed visual times out. Visuals collide locally for instant impacts; a server `ProjectileEnded` that comes earlier stops the visual at the server position. Finished visuals keep a short tombstone mapping so late server events never create duplicates.

**Input** (`InputController`): the single owner of raw keyboard/mouse state. Presses only count when not captured by UI/text boxes; chat or text-box focus and window focus loss clear all state; real device state is double-checked. MovementController and SkillController read from it.

### Enemy system (M4)

Server order: PlayerDataService → CharacterService → **ArenaService** → ProjectileService → CombatService → **EnemyService** → **WaveService** → TrainingDummyService → DevService. Client: … EffectsController → **EnemyController** → **EncounterController** → SkillController → DevPanelController.

**Simulation** (`EnemyService` + pure `Combat/EnemyBrain`): enemies are plain records, no Instances on the server. One Heartbeat handler runs a fixed 20 Hz accumulator (max 3 ticks per frame) and steps every enemy through the brain. The brain gets a context with callbacks (nearest living target, neighbours from a spatial grid, arena clamp, attack started/impact) so it is unit-tested without Roblox. Movement is straight-line chasing plus separation (open arena, no pathfinding). The attack area is locked at windup start; damage is applied once at impact to players whose body overlaps it (re-sampled at impact), via `CharacterService.ApplyDamage`.

**Targets:** each enemy registers in `TargetRegistry` with id = enemy id (`allocateId`, never reused). `TargetRegistry` keeps a `SpatialGrid` (8-stud cells); EnemyService calls `updatePosition` each tick and `ProjectileService` queries `forEachNear` around the segment travelled instead of scanning all targets. Spawning enemies are not targetable. On the killing hit the enemy is removed from the registry, the grid and the list **immediately** (one guarded `remove`, so no double death).

**Networking:**
- `EnemyEvents` (reliable `RemoteEvent`): every message produced in a frame goes out in **one** `FireAllClients(batch)`. Messages are arrays: `S` spawn/upsert (id, type, x, z, yaw, health, maxHealth, state, stateElapsed), `D` despawn (id, reason Killed/Cleared/Reset), `H` health, `A` attack telegraph (id, centre, radius, windup), `Y` full sync (list of `S` records, sent only to the requester).
- `EnemySnapshot` (`UnreliableRemoteEvent`, `buffer`): 15 Hz; entries only for enemies that moved/turned/changed state, plus a keyframe of every enemy each second, so lost packets heal. 10 bytes per entry, ≤ 80 entries (806 bytes) per packet, chunked. Packets carry a u32 sequence; clients ignore entries older than the newest they have for that enemy.
- `EnemySyncRequest` (client → server, 1 per 2 s per player): sent on client start (late join) and when snapshots keep naming an unknown id for > 0.5 s. Snapshot ids of enemies removed in the last 3 s are ignored (no ghosts); a `D` for an unknown id is ignored; an `S` for a known id updates it (no duplicates); `Y` removes everything not in the list.

**Rendering** (`EnemyController`): enemies are drawn 0.11 s in the past, interpolating between timestamped samples. Original low-poly placeholder models (19 anchored, non-collidable, non-queryable Parts) are pooled and moved with a single `workspace:BulkMoveTo` per frame; poses (spawn rise, chase bob, windup with raised arms, strike, recovery, death collapse) are computed from state and time. Pooled ground telegraph discs, hit flash (colour swap on `DamageDealt`), health bar `BillboardGui` only while damaged. `EnemyController.ProbeSegment` lets `EffectsController` stop projectile visuals at the enemy the player sees (cosmetic; the server result stays authoritative).

**Arena** (`ArenaService`): built in `Init` from `Config/Arena` (removes the template Baseplate and SpawnLocations): floor tiles, summoning circle with a transparent `SpawnLocation` (Duration 0), 6-stud walls, corner pillars, lava moat, crystals, four portals, Lighting (Atmosphere, Bloom, ColorCorrection). Decoration is `CanCollide = false`, `CanQuery = false`. `PickSpawnPosition()` picks a portal point ≥ 30 studs from living players.

**Waves** (`WaveService`): Waiting → Countdown → Active (+ Paused for dev); replicated with attributes on `ReplicatedStorage.EncounterState` (State, Wave, Remaining, Total, CountdownEnd in server time). Wave enemies are tagged `Wave`, dev spawns `Dev`, so dev commands never break wave counting. In Studio, EnemyService also publishes `DevEnemies`, `DevSimMs`, `DevSnapshotKBps`, `DevPacketsPerSec` for the dev panel readout.

### Skill resolution and Flame of Judgment (M5)

**Base vs resolved.** `Config/Skills` holds base definitions only. `Util/SkillResolver.resolve(skill, modifiers, maxTargets)` returns the runtime parameters (damage range and increased/more, crit, mana cost, cooldown, cast interval, reuse interval, beam target count, range, splash fraction and radius, impact delay). The server resolves with `Combat/SkillModifiers.Get(player, skillId)` – the single place future skill levels, passives, equipment, uniques and Divine Runes will feed into. M5's only source is the Studio-only test presets (DevService). Modifiers are published to the client as a JSON Player attribute purely for tooltips and local gating; the client never sends modifiers, targets, counts, radii or damage.

**Cast pipeline** (`CombatService`, generic for both skills): rate limit → cast sequence → skill → ownership → aim (projectile skills only) → alive → resolve → aim range (projectile) → reuse interval `max(castInterval, cooldown)` (committed only on success) → mana available → beam: candidates → `NoTargets` if none → spend mana → `BeamService.Cast`; projectile: spend → spawn (refund on limit). Zero-cost skills never touch mana.

**Target selection:** `TargetRegistry.forEachNear(caster, range)` + exact centre-distance check, enemies only, `isAlive()` (spawning enemies excluded). `Util/TargetSelection.pickRandomDistinct` is a partial Fisher–Yates over a copy: uniform, without replacement, no sorting or priority; fewer candidates than targets → strike only those. All enemies in the arena belong to its single encounter (training dummies count as targets in Studio).

**Strikes** (`BeamService`, one Heartbeat loop): each beam tracks its target's position until impact (`impactDelay + index × BeamStagger`); if the target died, it strikes the last position (no reroll). At impact: one damage roll; primary takes 100% if alive; splash candidates are collected from the grid first (damage can unregister targets), then damaged: enemies, alive, centre within the resolved radius, not this beam's primary, once per beam, capped. With `SplashOverlapBetweenBeams = false`, an enemy takes damage from at most one beam per cast. Splash is never re-triggered (no recursion). Pending casts are cancelled when the caster dies or leaves and by `CancelAll()` from `WaveService` resets/restarts.

**Networking:** `BeamCast(casterUserId, castId, castSeq, skillId, splashRadius, beams{targetId, position, impactIn})`, `BeamImpact(castId, index, position, splashRadius)`, `BeamCancel(castId)`; `DamageDealt` is now a per-frame batch `{targetId, position, amount, isCrit, damageType, isSplash}` (via `Combat/DamageFeedback`).

**Client:** `SkillController` loops the hotbar (LMB and RMB independent), resolves skills locally, prechecks mana and "any rendered enemy/dummy in range", sets an optimistic reuse timer and undoes it on rejection (`NoTargets`, `NoMana`, …) with a skill-specific HUD message. No prediction for beams. `BeamController` renders markers (tracking `EnemyController.GetRenderedPosition`), the descending column, a shockwave that grows to exactly the splash radius, sparks and a light flash; all client-only and destroyed afterwards.

### Progression and character statistics (M6)

**Single derived-stat calculation.** `Util/CharacterStats.compute(config, character, extraAttributes?)` turns level + allocated attributes (+ future equipment attributes, kept separate) into maximum life/mana, regeneration and the "increased" stats. `CharacterService` is its only server caller: it stores the result per player, uses it for resources and regeneration and publishes it as Player attributes (`PlayerAttributes.Stats`). Clients only display published values.

**Stats into combat exactly once.** `CharacterStats.skillModifiers(stats, skill)` converts stats to SkillResolver modifiers by skill tag (Spell → increased spell damage; Attack → attack speed, plus physical attack damage if the skill deals Physical damage). `CombatService.resolveFor` combines them with `SkillModifiers` via `SkillResolver.combine` (additive keys summed, more-multipliers concatenated) – the one place they meet. Beam splash is computed from the resolved strike's rolled damage, so it is never scaled twice. The client's `SkillController` performs the same combination from published attributes for tooltips and the character panel.

**Experience** (`ProgressionService`): `EnemyService.OnRemoved(id, tag, reason, info)` fires exactly once per enemy (removal is guarded), with `info = {level, xpEligible, killer, typeId}`. The killer is the `sourcePlayer` of the damage that brought health to 0 (temporary killing-blow rule). `Progression.isRewardableRemoval` → `killExperience` → `addExperience` (multi-level loop, cap, points). Any level gained → `CharacterService.RefreshStats(player, true)` (recalculate + refill) and one `LevelUp(userId, newLevel, levelsGained)` to all clients. Grant/level functions are the hooks for future quest and campaign rewards.

**Allocation:** `AllocateAttribute(attributeId, amount)` → rate limiter → `Progression.allocate` (string id that exists, finite whole 1–1000, ≤ unspent; atomic) → `RefreshStats(player, false)` (maxima change; current health/mana keep their absolute value, clamped) → `AllocateResult(ok, reason)` to the caller. Invariant (unit-tested): `(level − 1) × 3 + bonusAttributePoints = allocated + unspent`; skill points likewise.

**Monster level:** `WaveService` spawns wave enemies with `{level = wave, xpEligible = true}`; `EnemyService.Spawn` applies `Util/EnemyScaling` (health/damage, clamped, finite). Spawn messages carry the scaled max health and the level. `EncounterState` adds `MonsterLevel`, `NextMonsterLevel`, `StartWave` (Studio test waves).

**Client:** `CharacterPanelController` (C or HUD badge; Active frames + GuiButtons so clicks are `gameProcessed` and never cast), `LevelUpController` (banner aggregation, beam + ring for any player, optional sound), HUD XP percentage/tooltip/MAX LEVEL/points badge.

**Save schema v2:** characters gain `bonusAttributePoints`, `bonusSkillPoints` (future quest rewards keep totals verifiable) and `skills` (future skill-tree investments). `MIGRATIONS[1]` upgrades v1 profiles. Still in memory only.

### Dodge, movement validation and ranged enemies (M7)

**Dodge flow.** `DodgeController` (Space via `InputController.OnKeyPressed`, ignored while typing or when the key is `gameProcessed`; one dodge per key press) picks the direction (screen-relative WASD from `MovementController.GetMoveDirection`, else the character's facing), checks the local charge state (`DodgeMath`, server time), computes the travel with `DodgeMath.dashEnd` + `workspace:Spherecast` and moves the root along it at once (prediction). It sends `DodgeRequest(seq, dirX, dirZ)`. `MovementService` validates: rate limit, increasing seq, alive character with a root, `DodgeMath.normalizeDirection` (finite, non-zero), charges/cooldown (with 0.15 s tolerance), then computes the authoritative end itself (arena clamp + Spherecast excluding characters and combat targets) and grants that travel to the movement budget. Reply: `DodgeResult(seq, ok, reason | travel)`; on success `DodgePerformed(userId, start, finish, duration)` goes to everyone for visuals. The client reconciles: rejection → stop and resync the cooldown; server travel more than 2 studs shorter → shorten the dash. The client never executes a dash twice (the result does not move the character). Attributes `DodgeReadyAt` (server time), `DodgeCharges`, `DodgeMaxCharges` drive the HUD.

**Base vs resolved parameters.** `Config/Dodge.Base` is never modified; `DodgeMath.resolve(config, modifiers)` produces the runtime values (clamped by `Limits`). Future dodge modifiers plug in there.

**Movement validation foundation.** The client still owns its character physics (Roblox network ownership). `MovementService` samples every root at 10 Hz and runs `MovementMath.check` (budget with debt, see BALANCE.md), an out-of-bounds test and a wall raycast for large jumps. Violations teleport the root back to the last valid position (Studio warns in Output). Approved movement: dodge grants, respawn/new character and `MovementService.Teleport` (grace period and position reset). **Limitations:** tolerance allows up to 1.5× walk speed, a client can still manipulate its own timing; not an anti-cheat. M10 added the vertical and non-finite checks (see §3 M10).

**Players as combat targets.** `CharacterService` registers each living character in `TargetRegistry` (faction `Players`, radius 1.2, height 5.5, `applyDamage` → `CharacterService.ApplyDamage`), updated every Heartbeat and unregistered on death, respawn and leave.

**Enemy projectiles.** `EnemyBrain` ranged behaviour: hysteresis move modes (approach / hold / retreat), attack when in range and ready, wind-up stands still and tracks the target, at the end of the wind-up `ctx.onRangedAttack(enemy, dirX, dirZ)` fires once towards the target's last position. A killed enemy never reaches that point. `EnemyService` spawns the projectile through `ProjectileService` (faction `Enemies`, `sourceId`, pre-rolled `damage`); `FactionRules.canHit` prevents friendly fire; the projectile keeps flying if its imp dies. Same swept collision as player bolts, walls stop it, damage once, removed on hit or expiry. Per-faction cap (`Combat.MaxEnemyProjectiles`). `WaveService` (reset) and `DevService` (Clear Enemies) call `ProjectileService.ClearFaction("Enemies")`. Clients draw them through the existing projectile visuals (fire style for hostile projectiles); no server Parts. A ranged wind-up sends the reliable enemy message `{"R", id, windup}`; the imp model shows its casting pose, charge orb and aim line.

**Mixed waves.** `WaveMath.composition(Arena.Waves.Composition, wave, total)` splits the unchanged total by type; `WaveMath.spawnOrder` interleaves the types; `WaveService` spawns from that queue (both count towards completion).

### Boss framework and The Gatekeeper (M8)

**Boss = enemy + brain.** A boss has a body entry in `Config/Enemies` (`attackKind = "Boss"`) and its behaviour in `Config/Bosses`. `EnemyService.RegisterBrain(attackKind, step)` lets a service supply a custom brain: the boss record is created with `options.createBrain`, stepped by the same fixed 20 Hz loop and otherwise shares everything with normal enemies – TargetRegistry (so Holy Bolt, Flame of Judgment, splash, crits and stat modifiers work unchanged and FoJ's uniform random selection has no boss priority), snapshots, health messages, removal (once) and the OnRemoved XP path. No per-boss or per-attack loops exist.

**BossBrain (pure, Lune-tested).** States reuse the enemy state codes (Spawning, Chasing, Idle, Windup, Recovery, Dead). Scheduler: attacks of the current phase with a ready cooldown and the target distance inside [minRange, maxRange]; the last attack is excluded after `maxRepeats` while others are valid; weighted random choice; `attackGap` after every recovery; one attack at a time. The location/direction is committed at windup start; `onAttackExecuted` runs once at windup end. Phases: `updatePhase(boss, fraction)` enters each phase once in order (one hit can enter several), queues the phase's summon with a delay (staggered); `kill()` drops pending summons and forced attacks. Phase modifiers apply to attacks started afterwards.

**BossService.** Creates the boss through `EnemyService.Spawn` (tag "Boss", `experienceMultiplier`, `onHealthChanged`), validates every attack on the server with `Util/BossMath` (circle, cone with distance + angle, radial directions), deals slam/cleave damage through `CharacterService.ApplyDamage` and fires nova projectiles through `EnemyService.FireProjectile` (ProjectileService, faction Enemies). Summons (M9): allowance = min(requested, summon cap − alive − pending, enemy capacity); positions from `BossMath.formationPositions` – a ring around the boss's position at the start of the sequence (see below); enemies spawn at the end of the vortex buildup if the same boss is still alive (token check, `BossMath.takeDueSpawns`). On boss removal: brain killed, pending summons cleared (clients get `C`), boss summons and enemy projectiles removed, `OnDefeated` callbacks on a kill. Stats scale relative to the authored level (`EnemyScaling.relativeLevel`), so the arena's wave scaling is never applied twice.

**Encounter.** `WaveService` states gain BossIntro → Boss → Victory. Clearing wave `BossAfterWave` (10) suspends wave spawning, plays the introduction, spawns the boss; a defeat completes the encounter. All players dead → the normal reset (boss despawned). A boss removed without a kill restarts the boss introduction.

**Replication.** EnemyEvents messages `B` (windup: attack, committed point, direction, effective windup/recovery, nova angle), `X` (executed), `P` (phase), `L` (summon vortex positions + buildup/eruption/emergence/fade), `C` (pending vortices cancelled); `ReplicatedStorage.BossState` attributes for the HUD (Active, BossId, Name, Title, Level, Health, MaxHealth, Phase, PhaseCount, Thresholds, XpEligible). Late joiners get the boss body through the normal enemy full sync and the HUD from attributes; a telegraph already in progress is not resent.

**Client.** `EnemyController` renders the Gatekeeper model and attack poses (from `B`/`X`) and forwards boss messages to `BossController`, which draws telegraphs from the same config and BossMath functions as the server, impact/phase/portal effects (all in `workspace.BossEffects`, removed when the boss is gone) and the boss bar. `EncounterController` shows the introduction and victory banners and hides its panel during the fight.

### Summon formation, effects, audio and visual quality (M9)

**Summon formation (server, pure `BossMath`).** `formationPositions(cx, cz, count, radius, startAngle, options)` returns up to `count` ring positions: each ideal point is tested for arena bounds (edge margin), distance to living players, separation from points already placed and an optional `isBlocked(x, z)` world check; an invalid point is relocated to the nearest valid candidate (other ring radii / nearby angles sorted by distance to the ideal point, then a spiral search) – never clamped, so corners cannot stack enemies. Positions are computed once, broadcast once (`L`) and never follow the boss. `summonTimeline(vortex)` gives the shared timeline (spawnAt = buildup, eruptionEnd, emergedAt, finishedAt) used by the server (spawn moment) and the client (eruption moment), so the eruption and the spawn coincide up to network latency. `EnemyService.Spawn` options `emergeTime` (shortened rise) and `faceX/faceZ` (summons face the boss).

**Client controllers (cosmetic only, nothing replicates).**
- `SettingsController` – session-local volumes and quality preset, panel (gear button / O), `OnChanged` listeners. No server involvement.
- `AudioController` – SoundGroups per category, 24 pooled one-shot Sounds with pooled Attachments under `workspace.Terrain` for 3D sounds, per-key limits (`Util/AudioMath.tryPlay`: max concurrent + min interval, throttles AoE hits), ambience loops, music crossfade on `EncounterState.State`. Empty asset ids are skipped silently; loops with empty ids are never created.
- **M9.1 audio:** listener placed at the local character each frame (`SoundService:SetListener(CFrame)`, camera-oriented) – the camera is 70+ studs away; RollOff profiles Skill / Enemy / Boss. Effective volume = Master × Category × base × duck. Pool slots chosen by priority (`AudioMath.chooseSlot`: per-priority slot caps, evicts a strictly lower priority – lowest first, then oldest, freed on stop/Ended). Ducking via `AudioMath` ducker (min across overlapping requests, auto-pruned, cleared on leaving the boss states). Victory scheduled `VictoryAfterBossDeath` after BossDeath via a token-guarded pending list (reset → dropped as `EncounterCleanup`). Every request is recorded in a bounded log with source (`debug.info`), outcome/rejection reason (`AudioMath.Reasons`), volume and interrupted/completed; Studio dev commands toggle a rate-limited live log and print recent events + counters. `AudioMixerController` edits session-local base volumes and previews through `AudioController` (one preview Sound per asset, 2D, outside the pool).
- `VfxController` – particle bursts by kind (`Config/Effects.Particles`) from ≤ 3 pooled emitters per kind (world-space particles, so an emitter can be moved for the next burst), quality-scaled counts, a fixed pool of 18 effect lights capped by the preset, `FadeOut` helper.
- `EnvironmentController` – one 20 Hz loop animating named arena parts (lava, cracks, runes, crystals + their existing lights, portal surfaces/glyphs) plus pooled client parts (lava streams, bubbles, portal swirl arms) and 5 rate-based ambient emitters (embers per moat side, ash over the arena).
- Existing controllers (Effects, Beam, Enemy, Boss, Dodge, LevelUp) use these instead of creating emitters/lights per effect; projectile visuals, damage numbers, beam markers/strikes and vortex parts are pooled.

**Rules.** Quality presets never change telegraph geometry, timings or hit logic; essential bursts stay ≥ 1 particle. Effects are destroyed or returned to pools on completion; vortices/telegraphs clear when `BossState.Active` turns false; the boss-death effect is a bounded set of delayed bursts and tweens and never gates victory (victory is the server's `EncounterState`). No new RemoteEvents in M9; client-only dev commands (`DevCommands` entries with `client = true`) never reach the server.

### Performance, security and multiplayer validation (M10)

**Baseline review (code inspection; no Studio measurements taken by Claude).**

| Area | Finding | Action |
|---|---|---|
| Enemy simulation | One fixed 20 Hz loop, no per-enemy loops/threads, max 3 catch-up ticks per frame; removal swap is safe while iterating backwards. | Kept. Tick time, max, p95/p99 and measured tick rate added (Studio). |
| Spatial queries / separation | Uniform grid (8-stud cells); separation queries neighbours within a small radius → roughly O(n·k), not O(n²), as long as enemies do not pile into one cell. Worst case (all 400 in a few cells) degrades towards O(n²). | Query time measured separately (`queryMs`); confirm with the 400-enemy benchmark before optimizing. |
| TargetRegistry | Grid-backed, unregister on death/clear/leave, ids never reused. | Kept; covered by a lifecycle unit test. |
| Projectile simulation | Central loop, swept collision. **Bug:** a hit callback that removes other projectiles (Holy Bolt kills the boss → boss cleanup clears enemy projectiles) corrupted the swap-remove loop (skipped/doubled projectiles, possible nil index error). | **Fixed** with `Util/LiveList` (mark during the step, compact afterwards, end once). The raycast filter is still rebuilt each frame while projectiles exist (small allocation; noted as debt). |
| Skill resolution | Resolved per cast and per Holy Bolt hit (`GetStats` clones a small table per hit). | Kept (cheap); revisit if Phase 2 modifiers grow large. |
| FoJ targets / splash | Uniform selection from a grid query; splash capped at 60 targets per beam, 20 beams per cast. | Kept. Damage numbers from huge AoE frames are now bounded (below). |
| Damage numbers | One batch per frame but unbounded: a +5-target / +300 % area cast could put hundreds of entries in one reliable event. | **Bounded:** at most 80 per frame, queue of 400, overflow dropped (cosmetic, counted). |
| Enemy replication | Reliable lifecycle events batched once per frame; unreliable buffer snapshots of changed enemies + 1 s keyframes, ≤ 806-byte packets, sequence-checked (late/reordered packets ignored). | Kept; traffic counters added. |
| Client rendering | Enemy models pooled (capped), interpolation per frame, projectile visuals and damage numbers pooled, telegraphs pooled; transient bursts are created and destroyed (tweens). | Kept; counts exposed to the profiler. Transient-burst churn is a candidate for pooling if benchmarks show GC spikes. |
| VFX / audio / environment | Pooled lights and emitters (quality-scaled), pooled audio voices (24), environment loop throttled to 20 Hz. | Kept. |
| Boss attacks and summons | Token-guarded pending summons, cleared on death/reset. | Kept; exercised by the lifecycle test. |
| HUD | Attribute-driven updates. | Not changed. |
| Instance/connection lifetimes | Per-player state and limiter buckets removed on leave; DevService command timestamps were not (Studio only). | DevService cleanup added. |

**Profiler and benchmarks (Studio only).** `PerfService` (server) publishes one JSON sample per second on `ReplicatedStorage.DevPerf` (only created in Studio). `PerfController` (client) shows it with client numbers in the Performance Panel and prints reports. `BenchmarkService` runs deterministic scenarios (Config/Benchmark) with warm-up and 30/60 s windows, and the lifecycle test. Benchmarks pause waves, make the benchmark player invulnerable (`CharacterService.SetInvulnerable`, Studio only) and auto-cast through `CombatService.DevCast` (the normal validation path with castSeq 0). Benchmark enemies are tag `Bench`, never XP-eligible.

**Movement validation additions.** Non-finite root positions are corrected at once. Vertical rule (`MovementMath.checkVertical`): jumping is disabled, so a root more than 9 studs above the floor for 5 checks in a row (0.5 s) or more than 12 studs below it is corrected; corrections are clamped to grounded height. Respawns, dodges and `Teleport` reset the counters. **Roblox limitation:** each client owns its character's physics; the server only sees replicated results and corrects after the fact. Speed hacks within 1.5× walk speed, small teleports within the slack, and timing manipulation remain possible. Exploit-proof movement would need server-side character simulation (out of scope).

### Item foundation (P2.1)

- **Data:** `Shared/Config/Items/` – `Stats`, `Items` (slots, types, categories, rarities, generation constants), `Bases`, `Affixes`, `Uniques`. Display values (names, texts, colours) live in data, never in logic.
- **Pure logic** (`Shared/Items/`, all dependency-free and Lune-tested; each uses the dual require `if script then require(script.Parent.X) else require("./X")`):

| Module | Responsibility |
|---|---|
| `ItemDb` | Validates the raw config (ids, references, tiers T5–T1 only, no Wings tag, ranges, damage pairs, groups, capacities) and builds frozen lookup tables. Startup fails loudly if data is invalid. |
| `Rng` | Seedable Park–Miller generator for tests, `fromRandom` wrapper for the server; weighted index selection. |
| `ItemIds` | Server instance ids `token-counter` (token from a GUID per server), format check. |
| `ItemGen` | Rarity → base → implicits → affix pool → weighted affix/tier picks → value rolls. Returns `item, info` or `nil, reason`. |
| `ItemCalc` | Local stat calculation (ITEMIZATION_DESIGN §10.8), DPS, global contributions, requirements. |
| `ModifierMath` | flat / increased / reduced / more / less accumulators and `apply`. |
| `StatAggregator` | Sums contributions from Base, Attributes, Items, Runes, Passives, Wings, Effects; resistance caps. Not wired into combat yet. |
| `ItemValidate` | Full instance validation with problem codes. |
| `ItemSerialize` | Versioned plain-table format, bounded copy, migration chain, no reroll on load. |
| `ItemPresent`, `ItemNames`, `ItemBatch` | Tooltip view model and text; magic/rare names; batch statistics summary. |
| `EquipRules` | Slot/type/hand compatibility for P2.2. |
| `ItemDevRequest` | Strict validation of Item Inspector requests. |

- **Server:** `ItemService.Generate(params)` is a server-only Lua API; every result is passed through `ItemValidate` before it is returned. No client can call it. Future drop/crafting services will call it.
- **Serialization and migration:** `schema = 1`. `ItemSerialize.Migrations[n]` upgrades version *n* → *n + 1*; deserialization rejects missing, negative or future versions, copies input with depth/size/string limits, migrates, then validates. Stored rolls are kept exactly; there is no reroll or repair on load. Items are not persisted yet (no DataStore in Phase 2 so far).

### Inventory and equipment (P2.2)

Design rules: ITEMIZATION_DESIGN §12. Architecture:

| Layer | Module | Responsibility |
|---|---|---|
| Config | `Shared/Config/Inventory` | Capacity 60 (max 240), grid columns, request rate limits, ring replace rule, sort order, movement-speed clamp and validator grace, UI icons / equipment layout, dev limits |
| Pure | `Shared/Inventory/Inventory` | Slot container: add, remove, move/swap, first empty, find by id, counts |
| Pure | `Shared/Inventory/Requirements` | Item attribute bonuses, unmet requirement, least-fixed-point **active set** (no circular dependencies) |
| Pure | `Shared/Inventory/Loadout` | Atomic transactions: equip, unequip, inventory move, equipment swap, sort; ownership invariants; revision counter |
| Pure | `Shared/Inventory/InventorySort` | Deterministic sort key and packing |
| Pure | `Shared/Inventory/InventorySave` | Session save ⇄ state, validation, quarantine policy |
| Pure | `Shared/Inventory/EquipmentStats` | Global modifiers of active items → bonus attributes + StatAggregator totals; Active / Display / Reserved status |
| Pure | `Shared/Inventory/InventoryRequest` | Request shape validation, state checks (sequence, revision, item id at source), dispatch to Loadout |
| Pure | `Shared/Inventory/InventoryMessages` | Reason code → short player message |
| Pure | `Shared/Inventory/InventoryView` | Tooltip lines, advanced info, search, comparison targets / differences, drop preview |
| Pure | `Shared/Inventory/DevLoadouts` | Studio test kits (midpoint rolls, origin `DevGrant`) |
| Server | `InventoryService` | Per-player state, owner registry, request handling, sync, session save, stats provider for CharacterService |
| Server | `InventoryDevService` | Studio-only `InventoryDev` RemoteFunction (grants, kits, clear, prints, invariants, round trip) |
| Client | `InventoryController` | Window (I), grid, equipment silhouette, drag-and-drop, right-click, tooltips, Shift/Alt, search, filter, sort, notices |

- **Transactions:** every `Loadout` operation clones the inventory slot map and the equipment map, applies all changes and checks to the clones, then commits both and increments `revision` once. No yielding happens between validation and commit (pure functions, no `task.wait`, no remote calls). The server compares the before/after maps by reference to build a delta.
- **Request pipeline** (`InventoryRequest` remote, one table): rate limiter (12 burst, 8/s) → `InventoryRequest.validate` (known action, only known keys, whole numbers, slot bounds, string lengths) → session loaded → `seq` strictly increasing (replays ignored) → `rev` equals the server revision and the item id at the source matches (otherwise *Stale* + full snapshot) → alive (equipment actions only) → `Loadout` transaction → session save, stats refresh (equipment actions), delta → one `result` reply. Studio builds check the ownership invariants after every change.
- **Sync** (`InventorySync` remote, server → owner): `full` (capacity, all items, inactive map, revision) on load, on `Sync` and after a stale request; `delta` (changed slots only, `false` = emptied, inactive map, revision) after each commit; `result` (seq, ok, reason code, message). Items travel as `ItemSerialize` data; the client rebuilds tooltips from its own `ItemDb`. The client applies deltas only in revision order (same revision = requirement status only; a gap → it requests a full snapshot), so duplicated or ghost entries cannot persist. One request is in flight at a time; a request without a reply after 3 s triggers a re-sync.
- **Stats:** `CharacterService.SetStatsProvider(fn)` – the provider (InventoryService) returns `{ attributes, totals, reserved }` from `EquipmentStats.collect` for the active set. `CharacterStats.compute(config, character, bonusAttributes, totals)` applies them (BALANCE.md → Inventory & equipment stats). CharacterService publishes `Bonus*` attributes and `ReservedItemStats` (JSON). Recalculated on equip/unequip, level-up, attribute allocation, respawn and profile load – never per frame. `RefreshStats(player, false)` keeps absolute life/mana (clamped).
- **Movement speed:** the client sets `WalkSpeed = base × MovementSpeedMultiplier` (attribute). `MovementService` builds per-player validation parameters (`MovementMath.paramsFor`) from the server's multiplier and keeps the higher value for 1.5 s after a decrease, so unequipping boots never causes a false correction.
- **Input safety:** `InputController.AddPointerBlocker` – while the pointer is over the inventory window or an item is being dragged, mouse buttons and the wheel count as UI-captured: no Holy Bolt / Flame of Judgment casts and no camera zoom. The window itself is `Active`. Esc cancels a drag or closes the window without consuming Roblox's menu key.
- **Lifecycle:** state is created when the profile exists (retry up to 10 s), released on leave (owner registry cleared, rate limiter entry removed). Respawn keeps every item; drags are cancelled on death.

### Keyboard shortcuts (fix during P2.2)

- **Rule:** UI toggle keys are declared in `Shared/Config/Hotkeys` (I inventory, O settings, C character sheet, F4 dashboard) and bound only through `InputController.BindHotkey(id, callback)`, which uses `ContextActionService:BindActionAtPriority` at priority 3000. **Never** read a toggle key from `UserInputService.InputBegan` behind `if gameProcessed then return`: a key bound by any ContextActionService action – Roblox's default camera binds I, O and the arrow keys (`RbxCameraKeypress`, priority 2000) – arrives with `gameProcessed = true`. This was the cause of "I and O do nothing".
- `HotkeyRules.decide(state, typing)` (pure, tested): a key press with no TextBox / chat focus is handled and sunk; while typing it is passed on; releases are ignored. Callbacks run in `pcall`; errors are recorded.
- Gameplay input is unchanged: mouse skills via `IsActionHeld` (gameProcessed + pointer blockers), Space via `OnKeyPressed`, WASD via `IsKeyHeld`.
- **Bootstrap:** controllers are required / initialised / started in `xpcall`; failures go to `Client/ClientDiagnostics` and Output, and the remaining controllers still start.
- **Diagnostics (Studio):** `InputDiagnosticsController` adds *Input & Controllers* to the dashboard's Diagnostics tab (controller status, hotkey status, ContextActionService conflicts via `GetAllBoundActionInfo`) and prints one line per hotkey press plus a start-up summary.

### Default Roblox character sounds (fix after P2.1)

Roblox inserts a default `RbxCharacterSounds` LocalScript into each player's PlayerScripts; on every client it creates Sounds in each character's HumanoidRootPart (Running, Jumping, Landing, FreeFalling, Climbing, Swimming, Splash, GettingUp, Died). They bypass our SoundGroups. ARMAGEDDON ships an empty LocalScript with that name in StarterPlayerScripts (`src/player/`), which replaces the default (same pattern as the empty `Health` character script). `CharacterSoundController` destroys any remaining default sound (names in `Config/Audio.DefaultCharacterSounds`, only directly under HumanoidRootPart/Head) for every character, including remote, joining and respawned ones. Rule: ARMAGEDDON's own sounds are never parented to characters, so the safety net can never remove them.

### UI design system, developer dashboard and settings (P2.1)

- **Tokens:** `Shared/Config/UITheme` (colours, fonts, text sizes, spacing, radius, component sizes, motion, display orders, reference height 1080 with scale limits 0.7–1.25). `Shared/Util/UIMath` holds the pure slider/number/scale maths (Lune-tested).
- **Components:** `Client/UI/UIKit` – screen, auto-scale, label, button (primary/secondary/ghost/danger), icon button, tooltip, toggle, slider, number input, text input, dropdown (popup in the ScreenGui root with a click blocker), segmented control, collapsible section, row, scroll frame, window (drag, minimize, close), toast. Windows and blockers are `Active` so UI clicks never reach skill input.
- **Developer dashboard** (`DevPanelController`, Studio only, F4 or the DEV button): 8 tabs from `Shared/DevCommands.Tabs`, search across commands, collapsible sections, commands with arguments (dropdown or number input with preset chips), tooltips, feedback toasts, live status bar. Other controllers add panels with `RegisterPanel(tab, title, order, build)` (Audio Mixer, Item Inspector) and client-only commands with `SetClientHandler`.
- **DevCommand arguments:** `DevCommands` defines each command's argument (`option` with a whitelist, or `int` with min/max). `DevCommands.check(id, arg)` is the only gate used by the server: id string ≤ 32 chars and known, then the argument type, whole number and range or whitelist membership. Fixed-value commands (SetLevel60, TestWave10, …) were merged into argument commands.
- **Dev RemoteFunctions:** `DevService.RegisterFunction(name, handler)` creates a RemoteFunction under `DevRemotes` **only in Studio**, rate-limited (0.1 s per player) and wrapped in `pcall`. Used by `ItemInspect` and (P2.2) `InventoryDev`.
- **Settings** (`SettingsController`): General / Graphics / Audio / Controls / Interface. Only working settings are shown: camera distance and wheel zoom (CameraController), visual quality preset, category volumes with %, damage numbers and splash numbers (EffectsController), read-only control list, Reset to Defaults. Values are client-side and in memory (not persisted yet). Defaults: `Shared/Config/Settings`.

### Data-driven configuration
All balancing values live in `src/shared/Config/` modules (created as milestones need them) and are documented in BALANCE.md: XP, enemy stats, skill damage/cooldowns/mana costs, attribute conversions, modifier tiers, drop rates, rarity weights, encounter and Abyss scaling, death penalties. No balancing numbers hardcoded in gameplay scripts.

### Player data
- `Shared/Data/SaveSchema` defines the versioned profile (`schemaVersion`, characters, per-mode stash) and `migrate()`. **v3 (P2.2):** characters hold `inventory { capacity, items }`, `equipment { items }` and `quarantine` (ITEMIZATION_DESIGN §12.6).
- Phase 1: profiles are created fresh on join and kept in memory only. **No DataStore.**
- Future persistence (Phase 8, likely ProfileStore): session locking, retries, autosave, `BindToClose`, transaction validation. `migrate()` refuses data from a newer schema version so it is never overwritten.

## 4. Networking *(planned, approved design)*

- All remotes defined in one shared `Net` module; server creates them, client waits for them. M6 adds `AllocateAttribute` (client → server, validated + rate limited), `AllocateResult` (server → caller) and `LevelUp` (server → all). M8 adds no remotes (boss messages ride on EnemyEvents; HUD state uses the BossState attributes). M9 adds no remotes (summon vortex messages `L`/`C` ride on EnemyEvents; audio and effects are client-side). M7 adds `DodgeRequest(seq, dirX, dirZ)` (client → server), `DodgeResult(seq, ok, reason | travel)` (server → caller) and `DodgePerformed(userId, start, finish, duration)` (server → all).
- **Client sends intent, never results.** E.g. `Cast(skillId, aimPoint, castSeq)`, `Dodge(direction)`.
- Server validates: types, finite numbers (reject NaN/inf), ranges, alive state, cooldowns, mana, per-remote rate limits.
- **Enemies (implemented in M4, see §3 Enemy system):** reliable spawn/despawn events (id, type, state); **unreliable** position snapshots (`UnreliableRemoteEvent`, packed with `buffer`) at ~15 Hz. Snapshots are replaceable: dropped packets are harmless, the next one corrects state.
  - Recovery: a snapshot entry for an unknown id is ignored (client may request a resync); a despawn for an unknown id is ignored; ids are never reused within a server session → no ghosts or duplicates.
  - Late joiners receive a full reliable state sync of all live enemies before snapshots are applied.
- **Projectiles:** simulated on the server as points with swept (segment) collision per step, so fast projectiles cannot tunnel through enemies. Caster's client predicts the visual immediately.
- **Player movement:** Roblox replicates character movement from the client (network ownership). Since M7 the server checks position deltas with a tolerant movement budget (+ approved dash grants) and corrects clear violations; the dodge is client-predicted and server-validated (cooldown, direction, distance, swept wall check). See §3 "Dodge, movement validation and ranged enemies".

## 5. Security (approved principles)

The server is authoritative. Never trust client-provided damage, XP, currency, item stats, item generation, loot ownership, cooldown completion, attribute/skill allocation, trade results or encounter completion. Validate ability usage, cooldowns, resources, range, targets, item ownership, inventory transactions, progression, remote frequency and encounter state. Inventory/trade transactions must be designed against duplication.

### Remote audit (M10, code review)

Every client → server remote. Order of checks = cheapest first; malformed requests return before any lookup or allocation. No remote lets the client decide damage, crits, XP, attribute totals, skill points, enemy health/death, boss victory or authoritative cooldowns.

| Remote | Rate limit | Validation | Notes |
|---|---|---|---|
| `CastRequest(skillId, aimPoint, castSeq)` | 6 burst, 6/s per player | castSeq whole, finite, increasing, < 2³¹ (replays dropped) → skillId string ≤ 32 chars and known → class owns skill → aimPoint `Vector3` with finite components (projectile skills only) → character alive with root → resolved server-side parameters → aim distance/height range → reuse interval (cast time / cooldown, server clock) → mana → beam targets chosen by the server | Damage and crits rolled on hit / impact on the server. Single arena: every player is a member of the one encounter. |
| `DodgeRequest(seq, dirX, dirZ)` | per-player bucket | seq increasing → alive + root → direction finite, non-zero (normalized on the server) → not dashing → charges/cooldown | Distance and collision computed by the server. |
| `AllocateAttribute(attributeId, amount)` | 10 burst, 10/s | attributeId string ≤ 32 chars → known attribute → amount whole, ≥ 1, ≤ 1000 and ≤ unspent points | Atomic; result sent to the caller. |
| `EnemySyncRequest()` | 1 per 2 s | no arguments read | Full sync to the requester only. |
| `DevCommand(id, arg)` (Studio only) | 0.1 s per player | `DevCommands.check`: id string ≤ 32 chars in the whitelist → argument matches the command's definition (whitelisted option or whole number within min/max) | The remote is created only when `RunService:IsStudio()`; handlers never exist in production. |
| `ItemInspect(request)` RemoteFunction (Studio only, P2.1) | 0.1 s per player; batches 1 s cooldown | `ItemDevRequest.validate`: table with only known fields, action whitelisted, item level 1–255, quality 0–20, rarity/category/type/base known ids, count 1–1000 | Created only in Studio. Generates `Dev`-origin preview items held per player; never granted, never persisted. **No production item-generation remote exists.** |

| `InventoryRequest(request)` (P2.2) | 12 burst, 8/s per player | `InventoryRequest.validate`: table, action whitelisted (Move / Equip / Unequip / SwapEquip / Sort / Sync), only the action's keys, `seq` whole 1..2³¹−1, `rev` whole ≥ 0, slot indices whole 1..capacity, equipment slot strings ≤ 16, item id string ≤ 40 → session loaded → seq increasing → revision + item id at source → alive (equipment actions) → atomic `Loadout` transaction (slot ids, compatibility, requirements, space) | The client never sends item data; no action creates items. Stale requests get a full snapshot. |
| `InventoryDev(request)` RemoteFunction (Studio only, P2.2) | 0.1 s (DevService) + 0.25 s per player | action string ≤ 16 in a whitelist; generation parameters through `ItemDevRequest.validate` | Created only in Studio. Grants server-generated or `DevLoadouts` items with fresh ids and origin `DevGrant`. |

Arguments of the wrong type or with NaN/infinite values never raise server errors (type checks come first). Unit tests: `tests/Security.spec.luau`.

### Future economy security requirements (architecture only – not implemented)

Requirements for Phase 2+ inventory, crafting and trading (see ITEMIZATION_DESIGN.md for the item hierarchy):
1. **Server-authoritative inventory.** Item state lives only on the server; clients send intents (equip slot X, craft recipe Y on item Z), never item data.
2. **Unique item instance ids.** Every item instance gets a server-generated, never-reused id (e.g. GUID plus a creation counter); ids are the only way clients reference items.
3. **Atomic crafting.** A craft validates inputs (ownership, quantities, recipe, item state), then removes inputs and creates outputs in one in-memory transaction; failure leaves everything unchanged.
4. **Transaction validation.** Every inventory mutation goes through one service that checks ownership, existence, stack limits, slot rules and mode (Trade/SSF), and logs a transaction record (id, player, before/after).
5. **Trading integrity.** Two-phase trade: both offers locked, both confirmed, re-validated, then swapped atomically; any change or disconnect cancels. No item may be in two trades or in a trade and a craft at once.
6. **Ownership validation.** Each item records its owner and location (inventory, stash, trade escrow); every operation checks both.
7. **Duplication prevention.** Never copy item records; moves change the location field. Persistence writes include the transaction id so a replayed save cannot resurrect items.
8. **Persistence failure handling.** Session locking (one server owns a profile), retries with backoff, no gameplay mutation acknowledged before the transaction is queued; `BindToClose` flush.
9. **Safe retry and recovery.** Transactions are idempotent by id: a retried or replayed transaction is detected and ignored; incomplete trades roll back on load.
10. **Trade / SSF separation.** Items carry their mode; SSF characters can never receive traded or Trade-mode items (checked in the transaction service, not only in UI).
11. **Wings (Celestial Ascension) are not items.** A separate server-side wing service stores tier and enchantment level per character and account-bound material balances per account. Enchant/ascend requests are intents with an idempotent request id; the server validates eligibility and costs, rolls with a server-side RNG and applies costs and outcome atomically. Wings can never be removed, traded or destroyed; tier never decreases. Details: WING_PROGRESSION_DESIGN.md §10.

## 6. Performance

- One central update loop for enemies (fixed tick ~20 Hz), no per-enemy loops, no server Humanoids on enemies.
- Spatial grid for hit queries; batched damage numbers; client-only cosmetic effects; object pooling; distance culling; limited particles; cleanup of connections.
- Test at 50, 100, 200 and 400 enemies with the Studio benchmarks (M10, Config/Benchmark).
- **Engineering targets (preliminary, not verified, not hardware guarantees):** 60+ FPS at 50 and 100 enemies on suitable desktop hardware, aim for 60 FPS at 200, playable at the 400 cap; 20 Hz enemy simulation preserved; enemy simulation below 5 ms per tick in representative encounters; no sustained memory growth across repeated encounter cycles; no unbounded Instances, connections, sounds or effects. Stable frame times (p95/p99) matter more than peak FPS.
- Avoid premature optimization: measure first.

**Network budget (ESTIMATES from packet formats – not measured; the profiler measures snapshot payload bytes and message counts in Studio).**

| Channel | Size (estimate) | Frequency | Estimate per client |
|---|---|---|---|
| EnemySnapshot (unreliable) | 6-byte header + 10 bytes per changed enemy, ≤ 80 per packet | 15 Hz; idle enemies 1×/s (keyframe) | moving: 50 → ~7.5 KB/s, 100 → ~15 KB/s, 200 → ~30 KB/s, 400 → ~60 KB/s; idle 400 → ~4 KB/s |
| EnemyEvents (reliable, batched per frame) | spawn record ~60–80 B, despawn/health ~15–25 B | on change | bursts at wave start (e.g. 50 spawns ≈ 4 KB once) |
| DamageDealt (reliable, batched) | ~35–45 B per entry | ≤ 80 entries per frame (M10 cap) | typical tens of entries/s; worst case saturating the cap ≈ 3.5 KB per frame |
| ProjectileSpawned / Ended (reliable) | ~70 B / ~25 B | per projectile | bounded by projectile caps (600 total, 200 enemy) |
| BeamCast / BeamImpact | ~40 B per beam | per cast / impact | small |
| Attributes (player stats, encounter, boss) | per changed value | on change | small |

Roblox adds per-packet overhead that is not included above.

## 7. Coding conventions

- Luau, `--!strict` in every file where practical.
- PascalCase modules/services, camelCase locals and functions, UPPER_SNAKE constants.
- Use current APIs: `task.*` (not `wait`/`spawn`/`delay`), `GetAttribute`, `UnreliableRemoteEvent`, `buffer`.
- Pure logic (formulas, validation, schema) goes in dependency-free modules so it can be unit-tested with Lune.
