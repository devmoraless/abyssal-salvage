# STATE

Phase: execution
Updated: 1795906428
AVAILABLE: AS-009 AS-012 AS-015 AS-016 AS-017 AS-018 AS-019 AS-020 AS-021 AS-022 AS-024 AS-025 AS-027 AS-028 AS-032 AS-033 AS-036 
CLAIMED: AS-011 AS-026 
BLOCKED: -
REVIEW: AS-013 AS-037 
INTEGRATED: AS-001 AS-002 AS-003 AS-004 AS-005 AS-006 AS-007 AS-008 AS-010 AS-014 AS-023 AS-029 AS-030 AS-031 AS-034 AS-035 
CANCELLED: -

Claims (first 24; status --task ID shows detail):
AS-011 | CLAIMED | devmoraless-4 | until 1795920828
AS-013 | REVIEW | devmoraless-3 | until 1795992589
AS-026 | CLAIMED | devmoraless-2 | until 1795919886
AS-037 | REVIEW | devmoraless-1 | until 1795992404

Blockers: BLOCKED tasks; use status --task ID --summary.
Current decisions (last 5):
- 1795844602 | allow | david | test change: AS-035 | Why: CastRefused is a new remote: add it to the pinned list in remotes_match_the_plan_table. Also in scope, by the human: after
- 1795844968 | AS-035 | On any CastRefused the client leaves through the cancel path (also on busy); after busy or cooldown it waits CANCEL_COOLDOWN_SECONDS + 0.5 s | Why: The clie
- 1795905486 | AS-026 | added kind field to manifest entries; harpoon id is Harpoon_<level>; failed loads cached as nil | Why: loader must pick Model/Tool/prop shape and plan.md fi
- 1795905987 | AS-037 | limits passed in as a parameter (Minigame requires nothing); cooldown = max spacing over RequestCast, SubmitExtraction, CancelFishing; broken budget gives m
- 1795906189 | AS-013 | One row per player (heaviest catch); title by heaviest kg; thresholds To validate kept in the Leaderboard module (0/100/500/2000 kg) because Config has none

Global next step: available P0; else review PRs, tests, demo, rehearsal.
Why: bounded snapshot to resume without rereading history.
