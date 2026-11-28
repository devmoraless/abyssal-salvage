# Lessons (uak learn)

Append-only. Format: - N | epoch | agent | task | paths | text. `uak recall` and `uak next` show the ones for your paths.

- 1 | 1795830723 | devmoraless-2 | AS-003 | src/shared/Assets/,tests/assets.spec.luau | String requires in src/shared: a module with children (init.luau) uses './Config/X', never '../' (fails in Studio). Theme builds Color3 at require and Lune has none: require it lazily or inject it. · src/shared/ · './' for pure data, inject Theme and services
- 2 | 1795906454 | devmoraless-2 | AS-026 | docs/art/,src/shared/Models/Generated.luau,src/shared/Models/MeshLoader/,tests/meshloader.spec.luau,docs/screens/AS-026/ | studio screen_capture · two captures sent in parallel hang past 120s and, once cancelled, every later capture is a blank white image until Studio is reopened · send one capture at a time, never cancel one
