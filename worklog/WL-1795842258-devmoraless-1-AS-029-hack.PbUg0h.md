# worklog/WL-1795842258-devmoraless-1-AS-029-hack.PbUg0h.md · AS-029

## Live summary
- Done: Cooldown after cancelling a bite (Fishing.CANCEL_COOLDOWN_SECONDS=5, reason cooldown, no strike) and player.Parent check before machine:extract; PR 16 open, task in REVIEW
- Decision: Cooldown check sits right after busy in Fishing.cast; added read-only Fishing.cooldown(key) and retryAfter in the refusal; leave clears the cooldown
- Why: Task says a cast during the cooldown is refused and is not a strike; busy already precedes payload checks
- Failing: none; criterion 2 is covered by reading only, no test
- Commands: bash .uak/bin/q lune run tests fishing; selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl; bash .uak/bin/smoke --affected
- Next: Integrated in main: a8fa102760b6d7d6ec5d7e1c081c5f2bbcd52472 (recorded by devmoraless-1)

## History
- 1795842258 | CLAIMED | devmoraless-1 | claim; next: write the four cooldown tests in `tests/fishing.spec.luau`, then the cooldown in `Fishing.cancel` and `Fishing.cast` | Harness: unknown | Model: unknown
- 1795842733 | REVIEW | devmoraless-1 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/16; evidence: lune run tests fishing exit 0 (21 passed, 0 failed); selene src && stylua --check src tests && lune run tests && rojo build exit 0 (122 passed, 0 failed); smoke --affected exit 0. Criterion 1: cancel from bite sets Fishing.CANCEL_COOLDOWN_SECONDS=5, cast refused with reason cooldown and no strike, cancel while waiting is free (4 new tests, red at 78cd403). Criterion 2: player.Parent check before machine:extract in FishingService, covered by reading only, no test (glue needs Studio). Criterion 3: no rarity banding. · red at 78cd403: exit 1 (no assertion line recognized: the reviewer reads the log); reviewer: - | Harness: unknown | Model: unknown
- 1795842758 | REVIEW | devmoraless-1 | checkpoint; next: Wait for review of SHA 63bcda2 | Harness: unknown | Model: unknown
- 1795843135 | REVIEW | david-r | review; approve; SHA 63bcda277b38f9c554856fabcb7a6a1a81961958; reviewer david-r | Harness: claude-code | Model: claude-sonnet-5-5
- 1795844098 | INTEGRATED | devmoraless-1 | integrate; recorded by devmoraless-1; PR https://github.com/devmoraless/abyssal-salvage/pull/16; merged a8fa102760b6d7d6ec5d7e1c081c5f2bbcd52472; proof ancestry | Harness: unknown | Model: unknown
