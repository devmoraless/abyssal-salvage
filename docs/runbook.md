# Runbook · Abyssal Salvage

How to release the game, how to roll a release back, what to watch afterwards, and what to do when something
goes wrong. For the human who publishes. The playtest checklist is [`playtest.md`](playtest.md).

Written from the repo on `main` at commit `19bdc52`. What comes from a file in this repo is stated as fact and
names the file. What describes the Creator Dashboard, Studio or Roblox itself comes from general knowledge and
is marked **(unverified: check against the current dashboard)**. The repo holds no record that the game has
been published or that the publish script has been run, and the script's upload endpoint is unconfirmed
(section 2).

## 1. Who publishes, and what they need

- **Only a human publishes**, to the test place and to the live place (`AGENTS.md` §1.3, `.uak/PROJECT.md`
  §Environments). The same goes for creating or pricing Game Passes and Developer Products and for changing
  the Experience Guidelines or the age rating. An agent that runs the publish script is refused (exit 3).
- The places, from `.uak/PROJECT.md` (the ids are still placeholders there; fill them in that file by PR, and
  keep them out of this one):

  | Environment | Place id | Published by |
  |---|---|---|
  | test place | `<place ID>` | a human, `bash scripts/publish-place.sh` |
  | live place | `<place ID>` | a human, on a release, `bash scripts/publish-place.sh --live` |

- In your shell (Git Bash on Windows), from `scripts/publish-place.sh`:
  - `rojo` and `curl` on the PATH. The Rojo version is pinned in [`rokit.toml`](../rokit.toml) (7.7.1).
  - `ROBLOX_API_KEY`: a user-owned Open Cloud key with the `universe:publish` permission.
  - `ROBLOX_TEST_PLACE_ID`, and `ROBLOX_LIVE_PLACE_ID` for a live publish.
- **The key never goes into the repo**, a commit, a PR, an issue, a log or a chat with an agent. It lives in
  your shell or a secret manager (`.env` files are git-ignored). If it is ever pasted somewhere, rotate it.
  A way to set it without leaving it in the shell history:

  ```bash
  read -rs ROBLOX_API_KEY && export ROBLOX_API_KEY
  ```

- Run the script from your own checkout of the repo, at its root. `UAK_AGENT` must not be set in that shell. In
  a directory that has an agent's `.uak-env` (an agent worktree) the script refuses with
  `publish-place: publishing is a human step (AGENTS.md 1.3). A human runs it with UAK_HUMAN=<name>.` unless
  `UAK_HUMAN` is set.

## 2. What the publish script does

[`scripts/publish-place.sh`](../scripts/publish-place.sh), read in full:

| Command | What it does |
|---|---|
| `bash scripts/publish-place.sh` | builds and publishes to the **test** place (`ROBLOX_TEST_PLACE_ID`) |
| `bash scripts/publish-place.sh --live` | builds and publishes to the **live** place (`ROBLOX_LIVE_PLACE_ID`); asks you to type the place id first |
| `bash scripts/publish-place.sh --save` | uploads to the test place as a saved version that is **not** published |
| `bash scripts/publish-place.sh --live --save` | the same for the live place (it still asks for the place id) |

In order, it:

1. Refuses any other argument (`Usage: … [--live] [--save]`, exit 2) and refuses agents (exit 3).
2. Stops if `ROBLOX_API_KEY` or the place id it needs is not set.
3. With `--live`, prints `Publish to the LIVE place <id>? Players will get this build. Type the place ID to
   confirm:` and sends nothing unless you type that exact id (`publish-place: not confirmed, nothing sent.`,
   exit 1).
4. Runs `mkdir -p build` and `rojo build -o build/game.rbxl`.
5. Uploads `build/game.rbxl` with `PATCH https://apis.roblox.com/assets/v1/assets/<place id>` and the key, then
   asks for the operation's result every 2 s, 60 times (2 minutes).
6. On success prints
   `PUBLISHED place <id> revision <rev> (published=true). Check it on a phone before telling anyone.`
   (`published=false` with `--save`) and exits 0.

Three things follow from how it works:

