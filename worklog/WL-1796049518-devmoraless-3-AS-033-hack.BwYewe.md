# worklog/WL-1796049518-devmoraless-3-AS-033-hack.BwYewe.md · AS-033

## Live summary
- Done: Net.getEvent and Net.getFunction in src/shared/Net with 11 Lune tests; FishingService and ShowcaseService call Net; PR 23 open; task in REVIEW
- Decision: server side only, no waitForEvent; declaration is an optional fourth argument defaulting to Remotes.luau; wrong-class children and a non-Folder Remotes are refused
- Why: the task asks only for getEvent and client files are outside Paths; the stricter refusals only touch states that were already broken
- Failing: none; luau-lsp shows 5 type errors in FishingService that are identical on main
- Commands: lune run tests net; selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl; bash .uak/bin/design-lint; bash .uak/bin/smoke --affected
- Next: Integrated in main: 51eb17249c0e4f5cbaf44939bec9b28c5f7174c2 (recorded by devmoraless-3)

## History
- 1796049518 | CLAIMED | devmoraless-3 | claim; next: write `tests/net.spec.luau`, then move `getEvent` out of both services | Harness: unknown | Model: unknown
- 1796049805 | REVIEW | devmoraless-3 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/23; evidence: lune run tests net exit 0 (11 passed, 0 failed); selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl exit 0 (0 lint errors, 189 passed, 0 failed, built); design-lint PASS; smoke --affected exit 0 (secret scan, PRODUCT_UNVERIFIED). Criterion 1 Net.getEvent: tests creates_the_remote_once, refuses_an_undeclared_name, shares_one_remotes_folder; the FishingService and ShowcaseService edits are verified by reading, selene and the build only, no Studio playtest. Criterion 2: Lune with real @lune/roblox Instances. Copies left in EventService:37, LeaderboardService:59, PedestalService:55 (outside Paths) cooperate, tested both orders. · red at 2e4cd91: exit 1 (no assertion line recognized: the reviewer reads the log); reviewer: - | Harness: unknown | Model: unknown
- 1796049832 | REVIEW | devmoraless-3 | checkpoint; next: Wait for review of SHA 2407037; follow-up: move EventService:37, LeaderboardService:59, PedestalService:55 to Net | Harness: unknown | Model: unknown
- 1796050040 | REVIEW | david-r | review; approve; SHA 240703786d37d57d1ee0e60fd80a346dd5f965e5; reviewer david-r | Harness: claude-code | Model: claude-sonnet-5-5
- 1796056929 | INTEGRATED | devmoraless-3 | integrate; recorded by devmoraless-3; PR https://github.com/devmoraless/abyssal-salvage/pull/23; merged 51eb17249c0e4f5cbaf44939bec9b28c5f7174c2; proof ancestry | Harness: unknown | Model: unknown
