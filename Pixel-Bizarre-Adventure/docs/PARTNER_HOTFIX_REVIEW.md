# Partner hotfix playtest review

Source is `pba-hotfix-playtest.rbxlx`. The comparison used the common Git base `c4d8e00` to identify partner work and the local foundation `d3b51d3` to resolve overlaps. The two place exports each contain 161 instances. The partner export has 47 changed or new scripts relative to the common base. The audit workspace preserves the extracted scripts and a per-file change inventory.

## Integrated

| Area | Changes brought into the review build |
| --- | --- |
| Title and settings | Menu transitions and hover art, smaller character cards with level frames, better server picker wording, and four settings tabs with live audio previews. Boot and menu sounds use the same mixer, with 50% default master volume. |
| Tutorial presentation | Year card, staged speaker reveals, portrait framing, transitions, and a blended battle horizon. The existing battle and save flow remains the authority for outcomes. |
| Campaign map and results | Map selection, node and Castle presentation, and cleaner results. The recruit card stays with its offer or the current recruitment. The damage breakdown reads the server combat log and is scoped to the result's encounter, including fighters from prior waves seen by the client. |
| Bag and stations | Level frames, Bag backdrop controls, station backdrop support, simplified station headers, and separate Cyberware purchase and implant tabs. |
| Public Hub | Player bodies pass through each other. Late character attachments enter the same collision group. Map walls and no-jump handling keep their existing behavior. |

## Follow-up from partner scripts

| Area | Finding and remaining work |
| --- | --- |
| Slot and save overlap | The partner place uses older slot and campaign storage paths, with Studio fallback to memory. Foundation already has per-character routing and explicit handling of slot-list errors. Keep that backend for the integrated build. The reported published empty-slot issue still needs a Roblox server-restart test with existing and fresh characters. |
| Parallel story routes and Part 4 | The partner adds side-by-side route unlocks keyed to Dungeon 3. The lineage ledger processes Castle events in order, and the current foundation repairs saves from premature Castle unlocks. Route changes need a shared design decision and a revised ledger model before import. |
| Difficulty, path choices, and combat rewards | The partner adds Hard/Extreme scaling and a multi-step expedition UI. Some client choices award Yen via the development action and describe buffs that lack an authoritative effect. Keep the map polish and current start options. Move state, rolls, rewards, and validation to the server before adding this flow. |
| Developer tools | The partner adds a separate panel with level overrides, skips, and currency tools. It duplicates the planned test controls and writes to normal progression. Review it independently with explicit developer permissions and isolated test state. |
| Combat pacing and HUD | The partner adds Dario's Wife as a mid-fight reinforcement, faster QTE timing, additional enemy squads, HUD repositioning, defensive timing visuals, and motion. These overlap with the current R6 scale, authored moves, Stand animation, and campaign rules. Review combat tuning as a separate change with targeted scenarios. Damage tracking is already adapted into Results. |
| Hub and menus | The partner adds vehicle interactions, an expanded Hub, a gated-looking Bazaar and Holy War list, alternate map locations, and Part carousel effects. These need integration with the existing R6 Hub and live station contracts. The review includes collision and station polish. |
| Other presentation choices | Broad startup asset preloading, a global fractional pixel scale, and additional Creator flourishes were held for their own performance or visual pass. Preset R6 and clean slot loading remain in the combined build. |
| Enemy and station art | The source includes alternate names and encounters across multiple Parts and four station thumbnail references. The thumbnails are available to the selected UI. Review the encounter identities and bespoke abilities together so the UI does not advertise behavior the battle engine cannot deliver. |

## Verification

The local combined place is `PBA-Partner-Hotfix-Integrated-Review.rbxlx`. Rojo, strict shared analysis, and 23/23 Lune suites passed. The 19 edited or added Roblox client/server scripts compiled. Studio smoke testing opened Title Settings and its Audio tab, navigated to Character Select, and mounted the map, results, and tutorial views. It verified encounter-specific damage totals and self-collision filtering for the Hub player group. Full progression, multiplayer movement, mobile layout, production thumbnail loading, and the published save issue still need playtesting. The live Roblox place and save data were outside this review.


## Continuity follow-up · December 5, 2026

Compared the pre-integration foundation at `d3b51d3`, the partner source place, and the exact tree merged to `main` at `b38c09d`. No files from the foundation were deleted. The first merge carried the Creator and battle R6 renderer, battle scale, character-slot storage, authored moves and loadouts, Castle recovery, heir stat reset, and separate Stand clip playback. The other known local checkout had no uncommitted PBA changes in the status check. This comparison covers those sources and the supplied place. Studio edits outside them were not available in the source comparison.

| Finding | Follow-up |
| --- | --- |
| Some screens still displayed sprites or account outfits | Morioh now applies the player's saved preset skin and hair to its stepped R6 renderer. The account R6 remains the fallback for players whose saved appearance has not arrived. Tutorial cutscenes, saved slot previews, and player portraits now use the same custom R6. Creator framing stays tailored to its preview, and combat keeps its measured 57px body height. |
| Bag's stage location label was removed by the portrait update | Restored the place label. The imported backdrop selection now survives reopening during a campaign session, and the portrait refreshes when the saved appearance changes. Gear cosmetic buttons are disabled until they can apply a real override. |
| Tutorial, settings, and ground rendering | The year card appears above the blackout. The horizon blend belongs to the ground it fades with. Settings describe the controls, QTE timing, and pixel scaling actually present. |
| Other reviewed edges | Boss chest clicks are guarded during the animation and tracked by encounter. Hidden map rings stop animating, rebuilt rings and pulses are cleaned up, and Clinic tabs are hidden until the server unlocks the station. |
| Partner work still awaiting integration | Alternate route ordering, Dario's reinforcement and other encounter changes, faster QTEs, difficulty/reward experiments, alternate Hub interactions, administration, Bazaar/Holy War prototypes, and global fractional scaling remain in the supplied source place. Sections above explain the overlap or missing server rules. The two mapped station thumbnails remain. Bazaar and Catacombs are not added as production stations here, and approved image IDs are still needed to replace thumbnail references. |

Verification passed Rojo, strict shared analysis, and all 23 Lune suites. The 14 changed client scripts compiled. In the local Studio build, the R6 fixture verified saved skin and hair in Morioh, the tutorial cutscene and player portraits, in-place updates to the same Hub rig, the year card layer, and ground-blend ownership. The published character-slot persistence report still requires a separate live-server restart check.
