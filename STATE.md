# STATE

Phase: execution
Updated: 1796059552
AVAILABLE: AS-016 AS-017 AS-018 AS-019 AS-020 AS-021 AS-022 AS-024 AS-025 AS-027 AS-028 AS-032 
CLAIMED: -
BLOCKED: -
REVIEW: AS-009 AS-012 AS-015 AS-036 
INTEGRATED: (21; last 12) ... AS-011 AS-013 AS-014 AS-023 AS-026 AS-029 AS-030 AS-031 AS-033 AS-034 AS-035 AS-037 
CANCELLED: -

Claims (first 24; status --task ID shows detail):
AS-009 | REVIEW | devmoraless-1 | until 1796145577
AS-012 | REVIEW | devmoraless-4 | until 1796145706
AS-015 | REVIEW | devmoraless-2 | until 1796145483
AS-036 | REVIEW | devmoraless-3 | until 1796143873

Blockers: BLOCKED tasks; use status --task ID --summary.
Current decisions (last 5):
- 1796055891 | AS-012 | Economy.price equals Fishing.valueOf (tested), fish.value never read; sell removes before paying; upgrade +1 only | Why: one source of truth for the price; 
- 1796056067 | AS-012 | shop listens to PromptTriggered itself; snapshot pushed through ProfileUpdated | Why: no controller in Paths; no new remote needed
- 1796057170 | AS-012 | server distance check, snapshot pushed on prompt trigger; ProfileUpdated carries the backpack until a shop-only remote exists | Why: no new remote possible 
- 1796057473 | AS-036 | push always sends (no dedupe); FireClient inside pcall; remote created in Init after the store, inside pcall; invalid values become Profile.default() values
- 1796057932 | AS-015 | buff reaches fishing only once EventService forwards isTotemActive (outside Paths, requested); price 400 TO VALIDATE | Why: followup refused by the kit, Eve

Global next step: available P0; else review PRs, tests, demo, rehearsal.
Why: bounded snapshot to resume without rereading history.
