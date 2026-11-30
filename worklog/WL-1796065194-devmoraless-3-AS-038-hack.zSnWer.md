# worklog/WL-1796065194-devmoraless-3-AS-038-hack.zSnWer.md · AS-038

## Live summary
- Done: uak red AS-038 -> RED_OK (18 failing on assertions with the stub); bash .uak/bin/q lune run tests profile -> exit 0, 13 passed; bash .uak/bin/q lune run tests datastore -> exit 0, 34 passed; selene src -> 0 errors 0 warnings; stylua --check src tests -> exit 0; lune run tests -> 312 passed, 0 failed (main 293); rojo build -o build/game.rbxl -> built; design-lint -> PASS; smoke --affected -> exit 0; luau-lsp analyze Profile + DataService -> the same 2 type errors as main, none new. Criteria 1-3: tests in tests/datastore.spec.luau (ProfileStore.forceSave) plus reading DataService.save; 4: by reading MonetizationService.luau:95-107; 5: pending security-reviewer. NOT run against Roblox/Studio/a real DataStore. · red at b825535:   C:\Roblo1\abyssal-salvage-wt\as-038\tests\datastore.spec:663: assertion failed!
- Decision: Own branch and worktree
- Why: Parallel work without touching the main checkout
- Failing: No validation run yet
- Commands: `lune run tests profile && lune run tests datastore`
- Next: Another agent reviews https://github.com/devmoraless/abyssal-salvage/pull/35; run .uak/bin/smoke

## History
- 1796065194 | CLAIMED | devmoraless-3 | claim; next: write the four tests against the Fake store in `tests/datastore.spec.luau`, then expose the result of `ProfileStore.save` through `DataService.save` | Harness: unknown | Model: unknown
- 1796065939 | REVIEW | devmoraless-3 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/35; evidence: uak red AS-038 -> RED_OK (18 failing on assertions with the stub); bash .uak/bin/q lune run tests profile -> exit 0, 13 passed; bash .uak/bin/q lune run tests datastore -> exit 0, 34 passed; selene src -> 0 errors 0 warnings; stylua --check src tests -> exit 0; lune run tests -> 312 passed, 0 failed (main 293); rojo build -o build/game.rbxl -> built; design-lint -> PASS; smoke --affected -> exit 0; luau-lsp analyze Profile + DataService -> the same 2 type errors as main, none new. Criteria 1-3: tests in tests/datastore.spec.luau (ProfileStore.forceSave) plus reading DataService.save; 4: by reading MonetizationService.luau:95-107; 5: pending security-reviewer. NOT run against Roblox/Studio/a real DataStore. · red at b825535:   C:\Roblo1\abyssal-salvage-wt\as-038\tests\datastore.spec:663: assertion failed!; reviewer: - | Harness: unknown | Model: unknown
