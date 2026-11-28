# Plan 001 · Abyssal Salvage v1

## Design

### From the GDD's tree to this repo
Rojo syncs `src/` into Studio (`default.project.json`). The GDD's architecture stays, with four changes that let
several agents work at once without editing the same file:

| GDD (§5) | This repo | Why |
|---|---|---|
| `ReplicatedStorage/Shared/Config/*.luau` | `src/shared/Config/*.luau` | same; one owner (the contract task) |
| `Shared/Net/Remotes.luau` | `src/shared/Remotes.luau` | the stack's single contract file |
| `Shared/Types.luau` | `src/shared/Types.luau` | same |
| one service = one file with all its logic | pure rules in `src/shared/<Feature>/` + a thin `src/server/Services/<Name>Service.luau` | Lune tests the rules in CI without Studio; the service only wires remotes, timers and Instances |
| `EventService` (Tide + Totem), `ShowcaseService` (carry + pedestals), podium inside `EconomyService` | `EventService`, `TotemService`, `ShowcaseService`, `PedestalService`, `LeaderboardService`, `MerchantService`, `StreakService` | one task per file: disjoint claims |
| `UIController.luau` builds every screen | `src/client/UIController.luau` (a small router, setup) + one folder per screen under `src/client/ui/<screen>/` | screens are built in parallel |
| colors in the mutation table | `src/shared/Theme.luau` (`Theme.mutation.<Id>`) | design-lint allows colors only there |
| `Init.server.luau` / `Init.client.luau` | `src/server/init.server.luau` / `src/client/init.client.luau`: they load every module in `Services/` or `Controllers/` | nobody edits the entry points to add a service |

Service contract (in `Types.luau`): a service module returns `{ Priority: number?, Init: (deps) -> ()?, Start: () -> ()? }`.
The loader calls every `Init` in `Priority` order (lower first; DataService is 0), then every `Start`. Services find
each other through `deps` (a table keyed by service name), never with a direct `require` of another service, so a Fake
can stand in for any of them in a test.

### Placeholders
`src/shared/Assets/` is the only code that reads `ReplicatedStorage.Assets` and `Workspace.Map`. A missing creature
or harpoon model returns a clean placeholder (a Part sized by type, with a BillboardGui naming it). A missing map piece
(CentralRig, pedestals, zones) is built as a simple dev map, so the game is playable from the first minute.

### Map and models: in code, checked in Studio
The human only supervises, so the map and the models are code, not hand-built Studio files:
- `src/shared/MapLayout/` holds the map as data (sizes, positions, names from GDD §4); `MapService` (Priority -1, before
  every other service) builds `Workspace/Map` and the Terrain ocean from it when the server starts.
- `src/shared/Models/` builds every creature and harpoon from Parts and simple shapes (low-poly). Its art colors sit in
  `src/shared/Models/Palette.luau`, each line marked `-- design-lint: ok (art palette, not UI)`.
- Lookup order for a model: `ReplicatedStorage/Assets` (a better model someone adds later) → the coded model → the
  placeholder from `src/shared/Assets/`.

Everything stays text in Git, so it is reviewed, merged and rolled back like any code, and Lune tests the layout.

### Studio MCP: seeing and testing
Roblox Studio's built-in MCP server (`StudioMCP.exe`, enabled in Studio under Assistant → Manage MCP Servers) is
configured in `.mcp.json` as `roblox-studio`. Agents use it to run the game, read the console, run Luau and take
screenshots. Rules:
- Studio is a view, never the source: an agent never changes `Workspace`, scripts or Instances inside Studio, by hand
  or with `execute_luau`. Every change is a `.luau` file synced by Rojo. Luau run in Studio only reads or tests.
- One Studio serves one agent at a time (Studio connects to one `rojo serve` port). Before using it, an agent sends
  `uak msg --kind request "studio: AS-NNN"` and says when it is done.
- Every visual task closes with screenshots taken through the MCP in play mode, at PC 1280×720 and phone 390×844, saved
  under `docs/screens/AS-NNN/` and attached to the PR.
- Nobody publishes from Studio. Saving the place is fine; publishing stays a human step.

## Data and migrations
Profile v1, owned by `src/shared/Profile/` and `DataService`:

