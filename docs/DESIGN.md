# DESIGN · Abyssal Salvage

The look of every screen, chosen once (AS-004, the design lock) so no screen invents its own. Player-visible text is in
Spanish (the GDD's language); code, comments and this file are in English.

## The decision: Sonar

Picked by the owner on 2026-11-28 from three directions, each built from the same tokens and looked at in Studio play
mode. Screenshots are in `docs/screens/AS-004/`.

| Direction | Idea | Capture |
|---|---|---|
| **1 · Sonar (chosen)** | Deep-sea sonar: near-black navy, cold cyan accent, glassy rounded panels, monospaced numbers | `direction-1-sonar.jpg` |
| 2 · Bitácora | Captain's logbook: ink-blue paper, brass trim, a serif for titles, squarer corners | `direction-2-bitacora.jpg` |
| 3 · Astillero | Shipyard: steel greys, safety orange, heavy condensed type, hard edges, solid panels | `direction-3-astillero.jpg` |

Why Sonar fits: the game is abyssal and bioluminescent (GDD §1 and §3.C); a cold cyan accent sits next to the mutation
colors without fighting them. The cost, noticed during the comparison: panels are a little translucent, so contrast
drops over a very bright background. If that shows up in a playtest, raise `Theme.panel.transparency` toward 0 rather
than changing the palette.

The two directions not taken are kept here so they can be restored (RGB):

- **Bitácora:** bg 19,24,38 · surface 31,38,58 · raised 44,52,76 · outline 176,141,87 · text 238,228,205 · muted
  160,152,132 · accent 214,170,84 · on-accent 28,22,12 · fonts Merriweather / SourceSans / SourceSansBold · radius 4 ·
  stroke 2 · panel transparency 0.04.
- **Astillero:** bg 22,24,28 · surface 38,42,48 · raised 54,60,68 · outline 84,92,102 · text 236,238,240 · muted
  150,158,168 · accent 255,122,26 · on-accent 20,12,4 · fonts Oswald / GothamMedium / Oswald · radius 3 · stroke 2 ·
  panel transparency 0.

## Rules for every screen

1. **Colors, fonts, sizes and spacing come from `src/shared/Theme.luau` and nowhere else.** A `Color3` or a font in
   feature code fails `bash .uak/bin/design-lint`. A change to a token is a design change: it needs the owner and a new
   screenshot.
2. **Build screens from the kit** (`src/client/ui/kit`): Button, Panel, Label, ProgressBar, Toasts, Modal, Screen. Do not
   write a second button.
3. **Sizes are design pixels**, drawn for a 720 px tall screen. `Kit.Screen` puts a `UIScale` on the ScreenGui:
   `clamp(viewportHeight / 720, 1, 2.5)`. It grows the layout on bigger screens and **never shrinks it below 1**, so a
   44 design px touch target is at least 44 real px on every device. Use `Scale` for what should stretch (a bar's fill, a
   row's width) and design pixels for what should not.
4. **Touch targets are at least 44 px.** `Kit.Button` enforces it twice: its size is never under `Theme.touchTarget`, and
   it carries a `UISizeConstraint`. Anything else a finger presses must do the same.
5. **Nothing in the lower third of the screen** (`Theme.hud.keepClearBottom` = 0.35): the mobile thumbstick lives bottom
   left and the jump button bottom right. HUD and toasts stay at the top.
6. **Wide things give way on narrow screens.** A phone held upright is only about 333 design px wide. Banners, toasts and
   modals fill the width they have, up to `Theme.hud.bannerWidth` (360); long numbers use `Label` with `fit = true` so
   they shrink instead of overflowing.
7. **Text for players is Spanish**; text that other players can see (names on a pedestal, announcements) must go through
   `TextService:FilterStringAsync` before it is shown.

## Tokens

All in `Theme.luau`. Sonar values (RGB):

| Token | Value | Use |
|---|---|---|
| `color.bg` | 6,16,26 | the darkest layer |
| `color.surface` | 11,30,46 | panels |
| `color.surfaceRaised` | 16,44,66 | secondary buttons, bar tracks |
| `color.outline` | 0,150,140 | borders |
| `color.text` | 214,240,245 | main text |
| `color.textMuted` | 116,160,172 | hints, small labels |
| `color.accent` | 0,229,200 | primary buttons, progress, focus |
| `color.accentText` | 3,18,24 | text on `accent` and `danger` |
| `color.success` / `danger` / `warning` | 80,220,140 / 255,92,92 / 255,196,64 | toasts, banners, destructive buttons |
| `color.overlay` | 2,8,14 | the dim behind a modal |

| Token | Value |
|---|---|
| `font.title` / `body` / `number` | GothamBold / Gotham / RobotoMono (digits keep their width: coins, weights, timers) |
| `textSize` | small 14 · body 18 · title 24 · display 34 |
| `spacing` | xs 4 · sm 8 · md 12 · lg 16 · xl 24 |
| `radius.md` · `stroke.thickness` · `panel.transparency` | 10 · 1 · 0.18 |
| `touchTarget` | 44 |
| `hud` | margin 12 · rowHeight 44 · chipHeight 32 · coins 130 · harpoon 150 · zone 220 · banner 360 · keepClearBottom 0.35 |

**Mutation colors (GDD §3.C), `Theme.mutation`:** Normal 190,196,206 (no glow) · Bioluminescent `#00F5D4` · Corrupt
`#9B5DE5` · Colossal `#FBBF24`. **Rarity colors, `Theme.rarity`:** Common · Uncommon · Rare · Epic · Mythic · Singularity,
for the border of a catch card and the name in the bestiary.

## The kit

`Kit.create({ env, theme })` returns the pieces; the engine constructors and the Theme are injected so the kit builds
with real Instances in Lune (`tests/kit.spec.luau`).

| Piece | What it is |
|---|---|
| `Screen` | a ScreenGui with its UIScale; `fit(screen, viewportHeight)` when the window changes |
| `Label` | text by size (small, body, title, display), tone (a palette key), font and alignment; `fit` shrinks it to the box |
| `Button` | primary, secondary or danger; never smaller than a touch target; `onClick` |
| `Panel` | a surface that stacks its children and grows to fit them; an optional title |
| `ProgressBar` | `set(0..1)`, clamps, a non-number counts as 0; fills by Scale |
| `Toasts` | `show(text, tone, seconds)`; at most three, each removes itself |
| `Modal` | a dim layer that blocks what is behind it, a panel, and buttons that close it before calling back |

## The HUD

`src/client/ui/hud`, opened at start by `src/client/Controllers/HudController.luau`.

- **Top row:** coins (`$ 12.480`, a dot between thousands as Spanish writes it, monospaced) and the harpoon level
  (`Arpón Nv 3`).
- **Under it:** the zone the player is in (`Zona: Arrecife`, `Zona Crepuscular`, `Abismo`, `Muelle`, `Plataforma
  central`, `Mar abierto`), read from `MapLayout` by position a few times a second. Height is ignored: the player stands
  on the dock, above the water.
- **The event slot:** an empty, invisible frame under the zone chip. An event puts its banner in it with
  `HUD.setBanner(text, tone)` (the Crimson Tide uses `danger`). `HUD.bannerSlot()` returns the frame.
- **Toasts** appear under the slot: `HUD.toast(text, tone, seconds)`.
- **Data:** `HUD.setCoins`, `HUD.setHarpoonLevel`. The HUD also listens for the server's `ProfileUpdated` remote and
  calls them. **No service fires `ProfileUpdated` yet** (see Open items), so until one does the HUD shows `$ 0` and
  `Arpón Nv 1`.

Screenshots of the HUD: `hud-pc-1280x720-simulated.jpg` and `hud-phone-390x844-simulated.jpg`.

## How the screenshots were made, and what they do not prove

- Studio's MCP captures at about 620x660 and cannot change the resolution. The two HUD captures are therefore a
  **simulation**: the real HUD laid out at 1280x720 and at 390x844 (with the UIScale the kit would use), inside a frame
  scaled down to fit, with the thumbstick and jump button drawn where the mobile controls sit and the reserved bottom
  third shaded. Automatic checks in that preview confirmed nothing crosses the sides and the lowest HUD pixel is at
  y = 221 of 844 (the bottom third starts at 549).
- The simulation found a real bug: on the upright phone the 360 px banner and the 176 px harpoon chip were cut off. That
  is why widths now give way (rule 6).
- **Not done:** a capture on a real phone or in Studio's device emulator. Take one at 390x844 before release.

## Open items

- **`ProfileUpdated` is declared but nothing fires it.** DataService (on load) and the services that change coins or the
  harpoon (AS-012) should send `{ coins, harpoonLevel }` so the HUD stays current.
- The event banner and the toasts are slots and an API: the events (AS-014, AS-015, AS-019) must use them.
- Verify contrast of the glassy panels over bright scenery in a playtest.
