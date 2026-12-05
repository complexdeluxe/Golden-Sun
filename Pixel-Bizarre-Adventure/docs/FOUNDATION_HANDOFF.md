# PBA foundation handoff

## Local review candidate · December 4, 2026

Review branch `codex/pba-foundation`. It builds on the pending save, loadout, and VFX integration and includes the live stepped R6 Hub renderer. This is an unpublished Studio build for partner review.

| Area | Working in this candidate | Remaining |
| --- | --- | --- |
| Playable kits | Stand-origin characters can awaken the pilot Silver Chariot in Hub → Bag → Skills. Hamon-origin characters can equip Ripple Strike and Zoom Punch on the same screen. The server saves ownership and loadout and rejects unavailable or unequipped moves. | Full acquisition sources, all other Stand and technique kits, and a review of progression gates. |
| R6 | The Creator and battle display the saved skin and hair presets as R6 with reusable poses. Existing saves keep their appearance IDs and sprite fallback. The Hub uses the stepped Roblox account avatar renderer. | Use the character's saved look on the walking Hub model, add clothing and accessories, and compare framing with Stand sheets on desktop and phone. |
| Stand and VFX | Silver Chariot uses its own packed sheet where available. Hamon and Chariot have separate reusable effects, driven by confirmed battle results. The Emerald Splash renderer supports a dedicated sheet and has a fallback. | Assign and verify each Stand's real idle/attack sheet and frame rectangles. Complete approved projectile and impact sheets, and fill in asset IDs after upload. |
| Balance inventory | The partner plan has 45 Stand kits and 225 move concepts, technique and race design, 85 encounters, and 44 surname entries. The Stand audit exports each move and flags six explicit AoE multipliers over the draft per-target ceilings. | Translate draft rows into typed, executable moves in batches. Confirm each design with actual clear times, cooldown uptime, and counterplay. Surname buffs and passives still need implementation. |

## Pilot move numbers

Multipliers are applied to the existing base damage formula before timing, criticals, and mitigation. The server enforces the listed costs and availability.

| Kit | Move | Slot | Stamina | Power | Timing and effects |
| --- | --- | --- | ---: | ---: | --- |
| Hamon | Ripple Strike | Basic | 0 | 1.00× | No QTE. Applies Anti-Regen for one target turn on hit. Creature regeneration still needs integration. |
| Hamon | Zoom Punch | Skill | 2 | 1.15× | One check. One-turn cooldown. Interrupts an eligible windup and applies Anti-Regen on hit. |
| Silver Chariot | Rapier Jab | Basic | 0 | 1.00× | No QTE. Consistent short-range attack. |
| Silver Chariot | Reaper Pierce | Skill | 2 | 1.40× | One check. Two-turn cooldown. 15% chance to Bleed on hit, for two target turns at 2 HP per tick. |
| Silver Chariot | Lightspeed Jabs | Heavy | 3 | 1.70× | Three checks. Two-turn cooldown. Four visual strikes with a single damage roll. |
| Silver Chariot | Nothing Is Faster | Finisher | 0 | 2.00× | Requires and spends On Fire. Adds 15 percentage points of Precision for the attack. |
| Silver Chariot | Armor Off | Secondary draft | 0 | — | Draft for review. +20% Speed and +10 points of Critical Chance for two turns and −10 points of mitigation while active. Set up reusable timed self-effects and confirm turn-order behavior first. |

## Partner playtest

1. Open the review place file locally in Roblox Studio and press Play. Use the normal title and character creation flow.
2. In the Creator, switch skin tone, hair style, and hair color. Use Idle, Walk, and Guard. Check that the same look appears on the player in combat after creation.
3. On a fresh Part 3 character, finish the tutorial, pick the Stand origin, and open Hub → Bag → Skills → Awaken Starter Stand. Check that Rapier Jab is the basic and the named finisher has its own slot. Rejoin the same character and verify the Stand and loadout are still equipped. With the local Studio store, verify rejoin within the running server. A server restart requires a dedicated DataStore-enabled test place.
4. Start a Flag fight. Check that the player R6 stays readable alongside the Stand, Jab and Pierce display their thrust, and Lightspeed Jabs shows a distinct barrage. Check a dodge and Reduced Motion. Build On Fire in a longer fight to try the finisher.
5. On a Part 1 character, equip Ripple Strike as the basic and Zoom Punch as a skill. Verify the Hamon effects are distinct from the Stand effects.
6. Compare the combat skill scroll and hit cues on phone and desktop. Record the screen, character slot or origin, and action that reproduced any problem.