```text
version: 1
coins: number
harpoonLevel: 1..5
inventory: { FishInstance }        -- cap from Config unless InfiniteStorage
carried: string?                   -- FishInstance id
records: { [speciesId]: number }   -- heaviest kg per species
bestiary: { [speciesId]: { count, mutations: { [mutationId]: true } } }
streak: { day: 0..7, lastUtcDay: number }
purchases: { [purchaseId]: true }  -- ProcessReceipt idempotency
stats: { totalCatches, heaviestKg }
```
`FishInstance = { id, speciesId, kg, mutationId, value, caughtAt }`. Every later change bumps `version` and ships a
migration with a Lune test that loads every older version.

Store: `DataStoreService:GetDataStore("PlayerData_v1")`, `UpdateAsync` only. Session lock: `lockedBy = game.JobId` and a
timestamp; a lock older than 10 minutes can be stolen. Retries with backoff, auto-save every 60 s, and saves on
`PlayerRemoving` and `BindToClose`.

## Contracts
Every remote is declared in `src/shared/Remotes.luau`. The server creates them; the client waits for them.

| Remote | Direction | Payload |
|---|---|---|
| RequestCast | C→S | `point: Vector3` |
| BiteTriggered | S→C | `{ difficulty: number, speciesId: string? }` |
| SubmitExtraction | C→S | none (the server already knows the catch) |
| CancelFishing | C→S | none |
| CatchRevealed | S→C | `{ fish: FishInstance, isRecord: boolean }` |
| GlobalAnnouncement | S→C all | `{ text: string, mutationId: string? }` |
| SellCatch / SellAll | C→S | `fishId: string` / none |
| UpgradeHarpoon | C→S | none |
| CarryCatch | C→S | `fishId: string?` (nil = stop carrying) |
| ClaimPedestal / ReleasePedestal | C→S | `pedestalIndex: number` |
| ActivateTotem | C→S | none |
| EventStateChanged | S→C all | `{ crimsonTide: { endsAt }?, totem: { endsAt, by }?, merchant: { endsAt, stock }? }` |
| LeaderboardUpdated | S→C all | `{ top: { { name, speciesId, kg, mutationId } } }` |
| ProfileUpdated | S→C | the profile fields the UI shows |
| ClaimDailyStreak | C→S | none |
| BuyMerchantItem | C→S | `itemId: string` |
| TradeRequest / TradeRespond / TradeSetOffer / TradeConfirm / TradeCancel | C→S | see the trade task |
| TradeStateChanged | S→C | the trade's state |
| GetProfile / GetBestiary | RemoteFunction | none → snapshot |

## Threat model (STRIDE)
| Threat | Vector | Mitigation | Test |
|---|---|---|---|
| Spoofing | A client fires remotes as if it were another player | The server only trusts the `player` argument the engine supplies | per-service validation specs |
| Tampering | A client sends its own catch, weight or price | The catch is rolled and stored on the server; the client sends no values; prices come from Config | `rejects_extraction_without_a_bite`, economy specs |
| Tampering | Instant reels or casts far away | 2.0 s minimum after the bite, 65-stud limit, zone tier check | fishing specs |
| Repudiation | "I paid and got nothing" | `purchases[PurchaseId]` recorded before granting; ProcessReceipt is idempotent | `grants_a_receipt_once` |
| Information disclosure | Reading the catch before reeling | The catch stays on the server until the extraction is accepted (the radar pass sends only the species) | `bite_sends_only_difficulty` |
| Denial of service | Remote spam | Per-player rate limit on every remote (`src/shared/RateLimit/`) | ratelimit specs |
| Elevation of privilege | Trade duplication, double sell | A sell removes the fish first; a trade swap is all-or-nothing with confirmations cleared on any change | trade and economy specs |

The `security-reviewer` subagent reviews every PR that touches remotes, currency, inventory, trading or purchases.

## Observability
- `AnalyticsService` funnel: join → first cast → first catch → first sale → second session.
- Server errors from `ScriptContext.Error` with no player names.
- Weekly look at the Creator Dashboard: retention, server FPS, crash rate.

## Rollout and rollback
Every merge goes to a private test place, published by a human with `scripts/publish-place.sh`. A release is a tag,
a CHANGELOG entry and the playtest checklist (`docs/playtest.md`) with 2+ players and a phone, then the live place,
by a human. Rollback: republish the previous place version from the version history. Balance numbers live in
`src/shared/Config/`, so they change without touching code.

## Cost
No paid infrastructure: Roblox hosts servers and DataStores. The limit to watch is the DataStore request budget.

## Tasks
AS-001 … AS-025 in `.uak/TASKS.md`. Each starts with a failing Lune test, except the design lock and docs.