- **It publishes whatever is checked out in the directory you run it in**, uncommitted changes included. Check
  `git status` and `git log -1` first.
- **The place is replaced by the Rojo build.** [`default.project.json`](../default.project.json) maps only
  `src/shared`, `src/server` and `src/client`; the map, the ocean and the UI are built by code at server
  start. Anything edited by hand inside the place in Studio is gone after the next publish.
- **Write down the revision it prints**, with the commit and the time. That is what you go back to in a
  rollback.

### Every way it can stop

The script starts with `set -eu` (line 8), so it also stops at the first command that fails, with **that
command's** exit code and output. Only some stops print a line that starts with `publish-place:`.

| Script line | Cause | Exit code | What you see |
|---|---|---|---|
| 10 | an argument other than `--live` or `--save` | 2 | `Usage: scripts/publish-place.sh [--live] [--save]` |
| 11–12 | `UAK_AGENT` is set, or the directory has an agent's `.uak-env` and `UAK_HUMAN` is not set | 3 | `publish-place: publishing is a human step (AGENTS.md 1.3). A human runs it with UAK_HUMAN=<name>.` |
| 14 | `ROBLOX_API_KEY` is unset or empty | 1 | a line from bash, not from the script: `scripts/publish-place.sh: line 14: ROBLOX_API_KEY: set ROBLOX_API_KEY (never commit it)` |
| 15 or 18 | the place id is unset or empty (`ROBLOX_LIVE_PLACE_ID` with `--live`, else `ROBLOX_TEST_PLACE_ID`) | 1 | the same kind of bash line, ending `set ROBLOX_LIVE_PLACE_ID` or `set ROBLOX_TEST_PLACE_ID` |
| 17 | `--live` and what you typed is not the place id | 1 | `publish-place: not confirmed, nothing sent.` |
| 17 | `--live` and there is no input to read (no terminal) | 1 | nothing after the prompt: `read` fails and `set -e` stops the script |
| 19 | `mkdir -p build` fails | mkdir's code | mkdir's own error |
| 20 | `rojo build` fails | rojo's code | rojo's own output, no `publish-place:` line. If `rojo` is not on the PATH: bash's "command not found" and exit 127 |
| 21–24 | the upload `curl` fails: Roblox answers with an HTTP error (a bad key, a wrong endpoint), or there is no network | curl's code; 22 for an HTTP error | **only curl's one-line error**, no `publish-place:` line. The response body, which would say why, is lost: it goes into a variable and the script stops before using it |
| 26 | the upload was accepted but the answer has no `"path": "operations/…"` | 1 | `publish-place: unexpected answer: <the answer>` |
| 28 | a status request fails at the network level | curl's code | curl's one-line error, no `publish-place:` line. The upload had already been accepted: check the place's version history |
| 30 | the operation finished with an `"error"` | 1 | `publish-place: failed: <the answer>` |
| 36 | 60 status requests without `"done": true` | 1 | `publish-place: still processing after 2 min: <operation path>`; check the place's version history before trying again |
| 32 | success | 0 | `PUBLISHED place <id> revision <rev> (published=<true or false>). Check it on a phone before telling anyone.` |

Notes on the table:

