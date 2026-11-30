# AstralJelly (Uncommon, zone 2) · approved on try 2 of 3

Budget 3,000 triangles (measured 2,810) · raw mesh as generated 1.71 x 2.00 x 1.65 studs (the size hint 1.8 x 2 x 1.8 given to `generate_mesh` is only a hint) · `baseScale` 2.25 gives a final 3.85 x 4.50 x 3.71, longest side 4.5 studs.

## Prompt (try 2, the approved one)
```
a deep-sea jellyfish with a wide domed bell and eight short thick tentacles, an extremely dark near-black charcoal navy body with dark brown details only, absolutely no pink, no coral, no orange and no pale blue. Only a bold star pattern on the bell and the tips of the tentacles are bright glowing cyan (#00E5C8), everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.
```
Run with `segmentation: none`.

## Tries
| Try | Mesh / texture | Triangles | Verdict |
| ---: | :--- | ---: | :--- |
| 1 | `rbxassetid://75015122857058` / `rbxassetid://113576210409794` | 2,568 | Rejected: an orange star on the bell and salmon-pink tentacles. |
| 2 | `rbxassetid://80292270714735` / `rbxassetid://107823912908158` | 2,810 | **Approved.** Dark navy dome with a pattern of cyan stars and cyan-glow tentacles. |

## Notes
- It matches the family best of the Uncommon pair: dark body, one clear glow color.
- One panel of the bell has a brownish patch; harmless.
- `holdOffset` is a first guess (the top of the model), not checked in the carry pose.
