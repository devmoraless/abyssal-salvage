# worklog/WL-1796065194-devmoraless-3-AS-038-hack.zSnWer.md · AS-038

## Live summary
- Done: DataService.save + ProfileStore.forceSave + 19 tests; commit 3354d73 pushed; PR #35; done -> REVIEW
- Decision: a forced save never joins a write in flight: it waits, then callers waiting together share one later write; inside the 6 s interval it waits (max 30 s total, then busy); overlap with auto-save/leave is left to the store's lock check
- Why: true must mean the state at call time is on disk under the lock; a bounded wait suits ProcessReceipt better than a refusal; load/auto-save/leave/BindToClose must not change
- Failing: none open; not run against Roblox or a real DataStore
- Commands: lune run tests profile && lune run tests datastore; selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl
- Next: Integrated in main: 5fcf89b8ff1a165ebb54087a0176f2705791d89f (recorded by devmoraless-3)

## History
- 1796065194 | CLAIMED | devmoraless-3 | claim; next: write the four tests against the Fake store in `tests/datastore.spec.luau`, then expose the result of `ProfileStore.save` through `DataService.save` | Harness: unknown | Model: unknown
- 1796065939 | REVIEW | devmoraless-3 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/35; evidence: uak red AS-038 -> RED_OK (18 failing on assertions with the stub); bash .uak/bin/q lune run tests profile -> exit 0, 13 passed; bash .uak/bin/q lune run tests datastore -> exit 0, 34 passed; selene src -> 0 errors 0 warnings; stylua --check src tests -> exit 0; lune run tests -> 312 passed, 0 failed (main 293); rojo build -o build/game.rbxl -> built; design-lint -> PASS; smoke --affected -> exit 0; luau-lsp analyze Profile + DataService -> the same 2 type errors as main, none new. Criteria 1-3: tests in tests/datastore.spec.luau (ProfileStore.forceSave) plus reading DataService.save; 4: by reading MonetizationService.luau:95-107; 5: pending security-reviewer. NOT run against Roblox/Studio/a real DataStore. · red at b825535:   C:\Roblo1\abyssal-salvage-wt\as-038\tests\datastore.spec:663: assertion failed!; reviewer: - | Harness: unknown | Model: unknown
- 1796065986 | REVIEW | devmoraless-3 | checkpoint; next: Wait for review of SHA 3354d73 (security-reviewer is acceptance item 5) | Harness: unknown | Model: unknown
- 1796066456 | REVIEW | david-r | review; approve; SHA 3354d738160005718c5987525b18a167bde0a2a6; reviewer david-r | Harness: claude-code | Model: claude-sonnet-5-5
- 1796067003 | INTEGRATED | devmoraless-3 | integrate; recorded by devmoraless-3; PR https://github.com/devmoraless/abyssal-salvage/pull/35; merged 5fcf89b8ff1a165ebb54087a0176f2705791d89f; proof ancestry | Harness: claude-code | Model: claude-sonnet-5-5
