# Playtest checklist · Abyssal Salvage v1

Run this on the test place before every release, with 2 or more players and a phone
(`docs/specs/001-abyssal-salvage-v1/plan.md` §Rollout and rollback). The release steps are in
[`runbook.md`](runbook.md).

Written from the code on `main` at commit `19bdc52`. Every number and every quoted string was read from
`src/` at that commit; update this file when they change. The tasks behind this build were verified by Lune
tests and by reading the code. A few agents looked at single screens in Studio during their own tasks (the
coordination log mentions the shop, the streak screen and the sample model), but the repo holds no record of
a full run of the game: until this checklist has been run once, treat every engine behavior below as
unverified.

## How to read an item

- Each item is an action → what you should see. Tick the box only when you see it.
- `[FISH-1]` is a spec criterion. The spec does not number its criteria, so the ids here are the spec section
  plus the bullet's position in it (the table at the end lists all 37).
- **RISK** marks a check that a code review flagged as "needs a human playtest". These are the ones most
  likely to fail.
- **GAP** marks something the code does not do at `19bdc52`. The item is expected to fail today; it stays in the
  list so the release decision is made knowing it.
- "TO VALIDATE" means the code itself marks the number as a first guess to balance in a playtest. Write down
  what felt wrong.
- In-game text is quoted exactly as the code has it. Text that is in English where the spec asks for Spanish is
  listed under [Differences found](#differences-between-the-spec-and-the-code).

## Setup

1. Tools: the versions pinned in [`rokit.toml`](../rokit.toml) (rojo 7.7.1, lune 0.11.1, selene 0.32.0,
   StyLua 2.6.0), and the Rojo plugin in Studio (`rojo plugin install`, once).
2. From the repo root run `rojo serve`, then in Studio: Rojo plugin → Connect. Use an empty place: the map,
   the ocean and every screen are built by code when the server starts. To test exactly what gets published,
   open the published test place instead (see the runbook).
3. Two players: Studio's Test tab, start a local server with 2 players (unverified: the exact menu wording
   depends on the Studio version). Three windows open: the server and two clients.
4. Phone: Studio's device emulator set to 390×844, then a real phone on the published test place. PC: a client
   window at 1280×720.
5. Keep the **server** Output window visible. Lines that matter start with `[DataService]`, `[FishingService]`,
   `[MonetizationService]`, `[PedestalService]` and `[ServerError]`.

### A fresh profile and a returning profile

Read from `src/server/Services/DataService.luau`:

- In Studio the game never touches live data. It uses the DataStore `PlayerData_v1_Studio` (live servers use
  `PlayerData_v1`), one key per player: `Player_<UserId>`.
- **Fresh profile every time:** leave "Enable Studio Access to API Services" off (Game Settings; unverified: the
  exact place of the switch). The server prints
  `[DataService] Studio has no DataStore access: profiles live in memory and are NOT saved` and every session
  starts at `$ 0`, harpoon level 1.
- **Returning profile:** turn that setting on. Profiles are then saved between Studio sessions, so the second
  session of the same test player is a returning player.
- **Fresh again with the setting on:** there is no reset command in the game. Delete the player's key in
  `PlayerData_v1_Studio` with whatever DataStore tool you use (unverified: no tool is part of this repo), or turn
  the setting off.
- **A trap:** if a Studio session ends without its final save (a crash), that profile stays locked for up to
  10 minutes. Joining then waits about 15 s and kicks with
  `We could not load your data, so we kept you out to protect it. Please rejoin in a minute.` That is the
  session lock working. Wait 10 minutes or switch to in-memory profiles.

### Where things are on the map

Read from `src/shared/MapLayout/init.luau`. You spawn in the middle of a square deck, 100 studs wide.

| What | Where | Tag you see |
|---|---|---|
| Sell NPC | on the deck, to one side of the spawn | `SellNPC` |
| Upgrade NPC | on the deck, mirrored on the other side | `UpgradeNPC` |
| Sonar Totem | a tall block on the opposite side of the spawn from the NPCs | `Sonar Totem` |
| Leaderboard | a board at the deck edge, behind the totem | none |
| Pedestals | 12 blocks in a ring around the deck's centre | none |
| Pier | 200 studs long, leaving the deck on the NPC side | none |

Fishing zones, by the HUD chip `Zona: …` while you walk the pier: `Arrecife` (tier 1) is the water all around
the deck and along the first 110 studs of the pier; `Zona Crepuscular` (tier 2) is the last 86 studs of the
pier; `Abismo` (tier 3) starts 18 studs past the pier's end, within casting reach (65 studs) from it. Between
`Arrecife` and `Zona Crepuscular` there is a 4-stud strip of water in no zone; the chip reads `Muelle` there.

## 1. Joining and the HUD

- [ ] 1.1 `[MAP-1]` Start the server with 2 players → both stand on the deck; the two NPCs, the totem, the
  board, 12 pedestals, the pier and water all around are there. In the server's Explorer,
  `Workspace.Map.CentralRig` holds `SellNPC`, `UpgradeNPC`, `GhostMerchantSpawn`, `GlobalTotem` and
  `ServerLeaderboard`; `Map.DisplayPedestals` holds `Pedestal_1` to `Pedestal_12`; `Map.FishingZones` holds
  `Arrecife`, `ZonaCrepuscular` and `Abismo` with the attribute `DepthTier` 1, 2 and 3.
- [ ] 1.2 Fresh profile → top left of the screen: a coins chip `$ 0`, a harpoon chip `Arpón Nv 1`, and under them
  a zone chip `Zona: Plataforma central`.
- [ ] 1.3 Walk onto the pier → the chip changes to `Zona: Arrecife` in under a second; at the far end it reads
  `Zona: Zona Crepuscular`.
