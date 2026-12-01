# NeonRay (Uncommon, zone 1) · approved on try 3 of 3

Budget 3,000 triangles (measured 1,864) · raw mesh as generated 2.80 x 0.73 x 2.00 studs (the size hint 2.8 x 0.9 x 2.4 given to `generate_mesh` is only a hint, the generator does not obey it) · `baseScale` 1.786 gives a final 5.00 x 1.30 x 3.57, longest side 5 studs.

## Prompt (try 3, the approved one)
```
a deep-sea manta ray with a pitch-black matte body and deep black wings, broad wing tips and a short THICK stubby tail, night-time black silhouette, dark moody muted deep-sea game art, absolutely no grey, no white, no lavender, no tan, no brown patches and no pale colors. Only a thin glowing line along the edge of the wings and the two small eyes are bright glowing cyan (#00E5C8), everything else is black and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, seen from above and in front, centered, no text, no humans, no background.
```
Run with `segmentation: none`.

## Tries
| Try | Mesh / texture | Triangles | Verdict |
| ---: | :--- | ---: | :--- |
| 1 | `rbxassetid://105803101724085` / `rbxassetid://83421544999320` | 2,394 | Rejected: periwinkle blue with coral patches, no cyan glow, a one-stud hairline tail (breaks "no thin parts"). |
| 2 | `rbxassetid://136477993509419` / `rbxassetid://91472165866367` | 1,848 | Rejected after a close-up: good shape and cyan glow, but a pale grey-lavender body with tan patches, far from near-black. It looked acceptable in the small lineup and not up close. |
| 3 | `rbxassetid://124934990238381` / `rbxassetid://97973406462288` | 1,864 | **Approved.** Black-navy body and dark blue wings, cyan eyes and wing-edge glow, a short dark tail. |

## Notes
- What fixed the color on the third try: "pitch-black matte", "night-time black silhouette" and a list of forbidden pale colors (grey, white, lavender, tan). "Near-black charcoal" alone was not enough.
- The close-up in `docs/screens/AS-027/NeonRay.jpg` is 866 px wide (the Studio window was smaller that session).
- The wide flat wings read best from above or at an angle; seen edge-on from the side it is a thin line.
- `holdOffset` is a first guess (the top of the model), not checked in the carry pose.

## Recalibrated when the models were plugged into the game (AS-025)
- `baseScale` 1.786 -> **0.768** and `holdOffset` -> `{ 0, 0, 0 }`. The sizes and the "final" numbers written above were the first calibration: they took the STYLE.md size as the base, but `ShowcaseService` scales a creature again by its weight (`Showcase.scale`), and the hold point at the top made it hang below the hand.
- Measured in Studio on a real Play server (the real `CarryCatch` path, a 40 kg catch, Normal mutation): the longest side carried was **9.7 studs** before and is **4.2 studs** now. The new base is `Creatures.SIZE` (the same as the low-poly builder of this species): `docs/art/STYLE.md` explains it.
