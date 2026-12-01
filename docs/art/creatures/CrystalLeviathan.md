# CrystalLeviathan (Epic, zone 3) · approved on try 4 (the human waived the 3-try cap)

Budget 5,000 triangles (measured 4,628) · raw mesh as generated 0.60 x 2.02 x 1.80 studs (the size hint 1.8 x 2.4 x 1.8 given to `generate_mesh` is only a hint; the mesh came out flat, thin along X) · `baseScale` 4.455 gives a final 2.67 x 9.00 x 8.02, longest side 9 studs.

## Prompt (try 4, the approved one)
```
the head and thick neck of a menacing armored deep-sea serpent rising upright, with a tall crown of at least five big thick glowing crystal shards of different heights standing up from its head and neck like a mohawk, plus a cluster of smaller crystals on each shoulder, an extremely dark near-black charcoal body and belly, dark moody muted deep-sea game art, absolutely no white, no pastel, no lilac, no pink, no coral and no light blue skin. Only the many crystal shards and the two eyes are bright glowing cyan (#00E5C8), with two violet (#9B5DE5) shards, everything else is black and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.
```
Run with `segmentation: none`.

## Tries
| Try | Mesh / texture | Triangles | Verdict |
| ---: | :--- | ---: | :--- |
| 1 | `rbxassetid://132805158289869` / `rbxassetid://89898757289378` | 4,878 | Rejected: a cute coiled snake with a salmon-pink belly and a pale-blue crest. |
| 2 | `rbxassetid://72117903593582` / `rbxassetid://74704192873283` | 4,388 | Rejected: a purple ring with a white column and one crystal on top. |
| 3 | `rbxassetid://75607184170780` / `rbxassetid://132137442401395` | 4,602 | Rejected in review: dark, with cyan eyes, but one crystal horn instead of a crest, plainer than the other Epic. It had been approved at the 3-try cap. |
| 4 | `rbxassetid://107889965170037` / `rbxassetid://109428653487074` | 4,628 | **Approved.** A dark armored serpent coiled upright, a crown of about five cyan and violet crystal shards on its head, more crystals along its back, cyan eyes. |

## Notes
- The human waived the 3-try cap in this session ("levanta el limite"). Asking for "a tall crown of at least five big crystal shards ... like a mohawk" plus "a cluster of smaller crystals on each shoulder" is what produced the crest.
- The mesh is flat (only 0.6 studs thin along X before scaling): from the front it is a slim column, from the side it is the coiled serpent. In the lineup it is turned 60 degrees so it reads; the map and the carry pose should show it from the side.
- Next to the other Epic, the ReactorCore, it is still the simpler of the two, but it now has the crystal crest the species is named for and its glow is the crystals, as the style asks.
- The close-up in `docs/screens/AS-027/CrystalLeviathan.jpg` is the side view, 866 px wide (the Studio window is smaller than in earlier sessions).
- `holdOffset` is half the final height (4.5): a first guess, not checked in the carry pose.

## Recalibrated when the models were plugged into the game (AS-025)
- `baseScale` 4.455 -> **1.411** and `holdOffset` -> `{ 0, 0, 0 }`. The sizes and the "final" numbers written above were the first calibration: they took the STYLE.md size as the base, but `ShowcaseService` scales a creature again by its weight (`Showcase.scale`), and the hold point at the top made it hang below the hand.
- Measured in Studio on a real Play server (the real `CarryCatch` path, a 900 kg catch, Normal mutation): the longest side carried was **28.4 studs** before and is **9.0 studs** now. The new base is `Creatures.SIZE` (the same as the low-poly builder of this species): `docs/art/STYLE.md` explains it.
