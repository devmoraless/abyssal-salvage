# AS-019 · the Ghost Merchant seen from Studio play mode

| File | Size (px) | What it shows |
| :--- | :--- | :--- |
| `pc-shop.jpg` | 1280 x 720 | The shop open on a PC: the time he has left as the hero, the three baits with price and stock, Close. |
| `phone-shop.jpg` | 390 x 844 | The same screen on a phone (Studio's device emulator, portrait). |
| `phone-shop-sold-out.jpg` | 390 x 844 | After buying one Abyssal Lure and the only Void Lure: stock 7 and 4 left, the Void Lure "Agotado" with a secondary button, coins $11,200. |
| `phone-stand-in-the-world.jpg` | 390 x 844 | The merchant on the dock: a cloaked figure with a ghostly head and a cyan lantern. |

## How they were taken
- Both sizes come from Studio's device emulator with a custom device (1280 x 720 desktop, 390 x 844 portrait) and the scaling mode "actual resolution", so the Play viewport is exactly that size (1280 x 720 and 390 x 824; the phone image is 844 tall because of the top bar).
- The shop is opened the way a player opens it: the `ProximityPrompt` of the `GhostMerchant` model, triggered from the client with the player standing at the stand. The interface other than the shop was hidden for the world capture.
- The merchant is only on the dock the first 10 minutes of each hour of the server clock, and the captures were not taken in that window: for the test, **the visit length was set to a whole hour and new profiles started with 20,000 coins, in the checkout Rojo served, without committing either change** (reverted afterwards). Nothing of that is in this branch.
- The place's own `Baseplate` (it hides the water) was destroyed in that Play session only.

## What the playtest confirmed on the real server
- The stand appears at `GhostMerchantSpawn` with a prompt, once; nothing from `MerchantService` in the console.
- Buying an Abyssal Lure took the coins from 20,000 to 19,200 and the stock from 8 to 7 on the screen; the only Void Lure took them to 11,200 and showed "Agotado"; asking for it again charged nothing.
- A purchase from 70 studs away charged nothing, and a remote fired with a number, `true`, a table, an empty string and a 500-character string was ignored without an error.
- On the phone the panel ends at 61.6 % of the screen height (the Theme keeps the bottom 35 % free for the thumbstick and the jump button), and the smallest button is 44 design px. On the PC it ends at 61.4 %.

## Not covered
- The merchant leaving while the screen is open, the arrival announcement and the hour boundary were not watched live: the schedule is tested in Lune (`appears_for_10_minutes_each_hour`), not in Studio.
- Two players buying the last item at the same time: one server thread decides, there is no yield between the check and the change, and the sold-out case is in the Lune tests; two real clients were not used.
- The name tag over the merchant's head is a `BillboardGui` in the world and does not show in Studio's captures (neither do the existing Sell and Upgrade labels); the prompt shows his name when a player is near.