- Line 21 runs `curl -sS --fail-with-body` inside `resp=$(…)`. That curl exits 22 on an HTTP status of 400 or
  more, and prints a line of the form `curl: (22) The requested URL returned error: <status>` **(unverified:
  the code and the wording are curl's documented behavior, not seen in a run of this script)**.
- The status request on line 28 has no `--fail`, so an HTTP error there does not stop the script: it keeps
  asking and ends on line 36.
- Up to and including line 20 nothing has been sent to Roblox.

### The upload endpoint is unconfirmed

Line 21 of the script uploads with:

```text
curl -sS --fail-with-body -X PATCH "https://apis.roblox.com/assets/v1/assets/$place"
```

and line 28 reads the result from `https://apis.roblox.com/assets/v1/$op`. The script's header (line 7) names
its source as `create.roblox.com/docs/cloud/guides/usage-place-publishing`.

From general knowledge, the documented Open Cloud route for publishing a place version is a different one:
`POST https://apis.roblox.com/universes/v1/{universeId}/places/{placeId}/versions?versionType=Published` (or
`Saved`), with the place file as the request body and an API key that is allowed to write that universe's
places. The script has no universe id anywhere. **(unverified: check against the current Open Cloud
documentation)**

Neither route is known to work: the repo holds no record of a run of the script, and neither route was
called while writing this runbook. If the script's route is wrong, the likely first symptom is the row for
lines 21–24 above: curl's HTTP error line, exit code 22, and no `publish-place:` message.

### If the script fails

- Keep what it printed and its exit code (`echo $?` right after). Do not paste the key anywhere.
- Fixing the script is not part of this runbook: it is a follow-up for the owner (blocker 3 in section 3).
- **No other way to publish is documented.** `plan.md` §Rollout and rollback and `CLAUDE.md` §Human-only
  actions name only this script, run by a human. The plan's "Nobody publishes from Studio. Saving the place
  is fine; publishing stays a human step." is one of its rules for agents using the Studio MCP
  (`plan.md` §Studio MCP); no file says how a human would publish without the script. This runbook does not
  suggest a fallback: the owner decides whether the release waits for the script to be fixed.

## 3. Before a release

Do these in order. Stop at the first one that fails.

1. **The commit.** In your checkout: `git fetch origin`, check out the commit to release (the tip of `main`, or
   the release tag), and confirm `git status` shows a clean tree.
2. **CI is green on that commit.** The workflow `uak` ([`.github/workflows/uak.yml`](../.github/workflows/uak.yml))
   runs on every pull request and on every push to `main`: a secret scan of tracked files
   (`bash .uak/bin/secret-scan --tracked`), a syntax check of the kit's scripts, the backlog graph
   (`bash .uak/bin/graph --file .uak/TASKS.md`), and the product smoke (`bash .uak/bin/smoke-project`). The
   product smoke is this command, which you can run yourself from the repo root:

   ```bash
   selene src && stylua --check src tests && lune run tests && mkdir -p build && rojo build -o build/game.rbxl
   ```

   At `19bdc52` it ends with `293 passed, 0 failed` from the tests and `Built project to game.rbxl`.
   One spec alone: `lune run tests <name>` for `tests/<name>.spec.luau`. To fix formatting:
   `stylua src tests`.
   (`CLAUDE.md` and `.uak/stacks/roblox/STACK.md` quote this gate with `rojo build -o /tmp/uak-game.rbxl`; what
   CI really runs is the line above, from `.uak/bin/smoke-project`.)
3. **The playtest checklist** ([`playtest.md`](playtest.md)) on the test place, with 2 or more players and a
   phone. Every spec item and every **RISK** item passes, and each **GAP** has a written decision.
4. **No open release blocker** (next section).
5. **A tag and a CHANGELOG entry** (`plan.md` §Rollout and rollback; `.uak/modes/marathon.md` §Integration:
   semver, cut by a human). There is no `CHANGELOG.md` in the repo yet; the first release creates it.

   ```bash
   git tag -a v<X.Y.Z> -m "<one line>"
   git push origin v<X.Y.Z>
   ```

### Release blockers known today (`19bdc52`)

1. **Developer Products must not be put on sale.** The server answers every receipt "not processed":
   `MonetizationService` confirms a purchase only after `deps.DataService.save(player)` returns true, and
   `src/server/Services/DataService.luau` has no `save` function. A buyer would pay, get nothing, and wait for
   Roblox to refund. The server says so once in its log:
   `[MonetizationService] DataService.save(player) does not exist: no purchase can be confirmed or granted`.
   Keep every product id in `src/shared/Config/MonetizationConfig.luau` at 0 and every product off sale until
   that save exists and its tests pass. `AbyssalBaitPack` has no effect at all yet and must stay off sale
   after that too.
2. **The playtest has never been run.** The tasks so far were verified by Lune tests and by reading the code.
   A few agents looked at single screens in Studio during their own tasks, but the repo holds no record of the
   whole game being played end to end with two players and a phone.
3. **The publish script has no recorded run, and its upload endpoint is unconfirmed** (section 2). Follow-up
   for the owner, outside this task: confirm or fix the publish endpoint in `scripts/publish-place.sh`; it
   should also print the response body on an HTTP error. The first run ever must be a publish to the test
   place. Until one has succeeded and is recorded in section 10, there is no proven way to publish to the
   live place or to roll back from Git (section 7, option B). If the first run stops without `PUBLISHED`,
   find its row in "Every way it can stop" (a wrong endpoint shows as curl's error line and exit 22, with no
   `publish-place:` message), keep the output without the key, and file a task.
4. **Placeholders in `.uak/PROJECT.md`:** both place ids, CODEOWNERS and the on-call person.
5. **Spec criteria that are not built**, listed in `playtest.md` as GAP: the Ghost Merchant, trading, a way to
   carry a catch, the AI models (one sample, not plugged in), the Anomaly Radar's display, the sonar sound ids.
   Releasing without them is the owner's decision, in writing.
6. **English text that players see** (the list is at the end of `playtest.md`), against the spec's rule that
   player-visible text is Spanish.
7. **Numbers marked TO VALIDATE in the code** (inventory cap 30, pedestal tip 5 coins
   per 60 s, streak rewards, bite delay 3 to 9 s, minigame speeds, title thresholds, the sell formula, the
   tide's fog and tint) and the open questions at the end of the spec have no human answer recorded. (The
   totem's price, 300 coins, is also marked TO VALIDATE, with a note that a human chose it.)

Game Pass ids are also 0. That blocks nothing: the passes simply do nothing until a human creates them and
fills the ids in by PR.

## 4. Publish to the test place

> **The script is unproven.** `scripts/publish-place.sh` has no recorded run, and its upload endpoint is
> unconfirmed (section 2, "The upload endpoint is unconfirmed"). The first run ever must be this one, against
> the **test** place. Expect it may fail: a wrong endpoint shows as curl's HTTP error line and exit code 22,
> with no `publish-place:` message. When a test publish first succeeds, record it in section 10; until that
> line is filled in, do not rely on the script for a live publish or a rollback.

Every merge to `main` goes to the test place (`plan.md` §Rollout and rollback).

1. In your checkout of `main`, clean tree (section 3, step 1).
2. Set the key (section 1) and the place id:

   ```bash
   export ROBLOX_TEST_PLACE_ID=<place ID>
   ```

3. Publish:

   ```bash
   bash scripts/publish-place.sh
   ```

4. Expect `PUBLISHED place <id> revision <rev> (published=true). …`. Write down the revision and the commit. If
   this is the script's first success, fill in the first line of section 10.
5. If it stops without `PUBLISHED`: run `echo $?` at once, find the row in section 2, "Every way it can stop",
   and follow "If the script fails". Nothing reached players: this is the test place.
6. Do the checks in section 6.

**Publishing from CI instead (opt-in, not enabled).**
[`.github/workflows/roblox-publish-test.yml.example`](../.github/workflows/roblox-publish-test.yml.example)
publishes the test place on every push to `main`, never the live place. To enable it, a human adds the repo
secrets `ROBLOX_API_KEY` and `ROBLOX_TEST_PLACE_ID` and renames the file to `roblox-publish-test.yml`. Before
that, fix its Rojo version: it downloads `v7.4.4` while `rokit.toml` pins 7.7.1. It runs this same unproven
script: do not enable it before a test publish by hand has succeeded.

## 5. Publish to the live place

> **The script is unproven.** `scripts/publish-place.sh` has no recorded run, and its upload endpoint is
> unconfirmed (section 2). Its first run ever must be against the test place (section 4), never this one. Do
> not run `--live` until section 10 records a successful test publish. If the script cannot publish on
> release day, no other way is documented in this repo (section 2, "If the script fails"): the release waits,
> or the owner decides.

Only for a release: the tag exists, the CHANGELOG has its entry, and the playtest passed on the test place
with this same commit. The test place gets its builds only from this script, so if section 10 has no recorded
successful test publish, stop here.

1. Check out the release tag in your checkout: `git switch --detach v<X.Y.Z>`. Clean tree.
2. Set the key and the place id:

   ```bash
   export ROBLOX_LIVE_PLACE_ID=<place ID>
   ```

3. Publish:

   ```bash
   bash scripts/publish-place.sh --live
   ```

4. At the prompt `Publish to the LIVE place <id>? Players will get this build. Type the place ID to confirm:`
   read the id it shows, then type it.
5. Expect `PUBLISHED place <id> revision <rev> (published=true). …`. Write down: the tag, the revision, the time,
   and the revision that was live before (your note from the previous release).
6. If it stops without `PUBLISHED`: run `echo $?` at once and find the row in section 2, "Every way it can
   stop". Up to script line 20 nothing was sent. From line 21 on, look at the live place's version history
   before anything else to see whether a new version exists **(unverified: check against the current
   dashboard)**, and do not simply run it again.
7. Do the checks in section 6, on a phone first.

Servers that were already running may keep the old build until they close **(unverified: check against the
current dashboard whether servers must be restarted or migrated to the new version, and how)**.

## 6. Right after publishing

On the test place and on the live place alike. About ten minutes, on a real phone and on a PC, with a second
player if you can. Item numbers are from [`playtest.md`](playtest.md).

- [ ] You can join, and the HUD shows your real coins and harpoon level (1.2 or 1.4).
- [ ] Cast, bite, tension bar, catch card (3.1, 3.2, 4.6, 5.1).
- [ ] Sell one fish; the coins rise once (6.2).
- [ ] Leave, join again: the coins, the harpoon and the fish are the same (15.1).
- [ ] The server log has no `[ServerError]` line and no `[DataService]` warning. On a live server the log is
  in the developer console **(unverified: check how to open the server log on a live server today)**.
- [ ] Nothing asks for a purchase.

If any of these fails on the live place, go to section 7.

Within 24 hours of a release, and then weekly, look at the Creator Dashboard (section 8) and file each
regression as a task (`.uak/stacks/roblox/modes/marathon.md` §Releases).

## 7. Rollback

**Who decides:** the owner. `.uak/PROJECT.md` names an on-call person, still a placeholder.
**When:** players cannot join or play, data is being lost or duplicated, or an exploit is live and the fix is
not minutes away. For a wrong balance number, prefer a Config change: balance lives in `src/shared/Config/`
and ships as its own small PR and publish.

First read "When a rollback is not safe" below. Then use one of the two ways.

**Which one during an incident:** option A does not use the publish script, so until the script has a
recorded successful run (section 10) it is the one to reach for. Option B depends on that script, which is
unproven. Option A's own steps are dashboard steps this repo cannot confirm; find the page once, calmly,
before the first live release, not during an incident.

### A. From the place's version history

This is the plan's method (`plan.md` §Rollout and rollback): republish the previous place version.

1. Find the revision that was live before the bad release (your note from section 5, step 5).
2. Open the live place on the Creator Dashboard, open its version history, pick that version and restore or
   publish it **(unverified: check against the current dashboard; the names of the page and of the button are
   not recorded in this repo)**.
3. If servers keep running the bad build, restart them **(unverified: same)**.
4. Do the checks in section 6.

### B. From Git

> **The script is unproven.** This option runs `scripts/publish-place.sh --live`, which has no recorded run
> and an unconfirmed upload endpoint (section 2). Do not rely on it in an incident until section 10 records a
> successful test publish; use option A. An incident is the wrong moment for the script's first run: if its
> endpoint is wrong it stops with curl's HTTP error line and exit code 22, and the bad build stays live.

The place is built only from this repo, so publishing an older commit gives the same game as that older
version. It creates a new version with the old code.

```bash
git switch --detach v<previous X.Y.Z>
bash scripts/publish-place.sh --live
```

If it stops without `PUBLISHED`, go to option A. Then do the checks in section 6, and write down the new
revision.

Either way, afterwards: note in the CHANGELOG what was rolled back and why, and open a task for the fix.

### What a rollback does not undo

- **Player data already saved.** Profiles live in the DataStore `PlayerData_v1`, one key per player
  (`Player_<UserId>`), not in the place. Coins, fish, harpoon levels and streak claims that the bad build
  granted or removed stay as they are.
- **Purchases.** Robux spent, passes bought and receipts are Roblox's, not the place's.
- **Experience settings** made on the dashboard: what is on sale, prices, the age rating
  **(unverified: check against the current dashboard which settings live outside the place)**.
- **Servers that are still running** the bad build, until they close (see above).
- **Funnel events** already sent to analytics.

There is no admin command or script in this repo that edits or restores a profile. Correcting data after an
incident needs a task.

### When a rollback is not safe: profile versions

From `src/shared/Profile/init.luau`, `src/shared/Profile/ProfileStore.luau` and `DataService.luau`:

- Every profile carries a `version`. Today `Profile.VERSION` is 1 and there are no migrations, so **rolling
  back between today's builds changes nothing about how profiles load.**
- A release that changes the profile's shape raises `Profile.VERSION` and ships a migration (old → new) with a
  Lune test that loads every older version (`plan.md` §Data and migrations). Migrations only go up; nothing
  converts a profile back down.
- Once that release is live, every player who joins has their profile rewritten at the new version.
- A server on an **older** build refuses a profile with a newer version. It leaves the stored record
  untouched and kicks the player with
  `We could not load your data, so we kept you out to protect it. Please rejoin in a minute.` The server log
  shows `[DataService] could not load <id> (unreadable): kicking, nothing is overwritten`. (Test:
  `a_profile_from_a_newer_version_is_neither_loaded_nor_touched` in `tests/datastore.spec.luau`.)

So, after a release that raised `Profile.VERSION`:

- **Rolling back locks out every player who played on the new build.** Their data is not damaged, but they
  cannot join until a build that reads the new version is live again.
- The same happens during the rollout itself to a player who leaves a new server and lands on an old one that
  is still running.
- Prefer to **fix forward**: publish a new build that keeps the new version and fixes the bug. Roll back only
  if the new build is damaging data, and say so to players.
- Before releasing a version change, read that release's rollback note (`.uak/stacks/roblox/modes/marathon.md`
  §Data: every shape change ships one) and never delete a field in the same release that stops writing it.

To know whether a release raised the version: `git diff <previous tag> <new tag> -- src/shared/Profile/init.luau`
and look for `Profile.VERSION`.

## 8. Creator Dashboard: what to watch

When: within 24 hours of every release, then weekly (`plan.md` §Observability names retention, server FPS and
crash rate). The targets are the measurable requirements in `.uak/PROJECT.md`. Where each number sits on the
dashboard is **(unverified: check against the current dashboard)** for every row.

| What | Trouble is | Then |
|---|---|---|
| Server heartbeat (server FPS) on full servers, target 30 players | under 55 FPS | find what grew with the player count; section 9, "Lag" |
| DataStore requests and errors | any throttling or budget error, or requests climbing faster than players | section 9, "DataStore budget errors" |
| Onboarding funnel: 1 `join`, 2 `first_cast`, 3 `first_catch`, 4 `first_sale`, 5 `second_session` | a sharp drop between `join` and `first_catch` compared with the previous release | play as a new player with a stopwatch (`playtest.md` 17.1); the target is a first catch within 60 s |
| Crash rate | higher than the week before the release | read `[ServerError]` lines; test on the lowest phone you have |
| Client memory on phones | crashes or reports from low-end phones | `playtest.md` section 16 on a real phone |
| Retention | lower than the week before the release | compare with what the release changed |

Notes on reading them:

- `.uak/PROJECT.md` sets numbers only for the heartbeat (55 FPS at 30 players) and the first catch (60 s). It
  sets none for crash rate, retention or memory, so compare with the previous week.
- The funnel records which steps a player reached, not how long they took. The 60-second target is measured
  with a stopwatch, not on the dashboard.
- Until `FishingService` calls `AnalyticsService.step`, `first_cast` is logged together with `first_catch`, so
  those two counts are equal and a player who casts but never catches does not show.
- "Zero lost profiles" has no dashboard number. It is watched through the `[DataService]` lines in the server
  log (below) and through player reports.

### Server log lines that matter

The server writes these with `warn`. Ids are Roblox user ids; `[ServerError]` lines never carry player names.

| Line starts with | Meaning |
|---|---|
| `[DataService] could not load <id> (<reason>): kicking, nothing is overwritten` | the profile did not load. `locked`: another server holds it. `unreadable`: newer version or a damaged record. `datastore`: the DataStore kept failing |
| `[DataService] auto-save for <id> failed (<reason>)` | one auto-save failed; the next runs 60 s later |
| `[DataService] <final save / shutdown save> for <id> FAILED (<reason>): progress since the last auto-save is lost` | **data loss**, up to 60 s of play for that player |
| `[DataService] lost the session of <id> to another server: kicking` | the session lock moved; the player was removed so nothing is overwritten |
| `[FishingService] <id> sent an impossible <cast / extraction>: <reason> (strike <n>)` | a request no honest client sends; 8 strikes inside 120 s kick the player |
| `[FishingService] could not store a catch for <id>: <reason>` | a catch was lost after the fight (rare) |
| `[PedestalService] <id> sent an impossible <claim / release> index (<type>)` | a hand-made pedestal request |
| `[MonetizationService] DataService.save(player) does not exist: …` | someone tried to buy a product; see blocker 1 |
| `[MonetizationService] a game pass check never got an answer from the engine: treated as not owned` | Roblox did not answer after several minutes of retries; the player plays without the pass |
| `[AnalyticsService] LogOnboardingFunnelStepEvent failed: funnel steps are not being recorded` | the funnel is not reaching Roblox |
| `[ServerError] count=<n> script=<path> message=<text> trace=<text>` | an unhandled error in a server script, one line per distinct error, names scrubbed |

## 9. Incidents

For each: the signs, what to check first, what to do, who decides. The owner decides everything that touches
players (rollback, taking something off sale, what to tell players). Agents can investigate and prepare a
fix PR; they never publish.

### "I lost my coins / my fish" (data loss)

- **First checks.** When, and what was lost. Search the server log around that time for the player's user id
  on `[DataService]` lines. `… FAILED … progress since the last auto-save is lost` is a failed final save: at
  most the last 60 s. `could not load … kicking` means they were kept out and nothing was written. No line at
  all: suspect the game's logic (a sale, a full backpack: `[FishingService] could not store a catch`).
- **Do.** One player and a failed save: note it, and check the DataStore status that day. Several players
  after a release: stop and decide on a rollback (section 7) before more profiles are written.
- **Restoring a profile.** No tool in this repo does it. The record is the key `Player_<UserId>` in
  `PlayerData_v1`, shaped `{ lockedBy, sessionId, lockedAt, profile }`. Roblox keeps earlier versions of a
  DataStore key for some time **(unverified: check the current DataStore documentation for how long and how to
  read them before promising a restore)**.
- **Never** hand a player a default profile to "fix" a failed load. The code kicks instead, on purpose: a
  default profile would overwrite their real data on the next save.

### Players are kicked when they join

The message is `We could not load your data, so we kept you out to protect it. Please rejoin in a minute.`
The reason is in the server log line `[DataService] could not load <id> (<reason>)`:

- `locked`: another server still holds the profile. A join tries 6 times with a 3 s wait between tries
  (5 waits, about 15 s in all). A lock left by a crashed server is taken over after 10 minutes. One player:
  tell them to wait 10 minutes. Many players at once: servers are crashing; read the `[ServerError]` lines
  and the crash rate.
- `unreadable` right after a rollback: the profile was written by a newer build (section 7). Publish a build
  that reads that version.
- `datastore`: the DataStore kept failing after 5 tries. Check Roblox's status; nothing was written.

### DataStore budget errors

- **Signs.** Throttling or budget warnings in the server log or on the dashboard **(unverified: check where the
  current dashboard shows DataStore usage)**, and `[DataService] auto-save … failed` lines.
- **What the game does by design** (`DataService.luau`): one load per join (tried up to 5 times with a
  growing wait when the DataStore fails, and up to 5 more times, 3 s apart, while another server holds the
  profile), one save per player every 60 s, one final save when a player leaves or the server closes.
  Nothing else in `src/` calls the DataStore.
- **First checks.** Did a release add DataStore calls outside `DataService`? Is a join loop (kick, rejoin)
  multiplying loads? Are servers much fuller than the 30 players the budget was planned for?
- **Do.** If a release caused it, roll back or fix forward. The auto-save interval is `AUTOSAVE_SECONDS` in
  `DataService.luau`; changing it is a code change with its own PR and review, not a setting.

### An exploit report

The threat model is in `plan.md` §Threat model. The server decides every catch, weight, price and currency
change; the client only asks.

- **First checks.** Which remote, and what the player gained. In the server log:
  `[FishingService] <id> sent an impossible …` (far casts, instant or repeated extractions; 8 strikes inside
  120 s kick) and `[PedestalService] <id> sent an impossible …`. Sales, upgrades, the totem and the streak
  refuse silently and log nothing: for those, reproduce the report on the test place.
- **Do.** Reproduce on the test place, never on live. Open a task; the fix PR gets the `security-reviewer`
  (mandatory for remotes, currency, inventory and purchases). If coins or fish are being duplicated on live,
  decide on a rollback now: every minute writes more profiles that a rollback will not undo.
- **Afterwards.** Coins already duplicated stay in those profiles. Correcting them needs a task (no tool
  exists).

### An event is stuck

- **Crimson Tide** (`EventService.luau`): one timer per server; the first tide comes 30 minutes after the
  server starts, lasts 10, and repeats every 30. Each server has its own. There is no command to start or
  stop one. The timer loop has no error guard: if one step throws, that server's tide freezes as it is (red
  for good, or never again) until the server closes. Look for a `[ServerError]` line naming `EventService`.