- [ ] 1.4 **RISK** Returning profile with coins and harpoon level 2 or more → within about two seconds of joining
  the chips show the real coins and `Arpón Nv <level>`, not `$ 0` and `Arpón Nv 1`.
- [ ] 1.5 **RISK** Returning profile at harpoon level 2 or more: cast at once after joining and, during the
  tension bar, select `PlayerGui.Minigame.Track.Visor` in that client's Explorer → `Size.Y.Scale` reads the
  value for your level: 0.2 at level 1, 0.208 at 2, 0.216 at 3, 0.224 at 4, 0.232 at 5. If it reads 0.2 at
  level 2 or more, the load-time `ProfileUpdated` reached only the HUD (two client scripts listen to it). Sell
  one fish and cast again: it should then read the right value. Do not judge this by eye: at level 2 the band
  is 33 px tall against 32 px.

## 2. Daily streak

- [ ] 2.1 `[EVT-4]` Fresh profile → on joining, a panel `Racha diaria` opens by itself: `Día 1 de 7`, `$50`, a
  strip of 7 day boxes, and the buttons `Reclamar` and `Cerrar`.
- [ ] 2.2 `[EVT-4]` Press `Reclamar` → a toast `Racha diaria, día 1: +$50.`; the coins chip goes up by exactly 50;
  the panel now reads `Vuelve mañana` and `Mañana: $75`, with only `Cerrar`.
- [ ] 2.3 Rejoin on the same UTC day with the saved profile → the panel does not open. (There is no button to
  open it again once closed.)
- [ ] 2.4 `[EVT-4]` Join again after 00:00 UTC with the saved profile → the panel opens with `Día 2 de 7` and
  `$75`. After a missed day it opens with `Día 1 de 7`. This needs two calendar days; the day rules are also
  covered by `lune run tests streak`.
- [ ] 2.5 **RISK** With the panel still open, click water beside it → the cast starts. A new player's first
  screen has this panel on it; it must not stop the first catch (`[NFR-2]`).

Rewards for days 1 to 7: $50, $75, $100, $150, $200, $300, $500 (TO VALIDATE).

## 3. Casting

