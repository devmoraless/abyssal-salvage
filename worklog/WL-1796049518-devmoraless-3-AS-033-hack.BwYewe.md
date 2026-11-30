# worklog/WL-1796049518-devmoraless-3-AS-033-hack.BwYewe.md · AS-033

## Live summary
- Done: lune run tests net exit 0 (11 passed, 0 failed); selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl exit 0 (0 lint errors, 189 passed, 0 failed, built); design-lint PASS; smoke --affected exit 0 (secret scan, PRODUCT_UNVERIFIED). Criterion 1 Net.getEvent: tests creates_the_remote_once, refuses_an_undeclared_name, shares_one_remotes_folder; the FishingService and ShowcaseService edits are verified by reading, selene and the build only, no Studio playtest. Criterion 2: Lune with real @lune/roblox Instances. Copies left in EventService:37, LeaderboardService:59, PedestalService:55 (outside Paths) cooperate, tested both orders. · red at 2e4cd91: exit 1 (no assertion line recognized: the reviewer reads the log)
- Decision: Own branch and worktree
- Why: Parallel work without touching the main checkout
- Failing: No validation run yet
- Commands: `lune run tests net`
- Next: Another agent reviews https://github.com/devmoraless/abyssal-salvage/pull/23; run .uak/bin/smoke

## History
- 1796049518 | CLAIMED | devmoraless-3 | claim; next: write `tests/net.spec.luau`, then move `getEvent` out of both services | Harness: unknown | Model: unknown
- 1796049805 | REVIEW | devmoraless-3 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/23; evidence: lune run tests net exit 0 (11 passed, 0 failed); selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl exit 0 (0 lint errors, 189 passed, 0 failed, built); design-lint PASS; smoke --affected exit 0 (secret scan, PRODUCT_UNVERIFIED). Criterion 1 Net.getEvent: tests creates_the_remote_once, refuses_an_undeclared_name, shares_one_remotes_folder; the FishingService and ShowcaseService edits are verified by reading, selene and the build only, no Studio playtest. Criterion 2: Lune with real @lune/roblox Instances. Copies left in EventService:37, LeaderboardService:59, PedestalService:55 (outside Paths) cooperate, tested both orders. · red at 2e4cd91: exit 1 (no assertion line recognized: the reviewer reads the log); reviewer: - | Harness: unknown | Model: unknown
