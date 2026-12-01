# SunkenRelic (Rare, zone 1) · approved on try 4 (the human waived the 3-try cap)

Budget 5,000 triangles (measured 4,780) · raw mesh as generated 1.80 x 1.64 x 1.62 studs (the size hint 1.8 x 1.8 x 1.8 given to `generate_mesh` is only a hint) · `baseScale` 2.222 gives a final 4.00 x 3.65 x 3.60, longest side 4 studs.

## Prompt (try 4, the approved one)
```
a heavy old deep-sea diving helmet made entirely of pitch-black matte iron with a thick black collar, a round porthole visor of dark glass with a big crack across it that glows bright cyan from inside, and thick black rivets, night-time black silhouette, dark moody muted deep-sea game art, absolutely no cream, no bone, no brass, no copper, no orange, no tan, no grey, no pastel and no pale blue glass. Only the glowing crack of the visor and a few rivets are bright glowing cyan (#00E5C8), everything else is black and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.
```
Run with `segmentation: none`.

## Tries
| Try | Mesh / texture | Triangles | Verdict |
| ---: | :--- | ---: | :--- |
| 1 | `rbxassetid://120259998650026` / `rbxassetid://115651402926582` | 4,886 | Rejected: light periwinkle blue helmet with tan barnacles, not dark. |
| 2 | `rbxassetid://106400788691008` / `rbxassetid://135130713327794` | 4,794 | Rejected: lilac helmet with coral blocks and an uncracked pale-blue visor (the word "barnacles" pulled in pastel colors). |
| 3 | `rbxassetid://101734331416479` / `rbxassetid://135159983286965` | 4,816 | Rejected in review: a clear diving helmet, but mid grey with bright cream and copper trim and a bright pale-blue visor, not near-black and no cyan glow. It had been approved at the 3-try cap. |
| 4 | `rbxassetid://103123122488897` / `rbxassetid://122959016319844` | 4,780 | **Approved.** Dark slate-grey helmet, the visor glows cyan with the crack, a few cyan rivets, no cream or copper. |

## Notes
- The human waived the 3-try cap in this session ("levanta el limite") so this species and the CrystalLeviathan could have a fourth try.
- What fixed it: asking for "pitch-black matte iron" and forbidding every color the third try used (cream, bone, brass, copper, orange, tan, grey, pale blue glass).
- The body is dark slate grey rather than pure black; the family palette (dark body, one cyan glow) holds.
- The close-up in `docs/screens/AS-027/SunkenRelic.jpg` is 866 px wide (the Studio window is smaller than in earlier sessions).
- `holdOffset` is half the final height (1.8): a first guess, not checked in the carry pose.

## Recalibrated when the models were plugged into the game (AS-025)
- `baseScale` 2.222 -> **1.278** and `holdOffset` -> `{ 0, 0, 0 }`. The sizes and the "final" numbers written above were the first calibration: they took the STYLE.md size as the base, but `ShowcaseService` scales a creature again by its weight (`Showcase.scale`), and the hold point at the top made it hang below the hand.
- Measured in Studio on a real Play server (the real `CarryCatch` path, a 90 kg catch, Normal mutation): the longest side carried was **9.0 studs** before and is **5.2 studs** now. The new base is `Creatures.SIZE` (the same as the low-poly builder of this species): `docs/art/STYLE.md` explains it.
