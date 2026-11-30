# Art direction: Abyssal Salvage

One look for every generated model (creatures, harpoons, rig props). Every prompt in `prompts.md` starts from this file.
A model that does not match it is `rejected`, not patched.

## The look
- **Deep sea, salvage tech.** Dark, desaturated bodies (navy, slate, rust, bone) so the glow reads as the only light
  source. Think old diving gear and sunken machines, not cartoon fish.
- **Bioluminescent accents.** Each model has one glow color used on at most 15 % of its surface: eyes, fins, seams,
  runes. The base accent is Theme cyan `#00E5C8`. Rarer species add a second accent from the mutation colors
  (cyan `#00F5D4`, violet `#9B5DE5`, gold `#FBBF24`) so a mutation highlight still stands out and never clashes.
- **Chunky low-poly stylization.** Big simple shapes, hard facets, few small details. Smooth shading is fine, noisy
  texture is not: a flat painted texture with one gradient glow.
- **Rarity is read from the silhouette first.** Common = one compact shape. Epic and above = a distinctive outline
  (extra fins, crown, tentacles, ring). The VoidDragon is the showpiece: the most complex silhouette and the only model
  with two glow colors.

## Readability (phone first)
- The silhouette must be recognizable as a flat dark shape at 64 px high (a catch card on a 390×844 phone).
- No thin parts under 0.15 studs at final scale: they vanish and shimmer on mobile.
- Front-facing pose, mouth or head toward −Z, mesh centered so its center is the PrimaryPart pivot.
- No text, logos, human figures or real-brand marks in any model.

## Triangle budgets (`maxTriangles` in the manifest)
| Kind | Budget | Notes |
| :--- | ---: | :--- |
| Creature, Common/Uncommon | 3 000 | spawned often, many at once |
| Creature, Rare/Epic | 5 000 | |
| Creature, Mythic/Singularity | 8 000 | one per catch carried, never in crowds |
| Harpoon | 2 500 | held by every player |
| Rig prop | 6 000 | built once per server |

## Scale (`baseScale`)
Generated meshes come out about 1–2 studs. `baseScale` brings them to the in-game size, from the average weight on a log
scale like `Assets` placeholders: about 3 studs for a LanternFish up to about 14 for the VoidDragon. Harpoons end near
5 studs long. Record the real number after checking the model next to the other approved ones.

## Approval checklist (the `design-critic` and the agent both check it)
1. Dark body, one clear glow, no more than two glow colors.
2. Silhouette readable at phone size and distinct from every other approved species.
3. Rarer species look more impressive than commoner ones.
4. Triangle count at or under budget.
5. Looks like the same family as the other approved models next to it.

## Sample
The LanternFish (Common, zone 1) is the sample: it proves the pipeline end to end. Screenshots live in
`docs/screens/AS-026/`; its manifest entry is the first `approved` one in `src/shared/Models/Generated.luau`.
