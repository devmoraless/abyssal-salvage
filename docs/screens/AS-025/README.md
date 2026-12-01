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

## Held in a hand (`harpoon-3-in-hand.jpg`, 1280 x 720)
Each level was put in the real character's Backpack on a Play server and equipped with `Humanoid:EquipTool`. All five equip (`RightGrip` on the right hand), and the tip (-Z of the Handle) points forward and about 22 degrees up, 2.8 to 3.1 studs from the hand and 2.8 to 3.6 studs in front of the root (dot with the character's forward 0.64 to 0.82). The picture is level 3: the grip is at the hand and the cyan tip leads. This was not checked before the first review of this PR, which said so as "not verified".

## The models were not in the game at all (found while checking the above)
`Assets.setProviders` was never called by anything: AS-024, AS-025 and AS-026 each left plugging in the providers to the next one, so every player would have seen `Assets`' plain boxes however many models exist. `src/server/Services/AssetsService.luau` (Priority -2) now plugs `Providers.build(...)` (generated meshes first, then these low-poly builders) in at server start, and `tests/modelproviders.spec.luau` tests the whole chain with the real manifests, including every mesh failing to load.

## What carrying a catch showed (`carried-void-dragon.jpg`, 1280 x 720)
With the chain plugged in, a catch was carried through the real `CarryCatch` path (nine fish seeded in a test profile, one per species; the seeding was a temporary edit of `Profile` in the Rojo-served checkout and is not in this branch). Measured on the server, the longest side of the carried model:

| Species (weight) | Before | After |
| :--- | ---: | ---: |
| NeonRay (40 kg) | 9.7 | 4.2 |
| SunkenRelic (90 kg) | 9.0 | 5.2 |
| AstralJelly (80 kg) | 8.5 | 4.1 |
| SpectralSquid (200 kg) | 18.0 | 6.4 |
| ReactorCore (300 kg) | 16.4 | 7.1 |
| CrystalLeviathan (900 kg) | 28.4 | 9.0 |
| ChronosAnomaly (1,800 kg) | 27.4 | 10.5 |
| VoidDragon (3,500 kg) | **51.7** | **13.8** |
| LanternFish (8 kg) | 4.3 | 2.6 |

The cause: `ShowcaseService` scales a creature again by its weight (`Showcase.scale`, x0.5 to x6) on top of the size the model already had, and the hold point at the top of the model made a big creature hang below the hand (the dragon's centre 21 studs under the player). Recalibrated in this branch: the base size of a creature (generated and low-poly) is `Creatures.SIZE`, chosen so that at the species' average weight it is the size STYLE.md asks for, and the hold point is the middle of the model; `docs/art/STYLE.md` and the eight `docs/art/creatures/*.md` say so. The picture is the dragon after the fix: the generated mesh, 13.8 studs, in front of the player.

## Not covered
- These are crude batons made of Parts: the head of every level is a block with small barbs and reads more like a club than a harpoon head, and levels 1 and 2 are the least distinct from each other. I judged them from this one image; `design-critic` does not apply (no UI).
- The swing and the fishing animation of a harpoon were not checked, and nothing equips a harpoon from `Assets` yet (`grep Assets.harpoon src` finds no caller), so the generated harpoons (the Harpoon_5 mesh is upright, see AS-028) are plugged in but unused.
- The three biggest creatures (VoidDragon, ChronosAnomaly, CrystalLeviathan) still dip 1 to 3 studs below the deck surface in front of the player, because `ShowcaseService` holds the centre of the model 1 stud above the root; they do not collide. Raising the hold is a decision for the carry code, not for the model files.
- The pedestals scale the same way (`Showcase.scale` on a 5 x 3 x 5 stud pedestal): a heavy catch is far bigger than its pedestal. Not measured here.
- The low-poly creatures were not carried in Studio (every species has a generated mesh that wins); they were tested only through the chain in Lune with every mesh failing.
- No close-up of each harpoon level was taken.

## A race the plug-in introduced (found by the second review, then checked in Studio)
The first load of a generated mesh yields inside `Assets.creature`, and `ShowcaseService.attach` did not expect that: two carries in a row (inside the rate limit), or a respawn and a carry, both passed `clearVisual` before either finished, both welded a model to the character, and the first could never be removed. Each attach now takes a ticket (`Showcase.newTickets`, pure, tested in Lune) before it yields and keeps its model only if the ticket is still the latest afterwards and the player, their character and their root are still the same; stopping cancels what is in flight and a player who leaves is forgotten. In Studio, on a fresh Play server with species whose meshes had never loaded: carrying the VoidDragon and stopping at once left **0** carried models; carrying the ChronosAnomaly and the CrystalLeviathan back to back left **exactly 1** (the last one) and 1 weld to the root.
