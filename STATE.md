# STATE

Phase: execution
Updated: 1796069547
AVAILABLE: AS-019 AS-020 AS-024 AS-025 AS-032 AS-042 
CLAIMED: AS-028 
BLOCKED: -
REVIEW: AS-027 AS-039 AS-040 AS-043 
INTEGRATED: (32; last 12) ... AS-023 AS-026 AS-029 AS-030 AS-031 AS-033 AS-034 AS-035 AS-036 AS-037 AS-038 AS-041 
CANCELLED: -

Claims (first 24; status --task ID shows detail):
AS-027 | REVIEW | devmoraless-2 | until 1796155815
AS-028 | CLAIMED | devmoraless-5 | until 1796082803
AS-039 | REVIEW | devmoraless-4 | until 1796154035
AS-040 | REVIEW | devmoraless-1 | until 1796154051
AS-043 | REVIEW | devmoraless-3 | until 1796155892

Blockers: BLOCKED tasks; use status --task ID --summary.
Current decisions (last 5):
- 1796067595 | AS-039 | subscribers get the defaults (0 coins, level 1) at once before the first payload; unchanged update notifies nobody; bad field keeps previous; connection liv
- 1796067651 | AS-040 | none | Why: none
- 1796068055 | AS-043 | raw message map (50 keys, 4096 bytes each) cleared on any roster version change; full window plus unknown raw message counts as suppressed only; service kee
- 1796068403 | AS-028 | ids: Harpoon_1..5 + SellNPC, UpgradeNPC, GlobalTotem (from MapLayout) + MerchantBoat, Crate, Barrel, Crane, LampPost; MapLayout places none of the last five
- 1796069452 | AS-043 | window start rebased on a backwards reading with the budget kept; new budget needs 60 s past the last budget start, or 20 steady readings spanning 60 s afte

Global next step: available P0; else review PRs, tests, demo, rehearsal.
Why: bounded snapshot to resume without rereading history.
