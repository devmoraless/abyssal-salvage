# CrystalLeviathan (Epic, zone 3) · approved on try 3 of 3 (the weakest of the nine)

Budget 5,000 triangles (measured 4,602) · raw mesh as generated 1.09 x 1.98 x 1.80 studs (the size hint 1.8 x 2.4 x 1.8 given to `generate_mesh` is only a hint) · `baseScale` 4.538 gives a final 4.95 x 8.99 x 8.17, longest side 9 studs.

**Acceptance gap:** the task asks that rarer species look more impressive. This Epic creature does not: it is plainer than the Rare SunkenRelic and the Mythic ChronosAnomaly, and less impressive than the other Epic, the ReactorCore. It reached the 3-try cap; see Notes.

## Prompt (try 3, the approved one)
```
the head and thick neck of a menacing armored sea serpent rising upright, with a big crest of large thick glowing crystal spikes on its head and down its neck, an extremely dark near-black charcoal body and a dark charcoal belly, dark moody muted deep-sea game art, absolutely no white, no pastel, no lilac, no pink, no coral and no light blue skin. Only the crystal spikes and the two eyes are bright glowing cyan (#00E5C8), with a few violet (#9B5DE5) spikes, everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.
```
Run with `segmentation: none`.

## Tries
| Try | Mesh / texture | Triangles | Verdict |
| ---: | :--- | ---: | :--- |
| 1 | `rbxassetid://132805158289869` / `rbxassetid://89898757289378` | 4,878 | Rejected: a cute coiled snake with a salmon-pink belly and a pale-blue crest. |
| 2 | `rbxassetid://72117903593582` / `rbxassetid://74704192873283` | 4,388 | Rejected: a purple ring with a white column and one crystal on top. |
| 3 | `rbxassetid://75607184170780` / `rbxassetid://132137442401395` | 4,602 | **Approved, with reservations.** Dark slate serpent head and neck, cyan eyes, one cyan crystal horn. |

## Notes
- Approved at the limit of 3 tries. It is dark and its glow is right, but it has one crystal horn instead of the crest of shards the prompt asks for, and it is less impressive than the ReactorCore (also Epic). It keeps the family palette.
- It is a good candidate for a human to ask for another try ("a crest of five or more crystal shards").
- `holdOffset` is a first guess (the top of the model), not checked in the carry pose.
