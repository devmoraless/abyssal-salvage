# worklog/WL-1796059943-devmoraless-1-AS-018-hack.KGKNU8.md · AS-018

## Live summary
- Done: pure src/shared/Purchases (receipt ledger + pass cache), MonetizationService glue with hasPass, 25 tests; PR 29 at 970f6f0
- Decision: purchases[id]=false means pending, true means granted; receipts stay NotProcessedYet until DataService.save(player)->boolean exists; pass purchase event only triggers an engine re-check; bait product not grantable
- Why: record-save-grant with a true-only map loses a paid purchase when the grant fails or the server dies in between; DataService exposes no save with a result and is outside Paths; the purchase event can be fired by the client; nothing implements bait
- Failing: none open; service not playtested (no Studio), engine behavior unverified
- Commands: lune run tests purchases; selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl; bash .uak/bin/design-lint; bash .uak/bin/smoke --affected
- Next: Wait for review of SHA 970f6f0; human: add DataService.save, keep product ids 0 until then

## History
- 1796059943 | CLAIMED | devmoraless-1 | claim; next: write the receipt ledger decisions in `tests/purchases.spec.luau` | Harness: unknown | Model: unknown
- 1796060905 | CLAIMED | devmoraless-1 | checkpoint; next: Wait for review of SHA 970f6f0; human: add DataService.save, keep product ids 0 until then | Harness: unknown | Model: unknown
