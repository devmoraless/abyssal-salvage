# TASKS · Abyssal Salvage v1 (marathon, Roblox)

State lives on the `claims` branch (`uak status`); this file holds only tasks. Spec: `docs/specs/001-abyssal-salvage-v1/`
(`spec.md` for the criteria, `plan.md` for the tree, data, remotes and threats). Game design: `docs/GDD.md`.
Every service follows the service contract in `plan.md` (Priority, Init(deps), Start) and keeps its rules in a pure
module under `src/shared/<Feature>/`, tested with Lune. Player-visible text is in Spanish.
Creatures, harpoons and props are AI meshes generated in Studio and stored as asset IDs (`plan.md` §AI-generated models).
The map and the models are code; Roblox Studio (through its MCP server) is only for playing, reading the console and
taking screenshots, one agent at a time (`plan.md` §Studio MCP). Every visual task attaches those screenshots.

## AS-001 · Setup: toolchain, service loaders, CI and the publish script

- **Type:** setup
- **Priority:** P0
- **Estimate:** 60 min
- **Rubric / Spec:** `docs/specs/001-abyssal-salvage-v1/plan.md` §Design
- **Depends on:** None
- **Uses contract:** AS-002
- **Paths:** rokit.toml, wally.toml, default.project.json, selene.toml, stylua.toml, src/server/init.server.luau, src/client/init.client.luau, src/client/UIController.luau, src/shared/Loader/, tests/init.luau, tests/loader.spec.luau, scripts/, .github/workflows/
- **Freeze-Allowed:** no
- **Acceptance:**
  - `rokit.toml` pins rojo, wally, selene, stylua, luau-lsp and lune; `rokit install` works on a clean machine
  - The server entry loads every module in `Server/Services` and the client entry every module in `Client/Controllers`, through `src/shared/Loader/`: all `Init(deps)` in `Priority` order, then all `Start()`; a module that errors is logged and the rest still load
  - `src/client/UIController.luau` opens and closes screens by name; each folder in `src/client/ui/` (except `kit/`) registers itself
  - `bash .uak/bin/uak init-smoke --command "selene src && stylua --check src tests && lune run tests && rojo build -o build/game.rbxl"` is set, and CI runs the same steps
  - `bash .uak/bin/uak deploy --write` has created `scripts/publish-place.sh` (test place by default)
- **Tests:** inits_services_in_priority_order, starts_only_after_every_init, keeps_loading_when_one_module_errors, passes_every_service_in_deps
- **Verify:** `lune run tests loader`
- **Next step:** `rokit init`, add the six tools, then write `src/shared/Loader/init.luau` against `tests/loader.spec.luau`

## AS-002 · Contract: types, config tables, remotes and the rate limiter

- **Type:** contract
- **Priority:** P0
- **Estimate:** 60 min
- **Rubric / Spec:** `plan.md` §Contracts, §Data · GDD §3
- **Depends on:** None
- **Paths:** src/shared/Types.luau, src/shared/Config/, src/shared/Remotes.luau, src/shared/RateLimit/, tests/config.spec.luau, tests/ratelimit.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - `Types.luau` exports FishInstance, PlayerData (profile v1 from `plan.md`), ServerEventState and the Service type
  - `Config/` holds CreaturesConfig, MutationsConfig, EquipmentConfig (GDD §3, numbers exact), MonetizationConfig (IDs set to 0 with a comment: a human fills them), EventsConfig (30/10 min tide, ×2.5, totem +25 %/+15 %/15 min, merchant 10 min/hour) and EconomyConfig (inventory cap, pedestal tip, streak rewards, marked To validate)
  - `Remotes.luau` declares every remote in the `plan.md` table
  - `RateLimit` allows N calls per window per player and per remote, and forgets a player who leaves
- **Tests:** every_species_has_a_valid_zone_and_ordered_weight_range, mutation_weights_sum_to_100, harpoon_costs_rise_with_level, rate_limit_blocks_the_call_over_the_budget, rate_limit_resets_after_the_window, rate_limit_forgets_a_player_who_left
- **Verify:** `lune run tests config && lune run tests ratelimit`
- **Next step:** copy the three tables of GDD §3 into `src/shared/Config/` as typed Luau tables

## AS-003 · Placeholders: models and a dev map when Studio assets are missing

- **Type:** contract
- **Priority:** P0
- **Estimate:** 45 min
- **Rubric / Spec:** spec §Placeholders · GDD §4
- **Depends on:** None
- **Uses contract:** AS-002, AS-004, AS-023, AS-024, AS-025, AS-026
- **Paths:** src/shared/Assets/, tests/assets.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - `Assets.creature(speciesId)` returns, in order: a clone of `ReplicatedStorage.Assets.Creatures.<id>`, the generated mesh from `src/shared/Models/MeshLoader/` (AS-026), the low-poly builder (AS-024), or a placeholder Model with a PrimaryPart, a `HoldPoint` attachment and a BillboardGui with the name
  - `Assets.harpoon(level)` returns the Tool or a placeholder Tool with a Handle and a `Tip` attachment
  - `Assets.map()` returns CentralRig, the 12 pedestals and the 3 zones (with `DepthTier`), building simple placeholders for whatever is missing
  - Colors come from `Theme.luau`
- **Tests:** returns_the_real_model_when_it_exists, prefers_the_generated_mesh_then_the_low_poly_model, builds_a_placeholder_with_holdpoint_when_missing, builds_missing_zones_with_their_depth_tier, never_duplicates_an_existing_map_piece
- **Verify:** `lune run tests assets`
- **Next step:** write the pure "what is missing" decision against a fake Instance tree in `tests/assets.spec.luau`

## AS-004 · Design lock: Theme, UI kit and the HUD shell

