# Harpoon_5 (void, level 5) · approved on try 1

Budget 2500 triangles (measured 1852) · raw mesh as generated 0.23 x 0.80 x 0.23 studs · `baseScale` 6.25 gives a final 1.44 x 5.00 x 1.43 studs · `Tip` at { 0, 2.5, 0 }.

## Prompt
```
a black void harpoon, the best harpoon of the game, with a thick jagged crown-shaped spear tip and a thick black shaft wrapped in swirling dark energy, dark moody muted deep-sea game art, an extremely dark near-black body, absolutely no pink, no coral, no pastel, no cream, no silver, no white and no pale blue. Only the crown tip and the runes along the shaft are bright glowing violet (#9B5DE5) with cyan (#00E5C8) accents, everything else is black and desaturated. Stylized chunky low-poly game asset, bold simple shapes, a THICK shaft and a thick tip, no thin parts, hard facets, flat painted texture, readable silhouette, the long axis horizontal with the tip pointing to one side, centered, no text, no humans, no background.
```
Run with `segmentation: none`.

## Tries
| Try | Mesh / texture | Triangles | Verdict |
| ---: | :--- | ---: | :--- |
| 1 | `rbxassetid://130107495367202` / `rbxassetid://123092802469150` | 1852 | **Approved.** A dark spear with a jagged crown tip, a violet-wrapped shaft and a pommel; the best-looking of the five. |

## Notes
- The generator ignored the horizontal wish: the long axis of this mesh is **Y** (up), unlike levels 1 to 4 whose long axis is Z. The loader does not rotate anything, so the `Tip` attachment is at the top, `{ 0, 2.5, 0 }`.
- Whatever equips a harpoon must align the grip along the `Tip` direction instead of assuming -Z, or turn this one 90 degrees.
- Screenshots: see `docs/screens/AS-028/` (the lineup and a close-up).
