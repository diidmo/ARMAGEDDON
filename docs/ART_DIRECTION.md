# ARMAGEDDON – Art Direction and Asset Workflow

> **Status:** created in P2.1 (2026-12-06). Describes the visual direction, the asset workflow and the planned **Art Pass A1** (a separate milestone, not started). Tags follow `GAME_DESIGN.md`: **[Approved]**, **[Preliminary]**, **[Open]**. Visual direction itself: GAME_DESIGN §17.

## 1. Current state [honest assessment]

- Everything visible today is **procedural placeholder art** built from Roblox Parts, engine materials and engine-bundled particle textures (M4/M9). It is not final artwork.
- **The current lava does not meet final quality.** It pulses and has streams, bubbles and eruptions, but it is flat neon geometry without directional flow, depth, foam/crust detail or waterfalls.
- Enemies, the boss and the arena architecture are simple part models. Items have **no icons and no 3D models**: every base has `visual = { icon = "" … }` in `Config/Items/Bases.luau`, and the Item Inspector shows text only.
- Audio uses 28 owner-supplied asset ids (M9). No image, mesh or animation asset ids exist in the project.

## 2. Rules [Approved]

1. **Never invent asset ids.** An `rbxassetid://` value is entered only after the owner has uploaded the asset and supplied the id. Empty strings mean "placeholder".
2. Never describe placeholder art as final.
3. Art must not hide combat readability: telegraphs, projectiles and enemy silhouettes stay clear at every quality preset (Low/Medium/High).
4. Visual definitions live in config tables (asset ids, attachment points, effects), so art can be swapped without code changes.
5. Performance budgets follow TECHNICAL_DESIGN §6; art is profiled before acceptance.
6. Wings: one distinct look per tier plus enchantment milestones (WING_PROGRESSION_DESIGN §7). Cosmetics never grant power.

## 3. Asset workflow [Approved steps; tools Preliminary]

| Step | What happens | Output |
|---|---|---|
| 1. Concept art | Silhouette, colour and mood sketches; owner approval before modelling. | Approved concept sheet |
| 2. External 3D | Modelling in an external tool (e.g. Blender): high-poly where useful, game mesh, UVs, rig for animated assets. | Source files (kept outside the Roblox repo or in a separate art repo) |
| 3. Mesh optimization | Triangle budget per asset class, LODs where needed, sensible collision fidelity, merged materials. | Game-ready FBX/OBJ |
| 4. Texture preparation | PBR maps (colour, normal, roughness, metalness) at sizes suited to the camera distance; emissive masks for glowing parts (lava, holy effects). | Texture set for `SurfaceAppearance` |
| 5. Studio import | Import with the 3D Importer as MeshParts; `SurfaceAppearance`; check scale against the character and the isometric camera. | Asset uploaded by the owner |
| 6. Asset registration | The owner provides the uploaded asset ids; they are added to the relevant config (e.g. `Bases.visual`, a future wing visual table, arena config) with a short note in an asset list in DEVELOPMENT.md (like *Audio assets*). | Config entry with a real id |
| 7. Equipment / animation integration | Attach to character attachments or Motor6D/Bones rigs; animations as Animation assets; hook into existing controllers (no gameplay logic changes). | Integrated visuals |
| 8. Visual testing | Owner checks in Studio at Low/Medium/High: readability, scale, lighting, performance, multiplayer appearance. Results recorded in DEVELOPMENT.md. | Accepted or revision list |

## 4. Art Pass A1 [Approved scope; separate milestone, not started]

A dedicated art milestone, scheduled by the owner independently of P2.1–P2.9 (ROADMAP.md). Planned content:

- **Arena architecture:** authored walls, pillars, gates and portal frames for the Infernal Arena.
- **Organic rock meshes** replacing block-shaped rocks and cliffs.
- **Floor textures:** cracked basalt / scorched stone with emissive cracks.
- **Directional flowing lava:** flow direction, crust, depth and edge glow (replacing the current pulsing neon lava).
- **Lava waterfalls** at the arena edge.
- **Detailed enemies:** Lesser Demon, Infernal Imp and The Gatekeeper as rigged meshes with animations.
- **Equipment models** for item bases (weapons, shields, armour pieces as visible gear).
- **Item icons** for every base (and later uniques), used by the inventory in P2.2+.
- **Wing models and animations** per Celestial Ascension tier, with enchantment milestone effects.

Acceptance criteria for A1 are written when it is scheduled; they will include the workflow step 8 checks and performance measurements.

## 5. Open questions [Open]

- Who produces the art (owner, commissioned artists, marketplace assets with suitable licences).
- Triangle and texture budgets per asset class (to be set after the Alpha performance measurements).
- Icon style (painted vs rendered 3D) and icon resolution.
- Whether A1 happens before or after P2.2 (item icons are useful for the inventory).
