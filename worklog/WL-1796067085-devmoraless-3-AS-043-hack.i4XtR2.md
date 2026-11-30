# worklog/WL-1796067085-devmoraless-3-AS-043-hack.i4XtR2.md · AS-043

## Live summary
- Done: all 4 criteria: cheap path before scrub, last look on leave, protected tick, NaN-safe eviction; commit 65e00bd, PR 39
- Decision: raw message map (50 keys, 4096 bytes each) cleared on any roster version change; full window plus unknown raw message counts as suppressed only; service keeps the profile reference from load for the last look
- Why: a line is only built from scrub results of the same call; DataService clears profiles[player] before yielding in PlayerRemoving so get() is not reliable there
- Failing: none open; more than 50 raw messages in rotation still pay the scrub (0.31 ms per error)
- Commands: lune run tests analytics; selene src; stylua --check src tests; lune run tests; rojo build -o build/game.rbxl; design-lint; smoke --affected; luau-lsp analyze
- Next: Wait for review of SHA 65e00bd

## History
- 1796067085 | CLAIMED | devmoraless-3 | claim; next: write the three tests, then move the window and dedupe checks ahead of `scrub` | Harness: unknown | Model: unknown
- 1796068055 | CLAIMED | devmoraless-3 | checkpoint; next: Wait for review of SHA 65e00bd | Harness: unknown | Model: unknown
