--!strict
local fs = require("@lune/fs")
local MeshLoader = require("../src/shared/Models/MeshLoader")
local Sample = require("../src/shared/Models/Generated")
local Creatures = require("../src/shared/Models/Generated.creatures")
local CreaturesConfig = require("../src/shared/Config/CreaturesConfig")

-- The triangle budget per rarity, from docs/art/STYLE.md.
local BUDGET: { [string]: number } = {
	Common = 3000,
	Uncommon = 3000,
	Rare = 5000,
	Epic = 5000,
	Mythic = 8000,
	Singularity = 8000,
}

-- Every entry the loader will read for creatures: the sample in Generated.luau plus Generated.creatures.luau.
local function manifest(): { [string]: any }
	local merged: { [string]: any } = {}
	for id, entry in Sample do
		merged[id] = entry
	end
	for id, entry in Creatures do
		assert(merged[id] == nil, id .. " is defined in two manifest files")
		merged[id] = entry
	end
	return merged
end

return {
	every_species_has_an_approved_entry = function()
		local entries = manifest()
		for _, species in CreaturesConfig.list do
			local entry = entries[species.id]
			assert(entry ~= nil, species.id .. " has no entry in the manifest")
			assert(entry.kind == "creature", species.id .. " is kind " .. tostring(entry.kind) .. ", not creature")
			assert(entry.status == "approved", species.id .. " is " .. tostring(entry.status) .. ", not approved")
		end
	end,

	every_entry_has_mesh_and_texture_ids = function()
		local entries = manifest()
		local meshIds: { [string]: string } = {}
		for _, species in CreaturesConfig.list do
			local entry = entries[species.id]
			assert(entry ~= nil, species.id .. " has no entry")
			local ok, reason = MeshLoader.validate(species.id, entry)
			assert(ok, tostring(reason))
			-- Two species must not share a mesh: that would be one model under two names.
			local other = meshIds[entry.meshId]
			assert(other == nil, species.id .. " uses the same mesh as " .. tostring(other))
			meshIds[entry.meshId] = species.id
		end
	end,

	creatures_stay_inside_their_triangle_budget_and_have_a_recorded_prompt = function()
		local entries = manifest()
		for _, species in CreaturesConfig.list do
			local entry = entries[species.id]
			assert(entry ~= nil, species.id .. " has no entry")
			local budget = BUDGET[species.rarity]
			assert(
				type(entry.maxTriangles) == "number" and entry.maxTriangles > 0 and entry.maxTriangles <= budget,
				species.id .. " (" .. species.rarity .. ") must stay at or under " .. budget .. " triangles"
			)
			assert(
				type(entry.prompt) == "string" and #entry.prompt > 40,
				species.id .. " records the prompt it was made with"
			)
		end
	end,

	every_species_has_its_prompt_file = function()
		for _, species in CreaturesConfig.list do
			if species.id ~= "LanternFish" then -- the sample's prompt lives in docs/art/prompts.md since AS-026
				assert(
					fs.isFile("docs/art/creatures/" .. species.id .. ".md"),
					"docs/art/creatures/" .. species.id .. ".md is missing"
				)
			end
		end
	end,

	the_creatures_file_holds_only_creatures_of_the_game = function()
		for id, entry in Creatures do
			assert(CreaturesConfig.byId[id] ~= nil, id .. " is not a species in CreaturesConfig")
			assert(entry.kind == "creature", id .. " is not a creature")
		end
	end,

	the_loader_builds_every_approved_species = function()
		local roblox = require("@lune/roblox")
		local calls = 0
		local service = {}
		function service.CreateMeshPartAsync(_self: any, _meshId: string): any
			calls += 1
			local part = roblox.Instance.new("MeshPart")
			part.Size = roblox.Vector3.new(2, 2, 2)
			return part
		end
		local loader = MeshLoader.new({
			env = { Instance = roblox.Instance, Vector3 = roblox.Vector3 },
			assetService = service,
			manifest = manifest(),
			warn = function() end,
		})
		for _, species in CreaturesConfig.list do
			local model = loader.creature(species.id)
			assert(model ~= nil and model.PrimaryPart ~= nil, species.id .. " builds a creature model")
			assert(model.PrimaryPart:FindFirstChild("HoldPoint") ~= nil, species.id .. " has a HoldPoint")
		end
		assert(calls == #CreaturesConfig.list, "one mesh load per species, got " .. calls)
	end,
}
