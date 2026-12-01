--!strict
-- The two model providers `Assets` takes (plan.md, "Map and models"), made from the pieces AS-024 to AS-028 delivered. Pure:
-- the engine pieces are injected, so Lune builds the whole chain with the real Instances of @lune/roblox and a fake
-- AssetService.
--
--   local built = Providers.build({
--       env = { Instance, Vector3, CFrame, Color3, Enum },   -- the low-poly builders need all five
--       assetService = game:GetService("AssetService"),      -- the generated meshes load through :CreateMeshPartAsync
--       container = ReplicatedStorage.Shared.Models,         -- where Generated and Generated.<group> live
--       requireFn = require,
--       warn = warn,                                         -- optional
--       spawn = task.spawn,                                  -- optional: a generated mesh loads in its own thread
--   })
--   Assets.setProviders(built.generated, built.lowPoly)      -- AssetsService does exactly this at server start
--
-- `generated` builds an approved AI mesh (MeshLoader) and returns nil when there is none or it cannot load; `lowPoly` builds
-- a model out of Parts (Creatures, Harpoons); after both, `Assets` falls back to its own placeholder, so the game stays
-- playable when any asset is missing. `problems` lists the manifests that could not be read or defined an id twice.
local MeshLoader = require("./MeshLoader")
local Creatures = require("./Creatures")
local Harpoons = require("./Harpoons")

export type Provider = {
	creature: (speciesId: any) -> any?,
	harpoon: (level: any) -> any?,
}
export type Built = { generated: Provider, lowPoly: Provider, problems: { string } }

local Providers = {}

function Providers.build(deps: {
	env: any,
	assetService: any,
	container: any,
	requireFn: (any) -> any,
	warn: ((message: string) -> ())?,
	spawn: ((any, ...any) -> ())?,
}): Built
	local manifest, problems = MeshLoader.collect(deps.container, deps.requireFn)
	local loader = MeshLoader.new({
		env = { Instance = deps.env.Instance, Vector3 = deps.env.Vector3 },
		assetService = deps.assetService,
		manifest = manifest,
		warn = deps.warn,
		spawn = deps.spawn,
	})
	local lowCreatures = Creatures.new({ env = deps.env })
	local lowHarpoons = Harpoons.new({ env = deps.env })
	return {
		generated = {
			creature = loader.creature,
			harpoon = loader.harpoon,
		},
		lowPoly = {
			creature = lowCreatures.creature,
			harpoon = lowHarpoons.harpoon,
		},
		problems = problems,
	}
end

return Providers
