--!strict
-- The model providers (AS-025, closing the plug-in AS-024, AS-025 and AS-026 each left to the next): the chain a player's
-- model really goes through. `Assets` asks the generated mesh first (MeshLoader, AS-026 to AS-028), then the low-poly
-- builders (AS-024 creatures, AS-025 harpoons), then its own placeholder; `Providers.build` makes the first two and
-- AssetsService plugs them in. Built with the real Instances of @lune/roblox, a fake AssetService and the real manifests.
local roblox = require("@lune/roblox")
local Assets = require("../src/shared/Assets")
local Providers = require("../src/shared/Models/Providers")
local Creatures = require("../src/shared/Models/Creatures")
local CreaturesConfig = require("../src/shared/Config/CreaturesConfig")
local EquipmentConfig = require("../src/shared/Config/EquipmentConfig")

local Instance, Vector3 = roblox.Instance, roblox.Vector3
local env = {
	Instance = roblox.Instance,
	Vector3 = roblox.Vector3,
	CFrame = roblox.CFrame,
	Color3 = roblox.Color3,
	Enum = roblox.Enum,
	UDim2 = roblox.UDim2,
}

-- The manifests the game really ships, each in its own ModuleScript of a folder, as MeshLoader.collect expects.
local function realContainer(): any
	local folder = Instance.new("Folder")
	for _, name in { "Generated", "Generated.creatures", "Generated.props" } do
		local module = Instance.new("ModuleScript")
		module.Name = name
		module.Parent = folder
	end
	return folder
end

local realData: { [string]: any } = {
	Generated = require("../src/shared/Models/Generated"),
	["Generated.creatures"] = require("../src/shared/Models/Generated.creatures"),
	["Generated.props"] = require("../src/shared/Models/Generated.props"),
}

-- A folder holding ModuleScripts called `names`; `data` says what requiring each one gives (a missing name throws).
local function container(names: { string }): any
	local folder = Instance.new("Folder")
	for _, name in names do
		local module = Instance.new("ModuleScript")
		module.Name = name
		module.Parent = folder
	end
	return folder
end

local function fakeRequire(data: { [string]: any }): (any) -> any
	return function(module: any): any
		local value = data[module.Name]
		if value == nil then
			error("cannot require " .. module.Name)
		end
		return value
	end
end

-- AssetService fake: every id loads as a 2x2x2 MeshPart, except the ones in `broken`, which error (a moderation hold).
local function fakeAssetService(broken: { [string]: boolean }?): any
	local service = {}
	function service.CreateMeshPartAsync(_self: any, meshId: string): any
		if broken ~= nil and broken[meshId] then
			error("asset " .. meshId .. " is not available")
		end
		local part = Instance.new("MeshPart")
		part.Size = Vector3.new(2, 2, 2)
		return part
	end
	return service
end

local theme = {
	color = {
		bg = roblox.Color3.fromRGB(1, 1, 1),
		surface = roblox.Color3.fromRGB(2, 2, 2),
		text = roblox.Color3.fromRGB(3, 3, 3),
		accent = roblox.Color3.fromRGB(4, 4, 4),
	},
}

local function newAssets(built: any): any
	return Assets.new({
		env = env,
		theme = theme,
		workspace = Instance.new("Folder"),
		generated = built.generated,
		lowPoly = built.lowPoly,
	})
end

local function build(folder: any, data: { [string]: any }, broken: { [string]: boolean }?): any
	return Providers.build({
		env = env,
		assetService = fakeAssetService(broken),
		container = folder,
		requireFn = fakeRequire(data),
		warn = function() end,
	})
end

