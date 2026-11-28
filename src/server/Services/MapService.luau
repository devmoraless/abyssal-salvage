--!strict
-- Builds Workspace/Map and the Terrain ocean from src/shared/MapLayout when the server starts (Priority -1: before
-- every service that looks for the rig, the pedestals or the fishing zones). Thin glue: the layout is data tested in
-- Lune, and the builder (MapLayout/Build) is pure. The map is code, never a hand-built Studio file; a hand-made piece
-- already in Workspace.Map is kept, not replaced.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local MapLayout = require(Shared:WaitForChild("MapLayout"))
local Build = require(Shared:WaitForChild("MapLayout"):WaitForChild("Build"))
local Theme = require(Shared:WaitForChild("Theme"))

local MapService = {}
MapService.Priority = -1

-- The sea: one block of Terrain water whose top face is the layout's sea level, around and under the rig.
local function fillOcean()
	local ocean = MapLayout.ocean
	Workspace.Terrain:FillBlock(
		CFrame.new(ocean.center.x, ocean.center.y, ocean.center.z),
		Vector3.new(ocean.size.x, ocean.size.y, ocean.size.z),
		Enum.Material.Water
	)
end

function MapService.Init(_deps: any)
	Build.build({
		env = { Instance = Instance, Vector3 = Vector3, CFrame = CFrame, UDim2 = UDim2 },
		theme = Theme,
		workspace = Workspace,
	}, MapLayout)
	fillOcean()
end

return MapService