The client waits 2.75 s between casts (derived from the server's rate limit of 4 casts per 10 s), and 5.5 s
after giving up a bite. The bite comes 3 to 9 s after the cast (TO VALIDATE).

- [ ] 3.1 `[FISH-1]` From the deck edge, click (or tap) water within reach → a thin glowing line runs from your
  character to a small glowing ball on the water, and a panel `Extracción` opens top left with
  `Esperando la picada…` and a `Soltar` button.
- [ ] 3.2 `[FISH-3]` `[FEED-1]` Wait → within 3 to 9 s the camera shakes lightly for a quarter of a second and the
  panel changes to the tension bar: the hint
  `Mantén pulsado (clic, toque o Espacio) para subir la barra y cubrir la anomalía.`, a progress bar, and a
  vertical track with a band (the visor) and a dot (the anomaly). Nothing names the species before the catch
  card.
- [ ] 3.3 `[FEED-1]` **GAP** While waiting for the bite, listen → a sonar beep that speeds up from one every
  1.2 s to one every 0.25 s. Today there is no sound: every id in `Feedback.audioIds` is empty until a human
  sets them.
- [ ] 3.4 Click the deck or the pier, not water → nothing happens.
- [ ] 3.5 `[FISH-2]` Click water more than about 64 studs away → at once a toast
  `Demasiado lejos para lanzar. Acércate al agua.`; no line, no panel. The server is not asked, so it says
  nothing.
- [ ] 3.6 On the pier where the chip reads `Zona: Muelle` (the 4-stud strip), click the water right beside the
  pier → a toast `Ahí no hay zona de pesca. Camina por el muelle y lanza al agua de la zona.`; no line.
- [ ] 3.7 `[FISH-2]` **RISK** With harpoon level 1, walk to the end of the pier and cast into the water there
  (`Zona Crepuscular`) → the line appears and, in well under a second, a toast
  `Esa zona necesita un arpón mejor. Mejora tu arpón para pescar ahí.`; the line and the panel go away.
- [ ] 3.8 **RISK** Same place, click as fast as you can for 30 s → every cast that goes out is answered by that
  toast within a second. It must never end in a silent 14 s wait and
  `No hubo picada. Zona Crepuscular se abre con el Arpón de Titanio (nivel 2).`
- [ ] 3.9 **RISK** After each of these, click water again and again and time the first cast that starts: after a
  catch, after `Soltar` while waiting for the bite, after a refusal toast, after the too-far toast → 2.75 s
  each time, never sooner, and never a click that starts a cast which then waits 14 s for nothing.
- [ ] 3.10 **RISK** Press `Soltar` during the tension bar, then click water repeatedly → the next cast starts
  after 5.5 s and gets a bite. You should not see
  `Soltaste una picada hace un momento. Espera unos segundos y vuelve a lanzar.`
- [ ] 3.11 **RISK** With 30 fish in the backpack (the cap, TO VALIDATE; about 10 minutes of fishing without
  selling), cast → at once a toast `Tu inventario está lleno. Vende capturas para seguir pescando.`; click fast
  for 20 s → the same toast each time, never the 14 s wait and
  `No hubo picada. Comprueba que estés cerca y que tu arpón abra esa zona.`
- [ ] 3.12 `[FISH-2]` While waiting for a bite, click water again → nothing changes: one line, one panel, one
  bite.
- [ ] 3.13 **RISK** (known gap) On the published test place, cast in the first second after your character
  appears → if the profile has not loaded yet the server refuses without a word: the panel waits 14 s and then
  shows `No hubo picada. Comprueba que estés cerca y que tu arpón abra esa zona.` Note whether you can hit
  this and how long after joining it lasts.
- [ ] 3.14 Reset your character while waiting for a bite → the line and the panel go away; after respawning
  you can cast again.

Two refusal messages should not be reachable in normal play because the client waits them out. If you see
either, write down what you did just before:
`Tu lanzamiento anterior seguía en curso. Espera unos segundos y vuelve a lanzar.` (`busy`),
`Soltaste una picada hace un momento. Espera unos segundos y vuelve a lanzar.` (`cooldown`). The same goes for
`Ahí no hay zona de pesca. Lanza al agua de una zona de pesca.` (`no_zone` from the server: the client and the
server disagree about a zone) and `No se pudo lanzar. Inténtalo de nuevo.` (a reason the client does not know).

## 4. The tension bar

- [ ] 4.1 `[MINI-1]` Hold the left mouse button → the band rises; release → it falls.
- [ ] 4.2 `[MINI-1]` **RISK** Hold Space during the tension bar → the band rises and the character does not jump.
- [ ] 4.3 **RISK** After the catch card appears, press Space → the character jumps again.
- [ ] 4.4 **RISK** Cast, then hold Space before the bite and keep holding through it (the character is jumping
  when the bite arrives) → wanted: the jumping stops when you release Space, and Space works normally after
  the catch. The risk: the release is swallowed by the minigame, so the character may keep hopping on its
  own. Write down what happens, during the bar and after it.
- [ ] 4.5 `[MINI-1]` On a phone, touch and hold the screen away from the thumbstick and the jump button → the
  band rises; lift the finger → it falls.
- [ ] 4.6 `[MINI-2]` Keep the band over the dot → the progress bar fills; move off it → it drains and stops at
  empty. At full the panel closes and the catch card appears. With perfect play it takes 4.5 s (TO VALIDATE:
  fill 22 % per second, drain 12 % per second).
- [ ] 4.7 `[MINI-3]` Compare two fights by the catch they produced: an `Abyssal Lanternfish` (difficulty 0.85)
  and any Twilight or Abyss species (1.20 to 2.25) → the dot moved clearly faster in the second. The band
  grows 4 % per harpoon level; check the size with item 1.5, not by eye.
- [ ] 4.8 `[FISH-5]` Play 10 normal extractions → none is refused, and the server Output has no line
  `[FishingService] <id> sent an impossible extraction`. (An honest client cannot send an extraction under
  2.0 s: the fastest fill is 4.5 s. The refusal itself is covered by tests, see the end.)

## 5. The catch

- [ ] 5.1 `[FISH-4]` Finish a fight → a card top centre for 4 s: the species name, `Peso: <n> kg`, and for a
  mutated catch `Multiplicador: x1.8` (Bioluminescent), `x3.0` (Corrupt) or `x5.0` (Colossal).
- [ ] 5.2 `[FEED-2]` First catch of a species, or a heavier one of the same species later → the card also shows
  `¡NUEVO RÉCORD PERSONAL!`. A lighter one of the same species does not.
- [ ] 5.3 `[FEED-2]` A mutated catch, or a `Sunken Relic` or rarer → the character's animation freezes for an
  instant (0.12 s), a tall column of light stands over your character for about 1.6 s in the mutation's color
  (the rarity's color when it is not mutated), the camera shakes harder than at the bite, and the card's
  border is thicker and in that color.
- [ ] 5.4 A plain `Abyssal Lanternfish` or `Neon Manta Ray` with no mutation → the card only: no column, no
  freeze.
- [ ] 5.5 `[FISH-4]` Open the sell shop (section 6) → the fish is on the list with the weight the card showed.
- [ ] 5.6 `[FISH-6]` Land a Colossal catch (4 % of catches) or, with harpoon level 2, an `Ancient Reactor Core`
  in `Zona Crepuscular` → both players see a system message in the chat:
  `<display name> caught a <mutation> <species> (<n> kg)!`. It is in English today.
- [ ] 5.7 `[FISH-6]` A common, uncommon or rare catch that is not Colossal → no chat message.

## 6. Selling and upgrading

The price of a fish is `base value × mutation multiplier × weight ÷ the middle of the species' weight range`,
rounded (TO VALIDATE: the spec lists this formula as an open question). Example: an `Abyssal Lanternfish`
(base 22, range 2.5 to 18 kg, middle 10.25) of 10.3 kg with no mutation sells for $22.

- [ ] 6.1 Walk to `SellNPC` and trigger its prompt (`Sell`) → a panel `Vender capturas`: `Total: $<n>`, one row
  per fish (`<species> · <n> kg · $<n>`, or `<species> (<mutation>) · <n> kg · $<n>`) with a `Vender` button,
  and the buttons `Vender todo` and `Cerrar`. With an empty backpack: `No llevas capturas.`
- [ ] 6.2 `[ECON-1]` Press `Vender` on one row → the row goes away, the total drops by that fish's price and the
  coins chip rises by exactly that price.
- [ ] 6.3 `[ECON-1]` Double-click `Vender` on one row as fast as you can → paid once: coins rise by one price,
  one row goes away.
- [ ] 6.4 `[ECON-1]` Press `Vender todo` → the list is replaced by `No llevas capturas.` and the coins chip rises
  by exactly the total shown before.
- [ ] 6.5 The second player's coins chip does not change when the first one sells.
- [ ] 6.6 Open the sell panel, walk more than 24 studs away from the NPC with the panel still open, press
  `Vender` → nothing is sold (the server measures the distance). The panel does not close by itself.
- [ ] 6.7 `[ECON-2]` With fewer than 120 coins, trigger `UpgradeNPC` (`Upgrade`) → a panel `Mejorar arpón`:
  `Arpón actual: nivel 1`, `Siguiente: nivel 2`, `$120`, `Te faltan $<n>.`; pressing `Mejorar` changes nothing.
- [ ] 6.8 `[ECON-2]` With 120 coins or more, press `Mejorar` once → the harpoon chip reads `Arpón Nv 2`, the coins
  drop by exactly 120, and the panel shows `Siguiente: nivel 3` and `$350`.
- [ ] 6.9 `[FISH-1]` With harpoon level 2, cast from the end of the pier into `Zona Crepuscular` → you get a
  bite (compare item 3.7).
- [ ] 6.10 Optional (3,770 coins in total): upgrade to level 5 → costs $120, $350, $900, $2400 in that order,
  one level per press, and then `Nivel máximo alcanzado.` Level 4 opens `Abismo`.

## 7. Carrying a catch

- [ ] 7.1 `[STAT-1]` **GAP** Look for a way to carry a catch (a button on the catch card or in the shop, a key)
  → the catch appears in front of your chest, sized by its weight, and the other player sees it. Today there
  is no way to do it: the server handles `CarryCatch` (`ShowcaseService`) but no client code sends it. When a
  button exists, also check: the model does not push you or snag on the map, it comes back after you
  respawn, and selling that fish removes it.

## 8. Pedestals

The trophy is always the heaviest fish in your backpack (the server picks it). The tip is 5 coins every 60 s
(TO VALIDATE) while a trophy is up.

- [ ] 8.1 `[STAT-2]` With at least one fish, stand within 10 studs of a free pedestal and hold its prompt
  (`Pedestal` / `Reclamar`, half a second) → a model appears on the pedestal and a sign above it with four
  lines: the species name, `Mutación: <Normal | Bioluminiscente | Corrupto | Colosal>`, the weight as
  `<n>,<n> kg` (decimal comma), and `Dueño: <your display name>`. The prompt now reads `Liberar`.
- [ ] 8.2 **RISK** Look at it from the deck → the trophy rests on the pedestal's top (not sunk in it, not
  floating), the sign is above the trophy and readable, and both players see the same thing.
- [ ] 8.3 `[STAT-2]` Watch the coins chip for two minutes after the trophy went up → +5 at about 60 s and again
  at about 120 s, nothing in between.
- [ ] 8.4 Catch a heavier fish → within about 2 s the pedestal shows the new one. Sell the fish on show → it
  shows the next heaviest.
- [ ] 8.5 Sell everything → the model goes away and the sign reads `Sin trofeo` and `Dueño: <name>`; no more tips
  arrive. Claiming with an empty backpack gives the same sign.
- [ ] 8.6 While you hold one pedestal, hold `Reclamar` on another free one → nothing happens (one pedestal per
  player; there is no message).
- [ ] 8.7 **RISK** As the second player, walk to the first player's pedestal → the prompt reads `Liberar`.
  Trigger it → nothing happens: the trophy and the sign stay and it is still the first player's.
- [ ] 8.8 As the owner, trigger `Liberar` → the trophy and the sign go away and the prompt reads `Reclamar`
  again for both players.
- [ ] 8.9 **RISK** The owner leaves the game → within about 2 s the pedestal is empty and the other player can
  claim it.
- [ ] 8.10 **RISK** If you land a fish over about 1,000 kg, put it on a pedestal → note whether it covers the
  neighbouring pedestals or their signs (the model scale is capped at 6, TO VALIDATE).

## 9. Leaderboard and titles

- [ ] 9.1 `[STAT-3]` **RISK** Find the board at the deck edge behind the totem → the header
  `Mayores capturas del servidor` is on the face you can see from the deck, the right way round and readable
  from the totem. Before any catch on a fresh server the first row reads `Aún no hay capturas`.
- [ ] 9.2 `[STAT-3]` **RISK** Land a catch → within about 2 s a row
  `1. <display name> · <species> · <n> kg` (a mutated one: `<species> (<mutation>)`). Species and mutation names
  are in English, as in Config.
- [ ] 9.3 `[STAT-3]` The second player lands a heavier catch → within about 2 s they are row 1 and the first
  player row 2.
- [ ] 9.4 Sell the fish that put you on the board → your row stays (it is your record, not your backpack).
- [ ] 9.5 A player leaves → their row goes away.
- [ ] 9.6 `[STAT-3]` Look over each avatar → a title: `Novato del Muelle` from the start; `Buzo Veterano` once the
  player's heaviest catch is 100 kg or more; `Cazador Abisal` from 500 kg; `Señor del Vacío` from 2,000 kg
  (TO VALIDATE). A `Sunken Relic` can pass 100 kg in the first zone.
- [ ] 9.7 **RISK** Cross a threshold → the title over the avatar changes within about 2 s, for both players.

The board has one row per player, their heaviest catch, so two players fill two rows. Five rows need five
players; with fewer, the top-5 limit is covered only by `lune run tests leaderboard`.

## 10. Sonar Totem

One activation costs 300 coins (TO VALIDATE) and lasts 15 minutes.

- [ ] 10.1 With fewer than 300 coins, hold the totem's prompt (`Activate`, one second) → a toast
  `No te alcanzan las monedas para el Tótem de Sonar (cuesta $300).`; the coins do not change.
- [ ] 10.2 `[EVT-2]` With 300 coins or more, hold the prompt → the coins drop by exactly 300, and both players
  see in the chat
  `<user name> activó el Tótem de Sonar Global: más suerte y picadas más rápidas para todos.`
- [ ] 10.3 `[EVT-2]` Look at the sea → glowing rings spread from under the deck every 3 s, for both players, and
  stop 15 minutes after the activation.
- [ ] 10.4 Hold the prompt, and hold it again within 2 s → charged once.
- [ ] 10.5 **RISK** Look at the HUD while the totem runs → today nothing shows it: no banner, no timer. The
  server sends `EventStateChanged`, but no client code listens to it at this commit. Note whether the rings
  and the chat line are enough.
- [ ] 10.6 A player who joins while it runs → sees the rings too.
- [ ] 10.7 Optional (1,200 coins): activate four times in a row → each adds 15 minutes; the fifth is refused
  with `El Tótem ya tiene una hora de energía: vuelve cuando queden 45 minutos o menos.` and costs nothing.

The effect itself (+25 % luck and bites 15 % sooner, so 2.6 to 7.8 s instead of 3 to 9 s) is too small to
judge by feel; it is covered by `lune run tests totem` and `lune run tests rng`.

## 11. Crimson Tide

The first tide starts 30 minutes after the server starts, then every 30 minutes, and lasts 10. Nothing in the
game can start one sooner (the Summon product is blocked, see section 13). To avoid the wait in Studio, lower
`crimsonTide.everySeconds` and `durationSeconds` in `src/shared/Config/EventsConfig.luau` in a local edit (for
example 120 and 60) and discard that edit afterwards; never commit it.

- [ ] 11.1 Before the tide, write down `Lighting.FogColor` from the server's Explorer.
- [ ] 11.2 `[EVT-1]` When the tide starts → `Lighting` gets a `ColorCorrectionEffect` named `CrimsonTide` and the
  picture turns red on both clients.
- [ ] 11.3 `[EVT-1]` **RISK** Look at the horizon → the fog is dark red. The code changes only the fog's color,
  never `FogEnd`, so with the default fog distance the red fog may not show at all. Write down: tint visible
  yes or no, fog visible yes or no, and whether the HUD and the tension bar stay readable (the shade 0.35 and
  the tint strength 0.7 are TO VALIDATE).
- [ ] 11.4 `[EVT-1]` Ten minutes later (or your shortened time) → the tint is gone, `Lighting` has no `CrimsonTide`
  effect, and `Lighting.FogColor` is exactly the value from 11.1.
- [ ] 11.5 **RISK** A player joins in the middle of a tide → they see the red picture at once.
- [ ] 11.6 **RISK** Activate the Sonar Totem during a tide, and let a totem end during a tide → the tide's look
  does not change in either case, and it still ends on time.
- [ ] 11.7 **RISK** Look at the HUD during a tide → as with the totem, nothing announces it and no timer shows:
  no client code listens to `EventStateChanged`. Note whether the red picture alone is enough.
- [ ] 11.8 `[EVT-1]` **GAP** Buy the Summon product → a tide starts at once. Not possible today: Developer
  Products must stay off sale (section 13).

The tide's effect on catches (`[RNG-2]`: non-Normal mutations 2.5 times as likely) cannot be judged in a
10-minute sample; it is covered by `lune run tests rng`. No species is event-only yet (an open question in the
spec).

## 12. Not built yet

- [ ] 12.1 `[EVT-3]` **GAP** Wait for the top of the hour at the flat marker `GhostMerchantSpawn` on the deck →
  the Ghost Merchant appears for 10 minutes with a limited stock. Today nothing appears: there is no merchant
  service on `main` (task AS-019).
- [ ] 12.2 `[TRADE-1]` **GAP** Start a trade with the other player → changing an offer clears both
  confirmations, and the swap moves both sides or neither. Today there is no trading: only the remote names
  exist (task AS-020).

## 13. Passes and products

Every id in `src/shared/Config/MonetizationConfig.luau` is 0 at this commit, which means "not for sale". Only a
human creates passes and products and fills the ids in.

- [ ] 13.1 With the ids at 0, play the whole checklist → no purchase prompt ever opens, and the server Output
  has no line that mentions a game pass check.
- [ ] 13.2 **RISK** After a human fills `InfiniteStorage`, on the published test place with an account that owns
  it and has 30 or more fish → a cast gets a bite instead of `Tu inventario está lleno. …`.
- [ ] 13.3 **RISK** Same account: cast in the first seconds after joining → it may still be refused as full.
  Ownership is checked in the background after joining and counts as "not owned" until the answer arrives.
  Note how many seconds it takes.
- [ ] 13.4 **RISK** `DoubleLuck` owned → no visible change is expected (it doubles luck in the roll); confirm
  only that fishing still works.
- [ ] 13.5 **GAP** `AnomalyRadar` owned → the species should show before the catch. Today the server sends it
  with the bite, but the client does not display it.
- [ ] 13.6 `[ECON-3]` **GAP** Developer Products (`GlobalTotemBoost`, `SummonCrimsonTide`, `AbyssalBaitPack`): do
  not test by buying, and do not put them on sale. The server answers every receipt "not processed" because
  `DataService` has no save that confirms success (`MonetizationService` looks for `deps.DataService.save`);
  a buyer would pay and get nothing until Roblox refunds. This is a release blocker in the runbook.

## 14. Models and placeholders

- [ ] 14.1 `[PH-1]` Run with no `ReplicatedStorage.Assets` folder (the default) → the whole game is playable;
  every trophy is a simple block. This is the state the rest of this checklist runs in.
- [ ] 14.2 `[MAP-2]` `[MAP-3]` **GAP** Put a fish on a pedestal → a textured AI-generated model. Today it is the
  placeholder: nothing calls `Assets.setProviders`, so the mesh loader is never used; there are no low-poly
  builders on `main`; the manifest (`src/shared/Models/Generated.luau`) has one sample, `LanternFish`, whose
  asset ids have never been loaded in a running game. No harpoon model is shown in the hand either.
- [ ] 14.3 `[MAP-4]` Before pressing Start, add a folder `ReplicatedStorage.Assets.Creatures` with a Model named
  `LanternFish` that has a PrimaryPart (in Studio only; do not save it into the repo). Catch a lanternfish and
  claim a pedestal → the pedestal shows your model instead of the block.
- [ ] 14.4 `[PH-1]` Open a completely empty place (no `Workspace.Map`) and press Start → item 1.1 still passes:
  the map is always built by code.

## 15. Player data

Use a setup that saves: Studio with API access on, or the published test place.

- [ ] 15.1 `[NFR-3]` Earn coins, upgrade the harpoon, keep two fish. Leave and join again → the same coins,
  harpoon level and fish (open the sell shop to see them).
- [ ] 15.2 `[NFR-3]` Sell a fish and, within a few seconds, stop the server (Studio's Stop; on the test place,
  shut the server down **(unverified: how to shut down one server of a published place is not in this repo;
  check against the current dashboard)**) → on the next join the coins include that sale. The server Output
  must not show `[DataService] shutdown save for <id> FAILED`.
- [ ] 15.3 `[NFR-3]` Play for 3 minutes and read the server Output → no line `[DataService] auto-save for <id>
  failed` (the auto-save runs every 60 s).
- [ ] 15.4 `[NFR-3]` **RISK** Two servers of the published test place (unverified: how to get a second server
  of a test place; a private server is one way). While you are in server A, join server B with the same
  account → B shows your saved data, or keeps you out with
  `We could not load your data, so we kept you out to protect it. Please rejoin in a minute.` It must never
  let you play on a fresh `$ 0` profile, and after rejoining nothing is missing.
- [ ] 15.5 **RISK** If a server loses its session to another one, it kicks with
  `Your session ended because your data is now open on another server. Please rejoin.` If you see this, note
  what you did; your data must be intact on the next join.
- [ ] 15.6 A second player's data is separate: their coins and fish never change when yours do.

## 16. Phone and PC layout

Go through every screen at 390×844 (device emulator, then the real phone) and at 1280×720. For each: nothing
sits under the thumbstick (bottom left) or the jump button (bottom right), every button is at least 44 px on
its short side, and no text is cut.

- [ ] 16.1 `[NFR-6]` HUD: the three chips and a toast.
- [ ] 16.2 `[NFR-6]` The `Extracción` panel while waiting, and the tension bar with its `Soltar` button.
- [ ] 16.3 `[NFR-6]` The catch card, with the record line.
- [ ] 16.4 `[NFR-6]` `Vender capturas` with 3 or more fish (the list scrolls; two rows show on a phone, up to
  six on a PC), and `Mejorar arpón`.
- [ ] 16.5 `[NFR-6]` `Racha diaria`, before and after claiming.
- [ ] 16.6 `[NFR-6]` The prompts of the NPCs, a pedestal and the totem, and a pedestal's sign.
- [ ] 16.7 `[NFR-6]` **RISK** On the real phone, in the orientation the game actually opens in (unverified:
  Roblox phones default to landscape, about 844×390) → repeat 16.4 and 16.5. The UI never scales below 1, so
  on a screen 390 px tall the shop and streak panels may run off the bottom.
- [ ] 16.8 `[NFR-6]` On the real phone, play one full loop (cast, bite, tension bar by touch, catch, sell) → it
  is playable with thumbs and stays smooth.
- [ ] 16.9 `[NFR-7]` Read every text you met → Spanish. The exceptions known today are listed under
  [Differences found](#differences-between-the-spec-and-the-code).
- [ ] 16.10 `[NFR-6]` Device emulator at a tablet size → repeat 16.1 to 16.6.

Screenshots that exist: `docs/screens/AS-004/` has the HUD at both sizes, simulated, not from Studio;
`docs/screens/AS-026/` has the lanternfish model. No other screen has a screenshot in the repo.

## 17. Analytics, timing and the server log

- [ ] 17.1 `[NFR-2]` Fresh profile, stopwatch from the moment you can move to the first catch card, playing as a
  new player would (including the streak panel) → 60 s or less. Do it three times and write the times down.
- [ ] 17.2 **RISK** On the published test place with an account that never played: join, cast, catch, sell, and
  join again another time. On the Creator Dashboard's funnel view (unverified: check where the current
  dashboard shows onboarding funnels and how long it takes to update) → the steps appear with these numbers
  and names: 1 `join`, 2 `first_cast`, 3 `first_catch`, 4 `first_sale`, 5 `second_session`.
- [ ] 17.3 **RISK** In that funnel, `first_cast` and `first_catch` have the same count. That is expected today:
  `first_cast` is only logged together with the first catch, because `FishingService` does not call
  `AnalyticsService.step`. A player who casts and never catches is invisible until it does.
- [ ] 17.4 At the end of the session, read the whole server Output → no line starts with `[ServerError]`. Each
  one that does is a bug to file. They look like
  `[ServerError] count=<n> script=<path> message=<text> trace=<text>` and must not contain a player's name
  (names are replaced by `<player>`).
- [ ] 17.5 In the same Output → no line `[AnalyticsService] LogOnboardingFunnelStepEvent failed: funnel steps
  are not being recorded`, and no line `[FishingService] <id> sent an impossible …` for honest play.

## Cannot be checked by playing

| Criterion | Why not | Where it is checked instead |
|---|---|---|
| `[FISH-5]` early, missing or repeated extraction is rejected and flagged | an honest client cannot send one | `lune run tests fishing`: `rejects_extraction_before_2_seconds`, `rejects_extraction_without_a_bite` (the same case also asserts the repeated one, `tests/fishing.spec.luau` lines 223 to 226: "a second extraction for the same bite is refused"); item 4.8 checks honest play is never flagged |
| `[FISH-3]` only the difficulty reaches the client | needs a network inspector | `lune run tests fishing`: `bite_sends_only_difficulty` |
| `[RNG-1]` rarity weights, uniform weight, mutations 64/22/10/4 | needs thousands of catches | `lune run tests rng`: `mutation_rates_match_64_22_10_4_over_many_rolls`, `weight_stays_inside_the_species_range`, `only_rolls_species_of_the_zone` |
| `[RNG-2]` Crimson Tide ×2.5, event-only species | same | `lune run tests rng`: `crimson_tide_multiplies_mutation_odds_by_2_5`, `event_only_species_roll_only_during_the_tide` |
| `[RNG-3]` luck raises rarer odds, never the weight | same | `lune run tests rng`: `luck_raises_rare_odds_without_changing_weight`, `luck_from_the_harpoon_the_totem_and_the_pass_stacks` |
| `[ECON-3]` each `PurchaseId` granted once, `NotProcessedYet` when the save fails | products must not be on sale | `lune run tests purchases`: `grants_a_receipt_once`, `duplicate_receipt_grants_nothing`, `failed_save_returns_not_processed_yet`, `without_a_save_function_nothing_is_ever_granted` |
| `[NFR-1]` server heartbeat ≥ 55 FPS with 30 players | needs a full live server | Creator Dashboard performance page after release (runbook §Creator Dashboard); with 2 players only a gross problem shows |
| `[NFR-3]` zero lost profiles | a property over time | items 15.1 to 15.5, `lune run tests datastore` and `lune run tests profile`, then `[DataService]` warnings and player reports after release |
| `[NFR-4]` DataStore calls within budget at 30 players | needs a full live server | Creator Dashboard after release; by design one load, one save per 60 s and one final save per player |
| `[NFR-5]` every remote is rate-limited | needs a modified client | `lune run tests ratelimit`, plus `every_fishing_remote_has_a_rate_limit`, `every_economy_remote_has_a_rate_limit`, `the_carry_remote_is_declared_and_rate_limited` |
| `[EVT-2]` the size of the Totem's bonus | too small to feel | `lune run tests totem`; `lune run tests rng`: `luck_from_the_harpoon_the_totem_and_the_pass_stacks` |
| `[EVT-4]` streak day rules beyond one day | needs several calendar days | `lune run tests streak`: `next_utc_day_advances_the_streak`, `missed_day_resets_to_one`, `day_seven_wraps_to_one`, `same_day_claims_once` |
| `[STAT-3]` only the top 5 show | needs 6 players | `lune run tests leaderboard`: `keeps_the_five_heaviest_catches` |

## Coverage: spec criterion → checklist items

The spec (`docs/specs/001-abyssal-salvage-v1/spec.md`) has 30 acceptance criteria in 10 sections and 7
non-functional requirements: 37 in all. Ids are the section and the bullet's position in it.

| Id | Spec criterion (short) | Items | State at `19bdc52` |
|---|---|---|---|
| FISH-1 | a cast within 65 studs in an unlocked zone starts one session | 3.1, 6.9 | built |
| FISH-2 | too far, locked zone or a second cast is rejected and changes nothing | 3.5, 3.7, 3.12 | built |
| FISH-3 | the bite sends only the difficulty (plus the species with the radar pass) | 3.2, test | built; the radar species is sent but not shown (13.5) |
| FISH-4 | an extraction 2.0 s or more after the bite stores the catch, record and bestiary, and reveals it | 5.1, 5.2, 5.5 | built; the bestiary is stored but has no screen yet (AS-017) |
| FISH-5 | an early, missing or repeated extraction is rejected and flagged | 4.8, test | built |
| FISH-6 | Epic, Mythic, Singularity and Colossal catches are announced to everyone | 5.6, 5.7 | built, text in English |
| RNG-1 | species by rarity, uniform weight, mutations 64/22/10/4 | test | built |
| RNG-2 | Crimson Tide multiplies non-Normal mutations by 2.5 and allows event-only species | test | built; no event-only species exists |
| RNG-3 | luck raises rarer odds, never the weight range | test | built |
| MINI-1 | holding mouse, touch or Space raises the bar, otherwise it falls | 4.1, 4.2, 4.5 | built |
| MINI-2 | progress rises while the bar overlaps the target, else falls, never below 0 | 4.6 | built |
| MINI-3 | the bar grows with the visor bonus, the target speeds up with difficulty | 4.7, 1.5 | built |
| FEED-1 | before a bite the camera shakes slightly and the sonar beep speeds up | 3.2, 3.3 | shake built (it plays when the bite arrives); beep silent: **GAP** |
| FEED-2 | rare or mutated catch: 0.12 s hit-stop, beam, shake, card, `¡NUEVO RÉCORD PERSONAL!` | 5.2, 5.3, 5.4 | built |
| STAT-1 | a carried catch is attached, scaled by weight, welded, massless, non-colliding | 7.1 | server only: **GAP** |
| STAT-2 | a claimed pedestal shows the best trophy with a sign and pays a tip on an interval | 8.1, 8.3 | built |
| STAT-3 | the leaderboard shows the 5 heaviest catches; each player has a title | 9.1, 9.2, 9.3, 9.6, test | built, one row per player |
| EVT-1 | Crimson Tide every 30 min for 10 min, or by the Summon product; red fog and color correction | 11.2, 11.3, 11.4, 11.8 | timer built; summon blocked: **GAP** |
| EVT-2 | the Totem gives everyone +25 % luck and +15 % bite speed for 15 min and announces who paid | 10.2, 10.3, test | built (coins); the product path is blocked |
| EVT-3 | the Ghost Merchant appears 10 min every hour with limited stock | 12.1 | not built: **GAP** |
| EVT-4 | the daily streak advances or resets on a new UTC day, 7-day cycle | 2.1, 2.2, 2.4, test | built |
| ECON-1 | a sale is priced by species, weight and mutation and paid once | 6.2, 6.3, 6.4 | built |
| ECON-2 | an upgrade checks price and level order and charges once | 6.7, 6.8 | built |
| ECON-3 | `ProcessReceipt` grants each `PurchaseId` once, `NotProcessedYet` if saving fails | 13.6, test | ledger built; nothing can be granted: **GAP** |
| TRADE-1 | trading: confirmations cleared on change, swap is all or nothing (P2) | 12.2 | not built: **GAP** |
| MAP-1 | the server builds `Workspace/Map`: rig pieces, 12 pedestals, 3 zones, ocean | 1.1 | built |
| MAP-2 | every species, harpoon and prop has an AI-generated model rebuilt at runtime | 14.2 | one sample, not wired: **GAP** |
| MAP-3 | a mesh that cannot load falls back to low-poly, then a placeholder | 14.2 | placeholder only: **GAP** |
| MAP-4 | a model in `ReplicatedStorage/Assets` wins over the generated one | 14.3 | built |
| PH-1 | a missing model or map part becomes a clean placeholder; the game stays playable | 14.1, 14.4 | built |
| NFR-1 | server heartbeat ≥ 55 FPS with 30 players | not by playing | Creator Dashboard after release |
| NFR-2 | first catch within 60 s of joining | 17.1, 2.5 | to measure |
| NFR-3 | zero lost profiles: UpdateAsync, session lock, auto-save, saves on leave and shutdown | 15.1 to 15.5, test | built |
| NFR-4 | DataStore calls within the per-server budget at 30 players | not by playing | Creator Dashboard after release |
| NFR-5 | every remote is rate-limited per player | test | built for every remote that has a handler |
| NFR-6 | UI on phone, tablet and PC: 44 px targets, nothing under the thumbstick or jump button | 16.1 to 16.8, 16.10 | to check |
| NFR-7 | player-visible text in Spanish | 16.9 | English exceptions below |

"test" means the row in [Cannot be checked by playing](#cannot-be-checked-by-playing).

## Differences between the spec and the code

Found while writing this checklist, at `19bdc52`. None is fixed here; each needs a decision or a task.

**Text in English that players see** (the spec asks for Spanish, `spec.md` line 98):

- The catch announcement in the chat: `%s caught a %s (%.1f kg)!` (`src/server/Services/FishingService.luau`
  line 187).
- The NPC and totem prompts `Sell`, `Upgrade`, `Activate` (`src/shared/MapLayout/init.luau` lines 55 to 58) and
  the tags `SellNPC`, `UpgradeNPC`, `Sonar Totem` (`src/shared/MapLayout/Build.luau` lines 86 and 93).
- Species and mutation names everywhere they show (catch card, shop, board, pedestal sign's first line), from
  `src/shared/Config/CreaturesConfig.luau` and `MutationsConfig.luau`. The shop shows the raw mutation id
  (`src/client/ui/shop/init.luau` line 168). The pedestal sign translates the mutation; nothing else does.
- The three kick messages (`src/server/Services/DataService.luau` lines 33 and 34,
  `src/server/Services/FishingService.luau` line 26).

**Behavior:**

- Leaderboard: the spec says "the server's 5 heaviest catches" (`spec.md` line 57); the code keeps one row per
  player, their heaviest (`src/shared/Leaderboard/init.luau` line 18).
- Record: the spec says the record line shows "when it beats the player's best" (`spec.md` line 50); the code
  keeps a record per species (`src/shared/Profile/init.luau` lines 155 and 184), so the first catch of every
  species shows it.
- Bite feedback: the spec says the camera shakes "before a bite" (`spec.md` line 48); the code shakes when the
  bite arrives (`src/client/Controllers/VFXController.luau` line 145), and the sonar beep has no sound id
  (`src/shared/Feedback/init.luau` line 37).
- Anomaly Radar: the species is sent with the bite (`spec.md` lines 27 and 28) but
  `src/client/Controllers/FishingController.luau` (line 237, `onBite`) reads only the difficulty.
- Carrying (`spec.md` line 53): no client code fires `CarryCatch`.
- Events on the client: the plan's `EventStateChanged` (`plan.md` line 118) has no listener in `src/client`, so
  the HUD's banner slot is never used.
- Crimson Tide fog (`spec.md` lines 60 and 61): only `Lighting.FogColor` changes
  (`src/shared/Events/Atmosphere.luau`); nothing sets `FogEnd`.
- Ghost Merchant (`spec.md` line 64) and trading (`spec.md` lines 74 and 75): not on `main`.
- Models (`spec.md` lines 81 to 85): one sample in the manifest, the loader is not plugged in
  (`Assets.setProviders` has no caller), and there is no low-poly fallback.
- Developer Products (`spec.md` lines 60, 62 and 71): `src/server/Services/MonetizationService.luau` (line 95,
  `saveNow`) needs `DataService.save`, which does not exist, so nothing is ever granted.

## After the playtest

Write the date, the commit, who played and on which devices at the top of a copy of this file or in the release
notes; list every unticked box with what you saw. A **RISK** or spec item that fails is a task before the
release; a **GAP** is a decision: ship without it, or wait for its task.
