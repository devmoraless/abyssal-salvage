# worklog/WL-1795906428-devmoraless-4-AS-011-hack.n7JDXC.md · AS-011

## Live summary
- Done: pure Pedestals rules + PedestalService + 19 Lune tests, pushed f4de622, PR 22
- Decision: best trophy = heaviest fish in inventory; one pedestal each; claim needs integer index 1..12 and server distance <= 16 studs; tip only with a trophy up, one per interval, no burst; paid into live profile via Pedestals.credit
- Why: status in this game is weight; spec says tip while the trophy stays there; schedule advances before paying so a tip is never paid twice
- Failing: none; heredocs over 8 KB were cut once, file rewritten in two parts
- Commands: lune run tests pedestals; selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl; bash .uak/bin/smoke; bash .uak/bin/design-lint
- Next: Wait for review of SHA f4de622; service needs a Studio playtest and security-reviewer

## History
- 1795906428 | CLAIMED | devmoraless-4 | claim; next: write the claim/release rules in `tests/pedestals.spec.luau` | Harness: unknown | Model: unknown
- 1795907060 | CLAIMED | devmoraless-4 | checkpoint; next: Wait for review of SHA f4de622; service needs a Studio playtest and security-reviewer | Harness: unknown | Model: unknown
