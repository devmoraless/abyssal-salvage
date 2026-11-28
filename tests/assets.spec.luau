--!strict
local roblox = require("@lune/roblox")
local Assets = require("../src/shared/Assets")

local Instance = roblox.Instance
local env = {
	Instance = Instance,
	Vector3 = roblox.Vector3,
	CFrame = roblox.CFrame,
	UDim2 = roblox.UDim2,
}
-- Distinct colors so a test can tell which Theme token a placeholder used.
local theme = {
	color = {
		bg = roblox.Color3.fromRGB(1, 2, 3),
		surface = roblox.Color3.fromRGB(10, 20, 30),
		text = roblox.Color3.fromRGB(100, 110, 120),
		accent = roblox.Color3.fromRGB(200, 150, 50),
	},
}

local function make(className: string, name: string, parent: any?): any
	local inst = Instance.new(className)
	inst.Name = name
	inst.Parent = parent
	return inst
end

local function newAssetsRoot(): any
	local root = make("Folder", "Assets")
	make("Folder", "Creatures", root)
	make("Folder", "Harpoons", root)
	return root
end

local function newModel(name: string, marker: string): any
	local model = make("Model", name)
	local part = make("Part", "Body", model)
	model.PrimaryPart = part
	make("Attachment", "HoldPoint", part)
	model:SetAttribute("Source", marker)
	return model
end

local function childrenNamed(parent: any, name: string): number
	local n = 0
	for _, c in parent:GetChildren() do
		if c.Name == name then
			n += 1
		end
	end
	return n
end

local function newWorkspace(): any
	return make("Folder", "Workspace")
end