return {
	every_creature_and_harpoon_the_game_ships_reaches_the_player_through_the_chain = function()
		local built = build(realContainer(), realData)
		assert(#built.problems == 0, "the real manifests merge cleanly, got: " .. table.concat(built.problems, "; "))
		local assets = newAssets(built)
		for _, species in CreaturesConfig.list do
			local model = assets.creature(species.id)
			assert(
				model ~= nil and model.ClassName == "Model" and model.Name == species.id,
				species.id .. " builds a Model"
			)
			-- Every species has an approved generated mesh: the player sees that one, not a block or a low-poly fallback.
			local body = model.PrimaryPart
			assert(
				body ~= nil and body.ClassName == "MeshPart",
				species.id .. " comes from the generated mesh, got a " .. tostring(body and body.ClassName)
			)
			assert(body:FindFirstChild("HoldPoint") ~= nil, species.id .. " has its HoldPoint")
		end
		for _, harpoon in EquipmentConfig.harpoons do
			local tool = assets.harpoon(harpoon.level)
			assert(
				tool ~= nil and tool.ClassName == "Tool" and tool:FindFirstChild("Handle") ~= nil,
				"Harpoon_" .. harpoon.level .. " builds a Tool with a Handle"
			)
			assert(tool.Handle:FindFirstChild("Tip") ~= nil, "Harpoon_" .. harpoon.level .. " has its Tip")
			assert(tool.Handle.ClassName == "MeshPart", "Harpoon_" .. harpoon.level .. " comes from the generated mesh")
		end
	end,

	a_generated_model_that_cannot_load_falls_back_to_the_low_poly_one = function()
		-- Every mesh of the real manifest is "on hold": the game must still show a creature and a harpoon for everything.
		local broken: { [string]: boolean } = {}
		for _, data in realData do
			for _, entry in data do
				broken[entry.meshId] = true
			end
		end
		local built = build(realContainer(), realData, broken)
		local assets = newAssets(built)
		for _, species in CreaturesConfig.list do
			local model = assets.creature(species.id)
			assert(model ~= nil and model.Name == species.id, species.id .. " still builds a model")
			assert(model.PrimaryPart.ClassName == "Part", species.id .. " is the low-poly builder, not a MeshPart")
			assert(
				model.PrimaryPart.Name == "Body" and model.PrimaryPart:FindFirstChild("HoldPoint") ~= nil,
				species.id .. " is a full model"
			)
			assert(
				#model:GetDescendants() > 6,
				species.id .. " is the multi-part fallback, not the single placeholder box"
			)
		end
		for _, harpoon in EquipmentConfig.harpoons do
			local tool = assets.harpoon(harpoon.level)
			assert(
				tool ~= nil and tool.Name == "Harpoon_" .. harpoon.level,
				"level " .. harpoon.level .. " still builds a Tool"
			)
			assert(
				tool.Handle.ClassName == "Part" and tool.Handle:FindFirstChild("Tip") ~= nil,
				"level " .. harpoon.level .. " is the low-poly builder"
			)
			assert(#tool:GetChildren() > 5, "level " .. harpoon.level .. " has its several parts")
		end
	end,

	nothing_generated_at_all_still_leaves_the_game_playable = function()
		-- An empty folder (no manifests): generated returns nil for everything, the low-poly builders and then the
		-- placeholder carry the game.
		local built = build(container({}), {})
		assert(#built.problems == 0, "an empty folder is not a problem")
		assert(built.generated.creature("LanternFish") == nil, "nothing generated to build")
		local assets = newAssets(built)
		local model = assets.creature("LanternFish")
		assert(
			model ~= nil and model.PrimaryPart ~= nil and model:FindFirstChild("Lantern", true) ~= nil,
			"the low-poly LanternFish"
		)
		-- Not a species and not a level: the placeholder of Assets, never nil and never an error.
		local unknown = assets.creature("NotAFish")
		assert(
			unknown ~= nil and unknown.Name == "NotAFish" and unknown.PrimaryPart ~= nil,
			"the placeholder for an unknown id"
		)
		local oddTool = assets.harpoon(99)
		assert(
			oddTool ~= nil and oddTool.Name == "Harpoon_99" and oddTool:FindFirstChild("Handle") ~= nil,
			"the placeholder harpoon"
		)
	end,

	a_manifest_that_cannot_be_required_is_reported_and_does_not_stop_the_rest = function()
		local data = { Generated = realData.Generated }
		local built = build(container({ "Generated", "Generated.creatures" }), data)
		assert(
			#built.problems == 1 and string.find(built.problems[1], "Generated.creatures", 1, true) ~= nil,
			"the broken file is named"
		)
		local assets = newAssets(built)
		-- LanternFish is in `Generated` itself and still comes from the generated mesh; the others fall back.
		local fish = assets.creature("LanternFish")
		assert(fish ~= nil and fish.PrimaryPart.ClassName == "MeshPart", "what could be read still works")
		local ray = assets.creature("NeonRay")
		assert(ray ~= nil and ray:FindFirstChild("WingLeft", true) ~= nil, "what could not is the low-poly model")
	end,

	-- Seen in Studio once the chain was plugged in: a carried creature is scaled again by its weight, so the generated
	-- meshes (sized as final) came out four times too big (a VoidDragon 52 studs long, its top held at the chest, its body
	-- under the deck). The generated meshes now have the same base size as the low-poly builders of the same species, and
	-- the same hold point (the middle of the model), so whichever one the chain gives, a creature is the same size.
	the_generated_creatures_have_the_base_size_and_hold_point_of_the_low_poly_ones = function()
		-- The longest raw side of each approved mesh, as CreateMeshPartAsync gave it in Studio (also in docs/art/creatures/).
		local RAW_LONGEST: { [string]: number } = {
			LanternFish = 1.62,
			NeonRay = 2.80,
			SunkenRelic = 1.80,
			AstralJelly = 2.00,
			SpectralSquid = 1.40,
			ReactorCore = 2.00,
			CrystalLeviathan = 2.02,
			ChronosAnomaly = 2.20,
			VoidDragon = 2.52,
		}
		local manifest: { [string]: any } = {}
		for _, data in realData do
			for id, entry in data do
				manifest[id] = entry
			end
		end
		for _, id in Creatures.IDS do
			local entry = manifest[id]
			assert(entry ~= nil and entry.kind == "creature", id .. " has a generated creature entry")
			local base = RAW_LONGEST[id] * entry.baseScale
			assert(
				math.abs(base - Creatures.SIZE[id]) / Creatures.SIZE[id] <= 0.02,
				id
					.. " generated base size is "
					.. string.format("%.2f", base)
					.. " studs, the low-poly one is "
					.. tostring(Creatures.SIZE[id])
			)
			assert(
				entry.holdOffset[1] == 0 and entry.holdOffset[2] == 0 and entry.holdOffset[3] == 0,
				id .. " is held by the middle of the model"
			)
		end
	end,
}
