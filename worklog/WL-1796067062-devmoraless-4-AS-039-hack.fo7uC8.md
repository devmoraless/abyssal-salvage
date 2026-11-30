# worklog/WL-1796067062-devmoraless-4-AS-039-hack.fo7uC8.md · AS-039

## Live summary
- Done: ClientState store + single ProfileUpdated connection in HudController; HUD subscribes, FishingController reads get(); 16 tests; pushed c75bd91, PR 38
- Decision: subscribers get the defaults (0 coins, level 1) at once before the first payload; unchanged update notifies nobody; bad field keeps previous; connection lives in HudController.Start before the HUD opens
- Why: a RemoteEvent hands its queued events to the first connection only, so one connection plus a replaying store removes the start-order dependency
- Failing: none; acceptance item 5 (Studio check, docs/playtest.md 1.5) not done: no Studio access
- Commands: lune run tests clientstate; selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl; bash .uak/bin/design-lint; bash .uak/bin/smoke --affected
- Next: uak done, then wait for review of c75bd91; a human runs the Studio check

## History
- 1796067062 | CLAIMED | devmoraless-4 | claim; next: write the store in `tests/clientstate.spec.luau`, then move both listeners to it | Harness: unknown | Model: unknown
- 1796067595 | CLAIMED | devmoraless-4 | checkpoint; next: uak done, then wait for review of c75bd91; a human runs the Studio check | Harness: unknown | Model: unknown