return {
	returns_the_real_model_when_it_exists = function()
		local root = newAssetsRoot()
		local real = newModel("LanternFish", "real")
		real.Parent = root.Creatures
		local tool = make("Tool", "Harpoon_2", root.Harpoons)
		tool:SetAttribute("Source", "real")
		local assets = Assets.new({ env = env, theme = theme, assetsRoot = root, workspace = newWorkspace() })

		local fish = assets.creature("LanternFish")
		assert(fish:GetAttribute("Source") == "real", "the hand-made model wins")
		assert(fish ~= real, "it must be a clone, never the shared original")
		assert(fish.Parent == nil, "the caller parents the clone")
		local harpoon = assets.harpoon(2)
		assert(harpoon:GetAttribute("Source") == "real" and harpoon ~= tool, "same for harpoons")
	end,

	prefers_the_generated_mesh_then_the_low_poly_model = function()
		local calls: { string } = {}
		local generatedHas = true
		local assets = Assets.new({
			env = env,
			theme = theme,
			assetsRoot = newAssetsRoot(),
			workspace = newWorkspace(),
			generated = {
				creature = function(id: string)
					table.insert(calls, "generated:" .. id)
					return if generatedHas then newModel(id, "generated") else nil
				end,
			},
			lowPoly = {
				creature = function(id: string)
					table.insert(calls, "lowpoly:" .. id)
					return newModel(id, "lowpoly")
				end,
				harpoon = function(level: number)
					table.insert(calls, "lowpoly-harpoon:" .. level)
					local tool = make("Tool", "Harpoon_" .. level)
					tool:SetAttribute("Source", "lowpoly")
					return tool
				end,
			},
		})
		assert(assets.creature("NeonRay"):GetAttribute("Source") == "generated", "generated mesh comes first")
		assert(
			table.concat(calls, ",") == "generated:NeonRay",
			"low-poly is not even built: " .. table.concat(calls, ",")
		)
		generatedHas = false
		calls = {}
		assert(assets.creature("NeonRay"):GetAttribute("Source") == "lowpoly", "then the low-poly builder")
		assert(table.concat(calls, ",") == "generated:NeonRay,lowpoly:NeonRay", table.concat(calls, ","))
		assert(assets.harpoon(3):GetAttribute("Source") == "lowpoly", "harpoons fall back to low-poly too")
	end,

	builds_a_placeholder_with_holdpoint_when_missing = function()
		local assets = Assets.new({ env = env, theme = theme, assetsRoot = nil, workspace = newWorkspace() })

		local fish = assets.creature("VoidDragon")
		assert(fish:IsA("Model") and fish.PrimaryPart ~= nil, "placeholder is a Model with a PrimaryPart")
		assert(fish.PrimaryPart:FindFirstChild("HoldPoint") ~= nil, "it has the HoldPoint attachment")
		local gui = fish.PrimaryPart:FindFirstChildOfClass("BillboardGui")
		assert(gui ~= nil, "a BillboardGui names it")
		local label = gui:FindFirstChildOfClass("TextLabel")
		assert(
			label ~= nil and string.find(label.Text, "Void Dragon", 1, true) ~= nil,
			"the label shows the species name"
		)
		assert(fish.PrimaryPart.Color == theme.color.accent, "placeholder colors come from Theme")
		local small = assets.creature("LanternFish").PrimaryPart.Size
		local big = assets.creature("VoidDragon").PrimaryPart.Size
		assert(big.X > small.X, "bigger species get a bigger placeholder")

		local unknown = assets.creature("NotASpecies")
		assert(unknown.PrimaryPart ~= nil, "an unknown id still gives a usable placeholder")

		local harpoon = assets.harpoon(4)
		assert(harpoon:IsA("Tool"), "placeholder harpoon is a Tool")
		local handle = harpoon:FindFirstChild("Handle")
		assert(handle ~= nil and handle:FindFirstChild("Tip") ~= nil, "Handle with a Tip attachment")
	end,

	builds_missing_zones_with_their_depth_tier = function()
		local workspace = newWorkspace()
		local assets = Assets.new({ env = env, theme = theme, assetsRoot = nil, workspace = workspace })
		local map = assets.map()
		assert(map.Parent == workspace and map.Name == "Map", "the map is Workspace.Map")
		local zones = map:FindFirstChild("FishingZones")
		assert(zones ~= nil, "FishingZones exists")
		local want = { Arrecife = 1, ZonaCrepuscular = 2, Abismo = 3 }
		for name, tier in want do
			local zone = zones:FindFirstChild(name)
			assert(zone ~= nil, "missing zone " .. name)
			assert(zone:GetAttribute("DepthTier") == tier, name .. " DepthTier")
			assert(zone.CanCollide == false and zone.CanQuery == true, name .. " must be queryable but not solid")
		end
		local rig = map:FindFirstChild("CentralRig")
		assert(rig ~= nil, "CentralRig exists")
		for _, piece in { "SellNPC", "UpgradeNPC", "GhostMerchantSpawn", "GlobalTotem", "ServerLeaderboard" } do
			assert(rig:FindFirstChild(piece) ~= nil, "CentralRig." .. piece)
		end
		assert(rig:FindFirstChild("SellNPC"):FindFirstChildOfClass("ProximityPrompt") ~= nil, "SellNPC has a prompt")
		assert(rig:FindFirstChild("GlobalTotem"):FindFirstChildOfClass("ProximityPrompt") ~= nil, "totem has a prompt")
		local pedestals = map:FindFirstChild("DisplayPedestals")
		assert(pedestals ~= nil and #pedestals:GetChildren() == 12, "12 pedestals")
		for i = 1, 12 do
			assert(pedestals:FindFirstChild("Pedestal_" .. i) ~= nil, "Pedestal_" .. i)
		end
	end,

	never_duplicates_an_existing_map_piece = function()
		local workspace = newWorkspace()
		local map = make("Folder", "Map", workspace)
		local rig = make("Model", "CentralRig", map)
		local sell = make("Model", "SellNPC", rig)
		sell:SetAttribute("Source", "hand-made")
		local pedestals = make("Folder", "DisplayPedestals", map)
		local first = make("Part", "Pedestal_1", pedestals)
		first:SetAttribute("Source", "hand-made")
		local assets = Assets.new({ env = env, theme = theme, assetsRoot = nil, workspace = workspace })

		local result = assets.map()
		local again = assets.map()
		assert(result == map and again == map, "the existing Map is reused, never replaced")
		assert(childrenNamed(workspace, "Map") == 1, "one Map")
		assert(childrenNamed(map, "CentralRig") == 1 and map:FindFirstChild("CentralRig") == rig, "one CentralRig")
		assert(childrenNamed(rig, "SellNPC") == 1 and rig:FindFirstChild("SellNPC") == sell, "hand-made SellNPC kept")
		assert(sell:GetAttribute("Source") == "hand-made", "and untouched")
		assert(rig:FindFirstChild("UpgradeNPC") ~= nil, "only the missing pieces are built")
		assert(#pedestals:GetChildren() == 12, "exactly 12 pedestals after two calls: " .. #pedestals:GetChildren())
		assert(pedestals:FindFirstChild("Pedestal_1") == first, "hand-made Pedestal_1 kept")
		assert(childrenNamed(map, "FishingZones") == 1, "one FishingZones")
	end,

	exposes_the_module_level_api_without_touching_services_at_require = function()
		-- This spec runs in Lune, where `game` does not exist: requiring Assets already proved it needs no service.
		assert(type(Assets.creature) == "function", "Assets.creature(speciesId)")
		assert(type(Assets.harpoon) == "function", "Assets.harpoon(level)")
		assert(type(Assets.map) == "function", "Assets.map()")
		assert(type(Assets.setProviders) == "function", "providers are plugged in by AS-024, AS-025 and AS-026")
	end,

	uses_the_species_config_by_default_for_names_and_sizes = function()
		local assets = Assets.new({ env = env, theme = theme, assetsRoot = nil, workspace = newWorkspace() })
		local label = assets.creature("NeonRay").PrimaryPart:FindFirstChildOfClass("BillboardGui")
		assert(label:FindFirstChildOfClass("TextLabel").Text == "Neon Manta Ray", "name from CreaturesConfig")
	end,
}
