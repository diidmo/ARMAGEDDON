# ARMAGEDDON – Balance

Every value here is **[Preliminary]** unless marked otherwise. Values live in `src/shared/Config/` modules; this file documents them. When a config value changes, update this file in the same commit.

## Progression rules [Approved]

| Rule | Value |
|---|---|
| Max level | 255 |
| Attribute points per level | 3 (762 total at 255) |
| Skill points per level | 1 (254 total at 255) |
| Base HP/mana per level | +2 maximum life, +1 maximum mana per level above 1 (M6, [Preliminary] amounts) |

## Campaign level targets [Approved]

| Act | Levels | Duration |
|---|---|---|
| I | 1–15 | 15–20 min |
| II | 15–30 | 20–25 min |
| III | 30–45 | 25–30 min |
| IV | 45–60 | 30–45 min |

## Endgame playtime targets [Preliminary]

60: 2 h · 80: 4 h · 100: 8 h · 125: 15 h · 150: 25 h · 175: 45 h · 200: 75 h · 225: 125 h · 250: 200 h · 255: 225 h

## Death penalty (% of XP required for next level) [Preliminary]

Act I 0% · Act II 0% · Act III 3% · Act IV 5% · Abyss 10%. Phase 1 arena uses 0%.

## Abyss scaling [Preliminary, experimental]

- Monster level = 59 + depth, capped at 255 (depth 196).
- Health multiplier `1.015 ^ (depth - 1)`; damage multiplier `1.008 ^ (depth - 1)`.
- Must not double-apply scaling via monster level and depth.

## Phase 1 values

### Camera – `src/shared/Config/Camera.luau` [Preliminary]

| Key | Value | Meaning |
|---|---|---|
| Pitch | 55° | angle above the horizon (90 = top-down) |
| Yaw | 45° | rotation around the vertical axis |
| FieldOfView | 40 | vertical FOV |
| DefaultDistance | 70 studs | starting zoom |
| MinDistance / MaxDistance | 40 / 110 studs | zoom limits (110 shows roughly 140 × 100 studs of ground) |
| ZoomStep | 8 studs | per mouse-wheel notch |
| FollowSharpness | 25 | follow smoothing (0 = instant); lag ≈ speed / sharpness ≈ 0.8 studs at 20 speed |
| ZoomSharpness | 14 | zoom smoothing (0 = instant) |
| FocusHeightOffset | 2 studs | look-at point above HumanoidRootPart |
| SnapDistance | 60 studs | snap instead of glide (respawn/teleport) |

### Movement – `src/shared/Config/Movement.luau` [Preliminary]

| Key | Value |
|---|---|
| WalkSpeed | 20 studs/s (Roblox default 16) |
| JumpEnabled | false (Space reserved for dodge) |
| Keys | WASD + arrow keys, screen-relative |

### Character resources – `src/shared/Config/Character.luau` [Preliminary placeholders]

| Key | Value |
|---|---|
| BaseMaxHealth | 100 |
| BaseMaxMana | 100 |
| HealthRegenPerSecond | 1 |
| ManaRegenPerSecond | 5 |

These are the level-1 base values; since M6 level and attributes add to them (see "Attributes and derived stats").

| Key | Value |
|---|---|
| RegenTickInterval | 0.1 s (server update rate) |
| RespawnDelay | 3 s |

HUD rounding: health rounds up while alive (never shows 0 while alive), mana rounds down (never shows unspendable mana).

### Holy Bolt – `src/shared/Config/Skills.luau` [Preliminary, experimental]

| Key | Value |
|---|---|
| Tags | Spell, Holy, Projectile |
| Damage | 15–25 Holy (whole numbers) |
| Cast time | 0.5 s → 2 casts per second (projectile released at cast start) |
| Mana cost | **0** – basic attack (changed from 3 at M3 approval) |
| Projectile | speed 100 studs/s, max distance 90 studs, collision radius 0.6, count 1, pierce 0, chain 0 |
| Critical strike | 5% chance, ×1.5 → crits deal 23–38 |

