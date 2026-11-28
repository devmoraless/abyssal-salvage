# Spec 001 · Abyssal Salvage v1
- Status: draft · Owner: <human> · PROJECT principles: 1, 2, 4, 5
- Source: `docs/GDD.md` (the game design document, in Spanish). This spec turns it into verifiable criteria; where
  the two disagree, the GDD wins until a human updates this file.

## Problem
Players want a fishing game on a shared map where one lucky catch can be shown off to the whole server. The game has to
be fun in the first minute, and it has to survive going viral: no lost player data, no exploits that hand out money or
catches, and a full server that stays smooth on a cheap phone.

## Stories
- As a new player, I want to cast, hook and reel in my first fish within 60 seconds of joining, so the game hooks me.
- As a player, I want a rare or mutated catch to feel like an event (hit-stop, light beam, card, announcement), so I keep
  fishing for the next one.
- As a player, I want to sell catches and upgrade my harpoon to reach deeper zones, so I progress.
- As a player, I want to carry my best catch, scaled to its weight, and put it on a pedestal, so others see it.
- As a server, we want shared events (Crimson Tide, the Global Sonar Totem) that help everyone at once.
- As a player, I want my coins, catches and records to be there next time, on any server.

## Acceptance criteria (EARS)

### Fishing
- When a player casts at a water point within 65 studs of their HumanoidRootPart, inside a zone whose `DepthTier` their
  harpoon unlocks, the server shall start one fishing session for that player.
- If a cast is farther than 65 studs, in a locked zone, or sent while a session is already active, the server shall
  reject it and change nothing.
- When the random bite delay ends, the server shall roll the catch in memory and send the client only the minigame
  difficulty, plus the species ID when the player owns the Anomaly Radar pass.
- When the client submits an extraction 2.0 s or more after the bite, the server shall store the precomputed catch in
  the player's profile, update their personal record and bestiary, and reveal the catch to the client.
- If an extraction arrives less than 2.0 s after the bite, with no active bite, or twice for one bite, the server shall
  reject it and flag the player.
- When the catch is Epic, Mythic, Singularity or Colossal, the server shall announce it to everyone on the server.

### RNG (server only)
- The server shall pick species from the zone's table weighted by rarity, the weight uniformly within the species
  range, and the mutation from the weights 64/22/10/4 (Normal/Bioluminescent/Corrupt/Colossal).
- While Crimson Tide is active, the server shall multiply the chance of every non-Normal mutation by 2.5 and allow the
  event-only species.
- Harpoon luck and the Global Totem bonus shall raise the odds of rarer species and mutations, never the weight range.

### Minigame
- While the player holds MouseButton1, touch or Space, the bar shall rise; otherwise it shall fall.
- While the bar overlaps the target, progress shall rise toward 100 %; otherwise it shall fall, never below 0 %.
- The bar size shall grow with the harpoon's visor bonus, and the target shall move faster with the species difficulty.

### Feedback
- Before a bite, the camera shall shake slightly and the sonar beep shall speed up.
- When a rare or mutated catch lands, the client shall play a 0.12 s hit-stop, a vertical beam in the mutation's color, a
  camera shake and a card showing weight and multiplier, with "¡NUEVO RÉCORD PERSONAL!" when it beats the player's best.

### Status
- When a player carries a catch, the server shall attach a copy scaled on a logarithmic curve of its weight (times the
  mutation's scale), welded, massless and non-colliding.
- When a player claims a free pedestal, the server shall show their best trophy there with a BillboardGui (name,
  mutation, weight, owner) and pay them a small tip on a fixed interval while it stays there.
- The leaderboard screen shall show the server's 5 heaviest catches, and each player shall get a title over their avatar.

### Events and retention
- Crimson Tide shall start every 30 minutes and last 10 minutes, or start when the Summon product is bought; while
  active, the fog and color correction turn red.
- When the Global Totem is activated (coins or product), every player on the server shall get +25 % luck and +15 % bite
  speed for 15 minutes, and the server shall announce who paid for it.
- The Ghost Merchant shall appear for 10 minutes every hour with a limited stock per server.
- When a player joins on a new UTC day, the daily streak shall advance (or reset after a missed day) and offer that
  day's reward, 7 days in a cycle.

### Economy and monetization
- When a player sells a catch, the server shall compute the price from the species, weight and mutation and pay it once.
- When a player buys a harpoon upgrade, the server shall check the price and level order and charge exactly once.
- `ProcessReceipt` shall grant each `PurchaseId` once and return `NotProcessedYet` if saving fails.

### Trading (P2)
- When either player changes an offer, the server shall clear both confirmations; the swap shall happen only after both
  confirm the same offer, and it shall move both sides or neither.

### Map and models (built in code)
- When the server starts, it shall build `Workspace/Map` from a layout module: CentralRig with SellNPC, UpgradeNPC,
  GhostMerchantSpawn, GlobalTotem and ServerLeaderboard; 12 pedestals; the three FishingZones with `DepthTier`; and an
  ocean of Terrain water around the rig.
- Every species, every harpoon level and the rig's props shall have a textured model generated with Roblox Studio's
  AI (`generate_mesh`), stored as asset IDs in the repo and rebuilt by the game at runtime, with the PrimaryPart,
  `HoldPoint` (creatures) or `Handle` and `Tip` (harpoons) the GDD contract names.
- If a generated mesh cannot load, the game shall fall back to a low-poly model built in code, then to a placeholder.
- Where `ReplicatedStorage/Assets` already has a model, that model shall win over the generated one.

### Placeholders
- If a model in `ReplicatedStorage/Assets` or a part of `Workspace/Map` is missing, the game shall build a clean
  placeholder (a Part or Model with a BillboardGui) so the game stays playable.

## Non-functional
- A full server (target 30 players) keeps server heartbeat at 55 FPS or more.
- First catch within 60 s of joining for a new player.
- Zero lost profiles: UpdateAsync, a session lock, auto-save every 60 s, and saves on PlayerRemoving and BindToClose.
- DataStore calls stay within Roblox's per-server budget at 30 players.
- Every remote is rate-limited per player.
- UI works on phone, tablet and PC: touch targets of 44 px or more, nothing under the thumbstick or the jump button.
- Player-visible text is in Spanish (the GDD's language). Code, comments and docs are in English.

## Out of scope for v1
- The VIP boat's driving: the pass is defined, but the boat itself waits for its model and a later spec.
- Cross-server leaderboards: the podium is per server.
- Hand-sculpted models: v1 uses AI-generated meshes. Hand-made models can replace them later through
  `ReplicatedStorage/Assets` with no code change.

## Open questions
- [ ] Which species are event-only during Crimson Tide (none are in the GDD table)? · answered by <human>
- [ ] What baits do (the merchant's mythic baits and the Abyssal Bait Pack): luck, bite speed, or a zone? · <human>
- [ ] Sell price formula: proposed `base × (weight ÷ species mean weight) × mutation multiplier`. Confirm. · <human>
- [ ] Title thresholds (Novato del Muelle → Señor del Vacío): by heaviest catch, total catches, or coins? · <human>
- [ ] Daily streak rewards for days 1–7, the Totem's coin price, pedestal tip amount and interval. · <human>
- [ ] Game Pass and Developer Product IDs and prices: a human creates them on the Creator Dashboard. · <human>
- [ ] Audio asset IDs for cast, alert, reel and rare catch. · <human>
