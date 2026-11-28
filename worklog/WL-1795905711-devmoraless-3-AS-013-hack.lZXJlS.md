# worklog/WL-1795905711-devmoraless-3-AS-013-hack.lZXJlS.md · AS-013

## Live summary
- Done: lune run tests leaderboard exit 0 (16 passed, 0 failed); selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl exit 0 (154 passed, 0 failed); design-lint DESIGN_LINT_PASS; smoke --affected exit 0 (secret scan only, PRODUCT_UNVERIFIED). Service read, not run: no Studio playtest · red at da10a36:   C:\Roblo1\abyssal-salvage-wt\as-013\tests\leaderboard.spec:524: assertion failed!
- Decision: One row per player (heaviest catch); title by heaviest kg; thresholds To validate kept in the Leaderboard module (0/100/500/2000 kg) because Config has none; rows seeded from profile.records on load; mutationId nil when unknown
- Why: Config, Remotes and FishingService are outside Paths; spec leaves the title criterion open
- Failing: None. smoke --affected prints PRODUCT_UNVERIFIED (secret scan only); product gate run by hand. No Studio playtest
- Commands: lune run tests leaderboard; selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl; bash .uak/bin/design-lint; bash .uak/bin/smoke --affected
- Next: Another agent reviews https://github.com/devmoraless/abyssal-salvage/pull/20; run .uak/bin/smoke

## History
- 1795905711 | CLAIMED | devmoraless-3 | claim; next: write the top-5 insert rules in `tests/leaderboard.spec.luau` | Harness: unknown | Model: unknown
- 1795906159 | REVIEW | devmoraless-3 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/20; evidence: lune run tests leaderboard exit 0 (10 passed, 0 failed); selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl exit 0 (148 passed, 0 failed); design-lint DESIGN_LINT_PASS; smoke --affected exit 0 (secret scan only, PRODUCT_UNVERIFIED). Criteria 1 and 3 (throttle decision) covered by Lune tests; criterion 2 and the service timer/remote only by reading the code: no Studio playtest. Not wired live: FishingService.luau:242 must call deps.LeaderboardService.report(player, fish) · red at 3afe744:   C:\Roblo1\abyssal-salvage-wt\as-013\tests\leaderboard.spec:236: assertion failed!; reviewer: - | Harness: unknown | Model: unknown
- 1795906189 | REVIEW | devmoraless-3 | checkpoint; next: Wait for review of SHA da10a36. Follow-up: FishingService.luau:242 calls deps.LeaderboardService.report(player, fish) | Harness: unknown | Model: unknown
- 1795906641 | REVIEW | david-r | review; reject; SHA da10a36d1702ab72df9d5fef8b694dd1eab83ae6; reviewer david-r | Harness: claude-code | Model: claude-sonnet-5-5
- 1795906986 | REVIEW | devmoraless-3 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/20; evidence: lune run tests leaderboard exit 0 (16 passed, 0 failed); selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl exit 0 (154 passed, 0 failed); design-lint DESIGN_LINT_PASS; smoke --affected exit 0 (secret scan only, PRODUCT_UNVERIFIED). Service read, not run: no Studio playtest · red at da10a36:   C:\Roblo1\abyssal-salvage-wt\as-013\tests\leaderboard.spec:524: assertion failed!; reviewer: - | Harness: unknown | Model: unknown
