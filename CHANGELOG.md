# Changelog

All significant changes. Format loosely follows [Keep a Changelog](https://keepachangelog.com/).

## [Unreleased]

### Fixed (during P2.2 – blocking issue)
- **I (inventory) and O (settings) did nothing.** Cause: Roblox's default camera binds I/O with ContextActionService, so `UserInputService.InputBegan` reported them as `gameProcessed` and the toggle listeners returned early. All UI shortcuts (I, O, C, F4) now go through `InputController.BindHotkey` (ContextActionService, priority 3000, ignored while typing); the old listeners were removed.
- Client bootstrap isolates controller failures (`xpcall` per controller and phase) instead of stopping at the first error.

### Added (during P2.2)
- Clickable **INVENTORY [I]** HUD button (top right).
- Studio-only *Input & Controllers* diagnostics panel (controller start-up status, hotkey presses and decisions, binding conflicts) and per-press Output lines.
- `Hotkeys` spec (7 tests, 387 total).

### Added (P2.2 – Inventory & Equipment, not yet tested in Studio)
- 60-slot server-authoritative inventory (no stacking) and equipment in ten slots plus a Wings placeholder; atomic transactions for move, equip, unequip, equipment swap and server-side sort; ownership invariants and a per-server owner registry.
- Requirements with a least-fixed-point active set (no circular attribute dependencies); changes that would deactivate other items are rejected; inactive items grant nothing and are never destroyed.
- Weapon rules: two-handers displace incompatible off-hands, Bow + Quiver, Shield/Focus with one-handers, dual wield without bonuses; documented ring rule (empty ring slot, else Ring 1).
- `InventoryRequest` / `InventorySync` remotes: strict validation, rate limit, sequence numbers, revision (stale) protection, full snapshots and revision-ordered deltas.
- Stat integration for active equipment: life, mana, regeneration, attributes (bonus points shown separately), spell and Holy damage, critical strike chance and multiplier, cast speed (cast time only), movement speed (with movement-validator support). Resistances aggregated and shown (cap 75 %), no mitigation. Other modifiers marked reserved.
- Inventory window (I): equipment silhouette, 6 × 10 grid, rarity borders, category placeholder icons, search, category filter, Sort, capacity, character summary, drag-and-drop with valid/invalid highlights, right-click equip/unequip, tooltips with red unmet requirements, Alt advanced modifier info, Shift side-by-side comparison.
- Character panel: base + bonus attributes, new stats, resistances, reserved stats, crit and cooldown per skill.
- Save schema v3 (inventory capacity + items, equipment items, quarantine) with migration from v2 and a validating, never-rerolling load policy. Session only – no DataStore.
- Studio-only inventory tools (F4 → Items & Equipment): grant preview / generated item / kits, fill, clear, unequip all, prints, ownership check, stat contributions, save round trip. New item origin `DevGrant`.
- 77 new tests (380 total).

### Changed (P2.2)
- `InputController` pointer blockers: clicks, right-clicks and the mouse wheel over the inventory (or while dragging) never cast skills or zoom the camera.
- `SaveSchema` v1→v2 test now expects `CURRENT_VERSION` (the chain migrates on to v3).

### Fixed (after P2.1)
- Roblox's default character sounds (footsteps, jump, land, fall, climb, swim, splash, getting up, death) played outside our volume settings: disabled with an empty `RbxCharacterSounds` override in StarterPlayerScripts plus a client safety net (`CharacterSoundController`) for local, remote, joining and respawned characters. No replacement footsteps. 3 new tests (303 total).

### Changed (P2.1 approval)
- P2.1 – Item Foundation approved after the owner's playtest (eight categories passed). P2.2 waits for its specification.

### Added (P2.1 – Item Foundation)
- Item data: 40 bases, 22 equipment types, 12 categories with prefix/suffix capacities, 35 affix families / 170 tiers (T5–T1; T0 reserved), stat definitions (six damage types incl. Holy and Chaos, Poison as an ailment, no Energy Shield / Physical Resistance, resistance cap 75 %), one unique fixture (Dawnbreaker).
- Pure item logic (`Shared/Items`): database validation, seeded RNG, instance ids, weighted generation, local calculation, requirements, validation, versioned serialization with migrations (no reroll on load), tooltip view, names, batch statistics, slot rules, stat aggregation sources.
- `ItemService` (server-only generation API) and Studio-only `ItemDevService` + Item Inspector.
- UI design system (`Config/UITheme`, `Util/UIMath`, `Client/UI/UIKit`).
- 63 new tests (300 total).
- `docs/ART_DIRECTION.md`; ITEMIZATION_DESIGN §10 (P2.1) and §11 (proposed wing defaults, not approved).

### Changed (P2.1)
- Developer panel rewritten as an 8-tab developer dashboard with search, argument commands (dropdowns / number inputs), tooltips and feedback; fixed-value dev commands merged into argument commands, validated on the server.
- Settings rewritten: five categories, volume sliders with %, quality, camera distance, wheel zoom, damage/splash number toggles, read-only controls, Reset to Defaults.
- Audio Mixer moved into the dashboard's Audio Mixer tab.
- GAME_DESIGN: damage types (Shadow → Chaos), defences, rarities (Divine not implemented, still open), slots. ROADMAP: Phase 2 = P2.1–P2.9 + Art Pass A1 (supersedes old Phase 2/3 entries).

### Docs (Wing progression redesign – Celestial Ascension)
- New `docs/WING_PROGRESSION_DESIGN.md`: permanent, non-tradable wings with their own slot; tiers T5 Awakened → T0 Divine Wings, +0 to +9; RNG enchanting with gold and account-bound materials that never destroys wings; permanent ascension with a no-regression rule; no Robux sales of progression. Supersedes earlier random-drop / affix / tradable wing proposals. Values preliminary; not implemented.
- GAME_DESIGN (§12 slots and wings, §18 monetization, §20 open), ITEMIZATION_DESIGN §9, TECHNICAL_DESIGN §5 requirement 11, ROADMAP (Celestial Ascension as its own Phase 2 milestone), README docs table.

### Changed (Phase 1 approval)
- Phase 1 approved for continued development after the player's light M10 playtest. Benchmarks, memory profiling, multiplayer validation and production security testing are postponed to the Alpha stage and documented as outstanding. Phase 2 (Items & Build Diversity) in preparation; no implementation yet.

### Fixed (M10)
- Projectile loop corruption when a hit ended the boss encounter (Holy Bolt kills the Gatekeeper while Infernal Nova projectiles fly): removals during the step are now deferred (`Util/LiveList`); every projectile ends exactly once, none is skipped or processed twice.

### Added (M10)
- Studio Performance Panel and Performance Report (client + server, measured vs engine values, frame-time percentiles, pool and memory counters).
- Studio benchmarks (Demons / Imps / Mixed × 50 / 100 / 200 / 400, FoJ +5 targets, large AoE, boss summons, 30 / 60 s windows, warm-up, deterministic layout, no XP) and the lifecycle cleanup test.
- Remote id length checks (`Util/RemoteGuard`); vertical and non-finite movement validation.
- Security, Lifecycle and Performance unit tests (237 total).
- Phase 1 completion report, remote audit, network budget estimates, future economy security requirements, multiplayer test plan.

### Changed (M10)
- Damage numbers are capped at 80 per frame (queue 400, overflow dropped and counted); damage itself is unchanged.
- M9 and M9.1 recorded as functionally approved.

### Fixed (M9.1 audio)
- Positional sounds (Flame of Judgment, imp fireballs, boss attacks) were ~10–15 % volume because the listener was the camera 70–110 studs away: the listener now follows the local character (camera-oriented) with Skill / Enemy / Boss rolloff profiles.
- Important sounds were silently dropped when frequent sounds filled the 24-slot pool: priority-based slots (Critical / High / Normal / Low), Low capped at 8 slots, eviction of the lowest / oldest lower-priority sound, slots freed when the sound stops.
- Victory was buried under BossDeath and the music crossfade: Victory now starts 1.2 s after BossDeath (client only, server victory not delayed) with music / ambience ducking; BossDeath is 2D and Critical.

### Added (M9.1 audio)
- Per-asset base volumes (owner's preliminary list); effective volume = Master × Category × base × ducking.
- Configurable ducking with overlap handling and smooth restore; cleared on encounter reset.
- Studio-only Audio Mixer (dev panel) and audio debug log with rejection reasons and counters.
- `AudioMix` unit tests.

### Added (M9 audio assets)
- All 28 owner-supplied audio asset ids in `Config/Audio` (24 one-shots, 2 ambience loops, normal and boss music).
- Startup preload with a single Output summary (`[Audio] assets loaded: N/M`, failed keys named).
- UIOpen sound when the settings panel (O / gear) or the character panel (C) opens; UIClick on close.

### Changed (M9 audio assets)
- Pooled one-shot Sounds stay reserved for the real asset length (≤ 8 s) so long sounds are not cut off.

### Added (M9)
- Summon Legion redesign: the 6 Lesser Demons + 2 Infernal Imps appear in a radius-18 ring around the boss (random rotation, server-validated positions inside the arena, away from players, separated; wall/corner spots relocated, never stacked), fixed when the sequence starts; a lava vortex per position (buildup 0.8 s → eruption 0.2 s → emergence 0.4 s → fade 0.6 s) with the server spawn exactly at the eruption; pending summons and vortices cancelled on boss death / reset.
- Arena polish: mixed stone materials, cobblestone border, wall spikes and glowing runes, cracked-lava bed and lava crust, magenta-crimson crystals, more contrast; client animation (lava pulse, flowing streams, bubbles, small eruptions, pulsing cracks/crystals, portal swirl, embers, ash) in `EnvironmentController`.
- Combat and boss VFX: Holy Bolt core/trail/cast and impact flashes, Flame of Judgment impact flash and capped light, crit pop, death embers and ash, dodge afterimage streak and dust, level-up double ring and golden dust, slam rubble/embers, cleave slash arc, nova buildup rings, stronger phase III pulse, boss death eruptions.
- Audio architecture: `Config/Audio` (all asset ids empty – none verified), `Util/AudioMath`, `AudioController` (sound groups, pooled one-shots, 3D sounds, concurrency/interval throttling, ambience, normal/boss music crossfade, victory sting).
- Settings panel (gear button / **O**): Master 80, Music 40, Combat 80, Environment 40, UI 60 %; visual quality Low / Medium / High (cosmetic only).
- `VfxController` (pooled particle emitters and effect lights), `Config/Effects`, `Config/Quality`, `Util/VisualQuality`.
- Studio dev commands: Summon Legion Near Wall / In Corner / x3, Boss Phase II / III, Visual Quality Low/Medium/High, Play All Audio Hooks, Play Effects Showcase.
- Docs: `docs/ITEMIZATION_DESIGN.md` and GAME_DESIGN Runes / T5–T0 tiers (design only, not implemented).
- Unit tests: Summon, Audio, VisualEffects specs (177 tests total).

### Changed (M9)
- Projectile visuals, damage numbers, beam markers/strikes and vortex parts are pooled; Flame of Judgment no longer creates a light and an emitter per impact.
- `EnemyService.Spawn` options `emergeTime` and `faceX/faceZ`; boss summon message `L` now carries vortex timings; new `C` (cancel) message.
- Level-up sound moved from `Config/HUD` to `Config/Audio`.
- M8 approved (33/33); M7 dodge-direction test passed.

### Added (M8)
- The Gatekeeper, Guardian of the Infernal Gate: first boss (level 10, 2,000 HP, ×10 XP) with an original low-poly obsidian model, horns, crimson cracks and a massive axe.
- Reusable boss framework: `Config/Bosses`, pure `BossBrain` (scheduler, windup/execute/recovery, phases once each incl. multi-threshold hits, staggered summons cancelled on death), `BossService`, `Util/BossMath`.
- Attacks: Infernal Slam (12-stud committed circle), Crescent Cleave (10-stud 120° cone, locked direction), Infernal Nova (16 straight fire projectiles); Summon Legion (6 Lesser Demons + 2 Infernal Imps, no XP) at 70% and 30%; phase III 25% faster attacks and 20% faster movement.
- Encounter: wave 10 → introduction banner → boss → victory; boss HUD (top centre: name, title, percentage, phase, threshold markers); telegraphs, shockwave, portals, phase notices.
- Studio dev commands: Spawn Gatekeeper (no XP), Start Boss Encounter (XP), Set Boss HP 75/65/25%, Reset Boss Encounter, Force Infernal Slam / Crescent Cleave / Infernal Nova / Summon Legion.
- Unit tests: Boss spec (150 tests total).

### Changed (M8)
- `EnemyService`: custom brains (`RegisterBrain`), experience multiplier, health-changed callback, `SetHealth`, `FireProjectile`, `Broadcast`, `ForEachLivingPlayer`; health/damage scale relative to an enemy's authored level.
- `Progression.killExperience` takes an optional experience multiplier.

### Added (M7)
- Dodge (Space): 15 studs, 0.15 s, 2 s cooldown, 0 mana, 1 charge, no i-frames; WASD or facing direction; client prediction with server validation (swept wall check, arena bounds, rate limit) and reconciliation; white-gold trail, afterimage and golden particles; HUD Space indicator with tooltip.
- Movement validation foundation (`MovementService`, `Util/MovementMath`): tolerant movement budget, dash grants, bounds and wall checks, corrections only for clearly impossible movement.
- Infernal Imp: ranged demon (25 HP, 8–12 Fire, keeps ~25 studs, telegraphed 0.6 s wind-up, 35 studs/s fireballs) with an original lightweight model.
- Enemy projectiles in `ProjectileService` (factions, no friendly fire, per-faction cap, cleanup on reset); players registered as combat targets.
- Mixed waves: ~20% imps from wave 3 (`Arena.Waves.Composition`, `WaveMath.composition/spawnOrder`).
- Studio dev commands: Spawn 10 Imps, Spawn 25 Imps, Spawn Mixed (12+6), Test Wave 3, Reset Dodge Cooldown.
- Unit tests: Dodge, MovementValidation, RangedEnemy (133 tests total).

### Changed (M7)
- Enemy definitions have `attackKind` (`Melee` / `Ranged`); Lesser Demon behaviour unchanged.
- `EnemyController` renders several enemy types (per-type models and pools).

### Added (M6)
- Experience and levels 1–255 (preliminary formulas in `Config/Experience`): XP from eligible wave kills (killing blow), low-level penalty, carry-over, multiple levels per reward, max level, no XP loss on death.
- Attributes (Strength, Dexterity, Intelligence, Vitality) with manual, server-validated allocation; +3 attribute and +1 skill point per level; +2 life and +1 mana per level.
- `Util/CharacterStats`: one derived-stat calculation; stats feed `SkillResolver` once (Intelligence scales Holy Bolt and Flame of Judgment; splash not double-scaled).
- Monster level = wave number with separate health (×1.10/level) and damage (×1.06/level) scaling; encounter panel shows the monster level.
- Character panel (C): class, level, XP, points, attributes with +1/+10, calculated stats, current skill damage.
- Level-up: stat recalculation, full refill, aggregated "LEVEL UP" banner, white-gold beam and golden ring (visible to all players), sound hook (no audio yet).
- HUD: XP percentage, XP tooltip, MAX LEVEL, "points available" badge.
- Studio dev commands: Grant 100/1,000 XP, Gain 1 Level, Set Level 60/150/254/255, Reset Attributes, Reset Character Progression, Test Wave 10/50/150.
- Unit tests: Progression, CharacterStats, EnemyScaling, save schema v1→v2 migration (108 tests total).

### Changed (M6)
- Save schema v2: `bonusAttributePoints`, `bonusSkillPoints`, `skills` per character (still memory only).
- `EnemyService.OnRemoved` callbacks receive `{level, xpEligible, killer, typeId}`; `Spawn` takes `{level, xpEligible}` options.
- Max life/mana and regeneration now come from level and attributes; allocation keeps current health/mana, level-ups refill.
- Dev panel scrolls (capped height).
- M5 approved; M4 multiplayer, training-dummy and performance criteria remain unverified.

### Added (M5)
- Flame of Judgment (RMB): manually activated, auto-targeted divine beam on uniformly random enemies within 60 studs; 100% primary + 30% splash; golden marker, gathering light, sky beam, shockwave sized to the splash radius.
- `SkillResolver`: base skill definitions vs resolved runtime parameters (additional targets, √ area scaling, splash points / increased splash, damage hook, technical caps) – foundation for the planned Divine Runes.
- `BeamService` (pending strikes, cancelled on caster death / encounter reset), `SkillModifiers` (server-side modifier source), batched damage feedback.
- HUD: RMB slot with divine-light icon, hover tooltips with resolved values, skill-specific refusal messages ("No enemies in range", "Not enough mana").
- Dev panel: Flame of Judgment modifier test presets (Studio only).

### Changed (M5)
- Arena lighting: dusk light, brighter ambient, lighter fog, exposure compensation (owner feedback: too dark).
- `DamageDealt` is now one batched event per frame (also used by Holy Bolt); splash numbers are smaller.
- Skills gained a `cooldown` field; reuse time = max(cast time, cooldown).

### Added (M4)
- Server-simulated enemy system: data-only enemies (no Humanoids), one fixed-rate simulation loop, pure `EnemyBrain` state machine (Spawning, Idle, Chasing, Windup, Attacking, Recovery, Dead), spatial grids for separation and projectile hits.
- Lesser Demon (40 HP, 5–8 damage, telegraphed avoidable melee with a locked attack area).
- Enemy networking: reliable batched `EnemyEvents`, unreliable buffer-packed `EnemySnapshot` (chunked under the payload limit), `EnemySyncRequest` for late join / resync.
- Client `EnemyController`: pooled original low-poly demon models, snapshot interpolation, ground telegraphs, hit flash, health bars, spawn and death animations.
- Infernal Arena built from code (`ArenaService`): dark stone floor, summoning circle, low walls, lava moat, infernal crystals, four demonic portals, crimson lighting.
- Wave encounter (`WaveService`) with top-centre UI and wave banner; resets when all players are dead.
- Dev panel: Spawn Dummies, Spawn 25/50/100 Demons, Clear Enemies, Restart Encounter, Pause/Resume Waves, live performance readout.

### Changed (M4)
- **Holy Bolt mana cost 3 → 0.** Rule: LMB basic attacks never cost mana (unit-tested); mana checks remain for future mana-costing skills.
- `TargetRegistry` has a spatial grid; `ProjectileService` queries nearby targets instead of all targets.
- Training dummies are no longer spawned automatically (dev panel button or `AutoSpawn`).

### Added (M3)
- Holy Bolt (LMB, hold to cast): server-authoritative cast pipeline, central swept-collision projectile simulation, damage rolls with critical strikes.
- Damageable-target interface (`TargetRegistry`) and Studio-only training dummies.
- Client prediction with reconciliation, cast flash, impacts, crit bursts and damage numbers; character faces the aim while casting.
- HUD LMB slot: cooldown sweep, insufficient-mana/dead tint, refusal flash. Dev panel: Reset Dummies.

### Changed (M3)
- `InputController` now owns all raw input; `MovementController` reads keys from it (same chat-safe rules as the M2 fix).

### Fixed
- M1 bug: typing WASD in Roblox chat moved the character.

### Added
- M2: server-authoritative health, mana, regeneration, death and respawn (`CharacterService`, `ResourcePool`).
- M2: dark-fantasy HUD – health/mana orbs, six-slot hotbar, class and level, XP bar, death countdown.
- M2: Studio-only developer test panel.
- M1: fixed isometric camera with configurable pitch, yaw, FOV, zoom limits and smoothing; mouse-wheel zoom.
- M1: screen-relative WASD movement with normalized diagonals; jumping disabled; shift-lock disabled.
- M1: mouse ground aiming (`AimController.GetAimPoint`) and Studio-only developer aim marker.
- M1: `IsoMath` pure math module with unit tests.
- M0: project structure, Rojo configuration, toolchain configuration (Rokit, StyLua, Selene, Luau strict mode).
- M0: server and client bootstrap; in-memory `PlayerDataService`; versioned save schema v1 with migrations.
- M0: Lune unit test runner and SaveSchema tests; GitHub Actions CI.
- M0: documentation – GAME_DESIGN, TECHNICAL_DESIGN, ROADMAP, DEVELOPMENT, BALANCE, CLAUDE.md, README.