- **Type:** contract
- **Priority:** P0
- **Estimate:** 45 min
- **Rubric / Spec:** spec §Non-functional (UI)
- **Depends on:** None
- **Paths:** src/shared/Theme.luau, src/client/ui/kit/, src/client/ui/hud/, docs/DESIGN.md
- **Freeze-Allowed:** no
- **Acceptance:**
  - `Theme.luau` holds every color, font, size and spacing, plus `Theme.mutation` with the GDD colors (Bioluminescent #00F5D4, Corrupt #9B5DE5, Colossal #FBBF24)
  - The UI kit has Button, Panel, Label, ProgressBar, Toast and Modal, sized with Scale + UIScale, touch targets of 44 px or more
  - The HUD shell shows coins, harpoon level, current zone and a slot for the event banner, clear of the thumbstick and jump button
  - A human picks the look from Studio screenshots on PC 1280×720 and phone 390×844, recorded in `docs/DESIGN.md`
  - `bash .uak/bin/design-lint` passes
- **Test-First:** no (visual work, checked by design-lint and the screenshots)
- **Verify:** `bash .uak/bin/design-lint`
- **Next step:** run `/uak-design-lock` and propose 3 directions as Theme variants with screenshots

## AS-005 · Player data: profile v1 and DataService with a session lock

- **Type:** feature
- **Priority:** P0
- **Estimate:** 90 min
- **Rubric / Spec:** spec §Non-functional (zero lost profiles) · `plan.md` §Data
- **Depends on:** None
- **Uses contract:** AS-002
- **Paths:** src/shared/Profile/, src/server/Services/DataService.luau, tests/profile.spec.luau, tests/datastore.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Pure `Profile`: default v1, `migrate`, `addCatch` (inventory cap unless InfiniteStorage), records and bestiary updates
  - DataService (Priority 0) uses only `UpdateAsync`, a session lock with `game.JobId` (stale after 10 min), retries with backoff, auto-save every 60 s, and saves on PlayerRemoving and BindToClose
  - The DataStore sits behind an interface; the tests use a Fake
  - Reviewed by `security-reviewer`
- **Tests:** new_player_gets_a_default_v1_profile, add_catch_updates_record_and_bestiary, inventory_full_refuses_a_catch_without_infinite_storage, second_server_cannot_load_a_locked_profile, stale_lock_can_be_taken_over, save_retries_then_reports_failure
- **Verify:** `lune run tests profile && lune run tests datastore`
- **Next step:** write `tests/profile.spec.luau` from `plan.md` §Data, then `src/shared/Profile/init.luau`

## AS-006 · RNG: species, weight and mutation on the server

- **Type:** feature
- **Priority:** P0
- **Estimate:** 60 min
- **Rubric / Spec:** spec §RNG
- **Depends on:** None
- **Uses contract:** AS-002
- **Paths:** src/shared/Rng/, src/server/Services/RNGService.luau, tests/rng.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Pure `Rng.roll(zone, modifiers, random)` returns `{ speciesId, kg, mutationId }` from Config, with a seeded `Random` passed in
  - Luck (harpoon, totem, Double Luck pass) shifts odds toward rarer species and mutations; Crimson Tide multiplies non-Normal mutations by 2.5 and allows event-only species
  - The weight is always inside the species range
- **Tests:** only_rolls_species_of_the_zone, weight_stays_inside_the_species_range, mutation_rates_match_64_22_10_4_over_many_rolls, crimson_tide_multiplies_mutation_odds_by_2_5, luck_raises_rare_odds_without_changing_weight
- **Verify:** `lune run tests rng`
- **Next step:** write the distribution test with `Random.new(42)` and 20,000 rolls

## AS-007 · Fishing on the server: cast, bite, extraction, anti-exploit

- **Type:** feature
- **Priority:** P0
- **Estimate:** 90 min
- **Rubric / Spec:** spec §Fishing · GDD §6
- **Depends on:** None
- **Uses contract:** AS-002, AS-005, AS-006
- **Paths:** src/shared/Fishing/, src/server/Services/FishingService.luau, tests/fishing.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Pure state machine idle → waiting → bite → resolved, with the checks: 65 studs, zone tier vs harpoon level, one session per player, 2.0 s minimum after the bite, one extraction per bite
  - The catch is rolled at the bite and kept on the server; `BiteTriggered` carries only the difficulty (plus the species with Anomaly Radar)
  - An accepted extraction goes to DataService, fires `CatchRevealed`, and `GlobalAnnouncement` for Epic, Mythic, Singularity or Colossal
  - Every remote is rate-limited; impossible values are flagged
  - Reviewed by `security-reviewer`
- **Tests:** accepts_a_cast_in_range_in_an_unlocked_zone, rejects_a_cast_beyond_65_studs, rejects_a_cast_in_a_locked_zone, rejects_extraction_before_2_seconds, rejects_extraction_without_a_bite, bite_sends_only_difficulty
- **Verify:** `lune run tests fishing`
- **Next step:** write the state machine transitions in `tests/fishing.spec.luau`

## AS-008 · Fishing on the client: cast, minigame and its screen

- **Type:** feature
- **Priority:** P0
- **Estimate:** 90 min
- **Rubric / Spec:** spec §Minigame
- **Depends on:** AS-004
- **Uses contract:** AS-002, AS-007
- **Paths:** src/shared/Minigame/, src/client/Controllers/FishingController.luau, src/client/ui/minigame/, tests/minigame.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Raycast to the water on click or tap sends `RequestCast`; the cast shows the line and the wait
  - Pure `Minigame.step(state, dt, holding)`: the bar rises while held and falls otherwise, progress rises on overlap and never drops below 0, the bar grows with the visor bonus, and the target speeds up with difficulty
  - Mouse, touch and Space all work; reaching 100 % sends `SubmitExtraction`
  - Recipe: flow · Hero: the tension bar
- **Tests:** bar_rises_while_held_and_falls_when_released, progress_fills_only_on_overlap, progress_never_goes_below_zero, visor_bonus_widens_the_bar, difficulty_speeds_up_the_target
- **Verify:** `lune run tests minigame`
- **Next step:** write `Minigame.step` against `tests/minigame.spec.luau`

## AS-009 · Catch feedback: reveal card, VFX, sounds and announcements

- **Type:** feature
- **Priority:** P1
- **Estimate:** 75 min
- **Rubric / Spec:** spec §Feedback · GDD §2A
- **Depends on:** AS-004
- **Uses contract:** AS-002, AS-007
- **Paths:** src/shared/Feedback/, src/client/Controllers/VFXController.luau, src/client/Controllers/SoundController.luau, src/client/ui/catchreveal/, tests/feedback.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Before a bite: a light camera shake, and a sonar beep whose interval shortens
  - On a rare or mutated catch: a 0.12 s hit-stop, a vertical beam in `Theme.mutation`, a camera shake, and a card with weight and multiplier, plus "¡NUEVO RÉCORD PERSONAL!" when `isRecord`
  - `GlobalAnnouncement` appears as a system message in chat
  - Audio IDs come from Config (placeholders until a human sets them)
- **Tests:** beep_interval_shortens_toward_the_bite, common_normal_catch_gets_no_beam, mutated_catch_gets_a_beam_in_its_color, record_catch_shows_the_record_label
- **Verify:** `lune run tests feedback`
- **Next step:** write the pure "which effects for this catch" table in `src/shared/Feedback/`

## AS-010 · Carry a catch: scaled by weight, welded to the player

- **Type:** feature
- **Priority:** P1
- **Estimate:** 60 min
- **Rubric / Spec:** spec §Status · GDD §2B
- **Depends on:** None
- **Uses contract:** AS-002, AS-003, AS-005
- **Paths:** src/shared/Showcase/, src/server/Services/ShowcaseService.luau, tests/showcase.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Pure `Showcase.scale(kg, mutationId)`: logarithmic in kg, times the mutation's scale, clamped so the largest dragon stays playable
  - `CarryCatch` clones the model from `Assets`, scales it, and welds it at `HoldPoint` with Massless and CanCollide off; nil stops carrying
  - Only fish in the player's inventory can be carried
- **Tests:** scale_grows_logarithmically_with_weight, colossal_scales_more_than_normal, scale_is_clamped_for_the_heaviest_dragon, cannot_carry_a_fish_not_in_inventory
- **Verify:** `lune run tests showcase`
- **Next step:** pick the log curve and clamp in `tests/showcase.spec.luau` from the GDD weight ranges

## AS-011 · Pedestals: claim, show the trophy, passive tips

- **Type:** feature
- **Priority:** P1
- **Estimate:** 60 min
- **Rubric / Spec:** spec §Status
- **Depends on:** None
- **Uses contract:** AS-002, AS-003, AS-005, AS-010
- **Paths:** src/shared/Pedestals/, src/server/Services/PedestalService.luau, tests/pedestals.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - 12 pedestals; a player claims a free one, at most one each, and it frees when they leave
  - It shows their best trophy (scaled, from `Showcase`) and a BillboardGui with name, mutation, weight and owner
  - It pays the tip from EconomyConfig on its interval while claimed
- **Tests:** claims_a_free_pedestal, refuses_a_taken_pedestal, one_pedestal_per_player, frees_the_pedestal_when_the_owner_leaves, pays_a_tip_each_interval
- **Verify:** `lune run tests pedestals`
- **Next step:** write the claim/release rules in `tests/pedestals.spec.luau`

## AS-012 · Economy: sell, upgrade the harpoon, and the shop screens

- **Type:** feature
- **Priority:** P1
- **Estimate:** 90 min
- **Rubric / Spec:** spec §Economy
- **Depends on:** AS-004
- **Uses contract:** AS-002, AS-005
- **Paths:** src/shared/Economy/, src/server/Services/EconomyService.luau, src/client/ui/shop/, tests/economy.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Pure `Economy.price(fish)` with the formula in the spec's open question (To validate) and `Economy.canUpgrade(profile)`
  - `SellNPC` and `UpgradeNPC` ProximityPrompts open the shop; the sale removes the fish before paying, and the upgrade charges once and raises the level by one
  - `Economy.price` is the one source of truth for what a fish is worth: `FishInstance.value`, written at the catch by `Fishing.valueOf` (To validate), is informational and must be removed or made equal to it
  - Selling the fish the player is carrying calls `ShowcaseService.stopCarrying(player)` (through `deps.ShowcaseService`)
  - Recipe: list · Hero: the sell total
  - Reviewed by `security-reviewer`
- **Tests:** price_uses_species_weight_and_mutation, selling_removes_the_fish_before_paying, selling_twice_pays_once, upgrade_needs_enough_coins, upgrade_cannot_skip_a_level
- **Verify:** `lune run tests economy`
- **Next step:** write `tests/economy.spec.luau` from the price formula in the spec

## AS-013 · Server leaderboard and titles

- **Type:** feature
- **Priority:** P1
- **Estimate:** 60 min
- **Rubric / Spec:** spec §Status
- **Depends on:** None
- **Uses contract:** AS-002, AS-003, AS-005
- **Paths:** src/shared/Leaderboard/, src/server/Services/LeaderboardService.luau, tests/leaderboard.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Pure top 5 of the heaviest catches on this server, and a title by thresholds in Config (To validate)
  - The `ServerLeaderboard` SurfaceGui shows the top 5; a BillboardGui over each avatar shows the title
  - `LeaderboardUpdated` fires on change, at most once a second
- **Tests:** keeps_the_five_heaviest_catches, a_player_leaving_drops_from_the_board, title_follows_the_thresholds
- **Verify:** `lune run tests leaderboard`
- **Next step:** write the top-5 insert rules in `tests/leaderboard.spec.luau`

## AS-014 · Crimson Tide event

- **Type:** feature
- **Priority:** P1
- **Estimate:** 60 min
- **Rubric / Spec:** spec §Events
- **Depends on:** None
- **Uses contract:** AS-002, AS-006
- **Paths:** src/shared/Events/, src/server/Services/EventService.luau, tests/events.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Pure scheduler: starts every 30 min for 10 min; a summon starts it now, or extends it when already active
  - While active: red `Lighting.FogColor` and a red `ColorCorrectionEffect`, restored after; RNG gets the ×2.5 modifier
  - `EventStateChanged` tells clients when it ends
- **Tests:** tide_starts_every_30_minutes, tide_lasts_10_minutes, summon_starts_the_tide_now, summon_during_a_tide_extends_it
- **Verify:** `lune run tests events`
- **Next step:** write the scheduler with injected time in `tests/events.spec.luau`

## AS-015 · Global Sonar Totem

- **Type:** feature
- **Priority:** P1
- **Estimate:** 45 min
- **Rubric / Spec:** spec §Events
- **Depends on:** None
- **Uses contract:** AS-002, AS-005, AS-006
- **Paths:** src/shared/Totem/, src/server/Services/TotemService.luau, tests/totem.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Activating it (coins from Config, or the product) gives everyone +25 % luck and +15 % bite speed for 15 min; a second activation extends it
  - The server announces the benefactor and starts water ripples
  - Paying with coins charges once and only with enough coins
- **Tests:** activation_buffs_everyone_for_15_minutes, second_activation_extends_the_buff, refuses_activation_without_enough_coins
- **Verify:** `lune run tests totem`
- **Next step:** write the buff timer in `tests/totem.spec.luau`

## AS-016 · 7-day daily streak

- **Type:** feature
- **Priority:** P1
- **Estimate:** 45 min
- **Rubric / Spec:** spec §Events and retention
- **Depends on:** AS-004
- **Uses contract:** AS-002, AS-005
- **Paths:** src/shared/Streak/, src/server/Services/StreakService.luau, src/client/ui/streak/, tests/streak.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Pure streak by UTC day from `os.time()`: next day advances, a missed day resets, day 7 wraps to 1, the same day claims once
  - A screen shows the 7 rewards and the claim button
  - Recipe: list · Hero: today's reward
- **Tests:** next_utc_day_advances_the_streak, missed_day_resets_to_one, day_seven_wraps_to_one, same_day_claims_once
- **Verify:** `lune run tests streak`
- **Next step:** write the day math in `tests/streak.spec.luau`

## AS-017 · Bestiary screen

- **Type:** feature
- **Priority:** P1
- **Estimate:** 45 min
- **Rubric / Spec:** GDD §7 phase 4
- **Depends on:** AS-004
- **Uses contract:** AS-002, AS-005
- **Paths:** src/shared/Bestiary/, src/client/ui/bestiary/, tests/bestiary.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Lists all 9 species by zone; unseen ones are silhouettes; seen ones show count, record and the mutations found
  - Recipe: list · Hero: the record of the selected species
- **Tests:** unseen_species_show_as_unknown, seen_species_show_count_and_record, lists_found_mutations
- **Verify:** `lune run tests bestiary`
- **Next step:** write the pure view model from a profile in `tests/bestiary.spec.luau`

## AS-018 · Monetization: game passes and developer products

- **Type:** feature
- **Priority:** P1
- **Estimate:** 90 min
- **Rubric / Spec:** spec §Economy and monetization · `plan.md` §Threat model
- **Depends on:** None
- **Uses contract:** AS-002, AS-005, AS-014, AS-015
- **Paths:** src/shared/Purchases/, src/server/Services/MonetizationService.luau, tests/purchases.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Game passes (DoubleLuck, InfiniteStorage, AnomalyRadar, VIPBoat) checked on join and on purchase, cached per player
  - `ProcessReceipt`: records `PurchaseId` in the profile and saves before granting; a duplicate grants nothing; any failure returns `NotProcessedYet`
  - Products call the Totem, the Tide or the bait grant through `deps`
  - IDs and prices are created by a human on the Creator Dashboard and written into MonetizationConfig
  - Reviewed by `security-reviewer`
- **Tests:** grants_a_receipt_once, duplicate_receipt_grants_nothing, failed_save_returns_not_processed_yet, owned_pass_applies_its_effect
- **Verify:** `lune run tests purchases`
- **Next step:** write the receipt ledger decisions in `tests/purchases.spec.luau`

## AS-019 · Ghost Merchant

- **Type:** feature
- **Priority:** P2
- **Estimate:** 60 min
- **Rubric / Spec:** spec §Events and retention
- **Depends on:** AS-004
- **Uses contract:** AS-002, AS-003, AS-005
- **Paths:** src/shared/Merchant/, src/server/Services/MerchantService.luau, src/client/ui/merchant/, tests/merchant.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Appears at `GhostMerchantSpawn` for 10 min every hour with a stock per server from Config
  - Buying checks coins and stock, and charges once; sold out shows as sold out for everyone
  - The bait effect follows the spec's open question (To validate)
- **Tests:** appears_for_10_minutes_each_hour, stock_runs_out_for_the_whole_server, buying_needs_coins_and_stock
- **Verify:** `lune run tests merchant`
- **Next step:** write the schedule and stock rules in `tests/merchant.spec.luau`

## AS-020 · Safe trading between players

- **Type:** feature
- **Priority:** P2
- **Estimate:** 120 min
- **Rubric / Spec:** spec §Trading
- **Depends on:** AS-005
- **Uses contract:** AS-002
- **Paths:** src/shared/Trade/, src/server/Services/TradeService.luau, src/client/ui/trade/, tests/trade.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Request, accept, set offers, double confirm; any offer change clears both confirmations
  - The swap moves both sides or neither, and fails if either fish has left its owner's inventory
  - Both players must be on the server; leaving cancels the trade
  - A fish that changes owner in a swap stops being carried by its former owner: `ShowcaseService.stopCarrying(player)` (through `deps.ShowcaseService`)
  - Reviewed by `security-reviewer`
- **Tests:** changing_an_offer_clears_both_confirmations, swap_needs_both_confirmations, swap_is_all_or_nothing, trade_fails_if_a_fish_was_sold, leaving_cancels_the_trade
- **Verify:** `lune run tests trade`
- **Next step:** write the trade state machine in `tests/trade.spec.luau`

## AS-021 · Analytics funnel and error reporting

- **Type:** feature
- **Priority:** P2
- **Estimate:** 45 min
- **Rubric / Spec:** `plan.md` §Observability
- **Depends on:** None
- **Uses contract:** AS-002
- **Paths:** src/shared/Analytics/, src/server/Services/AnalyticsService.luau, tests/analytics.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Funnel steps join → first cast → first catch → first sale → second session, each logged once per player through `AnalyticsService`
  - Server errors from `ScriptContext.Error` are reported without player names
- **Tests:** logs_each_funnel_step_once, error_reports_carry_no_player_names
- **Verify:** `lune run tests analytics`
- **Next step:** write the once-per-player step tracker in `tests/analytics.spec.luau`

## AS-022 · Release docs: runbook and playtest checklist

- **Type:** docs
- **Priority:** P2
- **Estimate:** 30 min
- **Rubric / Spec:** `plan.md` §Rollout and rollback
- **Depends on:** None
- **Paths:** docs/runbook.md, docs/playtest.md
- **Freeze-Allowed:** no
- **Acceptance:**
  - `docs/runbook.md`: publishing to the test place and the live place (human), rollback from the version history, what to check on the Creator Dashboard
  - `docs/playtest.md`: the checklist for 2+ players and a phone, covering every spec criterion
- **Test-First:** no (docs)
- **Verify:** `test -s docs/runbook.md && test -s docs/playtest.md`
- **Next step:** list each spec criterion as a playtest step in `docs/playtest.md`

## AS-023 · The map in code: CentralRig, pedestals, zones and the ocean

- **Type:** feature
- **Priority:** P0
- **Estimate:** 120 min
- **Rubric / Spec:** spec §Map and models · GDD §4 · `plan.md` §Map and models
- **Depends on:** None
- **Uses contract:** AS-002, AS-024, AS-028
- **Paths:** src/shared/MapLayout/, src/server/Services/MapService.luau, tests/maplayout.spec.luau, docs/screens/AS-023/
- **Freeze-Allowed:** no
- **Acceptance:**
  - `MapLayout` holds the map as data: the CentralRig deck, the spawn, SellNPC, UpgradeNPC, GhostMerchantSpawn, GlobalTotem, ServerLeaderboard, `DisplayPedestals/Pedestal_1..12`, and `FishingZones/Arrecife|ZonaCrepuscular|Abismo` (invisible, CanCollide off, CanQuery on, `DepthTier` 1/2/3), every name exactly as in GDD §4
  - `MapService` (Priority -1) builds `Workspace/Map` from it and fills the ocean with Terrain water around the rig; the zones get deeper farther from the rig
  - NPCs are simple low-poly figures with a ProximityPrompt; the leaderboard Part has a SurfaceGui face
  - Every zone edge is within a cast (65 studs) of the deck or the docks
  - Screenshots from Studio play mode (PC 1280×720, phone 390×844) in `docs/screens/AS-023/`
- **Tests:** layout_has_every_gdd_name, has_twelve_pedestals_that_do_not_overlap, zones_have_depth_tiers_one_to_three, every_zone_is_reachable_from_the_deck, spawn_is_on_the_rig
- **Verify:** `lune run tests maplayout`
- **Next step:** write `tests/maplayout.spec.luau` from the GDD §4 tree, then the layout table

## AS-024 · Fallback creature models in code (low-poly)

- **Type:** feature
- **Priority:** P2
- **Estimate:** 120 min
- **Rubric / Spec:** spec §Map and models · GDD §3B, §4
- **Depends on:** None
- **Uses contract:** AS-002
- **Paths:** src/shared/Models/Palette.luau, src/shared/Models/Creatures/, tests/creaturemodels.spec.luau, docs/screens/AS-024/
- **Freeze-Allowed:** no
- **Acceptance:**
  - One builder per species (all 9), each returning a Model made of Parts and simple shapes, with a PrimaryPart and a `HoldPoint` attachment
  - Each one reads as its creature at a glance (a lantern light on the LanternFish, wings on the NeonRay, crystal faces on the CrystalLeviathan…), with colors from `Palette.luau` and Neon or glass where the GDD suggests a glow
  - Unscaled size grows with rarity, so the weight scaling in AS-010 starts from a sensible base
  - A screenshot sheet of all 9 from Studio in `docs/screens/AS-024/`
- **Tests:** every_species_has_a_model, every_model_has_primarypart_and_holdpoint, model_size_grows_with_rarity, parts_stay_under_the_budget
- **Verify:** `lune run tests creaturemodels`
- **Next step:** write the test over the 9 IDs from CreaturesConfig, then the LanternFish builder

## AS-025 · Fallback harpoon models in code (low-poly)

- **Type:** feature
- **Priority:** P2
- **Estimate:** 45 min
- **Rubric / Spec:** spec §Map and models · GDD §3A, §4
- **Depends on:** None
- **Uses contract:** AS-002, AS-024
- **Paths:** src/shared/Models/Harpoons/, tests/harpoonmodels.spec.luau, docs/screens/AS-025/
- **Freeze-Allowed:** no
- **Acceptance:**
  - One Tool per level (1–5) with a `Handle` and a `Tip` attachment; each level clearly looks better than the last (rust → titanium → bioluminescent → quantum → void)
  - Colors from `src/shared/Models/Palette.luau` (ask AS-024 for new entries)
  - A screenshot of the five side by side in `docs/screens/AS-025/`
- **Tests:** every_level_has_a_tool, every_tool_has_handle_and_tip
- **Verify:** `lune run tests harpoonmodels`
- **Next step:** write the test over levels 1–5 from EquipmentConfig

## AS-026 · AI model pipeline: style, manifest and the mesh loader

- **Type:** contract
- **Priority:** P0
- **Estimate:** 90 min
- **Rubric / Spec:** spec §Map and models · `plan.md` §AI-generated models
- **Depends on:** None
- **Uses contract:** AS-002
- **Paths:** docs/art/, src/shared/Models/Generated.luau, src/shared/Models/MeshLoader/, tests/meshloader.spec.luau, docs/screens/AS-026/
- **Freeze-Allowed:** no
- **Acceptance:**
  - `docs/art/STYLE.md`: one art direction for the whole game (deep-sea, bioluminescent accents, the mutation colors from Theme, a readable silhouette at phone size, a triangle budget per kind), proved with one sample generation
  - `docs/art/prompts.md`: the prompt template and one prompt per model ID (9 creatures, 5 harpoons, the rig props)
  - The typed manifest `Generated.luau` (fields in `plan.md`) with the sample as its first `approved` entry
  - The loader reads `Generated.luau` plus every `Generated.<group>.luau` beside it (creatures and props each get their own file, so their tasks never edit the same one)
  - `MeshLoader` loads only `approved` entries with `AssetService:CreateMeshPartAsync`, applies `TextureID` and `baseScale`, adds the GDD attachments, caches per ID, and returns nil (so the caller falls back) when a load fails
  - Screenshots of the sample from Studio in `docs/screens/AS-026/`
- **Tests:** loads_only_approved_entries, rejects_an_entry_without_mesh_or_texture_id, applies_base_scale_and_adds_holdpoint, returns_nil_when_the_mesh_fails_to_load, caches_one_copy_per_id
- **Verify:** `lune run tests meshloader`
- **Next step:** write `docs/art/STYLE.md`, then generate the LanternFish through the Studio MCP and record its IDs

## AS-027 · Generate the 9 creatures with Studio AI

- **Type:** feature
- **Priority:** P1
- **Estimate:** 120 min
- **Rubric / Spec:** spec §Map and models · GDD §3B
- **Depends on:** AS-026
- **Uses contract:** AS-002
- **Paths:** src/shared/Models/Generated.creatures.luau, docs/art/creatures/, docs/screens/AS-027/
- **Freeze-Allowed:** no
- **Acceptance:**
  - All 9 species generated through the Studio MCP loop in `plan.md` (generate, record, check, keep or retry, clean up), each `approved`, with its prompt in `docs/art/creatures/`
  - They look like one family that follows `STYLE.md`, and rarer species look more impressive (the VoidDragon is the showpiece)
  - A lineup screenshot of all 9 at their base scale, plus one close-up each, in `docs/screens/AS-027/`
  - Nothing generated is left in Studio
- **Tests:** every_species_has_an_approved_entry, every_entry_has_mesh_and_texture_ids
- **Verify:** `lune run tests generatedcreatures`
- **Next step:** read `docs/art/STYLE.md` and generate the NeonRay first (the LanternFish came with AS-026)

## AS-028 · Generate harpoons and rig props with Studio AI

- **Type:** feature
- **Priority:** P1
- **Estimate:** 90 min
- **Rubric / Spec:** spec §Map and models · GDD §3A, §4
- **Depends on:** AS-026
- **Uses contract:** AS-002, AS-023
- **Paths:** src/shared/Models/Generated.props.luau, docs/art/props/, docs/screens/AS-028/
- **Freeze-Allowed:** no
- **Acceptance:**
  - The 5 harpoons (rust → titanium → bioluminescent → quantum → void), each clearly better looking than the last
  - The rig props the map places: the Sell and Upgrade NPC stalls, the Global Totem, the merchant's boat, crates, barrels, a crane and lamp posts
  - All generated through the same loop, `approved`, prompts in `docs/art/props/`, screenshots in `docs/screens/AS-028/`; nothing generated is left in Studio
- **Tests:** every_harpoon_level_has_an_approved_entry, every_prop_the_map_uses_has_an_entry
- **Verify:** `lune run tests generatedprops`
- **Next step:** generate Harpoon_1 and compare it with the AS-026 sample against `STYLE.md`

## AS-029 · Fishing follow-up: cancelling after a bite is not free

- **Type:** feature
- **Priority:** P1
- **Estimate:** 45 min
- **Rubric / Spec:** spec §Fishing · security review of AS-007 (PR #6) · decision on AS-007
- **Depends on:** None
- **Uses contract:** AS-002, AS-006, AS-007
- **Paths:** src/shared/Fishing/, src/server/Services/FishingService.luau, tests/fishing.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Cancelling from the `bite` state starts a recast cooldown (a constant in `Fishing`, marked To validate, 5 s by default), so throwing away a bite to re-roll is no longer free; cancelling while only `waiting` has no cooldown; a cast during the cooldown is refused with a reason and is not a strike
  - A player who leaves while `SubmitExtraction` waits on a pass check does not leave a strike behind (check `player.Parent` before `machine:extract`)
  - Not in this task, owner decision: banding the bite difficulty per rarity tier so it stops identifying the species (GDD §3.B gives each species its own difficulty, so a change there is a balance change); record it with `uak decision` first
- **Tests:** cancel_from_a_bite_starts_a_cooldown, cancel_while_waiting_has_no_cooldown, a_cast_during_the_cooldown_is_refused_without_a_strike, the_cooldown_ends
- **Verify:** `lune run tests fishing`
- **Next step:** write the four cooldown tests in `tests/fishing.spec.luau`, then the cooldown in `Fishing.cancel` and `Fishing.cast`

## AS-030 · Player data follow-up: the four LOW findings of the AS-005 security review

- **Type:** feature
- **Priority:** P1
- **Estimate:** 60 min
- **Rubric / Spec:** spec §Non-functional (zero lost profiles) · security review of AS-005 (PR #4)
- **Depends on:** None
- **Uses contract:** AS-002, AS-005
- **Paths:** src/shared/Profile/, src/server/Services/DataService.luau, tests/profile.spec.luau, tests/datastore.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - A load whose `UpdateAsync` was applied by the store but reported an error is not locked out by its own lock on the retry: the transform treats `old.sessionId == token` as its own lock
  - A `lockedAt` that is finite but in the future (a corrupt record or clock skew) counts as stale, within a documented margin
  - A load still in flight when `BindToClose` starts counts as a pending release, so the server does not close before it writes its lock
  - `Profile.migrate` validates every inventory entry with the same rules as `addCatch` (kg, value, ids), not only that it is a table with an `id`
- **Tests:** a_load_that_was_applied_but_errored_is_not_locked_out_by_its_own_lock, a_lock_dated_in_the_future_counts_as_stale, migrate_refuses_inventory_entries_that_are_not_valid_fish
- **Verify:** `lune run tests profile && lune run tests datastore`
- **Next step:** write the three tests (the first needs a store wrapper that applies the write and then throws once), then the fixes in `ProfileStore.load` and `Profile.migrate`; the `BindToClose` counter is glue, covered by the playtest

## AS-031 · Showcase follow-up: what a carried model may contain, found in the engine

- **Type:** feature
- **Priority:** P1
- **Estimate:** 45 min
- **Rubric / Spec:** security review of AS-010 (PR #8) · engine test of 2026-11-28
- **Depends on:** None
- **Uses contract:** AS-003, AS-005, AS-010
- **Paths:** src/shared/Showcase/, src/server/Services/ShowcaseService.luau, tests/showcase.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - The decision of what a carried model may contain moves into pure `Showcase.keep(instance)`, tested in Lune with real `@lune/roblox` Instances; `ShowcaseService` only calls it
  - It refuses the `BasePart` subclasses that carry behavior: `Seat`, `VehicleSeat`, `SpawnLocation` and `TrussPart` (an engine test showed a `Seat` survived the class allow list because a Seat is a BasePart), plus every Script, LocalScript, force, `Humanoid`, `ClickDetector`, `ProximityPrompt` and existing weld; it keeps `Part`, `MeshPart`, `Attachment`, `BillboardGui` and its labels
  - Selling or trading the carried fish stops the carrying: the sell flow (AS-012) and the trade swap (AS-020) call `ShowcaseService.stopCarrying`
- **Tests:** keep_refuses_seats_spawns_and_trusses, keep_refuses_scripts_forces_humanoids_and_prompts, keep_keeps_what_a_creature_needs
- **Verify:** `lune run tests showcase`
- **Next step:** write the three tests with real Instances, then `Showcase.keep` and use it in `sanitize`

## AS-032 · Map evidence: the AS-023 screenshots

- **Type:** docs
- **Priority:** P2
- **Estimate:** 30 min
- **Rubric / Spec:** AS-023 acceptance (screenshots) · `plan.md` §Studio MCP
- **Depends on:** None
- **Paths:** docs/screens/AS-023/
- **Freeze-Allowed:** no
- **Acceptance:**
  - `docs/screens/AS-023/` holds the PC captures taken from Studio play mode on 2026-11-28: the overview, the rig and the dock toward the deep zones (the first three were taken at 620x660, the most the Studio MCP gives; a README says so)
  - A phone capture at 390x844, taken with Studio's device emulator by a human or an agent with that access, closes the AS-023 criterion
  - The README records what the playtest confirmed in the engine: the 12 pedestals, the three zones with `DepthTier` 1, 2 and 3, Terrain water under the zones, and a clean console from `MapService`
- **Test-First:** no (docs and screenshots)
- **Verify:** `test -s docs/screens/AS-023/README.md && test -s docs/screens/AS-023/pc-overview.jpg && test -s docs/screens/AS-023/pc-rig.jpg && test -s docs/screens/AS-023/pc-dock-to-the-deep.jpg`
- **Next step:** copy the three captures and write the README; add the phone capture when it exists

## AS-033 · One place to create the remotes

- **Type:** refactor
- **Priority:** P2
- **Estimate:** 45 min
- **Rubric / Spec:** `plan.md` §Contracts (the server creates the remotes, the client waits for them)
- **Depends on:** None
- **Uses contract:** AS-002, AS-007, AS-010
- **Paths:** src/shared/Net/, src/server/Services/FishingService.luau, src/server/Services/ShowcaseService.luau, tests/net.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - `Net.getEvent(root, newInstance, name)` creates `<root>/Remotes/<name>` once and returns the same RemoteEvent on every call, and refuses a name that is not declared in `Remotes.luau`; both services use it instead of their own copy
  - The pure part is tested in Lune with real Instances; the services keep only their handlers
- **Tests:** creates_the_remote_once, refuses_an_undeclared_name, shares_one_remotes_folder
- **Verify:** `lune run tests net`
- **Next step:** write `tests/net.spec.luau`, then move `getEvent` out of both services

## AS-034 · Fishable water all around the rig

- **Type:** feature
- **Priority:** P0
- **Estimate:** 45 min
- **Rubric / Spec:** spec §Fishing · played in Studio on 2026-11-28 (AS-008)
- **Depends on:** None
- **Uses contract:** AS-007, AS-008, AS-023
- **Paths:** src/shared/MapLayout/, tests/maplayout.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - The Reef zone (`Arrecife`) covers all the water a player can reach by casting from the deck or the dock: in front of the dock, at both sides of the platform and behind it. Today the Reef starts 10 studs beyond the deck edge and is only 300 studs wide, so the sea right next to the platform, which looks fishable, belongs to no zone, and the server refuses the cast without a word
  - Every water point within a cast (65 studs) of any standing point on the deck or the dock lies inside some fishing zone
  - The zones still never overlap or touch each other, the Twilight and Abyss belts are unchanged, and the Reef is still the zone nearest the rig
- **Tests:** every_water_point_within_a_cast_of_the_deck_or_the_dock_is_in_a_zone, the_reef_surrounds_the_platform, zones_still_never_overlap_or_touch
- **Verify:** `lune run tests maplayout`
- **Next step:** add the coverage test (a grid of water points within 65 studs of the deck and the dock), watch it fail, then widen the Reef box in `src/shared/MapLayout/init.luau`

## AS-035 · Tell the player why a cast was refused

- **Type:** feature
- **Priority:** P1
- **Estimate:** 60 min
- **Rubric / Spec:** spec §Fishing · played in Studio on 2026-11-28 (AS-008) · plan §Contracts
- **Depends on:** AS-029, AS-008
- **Uses contract:** AS-002, AS-007, AS-008
- **Paths:** src/shared/Remotes.luau, src/shared/Fishing/, src/server/Services/FishingService.luau, src/client/Controllers/FishingController.luau, tests/config.spec.luau, tests/fishing.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - `Remotes.luau` declares a new server-to-client remote, `CastRefused`, with payload `{ reason: string }` (a contract change: tell the tasks that import the file before pushing)
  - The server fires it for each refusal that is not a flag (`busy`, `zone_locked`, `no_zone`, `inventory_full`); a flagged one (`too_far`, `invalid_point`) is still only counted, never explained to a possible exploiter
  - The client shows the matching Spanish message at once and returns to idle instead of waiting 14 s; the 14 s timeout stays as a fallback
  - The set of reasons is closed and tested: an unknown reason shows a generic message
  - Reviewed by `security-reviewer` (it adds a remote)
- **Tests:** cast_refused_is_declared_server_to_client, every_non_flag_refusal_has_a_reason_the_client_can_show, flagged_refusals_are_not_explained
- **Verify:** `lune run tests config && lune run tests fishing`
- **Next step:** write the three tests, then the remote, the server fire and the client messages

## AS-036 · The HUD shows the real coins and harpoon

- **Type:** feature
- **Priority:** P1
- **Estimate:** 45 min
- **Rubric / Spec:** AS-004 open item · AS-008 open item (the visor bonus needs the harpoon level)
- **Depends on:** AS-033
- **Uses contract:** AS-002, AS-004, AS-005, AS-033
- **Paths:** src/shared/Profile/, src/server/Services/DataService.luau, tests/profile.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Pure `Profile.uiFields(profile)` returns exactly the fields the UI shows (`coins`, `harpoonLevel`), no more: nothing else of the profile is ever sent to the client
  - `DataService` fires `ProfileUpdated` with them to the player once their profile loads, and exposes `DataService.push(player)` for the services that change coins or the harpoon (AS-012) to call afterwards
  - With it the HUD stops showing `$ 0` and `Arpón Nv 1`, and the fishing client gets the harpoon level, so the visor bonus works
  - Reviewed by `security-reviewer` (data leaves the server)
- **Tests:** ui_fields_are_only_coins_and_harpoon_level, ui_fields_never_expose_the_inventory_or_the_purchases, ui_fields_survive_a_profile_with_bad_values
- **Verify:** `lune run tests profile`
- **Next step:** write the three tests, then `Profile.uiFields` and the push in `DataService`

## AS-037 · Fishing client: the loose ends from the review of AS-008

- **Type:** feature
- **Priority:** P2
- **Estimate:** 45 min
- **Rubric / Spec:** review of AS-008 (PR #13)
- **Depends on:** AS-008
- **Uses contract:** AS-007, AS-008
- **Paths:** src/client/Controllers/FishingController.luau, src/shared/Minigame/, tests/minigame.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - After sending `SubmitExtraction`, if no `CatchRevealed` arrives before the timeout the client sends `CancelFishing`, so the server session does not linger until the next cast
  - The cast cooldown is at least the server's window divided by its budget (10 s / 4 casts = 2.5 s), so an honest player who casts and cancels repeatedly can never trip the rate limit; the number is derived from `Fishing.RATE_LIMITS`, not typed
  - The Space bar holds the bar even though Roblox's jump binding may mark it as processed (bind it at a higher priority during the tension); touch is tested on a real phone or the device emulator
- **Tests:** the_cast_cooldown_respects_the_servers_rate_limit
- **Verify:** `lune run tests minigame`
- **Next step:** write the cooldown test against `Fishing.RATE_LIMITS`, then fix the three items in the controller

## AS-038 · A save that reports its result, so a purchase can be confirmed

- **Type:** feature
- **Priority:** P1
- **Estimate:** 60 min
- **Rubric / Spec:** security review of AS-018 (PR #29) · spec §Economy and monetization · `plan.md` §Data, §Threat model
- **Depends on:** None
- **Uses contract:** AS-005, AS-018, AS-030
- **Paths:** src/shared/Profile/, src/server/Services/DataService.luau, tests/datastore.spec.luau, tests/profile.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - `DataService.save(player)` writes the player's live profile now and returns `true` only when the write happened with the session lock held; it returns `false` when there is no loaded profile, the player left, the server is closing, the lock was lost or the DataStore failed. It never throws
  - It goes through the same `ProfileStore` save as the auto-save (UpdateAsync, retries, the lock check); it adds no second way to write a profile and changes nothing in load, auto-save, leave or `BindToClose`
  - Two saves of one player at once do not interleave: the second waits for the first or is refused, and the DataStore request budget is respected (To validate: a minimum interval between forced saves per player)
  - `MonetizationService` already calls `deps.DataService.save(player)` when it exists and needs exactly `true`: with this task a product receipt can be granted. Until a human fills a product ID in `MonetizationConfig` nothing is on sale
  - Reviewed by `security-reviewer`
- **Tests:** save_reports_true_only_after_a_write_with_the_lock_held, save_reports_false_when_the_lock_was_lost, save_reports_false_when_the_store_fails, two_saves_at_once_do_not_interleave
- **Verify:** `lune run tests profile && lune run tests datastore`
- **Next step:** write the four tests against the Fake store in `tests/datastore.spec.luau`, then expose the result of `ProfileStore.save` through `DataService.save`

## AS-039 · One client listener for the profile, so the visor bonus works from the first cast

- **Type:** feature
- **Priority:** P1
- **Estimate:** 45 min
- **Rubric / Spec:** security review of AS-036 (PR #26) · AS-036 acceptance (the fishing client gets the harpoon level)
- **Depends on:** AS-036
- **Uses contract:** AS-004, AS-008, AS-036
- **Paths:** src/shared/ClientState/, src/client/Controllers/HudController.luau, src/client/Controllers/FishingController.luau, src/client/ui/hud/, tests/clientstate.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - Today the HUD and the fishing controller each connect to `ProfileUpdated`. The event fired when the profile loads is queued and delivered to the first connection only, so a returning player with harpoon level 2 or more may see the right HUD and get no visor bonus until the next tip, sale or upgrade
  - Exactly one script connects to `ProfileUpdated`. It keeps the last payload in a pure store, `ClientState`, that replays the current value to whoever subscribes later; the HUD and the fishing controller read coins and the harpoon level from it
  - The payload is still treated as untrusted: a missing field or a wrong type keeps the previous value
  - The two stale comments are fixed (`ui/hud/init.luau:168`, `FishingController.luau:351`)
  - Checked in Studio: join with a stored profile at harpoon level 2 or more and cast at once; the tension bar has the bonus width
- **Tests:** a_late_subscriber_gets_the_current_value, every_subscriber_hears_an_update, a_bad_payload_keeps_the_previous_value
- **Verify:** `lune run tests clientstate`
- **Next step:** write the store in `tests/clientstate.spec.luau`, then move both listeners to it

## AS-040 · Every service creates its remotes through Net

- **Type:** refactor
- **Priority:** P2
- **Estimate:** 45 min
- **Rubric / Spec:** review of AS-033 (PR #23) · `plan.md` §Contracts
- **Depends on:** AS-033
- **Uses contract:** AS-002, AS-033
- **Paths:** src/server/Services/EconomyService.luau, src/server/Services/EventService.luau, src/server/Services/LeaderboardService.luau, src/server/Services/PedestalService.luau, src/server/Services/StreakService.luau, src/server/Services/TotemService.luau, tests/net.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - The six services that still carry their own `getEvent` copy use `Net.getEvent(ReplicatedStorage, Instance.new, name)` instead; no local copy is left in `src/server/Services`
  - Nothing else in those files changes: same remote names, same order, same handlers, rate limits and validation
  - A test reads the service sources and fails when a file under `src/server/Services` creates a RemoteEvent or a RemoteFunction without `Net`
- **Tests:** no_service_creates_a_remote_by_itself
- **Verify:** `lune run tests net`
- **Next step:** write the source-reading test, watch it name the six files, then swap the helper in each

## AS-041 · Fishing tells the other services about a cast and a catch

- **Type:** feature
- **Priority:** P1
- **Estimate:** 45 min
- **Rubric / Spec:** reviews of AS-011 (PR #22), AS-013 (PR #20) and AS-021 (PR #28) · `.uak/PROJECT.md` (first catch within 60 s, measured by the funnel)
- **Depends on:** None
- **Uses contract:** AS-007, AS-011, AS-013, AS-021
- **Paths:** src/shared/Fishing/, src/server/Services/FishingService.luau, tests/fishing.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - After an accepted cast the service calls `AnalyticsService.step(player, "first_cast")`, so the funnel counts a player who casts and never catches
  - After a catch is stored it calls `AnalyticsService.step(player, "first_catch")`, `LeaderboardService.report(player, fish)` and `PedestalService.refresh(player)`, so the board, the trophy and the funnel change at once and not on their next timer tick
  - Each call goes through `deps`, is skipped when the service or the function is missing, and runs protected: a listener that errors never loses the catch, never reaches the player as a refusal and never stops the other listeners. The order and the protection are a pure, tested function in `Fishing`
  - No fishing rule changes: same checks, rate limits, cooldowns and strikes
- **Tests:** after_a_catch_every_listener_is_told_once, a_listener_that_errors_does_not_stop_the_others, a_missing_listener_is_skipped
- **Verify:** `lune run tests fishing`
- **Next step:** write the three tests for the pure notifier, then call it in `onRequestCast` and `onSubmitExtraction`

## AS-042 · Paid effects are granted once, and loops survive an error

- **Type:** feature
- **Priority:** P1
- **Estimate:** 60 min
- **Rubric / Spec:** security review of AS-018 (PR #29) · reviews of AS-013, AS-011, AS-014 and AS-021
- **Depends on:** AS-040
- **Uses contract:** AS-014, AS-015, AS-018
- **Paths:** src/shared/Events/, src/shared/Totem/, src/shared/Purchases/, src/server/Services/EventService.luau, src/server/Services/TotemService.luau, src/server/Services/MonetizationService.luau, src/server/Services/LeaderboardService.luau, src/server/Services/PedestalService.luau, tests/events.spec.luau, tests/totem.spec.luau, tests/purchases.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - `TotemService.activateByProduct` and `EventService.summonCrimsonTide` cannot throw after their effect was applied: the announcement and the publish that follow run protected. Today a throw there makes `ProcessReceipt` answer `NotProcessedYet`, and the retry grants the effect a second time
  - `MonetizationService.Start` warns once, naming the product, when a product ID above 0 is configured and `DataService.save` does not exist, so the problem shows before a player pays and not at the first receipt
  - The timer loops of `EventService`, `LeaderboardService` and `PedestalService` run each tick, and in `PedestalService` each pedestal, protected: one error is warned and the loop goes on
  - Reviewed by `security-reviewer`
- **Tests:** an_announcement_that_fails_does_not_undo_or_repeat_the_activation, a_publish_that_fails_does_not_repeat_the_summon, a_product_on_sale_without_a_confirmed_save_is_reported
- **Verify:** `lune run tests events && lune run tests totem && lune run tests purchases`
- **Next step:** write the three tests, moving the "apply, then tell" order into the pure modules where it is not there yet

## AS-043 · Analytics: cheap under an error storm, and nothing missed on leave

- **Type:** feature
- **Priority:** P2
- **Estimate:** 45 min
- **Rubric / Spec:** review of AS-021 (PR #28)
- **Depends on:** None
- **Uses contract:** AS-021
- **Paths:** src/shared/Analytics/, src/server/Services/AnalyticsService.luau, tests/analytics.spec.luau
- **Freeze-Allowed:** no
- **Acceptance:**
  - The reporter decides whether an error can be reported before it pays for scrubbing: when the window is full, or the same raw message was just seen, it only counts. Measured in Lune, 30 players erroring every frame cost less per error than today (0.28 ms for one repeated message on the review machine)
  - A player's profile is observed one last time when they leave, so a first catch or a first sale in the last two seconds of a session is logged
  - The 2 s observe tick runs protected; a clock that returns NaN cannot make the key table grow past its cap
  - Scrubbing rules and what a report contains do not change
- **Tests:** a_full_window_skips_the_scrub, a_step_reached_just_before_leaving_is_logged, a_nan_clock_cannot_grow_the_keys
- **Verify:** `lune run tests analytics`
- **Next step:** write the three tests, then move the window and dedupe checks ahead of `scrub`
