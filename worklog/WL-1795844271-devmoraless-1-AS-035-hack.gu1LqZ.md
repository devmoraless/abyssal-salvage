# worklog/WL-1795844271-devmoraless-1-AS-035-hack.gu1LqZ.md · AS-035

## Live summary
- Done: CastRefused remote, closed list Fishing.CAST_REFUSALS with Spanish messages, server fire, client handler, bite recast cooldown, CancelFishing after SubmitExtraction timeout (AS-037 item 1); PR 18
- Decision: On any CastRefused the client leaves through the cancel path (also on busy); after busy or cooldown it waits CANCEL_COOLDOWN_SECONDS + 0.5 s
- Why: The client casts only from idle, so one cast in flight at most; the cancel clears a stale server session and nothing recasts on its own
- Failing: none; service and controller not loadable in Lune, covered by reading only
- Commands: bash .uak/bin/q lune run tests config && bash .uak/bin/q lune run tests fishing; selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl
- Next: Integrated in main: 3afe74426c3454d2f7d53f655b3b69cfcdb4bcdc (recorded by devmoraless-1)

## History
- 1795844271 | CLAIMED | devmoraless-1 | claim; next: write the three tests, then the remote, the server fire and the client messages | Harness: unknown | Model: unknown
- 1795844418 | CLAIMED | devmoraless-1 | checkpoint; next: After UAK_HUMAN=NAME uak allow AS-035 --tests: add CastRefused to that list, write the 3 Tests, uak red, then Remotes + Fishing.CAST_REFUSALS closed table in src/shared/Fishing/init.luau + service fire + client handler | Harness: unknown | Model: unknown
- 1795844940 | REVIEW | devmoraless-1 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/18; evidence: At 9948be9: lune run tests config exit 0 (9 passed, 0 failed); lune run tests fishing exit 0 (26 passed, 0 failed); selene src (0 errors, 0 warnings) && stylua --check src tests && lune run tests (138 passed, 0 failed) && rojo build -o build/game.rbxl exit 0; design-lint DESIGN_LINT_PASS; smoke --affected exit 0. Criteria 1, 2, 4 covered by Lune tests; the service fire and the client wiring (criterion 3) only by reading the code, no Studio playtest. Existing test changed under the human's allow --tests: one line, CastRefused added to the pinned list in remotes_match_the_plan_table, no assertion changed. First item of AS-037 (CancelFishing after a SubmitExtraction timeout) added at the human's request. Needs security-reviewer (new remote). plan.md Contracts needs the CastRefused row (outside Paths). · red at 2d04eea: exit 1 (no assertion line recognized: the reviewer reads the log); reviewer: - | Harness: unknown | Model: unknown
- 1795844968 | REVIEW | devmoraless-1 | checkpoint; next: Wait for review of SHA 9948be9 (security-reviewer needed); plan.md Contracts row for CastRefused is outside Paths | Harness: unknown | Model: unknown
- 1795845259 | REVIEW | david-r | review; approve; SHA 9948be9b6741147a009e9a6a30fd10d79d578d8f; reviewer david-r | Harness: claude-code | Model: claude-sonnet-5-5
- 1795905523 | INTEGRATED | devmoraless-1 | integrate; recorded by devmoraless-1; PR https://github.com/devmoraless/abyssal-salvage/pull/18; merged 3afe74426c3454d2f7d53f655b3b69cfcdb4bcdc; proof ancestry | Harness: unknown | Model: unknown
