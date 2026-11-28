# worklog/WL-1795832404-devmoraless-1-AS-007-hack.tbtp7v.md · AS-007

## Live summary
- Done: security HIGH fixed in the pushed commit, 17 fishing tests, smoke 75 green
- Decision: Vector3 read through pcall on X Y Z; strikes expire in 120 s
- Why: formal security review found every honest cast refused; tests only used tables
- Failing: none open
- Commands: lune run tests fishing; selene src && stylua --check src tests && lune run tests && mkdir -p build && rojo build -o build/game.rbxl
- Next: Integrated in main: 2dedd3e3343eb73c096106d68e30b2353bab7c9a (recorded by devmoraless-1)

## History
- 1795832404 | CLAIMED | devmoraless-1 | claim; next: write the state machine transitions in `tests/fishing.spec.luau` | Harness: unknown | Model: unknown
- 1795832651 | REVIEW | devmoraless-1 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/6; evidence: lune run tests fishing exit 0 (14 passed); full smoke selene+stylua+lune run tests (72 passed)+rojo build exit 0; red recorded on an assertion first; one test helper fixed (nil override cannot travel in a table), assertion unchanged; FishingService not run in a live server; security-reviewer pending · red at a463320:   C:\Roblo1\abyssal-salvage-wt\as-007\tests\fishing.spec:181: assertion failed!; reviewer: - | Harness: unknown | Model: unknown
- 1795832746 | REVIEW | david-r | review; approve; SHA 2a3ab5af38ff8277e718ce365792cce2bbccb656; reviewer david-r | Harness: claude-code | Model: claude-sonnet-5-5
- 1795833009 | REVIEW | devmoraless-1 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/6; evidence: lune run tests fishing exit 0 (14 passed); full smoke selene+stylua+lune run tests (72 passed)+rojo build exit 0; advisor pass fixed extraction ordering and guarded hooks; os.clock checked in Studio; security-reviewer run blocked by the Opus budget, human decision pending · red at a463320:   C:\Roblo1\abyssal-salvage-wt\as-007\tests\fishing.spec:181: assertion failed!; reviewer: - | Harness: unknown | Model: unknown
- 1795833027 | REVIEW | devmoraless-1 | checkpoint; next: david-r re-review of a8d35bd, then the human decides on the security-reviewer, then merge PR #6 and uak integrate AS-007 | Harness: unknown | Model: unknown
- 1795833066 | REVIEW | david-r | review; approve; SHA a8d35bdd91e7564e0c8a24e94a4bd0a116eb9c74; reviewer david-r | Harness: claude-code | Model: claude-sonnet-5-5
- 1795833557 | REVIEW | devmoraless-1 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/6; evidence: lune run tests fishing exit 0 (17 passed); full smoke selene+stylua+lune run tests (75 passed)+rojo build exit 0; security HIGH (real Vector3 refused as invalid_point) reproduced by a failing test first, then fixed; strikes decay, flag, log and retry fixes; no existing test changed · red at a463320:   C:\Roblo1\abyssal-salvage-wt\as-007\tests\fishing.spec:181: assertion failed!; reviewer: - | Harness: unknown | Model: unknown
- 1795833573 | REVIEW | devmoraless-1 | checkpoint; next: re-review by security-reviewer then david-r, owner decides on the difficulty leak, merge PR #6, uak integrate AS-007; AS-023 has a stylua formatting nit left in its worktree | Harness: unknown | Model: unknown
- 1795833691 | REVIEW | david-r | review; approve; SHA 268c01d0a5d898ec5bde279b89dd1b3dcb286ca3; reviewer david-r | Harness: claude-code | Model: claude-sonnet-5-5
- 1795833845 | REVIEW | devmoraless-1 | pending decision AS-007-1795833845; option: Merge as is; the bite difficulty still identifies the species and cancelling after a bite is free. Follow-up task after the merge: banded difficulty per rarity tier and/or a recast cooldown after a cancel from the bite state; Why: The owner chose option A. Both reviewers agree it is an economy and monetization risk, not a server-integrity one; monetization IDs are still 0 so no revenue is exposed yet | Harness: unknown | Model: unknown
- 1795834041 | INTEGRATED | devmoraless-1 | integrate; recorded by devmoraless-1; PR https://github.com/devmoraless/abyssal-salvage/pull/6; merged 2dedd3e3343eb73c096106d68e30b2353bab7c9a; proof ancestry | Harness: unknown | Model: unknown
