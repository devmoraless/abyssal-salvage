# worklog/WL-1795905711-devmoraless-3-AS-013-hack.lZXJlS.md · AS-013

## Live summary
- Done: Reject of da10a36 fixed: live board through a 1 s refresh of the live profiles (pure board:refresh), species and range check on report(), leave race guarded, comment fixed; PR #20 updated, resubmitted
- Decision: Profile fetched with DataService.get(player) each tick, never held; profile records trusted, report() checked against CreaturesConfig minKg..maxKg (the range Rng rolls in); species table injected so the default board stays lenient for the existing tests
- Why: DataService clears profiles[player] on a lost session; Rng clamps kg to the species range and nothing multiplies it; existing tests report NeonRay at 900 kg and cannot be edited
- Failing: None. smoke --affected prints PRODUCT_UNVERIFIED; no Studio playtest
- Commands: lune run tests leaderboard; selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl; bash .uak/bin/design-lint; bash .uak/bin/smoke --affected
- Next: Integrated in main: 193303da875630730c23ce9f434cdbebb5add574 (recorded by devmoraless-3)

## History
- 1795905711 | CLAIMED | devmoraless-3 | claim; next: write the top-5 insert rules in `tests/leaderboard.spec.luau` | Harness: unknown | Model: unknown
- 1795906159 | REVIEW | devmoraless-3 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/20; evidence: lune run tests leaderboard exit 0 (10 passed, 0 failed); selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl exit 0 (148 passed, 0 failed); design-lint DESIGN_LINT_PASS; smoke --affected exit 0 (secret scan only, PRODUCT_UNVERIFIED). Criteria 1 and 3 (throttle decision) covered by Lune tests; criterion 2 and the service timer/remote only by reading the code: no Studio playtest. Not wired live: FishingService.luau:242 must call deps.LeaderboardService.report(player, fish) · red at 3afe744:   C:\Roblo1\abyssal-salvage-wt\as-013\tests\leaderboard.spec:236: assertion failed!; reviewer: - | Harness: unknown | Model: unknown
- 1795906189 | REVIEW | devmoraless-3 | checkpoint; next: Wait for review of SHA da10a36. Follow-up: FishingService.luau:242 calls deps.LeaderboardService.report(player, fish) | Harness: unknown | Model: unknown
- 1795906641 | REVIEW | david-r | review; reject; SHA da10a36d1702ab72df9d5fef8b694dd1eab83ae6; reviewer david-r | Harness: claude-code | Model: claude-sonnet-5-5
- 1795906986 | REVIEW | devmoraless-3 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/20; evidence: lune run tests leaderboard exit 0 (16 passed, 0 failed); selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl exit 0 (154 passed, 0 failed); design-lint DESIGN_LINT_PASS; smoke --affected exit 0 (secret scan only, PRODUCT_UNVERIFIED). Service read, not run: no Studio playtest · red at da10a36:   C:\Roblo1\abyssal-salvage-wt\as-013\tests\leaderboard.spec:524: assertion failed!; reviewer: - | Harness: unknown | Model: unknown
- 1795907048 | REVIEW | devmoraless-3 | checkpoint; next: Wait for re-review of SHA 3feefb5 | Harness: unknown | Model: unknown
- 1795907201 | REVIEW | david-r | review; approve; SHA 3feefb5109988ffb7e63fcc4049f961f06aef344; reviewer david-r | Harness: claude-code | Model: claude-sonnet-5-5
- 1796049352 | INTEGRATED | devmoraless-3 | integrate; recorded by devmoraless-3; PR https://github.com/devmoraless/abyssal-salvage/pull/20; merged 193303da875630730c23ce9f434cdbebb5add574; proof ancestry | Harness: unknown | Model: unknown
