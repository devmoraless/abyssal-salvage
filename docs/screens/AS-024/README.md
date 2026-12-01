# AS-024 · the nine low-poly creatures seen from Studio play mode

The sheet of all nine fallback builders (`src/shared/Models/Creatures/`), built by the real module in a Play session and photographed at 1280 x 720 (Studio's device emulator, a custom desktop device with "actual resolution" scaling).

| File | Left to right (the camera looks toward +Z, so the row is mirrored) | Size |
| :--- | :--- | :--- |
| `sheet-1-fish-ray-relic-jelly.jpg` | SpectralSquid (at the left edge), AstralJelly, SunkenRelic, NeonRay, LanternFish | 1280 x 720 |
| `sheet-2-squid-reactor-leviathan.jpg` | ChronosAnomaly (left edge), CrystalLeviathan, ReactorCore, SpectralSquid, AstralJelly, SunkenRelic (right edge) | 1280 x 720 |
| `sheet-3-chronos-dragon.jpg` | VoidDragon, ChronosAnomaly, CrystalLeviathan, ReactorCore, SpectralSquid | 1280 x 720 |

## What the numbers are (measured by `tests/creaturemodels.spec.luau`, not by eye)
| Species | Rarity | Longest side (studs) | Parts (budget) | Glow colors |
| :--- | :--- | ---: | ---: | :--- |
| LanternFish | Common | 3 | 8 (12) | cyan |
| NeonRay | Uncommon | 4.2 | 8 (12) | cyan |
| AstralJelly | Uncommon | 4.5 | 11 (12) | cyan |
| SunkenRelic | Rare | 5 | 9 (20) | cyan |
| SpectralSquid | Rare | 6.5 | 16 (20) | cyan |
| ReactorCore | Epic | 7 | 18 (20) | cyan, violet |
| CrystalLeviathan | Epic | 9 | 13 (20) | cyan, violet |
| ChronosAnomaly | Mythic | 10.5 | 22 (32) | cyan, gold |
| VoidDragon | Singularity | 14 | 22 (32) | cyan, violet |

## How they were taken
- Each model is built with `Creatures.new({ env })`, anchored only for the display (the builders themselves leave every part unanchored and welded to the Body, so a carried model moves as one piece), turned 35 degrees about Y and placed in a row at the same height; the camera looks down at about 10 degrees, the way the game's camera sees a catch.
- The place's own `Baseplate` was destroyed in that Play session only and the interface was hidden.
- Studio's world streams: the row was shown by pointing the player's `ReplicationFocus` at it.

## What changed because of the screenshots
The first version had straight blocks for wings and fins: the NeonRay read as a drone (two rods in a cross), the VoidDragon as an insect with two planks, and the ReactorCore as a flying saucer because its glowing ring was a solid disc that hid the sphere. They were redrawn: the manta and the dragon got swept delta wings (a `Wedge` lying flat), the squid glowing wedge fins, and the reactor a ring of six broken segments with three glowing studs so the core shows. The Lune tests were green before and after: they check structure, size, colors and glow, not how it looks; the look is what these captures are for.

## Not covered
- The silhouettes are crude on purpose (a fallback made of Parts); next to the generated meshes of AS-027 they are far simpler. I judged them myself from these captures: `design-critic` does not apply (no UI) and nobody else has looked.
- The carry pose and each model's real size in the map and in a player's arms were not checked in Studio; `HoldPoint` is at the top of the model, as the generated ones.
- A close-up per species was not taken; the three group shots are all there is. The LanternFish and the SpectralSquid are the hardest to read at this distance.
- Nothing in the game creates `Assets` yet, so no player sees these models until that is wired (`Assets.new({ lowPoly = ... })`); the builders are the `creature` half of that provider.
