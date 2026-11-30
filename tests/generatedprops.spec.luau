--!strict
local fs = require("@lune/fs")
local MeshLoader = require("../src/shared/Models/MeshLoader")
local Props = require("../src/shared/Models/Generated.props")
local EquipmentConfig = require("../src/shared/Config/EquipmentConfig")
local MapLayout = require("../src/shared/MapLayout")

-- Triangle budgets from docs/art/STYLE.md: a harpoon is held by every player, a rig prop is built once per server.
local HARPOON_BUDGET = 2500
local PROP_BUDGET = 6000

-- The props the rig needs besides the pieces MapLayout places with a model: the ghost merchant's boat, the crates and
-- barrels on the deck, the crane and the lamp posts (AS-028 acceptance). Their IDs are the ones in docs/art/prompts.md.
local EXTRA_PROPS = { "MerchantBoat", "Crate", "Barrel", "Crane", "LampPost" }

-- The MapLayout pieces that are a model (a trader, the totem), not a plain marker or a board.
local function mapProps(): { string }
	local names: { string } = {}
	for name, piece in MapLayout.rig.pieces do
		if piece.kind == "npc" or piece.kind == "totem" then
			table.insert(names, name)
		end
	end
	table.sort(names)
	return names
end

local function harpoonId(level: number): string
	return "Harpoon_" .. tostring(level)
end

return {
	every_harpoon_level_has_an_approved_entry = function()
		assert(#EquipmentConfig.harpoons == 5, "the game has five harpoon levels")
		local meshIds: { [string]: string } = {}
		for _, harpoon in EquipmentConfig.harpoons do
			local id = harpoonId(harpoon.level)
			local entry = Props[id]
			assert(entry ~= nil, id .. " has no entry in Generated.props")
			assert(entry.kind == "harpoon", id .. " is kind " .. tostring(entry.kind) .. ", not harpoon")
			assert(entry.status == "approved", id .. " is " .. tostring(entry.status) .. ", not approved")
			local ok, reason = MeshLoader.validate(id, entry)
			assert(ok, tostring(reason))
			assert(meshIds[entry.meshId] == nil, id .. " uses the same mesh as " .. tostring(meshIds[entry.meshId]))
			meshIds[entry.meshId] = id
		end
	end,

	every_prop_the_map_uses_has_an_entry = function()
		local needed = mapProps()
		assert(#needed >= 3, "MapLayout places at least the two stalls and the totem, got " .. #needed)
		for _, id in EXTRA_PROPS do
			table.insert(needed, id)
		end
		local meshIds: { [string]: string } = {}
		for _, id in needed do
			local entry = Props[id]
			assert(entry ~= nil, id .. " has no entry in Generated.props")
			assert(entry.kind == "prop", id .. " is kind " .. tostring(entry.kind) .. ", not prop")
			assert(entry.status == "approved", id .. " is " .. tostring(entry.status) .. ", not approved")
			local ok, reason = MeshLoader.validate(id, entry)
			assert(ok, tostring(reason))
			assert(meshIds[entry.meshId] == nil, id .. " uses the same mesh as " .. tostring(meshIds[entry.meshId]))
			meshIds[entry.meshId] = id
		end
	end,

	entries_stay_inside_their_triangle_budget_and_record_their_prompt = function()
		for id, entry in Props do
			local budget = if entry.kind == "harpoon" then HARPOON_BUDGET else PROP_BUDGET
			assert(
				type(entry.maxTriangles) == "number" and entry.maxTriangles > 0 and entry.maxTriangles <= budget,
				id .. " must stay at or under " .. budget .. " triangles"
			)
			assert(type(entry.prompt) == "string" and #entry.prompt > 40, id .. " records the prompt it was made with")
		end
	end,

	every_entry_has_its_prompt_file = function()
		for id in Props do
			assert(fs.isFile("docs/art/props/" .. id .. ".md"), "docs/art/props/" .. id .. ".md is missing")
		end
	end,

	the_props_file_holds_only_harpoons_and_props_the_game_uses = function()
		local known: { [string]: boolean } = {}
		for _, harpoon in EquipmentConfig.harpoons do
			known[harpoonId(harpoon.level)] = true
		end
		for _, id in mapProps() do
			known[id] = true
		end
		for _, id in EXTRA_PROPS do
			known[id] = true
		end
		for id, entry in Props do
			assert(known[id] == true, id .. " is not a harpoon level or a prop the rig uses")
			assert(entry.kind == "harpoon" or entry.kind == "prop", id .. " is not a harpoon or a prop")
		end
	end,

	the_loader_builds_every_harpoon_as_a_tool_and_every_prop_as_a_model = function()
		local roblox = require("@lune/roblox")
		local service = {}
		function service.CreateMeshPartAsync(_self: any, _meshId: string): any
			local part = roblox.Instance.new("MeshPart")
			part.Size = roblox.Vector3.new(2, 2, 2)
			return part
		end
		local loader = MeshLoader.new({
			env = { Instance = roblox.Instance, Vector3 = roblox.Vector3 },
			assetService = service,
			manifest = Props,
			warn = function() end,
		})
		for _, harpoon in EquipmentConfig.harpoons do
			local tool = loader.harpoon(harpoon.level)
			assert(tool ~= nil and tool:IsA("Tool"), harpoonId(harpoon.level) .. " builds a Tool")
			local handle = tool:FindFirstChild("Handle")
			assert(
				handle ~= nil and handle:FindFirstChild("Tip") ~= nil,
				harpoonId(harpoon.level) .. " has a Handle with a Tip"
			)
		end
		for id, entry in Props do
			if entry.kind == "prop" then
				local model = loader.prop(id)
				assert(model ~= nil and model.PrimaryPart ~= nil, id .. " builds a Model with a PrimaryPart")
			end
		end
	end,
}
