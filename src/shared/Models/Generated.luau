--!strict
-- Manifest of AI-generated models (plan.md, AI-generated models). Text only: the meshes live on the Roblox account that
-- ran Studio and are rebuilt from `meshId` + `textureId`. The loader (MeshLoader) reads this file plus every
-- `Generated.<group>.luau` beside it, and loads only `approved` entries. Group files (AS-027 creatures, AS-028
-- harpoons, AS-025 props) hold their own entries, so each task edits a different file; this one holds the sample.
local MeshLoader = require("./MeshLoader")

local manifest: { [string]: MeshLoader.Entry } = {
	-- Sample entry (the LanternFish) is added by the generation step, after Studio produced and approved its IDs.
}

return manifest
