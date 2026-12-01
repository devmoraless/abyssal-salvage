# AS-020 · the trade screen seen from Studio play mode

| File | Size (px) | What it shows |
| :--- | :--- | :--- |
| `phone-incoming-request.jpg` | 390 x 844 | A request from another player: who asks, Accept (the one filled button) and Decline. |
| `phone-summary.jpg` | 390 x 844 | The open trade on "Recibes": the other player's offer as the list, and under it, on both tabs, the two totals "Das: 2 peces · $200" / "Recibes: 3 peces · $8700", the status line and Confirm / Cancel. |
| `phone-settling.jpg` | 390 x 844 | Just after an offer changed: Confirm is unavailable and reads "Revisa (3s)"; it turns into the filled "Confirmar" by itself when the wait is over. |
| `phone-gift.jpg` | 390 x 844 | A gift (the other side offers nothing): "Recibes: nada" in the warning tone. |
| `phone-my-backpack.jpg` | 390 x 844 | The "Mis peces" tab before offering anything. Taken BEFORE the two totals lines were added, so it lacks them (the list and its buttons are unchanged). |
| `pc-offered.jpg` | 1280 x 720 | The open trade on a PC, with the totals. |

All of them come from Studio's device emulator (a custom 390 x 844 phone and a custom 1280 x 720 desktop, "actual resolution").

## How they were taken, and what that does and does not prove
- **There was one player.** The trade needs two, and Studio can only give me one through the MCP, so the screen was driven by `TradeStateChanged` payloads that the Play server sent to the one real client: the shape is the one `TradeService` builds (`{ trade = { id, state, partner, partnerName, incoming, mine, theirs, myConfirmed, theirConfirmed, revision, backpack } }`), but the numbers and the second player are made up (Beto, his fish, the fish ids). So this shows that **the screen draws every state from the payload and fits the phone**; it does not show a real two-player trade.
- The screen module was injected into the Studio session (Edit mode, then Play) instead of served by Rojo, so no file of the repo was moved or served for this; the injected copy was a patched copy of `src/client/ui/trade/init.luau` (it waited longer for the remote, and lacked the code that hides the prompt over your own character) and **was deleted afterwards**. The final file is what the Lune gate and the lint check; it was not itself run in Studio.
- The stub remotes (`TradeStateChanged`, `TradeRequest` and the others) were created by the test on the Play server; `TradeService` was not running.
- The interface other than the trade screen was hidden. The tap handlers were not exercised (the MCP cannot deliver a click to the game); they are plain `fire(...)` calls that the code review reads.

## What the Studio check changed
- The first layout put the other player's offer and your backpack in one scrolling list. On a phone only the first three rows were visible: **the backpack, which is what you tap to offer, was hidden below the fold.** It is now one list at a time with a switch ("Lo que recibo" / "Mis peces"), the panel starts higher (8 % of the screen instead of 20 %, a modal covers the HUD anyway) and ends at 63.4 % of the height on a phone (the Theme keeps the bottom 35 % free for the thumbstick and jump button).
- "Beto te ofrece (3)" wrapped onto two lines next to the switch: now "Recibes (3)" and "Ofreces 2/6" (the name is in the title).
- Every offered row had a filled "Quitar" next to the filled "Confirmar": the view had three filled buttons. "Quitar" is secondary now, so Confirm is the only one.

## Not covered
- A real trade between two clients: request, accept, offers, double confirmation, the swap, the carried fish stopping, a player leaving. The rules are tested in Lune (`tests/trade.spec.luau`, 12 tests, each key rule mutation-tested); `TradeService`, the remotes and the screen working together were never run with two players.
- The "Intercambiar" prompt over another player's character and the request it fires were not seen in Studio.
- The scrolling lists were seen with 6 fish, not with a full 30-fish backpack.

## Changes after the reviews
- **The design critic asked for a summary** (give and receive were never on screen together): the two totals lines above Confirm, on both tabs. Measured on the phone: the panel ends at 64.5 % of the height (limit 65 %).
- **The security review found a last-second switch**: one player changes the offer and confirms in the same instant, and the other player's Confirm button already carries the new revision. The server now refuses confirmations for 3 s after any offer change (`too_soon`), and the screen shows "Revisa (Ns)" until then. This one was checked in Studio only for the button's look and its switch to "Confirmar"; the server rule is in Lune (`a_confirm_right_after_an_offer_change_is_refused_until_it_settles`).
- The test module for this check added a stub `Shared.Trade` with only `totals` (the real one is not served by Rojo until this branch is merged); both injected modules were deleted afterwards.
