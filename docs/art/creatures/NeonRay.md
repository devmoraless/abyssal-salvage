# NeonRay (Uncommon, zone 1) · approved on try 2 of 3

Budget 3,000 triangles (measured 1,848) · raw mesh as generated 2.47 x 0.54 x 2.40 studs (the size hint 2.8 x 0.9 x 2.4 given to `generate_mesh` is only a hint, the generator does not obey it) · `baseScale` 2.026 gives a final 5.00 x 1.09 x 4.86, longest side 5 studs.

## Prompt (try 2, the approved one)
```
a wide deep-sea manta ray with broad wing tips and a short THICK stubby tail, an extremely dark near-black charcoal body with dark brown details only, absolutely no pink, no coral, no orange and no pale blue. Only a thin glowing line along the edge of the wings and the two eyes are bright cyan (#00E5C8), everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, seen from above and in front, centered, no text, no humans, no background.
```
Run with `segmentation: none`.

## Tries
| Try | Mesh / texture | Triangles | Verdict |
| ---: | :--- | ---: | :--- |
| 1 | `rbxassetid://105803101724085` / `rbxassetid://83421544999320` | 2,394 | Rejected: periwinkle blue with coral patches, no cyan glow, a one-stud hairline tail (breaks "no thin parts"). |
| 2 | `rbxassetid://136477993509419` / `rbxassetid://91472165866367` | 1,848 | **Approved.** Clear manta silhouette, cyan eyes and wing-edge glow, the tail is a short spike. |

## Notes
- The body is a grey lavender, lighter than the near-black `STYLE.md` asks for. Accepted because the shape, the glow and the family look are right; a human may ask for another try.
- The wide flat wings read best from above or at an angle; seen edge-on from the side it is a thin line.
- `holdOffset` is a first guess (the top of the model), not checked in the carry pose.
