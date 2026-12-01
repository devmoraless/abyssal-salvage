# ChronosAnomaly (Mythic, zone 3) · approved on try 1 of 3

Budget 8,000 triangles (measured 6,139) · raw mesh as generated 2.20 x 2.20 x 0.91 studs (the size hint was 2.2 x 2.2 x 1) · `baseScale` 3.636 gives a final 8.00 x 8.00 x 3.31, longest side 8 studs.

## Prompt (try 1, the approved one)
```
a floating clock-like anomaly made of three thick concentric broken rings and big thick gears around a bright round core, very dark charcoal-navy body with rusty dark-brown details, the rings, the gears and the core thick and bold. Only the core and the edges of the rings are bright cyan (#00E5C8), with gold (#FBBF24) edges on the rings, everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.
```
Run with `segmentation: none`.

## Tries
| Try | Mesh / texture | Triangles | Verdict |
| ---: | :--- | ---: | :--- |
| 1 | `rbxassetid://103098185305472` / `rbxassetid://79701341360139` | 6,139 | **Approved.** A distinct silhouette (a disc), nothing else looks like it: dark outer ring, cyan and gold rings, a red gear and a big cyan core. |

## Notes
- It follows "cyan with gold" for the Mythic tier, but the central gear is a saturated red and the core takes about a quarter of the disc, more than the 15 % glow limit of `STYLE.md`.
- It is a flat disc: from the side it is a thin edge. It reads best facing the camera.
- `holdOffset` is a first guess (the top of the model), not checked in the carry pose.

## Recalibrated when the models were plugged into the game (AS-025)
- `baseScale` 3.636 -> **1.386** and `holdOffset` -> `{ 0, 0, 0 }`. The sizes and the "final" numbers written above were the first calibration: they took the STYLE.md size as the base, but `ShowcaseService` scales a creature again by its weight (`Showcase.scale`), and the hold point at the top made it hang below the hand.
- Measured in Studio on a real Play server (the real `CarryCatch` path, a 1800 kg catch, Normal mutation): the longest side carried was **27.4 studs** before and is **10.5 studs** now. The new base is `Creatures.SIZE` (the same as the low-poly builder of this species): `docs/art/STYLE.md` explains it.
