# worklog/WL-1796060012-devmoraless-3-AS-021-hack.90BySl.md · AS-021

## Live summary
- Done: Pure src/shared/Analytics (funnel, evidence, scrub, roster, reporter) + AnalyticsService glue + 17 Lune cases; PR 28; REVIEW
- Decision: Lifetime firsts read from gameplay-only profile fields (totalCatches, inventory, records, bestiary, harpoonLevel), never coins/streak/purchases; later step logs the steps it implies; reports go to warn; names replaced everywhere even inside words
- Why: Cannot edit Profile; other services may write coins/streak at load; plan names no report destination; privacy principle 1
- Failing: none open; no Studio playtest of the service; first_cast has no caller in FishingService
- Commands: lune run tests analytics; selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl; bash .uak/bin/smoke --affected
- Next: Integrated in main: ad196569341018166c4345192fd16f130aa2a9e4 (recorded by devmoraless-3)

## History
- 1796060012 | CLAIMED | devmoraless-3 | claim; next: write the once-per-player step tracker in `tests/analytics.spec.luau` | Harness: unknown | Model: unknown
- 1796060823 | REVIEW | devmoraless-3 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/28; evidence: lune run tests analytics exit 0 (17 passed, 0 failed); selene src 0 errors; stylua --check src tests exit 0; lune run tests 259 passed 0 failed (main 242); rojo build exit 0; design-lint PASS; smoke --affected exit 0; luau-lsp analyze of both files with Roblox defs: no errors. Criteria 1 and 2 tested in Lune on the pure module (funnel once per player, scrubbed reports); AnalyticsService.luau glue checked by reading and type check only, no Studio playtest. first_cast has no caller yet: logged with the first catch until FishingService calls deps.AnalyticsService.step · red at e5294e1: exit 1 (no assertion line recognized: the reviewer reads the log); reviewer: - | Harness: unknown | Model: unknown
- 1796060856 | REVIEW | devmoraless-3 | checkpoint; next: Wait for review of SHA 36fc530 | Harness: unknown | Model: unknown
- 1796061700 | REVIEW | david-r | review; approve; SHA 36fc530d5dc2ca7863d277f6271003529f60e550; reviewer david-r | Harness: claude-code | Model: claude-sonnet-5-5
- 1796062692 | INTEGRATED | devmoraless-3 | integrate; recorded by devmoraless-3; PR https://github.com/devmoraless/abyssal-salvage/pull/28; merged ad196569341018166c4345192fd16f130aa2a9e4; proof ancestry | Harness: claude-code | Model: claude-sonnet-5-5
