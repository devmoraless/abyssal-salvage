# worklog/WL-1796067085-devmoraless-3-AS-043-hack.i4XtR2.md · AS-043

## Live summary
- Done: reject at 65e00bd fixed in 3b50267: backwards and alternating clocks keep the window limit
- Decision: window start rebased on a backwards reading with the budget kept; new budget needs 60 s past the last budget start, or 20 steady readings spanning 60 s after a backwards step; per-error lastSent in the future counts from now
- Why: reviewer's rebase alone still gives a budget per forward swing; a high-water rule alone stalls after one forward spike
- Failing: none open
- Commands: lune run tests analytics; selene src; stylua --check src tests; lune run tests; rojo build; design-lint; luau-lsp analyze; hand-run fuzz against main and 65e00bd
- Next: Wait for re-review of SHA 3b50267

## History
- 1796067085 | CLAIMED | devmoraless-3 | claim; next: write the three tests, then move the window and dedupe checks ahead of `scrub` | Harness: unknown | Model: unknown
- 1796068055 | CLAIMED | devmoraless-3 | checkpoint; next: Wait for review of SHA 65e00bd | Harness: unknown | Model: unknown
- 1796068078 | REVIEW | devmoraless-3 | done; PR https://github.com/devmoraless/abyssal-salvage/pull/39; evidence: lune run tests analytics: 25 passed, 0 failed (17 existing untouched + 8 new; red recorded at 5fcf89b with 8 failing on assertions). selene src: 0 errors 0 warnings; stylua --check src tests: exit 0; lune run tests: 334 passed, 0 failed (main 326); rojo build -o build/game.rbxl: exit 0; design-lint PASS; smoke --affected exit 0; luau-lsp analyze on both source files exit 0. Service edit not run in Studio: read, lint, type check and build only. Cost per error, Lune, this machine, 130 identities, 30 players x 60 errors/s: one repeated message 0.3175 ms on main 5fcf89b to 0.0004 ms; one bug with 30 players' names 0.3334 to 0.0010; unique messages 0.9371 to 0.0011; 90 raw messages in rotation (over the 50 kept) 0.3638 to 0.3133. Criteria 1-4 met; one stated difference: an unknown raw message in a full window is counted in suppressed only, not on a key. · red at 5fcf89b: exit 1 (no assertion line recognized: the reviewer reads the log); reviewer: - | Harness: unknown | Model: unknown
- 1796068778 | REVIEW | david-r | review; reject; SHA 65e00bdcd178623f2e6faa2d840c5dd27634de50; reviewer david-r | Harness: claude-code | Model: claude-sonnet-5-5
- 1796069452 | REVIEW | devmoraless-3 | checkpoint; next: Wait for re-review of SHA 3b50267 | Harness: unknown | Model: unknown
