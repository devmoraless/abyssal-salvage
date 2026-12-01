--!strict
-- Plugs the model providers into Assets at server start (plan.md, "Map and models"): the approved AI meshes of
-- `src/shared/Models/Generated*.luau` first, the low-poly builders of AS-024 and AS-025 after, and Assets' own placeholder
-- last. Thin glue over the pure src/shared/Models/Providers, whose chain is tested in Lune; this file only gives it the
-- engine: AssetService, the Models folder, `require`, `warn` and `task.spawn`.
--
-- Without this nothing ever calls `Assets.setProviders`, so every player would see Assets' plain boxes however many models
-- exist. Priority -2: before MapService (-1) and every service that asks Assets for a creature, a harpoon or the map.
local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assets = require(Shared:WaitForChild("Assets"))
local Providers = require(Shared:WaitForChild("Models"):WaitForChild("Providers"))

local AssetsService = {}
AssetsService.Priority = -2

function AssetsService.Init(_deps: any)
	local built = Providers.build({
		env = { Instance = Instance, Vector3 = Vector3, CFrame = CFrame, Color3 = Color3, Enum = Enum },
		assetService = AssetService,
		container = Shared:WaitForChild("Models"),
		requireFn = require,
		warn = warn,
		spawn = task.spawn,
	})
	-- A manifest that cannot be read, or an id defined twice: the rest still works, but someone should look.
	for _, problem in built.problems do
		warn("[AssetsService] " .. problem)
	end
	Assets.setProviders(built.generated, built.lowPoly)
end

return AssetsService