- **Sonar Totem** (`TotemService.luau`): 15 minutes per activation, at most one hour stacked. Its rings stop
  when the buff ends.
- **Do.** A stuck event is per server and ends when that server closes; a new server starts clean. Shut the
  affected server down **(unverified: check how the current dashboard shuts down one server)**: the shutdown
  save runs first. If every server gets stuck, it is a bug in the release: roll back or fix forward.
- Clients show no banner or timer for either event at this commit, so "I cannot see the event" is expected,
  not an incident.

### Purchases are not arriving

- **Developer Products:** expected today. Nothing can be granted (blocker 1). If a product is on sale, **take
  it off sale now** (the owner, on the dashboard). The server answered "not processed" for each receipt, so
  nothing was granted and the purchases stay open at Roblox, which refunds unprocessed purchases
  **(unverified: check the current documentation for when)**. Tell affected players.
- **Game Passes:** a pass only works after a human puts its id in `MonetizationConfig.luau` and that build is
  published. Ownership is checked in the background when a player joins, and counts as "not owned" until
  Roblox answers; a pass bought in-game is re-checked at once and again after 5, 15, 30 and 60 s. If a player
  owns a pass and it does nothing after a few minutes: check the id in Config against the dashboard, look
  for `[MonetizationService] a game pass check never got an answer`, and ask them to rejoin.
- `VIPBoat` does nothing in v1 (out of scope in the spec) and the Anomaly Radar's species is not shown on the
  client yet: do not sell either before that changes.

### Lag, or server errors after a release

- **First checks.** Server heartbeat on the dashboard against the 55 FPS target; `[ServerError]` lines (one
  per distinct error, with a count); whether it started with the release.
- **Do.** Started with the release and players are affected: roll back (section 7), then debug on the test
  place. Otherwise file a task with the `[ServerError]` lines; they carry no player names, so they can be
  pasted into a task as they are.

## 10. Release record

**First successful run of `scripts/publish-place.sh`:** not yet. When it happens, replace this line with the
date, the commit, the place (test) and the revision it printed, and say whether the endpoint in the script
was the one that worked or had to be changed. The "unproven script" notes in sections 4, 5 and 7 apply until
then.

Keep one line per publish, in the CHANGELOG or the release notes:

| Date (UTC) | Place | Tag / commit | Revision printed | Revision before | Playtest run by | Notes |
|---|---|---|---|---|---|---|
| | | | | | | |
