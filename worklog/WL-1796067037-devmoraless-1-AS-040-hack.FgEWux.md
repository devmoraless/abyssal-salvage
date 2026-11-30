# worklog/WL-1796067037-devmoraless-1-AS-040-hack.FgEWux.md · AS-040

## Live summary
- Done: Criteria 1-3: six services call Net.getEvent, local helpers removed, source-reading test added (bfeac99, PR #37)
- Decision: Net require replaces the Remotes require on the same line; calls stay in the same Init/Start places
- Why: Remotes was read only by the helper's assert; FishingService and ShowcaseService use the same form
- Failing: none; assert cuts long messages near 500 chars so the test uses error(msg, 0)
- Commands: lune run tests net; selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl; luau-lsp analyze src/server/Services
- Next: Wait for review of SHA bfeac99

## History
- 1796067037 | CLAIMED | devmoraless-1 | claim; next: write the source-reading test, watch it name the six files, then swap the helper in each | Harness: unknown | Model: unknown
- 1796067567 | CLAIMED | devmoraless-1 | checkpoint; next: Wait for review of SHA bfeac99 | Harness: unknown | Model: unknown
