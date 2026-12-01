--!strict
-- Manifest of AI-generated models (plan.md, AI-generated models). Text only: the meshes live on the Roblox account that
-- ran Studio and are rebuilt from `meshId` + `textureId`. The loader (MeshLoader) reads this file plus every
-- `Generated.<group>.luau` beside it, and loads only `approved` entries. Group files (AS-027 creatures, AS-028
-- harpoons, AS-025 props) hold their own entries, so each task edits a different file; this one holds the sample.
local MeshLoader = require("./MeshLoader")

local manifest: { [string]: MeshLoader.Entry } = {
	-- The sample that proves the pipeline (AS-026): attempt 3 of 3. Attempts 1 and 2 were rejected for breaking
	-- STYLE.md (bright blue body with orange accents; then a slab body with a hairline lure).
	LanternFish = {
		kind = "creature",
		meshId = "rbxassetid://139099900400873",
		textureId = "rbxassetid://123670082422817",
		prompt = "chunky deep-sea anglerfish, very wide round fat body seen from the side, dark charcoal-navy skin, big wide mouth with thick blunt teeth, a THICK short curved stalk on the head ending in a LARGE round glowing cyan lantern bulb as big as the eye, two large glowing cyan eyes, thick rusty dark-brown fins. Only the lantern bulb and the eyes are bright cyan (#00E5C8), everything else is dark and desaturated. Stylized chunky low-poly game asset, bold simple shapes, no thin parts, hard facets, flat painted texture, readable silhouette, facing forward, centered, no text, no background.",
		maxTriangles = 3000, -- requested from generate_mesh; the generated count was not measured
		baseScale = 1.235, -- raw mesh 1.62 studs: x1.235 is the 2 studs of Creatures.SIZE, before the weight scaling of Showcase.scale
		holdOffset = { 0, 0, 0 }, -- held by the middle of the model (see Generated.creatures.luau)
		generatedAt = "2026-11-28",
		status = "approved",
	},
}

return manifest
