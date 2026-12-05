# ARMAGEDDON – Balance

Every value here is **[Preliminary]** unless marked otherwise. Values live in `src/shared/Config/` modules; this file documents them. When a config value changes, update this file in the same commit.

## Progression rules [Approved]

| Rule | Value |
|---|---|
| Max level | 255 |
| Attribute points per level | 3 (762 total at 255) |
| Skill points per level | 1 (254 total at 255) |
| Base HP/mana per level | small automatic increase (amount TBD in M2/M6) |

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
| RegenTickInterval | 0.1 s (server update rate) |
| RespawnDelay | 3 s |

HUD rounding: health rounds up while alive (never shows 0 while alive), mana rounds down (never shows unspendable mana).

### HUD – `src/shared/Config/HUD.luau` (UI, not balance)

Designed at 1080p, scaled by viewport height (0.6–1.5×); fill smoothing sharpness 10.

### Debug – `src/shared/Config/Debug.luau`

AimMarker: Enabled = true, StudioOnly = true, Diameter = 2, red-orange neon.
