# STATE

Phase: execution
Updated: 1795905950
AVAILABLE: (18; last 12) ... AS-018 AS-019 AS-020 AS-021 AS-022 AS-024 AS-025 AS-027 AS-028 AS-032 AS-033 AS-036 
CLAIMED: AS-013 AS-026 AS-037 
BLOCKED: -
REVIEW: -
INTEGRATED: AS-001 AS-002 AS-003 AS-004 AS-005 AS-006 AS-007 AS-008 AS-010 AS-014 AS-023 AS-029 AS-030 AS-031 AS-034 AS-035 
CANCELLED: -

Claims (first 24; status --task ID shows detail):
AS-013 | CLAIMED | devmoraless-3 | until 1795920111
AS-026 | CLAIMED | devmoraless-2 | until 1795919886
AS-037 | CLAIMED | devmoraless-1 | until 1795920126

Blockers: BLOCKED tasks; use status --task ID --summary.
Current decisions (last 5):
- 1795843479 | AS-014 | endsAt on Workspace:GetServerTimeNow; summon never moves the 30 min grid and stacks 10 min without cap; reds mixed from Theme.color.danger, no Color3 litera
- 1795844418 | AS-035 | Stopped before writing code: existing test remotes_match_the_plan_table pins exactly 24 RemoteEvents, so declaring CastRefused breaks it; tests only grow, a
- 1795844602 | allow | david | test change: AS-035 | Why: CastRefused is a new remote: add it to the pinned list in remotes_match_the_plan_table. Also in scope, by the human: after
- 1795844968 | AS-035 | On any CastRefused the client leaves through the cancel path (also on busy); after busy or cooldown it waits CANCEL_COOLDOWN_SECONDS + 0.5 s | Why: The clie
- 1795905486 | AS-026 | added kind field to manifest entries; harpoon id is Harpoon_<level>; failed loads cached as nil | Why: loader must pick Model/Tool/prop shape and plan.md fi

Global next step: available P0; else review PRs, tests, demo, rehearsal.
Why: bounded snapshot to resume without rereading history.
