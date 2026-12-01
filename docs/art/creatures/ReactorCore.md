# ReactorCore (Epic, zone 2) · approved on try 1 of 3

Budget 5,000 triangles (measured 4,960) · raw mesh as generated 2.00 x 1.99 x 1.98 studs (the size hint was 2 x 2 x 2) · `baseScale` 3 gives a final 6.00 x 5.97 x 5.94, longest side 6 studs.

## Prompt (try 1, the approved one)
```
a sunken ancient reactor sphere with thick cooling fins, thick pipes and a cracked containment ring around its middle, very dark charcoal-navy body with rusty dark-brown details, the sphere, the fins, the pipes and the ring thick and bold. Only the glowing core seen through the cracks and the edge of the ring are bright cyan (#00E5C8), with a few violet (#9B5DE5) accents, everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.
```
Run with `segmentation: none`.

## Tries
| Try | Mesh / texture | Triangles | Verdict |
| ---: | :--- | ---: | :--- |
| 1 | `rbxassetid://108962394743438` / `rbxassetid://118784835328935` | 4,960 | **Approved.** The closest match to `STYLE.md` of the nine: dark rusted sphere, thick pipes and fins, cyan glow only in the ring band. |

## Notes
- 4,960 triangles is 40 under the 5,000 budget: any more detail would not fit.
- Seen from the side it is a sphere with spikes; the glow band is the one clear light source.
- `holdOffset` is a first guess (the top of the model), not checked in the carry pose.

## Recalibrated when the models were plugged into the game (AS-025)
- `baseScale` 3 -> **1.3** and `holdOffset` -> `{ 0, 0, 0 }`. The sizes and the "final" numbers written above were the first calibration: they took the STYLE.md size as the base, but `ShowcaseService` scales a creature again by its weight (`Showcase.scale`), and the hold point at the top made it hang below the hand.
- Measured in Studio on a real Play server (the real `CarryCatch` path, a 300 kg catch, Normal mutation): the longest side carried was **16.4 studs** before and is **7.1 studs** now. The new base is `Creatures.SIZE` (the same as the low-poly builder of this species): `docs/art/STYLE.md` explains it.
