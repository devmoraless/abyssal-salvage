# VoidDragon (Singularity, zone 3) · approved on try 1 of 3 · the showpiece

Budget 8,000 triangles (measured 7,850) · raw mesh as generated 2.52 x 2.20 x 2.09 studs (the size hint 3 x 2.2 x 4 given to `generate_mesh` is only a hint; the dragon came out upright, not long) · `baseScale` 5.554 gives a final 14.00 x 12.22 x 11.61, longest side 14 studs, the biggest creature.

## Prompt (try 1, the approved one)
```
a huge abyssal dragon, the showpiece, with a crown of thick curved horns, two wide ribbed fin-like wings and a thick long tail, very dark charcoal-navy body with rusty dark-brown details, the horns, the wing ribs, the legs and the tail thick and bold. Only the eyes, the tips of the horns and the ribs of the wings are bright glowing, cyan (#00E5C8) and violet (#9B5DE5), everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.
```
Run with `segmentation: none`.

## Tries
| Try | Mesh / texture | Triangles | Verdict |
| ---: | :--- | ---: | :--- |
| 1 | `rbxassetid://95668194294234` / `rbxassetid://121376003747030` | 7,850 | **Approved.** The most complex and imposing silhouette of the set: horns, wings, armored limbs, claws. It is clearly the showpiece next to the others. |

## Notes
- The wings are a vivid blue-violet gradient and the chest is orange-brown, more saturated than "dark and desaturated, glow only on eyes, horns and ribs". Accepted because it is the one creature allowed to stand out and the dark armor ties it to the family.
- 7,850 triangles is 150 under the 8,000 budget.
- `holdOffset` is a first guess (the top of the model), not checked in the carry pose. A carried creature this big (14 studs) needs its carry scale checked in play.

## Recalibrated when the models were plugged into the game (AS-025)
- `baseScale` 5.554 -> **1.488** and `holdOffset` -> `{ 0, 0, 0 }`. The sizes and the "final" numbers written above were the first calibration: they took the STYLE.md size as the base, but `ShowcaseService` scales a creature again by its weight (`Showcase.scale`), and the hold point at the top made it hang below the hand.
- Measured in Studio on a real Play server (the real `CarryCatch` path, a 3500 kg catch, Normal mutation): the longest side carried was **51.7 studs** before and is **13.8 studs** now. The new base is `Creatures.SIZE` (the same as the low-poly builder of this species): `docs/art/STYLE.md` explains it.
