# AS-025 · the five low-poly harpoons seen from Studio play mode

`five-side-by-side.jpg` (1280 x 720): the five builders of `src/shared/Models/Harpoons/` made by the real module in a Play session and photographed side by side, level 1 at the top to level 5 at the bottom, every tip toward the right (the harpoons are 5 studs long; the camera is mirrored, so the tip, which is toward -Z, shows on the right).

| Level | Name | What shows | Parts | Neon parts | Glow colors |
| ---: | :--- | :--- | ---: | ---: | :--- |
| 1 | rust | a rust shaft with three rope wraps and a plain steel head with two small barbs | 7 | 0 | none |
| 2 | titanium | a steel shaft with three bands and a pommel and one thin cyan line along it | 9 | 1 | cyan |
| 3 | bioluminescent | a dark shaft with a glowing crystal head, two glowing fangs and a vein of light | 11 | 4 | cyan |
| 4 | quantum | a core rod with five steel segments floating apart, cyan and violet sparks in the gaps | 13 | 6 | cyan, violet |
| 5 | void | a black shaft, a crown of five glowing violet prongs, two violet runes and a cyan spark | 15 | 8 | violet, cyan |

The counts are asserted by `tests/harpoonmodels.spec.luau` (each level has more parts and more glowing parts than the one before, and level 1 does not glow at all).

## How it was taken
- Each harpoon is built with `Harpoons.new({ env })`, turned to lie along X and held in the air (anchored only for the display; the builders leave every part unanchored and welded to the Handle). The interface was hidden and the place's own `Baseplate` destroyed in that Play session only; the 1280 x 720 viewport is Studio's device emulator.
- Studio's world streams: the row was shown by pointing the player's `ReplicationFocus` at it.

## What the screenshot found
The first version drew the Handle as a cylinder turned 90 degrees. A `Tool` is held by the orientation of its Handle and an `Attachment` is in the space of its part, so the `Tip` pointed sideways off the shaft and the harpoon would have been held crooked. The Lune test had compared the local position as if it were in tool space, so it passed. The test now checks the world position of the Tip and that the Handle is not rotated, it failed on the old code, and the Handle is now an unrotated block along Z (the rings stay cylinders).

## Not covered
- These are crude batons made of Parts: the head of every level is a block with small barbs and reads more like a club than a harpoon head, and levels 1 and 2 are the least distinct from each other. I judged them from this one image; `design-critic` does not apply (no UI).
- Nobody held one: how a player's hand grips the Handle, the `Tool.Grip` and the swing were not checked in Studio.
- No close-up of each level was taken.
- Nothing in the game creates `Assets` yet, so no player sees these harpoons until `Assets.new({ lowPoly = ... })` is wired; the builders are the `harpoon` half of that provider (`Creatures` from AS-024 is the other half).
