# ARMAGEDDON – Wing Progression Design: Celestial Ascension

> **Status: design documentation only (approved by the owner 2026-12-06).** Nothing in this document is implemented. Celestial Ascension is its own future Phase 2 milestone (ROADMAP.md); it is **not** part of P2.1. Every number, resource name, success rate, cost and formula below is **[Preliminary]** or **[Open]**. Tags follow `GAME_DESIGN.md`: **[Approved]**, **[Preliminary]**, **[Open]**.
>
> **This decision supersedes** every earlier proposal involving randomly dropped wing equipment, wing affixes, tradable wings and enchantment transfers.

## 1. Summary [Approved]

- Every character starts with a **permanent pair of basic angel wings**.
- Wings are a **dedicated character progression system** with their own slot in the equipment panel. They are **not ordinary inventory items**.
- The wing progression system is called **Celestial Ascension**: six tiers (T5 → T0), each with enchantment levels **+0 to +9**, upgraded with gold and dedicated **account-bound** materials.
- **T0 Divine Wings +9** is the maximum intended wing progression.

## 2. What wings are not [Approved]

Wings:
- never drop from monsters;
- cannot be traded, sold, discarded or destroyed;
- cannot be replaced by random equipment;
- do not use ordinary random equipment affixes.

Wings are therefore separate from ordinary item generation, inventory, crafting, unique drop pools and the T5–T0 unique/rune drop weights (ITEMIZATION_DESIGN.md). They never pass through the inventory/trade transaction service as items.

## 3. Tier hierarchy [Approved names; values Preliminary]

| Tier | Name | Enchantment levels | Intended stage ([Preliminary]) |
|---|---|---|---|
| (start) | Basic angel wings | – ([Open] whether the start state is its own tier or "T5 before awakening") | new character |
| T5 | **Awakened Wings** | +0 … +9 | campaign / early levelling |
| T4 | **Guardian Wings** | +0 … +9 | late campaign / early endgame |
| T3 | **Seraphic Wings** | +0 … +9 | endgame |
| T2 | **Exalted Wings** | +0 … +9 | advanced endgame |
| T1 | **Celestial Wings** | +0 … +9 | deep endgame |
| T0 | **Divine Wings** | +0 … +9 | maximum progression |

Naming notes:
- The T5–T0 scale mirrors the unique/rune scale so players read it the same way (T0 = top). As with runes, only **T0** carries the name **Divine** (Divine Wings, Divine Runes).
- Some names are shared with rune tiers (Exalted, Celestial). They are always shown with their noun (Exalted *Wings*, Exalted *Rune*). [Open] whether to rename if playtests show confusion.
- [Open] how basic angel wings relate to T5 (an initial "awaken" step, or the basic wings are simply T5 +0 with a different name).

## 4. Enchanting (+0 → +9) [Approved principles; mechanics Preliminary/Open]

- Each attempt costs **gold** and **dedicated account-bound materials**.
- Enchanting involves **RNG**. Upgrades get progressively harder: lower success chance, rising gold cost and increasingly rare materials.
- The earliest upgrades are accessible to new players; the highest ones require substantial endgame investment.
- **A failed upgrade may consume gold and materials but never destroys the wings.**
- **[Open]:** downgrade on failure (and from which level), exact success rates, protection resources, pity / failure-streak compensation, material costs, gold costs.

Illustrative curve only (not balance – shows the intended shape):

| Step | Success chance (illustrative) | Materials (illustrative) |
|---|---|---|
| +0 → +3 | high | common tier materials |
| +3 → +6 | medium | common + uncommon |
| +6 → +9 | low | uncommon + rare |
| T0 +6 → +9 | very low | genuinely rare top-tier materials |

## 5. Tier ascension [Approved principles; requirements Preliminary/Open]

- Reaching **+9** unlocks the *opportunity* to ascend to the next tier.
- Ascension needs **additional resource and progression requirements** ([Open]: e.g. character level, campaign/Abyss milestones, boss kills, ascension-specific materials).
- **A successful ascension is permanent** (tier never goes down).
- [Open] whether ascension itself can fail (it must never destroy the wings or drop the tier).
- **No-regression rule [Approved]:** the next tier at **+0** must **not** be weaker in core wing stats than the previous tier at **+9**. Formally, for every core stat `s`: `stat(tier+1, +0) ≥ stat(tier, +9)`. A unit test will enforce this on the config once implemented.

## 6. Stats [Approved principles; stats and values Open]

