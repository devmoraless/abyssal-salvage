--!strict
-- The generated creatures other than the LanternFish sample (AS-026 keeps that one in Generated.luau). One entry per
-- species ID, made by the Studio generation loop of AS-027 (docs/art/creatures/<ID>.md has the tries and the verdict of
-- each one; docs/screens/AS-027/ has the lineup and a close-up each).
--
-- Every `maxTriangles` is the budget asked from generate_mesh (STYLE.md: 3000 Common/Uncommon, 5000 Rare/Epic, 8000
-- Mythic/Singularity); the count the generator really produced was measured and is in each .md file, always under it.
-- `baseScale` brings the raw mesh (1.4 to 2.5 studs, measured in Studio) to the base size of `Creatures.SIZE`, the same as
-- the low-poly builder of that species: 2.15 studs for the NeonRay and the AstralJelly, 2.3 for the SunkenRelic, 2.5 for the
-- SpectralSquid, 2.6 for the ReactorCore, 2.85 for the CrystalLeviathan, 3.05 for the ChronosAnomaly and 3.75 for the
-- VoidDragon. That is the size BEFORE the weight scaling of Showcase.scale (ShowcaseService and the pedestals scale a
-- creature again by its weight, from x0.5 to x6); at the species' average weight the creature in a player's arms is the
-- size docs/art/STYLE.md asks for, 4 to 14 studs. The first calibration took STYLE.md's sizes as the base and the creature
-- came out four times too big once carried (a VoidDragon 52 studs long): seen in Studio when AS-025 plugged this in.
-- `holdOffset` is {0, 0, 0}: held by the middle of the model, where ShowcaseService puts it in front of the chest (at the
-- top, the first guess, a big creature hung below the hand and sank through the deck).
local MeshLoader = require("./MeshLoader")

