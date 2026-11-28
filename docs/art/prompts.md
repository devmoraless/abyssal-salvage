# Generation prompts

Run through the Studio MCP `generate_mesh` with `segmentation: none` and the triangle budget from `STYLE.md`
(plan.md, AI-generated models). At most 3 tries per model; a better prompt each time, never a looser style.

## Template
```
<SUBJECT>. Stylized chunky low-poly game asset, deep-sea salvage theme, dark desaturated body (navy, slate, rust),
single bioluminescent glow in <GLOW> on <GLOW_PARTS> only, hard facets, flat painted texture with one soft glow
gradient, readable silhouette, front-facing, centered, no text, no humans, no background.
```
Glow colors: base cyan `#00E5C8`; second accent violet `#9B5DE5` or gold `#FBBF24` only where noted.

## Creatures (`kind = creature`; ID = species ID)
| ID | Rarity | Budget | SUBJECT | GLOW / GLOW_PARTS |
| :--- | :--- | ---: | :--- | :--- |
| `LanternFish` | Common | 3000 | a plump anglerfish with a lantern lure on a short stalk, small fins | cyan / the lure and the eyes |
| `NeonRay` | Uncommon | 3000 | a wide manta ray with long trailing wing tips and a thin tail | cyan / the edge of the wings |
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
| `SellNPC` | a stout salvage trader in a brass diving suit with a crate and a scale | cyan / the helmet window |
| `UpgradeNPC` | a salvage smith in a diving suit with a heavy welding visor and a hammer | cyan / the visor |
| `GlobalTotem` | a tall carved totem made of anchor chains and a glowing orb on top | cyan with gold / the orb |
