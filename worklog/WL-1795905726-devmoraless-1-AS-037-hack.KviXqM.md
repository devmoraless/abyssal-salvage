# worklog/WL-1795905726-devmoraless-1-AS-037-hack.KviXqM.md · AS-037

## Live summary
- Done: Cast.cooldownSeconds(Fishing.RATE_LIMITS)=(window+1s)/calls=2.75s replaces the typed 1.5s in FishingController; Space bound via ContextActionService High priority during tension, unbound in reset and on submit; 5 new tests in tests/minigame.spec.luau; item 1 already on main via AS-035
- Decision: limits passed in as a parameter (Minigame requires nothing); cooldown = max spacing over RequestCast, SubmitExtraction, CancelFishing; broken budget gives math.huge (fail closed)
- Why: RateLimit is a sliding window over accepted calls, window/calls is exactly safe; 1s jitter spread over the budget absorbs latency swing
- Failing: none; Space and touch not playtested (no Studio or device)
- Commands: lune run tests minigame; selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl; bash .uak/bin/design-lint; bash .uak/bin/smoke --affected
- Next: Wait for review of SHA 90c82ba (PR 19); human playtest of Space and touch

## History
- 1795905726 | CLAIMED | devmoraless-1 | claim; next: write the cooldown test against `Fishing.RATE_LIMITS`, then fix the three items in the controller | Harness: unknown | Model: unknown
- 1795905987 | CLAIMED | devmoraless-1 | checkpoint; next: Wait for review of SHA 90c82ba (PR 19); human playtest of Space and touch | Harness: unknown | Model: unknown
