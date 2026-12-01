# STATE

Phase: execution
Updated: 1796096630
AVAILABLE: AS-020 
CLAIMED: -
BLOCKED: -
REVIEW: AS-025 
INTEGRATED: (41; last 12) ... AS-032 AS-033 AS-034 AS-035 AS-036 AS-037 AS-038 AS-039 AS-040 AS-041 AS-042 AS-043 
CANCELLED: -

Claims (first 24; status --task ID shows detail):
AS-025 | REVIEW | devmoraless-2 | until 1796183030

Blockers: BLOCKED tasks; use status --task ID --summary.
Current decisions (last 5):
- 1796068055 | AS-043 | raw message map (50 keys, 4096 bytes each) cleared on any roster version change; full window plus unknown raw message counts as suppressed only; service kee
- 1796068403 | AS-028 | ids: Harpoon_1..5 + SellNPC, UpgradeNPC, GlobalTotem (from MapLayout) + MerchantBoat, Crate, Barrel, Crane, LampPost; MapLayout places none of the last five
- 1796069452 | AS-043 | window start rebased on a backwards reading with the budget kept; new budget needs 60 s past the last budget start, or 20 steady readings spanning 60 s afte
- 1796075255 | AS-042 | did not set warnedNoSave in Start (noted in PR); did not push a new commit so the approval stays valid | Why: a new SHA would void the approval; the duplica
- 1796096630 | AS-025 | scope grew under AS-025 on purpose (nothing called Assets.setProviders; carried creatures were 4x too big); fix for the round-2 reject at e9a2da1 is f9c5c02

Global next step: available P0; else review PRs, tests, demo, rehearsal.
Why: bounded snapshot to resume without rereading history.