local manifest: { [string]: MeshLoader.Entry } = {
	NeonRay = {
		kind = "creature",
		meshId = "rbxassetid://124934990238381",
		textureId = "rbxassetid://97973406462288",
		prompt = "a deep-sea manta ray with a pitch-black matte body and deep black wings, broad wing tips and a short THICK stubby tail, night-time black silhouette, dark moody muted deep-sea game art, absolutely no grey, no white, no lavender, no tan, no brown patches and no pale colors. Only a thin glowing line along the edge of the wings and the two small eyes are bright glowing cyan (#00E5C8), everything else is black and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, seen from above and in front, centered, no text, no humans, no background.",
		maxTriangles = 3000,
		baseScale = 0.768,
		holdOffset = { 0, 0, 0 },
		generatedAt = "2026-11-30",
		status = "approved",
	},
	SunkenRelic = {
		kind = "creature",
		meshId = "rbxassetid://103123122488897",
		textureId = "rbxassetid://122959016319844",
		prompt = "a heavy old deep-sea diving helmet made entirely of pitch-black matte iron with a thick black collar, a round porthole visor of dark glass with a big crack across it that glows bright cyan from inside, and thick black rivets, night-time black silhouette, dark moody muted deep-sea game art, absolutely no cream, no bone, no brass, no copper, no orange, no tan, no grey, no pastel and no pale blue glass. Only the glowing crack of the visor and a few rivets are bright glowing cyan (#00E5C8), everything else is black and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.",
		maxTriangles = 5000,
		baseScale = 1.278,
		holdOffset = { 0, 0, 0 },
		generatedAt = "2026-11-30",
		status = "approved",
	},
	AstralJelly = {
		kind = "creature",
		meshId = "rbxassetid://80292270714735",
		textureId = "rbxassetid://107823912908158",
		prompt = "a deep-sea jellyfish with a wide domed bell and eight short thick tentacles, an extremely dark near-black charcoal navy body with dark brown details only, absolutely no pink, no coral, no orange and no pale blue. Only a bold star pattern on the bell and the tips of the tentacles are bright glowing cyan (#00E5C8), everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.",
		maxTriangles = 3000,
		baseScale = 1.075,
		holdOffset = { 0, 0, 0 },
		generatedAt = "2026-11-30",
		status = "approved",
	},
	SpectralSquid = {
		kind = "creature",
		meshId = "rbxassetid://132130619067871",
		textureId = "rbxassetid://124693805626679",
		prompt = "a ghostly deep-sea squid with a long thick mantle, two thick feeding tentacles, eight short thick arms and two large eyes, an extremely dark near-black charcoal navy body with dark brown details only, absolutely no pink, no coral, no orange and no pale blue. Only the two large eyes and the fins of the mantle are bright glowing cyan (#00E5C8), everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.",
		maxTriangles = 5000,
		baseScale = 1.786,
		holdOffset = { 0, 0, 0 },
		generatedAt = "2026-11-30",
		status = "approved",
	},
	ReactorCore = {
		kind = "creature",
		meshId = "rbxassetid://108962394743438",
		textureId = "rbxassetid://118784835328935",
		prompt = "a sunken ancient reactor sphere with thick cooling fins, thick pipes and a cracked containment ring around its middle, very dark charcoal-navy body with rusty dark-brown details, the sphere, the fins, the pipes and the ring thick and bold. Only the glowing core seen through the cracks and the edge of the ring are bright cyan (#00E5C8), with a few violet (#9B5DE5) accents, everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.",
		maxTriangles = 5000,
		baseScale = 1.3,
		holdOffset = { 0, 0, 0 },
		generatedAt = "2026-11-30",
		status = "approved",
	},
	CrystalLeviathan = {
		kind = "creature",
		meshId = "rbxassetid://107889965170037",
		textureId = "rbxassetid://109428653487074",
		prompt = "the head and thick neck of a menacing armored deep-sea serpent rising upright, with a tall crown of at least five big thick glowing crystal shards of different heights standing up from its head and neck like a mohawk, plus a cluster of smaller crystals on each shoulder, an extremely dark near-black charcoal body and belly, dark moody muted deep-sea game art, absolutely no white, no pastel, no lilac, no pink, no coral and no light blue skin. Only the many crystal shards and the two eyes are bright glowing cyan (#00E5C8), with two violet (#9B5DE5) shards, everything else is black and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.",
		maxTriangles = 5000,
		baseScale = 1.411,
		holdOffset = { 0, 0, 0 },
		generatedAt = "2026-11-30",
		status = "approved",
	},
	ChronosAnomaly = {
		kind = "creature",
		meshId = "rbxassetid://103098185305472",
		textureId = "rbxassetid://79701341360139",
		prompt = "a floating clock-like anomaly made of three thick concentric broken rings and big thick gears around a bright round core, very dark charcoal-navy body with rusty dark-brown details, the rings, the gears and the core thick and bold. Only the core and the edges of the rings are bright cyan (#00E5C8), with gold (#FBBF24) edges on the rings, everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.",
		maxTriangles = 8000,
		baseScale = 1.386,
		holdOffset = { 0, 0, 0 },
		generatedAt = "2026-11-30",
		status = "approved",
	},
	VoidDragon = {
		kind = "creature",
		meshId = "rbxassetid://95668194294234",
		textureId = "rbxassetid://121376003747030",
		prompt = "a huge abyssal dragon, the showpiece, with a crown of thick curved horns, two wide ribbed fin-like wings and a thick long tail, very dark charcoal-navy body with rusty dark-brown details, the horns, the wing ribs, the legs and the tail thick and bold. Only the eyes, the tips of the horns and the ribs of the wings are bright glowing, cyan (#00E5C8) and violet (#9B5DE5), everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no humans, no background.",
		maxTriangles = 8000,
		baseScale = 1.488,
		holdOffset = { 0, 0, 0 },
		generatedAt = "2026-11-30",
		status = "approved",
	},
}

return manifest
