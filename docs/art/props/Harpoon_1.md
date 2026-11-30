# Harpoon_1 (rust, level 1) · approved on try 2

Budget 2500 triangles (measured 1194) · raw mesh as generated 0.50 x 0.44 x 1.51 studs · `baseScale` 3.314 gives a final 1.66 x 1.46 x 5.00 studs · `Tip` at { 0, 0, -2.5 }.

## Prompt (try 2, the approved one)
```
a crude old harpoon, a perfectly straight javelin-like weapon: one long perfectly straight thick shaft of pitch-black rusted iron, a rope-wrapped grip at one end in line with the shaft, and a simple barbed spear tip at the other end in line with the shaft, no bends, no hooks, no side parts, symmetrical, dark moody muted deep-sea game art, an extremely dark near-black charcoal and dark rusty brown-black body, absolutely no pink, no coral, no pastel, no cream, no bright orange, no grey and no pale blue. No glow at all, it is just dark rusty iron and dark rope. Stylized chunky low-poly game asset, bold simple shapes, a THICK shaft and a thick barbed tip, no thin parts, hard facets, flat painted texture, readable silhouette, lying perfectly horizontal like a straight line, centered, no text, no humans, no background.
```
Run with `segmentation: none`.

## Tries
| Try | Mesh / texture | Triangles | Verdict |
| ---: | :--- | ---: | :--- |
| 1 | `rbxassetid://135810302872809` / `rbxassetid://138101979060589` | 2036 | Rejected: the right look (rust-brown, rope grip, grey tip) but the grip bends 90 degrees, so it is an L, not a straight spear. Try 1 used the same words but asked for the long axis horizontal with the tip pointing to one side, without the straight-line wording. |
| 2 | `rbxassetid://70499932674546` / `rbxassetid://95695974404646` | 1194 | **Approved.** Straight dark rusted shaft, rope-wrapped grip, a flat pyramid head. The head is more of a mallet than a barbed tip. |

## Notes
- The tip points to local -Z, so `holdOffset` (the `Tip` attachment) is half the final length on -Z.
- The head is a wide pyramid, not a barb: it reads as crude, which suits level 1.
- Screenshots: see `docs/screens/AS-028/` (the lineup and a close-up).