**Rule [Approved, M3 review]:** LMB basic attacks never cost mana. Secondary and active skills may cost mana and have cooldowns. Dodge is free but limited by its cooldown. Enforced by a unit test (every class's LMB skill has `manaCost = 0`).

Damage formula (M3): `round((roll(min..max) × (1 + Σincreased) × Π(1 + more)) × (crit ? critMultiplier : 1))`. No modifiers exist yet; the increased/more structure is **[Preliminary]**, final stacking rules not approved.

### Flame of Judgment – `src/shared/Config/Skills.luau` (`beam`) [Preliminary, experimental]

| Key | Value |
|---|---|
| Tags | Spell, Holy, AoE, Beam |
| Input | RMB (hold to recast whenever ready) |
| Damage | 45–65 Holy per beam (one roll per beam) |
| Targets | 1 base + 0 additional; uniformly random distinct living enemies |
| Targeting range | 60 studs around the caster (centre distance; not affected by AoE) |
| Splash | 30% of that beam's final damage (inherits type and crit), radius 8 studs, centre-based, not on the beam's own primary target |
| Mana cost | 20 |
| Cooldown | 2 s (cast time 0.25 s; reuse = the longer of the two) |
| Impact delay | 0.25 s (+0.06 s per extra beam, `Combat.BeamStagger`) |
| Critical strike | 5% ×1.5 → crit beams 68–98, crit splash 20–29 |
| If the target dies first | strike its last position, no reroll (`retargetOnDeath = false`) |
| No eligible enemy | rejected: no mana spent, no cooldown |

Examples: beam rolls 60 → primary 60, each nearby enemy 18. A Lesser Demon (40 HP) dies to any direct beam; splash alone needs 2–3 hits.

Resolution formulas (`Util/SkillResolver`) [Preliminary]:

| Parameter | Formula |
|---|---|
| Target count | base + additional (clamped 1 … `MaxResolvedTargets` = 20) |
| Splash radius | base × √(1 + increased AoE) – 100% → 11.31, 300% → 16 studs |
| Splash % | (base % + percentage points) × (1 + increased splash) – e.g. 30 + 30 points = 60% |
| Damage | roll × (1 + Σ increased) × Π(1 + more), then crit |

Studio-only test presets (`Config/Debug.SkillModifierTests`, not progression): Base, +2 targets, +5 targets, 100% / 300% increased AoE, 60% splash (+30 points). Presets of different kinds combine; Base clears.

### Combat rules – `src/shared/Config/Combat.luau` [Preliminary]

| Key | Value | Meaning |
|---|---|---|
| ProjectileHeightOffset | 0 | projectile height above HumanoidRootPart centre |
| MaxAimDistance / MaxAimHeightDifference | 400 / 100 studs | aim points beyond are rejected as malformed |
| MinAimDistance | 0.5 studs | closer aim fires in the facing direction |
| CastTimingTolerance | 0.08 s | network jitter allowance; long-run rate still capped |
| CastRequestBurst / CastRequestsPerSecond | 6 / 6 | per-player request rate limit |
| MaxProjectilesPerPlayer / MaxProjectilesTotal | 40 / 600 | hard caps |
| ProjectileLifetimeGrace | 1 s | forced cleanup after maxDistance / speed + grace |
| FacingHoldTime | 0.3 s | keep facing the aim after the last cast |
| PredictedConfirmTimeout | 1.5 s | remove unconfirmed predicted visuals |
| MaxResolvedTargets | 20 | technical cap on beams per cast |
| MaxSplashTargetsPerBeam | 60 | technical cap on splash hits per beam |
| BeamStagger | 0.06 s | delay between successive beams of one cast |
| SplashOverlapBetweenBeams | true | splash of one beam may hit enemies hit by other beams of the same cast (prototype rule) |
| NoTargetRetryDelay | 0.35 s | client retry delay after a "no targets"/refused cast |
| MaxSkillIdLength | 32 | M10: longer skill ids are rejected before any lookup (technical) |
| DamageFeedbackMaxPerBatch / DamageFeedbackQueueCapacity | 80 / 400 | M10: damage numbers per frame / waiting; overflow dropped (cosmetic only, technical) |

### Training dummies – `Config/Debug.TrainingDummies` (Studio only, not balance)

Not spawned automatically since M4 (`AutoSpawn = false`); use the dev panel "Spawn Dummies". 5000 HP, reset 1.5 s after defeat, radius 2, height 7, placed "up-screen" from the world origin at 25, 85 and 100 studs (85 is inside Holy Bolt range, 100 is outside).

### Lesser Demon – `src/shared/Config/Enemies.luau` (`Definitions.LesserDemon`) [Preliminary]

| Key | Value | Notes |
|---|---|---|
| Level | 1 | |
| Max health | 40 | Holy Bolt 15–25: 2 hits on average rolls, at most 3 (a 25+15 pair kills; 15+15 does not) |
| Damage | 5–8 Physical (whole numbers) | applied through `CharacterService.ApplyDamage` |
| Move speed | 10 studs/s | player walk speed 16 → players can outrun demons |
| Attack interval | 1.5 s | minimum time between attack starts |
| Attack windup | 0.5 s | telegraph visible on the ground; attack area locked at windup start |
| Attack impact time | 0.15 s | strike animation; damage lands at its end (0.65 s after windup start) |
| Attack recovery | 0.45 s | pause before chasing again |
| Attack range | 4 studs | starts an attack when the target centre is this close |
| Attack area | circle r = 2.5 studs, 2 studs in front | hits players whose body (r = 1) overlaps it at impact |
| Collision radius / height | 1.4 / 5 studs | projectile hits |
| Spawn time | 0.8 s | rising from the ground: harmless and cannot be hit |
| Separation | radius 3.2 studs, push up to 1.2 × move speed | keeps hordes from stacking |

Worst case if a player stands still: 8 damage per 1.5 s per demon (≈5.3 DPS); health regen is 1/s.

### Enemy simulation – `Config/Enemies.Simulation` / `.Rendering` (technical, not balance)

| Key | Value |
|---|---|
| TickRate | 20 Hz server AI steps (one loop for all enemies) |
| SnapshotRate | 15 Hz unreliable position snapshots (only changed enemies) |
| KeyframeInterval | 1 s (every enemy resent at least this often) |
| MaxEntriesPerPacket | 80 → 806 bytes per packet (< ~900 byte limit) |
| MaxEnemies | 400 alive at once (hard cap) |
| PlayerHitRadius | 1 stud |
| GridCellSize | 8 studs |
| SyncRequestCooldown | 2 s |
| TargetSearchRadius | 400 studs |
| Client InterpolationDelay | 0.11 s |
| Client HitFlashTime / DeathTime | 0.12 s / 0.45 s |

Snapshot entry = 10 bytes (u32 id, i16 x, i16 z at 1/16 stud, u8 yaw, u8 state) + 6-byte header per packet.

### Infernal Arena and waves – `src/shared/Config/Arena.luau` [Preliminary]

| Key | Value |
|---|---|
| Size | 200 × 200 studs, floor top at Y = 0, built from 25-stud tiles |
| Lighting (M5 visibility pass) | ClockTime 17.4 (dusk, was 0.2), Brightness 2.4 (was 1.6), ExposureCompensation 0.3, Ambient 118/72/70, OutdoorAmbient 138/92/88, Atmosphere density 0.22 (was 0.32), tint 255/234/226 |
| Walls | 6 studs high (low so the isometric camera always sees the player), 6 thick; pillars 16 |
| M9 polish (decoration, no collision) | crystals 214/40/104 (magenta-crimson; was 255/46/40), contrast 0.16 (was 0.12), wall spikes every 12 studs, wall runes every 25 studs, 18 lava crust plates, cracked-lava bed, cobblestone border 3 studs, floor tiles 60 % Slate / 25 % Basalt / 15 % Cobblestone |
| Portals (enemy spawns) | (0, −88), (88, 0), (0, 88), (−88, 0), random spread ±10 studs |
| MinSpawnDistance | 30 studs from every living player (falls back to the farthest portal) |
| Wave size | 5 + (wave − 1) × 5 → 5, 10, 15 … wave 10 = 50 |
| FirstWaveDelay / WaveDelay / RestartDelay | 5 s / 6 s / 3 s |
| MaxActiveWaveEnemies | 60 (the rest of the wave queues) |
| SpawnInterval / SpawnBatch | 0.25 s / 4 enemies |
| Reset rule (temporary) | all players dead → wave enemies removed; after respawn wave 1 restarts |

### Experience and levels – `src/shared/Config/Experience.luau` (M6) [Preliminary, experimental prototype formulas]

Not the final campaign or endgame curves (those must later match the act/playtime targets above). Formulas in `Util/Progression` (unit-tested).

| Rule | Formula / value |
|---|---|
| XP to next level | `floor(100 × level ^ 1.65)` → L1 100, L2 313, L3 612, L10 4,466, L60 85,891, L254 928,914; 0 at 255. Total 1→255 ≈ 89.5 million |
| Normal monster XP | `floor(25 × monsterLevel ^ 1.3)` → L1 25, L2 61, L10 498, L50 4,042, L150 16,860 |
| Low-level penalty | none while the monster is ≤ 10 levels below the player; then −5 percentage points per extra level; multiplier ≥ 1%; every eligible kill ≥ 1 XP |
| Higher-level monsters | no bonus multiplier (base XP already grows with monster level) |
| Rarity multipliers | Normal 1, Elite 1, Boss 1 (hooks for later) |
| Increased XP | hook `× (1 + increased)` (no sources yet) |
| Overflow | XP carries over; one reward can grant several levels; at 255 XP stays 0 |
| Points | 3 attribute + 1 skill point per level (approved) |
| Death penalty (arena) | 0% – no XP loss; levels are never lost |
| Kill credit (temporary) | the player who lands the killing blow gets the full XP (party sharing later) |
| Eligibility | wave enemies: yes. Dev-spawned demons: no (`Debug.DevEnemiesAwardXp = false`). Training dummies: never |

### Attributes and derived stats – `src/shared/Config/Attributes.luau` (M6) [Preliminary]

Manual allocation. Formulas in `Util/CharacterStats` (the only derived-stat calculation; server-authoritative).

| Attribute | Per point |
|---|---|
| Strength | +0.5% increased Physical Attack Damage (Attack skills dealing Physical damage only) |
| Dexterity | +0.15% increased Attack Speed (Attack skills only, never spells) |
| Intelligence | +0.5% increased Spell Damage (Spell skills), +1 maximum mana |
| Vitality | +3 maximum life, +0.02 life regeneration per second |

- Starting values (level 1, 0 points): 100 life, 100 mana, 1 life/s, 5 mana/s (`Config/Character`).
- Per level above 1: +2 maximum life, +1 maximum mana.
- `maxLife = 100 + 2 × (level − 1) + 3 × VIT`; `maxMana = 100 + (level − 1) + INT`; `lifeRegen = 1 + 0.02 × VIT`; `manaRegen = 5`.
- Equipment attributes (P2.2) are passed separately (`extraAttributes` = bonus points of active items), never mixed with allocated points; they use the same per-point conversions.
- Increased spell damage joins the skill's other "increased" modifiers additively in `SkillResolver` (`Σ increased`), e.g. 200 INT = 100% increased → a 20-damage hit becomes 40. Flame of Judgment splash is 30% of that final strike (not scaled again).
- Allocation: 1–1000 whole points per request, 10 requests burst, 10/s refill. Allocation never refills health/mana; a level-up refills both.

### Monster level scaling – `Config/Enemies.Scaling`, `Config/Arena.Waves` (M6) [Preliminary prototype rule]

| Rule | Value |
|---|---|
| Monster level | wave number × `MonsterLevelPerWave` (1), clamped 1–255 |
| Health | `round(base × 1.10 ^ (level − 1))`, cap 1,000,000,000 → Lesser Demon L10 94, L50 4,269, L150 ≈ 58.8 million |
| Damage | `round(base × 1.06 ^ (level − 1))`, cap 1,000,000 → Lesser Demon L10 8–14, L50 87–139, L150 29,481–47,170 |
| Enemy count | unchanged (5 + (wave − 1) × 5) |

Level, health, damage and XP scaling are separate settings. Abyss depth scaling (above) is a different, later rule and must not be stacked on top of this one.

### Dodge – `src/shared/Config/Dodge.luau` (M7) [Preliminary]

| Key | Value | Notes |
|---|---|---|
| Distance | 15 studs | along the normalized direction (diagonals not longer); shortened by walls (swept, collision radius 1.1, wall margin 0.3) and the arena edge |
| Duration | 0.15 s | ≈ 100 studs/s while dashing |
| Cooldown | 2 s | per charge |
| Mana cost | 0 | the server asserts 0 (mana dodges would need a cost check) |
| Charges | 1 | |
| Invulnerable | false | no i-frames by design |
| Limits | distance ≤ 40, duration 0.05–1 s, cooldown ≥ 0.25 s, charges ≤ 5 | applied after future modifiers |
| Timing tolerance | 0.15 s | a request may arrive this much earlier than the cooldown end (latency) |
| Request rate limit | burst 3, 4 per second | beyond the cooldown itself |

Future modifier hooks (`DodgeMath.resolve`, not used yet): increased distance, increased cooldown recovery, additional charges, reduced duration.

### Movement validation – `src/shared/Config/MovementValidation.luau` (M7) [Preliminary]

Budget model, sampled every 0.1 s. The budget refills at WalkSpeed × 1.5 = **30 studs/s**, capped at 0.75 s worth (**22.5 studs**); every horizontal displacement spends it and it may go negative (debt). A correction (teleport back to the last valid position) happens only when the debt exceeds Slack 3 + CorrectionThreshold 6 = **9 studs**.

| Case | Result |
|---|---|
| Walking at 20 studs/s | never corrected (budget stays full) |
| Lag burst: 0.75 s of walking arriving at once (15 studs) | tolerated |
| Approved dodge | grant = travel + DashMargin 3 studs, expires 1.25 s + dash duration after approval |
| 3× speed hack (60 studs/s) | corrected after ≈ 1.1 s |
| Out of bounds | beyond arena half-size + 4 studs → corrected |
| Wall tunnelling | displacement > 3 studs in one sample is raycast against walls |
| Spawn / respawn / server teleport | 1.5 s grace, last position reset |
| Non-finite position (M10) | corrected immediately |
| Flying (M10) | root > FloorY + 9 studs for 5 checks in a row (0.5 s) → corrected (jumping is disabled) |
| Fell through the floor (M10) | root < FloorY − 12 studs → corrected |

Attribute allocation: `Config/Attributes.MaxAttributeIdLength` = 32 (M10, technical).

### Benchmarks – `src/shared/Config/Benchmark.luau` (M10, Studio only) [technical, not balance]

| Key | Value | Meaning |
|---|---|---|
| Counts | 50 / 100 / 200 / 400 | enemy counts (400 = current MaxEnemies) |
| Types | Demons / Imps / Mixed | Mixed = MixedImpFraction 1/3 imps |
| Combat | None / FoJTargets5 / FoJArea300 | Studio FoJ test presets (Config/Debug) |
| Windows | 30 / 60 s | measurement window |
| WarmupSeconds | 5 s | discarded before measuring |
| Seed | 20261206 | deterministic positions |
| MonsterLevel | 1 | bench enemies; never XP-eligible |
| SpawnMargin / ClearRadius | 8 / 25 studs | from the walkable edge / around the centre |
| RefillInterval | 1 s | killed bench enemies respawn (constant load) |
| AutoCastInterval | 1 s | automatic Flame of Judgment when Combat ≠ None |
| SummonInterval | 6 s | Boss Summons scenario |
| Lifecycle | 6 cycles (1 warm-up), 60 enemies, 6 s combat, 10 s boss, 4 s settle | growth verdict: increase > max(2, 5 %) on every step after warm-up = "Growing" |
| PublishInterval / FrameSamples / PanelRefresh | 1 s / 600 frames / 0.5 s | profiler sampling |

### Infernal Imp – `Config/Enemies.Definitions.InfernalImp` (M7) [Preliminary]

| Key | Value |
|---|---|
| Type | normal ranged demon |
| Health | 25 (level 1; scaled ×1.10 per monster level → level 3: 30) |
| Damage | 8–12 Fire per projectile (scaled ×1.06 per level → level 3: 9–13) |
| Move speed | 8 studs/s (Lesser Demon 10) |
| Attack interval / wind-up / recovery | 2.5 s / 0.6 s / 0.2 s + 0.4 s |
| Attack range | 45 studs (centre distance) |
| Distances (hysteresis) | approach when > 30 until 25 (preferred); retreat when < 15 until 21; hold in between |
| Body | radius 1.1, height 3.6, separation radius 3 |
| XP | normal monster XP (`floor(25 × level^1.3)`: level 1 = 25, level 3 = 104) |

Imp fireball (`Enemies.Projectiles.ImpFireball`): speed 35 studs/s, max distance 55 studs (≈ 1.57 s), radius 0.7, Fire, straight line, no homing, hits only living players (player body radius 1.2), stopped by walls. Damage is rolled when the projectile is fired. `Combat.MaxEnemyProjectiles = 200`.

### Wave composition – `Config/Arena.Waves.Composition` (M7) [Preliminary]

Total per wave unchanged (5 + (wave − 1) × 5, max active unchanged). Shares from wave 1: 100% Lesser Demon; from wave 3: 80% Lesser Demon / 20% Infernal Imp (largest-remainder rounding, spawn order interleaved).

| Wave | 1 | 2 | 3 | 4 | 5 | 10 |
|---|---|---|---|---|---|---|
| Lesser Demons | 5 | 10 | 12 | 16 | 20 | 40 |
| Infernal Imps | 0 | 0 | 3 | 4 | 5 | 10 |

### The Gatekeeper – `Config/Bosses.Definitions.Gatekeeper` + `Config/Enemies.Definitions.Gatekeeper` (M8) [Preliminary]

| Key | Value |
|---|---|
| Identity | The Gatekeeper – Guardian of the Infernal Gate (Boss, Demon) |
| Monster level | 10 (authored level: stats are final at 10, never re-scaled by the wave rule) |
| Health | 2,000 |
| Move speed | 7 studs/s (phase III: 8.4); stops 5 studs from the target |
| Body | radius 2.6, height 10, rises for 2.5 s (untargetable while rising) |
| Experience | normal monster XP × 10 → level 10: `floor(25 × 10^1.3) = 498` × 10 = **4,980** (low-level penalty as usual) |
| Enrage timer | none |
| Attack gap | 0.8 s between the end of a recovery and the next attack (phase III 0.64 s) |
| Repetition | the same attack at most 1× in a row while another attack is valid |
| Summon cap | 24 boss summons alive at once (plus the global 400-enemy cap) |

Phases (health fraction; each entered once, one hit may cross several):

| Phase | Health | Attacks | On entering | Modifiers |
|---|---|---|---|---|
| I | > 70% | Infernal Slam, Crescent Cleave | – | – |
| II | ≤ 70% and > 30% | + Infernal Nova | Summon Legion | – |
| III | ≤ 30% | all three | Summon Legion | 25% increased attack speed (windups, recoveries, cooldowns, gap ÷ 1.25), 20% increased movement speed |

Attacks (damage is final at level 10; windup → executes once → recovery):

| Attack | Shape | Damage | Windup | Recovery | Cooldown | Valid target distance | Weight |
|---|---|---|---|---|---|---|---|
| Infernal Slam | circle, radius 12, centred towards the target at most 6 studs from the boss (committed at windup start) | 25–35 Physical | 1.2 s (III: 0.96) | 0.8 s (III: 0.64) | 4 s | 0–16 | 1 |
| Crescent Cleave | cone radius 10, 120°, direction locked at windup start | 15–25 Physical | 0.7 s (III: 0.56) | 0.6 s (III: 0.48) | 2.5 s | 0–9 | 1.2 |
| Infernal Nova | 16 projectiles, 360° (22.5° apart), alternating half-lane offset | 12–18 Fire each | 1 s (III: 0.8) | 1 s (III: 0.8) | 7 s | 0–80 (phase II+) | 1 |

Player hit radius for slam/cleave: 1 stud (`Enemies.Simulation.PlayerHitRadius`). Nova projectile (`Enemies.Projectiles.GatekeeperNova`): speed 30 studs/s, max distance 80 (≈ 2.7 s), radius 0.8, no homing, hits living players once, stopped by walls, enemy projectile cap 200.

Summon Legion (M9 redesign): 6 Lesser Demons + 2 Infernal Imps at the boss's monster level (10: demon 94 HP / 8–14, imp 59 HP / 14–20), **no XP**, do not count as wave enemies. Vortices appear 0.4 s after the phase change (each further queued summon +1.5 s).

| Key (`summons.Legion`) | Value |
|---|---|
| formation.radius | 18 studs around the boss position at the start of the sequence (fixed afterwards) |
| formation.randomOffset | true – random ring rotation per summon |
| formation.minSeparation | 4 studs between summoned enemies |
| formation.minPlayerDistance | 6 studs from every living player |
| formation.edgeMargin | 6 studs inside the walls (walkable inset is 2) |
| relocation | invalid spots → nearest valid candidate (ring radii ×1, 0.8, 1.2, 0.6, 1.4, 0.45, 1.7, 2.1 × angle offsets 0, ±0.3, ±0.6, ±0.9, ±1.2 slot widths; then a spiral search up to 3 × radius); unplaceable spots are skipped |
| vortex.buildup | 0.8 s (molten circle opens, swirls, brightens) – **the enemy spawns at the end of the buildup** |
| vortex.eruption | 0.2 s (fire column, sparks, embers; cosmetic, no damage) |
| vortex.emergence | 0.4 s (the enemy finishes rising: `emergeTime`, instead of its normal spawnTime) |
| vortex.fade | 0.6 s (glow and embers fade) – total 1.8 s per vortex |
| `Bosses.DevWallOffset` | 8 studs (Studio "Summon Legion Near Wall / In Corner") |

Encounter: clearing wave 10 (`Arena.Waves.BossAfterWave`) → 3.5 s introduction → boss → victory (encounter completed). Boss XP only for the encounter boss (`Waves.AwardExperience`); dev-spawned bosses follow `Debug.DevEnemiesAwardXp` (false).

### HUD – `src/shared/Config/HUD.luau` (UI, not balance)

Designed at 1080p, scaled by viewport height (0.6–1.5×); fill smoothing sharpness 10.
Level-up (M6): banner 2.6 s, level-ups within 0.6 s of an open banner merge, beam 26 studs high, ring 3 → 16 studs over 1.1 s. The level-up sound moved to `Config/Audio` (M9).

### Audio – `src/shared/Config/Audio.luau` (M9, mix revised in M9.1) [Preliminary, not a verified mix]

Default player volumes (percent, settings panel −/+ in 10 % steps, session-local): **Master 80, Music 40, Combat 80, Environment 40, UI 60**.

**Effective volume = Master% × Category% × base volume × ducking multiplier** (`Util/AudioMath.effectiveVolume`). Positional sounds are additionally attenuated by distance from the listener, which sits at the local character (M9.1). Base volumes are the owner's preliminary starting list (M9.1) – **not measured or listened to**; adjust with the Studio Audio Mixer and copy "Print Mix Config" values back here and into `Config/Audio`.

Pool: 24 one-shot Sounds, reclaimed when the sound stops (at most 8 s). Priority slot caps: Low 8, Normal 18, High/Critical 24; a full pool lets a sound interrupt a strictly lower-priority sound (lowest priority first, then oldest). Music crossfade 2 s. Victory sting starts 1.2 s after BossDeath (client only). `Max`/`interval`/`window` = per-sound throttle (max starts within the window, minimum seconds between starts).

| Key | Category | Base | Priority | 3D (rolloff) | Max | Interval (s) | Window (s) | Pitch ± |
|---|---|---|---|---|---|---|---|---|
| HolyBoltCast | Combat | 0.35 | Normal | Skill | 4 | 0.05 | 0.6 | 0.06 |
| HolyBoltImpact | Combat | 0.45 | Normal | Skill | 5 | 0.05 | 0.5 | 0.08 |
| FoJBuildup | Combat | 0.55 | Normal | Skill | 3 | 0.08 | 1.0 | 0.05 |
| FoJImpact | Combat | 0.85 | High | Skill | 3 | 0.07 | 0.8 | 0.06 |
| CriticalHit | Combat | 0.60 | Normal | 2D | 2 | 0.10 | 0.5 | 0.05 |
| PlayerDamaged | Combat | 0.65 | High | 2D | 1 | 0.25 | 0.5 | 0.05 |
| PlayerDeath | Combat | 0.80 | Critical | 2D | 1 | 1 | 3 | 0 |
| Dodge | Combat | 0.40 | Normal | 2D | 2 | 0.10 | 0.5 | 0.05 |
| LevelUp | UI | 0.75 | High | 2D | 1 | 0.5 | 2.5 | 0 |
| DemonAttack | Combat | 0.30 | Low | Enemy | 3 | 0.10 | 0.6 | 0.10 |
| DemonDeath | Combat | 0.25 | Low | Enemy | 3 | 0.08 | 0.8 | 0.12 |
| ImpFireballCast | Combat | 0.40 | Normal | Enemy | 3 | 0.10 | 0.6 | 0.10 |
| EnemyProjectileImpact | Combat | 0.45 | Normal | Enemy | 3 | 0.08 | 0.5 | 0.10 |
| BossIntro | Combat | 0.75 | Critical | 2D | 1 | 2 | 4 | 0 |
| BossSlam | Combat | 0.80 | High | Boss | 1 | 0.3 | 1.5 | 0.04 |
| BossCleave | Combat | 0.80 | High | Boss | 1 | 0.3 | 1.0 | 0.05 |
| BossNova | Combat | 0.80 | High | Boss | 1 | 0.3 | 1.5 | 0 |
| SummonVortex | Combat | 0.35 | Normal | Boss | 2 | 0.08 | 1.2 | 0.08 |
| SummonEruption | Combat | 0.50 | Normal | Boss | 2 | 0.08 | 1.0 | 0.08 |
| PhaseTransition | Combat | 0.80 | High | 2D | 1 | 1 | 2.5 | 0 |
| BossDeath | Combat | 0.90 | Critical | 2D | 1 | 2 | 4 | 0 |
| Victory | Music | 0.95 | Critical | 2D | 1 | 2 | 6 | 0 |
| UIClick | UI | 0.20 | Normal | 2D | 3 | 0.05 | 0.3 | 0 |
| UIOpen | UI | 0.22 | Normal | 2D | 2 | 0.10 | 0.4 | 0 |

Loops: Music.Normal 0.25, Music.Boss 0.30 (Music); Ambient.Lava 0.12, Ambient.Portals 0.10 (Environment).

RollOff profiles (studs from the listener at the character; full volume within min, silent beyond max, inverse-tapered): **Skill 40 → 200**, **Enemy 15 → 120**, **Boss 90 → 320**.

Ducking (multipliers while the sound plays; overlapping requests use the lowest, never compound; cleared on encounter reset; player settings untouched):

| Trigger | Music | Ambience | Low one-shots | Fade-in (s) | Hold (s) | Restore (s) |
|---|---|---|---|---|---|---|
| Victory | 0.25 | 0.4 | 0.4 | 0.15 | 5 (≤ sound length) | 0.8 |
| BossDeath | 0.4 | 0.5 | 0.4 | 0.15 | 2.5 | 0.8 |
| PlayerDeath | 0.5 | 0.6 | 0.5 | 0.15 | 2 | 0.8 |
| BossIntro | 0.5 | 0.7 | 0.7 | 0.15 | 2.5 | 0.8 |
| PhaseTransition | 0.6 | 0.8 | 0.6 | 0.1 | 1.2 | 0.6 |

Studio Audio Mixer step: 0.05. Diagnostics log: last 200 requests.

**Default character sounds (fix after P2.1, technical, not balance):** `Audio.DefaultCharacterSounds` – names Climbing, Died, FreeFalling, GettingUp, Jumping, Landing, Running, Splash, Swimming under HumanoidRootPart/Head are disabled; no replacement footsteps.

### Visual quality – `src/shared/Config/Quality.luau` (M9) [Preliminary, cosmetic only]

| Preset | Particles × | Trails | Trail length × | Afterimages | Projectile lights | Effect-light cap | Environment × | Ambient particles | Crit pop × |
|---|---|---|---|---|---|---|---|---|---|
| Low | 0.35 | off | 0.5 | 1 | off | 4 | 0.35 | off | 0.8 |
| Medium | 0.7 | on | 0.75 | 2 | off | 10 | 0.7 | on | 1 |
| High (default) | 1 | on | 1 | 3 | on | 18 | 1 | on | 1.15 |

Essential bursts never scale below 1 particle (`VisualQuality.scaledCount`). Telegraphs, markers and projectiles are identical at every level.

### Visual effects – `src/shared/Config/Effects.luau` (M9) [Preliminary, cosmetic only]

Particle kinds (High-quality burst counts): HolySpark 10, GoldenDust 16, Embers 12, Ash 6, Eruption 14, MoltenSparks 14, Rubble 10, DodgeDust 12; 3 pooled emitters per kind; 18 pooled effect lights. Vortex: radius 2.8, 3 swirl arms, swirl 7 rad/s accelerating ×3.5, column 9 studs. Holy Bolt: core 0.55 × glow, trail 0.16 s, cast flash 2.2, impact flash 4.5. Flame of Judgment: light brightness 3 (was 6), flash 3, max 6 spark bursts per frame. Death: dissolve 0.5 s, 6 ash, 8 embers. Boss: slam 10 rocks + 22 embers, cleave arc 14 segments, nova 3 buildup rings, phase pulse 46 (phase III 70), death 5 eruptions over 2.2 s. Level-up: 2 rings, 24 dust. Environment: 20 Hz updates, lava pulse 0.9 rad/s, 10 streams per moat side at 6 studs/s, 10 bubbles every 0.35 s, small eruption every ~2.5 s, embers 6/s per moat side, ash 2/s (all × the preset's environment / particle factor).

### Items – `src/shared/Config/Items/*` (P2.1) [Preliminary, first-pass values, untested in play]

Items have **no gameplay effect yet** (no equipping); these numbers only shape generation and tooltips. Rules and formulas: ITEMIZATION_DESIGN §10.

**General (`Items.luau`)**

| Value | Setting |
|---|---|
| Item level | 1–255 |
| Quality | 0–20 % (quality targets: weapons physical damage; armour pieces and shields armour + evasion) |
| Rarity weights | Normal 60 / Magic 30 / Rare 10 (`increasedRarity` scales Magic and Rare) |
| Magic | max 1 prefix + 1 suffix; 50 % chance of two affixes |
| Rare affix count weights | 3: 40, 4: 35, 5: 15, 6: 7, 7: 2, 8: 1 (capped by capacity, minimum 3) |
| Affix tiers | T5–T1 (T0 reserved for uniques/runes) |
| Requirement factor | level requirement = max(base level, floor(highest affix tier ilvl × 0.6)) |
| Resistance cap | 75 % (hard maximum 90 %) – `Stats.luau` |
| Batch limit (Inspector) | 1,000 items, 1 s cooldown |
| Rarity colours | Normal 200,200,200 · Magic 110,140,255 · Rare 240,210,90 · Unique 214,130,54 |

Capacities per category: ITEMIZATION_DESIGN §10.3.

**Bases (`Bases.luau`) – 40 bases.** Weapons: physical damage min–max @ attacks per second (base crit 5 % unless noted in the file). Armour: base armour / evasion.

| Base | Type | Level | Values |
|---|---|---|---|
| Rusted Sword | Sword | 1 | 4–9 @ 1.45 |
| Iron Hatchet | Axe | 4 | 6–12 @ 1.3 |
| Infernal Cleaver | Axe | 58 | 30–62 @ 1.25 |
| Templar Mace | Mace | 45 | 26–42 @ 1.3 |
| Glass Shank | Dagger | 3 | 3–12 @ 1.5 |
| Obsidian Fang | Dagger | 64 | 14–56 @ 1.5 |
| Bone Claw | Claw | 5 | 4–10 @ 1.6 |
| Hellhound Talon | Claw | 52 | 18–40 @ 1.6 |
| Ashwood Wand | Wand | 2 | 3–6 @ 1.4 |
| Seraphic Wand | Wand | 70 | 12–22 @ 1.4 |
| Acolyte Sceptre | Sceptre | 6 | 6–10 @ 1.25 |
| Archon Sceptre | Sceptre | 95 | 38–62 @ 1.25 |
| Worn Greatsword | Greatsword | 4 | 10–22 @ 1.3 |
| Celestial Greatsword | Greatsword | 85 | 70–130 @ 1.35 |
| Reaver Greataxe | Greataxe | 30 | 32–60 @ 1.2 |
| Stone Maul | Warhammer | 8 | 14–28 @ 1.1 |
| Abyssal Warhammer | Warhammer | 140 | 110–190 @ 1.1 (implicit 15–20 % increased local physical damage) |
| Pilgrim Staff | Staff | 1 | 6–14 @ 1.2 |
| Staff of the Seraphim | Staff | 110 | 40–80 @ 1.2 |
| Short Bow | Bow | 1 | 4–12 @ 1.5 |
| Sunfire Longbow | Bow | 66 | 28–80 @ 1.4 |
| Wooden Buckler | Shield | 1 | block 20 %, armour 12, evasion 8 |
| Seraphic Aegis | Shield | 90 | armour 220 |
| Votive Focus / Halo Focus | Focus | 3 / 75 | implicits only |
| Hide Quiver | Quiver | 2 | implicits only |
| Leather Cap / Crusader Helm | Helmet | 1 / 48 | evasion 15 / armour 160 |
| Novice Robe / Seraph Plate / Abyssal Carapace | Body Armour | 1 / 68 / 160 | evasion 10 / armour 480 / armour 520 + evasion 520 |
| Cloth Wraps / Templar Gauntlets | Gloves | 1 / 55 | evasion 8 / armour 110 |
| Pilgrim Sandals / Infernal Greaves | Boots | 1 / 62 | evasion 10 / armour 90 + evasion 90 |
| Rope Belt / Gatekeeper's Chain | Belt | 1 / 70 | implicits only |
| Bone Amulet | Amulet | 1 | implicits only |
| Iron Ring / Ruby Ring | Ring | 1 / 12 | implicits only |

Implicits, attribute requirements, minimum item levels and drop weights: see the file.

**Affixes (`Affixes.luau`) – 35 families, 170 tiers.** Format `T<tier> (min item level): roll range`. Percentages are fractions in the file (0.15 = 15 %). Added damage is `min range / max range`.

| Family | Kind | T5 | T4 | T3 | T2 | T1 |
|---|---|---|---|---|---|---|
| LocalAddedPhysical | Prefix | (1) 1–2 to 3–5 | (13) 3–5 to 6–9 | (33) 6–9 to 11–16 | (68) 10–14 to 18–25 | (125) 15–20 to 27–36 |
| LocalPhysicalPct | Prefix | (1) 15–24 % | (12) 25–39 % | (30) 40–64 % | (65) 65–99 % | (135) 100–139 % |
| LocalPhysicalAccuracy | Prefix | (1) 15–19 % + 16–20 | (20) 20–24 % + 21–46 | (40) 25–34 % + 47–72 | (75) 35–44 % + 73–97 | – |
| LocalAddedFire | Prefix | (2) 1–2 to 3–4 | (14) 3–5 to 7–10 | (32) 6–9 to 13–18 | (62) 10–14 to 20–28 | (110) 16–22 to 32–42 |
| LocalAddedCold | Prefix | (2) 1–2 to 3–4 | (14) 3–4 to 6–9 | (32) 5–8 to 11–16 | (62) 9–12 to 18–25 | (110) 14–19 to 28–38 |
| LocalAddedLightning | Prefix | (2) 1 to 4–6 | (14) 1–2 to 10–14 | (32) 1–3 to 20–28 | (62) 2–4 to 32–44 | (110) 3–6 to 50–64 |
| LocalAddedHoly | Prefix | (5) 1–2 to 3–4 | (18) 3–5 to 6–9 | (38) 5–8 to 11–16 | (70) 9–13 to 18–26 | (120) 14–20 to 28–40 |
| LocalAddedChaos | Prefix | (20) 2–4 to 6–9 | (45) 5–8 to 11–16 | (80) 9–13 to 18–26 | (140) 14–20 to 28–40 | – |
| SpellDamagePct | Prefix | (1) 10–19 % | (15) 20–34 % | (35) 35–54 % | (70) 55.0–79 % | (140) 80–109.0 % |
| AddedPhysicalAttacks | Prefix | (3) 1 to 2–3 | (18) 2–3 to 4–5 | (40) 3–4 to 6–8 | (78) 5–6 to 9–11 | (130) 7–8 to 12–15 |
| MaxLife | Prefix | (1) 10–19 | (18) 20–34 | (40) 35–54 | (75) 55–79 | (150) 80–99 |
| MaxMana | Prefix | (1) 10–19 | (15) 20–34 | (36) 35–49 | (70) 50–64 | (120) 65–79 |
| LocalArmourFlat | Prefix | (1) 8–20 | (16) 21–45 | (36) 46–90 | (72) 91–150 | (130) 151–220 |
| LocalArmourPct | Prefix | (3) 15–26 % | (18) 27–42 % | (38) 43–64 % | (72) 65–91 % | (135) 92–110.0 % |
| LocalEvasionFlat | Prefix | (1) 8–20 | (16) 21–45 | (36) 46–90 | (72) 91–150 | (130) 151–220 |
| LocalEvasionPct | Prefix | (3) 15–26 % | (18) 27–42 % | (38) 43–64 % | (72) 65–91 % | (135) 92–110.0 % |
| MovementSpeed | Prefix | (1) 10 % | (15) 15 % | (40) 20 % | (85) 25 % | (160) 30 % |
| LocalAttackSpeed | Suffix | (1) 5–7.0 % | (15) 8–10 % | (35) 11–13 % | (70) 14.0–16 % | (120) 17–20 % |
| CastSpeed | Suffix | (2) 5–8 % | (16) 9–12 % | (36) 13–16 % | (72) 17–20 % | (125) 21–26 % |
| LocalCritChance | Suffix | (1) 10–14.0 % | (18) 15–19 % | (38) 20–24 % | (74) 25–29.0 % | (128) 30–38 % |
| GlobalCritChance | Suffix | (5) 10–19 % | (20) 20–29.0 % | (42) 30–39 % | (80) 40–49 % | (140) 50–60 % |
| CritMultiplier | Suffix | (8) 0.1–0.14 | (22) 0.15–0.19 | (45) 0.2–0.24 | (82) 0.25–0.29 | (150) 0.3–0.38 |
| LifeRegen | Suffix | (1) 1–2 | (18) 2.1–4 | (38) 4.1–7 | (72) 7.1–11 | (130) 11.1–16 |
| ManaRegen | Suffix | (2) 10–19 % | (18) 20–29.0 % | (38) 30–44 % | (72) 45–59 % | (125) 60–75 % |
| Strength | Suffix | (1) 8–12 | (11) 13–17 | (30) 18–22 | (60) 23–27 | (110) 28–35 |
| Dexterity | Suffix | (1) 8–12 | (11) 13–17 | (30) 18–22 | (60) 23–27 | (110) 28–35 |
| Intelligence | Suffix | (1) 8–12 | (11) 13–17 | (30) 18–22 | (60) 23–27 | (110) 28–35 |
| AllAttributes | Suffix | (1) 1–4 | (20) 5–8 | (44) 9–12 | (80) 13–16 | (145) 17–20 |
| FireResistance | Suffix | (1) 6–11 | (12) 12–17 | (30) 18–23 | (55) 24–29 | (90) 30–35 |
| ColdResistance | Suffix | (1) 6–11 | (12) 12–17 | (30) 18–23 | (55) 24–29 | (90) 30–35 |
| LightningResistance | Suffix | (1) 6–11 | (12) 12–17 | (30) 18–23 | (55) 24–29 | (90) 30–35 |
| HolyResistance | Suffix | (10) 5–9 | (28) 10–15 | (50) 16–21 | (85) 22–27 | (140) 28–33 |
| ChaosResistance | Suffix | (16) 5–10 | (36) 11–15 | (60) 16–20 | (100) 21–25 | (165) 26–30 |
| LifeOnHit | Suffix | (8) 2–3 | (24) 4–6 | (50) 7–10 | (90) 11–14 | – |
| LocalBlock | Suffix | (5) 1–2 | (30) 3–4 | (70) 5–6 | – | – |

Resistances, block and life regeneration are flat points (resistance 30 = +30 %). Tier weights (T5 most common → T1 rarest, e.g. 1000/800/500/200/50 for most families), modifier groups, tags and allowed categories: see the file.

**Unique fixture (`Uniques.luau`):** Dawnbreaker (T5, Rusted Sword, min item level 1): 40–60 % increased local physical damage, adds 2–4 to 6–9 holy damage, 3–5 life on hit.

### Inventory & equipment – `src/shared/Config/Inventory.luau` (P2.2) [Preliminary]

| Value | Setting |
|---|---|
| Inventory capacity | 60 slots (6 × 10), one item per slot, no stacking; saved capacities bounded 60–240 |
| Ring rule | right-click with both rings occupied replaces Ring 1 |
| Requests | 12 burst, 8 per second per player; one in flight on the client; 3 s timeout → re-sync |
| Sort | category (weapons → off-hands → armour → accessories) → rarity (Unique, Rare, Magic, Normal) → item level desc → base name → id |
| Quarantine | at most 50 entries per character |
| Movement speed multiplier | clamped 0.5–2.0; validator keeps the higher speed for 1.5 s after a decrease |
| Dev fill | at most 60 random items, item level 1–100 (Studio only) |

**Equipment stats (`Util/CharacterStats`, P2.2).** Only global modifiers of active items; summed once per change (StatAggregator source *Items*).

- `maxLife = max(1, round((base + level + attributes + Σflat) × (1 + Σincreased) × Πmore))`; same for `maxMana` (min 0).
- `lifeRegen += Σflat life regeneration`; `manaRegen = base × (1 + Σincreased mana regeneration)`.
- `increasedSpellDamage += Σincreased spell damage` (Spell skills); `increasedHolyDamage += Σincreased Holy damage` (skills dealing Holy damage). Both join the skill's other increased modifiers additively in `SkillResolver`.
- Critical strikes: `critChance = clamp(base × (1 + Σincreased crit chance), 0, 1)`; `critMultiplier = base + Σflat crit multiplier` (e.g. 1.5 + 0.30 = 1.8).
- `increasedCastSpeed += Σincreased cast speed` – shortens Spell **cast time only, never cooldowns** (Flame of Judgment's cooldown is unchanged).
- `movementSpeedMultiplier = clamp(1 + Σincreased movement speed, 0.5, 2.0)`; walk speed = 20 × multiplier.
- Resistances (Fire, Cold, Lightning, Holy, Chaos): Σflat (+ all elemental for Fire/Cold/Lightning), capped at `min(90, 75 + max resistance)`. **Display only – no damage mitigation in P2.2.**
- Strength / Dexterity / Intelligence / all attributes → bonus attribute points (all attributes adds to Strength, Dexterity, Intelligence and Vitality).
- Resources keep absolute values, clamped to new maxima (no refill or healing on equip). Level-ups still refill.

**Dev kits (`Shared/Inventory/DevLoadouts`, Studio only, not balance):** Starter (item level 5, Normal/Magic T5), Archangel caster (item level 40, T4/T5 spell damage, cast speed, crit, mana, movement, resistances), High-level (item level 160, T1/T2, late requirements). Every value is the midpoint of its range.

### Hotkeys – `src/shared/Config/Hotkeys.luau` (fix during P2.2, input – not balance)

I = Inventory, O = Settings, C = Character sheet, F4 = Developer dashboard (Studio only). ContextActionService priority 3000 (Roblox's default camera: 2000). Studio logs one Output line per hotkey press (`LogPressesInStudio = true`).

### Settings – `src/shared/Config/Settings.luau` and `UITheme.luau` (P2.1, UI – not balance)

Camera distance default 70 studs (slider 40–110, step 1); wheel zoom on; damage numbers on; splash numbers on; volume slider step 1 %. Volume defaults stay in `Config/Audio.DefaultVolumes`, quality default in `Config/Quality`. Settings are session-only (not saved). UI scale: reference height 1080, clamped 0.7–1.25.

### Debug – `src/shared/Config/Debug.luau`

AimMarker: Enabled = true, StudioOnly = true, Diameter = 2, red-orange neon.
DevEnemiesAwardXp = false (M6): dev-spawned demons and imps give no XP.
MixedGroup (M7): 12 Lesser Demons + 6 Infernal Imps for "Spawn Mixed".
