# STATE

Phase: execution
Updated: 1796060905
AVAILABLE: AS-017 AS-019 AS-020 AS-022 AS-024 AS-025 AS-027 AS-028 AS-032 
CLAIMED: AS-016 AS-018 
BLOCKED: -
REVIEW: AS-021 
INTEGRATED: (25; last 12) ... AS-014 AS-015 AS-023 AS-026 AS-029 AS-030 AS-031 AS-033 AS-034 AS-035 AS-036 AS-037 
CANCELLED: -

Claims (first 24; status --task ID shows detail):
AS-016 | CLAIMED | devmoraless-2 | until 1796074635
AS-018 | CLAIMED | devmoraless-1 | until 1796075305
AS-021 | REVIEW | devmoraless-3 | until 1796147256

Blockers: BLOCKED tasks; use status --task ID --summary.
Current decisions (last 5):
- 1796057473 | AS-036 | push always sends (no dedupe); FireClient inside pcall; remote created in Init after the store, inside pcall; invalid values become Profile.default() values
- 1796057932 | AS-015 | buff reaches fishing only once EventService forwards isTotemActive (outside Paths, requested); price 400 TO VALIDATE | Why: followup refused by the kit, Eve
- 1796060235 | AS-016 | StreakUpdated S2C remote (no other way for the client to know its streak); 7 days as one strip so the panel clears the thumbstick | Why: no GetProfile exist
- 1796060856 | AS-021 | Lifetime firsts read from gameplay-only profile fields (totalCatches, inventory, records, bestiary, harpoonLevel), never coins/streak/purchases; later step 
- 1796060905 | AS-018 | purchases[id]=false means pending, true means granted; receipts stay NotProcessedYet until DataService.save(player)->boolean exists; pass purchase event onl

Global next step: available P0; else review PRs, tests, demo, rehearsal.
Why: bounded snapshot to resume without rereading history.
