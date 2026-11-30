# worklog/WL-1796057131-devmoraless-3-AS-036-hack.1PGyfc.md · AS-036

## Live summary
- Done: Profile.uiFields allow-list {coins, harpoonLevel} + 4 tests; DataService creates ProfileUpdated in Init, fires on load, exposes push(player); PR #26 at 57c0260, task in REVIEW
- Decision: push always sends (no dedupe); FireClient inside pcall; remote created in Init after the store, inside pcall; invalid values become Profile.default() values, coins floored
- Why: payload is 2 numbers and a client must never keep an old amount; a UI notice must not break a load or a caller's loop; clients WaitForChild the remote for 30 s
- Failing: none; luau-lsp analyze shows the same 2 type errors as main; smoke --affected ran only the secret scan here; criterion 3 not verified (no Studio)
- Commands: lune run tests profile; bash .uak/bin/smoke; lune run tests datastore; bash .uak/bin/design-lint
- Next: Integrated in main: 775caa012a09dbccca292f4f8629093bf02db156 (recorded by devmoraless-3)

## History
- 1796057131 | CLAIMED | devmoraless-3 | claim; next: write the three tests, then `Profile.uiFields` and the push in `DataService` | Harness: unknown | Model: unknown
- 1796057441 | REVIEW | devmoraless-3 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/26; evidence: lune run tests profile exit 0 (13 passed, 0 failed; the 3 named tests + 1 more); bash .uak/bin/smoke exit 0 PRODUCT_PASS (selene src 0 errors, stylua --check, lune run tests 210 passed 0 failed, rojo build); lune run tests datastore 15 passed; design-lint PASS; smoke --affected exit 0 (it ran only the secret scan here). Criterion 1 by tests; criterion 2 (DataService fire on load + push) by reading, selene, build and luau-lsp analyze (same 2 errors as main, none new): Lune cannot load DataService; criterion 3 NOT verified, needs a Studio playtest (client listeners exist: hud/init.luau:168-188, FishingController.luau:344-352); criterion 4 pending security-reviewer · red at 51eb172: exit 1 (no assertion line recognized: the reviewer reads the log); reviewer: - | Harness: unknown | Model: unknown
- 1796057473 | REVIEW | devmoraless-3 | checkpoint; next: Wait for review of SHA 57c0260 (security-reviewer); a human playtests criterion 3 | Harness: unknown | Model: unknown
- 1796057690 | REVIEW | david-r | review; approve; SHA 57c026057fa81922470087c514ca5e4d0c744927; reviewer david-r | Harness: claude-code | Model: claude-sonnet-5-5
- 1796059886 | INTEGRATED | devmoraless-3 | integrate; recorded by devmoraless-3; PR https://github.com/devmoraless/abyssal-salvage/pull/26; merged 775caa012a09dbccca292f4f8629093bf02db156; proof ancestry | Harness: unknown | Model: unknown