- Wing stats are determined **only by tier and enchantment level** – deterministic, no random rolls, no affixes.
- [Open] which core stats wings give (candidates: life, mana, a defensive stat, movement speed, a damage or cast-speed bonus). Stats must stay modest enough that items, runes and skills remain the main build drivers.
- Wing stats enter the character's stat calculation as **their own modifier source** ("wings"), next to attributes, items, passives and runes; they never pretend to be an item.
- **Future specializations:** leave room for a later, deliberately chosen specialization (e.g. offence / defence / utility path, or per-class variants). Specializations must be player choices or fixed unlocks – **never random affixes**. [Open] design and timing.

## 7. Visuals [Approved principles]

- **Each tier has a distinct appearance.**
- **Enchanting milestones** add cosmetic distinctions: glow, particles, animated energy, trails ([Preliminary] milestones, e.g. +3, +6, +9).
- The final appearance should communicate the player's long-term progression at a glance (T0 +9 instantly recognisable).
- **Asset pipeline:** support imported meshes, textures, rigged models and animations (MeshParts, SurfaceAppearance, Bones/Motor6D rigs, Animation assets) – not restricted to procedural Roblox Parts. Visual definitions live in a config table per tier and milestone (asset ids, attachment, effects), so art can be swapped without code changes. Procedural parts are allowed only as placeholders.
- Effects follow the existing visual quality presets (Low/Medium/High) and must never hide combat telegraphs.
- **Cosmetic wing skins** may come later. They change appearance only and **never provide gameplay power** (the tier/level stats stay the same; [Open] whether the progression glow is still shown on top of a skin).

## 8. Account-bound resources [Approved principles; names Preliminary]

- All dedicated wing upgrade materials are **account-bound**: they cannot be traded, gifted or sold to other players.
- They are **earned through gameplay only**. Potential sources: normal monsters, elite monsters, boss encounters, Deep Abyss encounters, advanced endgame challenges.
- The highest-tier materials are **genuinely rare**.
- Material names, drop rates and sources per tier are [Preliminary]/[Open].
- [Open] whether materials are shared across all characters of the account, and how they interact with Trade / SSF modes (they are never tradable, so neither mode can gain an advantage through trading).

## 9. Monetization [Approved]

- **Never** sell upgrade materials, guaranteed success, protection, ascension or any wing progression for Robux.
- Only cosmetic wing skins (appearance only, no power) may ever be sold (GAME_DESIGN §18).

## 10. Architecture and security (future implementation) [Approved principles]

- **Separate system:** a dedicated server-side wing service (name [Preliminary], e.g. `WingService`) owns wing tier, enchantment level and upgrade transactions. It is independent of item generation, inventory, crafting and drop pools.
- **Persistence (per character):** `wings = { tier, level, specialization? }` in the versioned save schema. **Per account:** wing material balances, account-bound. Phase 1 has no DataStore; the persistence approach is decided before this milestone (PHASE1_REPORT §10).
- **Server-authoritative, atomic upgrades:** the client sends only an intent (`RequestWingEnchant(requestId)` / `RequestWingAscend(requestId)`). The server validates rate limit → request id (fresh, idempotent) → current tier/level and eligibility → gold and materials → rolls the outcome with a **server-side RNG** → deducts costs and applies the result in **one in-memory transaction** → records a transaction entry (id, character, before/after, outcome) → replies. Any failure leaves gold, materials and wings unchanged. A replayed request id is ignored.
- Clients never send costs, chances, outcomes or stat values. Success chances shown in the UI come from shared config, but the server is the only authority.
- **Invariants (to be unit-tested):** tier never decreases; level stays in 0–9; wings can never be removed; no-regression rule holds for the config; costs never go negative; failed attempts never destroy wings.
- Wing state is replicated to all clients for visuals (tier, level, specialization, cosmetic skin id) – appearance only.

## 11. Compatibility requirements for P2.1 (ordinary itemization)

P2.1 does **not** implement wings. It must stay compatible with them:
1. The ordinary equipment slot list (GAME_DESIGN §12) does **not** contain wings; item generation can never create a wing item.
2. The equipment panel reserves space for a **separate permanent Wings slot** (it may show basic angel wings or stay empty until Celestial Ascension).
3. The stat aggregation pipeline accepts additional **modifier sources** besides items, so a "wings" source can be added later without changes to item code.
4. The inventory/transaction service never accepts wings as an item.

## 12. Open questions [Open]

- Core wing stats and values per tier/level; the exact no-regression margin.
- Success rates, gold costs, material costs, downgrade rules, protection resources, pity rules.
- Material names, sources and drop rates; whether ascension uses special materials.
- Ascension progression requirements; whether ascension can fail.
- Basic angel wings vs T5 Awakened Wings.
- Specialization design and timing.
- Enchanting milestone effects and which levels get them.
- Material sharing across characters; Trade/SSF interaction.
- Where enchanting happens (UI panel anywhere, or an NPC in the Celestial Sanctuary).
