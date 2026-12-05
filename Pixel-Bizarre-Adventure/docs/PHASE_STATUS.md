# Phase status

**Phases 0–6.1 backend milestones implemented.** The live campaign progression bridge and onboarding funnel are wired. Launch still requires player-facing integration and end-to-end playtesting.

## December 2 playability review

- The local combat integration build is based on GitHub `main` at `c4d8e00`. It includes the Character Select save changes, Emerald Splash playback with a pixel fallback, and the Bag's Skills loadout editor. The new character slots still need an isolated real DataStore restart check.
- The campaign snapshot exposes `loadout.equipped`, `loadout.available`, and `loadout.slotLimit` after Origin selection. Submit `SaveLoadout` through `CampaignRemotes.SubmitCampaignAction` with the snapshot's `sessionId` and `expectedRevision`, plus `loadout = { slotMoveIds, finisherMoveId? }`. Only the Hub may save a loadout. Defend is free and automatic. Keep Basic Strike in the selection for the current HUD. A successful reply returns the saved loadout.
- The current catalog covers the existing combat moves. The server validates the selection again for combat and rejects a move that is unavailable or unequipped. Stand-origin players and campaign companions no longer inherit Hamon Interrupt. The full technique and racial kits, personal Stand acquisition and equipping, combat mastery swaps, cyberware actives, and the full VFX pass are still pending.
- Next backend checkpoint is a fresh-player journey through starter acquisition, equipping origin-specific moves, seeing their combat effects, and retaining the build after rejoin. Keep admin and preview selections outside that acceptance check. Follow with live gear/stat modifiers, Castle and companion behaviors, and a published tester walkthrough.

- Verification baseline: Rojo build, shared Luau analysis, server compilation, and 17/17 Lune suites passed. On Windows, run `scripts/check.ps1` for the build, analysis, and suites.
- **DataStore restart PASS** in the isolated Studio place on November 26, 2026. Both origins restored their saved state in a fresh server. [Restart evidence](PHASE_ARCHIVE_0_3.md#isolated-datastore-restart)
- Activity server bindings are live in the project. Auto-Battle resumes on rejoin and pays completed five-minute ticks. Expedition claims settle once per mission. First-time Dungeon and Castle clears award Expedition Tickets within the account cap. A first Castle clear unlocks Post-Act Auto-Battle for its Act.

## Live progression and onboarding

- The Option 1 routes use the existing Act 1 encounters first, then progress through all five Parts. The current map displays one section at a time. New encounters use the shared battle engine with catalog opponents, default Dungeon approaches, and two-phase Castles. Bespoke boss behaviors and a full replay selector remain follow-up work.
- First-clear settlement queues durable age, Echo, mastery, heirloom, and ticket updates. A full-party wipe at an uncleared Castle consumes one recovery. The existing client needs a final-attempt confirmation UI to submit the Castle play option with the `:confirm` suffix after five wipes.
- The Roblox onboarding funnel has nine server steps, from Joined to CompanionRecruited. Delivery is best effort. Verify analytics in a published test experience, where Roblox accepts funnel events.

## Heir reset

- Pass the Torch and the sixth qualifying Castle wipe commit the new life and its starter state in one SaveService update. The heir starts at Act 1 and level 1, with the starter kit and any earned Family Purse starting bonuses.
- A Family Purse purchase made before the heir’s first encounter credits only the extra amount for that rank. Later purchases apply to the next heir. A repeated retirement request returns the original receipt. Account ranks, Echoes, mastery, heirlooms, Vault data, Expedition Tickets, and cosmetics carry forward.

## Next Ticket — Claude

1. **PR #1 · Day-1 HUD Polish** is merged as GitHub PR #19. It covers Retreat and intent spacing, underfoot callouts, the 640×360 HUD overlay, and layered player sprites.
2. **PR #2 · Phase 4 UI.** Build the Blacksmith, Cyberware Clinic, and D’Arby’s Parlor against `Phase4Remotes`. The Blacksmith review is GitHub PR #20.
3. **PR #3 · Phase 5 UI.** Build the Lineage panel, Bloodline Tree, heirlooms, mastery, and Pass the Torch flow against `LineageRemotes`.
4. **PR #4 · Phase 6 UI.** Build the Auto-Battle claim feed and Expedition Board against `ActivityRemotes`, then verify PC and mobile layouts and polish combat feedback.

Use server snapshots and legality for station controls. Reuse the same request ID and action after an uncertain reply, and refresh after a definitive stale revision.

[Phase 0–3 archive](PHASE_ARCHIVE_0_3.md) · [Detailed Phase 4–6 handoffs and verification](PHASE_HANDOFF_4_6.md)
