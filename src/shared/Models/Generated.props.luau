--!strict
-- The generated harpoons and rig props (AS-028). One entry per ID: the five `Harpoon_<level>` and the props the rig and
-- the map use. Empty until the first one is approved by the Studio generation loop (docs/art/props/<ID>.md has the
-- prompt, the tries and the verdict of each one).
local MeshLoader = require("./MeshLoader")

local manifest: { [string]: MeshLoader.Entry } = {}

return manifest