Verification for this branch is Rojo build, strict shared analysis, all 23 Lune suites, and Luau compilation of changed client/server files. The Studio smoke of the earlier local candidate verified Creator R6 presets, a complete tutorial battle, and a fresh Stand awakening through a real campaign fight. In the final candidate, a targeted Studio battle fixture rendered the saved R6 skin and hair, a separate Chariot sprite sheet, and the thrust effect after a real Rapier Jab resolution. Phone layout and the remaining animation looks still need playtesting.

## Delivery checklist

- [x] Demonstrate a fresh character earning a usable kit, keeping it on rejoin, and using its own basic and skills in campaign combat.
- [x] Prove the dedicated finisher slot, server ownership checks, saved moves, cooldown, status, and public On Fire behavior.
- [x] Reuse R6 preview and pose code and separate effects from the character art.
- [x] Validate the 225-row Stand design catalog and flag balance reviews.
- [ ] **Codex** adds a reusable secondary self-effect using Armor Off first. Then finish full Hamon and one non-Stand technique through the same ownership, loadout, QTE, and VFX path.
- [ ] **Codex** connects real unlock sources, admin grants and revokes, and mastery to the same server catalog. Finish stats from gear, race, techniques, mastery, and surname effects through the shared damage and mitigation caps. Keep the admin panel useful for tests while preserving server checks.
- [ ] **Claude** reviews this branch's visual changes with the Hub rework. Tune camera framing and the ground line across Creator, battle, and Hub. Add active loadout and selected-value confirmation to relevant screens, and validate phone readability.
- [ ] **Claude and Codex** agree on how the public Hub resolves other players' saved custom looks before applying the R6 preset renderer there. Keep rig and accessory reuse in the client renderer and replicate only the authorized appearance values.
- [ ] **Antigravity / art** prepares shared thrusts, trails, impacts, elemental bursts, and debuff cues, then checks each Stand's sheet and anchor against its in-game move list. Keep body animations simple and use separate effects or extra poses only where the move needs distinct readability. Inventory cleared MUGEN-derived assets alongside original effects before assigning them to the shipping manifest.
- [ ] **Partner review** checks creator, campaign, public Hub, saved-slot recovery, and mobile controls using the local candidate before a release decision.
- [ ] **Codex** backfills balance fixtures for all five Acts and reviews sample PvP matchups when those rules are ready. Include enough targets to exercise AoE, misses, interrupts, status expiry, repeatability, and bounds.

## Adding moves and assets

Use the existing design catalog for proposed numbers and `src/shared/Data/MoveCatalogData.luau` for implemented moves. A move needs an owning kit, stable ID, slot, stamina, power, timing, cooldown, target rule, effect duration and chance, acquisition gate, presentation clip, and fallback effect. A primary move can use the existing battle lifecycle. New combat mechanics need a reusable server-side handler and a deterministic case before the next kit depends on them.

Author art as a separate effect wherever it carries the move. Record the asset source, approved image ID, frame size and ordering, frames per second, aim anchor and ground line, draw layer, blend behavior, and fallback. Share one asset across moves where the silhouette and timing are readable. Track pending art as pending so an available move and an available sprite never get conflated.

Run `scripts/check.ps1` from the project root. Use `scripts/check_stand_design.ps1 -Catalog <path-to-stand-design.json> -Report <path-to-output.csv>` for design reviews. Pass `-FailOnBalanceReview` after approving or resolving the flagged rows. The audit distinguishes a complete draft from moves accepted by the runtime.


## Overnight continuity and sprite review

Use the newer local PBA-Foundation-Continuity-Review.rbxlx for these checks.

- The next Act unlocks after the preceding Castle is cleared. The story order for each origin stays the same. Saves with an early Castle victory recover without repeating battle rewards. Clearing the prerequisite applies the deferred lineage credit. A premature Castle defeat consumes zero recoveries.
- New heirs start with zero allocated stats on both voluntary and terminal transitions. The update applies on heir creation. Earlier allocations in existing saves are retained because the saved data does not identify their source.
- The client now supports the nine- and ten-frame Heavy and Finisher layouts separately. The Stand steps forward and returns after the clip completes. Reduced Motion plays the clip in place. Studio verified both frame maps, the 18-pixel step, and a Finisher visible beyond the former 0.32-second cutoff.
- The local candidate still has the mixed Polnareff/Chariot source art. AG is to prepare one local Stand-only sample, with an indexed contact sheet and confirmed timing and anchors, for integration after review.

Rojo, strict analysis, and all 23 Lune suites passed. The three edited Roblox client modules compiled, and the newer review place was tested locally in Studio.
