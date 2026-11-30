# SunkenRelic (Rare, zone 1) · approved on try 3 of 3

Budget 5,000 triangles (measured 4,816) · raw mesh as generated 1.66 x 1.80 x 1.76 studs (the size hint 1.8 x 1.8 x 1.8 given to `generate_mesh` is only a hint) · `baseScale` 2.222 gives a final 3.69 x 4.00 x 3.91, longest side 4 studs.

## Prompt (try 3, the approved one)
```
a heavy old diving helmet made of black rusted iron with a thick round brass-black collar and a round visor with a big crack across the glass, an extremely dark near-black charcoal body, dark moody muted deep-sea game art, absolutely no pastel, no lilac, no pink, no coral and no light blue. Only the crack across the visor and the thick rivets are bright glowing cyan (#00E5C8), everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.
```
Run with `segmentation: none`.

## Tries
| Try | Mesh / texture | Triangles | Verdict |
| ---: | :--- | ---: | :--- |
| 1 | `rbxassetid://120259998650026` / `rbxassetid://115651402926582` | 4,886 | Rejected: light periwinkle blue helmet with tan barnacles, not dark. |
| 2 | `rbxassetid://106400788691008` / `rbxassetid://135130713327794` | 4,794 | Rejected: lilac helmet with coral blocks and an uncracked pale-blue visor (the word "barnacles" pulled in pastel colors). |
| 3 | `rbxassetid://101734331416479` / `rbxassetid://135159983286965` | 4,816 | **Approved.** Reads as an ancient diving helmet, slate grey with bone-colored and copper-orange fittings (the rim is copper-orange); no pink. |

## Notes
- Approved at the limit of 3 tries. The body is mid grey, not near-black; the cracked visor is pale blue glass with a dark crack, not a glowing cyan crack as asked. The silhouette is the strongest of the Rare species, so it stays.
- Dropping "barnacles" from the prompt is what stopped the pastel colors.
- `holdOffset` is a first guess (the top of the model), not checked in the carry pose.
