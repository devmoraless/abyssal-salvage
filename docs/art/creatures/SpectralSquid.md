# SpectralSquid (Rare, zone 2) · approved on try 2 of 3

Budget 5,000 triangles (measured 4,874) · raw mesh as generated 1.40 x 1.27 x 1.30 studs (the size hint 1.4 x 3 x 1.4 given to `generate_mesh` was ignored: the squid came out compact, not tall) · `baseScale` 5 gives a final 7.00 x 6.35 x 6.50, longest side 7 studs.

## Prompt (try 2, the approved one)
```
a ghostly deep-sea squid with a long thick mantle, two thick feeding tentacles, eight short thick arms and two large eyes, an extremely dark near-black charcoal navy body with dark brown details only, absolutely no pink, no coral, no orange and no pale blue. Only the two large eyes and the fins of the mantle are bright glowing cyan (#00E5C8), everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.
```
Run with `segmentation: none`.

## Tries
| Try | Mesh / texture | Triangles | Verdict |
| ---: | :--- | ---: | :--- |
| 1 | `rbxassetid://74356629443518` / `rbxassetid://136011255025248` | 4,468 | Rejected: salmon-pink arms and a grey-violet mantle, tiny eyes, not ghostly. |
| 2 | `rbxassetid://132130619067871` / `rbxassetid://124693805626679` | 4,874 | **Approved.** Dark navy body, large cyan eyes, cyan mantle fins. |

## Notes
- It looks friendlier than "ghostly" because of the big round eyes; the arms have a pale pink highlight on their underside. Accepted: the palette and the family look are right.
- `holdOffset` is a first guess (the top of the model), not checked in the carry pose.

## Recalibrated when the models were plugged into the game (AS-025)
- `baseScale` 5 -> **1.786** and `holdOffset` -> `{ 0, 0, 0 }`. The sizes and the "final" numbers written above were the first calibration: they took the STYLE.md size as the base, but `ShowcaseService` scales a creature again by its weight (`Showcase.scale`), and the hold point at the top made it hang below the hand.
- Measured in Studio on a real Play server (the real `CarryCatch` path, a 200 kg catch, Normal mutation): the longest side carried was **18.0 studs** before and is **6.4 studs** now. The new base is `Creatures.SIZE` (the same as the low-poly builder of this species): `docs/art/STYLE.md` explains it.
