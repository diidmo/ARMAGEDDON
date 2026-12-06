# ARMAGEDDON – Development Log

## Current status

- **Phase:** **1 – Core Prototype: approved for continued development (2026-12-06).** Completion report: `docs/PHASE1_REPORT.md`.
- **P2.1 – Item Foundation: approved (2026-12-06).** The owner's manual playtest passed all eight tested categories: Developer UI, Settings UI, Item Inspector, item progression, batch generation, validation, combat regression and Output. The 29 individual acceptance criteria were **not** reported one by one; they are covered by these eight categories only.
- **Audio fix after P2.1 (2026-12-06): Roblox default character sounds disabled** (footsteps and the other default character sounds bypassed the volume settings). Automated checks pass; **not yet tested in Studio** (see *Default character sounds – manual test*).
- **P2.2 – Inventory & Equipment: implemented 2026-12-06, awaiting the owner's Studio test.** Automated checks pass (380 tests, CI). **Claude has not run or seen the inventory UI or any gameplay integration in Studio** – nothing of it is manually verified. Checklist: *P2.2 acceptance criteria* below.
- **P2.2 blocking issue fixed (2026-12-06, not yet tested in Studio):** I (inventory) and O (settings) did nothing. Root cause and fix: *Fix during P2.2 – keyboard shortcuts I and O* below. P2.2 is **not approved yet**.
- **Next:** owner tests P2.2. **P2.3 (loot drops), crafting and later milestones must not start before manual approval.**
- **Phase 2 plan:** P2.1–P2.9 plus the separate Art Pass A1 (ROADMAP.md). The approved `ITEMIZATION_DESIGN.md` §1–§9 (T5–T0 unique and rune hierarchy) is preserved; §10 documents P2.1.
- **Design update 2026-12-06 – Wings / Celestial Ascension (docs only):** wings are a permanent, non-item character progression system (T5 Awakened → T0 Divine Wings, +0 to +9, gold + account-bound materials, never destroyed). Supersedes earlier random-drop / affix / tradable wing proposals. Design: `docs/WING_PROGRESSION_DESIGN.md`. Planned as its own Phase 2 milestone, not part of P2.1. Nothing implemented.
- **M10:** **lightly playtested by the player in Studio – "everything works well"; approved as part of Phase 1.** By owner decision the extensive benchmarks, memory/lifecycle profiling, multiplayer validation and production security testing are **postponed to the Alpha stage** and remain **outstanding (not performed, not passed)**. All performance tools, automated tests and security improvements stay in the project.
- **M9 and M9.1:** **functionally approved** (2026-12-06). The player reports that everything now works, including the previously failed Flame of Judgment, Infernal Imp, Boss Death, Victory and audio-mixing issues. All 28 audio assets are configured and load in Studio. Individual Audio Mixer and audio-diagnostics criteria were covered only by this general approval, not checked one by one.
- **M8:** **approved** – all 33 manual playtest categories passed. Owner change request at approval: replace the corner/portal summon locations with a circular formation around the boss with lava vortices (done in M9).
- **M7:** **approved** – the outstanding full dodge-direction test (criterion 2) **passed in the M8 test run – now verified**.
- **M0–M3, M5:** approved. **M6:** approved (XP eligibility verified in the M7 run).
- **M4:** functionally approved. Training dummies verified in the M7 run.
- **Still unverified (all milestones) – deferred to Alpha:** multiplayer behaviour, late join, every quantitative performance number (M4 criteria 17–18, M10 benchmarks B1–B18), the lifecycle/memory test (L1) and production security testing. The M9.1 base volumes remain preliminary starting values (approved by the player's general listening test, not measured).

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

### M9 – Summon redesign, VFX, audio and visual quality (2026-12-06)

All new numbers (formation, vortex timings, volumes, effect sizes, quality presets) are **[Preliminary]**.
- **Summon Legion redesign:** the Legion (6 Lesser Demons + 2 Infernal Imps) now appears in a **circle of radius 18 around the boss** (configurable, random rotation per summon), centred on the boss when the sequence starts; positions are fixed afterwards and computed by the server (`Util/BossMath.formationPositions`: inside the arena with a 6-stud edge margin, at least 6 studs from living players, at least 4 studs apart; invalid spots are relocated to the nearest valid candidate – other ring radii / nearby angles, then a wider spiral search – never clamped onto one edge point). Clients play a **lava vortex** per position (molten circle opens and swirls 0.8 s → eruption 0.2 s → demon rises 0.4 s → glow and embers fade 0.6 s). The enemy is spawned by the server **exactly at the eruption** (end of the buildup, `BossMath.summonTimeline`) with a new `EnemyService` `emergeTime` option so it finishes rising in 0.4 s; summons face the boss. Pending summons carry the boss token (`BossMath.takeDueSpawns`) and are dropped on boss death / reset; clients get a cancel message and clear vortices. Corner/portal spawning is removed for the Legion only (normal waves unchanged). XP ineligibility, the 24-summon cap, the global enemy cap and cleanup are unchanged.
- **Arena polish (static, server):** mixed floor materials (Slate / Basalt / Cobblestone), cobblestone border, wall spikes, glowing wall runes, cracked-lava bed under the moat, lava crust plates, crystals shifted to magenta-crimson (red stays reserved for attack telegraphs), contrast 0.12 → 0.16. Dimensions, spawns, collisions and the combat space are unchanged.
- **Arena animation (client, `EnvironmentController`):** pulsing lava, bright streams flowing along the moat, bubbles and small eruptions, pulsing cracks / runes / summoning circle, pulsing crystals and their existing lights, portal shimmer with a rotating swirl and floor glyph, ambient embers over the moat and slow ash over the arena. One throttled loop (20 Hz), no extra lights, no fluid simulation.
- **Combat VFX:** pooled projectile visuals and damage numbers; Holy Bolt white-hot core, golden glow/trail, holy sparks, cast and impact flashes (imp fireballs keep the orange-red fire style + embers); Flame of Judgment impact flash, capped lower-brightness light, pooled spark bursts (max 6 per frame), shockwave still at the exact splash radius; crit numbers pop; demon deaths add embers and ash; dodge afterimage streak (1–3) + dust bursts; level-up double ring + golden dust.
- **Boss VFX:** slam shockwave + rocks + rubble + embers + flash; cleave axe-slash arc sweeping in the attack direction; nova buildup rings contracting into the boss (lanes/gaps stay visible); phase pulse with a much stronger phase III pulse ("PHASE III — THE GATE BURNS", no invulnerability); boss death collapse eruptions, shockwave, scorch and fading embers (cosmetic; victory is the server state and never waits for it).
- **Audio assets (follow-up, 2026-12-06):** all 28 owner-supplied ids set in `Config/Audio`; startup preload with one Output summary of failed assets; pooled Sounds reserved for the real asset length; UIOpen hooked to opening the settings panel and the character panel.
- **Audio architecture (`Config/Audio`, `Util/AudioMath`, `AudioController`):** SoundGroups per category (Combat, Environment, UI, Music) with Master 80 / Music 40 / Combat 80 / Environment 40 / UI 60 %; pooled one-shots (24), positional 3D sounds, per-sound concurrency and minimum-interval limits (AoE throttling), ambience loops (lava, portals), normal/boss music with a 2 s crossfade on the encounter state, victory sting, player damage/death hooks, UI click. **All asset ids are empty** (none verified) → the game is silent until ids are filled in; empty ids are skipped without errors.
- **Settings panel (`SettingsController`):** gear button (top-right) or **O**; volume −/+ per category (10 % steps) and visual quality Low / Medium / High. Session-local (resets on rejoin).
- **Visual quality (`Config/Quality`, `Util/VisualQuality`, `VfxController`):** cosmetic only – particle counts, trails, afterimages, projectile lights, effect-light cap, environment animation, ambient particles, crit pop size. Telegraphs, FoJ markers, projectiles and other warnings are identical at every level; essential bursts never drop to zero.
- **Dev panel:** Summon Legion Near Wall / In Corner / x3, Boss Phase II (69%) / Phase III (29%), Visual Quality Low/Medium/High, Play All Audio Hooks, Play Effects Showcase (client-local commands never reach the server). Existing commands unchanged.
- **Documentation only:** Runes and the T5–T0 item tier system in `GAME_DESIGN.md` and the new `ITEMIZATION_DESIGN.md` (Phase 2+ design, nothing implemented).

### M9.1 – Audio fix and mixing (2026-12-06)

Owner playtest of M9 audio: 21/24 passed; FoJ, Imp and Boss Death / Victory audio poorly mixed or missing. All values below are **[Preliminary]**; nothing was listened to by Claude.

**Root causes found (code analysis, not a listening test):**
1. **Listener too far away.** Roblox's default listener is the camera, which sits 70–110 studs from the character (isometric camera). Positional sounds used `RollOffMinDistance` 10, so every positional sound (FoJ buildup/impact, imp fireball cast/impact, boss attacks, the old positional BossDeath) played at roughly 10–15 % of its volume. Not-positional sounds (crit, level-up) were unaffected – which matches the 21 passed / 3 failed pattern.
2. **Pool starvation.** One-shots kept their pooled Sound for the asset's real length (up to 8 s) while the per-sound throttle window was much shorter; frequent sounds (Holy Bolt impacts, demon attacks/deaths) filled all 24 slots first-come-first-served, and later sounds (FoJ, imp, BossDeath, Victory) were **silently skipped**.
3. **Victory buried.** Victory started in the same frame as BossDeath, during the 2 s music crossfade back to normal music, in the Music category (default 40 %) with no ducking. Note: a boss spawned with "Spawn Gatekeeper" never reaches the Victory state (Victory is set only in a real encounter) – test Victory with **Start Boss Encounter**.
- The FoJ buildup (`BeamCast`, per marker) and impact (`BeamImpact`) hooks were already independent and synchronised with the skill events; they were inaudible because of causes 1 and 2.

**Fixes / architecture changes:**
- **Listener at the character:** `AudioController` places the listener at the local character every frame (`SoundService:SetListener(CFrame)`), oriented like the camera so left/right still match the screen. **RollOff profiles** (`Config/Audio.RollOff`): Skill full volume ≤ 40 studs (fades to 200), Enemy ≤ 15 (fades to 120, distant enemies quieter), Boss ≤ 90 (fades to 320, audible across the arena). Spatial audio is kept.
- **Per-asset base volume** (`volume` in `Config/Audio.Sounds` / loops). Effective volume = **Master% × Category% × base × ducking** (`AudioMath.effectiveVolume`). Player settings (Master/Music/Combat/Environment/UI) unchanged.
- **Priorities** Critical / High / Normal / Low per sound. Pool slot choice (`AudioMath.chooseSlot`): Low may hold at most 8 of the 24 slots, Normal 18; when the pool is full, a sound interrupts a **strictly lower-priority** sound (lowest priority first, then the oldest) – Low can never interrupt High/Critical. Slots are freed as soon as the sound stops playing. Per-sound throttles kept. No Sounds created per play.
- **BossDeath / PlayerDeath / Victory / BossIntro / PhaseTransition are 2D** (always clearly audible).
- **Ducking** (`Config/Audio.Ducking`, `AudioMath` ducker): Victory lowers music to 25 %, ambience 40 %, Low one-shots 40 %, fade-in 0.15 s, restore 0.8 s; BossDeath, PlayerDeath, BossIntro and PhaseTransition have milder rules. Overlapping ducks use the lowest multiplier (never compound); finished ducks are removed; the encounter reset clears all ducking. Player settings are never modified; mute (0 %) always wins.
- **BossDeath → Victory separation:** the Victory sting starts 1.2 s after BossDeath (`VictoryAfterBossDeath`, client-side only – the server's victory is not delayed; works in either message order). A sting still waiting when the encounter resets is cancelled.
- **Studio Audio Mixer** (dev panel → "Audio Mixer"): all 28 assets with id, loaded status, category, base volume −/+ (0.05), effective volume, playback status, Play / Stop / Solo; Stop All Previews, Mute Music / Ambience (temporary), Clear Solo, Reset Mix Defaults, Print Mix Config. Session-local; not built outside Studio.
- **Studio audio debug** (dev panel): "Audio Debug: Toggle Live Log" (rate-limited live lines: sound, source script, started / rejection reason, effective volume) and "Audio Debug: Print Recent + Counters" (last events incl. interrupted / completed, plus counters). Reasons: MissingAsset, NotLoaded, Muted, RateLimited, ConcurrencyLimited, InvalidPosition, PoolUnavailable, EncounterCleanup. Bounded log (200 events).
- No asset ids, combat mechanics, progression, skills or boss balance changed.

### M10 – Performance, security and multiplayer validation (2026-12-06)

Nothing below was measured or played by Claude; all performance numbers must come from the owner's Studio runs. Technical values are **[Preliminary]**.
- **Baseline review** of simulation, spatial queries, separation, projectiles, TargetRegistry, skill resolution, FoJ targeting/splash, replication, interpolation, pooling (models, projectiles, damage numbers, VFX, audio), environment animation, boss attacks/summons, HUD, remote traffic, allocation and lifetimes – findings and expected bottlenecks in `TECHNICAL_DESIGN.md` §3 "Performance, security and multiplayer validation (M10)".
- **Fixed (verified by code inspection and a unit test of the same pattern):** a projectile hit that ended the boss encounter (Holy Bolt kills the Gatekeeper while Infernal Nova projectiles fly) removed enemy projectiles in the middle of the projectile loop – projectiles could be skipped or processed twice and the loop could index a removed entry (server error). `ProjectileService` now uses `Util/LiveList` (mark, then compact after the loop; each projectile ends exactly once). No gameplay rule changed.
- **Bounded cosmetic traffic:** damage numbers are sent at most 80 per frame (the rest follow), at most 400 wait, overflow is dropped and counted (`Util/BoundedQueue`, `Config/Combat`). Damage itself is unaffected.
- **Remote hardening:** skill and attribute ids longer than 32 characters are rejected before any lookup (`Util/RemoteGuard`); full audit table in `TECHNICAL_DESIGN.md` §5.
- **Movement validation:** non-finite positions corrected at once; vertical rule (sustained flying > 9 studs above the floor for 0.5 s, or > 12 studs below it, corrected); limitations documented.
- **Studio profiler:** Performance Panel and Performance Report (dev panel) – client FPS (now / average), frame-time p50/p95/p99/max, 1 % low, enemies, projectiles, VFX, damage numbers, audio voices, pools, server enemy-tick mean/p95/p99/max, measured tick rate, neighbour-query time, projectile step time, snapshot KB/s, reliable message rates, damage-number rate/drops, client and server memory, Lua heap and instance counts. Values are labelled MEASURED (game code) or ENGINE (Roblox Stats).
- **Studio benchmarks:** Type (Demons / Imps / Mixed) × Count (50 / 100 / 200 / 400) × Combat (None / FoJ +5 targets / FoJ +300 % area) × Window (30 / 60 s), 5 s warm-up, deterministic positions (seed), constant load (refill), auto-cast, Boss Summons scenario, printed server + client reports with the test conditions. No XP, no progression changes.
- **Lifecycle test:** 6 cycles of enemy group → combat → boss → phase II/III summons → reset, counters sampled after each cycle on server and client, growth verdict per counter (first cycle = warm-up).
- **Automated tests:** Security, Lifecycle and Performance specs (36 new tests).
- **Documentation:** Phase 1 completion report (`docs/PHASE1_REPORT.md`), future economy security requirements (`TECHNICAL_DESIGN.md` §5), network budget estimates (§6), multiplayer test plan and profiling instructions below.

### P2.1 – Item Foundation, UI design system, dashboard and settings (2026-12-06)

Implemented by Claude; **not played or viewed in Studio by Claude.** All values **[Preliminary]**.
- **Item data:** 40 bases, 22 equipment types, 12 categories with prefix/suffix capacities, 35 affix families with 170 tiers (T5–T1), stat definitions for six damage types (Physical, Fire, Cold, Lightning, Holy, Chaos), ailments (Poison as an ailment), defences without Energy Shield or Physical Resistance, resistance cap 75 %, one unique fixture (Dawnbreaker). Ten equipment slots plus the separate Wings panel slot (never an item).
- **Pure item logic (`Shared/Items`):** database validation, seeded RNG, instance ids, weighted generation, local calculation (base → quality → flat → increased/reduced → more/less), requirements, validation with problem codes, versioned serialization with migrations (no reroll on load), tooltip view, rare names, batch statistics, equipment slot rules, stat aggregation sources (Base, Attributes, Items, Runes, Passives, Wings, Effects – not connected to combat).
- **Server:** `ItemService` (item database + server-only generation API; every result validated), `ItemDevService` (Studio-only `ItemInspect` RemoteFunction, strict request validation, rate limit, batch cooldown, preview items with origin `Dev`, never granted).
- **UI design system:** `Config/UITheme` tokens, `Util/UIMath`, `Client/UI/UIKit` components (buttons, toggles, sliders, number inputs, dropdowns, segmented controls, collapsible sections, tooltips, windows with drag/minimize/close, toasts, auto-scale).
- **Developer dashboard (rewritten, Studio only):** F4 or the DEV button; 8 tabs (Character & Progression, Combat & Skills, Enemies & Encounters, Boss Testing, Items & Equipment, Audio Mixer, Performance & Benchmarks, Diagnostics), search, sections, commands with argument dropdowns/number inputs (SetLevel 1–255, TestWave 1–255, Boss HP, FoJ preset, benchmark options, quality), status bar. Audio Mixer and Item Inspector are panels inside it. Server validates every command argument (`DevCommands.check`).
- **Settings (rewritten):** O or the gear button; General / Graphics / Audio / Controls / Interface; camera distance slider, wheel-zoom toggle, quality preset, volume sliders with %, damage-number and splash-number toggles, read-only controls, Reset to Defaults. Only working settings are shown; values are session-only.
- **Automated tests:** 63 new (ItemDefinitions, ItemGeneration, ItemCalc, ItemSerialization, DevTools, UIMath) – 300 total. Local smoke run of 1,000 generated items at item level 255: 0 invalid items, 0 out-of-range rolls, 0 duplicate groups, 0 round-trip failures (script run, not a registered test).
- **Docs:** ITEMIZATION_DESIGN §10–§11, GAME_DESIGN (damage types, defences, rarities, slots), TECHNICAL_DESIGN (item architecture, UI system, remote audit), BALANCE (Items, Settings), ROADMAP (P2.1–P2.9, Art Pass A1), new ART_DIRECTION.md.

### Fix after P2.1 – Roblox default character sounds (2026-12-06)

- **Cause (code inspection, not measured):** the audible footsteps come from Roblox's default **RbxCharacterSounds** LocalScript, which the engine inserts into every player's PlayerScripts. On each client it creates Sounds inside every character's HumanoidRootPart (Running = footsteps, plus Jumping, Landing, FreeFalling, Climbing, Swimming, Splash, GettingUp, Died) for the local **and** remote characters. They are not in ARMAGEDDON's SoundGroups, so the volume settings never affected them.
- **Fix:** an empty LocalScript named `RbxCharacterSounds` in StarterPlayerScripts (`src/player/RbxCharacterSounds.client.luau`, mapped in `default.project.json`) replaces the default script for every client – the same override pattern as the existing empty `Health` script. Because PlayerScripts are copied to each player when they join, it also covers players joining later, and because sounds are created per character by that script, death and respawn cannot bring them back.
- **Safety net:** `CharacterSoundController` (client) watches every character (local and remote, existing, joining and respawned) and destroys any Sound directly under HumanoidRootPart/Head with one of the default names (`Config/Audio.DefaultCharacterSounds`). In Studio it warns once if it ever has to remove one (that would mean the override is missing).
- **Unchanged:** no replacement footsteps; movement, animations (the default Animate script is untouched), dodge, combat, music, ambience and every ARMAGEDDON sound (AudioController never parents sounds to characters).
- **Audit of other default sounds:** see *Known issues* (P2.1 audio audit).
- **Automated tests:** 3 new Audio tests (default sound list, name/parent matching that cannot hit custom sounds, project mapping and empty override) – 303 total.

### P2.2 – Inventory & Equipment (2026-12-06)

Implemented by Claude; **not played or viewed in Studio by Claude.** All values **[Preliminary]**. Design: ITEMIZATION_DESIGN §12; architecture: TECHNICAL_DESIGN → Inventory and equipment (P2.2); formulas: BALANCE → Inventory & equipment.
- **Inventory / equipment core (pure, Lune-tested):** 60-slot container, atomic `Loadout` transactions (equip, unequip, move, swap, sort) with ownership invariants and a revision counter; requirements via least-fixed-point active set; weapon rules (two-hand, Bow + Quiver, Shield/Focus, dual wield without bonuses); ring rule (empty ring slot, else Ring 1); deterministic sort.
- **Server:** `InventoryService` (per-player state from the session save, global owner registry, `InventoryRequest` pipeline with rate limit / shape / sequence / revision / item-id / alive checks, `InventorySync` full + delta + result messages, session save after every change, stats provider for CharacterService); `InventoryDevService` (Studio-only tools). `CharacterService` applies equipment stats and publishes bonus attributes / reserved stats; `MovementService` validates with the per-player movement-speed multiplier (1.5 s grace after a decrease).
- **Stats (functional subset):** life, mana, regeneration, Str/Dex/Int/all attributes, spell damage, Holy damage, crit chance, crit multiplier, cast speed (cast time only), movement speed. Resistances display only (cap 75 %). Everything else reserved.
- **Save:** schema v3 with migration from v2; validation and quarantine (invalid, preview, duplicate items); never rerolls. Session only.
- **Client:** `InventoryController` (I): equipment silhouette + Wings placeholder, 6 × 10 grid, rarity borders, category glyph icons, search, category filter, Sort, capacity, character summary, drag-and-drop with valid/invalid highlights, right-click equip/unequip, notices, tooltips (red unmet requirements), Alt advanced info, Shift comparison (both rings; two-hander + displaced off-hand). Character panel shows base + bonus attributes, new stats, resistances, reserved stats, crit and cooldown per skill. `InputController` pointer blockers prevent casts and camera zoom over the inventory.
- **Automated tests:** 77 new (Inventory 11, Equipment 22, InventorySave 9, EquipmentStats 12, InventoryRequest 7, DevLoadouts 4, InventoryView 9, InventorySecurity 3) – 380 total. One existing test changed: the SaveSchema v1→v2 test now expects `CURRENT_VERSION` because the migration chain continues to v3.

### Fix during P2.2 – keyboard shortcuts I and O (2026-12-06)

- **Symptom (owner report):** pressing I (inventory) or O (settings, since P2.1) did nothing; no visible response.
- **Root cause (code inspection – Claude could not reproduce in Studio):** every UI toggle listened with `UserInputService.InputBegan` and returned early when `gameProcessed` was true. Roblox's default **PlayerModule camera script binds I and O (zoom in/out, plus the arrow keys) with ContextActionService** (`RbxCameraKeypress`). Keys handled by a ContextActionService action reach `InputBegan` with `gameProcessed = true`, so the Settings and Inventory listeners never saw them. C and F4 are not bound by Roblox, which is why the character sheet and dashboard worked. The bug was latent since Settings got the O key (P2.1) and reappeared with the same pattern for I. ARMAGEDDON's custom (Scriptable) camera never used Roblox's I/O zoom.
- **Fix (architecture, no duplicate listeners):** one shortcut path. `Config/Hotkeys` lists the UI shortcuts (I, O, C, F4); `InputController.BindHotkey(id, callback)` binds each with **ContextActionService at priority 3000** (above the default camera's 2000) and runs the callback once per press; presses while a TextBox or the chat bar has focus are passed on (typing never opens windows). Inventory, Settings, Character panel and Dashboard all use it; their old `InputBegan` toggle listeners were removed. Combat input (mouse buttons, Space via `OnKeyPressed`), chat and the Esc / Shift / Alt handling are unchanged.
- **Bootstrap hardening:** the client bootstrap now requires, initialises and starts each controller inside `xpcall`; a failing controller is warned about, recorded and skipped while the others still start (before, one error silently stopped every later controller and its shortcuts).
- **Studio diagnostics:** F4 → *Diagnostics* → **Input & Controllers**: live status of every controller (started / failed phase + error), every hotkey (bound, presses received, last decision: handled / ignored while typing / callback error) and other ContextActionService bindings on hotkey keys (expected: `RbxCameraKeypress` on I and O). Every hotkey press prints one Output line in Studio (`[Input] I → Inventory: handled`), and a summary line appears ~3 s after start (`[InputDiagnostics] …`).
- **HUD:** a clickable **INVENTORY [I]** button at the top right (left of the settings gear).
- **Automated tests:** new `Hotkeys` spec (7 tests): configured keys and priority, press/typing/release decisions, conflict detection (camera on I/O, never our own actions), every hotkey bound via `BindHotkey`, regression guard that no controller reads a toggle key directly, bootstrap isolation, Settings controls list – 387 total.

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
| 2026-12-06 | M8 boss encounter in Studio | Owner | **Passed – all 33 categories. Approved.** Change request: circular summon formation with lava vortices (M9). |
| 2026-12-06 | M7 outstanding dodge-direction test (repeated in the M8 run) | Owner | **Passed** – M7 criterion 2 verified |
| 2026-12-06 | M9: StyLua, Selene, Lune (+ Summon, Audio, VisualEffects specs), `rojo build` | GitHub Actions CI | **Passed** – 177 tests (150 previous + 27 new), 0 lint errors/warnings, place builds (first run: formatting and one Selene `manual_table_clone` warning, fixed; tests and build passed on the first run) |
| 2026-12-06 | M9 audio ids (28 owner-supplied assets): StyLua, Selene, Lune, `rojo build` | GitHub Actions CI | **Passed** – 179 tests (177 + 2 new audio-id tests), 0 lint warnings, place builds (first run) |
| 2026-12-06 | M9 in Studio (visuals + audio) | Owner | **Visuals approved. Audio 21/24 passed** – all 28 assets load, no red errors; failed: Flame of Judgment audio, Infernal Imp audio, Boss Death + Victory audio (fixed in M9.1) |
| 2026-12-06 | M9.1: StyLua, Selene, Lune (+ AudioMix spec), `rojo build` | GitHub Actions CI | **Passed** – 201 tests (179 previous + 22 new AudioMix tests), 0 lint errors/warnings, place builds (earlier runs: formatting, one unused variable, and one wrong test expectation – eviction now picks the lowest priority first, then the oldest) |
| 2026-12-06 | M9.1 audio retest in Studio | Owner (player) | **Passed – M9 and M9.1 functionally approved.** Player reports everything works; FoJ, Imp, Boss Death, Victory and mixing issues resolved. Mixer/diagnostics criteria covered only by this general approval. |
| 2026-12-06 | M10: StyLua, Selene, Lune (+ Security, Lifecycle, Performance specs), `rojo build` | GitHub Actions CI | **Passed** – 237 tests (201 previous + 36 new: Security 15, Lifecycle 12, Performance 9), 0 lint errors/warnings, place builds (first run: formatting and one wrong test expectation in the new growth-verdict test, fixed) |
| 2026-12-06 | M10 light playtest in Studio | Owner (player) | **Passed (light playtest)** – "everything works well". Phase 1 approved for continued development. Individual M10 criteria were not checked one by one. |
| – | M10 benchmarks B1–B18, lifecycle test L1, multiplayer (2 and 4 players), production security testing | Owner | **Not performed – postponed to the Alpha stage (owner decision 2026-12-06)** |
| 2026-12-06 | P2.1: StyLua, Selene, Lune (+ ItemDefinitions, ItemGeneration, ItemCalc, ItemSerialization, DevTools, UIMath specs), `rojo build` | GitHub Actions CI | **Passed** – 300 tests (237 previous + 63 new), place builds (one earlier run failed on Selene: string requires flagged and one unused variable, fixed) |
| 2026-12-06 | P2.1 manual playtest in Studio | Owner (player) | **Passed – P2.1 approved.** Eight tested categories passed: Developer UI, Settings UI, Item Inspector, item progression, batch generation, validation, combat regression, Output. The 29 individual acceptance criteria were not reported one by one. |
| 2026-12-06 | Default character sound fix: StyLua, Selene, Lune (+3 Audio tests), `rojo build` | GitHub Actions CI | **Passed** – 303 tests (300 previous + 3 new), 0 lint errors, place builds (first run) |
| – | Default character sounds silent in Studio (footsteps, jump/land, death, respawn, second player) | Owner | **Not yet tested** |
| 2026-12-06 | P2.2: StyLua, Selene, Lune (+ Inventory, Equipment, InventorySave, EquipmentStats, InventoryRequest, DevLoadouts, InventoryView, InventorySecurity specs), `rojo build`, Luau parse check of all sources | Local + GitHub Actions CI | **Passed** – 380 tests (303 previous + 77 new), place builds (first CI run: two Selene warnings – a shadowed variable and an unused constant – fixed) |
| – | P2.2 inventory UI and gameplay integration in Studio | Owner | **Failed: I and O did nothing** (owner report) → keyboard fix below |
| 2026-12-06 | Keyboard shortcut fix: StyLua, Selene, Lune (+ Hotkeys spec), `rojo build`, Luau parse check | Local + GitHub Actions CI | **Passed** – 387 tests (380 previous + 7 new), place builds |
| – | Shortcuts I / O / C / F4, HUD Inventory button, diagnostics panel in Studio | Owner | **Not yet tested** |

## Known issues

- P2.2: items are session-only (no DataStore) and only obtainable through Studio dev tools until P2.3. Placeholder glyph icons. Resistances have no mitigation; reserved modifiers have no effect. One inventory request in flight at a time (no optimistic client prediction). PC mouse/keyboard only. Inventory-item requirement colours use the current totals (including bonuses from equipped items); the server's fixed-point check is authoritative.

- Studio shows `ContentId: rbxassetid://203785492 failed due to: Asset type does not match requested type` (x2). No project code loads assets, so this comes from Studio or a plugin, not ARMAGEDDON. Harmless; ignored unless it starts affecting the game.
- M1: default Roblox keyboard controls are disabled, so mobile/gamepad movement does not work yet (PC-only for Phase 1; InputController abstraction comes with skills in M3).
- M1: WalkSpeed is applied on the client. The server validates movement with a tolerant budget model (M7) plus vertical / non-finite checks (M10); it is not exploit-proof (client network ownership).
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
- M6: the level-up sound plays nothing until `Config/Audio.Sounds.LevelUp.id` is set (moved from `Config/HUD` in M9).
- M6: dev "Set Level" commands reset allocated attributes (keeps earned = allocated + unspent exact) and do not show the level-up banner when lowering the level.
- M6: the client also receives the enemy level in spawn messages but does not display it per enemy yet (the encounter panel shows the wave's monster level).
- M7: movement validation is a **foundation**, not an anti-cheat. It is tuned to avoid false positives: it allows 1.5× walk speed, absorbs 0.75 s lag bursts and only corrects clearly impossible movement (debt beyond 9 studs). Small speed boosts (< 1.5×), vertical movement (flying, the floor is flat and jumping is disabled), noclip through thin walls shorter than the 3-stud tunnel check, and exploits by a modified client that also fakes its network timing are **not** caught. Full hardening is M10.
- M7: the dodge is client-predicted. With latency the server's dash start is slightly behind the predicted start; the client reconciles only the travel distance (shortened when the server's sweep stops more than 2 studs earlier), so a small positional difference can remain and is replicated normally afterwards.
- M7: dashes pass through enemies, training dummies and other players, but not through walls or out of the arena. A dash that ends inside a demon simply leaves the player overlapping it (enemies are data, not physical).
- M7: imps aim at the player's position at the end of the wind-up (no leading). Projectiles fly straight, no homing; they hit any living player in their path (not only the target).
- M7: imp projectiles hit at the player's centre with a 1.2-stud body radius on the horizontal plane (flat arena); visual and server hit can differ by a fraction of a stud at the edge.
- M7: imps can shoot over/through other demons (no line-of-sight check against enemies); arena walls stop projectiles.
- M7: dodge and imp sound hooks exist since M9 but play nothing until asset ids are set. No i-frames by design; future modifiers (distance, recovery, charges, duration) exist only as resolver hooks.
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
- M8: boss sound and music hooks exist since M9 but play nothing until asset ids are set. The boss model is placeholder low-poly parts.
- M9: audio asset ids are set (owner-supplied) but their permissions and playback are **not verified** by Claude; the startup `[Audio] assets loaded` line in Output names any asset that fails. See "Audio assets".
- M9: ambience loops (lava, portals) play as 2D background loops at a constant level (not positional).
- M9: summon formation positions avoid the arena edge, living players and each other; there are no in-arena obstacles yet, so the optional `isBlocked` world check is not used by the server (unit-tested only). Positions are chosen once – a player who walks onto a vortex afterwards is not pushed away (the eruption deals no damage).
- M9: if the Legion cannot fit (for example the summon cap is reached), fewer vortices appear; positions that cannot be placed at all are skipped rather than stacked.
- M9: "Summon Legion Near Wall / In Corner" teleports the boss on the server (dev only); the boss model glides to the new place over the interpolation delay.
- M9: lava streams, bubbles, embers and ash are client-only and start about one second after the arena loads. Changing the quality preset rebuilds the streams at once.
- M9: particle effects use only the engine-bundled particle textures (sparkles, fire, smoke); the look is still placeholder-level compared with authored art.
- M9: settings are session-local (no DataStore in Phase 1) and reset on rejoin.
- M9.1: the pool holds 24 simultaneous one-shots; when it is full, a sound with no lower-priority sound to interrupt is skipped (`PoolUnavailable` in the audio debug log). One-shots longer than 8 s (`MaxOneShotSeconds`) are cut off.
- M9.1: base volumes, priorities, rolloff distances and duck amounts are **preliminary starting values, not a listened-to or balanced mix**. Use the Studio Audio Mixer, then copy "Print Mix Config" values into `Config/Audio`.
- M9.1: Victory requires a real encounter (Start Boss Encounter or wave 10); a boss spawned with "Spawn Gatekeeper" has no Victory state, so no Victory sound.
- M9.1: the listener follows the local character; sounds near the camera but far from the character (rare in this camera setup) are quieter than before.
- M9.1: Audio Mixer changes are session-local and are lost when the play session stops.
- M10: no performance numbers exist yet – the profiler and benchmarks are ready, the owner's Studio runs are pending. Studio Play Solo runs server and client in one process, so memory and frame times include both; final numbers need a published test place or a Team Test.
- M10: benchmarks pause waves and restart the normal wave flow from wave 1 afterwards (also if waves were paused before the benchmark). The benchmark player is invulnerable only while a benchmark runs.
- M10: auto-cast Flame of Judgment during benchmarks shares the player's server cooldown; pressing E yourself during a benchmark may show a cooldown refusal.
- M10: the lifecycle test cannot force garbage collection (Roblox does not allow it), so Lua heap / memory verdicts can show "Growing" from GC timing; repeat with more cycles before calling it a leak. Enemy, projectile, beam and summon counters must return to 0 – those are exact.
- M10: neighbour-query timing adds two clock reads per enemy per tick in Studio; production is unaffected.
- M10: the projectile raycast filter is rebuilt every frame while projectiles exist (small allocation; technical debt). Transient effect bursts are created and destroyed rather than pooled (candidate if benchmarks show GC spikes).
- M10: movement validation tolerates speed up to 1.5× walk speed, short teleports within the slack and brief airborne moments; a client still controls its own character physics. Not exploit-proof.
- M10: multiplayer, late join and leaving during combat have never been tested (no multi-client Studio run yet) – see the multiplayer test plan.
- M9: no FPS or memory measurements were taken for the new effects; Low/Medium/High only reduce cosmetic work, the actual performance gain is unmeasured.
- Tools cannot be run inside Claude's cloud container; Claude relies on CI for automated checks.
- P2.1: items have no gameplay effect yet – no inventory, equipping, drops, crafting or item persistence (P2.2+). Stat aggregation exists but is not connected to combat.
- P2.1: many item stats are "Reserved" (defined and shown, no combat effect yet: e.g. armour, evasion, block, resistances, crit, accuracy, leech, ailments).
- P2.1: only one unique (Dawnbreaker fixture) and no unique mechanics; item icons and models are empty placeholders (no asset ids invented).
- P2.1: all item numbers (weights, ranges, capacities, requirement factor 0.6) are first-pass values, not tuned in play.
- P2.1: settings are session-only (reset on rejoin; no saved data yet). Key rebinding, UI scale, language and colour-blind options are not shown because they don't exist yet.
- P2.1: the redesigned developer dashboard and settings window were built without being viewed in Studio by Claude; layout issues at unusual window sizes are possible.
- P2.1: Selene runs only in CI (the Roblox standard library cannot be downloaded in Claude's environment).
- P2.1 audio audit – other default Roblox sounds that bypass our volume settings: (a) the default character sounds (RbxCharacterSounds) – **now disabled**; (b) Roblox's own menu/CoreGui sounds (Escape menu, notifications) – controlled by Roblox's client settings, not by the game; (c) voice chat – only if enabled in Game Settings (it is not used); (d) Explosion, Tool and emote sounds – not used by ARMAGEDDON (no Explosion or Tool instances; the default Animate script plays no sounds). All of ARMAGEDDON's own sounds are created by AudioController in our SoundGroups.
- Fix after P2.1: if Roblox changes how the default character sound script is installed, the override may stop working; the safety net then removes the sounds and warns once in Studio.

## P2.2 acceptance criteria

**Status: not yet tested in Studio.** Start Rojo (`rojo serve C:\Users\<you>\Documents\GitHub\ARMAGEDDON`), connect the Studio plugin, press Play and keep the Output window open. Grant test items with **F4 → Items & Equipment → Inventory & Equipment** (Studio only).

**Startup and regression**
1. No red errors in Output; InventoryService and InventoryDevService start. Phase 1 gameplay unchanged (movement, Holy Bolt, Flame of Judgment, dodge, waves, boss, level-ups, audio). No footstep sounds return.
2. F4 dashboard, O settings, C character panel, Audio Mixer, Performance panel and Item Inspector still work. Chat still works and typing never opens the inventory.

**Keyboard shortcuts and diagnostics (fix during P2.2)**
2a. **I** opens/closes the inventory, **O** the settings, **C** the character sheet, **F4** the dashboard. Each press prints `[Input] <key> → <id>: handled` in Output (Studio).
2b. Typing an "i", "o" or "c" in the chat or in the dashboard search box opens nothing (Output shows "ignored – a text box or the chat bar has keyboard focus", or nothing at all).
2c. The **INVENTORY [I]** button at the top right (left of the gear) opens and closes the inventory.
2d. F4 → Diagnostics → *Input & Controllers*: every controller "started", every hotkey "bound"; I and O listed as also bound by `RbxCameraKeypress`. ~3 s after Play, Output shows `[InputDiagnostics] 4 hotkeys bound; 0 controller failure(s); …`.
2e. Holy Bolt (left mouse), Flame of Judgment (right mouse), dodge (Space), movement and chat still work.

**Inventory window (I)**
3. I opens and closes the window (also the × button and Esc); Esc still opens Roblox's menu as usual. The window can be dragged by its title bar.
4. Left: character summary, silhouette with 10 slots and a non-interactive "Wings (soon)" placeholder. Right: 6 × 10 grid, search box, category filter, Sort, capacity "x / 60".
5. *Grant Starter Set* → 10 items appear in the first free slots with grey (Normal) / blue (Magic) borders and category icons; capacity updates. Repeat → new items with new ids (*Print Inventory*).
6. Hover shows a tooltip next to the cursor that stays on screen near the screen edges: name, base, rarity, properties, item level, requirements, modifiers with dividers.
7. Hold **Alt**: prefix/suffix, tier, value, range, scope, tags and status appear; reserved modifiers are grey with ◇.
8. Hold **Shift** over an inventory item: side-by-side comparison with the equipped item(s), green/red differences. A ring shows two panels (Ring 1, Ring 2). A two-hander with a focus equipped compares against both. **Shift + Alt** together works.

**Equipping**
9. Right-click an inventory item → it moves into its slot; right-click the equipped item → back to the inventory. **Right-click never casts Flame of Judgment** and left-click never casts Holy Bolt while over the window; the mouse wheel over the window does not zoom.
10. Drag an item: the slot stays visible (faded), a ghost follows the cursor, valid targets highlight green, invalid red. Release on a valid slot → moved/equipped/swapped; release outside → nothing changes.
11. Ring with both ring slots full (right-click) → replaces Ring 1; drag onto Ring 2 replaces Ring 2. Drag Ring 1 onto Ring 2 → swap.
12. Two-hander (e.g. staff from *Generate + Grant*) while a focus is equipped → focus returns to the inventory. Shield/Focus with a one-hander OK; quiver only with a bow; dual-wield two one-handers (drag to Off Hand) OK.
13. *Grant High-Level* at level 1: requirements in red; equipping is refused with a short notice ("Required Level 68", "Requires 140 Strength"). Use dev SetLevel 255 and enough attributes → equipping works.
14. Fill the inventory (*Fill Inventory*), then try to unequip or equip something that displaces an item → "Inventory full", nothing changes.
15. *Sort* orders items by category → rarity → item level → name; search ("life", "ring", "magic") and the category filter only dim items, never move them.

**Stats**
16. *Grant Caster Set* and equip it: C panel shows bonus attributes in green "(+N)", higher maximum life/mana, spell damage, crit chance/multiplier, cast speed, movement speed; Holy Bolt / Flame of Judgment damage in the Skills section rises; FoJ cooldown unchanged.
17. Boots with movement speed make the character visibly faster; unequipping them returns to normal speed without rubber-banding.
18. Equip/unequip repeatedly: stats return exactly to the previous values (no accumulation). Current life/mana are not refilled by equipping; level-up still refills.
19. Resistances appear in the C panel (capped at 75 %) with the note that they do not reduce damage yet; reserved stats listed as "Reserved (no effect yet)".

**Robustness**
20. Die with items equipped: items stay; equipment changes while dead show "Cannot change equipment while dead"; after respawn stats are the same as before death.
21. Close the window or die while dragging → the drag is cancelled, no item is lost.
22. *Validate Ownership* → "Ownership invariants OK"; *Save Round Trip* → OK; *Print Stat Contrib.* lists the equipped items' global modifiers.
23. No item is ever duplicated or vanishes during fast clicking/dragging (spam right-click on one item).

**Deferred (not part of P2.2 approval):** multiplayer, persistence across sessions, performance measurements, production security testing.

## Default character sounds – manual test (fix after P2.1)

**Status: not yet tested.** Play in Studio and check:
1. Walking and running produce **no footstep sound**, at any volume setting.
2. No default sounds when dodging (Space), dying or respawning (no default "death" voice); the custom dodge sound still plays.
3. After death and respawn, walking is still silent.
4. With a local 2-player server (Test → Clients and Servers), the other player's character is silent too, also when it joins after you.
5. Holy Bolt, Flame of Judgment, enemies, boss, music and ambience sound as before, and the volume sliders still control them.
6. Movement and walking/idle animations are unchanged.
7. Output shows no new errors and **no** warning "Removed a default character sound" (that warning would mean the override script is missing).

## P2.1 acceptance criteria

**Status: P2.1 approved 2026-12-06 on the basis of eight tested categories (Developer UI, Settings UI, Item Inspector, item progression, batch generation, validation, combat regression, Output). The individual criteria below were not reported one by one.** Start Rojo (`rojo serve C:\Users\<you>\Documents\GitHub\ARMAGEDDON`), connect the Studio plugin, press Play. Watch the Output window throughout.

**Startup**
1. Output shows the normal bootstrap messages and **no red errors**; ItemService and ItemDevService start (an invalid item database would stop with a clear error).
2. Phase 1 gameplay is unchanged: movement, Holy Bolt, Flame of Judgment, dodge, waves, boss, level-ups, audio.

**Developer dashboard (F4 or the DEV button, top-left)**
3. The dashboard opens and closes with F4, the DEV button and the close button; minimize collapses it; it can be dragged by the title bar.
4. All 8 tabs are listed; clicking each shows its sections; sections collapse/expand.
5. Search filters commands across tabs (e.g. type "boss").
6. Argument commands work: SetLevel with the number input and preset chips (e.g. 60, 255), TestWave (e.g. 10), Boss HP dropdown, FoJ preset, benchmark options, Quality.
7. Tooltips appear on hover; every command shows a feedback toast (success or reason).
8. The status bar shows live FPS and stats.
9. Clicking on the dashboard never casts Holy Bolt / Flame of Judgment.
10. Audio Mixer tab: rows, Play/Stop/Solo and volume buttons work as before.

**Item Inspector (dashboard → Items & Equipment)**
11. Item level presets 1/20/40/60/100/150/200/255 set the level; rarity, category, base, unique and quality dropdowns work.
12. **Generate Item** shows a preview card coloured by rarity (Normal grey, Magic blue, Rare yellow, Unique orange) with name, base, item level, requirements, implicits, prefixes, suffixes and computed stats (damage, APS, crit, DPS or armour/evasion/block).
13. At item level 1 only low bases and T5 (some T4) affixes appear; at 255 all tiers can appear; no affix ever shows T0.
14. A Normal item has no affixes; Magic has 1–2; Rare has 3 or more and never more prefixes/suffixes than the category allows; Unique shows Dawnbreaker.
15. **Generate Another** repeats the request with a new roll.
16. **Inspect Item** shows tiers, roll ranges, groups and ids.
17. **Validate Item** reports the item as valid.
18. **Serialize Round Trip** reports success (identical after reload).
19. **Generate 100** and **Generate 1,000** show summary statistics; the Output is **not** flooded (no line per item). **Print Statistics** prints the summary once; **Print Item Data** prints one item's text and data.
20. **Clear Preview** clears the card.
21. Preview items never appear anywhere else and give no stats (there is no inventory yet).

**Settings (O or the gear button, top-right)**
22. The window opens/closes with O, the gear button and Close; five categories switch correctly.
23. Audio: volume sliders show %, change volume immediately (play a sound/fight to hear it).
24. Graphics: quality preset Low/Medium/High changes visual effects as before.
25. General/Interface: camera distance slider changes the zoom distance; turning off wheel zoom disables the mouse wheel; turning off damage numbers hides them; turning off splash numbers hides only splash numbers.
26. Controls shows the key list (read-only).
27. **Reset to Defaults** restores all values.
28. The layout scales sensibly at different Studio window sizes (no clipped text or overlapping controls).

**Production safety (code review only, cannot be tested in Studio)**
29. Neither `DevRemotes`, `DevCommand` nor `ItemInspect` exist outside Studio; there is no production item-generation remote.

## M10 acceptance criteria

Status 2026-12-06: covered only by the player's light playtest ("everything works well"). Criteria 2, 4, 5, 8 (cheat tools), 9 and 10 – benchmarks, recorded measurements, lifecycle test, movement abuse, malformed remotes and multiplayer – were **not performed** and are **postponed to the Alpha stage**. Criterion 13 (automated checks) passed in CI.

1. The Performance Panel opens from the dev panel (Studio) and shows client and server values; the Performance Report prints readable text in Output.
2. Every benchmark scenario runs (Demons / Imps / Mixed at 50, 100, 200, 400; FoJ +5 targets; FoJ +300 % area; Boss Summons) with warm-up, 30 s and 60 s windows, and prints a server and a client report with the test conditions.
3. Benchmarks award no XP and change no progression; waves, invulnerability and the FoJ preset are restored afterwards.
4. Measured results are recorded in "Performance measurements" (with hardware), including whether the preliminary goals were met.
5. The lifecycle test completes 6 cycles; enemies, projectiles, beams and summons return to 0 after every reset; active client counts return to 0; no counter is "Growing" after the warm-up cycle (or a longer repeat shows it is GC timing).
6. Killing the boss with Holy Bolt while Infernal Nova projectiles are in flight causes no red error and victory happens once.
7. Huge AoE casts (FoJ +5 targets / +300 % area into 200+ enemies) show damage numbers without stalling spawns, deaths or boss state; no red errors.
8. Movement: normal walking, dodging, respawning and dev teleports are never corrected; noclip/fly/speed tools (if tested) are corrected (Output warnings in Studio).
9. Malformed remote requests (if tested with the command bar) cause no server errors and no effects.
10. Two-player and four-player local server tests pass (multiplayer test plan).
11. Audio (M9.1) and visuals (M9) still work; no regressions in previously approved systems.
12. No red script errors.
13. All automated checks pass.
14. The Phase 1 completion report is reviewed by the owner.

## M9.1 acceptance criteria

1. Flame of Judgment buildup and impact are clearly audible and in sync with the markers and beams.
2. Infernal Imp fireball cast and enemy projectile impact are audible (nearby clear, distant quieter).
3. Boss Death is clearly audible; Victory follows about 1.2 s later and is clearly audible over the music (music ducked).
4. Victory is not delayed on the server (banner / state as before).
5. Repeated demon attack / death sounds never block important sounds (no missing FoJ / boss / Victory sounds in big fights).
6. Music and ambience dip during Victory / Boss Death and restore smoothly; ducking never stays stuck after an encounter reset.
7. The player's volume settings are unchanged by ducking; Master 0 % mutes everything.
8. Own skill sounds are clearly audible at the default camera distance; boss attacks are audible across the arena.
9. The Audio Mixer (Studio dev panel) lists all 28 assets, previews / stops each one (loops included), changes base volumes immediately, Mute / Solo / Reset / Print work.
10. The audio debug log shows started / rejected requests with reasons and counters, without flooding Output.
11. Previously approved audio categories (21) still pass; no red script errors.
12. All automated checks pass.

## M9 acceptance criteria

1. Summoned enemies appear in a circular formation around the boss (radius 18).
2. Each Legion summons 6 Lesser Demons and 2 Infernal Imps.
3. Summon positions near walls and corners are valid (inside the arena, separated, not stacked).
4. Summon positions stay fixed after the summon sequence begins (they do not follow the boss).
5. Lava vortices are clearly visible.
6. The fire eruption is synchronised with the enemy spawn.
7. Pending summons and vortices are cleaned up on boss death or encounter reset.
8. Summoned enemies remain XP-ineligible.
9. The lava is animated (pulse, flowing streams, bubbles, small eruptions).
10. The arena environment is visually improved (materials, border, spikes, runes, portals, crystals, embers, ash).
11. Visibility remains good (not too dark; red is reserved for telegraphs).
12. Holy Bolt has improved visuals (core, trail, cast and impact flash) and is distinct from fireballs.
13. Flame of Judgment has improved visuals (beam, impact flash, golden shockwave at the exact splash radius).
14. Multiple simultaneous beams remain readable (FoJ +5 Targets preset).
15. Enemy hit and death effects are improved (hit flash, embers, ash).
16. Dodge effects are improved (afterimage streak, dust, trail) with unchanged rules.
17. Boss attacks have improved readability and impact (slam, cleave slash arc, nova buildup, phase pulse).
18. Boss death and victory effects work; victory is processed once and is not delayed.
19. The audio architecture and settings work (panel opens with the gear button or O; volumes change; no errors with empty ids).
20. Available audio assets play correctly (all 28 ids set; `[Audio] assets loaded: 28/28` in Output and each hook audible at the right moment).
21. Audio assets are documented (see "Audio assets"; failures are reported in Output).
22. Visual quality settings work (Low / Medium / High).
23. Essential warnings remain readable at every quality level.
24. No persistent effects remain after resets (boss reset, encounter restart, respawn, quality changes).
25. Previously approved systems remain functional.
26. No red script errors.
27. All automated checks pass.
28. Phase 2 itemization and rune design documentation is present (`GAME_DESIGN.md`, `ITEMIZATION_DESIGN.md`).

## Audio assets

All 28 ids were supplied by the project owner (2026-12-06) and are set in `src/shared/Config/Audio.luau` (`SOUND_IDS`, `LOOP_IDS`). To change a sound, edit its id there; nothing else changes. An asset that cannot load stays silent (no error).

**Permissions:** Claude could not check the assets (the Roblox asset API is not reachable from the cloud container, and use permission depends on the experience). At start the client preloads every id and prints **one line** in Output: `[Audio] assets loaded: 28/28`, or a warning naming the keys that FAILED (asset missing, moderated, private / not permitted for this experience, or not an audio asset). Fix failed ones on the Creator Dashboard (make the audio available to the experience / its owner) or replace the id. Playback is **not verified until the owner's Studio test**.

Base volume and priority: see `docs/BALANCE.md` (Audio) – M9.1.

| Key | Category | Plays when | Positional | Asset id |
|---|---|---|---|---|
| HolyBoltCast | Combat | Holy Bolt cast (own cast 2D, others 3D) | yes | rbxassetid://71623248843389 |
| HolyBoltImpact | Combat | Holy Bolt impact | yes | rbxassetid://80834797599453 |
| FoJBuildup | Combat | Flame of Judgment marker appears (per target, throttled) | yes | rbxassetid://132952152404443 |
| FoJImpact | Combat | Flame of Judgment beam impact (throttled) | yes | rbxassetid://85019774575482 |
| CriticalHit | Combat | non-splash critical hit | no | rbxassetid://107471783480019 |
| PlayerDamaged | Combat | local player loses health | no | rbxassetid://94435453990026 |
| PlayerDeath | Combat | local player dies | no | rbxassetid://110394326463870 |
| Dodge | Combat | dodge | no | rbxassetid://97647253887059 |
| LevelUp | UI | level-up | no (own) / yes (others) | rbxassetid://130653821946662 |
| DemonAttack | Combat | Lesser Demon melee wind-up | yes | rbxassetid://73181762974319 |
| DemonDeath | Combat | normal enemy killed | yes | rbxassetid://133627538080017 |
| ImpFireballCast | Combat | Infernal Imp fireball launched | yes | rbxassetid://82917993332716 |
| EnemyProjectileImpact | Combat | enemy projectile impact | yes | rbxassetid://96323419045455 |
| BossIntro | Combat | boss introduction starts | no | rbxassetid://116782535294613 |
| BossSlam | Combat | Infernal Slam impact | yes | rbxassetid://102297706488823 |
| BossCleave | Combat | Crescent Cleave | yes | rbxassetid://95070493144404 |
| BossNova | Combat | Infernal Nova burst | yes | rbxassetid://135635914050874 |
| SummonVortex | Combat | lava vortex opens (per vortex, throttled) | yes | rbxassetid://94683813796701 |
| SummonEruption | Combat | vortex eruption (per vortex, throttled) | yes | rbxassetid://125068296318482 |
| PhaseTransition | Combat | boss enters a new phase | no | rbxassetid://139511011382749 |
| BossDeath | Combat | boss killed (Victory sting 1.2 s later) | no | rbxassetid://109884000949474 |
| Victory | Music | Victory state | no | rbxassetid://74359600879553 |
| UIClick | UI | settings buttons, closing a panel | no | rbxassetid://89365102114350 |
| UIOpen | UI | settings panel (O / gear) or character panel (C) opens | no | rbxassetid://81126629557415 |
| Ambient.Lava | Environment | loop, whole session | no | rbxassetid://103793752662230 |
| Ambient.Portals | Environment | loop, whole session | no | rbxassetid://120612165682691 |
| Music.Normal | Music | loop outside the boss fight | no | rbxassetid://88947237368107 |
| Music.Boss | Music | loop during BossIntro / Boss (2 s crossfade) | no | rbxassetid://77625915647408 |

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

**No measurements exist yet – postponed to the Alpha stage (owner decision 2026-12-06).** The tools below stay in the project for that run. Claude cannot run Studio; every number must come from the owner's runs. Record the machine (CPU, GPU, RAM), Studio quality level, game quality preset and whether it was Play Solo or a local server.

### How to profile (Studio)
1. Start Rojo (`rojo serve C:\Users\<you>\Documents\GitHub\ARMAGEDDON`), connect the plugin, press **Play** (F5).
2. Dev panel (left) → **Performance Panel (open/close)**. The panel (top-right) refreshes twice per second:
   - CLIENT – FPS now, average FPS and frame-time p50/p95/p99/max over the last 600 frames, 1 % low FPS; rendered enemies, pooled models, telegraphs, projectile visuals, damage numbers, effect parts, lights, audio voices; quality preset; client memory, Lua heap, instances, receive kbps.
   - SERVER – enemies (by tag) and caps, projectiles, targets, pending beams and summons, enemy tick mean/p95/p99/max, measured tick rate (target 20), neighbour-query and projectile step time, snapshot KB/s, EnemyEvents messages/s, damage numbers/s (dropped / waiting), server memory, Lua heap, instances, send kbps.
   - MEASURED = timed or counted by game code; ENGINE = Roblox Stats values. In Play Solo server and client share one process.
3. Dev panel → **Performance Report → Output** prints the same values as text (copy from the Output window: click into it, Ctrl+A, Ctrl+C).
4. For lower Studio overhead close other plugins/windows; for more realistic numbers repeat the important runs in a local server (below).

### Benchmark scenarios (Studio dev panel)
Settings buttons (each click prints the new settings in Output and shows them in the panel under BENCHMARK):
- **Bench: Type** – Demons → Imps → Mixed (2 demons : 1 imp).
- **Bench: Count** – 50 → 100 → 200 → 400.
- **Bench: Combat** – None → FoJTargets5 (Flame of Judgment +5 targets) → FoJArea300 (Flame of Judgment +300 % area = large AoE splash).
- **Bench: Window** – 30 s → 60 s.

Run: **Bench: Start**. The player is moved to the arena centre and made invulnerable, waves pause, the enemies spawn at fixed positions (seed 20261206, level 1, no XP), 5 s warm-up, then the measurement window. Killed enemies are refilled every second; with Combat ≠ None, Flame of Judgment is cast automatically every second. At the end Output shows **BENCHMARK – SERVER** and **BENCHMARK – CLIENT** reports; everything is cleaned up and waves restart from wave 1. **Bench: Stop + Clean Up** cancels at any time.

| # | Scenario | Settings (Type / Count / Combat / Window) |
|---|---|---|
| B1–B4 | Lesser Demons only | Demons / 50, 100, 200, 400 / None / 30 s |
| B5–B8 | Infernal Imps only | Imps / 50, 100, 200, 400 / None / 30 s |
| B9–B12 | Mixed | Mixed / 50, 100, 200, 400 / None / 30 s |
| B13–B14 | FoJ with additional targets | Mixed / 100 and 200 / FoJTargets5 / 30 s |
| B15–B16 | Large AoE splash | Mixed / 100 and 200 / FoJArea300 / 30 s |
| B17 | Boss summons | **Bench: Boss Summons** (Gatekeeper, forced Summon Legion every 6 s, uses the Window setting) |
| B18 | Long run (stability) | Mixed / 200 / FoJTargets5 / 60 s |
| L1 | Repeated encounter resets / memory | **Lifecycle: Run Cleanup Cycles** (6 cycles ≈ 2 minutes) |

Repeat each important run twice (results should be close; the layout is identical) and once with the game quality preset on Low (gear button → Low).

### Lifecycle (cleanup) test
**Lifecycle: Run Cleanup Cycles** repeats 6 times: 60 mixed enemies → 6 s of automatic Flame of Judgment (+5 targets) → Gatekeeper (no XP) → phase II and phase III summons → full reset → 4 s settle → sample. Output prints one line per cycle and final tables (server and client) with a verdict per counter: **Stable**, **Growing** (steady increase after the warm-up cycle – investigate) or **Insufficient**. Enemies, projectiles, pending beams and pending summons must be 0; client active counts (enemies, dying, telegraphs, projectile visuals, damage numbers, lights, voices) must be 0; pooled counts may stay above 0 (reused). Memory and Lua heap can move with garbage collection.

### Multiplayer test plan (local server)
**Start a local server:** Studio → **Test** tab → in the "Clients and Servers" group choose **Local Server**, set the player count to **2** (or **4**), click **Start**. Studio opens one server window and one window per client (Player1, Player2…). Each client window has its own dev panel; dev commands affect only the player who clicks them. Stop with **Cleanup** in the server window. (Multiple clients on one PC are slow – judge correctness, not FPS.)

Two-player (repeat the starred items with four players):
1. ★ Both players spawn in the arena; both HUDs show health, mana, XP; the wave countdown is the same for both.
2. ★ Both attack the same demon (Holy Bolt): one damage number per hit on both screens, it dies once, only the killing-blow player gets XP (watch the XP bars).
3. Enemies chase the nearest living player; move apart and watch them split.
4. Imp fireballs hit the player they fly into (either player); player bolts pass through the other player (no friendly fire).
5. Dodge on Player1 is visible on Player2 (afterimage), no double movement.
6. ★ Start Boss Encounter: boss health bar, phase changes, telegraphs, slam/cleave/nova and summon vortices are identical on all clients; victory banner once for everyone; boss XP only to the killing blow.
7. One player dies (dev **Kill**) while the other fights: the wave continues; the dead player respawns after the delay with full progression.
8. All players die: the encounter resets to wave 1 (no stuck enemies, pending beams or summons).
9. A player leaves mid-combat (close the client window): no errors in the server Output; their projectiles disappear; enemies retarget.
10. ★ Late join during an active wave: while the local server runs, add a client from the **Test** tab (recent Studio versions let you start another client against the running server – the exact button label depends on your Studio version). The new client must see every live enemy at the right place and the current wave/HUD. If your Studio cannot add a client to a running server, mark late join as "not testable locally" (it then needs a published test place).
11. ★ Late join during an active boss encounter: the boss, health bar, phase and summons appear correctly.
12. Encounter cleanup: Restart Encounter / Reset Boss Encounter on one client clears enemies and effects on all clients.
13. Audio and VFX: each skill sound and effect plays once per event on every client (no duplicates), boss sounds audible for everyone.
14. No red errors in any window.

### Results

| Date | Run | Enemies | Client avg FPS | Frame p95 / p99 (ms) | Server tick mean / p95 (ms) | Tick rate | Snapshot KB/s | Memory start → end | Machine / quality / notes |
|---|---|---|---|---|---|---|---|---|---|
| – | B1–B18 | 50–400 | – | – | – | – | – | – | pending (owner) |

| Date | Lifecycle run | Verdicts (server / client) | Notes |
|---|---|---|---|
| – | L1 | – | pending (owner) |

| Date | Multiplayer | Players | Result |
|---|---|---|---|
| – | Plan steps 1–14 | 2 / 4 | pending (owner) |
