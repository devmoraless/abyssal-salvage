# worklog/WL-1796065220-devmoraless-5-AS-041-hack.TbK4jh.md · AS-041

## Live summary
- Done: criteria 1-4: Fishing.newNotifier in src/shared/Fishing/init.luau, called in onRequestCast and onSubmitExtraction; 8 new tests; pushed fa5f03a, PR 34
- Decision: listeners run under pcall in a thread from an injected spawn (task.spawn in the service), catch notify placed after CatchRevealed and GlobalAnnouncement
- Why: PedestalService.refresh can yield while building a trophy; inline would hold the fishing flow
- Failing: none; call sites not playtested (no Studio), checked by reading, selene, rojo build, luau-lsp analyze (same 7 errors as main)
- Commands: lune run tests fishing; selene src; stylua --check src tests; lune run tests; rojo build -o build/game.rbxl; bash .uak/bin/design-lint; bash .uak/bin/smoke --affected
- Next: Wait for review of SHA fa5f03a

## History
- 1796065220 | CLAIMED | devmoraless-5 | claim; next: write the three tests for the pure notifier, then call it in `onRequestCast` and `onSubmitExtraction` | Harness: unknown | Model: unknown
- 1796065683 | CLAIMED | devmoraless-5 | checkpoint; next: Wait for review of SHA fa5f03a | Harness: unknown | Model: unknown
