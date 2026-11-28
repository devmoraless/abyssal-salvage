# worklog/WL-1795844271-devmoraless-1-AS-035-hack.gu1LqZ.md · AS-035

## Live summary
- Done: Read the code and the tests; designed the change; no file edited, no commit
- Decision: Stopped before writing code: existing test remotes_match_the_plan_table pins exactly 24 RemoteEvents, so declaring CastRefused breaks it; tests only grow, a human must allow it (msg #52 to human)
- Why: tests/config.spec.luau:158 assert(count(Remotes.events) == #events); the events list at 127-152 has no CastRefused
- Failing: none run red; baseline lune run tests config = 8 passed, 0 failed
- Commands: bash .uak/bin/q lune run tests config
- Next: After UAK_HUMAN=NAME uak allow AS-035 --tests: add CastRefused to that list, write the 3 Tests, uak red, then Remotes + Fishing.CAST_REFUSALS closed table in src/shared/Fishing/init.luau + service fire + client handler

## History
- 1795844271 | CLAIMED | devmoraless-1 | claim; next: write the three tests, then the remote, the server fire and the client messages | Harness: unknown | Model: unknown
- 1795844418 | CLAIMED | devmoraless-1 | checkpoint; next: After UAK_HUMAN=NAME uak allow AS-035 --tests: add CastRefused to that list, write the 3 Tests, uak red, then Remotes + Fishing.CAST_REFUSALS closed table in src/shared/Fishing/init.luau + service fire + client handler | Harness: unknown | Model: unknown
