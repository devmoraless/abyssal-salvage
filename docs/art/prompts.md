# Generation prompts

Run through the Studio MCP `generate_mesh` with `segmentation: none` and the triangle budget from `STYLE.md`
(plan.md, AI-generated models). At most 3 tries per model; a better prompt each time, never a looser style.

## Template
```
<SUBJECT>, very dark charcoal-navy body with rusty dark-brown details, <THICK_PARTS> thick and bold. Only <GLOW_PARTS>
are bright <GLOW> (#00E5C8), everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple
shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text,
no humans, no background.
```
Glow colors: base cyan `#00E5C8`; second accent violet `#9B5DE5` or gold `#FBBF24` only where noted.
Every row below fills `<SUBJECT>`, `<GLOW>` and `<GLOW_PARTS>`; name any part that must not turn into a hairline
(`<THICK_PARTS>`, for example a lure stalk or a harpoon shaft).

What the sample taught (AS-026, three tries): "dark body, single cyan glow" alone gave a bright blue body with orange
accents; asking for a lure gave a hairline wire and a narrow slab body. What worked was naming the thick parts, asking
for a wide round body, and the line "no thin parts". Reuse those words.

### The approved sample prompt, exact (`LanternFish`, try 3)
```
chunky deep-sea anglerfish, very wide round fat body seen from the side, dark charcoal-navy skin, big wide mouth with
thick blunt teeth, a THICK short curved stalk on the head ending in a LARGE round glowing cyan lantern bulb as big as
the eye, two large glowing cyan eyes, thick rusty dark-brown fins. Only the lantern bulb and the eyes are bright cyan
(#00E5C8), everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin
parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no background.
```
It was run with `segmentation: none`, `maxTriangles: 3000` and size 1.8 × 1.6 × 2.4. The same text is the `prompt`
field of the `LanternFish` entry in `src/shared/Models/Generated.luau` (line-wrapped here, one line there).

## Creatures (`kind = creature`; ID = species ID)
| ID | Rarity | Budget | SUBJECT | GLOW / GLOW_PARTS |
| :--- | :--- | ---: | :--- | :--- |
| `LanternFish` | Common | 3000 | see "The approved sample prompt, exact" above (approved, do not regenerate) | cyan / the lantern bulb and the eyes |
| `NeonRay` | Uncommon | 3000 | a wide manta ray with broad wing tips and a short thick tail | cyan / the edge of the wings |
| `SunkenRelic` | Rare | 5000 | a barnacle-covered ancient bronze diving helmet with a cracked visor | cyan / the visor crack and rivets |
| `AstralJelly` | Uncommon | 3000 | a jellyfish with a domed bell and eight short tentacles, star pattern on the bell | cyan / the star pattern |
| `SpectralSquid` | Rare | 5000 | a ghostly squid with a long mantle, two long feeding tentacles and large eyes | cyan / the eyes and mantle fins |
| `ReactorCore` | Epic | 5000 | a sunken ancient reactor sphere with cooling fins, pipes and a cracked containment ring | cyan with violet / the core and ring |
| `CrystalLeviathan` | Epic | 5000 | a serpentine sea leviathan whose back and head are covered in crystal shards | cyan with violet / the crystals |
| `ChronosAnomaly` | Mythic | 8000 | a floating clock-like anomaly: concentric broken rings and gears around a bright core | cyan with gold / the core and ring edges |
| `VoidDragon` | Singularity | 8000 | a huge abyssal dragon with a crown of horns, ribbed wings like fins and a long tail, the showpiece of the game | cyan and violet / the eyes, horns and wing ribs |

## Harpoons (`kind = harpoon`; ID = `Harpoon_<level>`; budget 2500; long axis along Z, tip toward −Z)
| ID | Name | SUBJECT | GLOW / GLOW_PARTS |
| :--- | :--- | :--- | :--- |
| `Harpoon_1` | Rusty Harpoon | a crude rusted iron harpoon with a wrapped rope grip and a simple barbed tip | none (no glow, rust only) |
| `Harpoon_2` | Titanium Harpoon | a clean titanium harpoon with a barbed tip and a reinforced grip | cyan / a thin line along the shaft |
| `Harpoon_3` | Bioluminescent Harpoon | a harpoon grown from a deep-sea creature: bone shaft, organic barbs | cyan / the barbs and shaft veins |
| `Harpoon_4` | Quantum Harpoon | a precision harpoon with floating split segments held by energy | cyan with violet / the gaps between segments |
| `Harpoon_5` | Void Harpoon | a black void harpoon with a jagged crown tip, wrapped in dark energy | violet and cyan / the tip and runes |

## Rig props (`kind = prop`; ID = MapLayout piece name; budget 6000)
| ID | SUBJECT | GLOW / GLOW_PARTS |
| :--- | :--- | :--- |
| `SellNPC` | a salvage trading stall: a stout trader in a brass diving suit behind a counter with a crate and a scale | cyan / the helmet window |
| `UpgradeNPC` | a salvage smithy stall: a smith in a diving suit with a heavy welding visor, an anvil and a hammer | cyan / the visor |
| `GlobalTotem` | a tall carved totem made of anchor chains and a glowing orb on top | cyan with gold / the orb |
| `MerchantBoat` | the ghost merchant's small boat: a hunched dark wooden hull with a crooked mast, a hanging lantern and a patched sail | cyan with violet / the lantern and the sail seams |
| `Crate` | a stacked salvage crate of dark wood with rusty metal corners and rope handles | none, or a thin cyan seam on one side |
| `Barrel` | a rusty iron barrel with rope bands and a barnacle crust, one band glowing | cyan / one band |
| `Crane` | a heavy dockside crane with a thick lattice arm, a chain and a hook, rusty dark metal | cyan / a small warning lamp at the arm tip |
| `LampPost` | a short thick dock lamp post of dark iron with a big rounded glass lantern on top | cyan / the lantern glass |

`MerchantBoat`, `Crate`, `Barrel`, `Crane` and `LampPost` are the extra props AS-028 lists for the map (TASKS.md,
AS-028). `MapLayout` does not name them yet: AS-028 aligns these IDs with whatever the map places.
