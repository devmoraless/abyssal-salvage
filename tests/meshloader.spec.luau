--!strict
local roblox = require("@lune/roblox")
local MeshLoader = require("../src/shared/Models/MeshLoader")

local task = require("@lune/task")
local Instance = roblox.Instance
local env = { Instance = Instance, Vector3 = roblox.Vector3 }

local function entry(overrides: { [string]: any }?): any
	local e: { [string]: any } = {
		kind = "creature",
		meshId = "rbxassetid://111",
		textureId = "rbxassetid://222",
		prompt = "a lantern fish",
		maxTriangles = 4000,
		baseScale = 3,
		holdOffset = { 0, 0.5, 1 },
		generatedAt = "2026-11-28",
		status = "approved",
	}
	for key, value in overrides or {} do
		e[key] = value
	end
	return e
end

-- A fake AssetService: records every id it is asked for and returns a 2x2x2 MeshPart, or errors for ids in `broken`.
local function fakeAssetService(broken: { [string]: boolean }?)
	local calls: { string } = {}
	local service = {}
	function service.CreateMeshPartAsync(_self: any, meshId: string): any
		table.insert(calls, meshId)
		if broken and broken[meshId] then
			error("moderated or missing asset")
		end
		local part = Instance.new("MeshPart")
		part.Size = roblox.Vector3.new(2, 2, 2)
		return part
	end
	return service, calls
end

local function loader(manifest: any, broken: { [string]: boolean }?)
	local service, calls = fakeAssetService(broken)
	return MeshLoader.new({ env = env, assetService = service, manifest = manifest, warn = function() end }), calls
end

return {
	loads_only_approved_entries = function()
		local l = loader({
			Good = entry(),
			Maybe = entry({ status = "candidate" }),
			Bad = entry({ status = "rejected" }),
		})
		assert(l.creature("Good") ~= nil, "an approved entry must load")
		assert(l.creature("Maybe") == nil, "a candidate must not load")
		assert(l.creature("Bad") == nil, "a rejected entry must not load")
		assert(l.creature("Unknown") == nil, "an unknown id must not load")
	end,

	rejects_an_entry_without_mesh_or_texture_id = function()
		local okEntry = MeshLoader.validate("Good", entry())
		assert(okEntry == true, "a complete entry is valid")
		local noMesh, reasonMesh = MeshLoader.validate("A", entry({ meshId = false }))
		assert(noMesh == false and string.find(reasonMesh :: string, "meshId") ~= nil, "meshId is required")
		local noTexture, reasonTexture = MeshLoader.validate("B", entry({ textureId = "" }))
		assert(noTexture == false and string.find(reasonTexture :: string, "textureId") ~= nil, "textureId is required")
		local badScheme = MeshLoader.validate("C", entry({ meshId = "https://example.com/mesh" }))
		assert(badScheme == false, "only rbxassetid:// ids are accepted")
		local l = loader({ A = entry({ meshId = false }), B = entry({ textureId = "" }) })
		assert(l.creature("A") == nil and l.creature("B") == nil, "an approved but incomplete entry must not load")
	end,

	applies_base_scale_and_adds_holdpoint = function()
		local l = loader({ Fish = entry() })
		local model = l.creature("Fish")
		assert(model ~= nil and model:IsA("Model"), "a creature is a Model")
		local body = model.PrimaryPart
		assert(body ~= nil and body:IsA("MeshPart"), "the mesh is the PrimaryPart")
		assert(body.Size == roblox.Vector3.new(6, 6, 6), "a 2-stud mesh with baseScale 3 is 6 studs")
		assert(body.TextureID == "rbxassetid://222", "the TextureID comes from the manifest")
		local hold = body:FindFirstChild("HoldPoint")
		assert(hold ~= nil and hold:IsA("Attachment"), "creatures get a HoldPoint attachment")
		assert(hold.Position == roblox.Vector3.new(0, 0.5, 1), "HoldPoint sits at holdOffset")
		assert(model.Name == "Fish", "the model is named after the id")
	end,

	returns_nil_when_the_mesh_fails_to_load = function()
		local warned = 0
		local service = fakeAssetService({ ["rbxassetid://111"] = true })
		local l = MeshLoader.new({
			env = env,
			assetService = service,
			manifest = { Fish = entry() },
			warn = function()
				warned += 1
			end,
		})
		assert(l.creature("Fish") == nil, "a failed load returns nil so the caller falls back")
		assert(warned == 1, "the failure is reported once")
	end,

	caches_one_copy_per_id = function()
		local l, calls = loader({ Fish = entry() })
		local first = l.creature("Fish")
		local second = l.creature("Fish")
		assert(first ~= nil and second ~= nil, "both loads succeed")
		assert(first ~= second, "every caller gets its own clone")
		assert(#calls == 1, "CreateMeshPartAsync runs once per id, got " .. #calls)
		local l2, calls2 = loader({ Fish = entry() }, { ["rbxassetid://111"] = true })
		l2.creature("Fish")
		l2.creature("Fish")
		assert(#calls2 == 1, "a failed id is not retried on every call")
	end,

	harpoons_are_tools_with_handle_and_tip = function()
		local l = loader({ Harpoon_2 = entry({ kind = "harpoon", holdOffset = { 0, 0, -2.5 } }) })
		local tool = l.harpoon(2)
		assert(tool ~= nil and tool:IsA("Tool"), "a harpoon is a Tool")
		local handle = tool:FindFirstChild("Handle")
		assert(handle ~= nil and handle:IsA("MeshPart"), "the mesh is the Handle")
		local tip = handle:FindFirstChild("Tip")
		assert(tip ~= nil and tip.Position == roblox.Vector3.new(0, 0, -2.5), "Tip sits at holdOffset")
		assert(l.harpoon(3) == nil, "a level without an entry returns nil")
		assert(l.creature("Harpoon_2") == nil, "an id of another kind does not load as a creature")
	end,

	the_shipped_manifest_is_valid_and_starts_with_an_approved_sample = function()
		local shipped = require("../src/shared/Models/Generated")
		local approvedCount = 0
		for id, e in shipped do
			local ok, reason = MeshLoader.validate(id, e)
			assert(ok, tostring(reason))
			if e.status == "approved" then
				approvedCount += 1
			end
		end
		assert(approvedCount >= 1, "the sample must be an approved entry")
		assert(shipped.LanternFish ~= nil and shipped.LanternFish.status == "approved", "the sample is the LanternFish")
		local l = loader(shipped)
		local model = l.creature("LanternFish")
		assert(model ~= nil and model.PrimaryPart ~= nil, "the shipped sample builds a creature")
	end,

	a_manifest_value_that_is_not_a_table_returns_nil = function()
		local l = loader({ X = 5, Y = true, Z = "text" })
		assert(l.creature("X") == nil and l.creature("Y") == nil and l.creature("Z") == nil, "garbage must not throw")
		assert(l.prop("X") == nil and l.harpoon(1) == nil, "every kind survives garbage")
	end,

	validate_rejects_nan_and_infinite_numbers = function()
		assert(MeshLoader.validate("A", entry({ baseScale = 0 / 0 })) == false, "NaN baseScale")
		assert(MeshLoader.validate("B", entry({ baseScale = math.huge })) == false, "infinite baseScale")
		assert(MeshLoader.validate("C", entry({ holdOffset = { 0, math.huge, 0 } })) == false, "infinite holdOffset")
		assert(MeshLoader.validate("D", entry({ holdOffset = { 0 / 0, 0, 0 } })) == false, "NaN holdOffset")
	end,

	concurrent_callers_share_one_load = function()
		local calls = 0
		local service = {}
		function service.CreateMeshPartAsync(_self: any, _meshId: string): any
			calls += 1
			task.wait(0.02) -- a real load yields; the other callers arrive meanwhile
			local part = Instance.new("MeshPart")
			part.Size = roblox.Vector3.new(2, 2, 2)
			return part
		end
		local l =
			MeshLoader.new({ env = env, assetService = service, manifest = { Fish = entry() }, warn = function() end })
		local results: { any } = {}
		for i = 1, 5 do
			task.spawn(function()
				results[i] = l.creature("Fish")
			end)
		end
		task.wait(0.2)
		assert(calls == 1, "five concurrent callers must start one load, got " .. calls)
		for i = 1, 5 do
			assert(results[i] ~= nil, "caller " .. i .. " gets a model")
		end
	end,

	cancelling_the_first_caller_does_not_strand_the_others = function()
		local calls = 0
		local service = {}
		function service.CreateMeshPartAsync(_self: any, _meshId: string): any
			calls += 1
			task.wait(0.05)
			local part = Instance.new("MeshPart")
			part.Size = roblox.Vector3.new(2, 2, 2)
			return part
		end
		local l = MeshLoader.new({
			env = env,
			assetService = service,
			manifest = { Fish = entry() },
			warn = function() end,
			spawn = task.spawn,
		})
		local results: { any } = {}
		local first = task.spawn(function()
			results[1] = l.creature("Fish")
		end)
		for i = 2, 5 do
			task.spawn(function()
				results[i] = l.creature("Fish")
			end)
		end
		task.cancel(first) -- the caller that started the load goes away while it yields
		task.wait(0.3)
		for i = 2, 5 do
			assert(results[i] ~= nil, "caller " .. i .. " still gets its model")
		end
		local later = l.creature("Fish")
		assert(later ~= nil, "a later caller does not hang or fail")
		assert(calls == 1, "still one engine call, got " .. calls)
	end,

	a_load_that_errors_after_the_mesh_arrives_wakes_every_waiter = function()
		local service = {}
		function service.CreateMeshPartAsync(_self: any, _meshId: string): any
			task.wait(0.02)
			return 5 -- not a MeshPart: setting TextureID on it throws inside the load
		end
		local l = MeshLoader.new({
			env = env,
			assetService = service,
			manifest = { Fish = entry() },
			warn = function() end,
			spawn = task.spawn,
		})
		local returned = 0
		for _ = 1, 4 do
			task.spawn(function()
				assert(l.creature("Fish") == nil, "a broken load returns nil")
				returned += 1
			end)
		end
		task.wait(0.2)
		assert(returned == 4, "every waiter came back, got " .. returned)
	end,

	validate_rejects_an_absurd_base_scale = function()
		assert(MeshLoader.validate("A", entry({ baseScale = 1e9 })) == false, "1e9 is not a scale")
		assert(MeshLoader.validate("B", entry({ baseScale = 1e300 })) == false, "1e300 is not a scale")
		assert(MeshLoader.validate("C", entry({ baseScale = 100 })) == true, "the limit itself is allowed")
	end,

	a_failed_id_is_retried_after_the_window = function()
		local now = 0
		local service, calls = fakeAssetService({ ["rbxassetid://111"] = true })
		local l = MeshLoader.new({
			env = env,
			assetService = service,
			manifest = { Fish = entry() },
			warn = function() end,
			clock = function()
				return now
			end,
		})
		l.creature("Fish")
		now = 30
		l.creature("Fish")
		assert(#calls == 1, "no retry inside the window")
		now = 61
		l.creature("Fish")
		assert(#calls == 2, "retried once the window passed, got " .. #calls)
	end,

	each_caller_gets_an_independent_clone = function()
		local l = loader({ Fish = entry() })
		local first = l.creature("Fish")
		assert(first ~= nil and first.PrimaryPart ~= nil, "first model")
		first.PrimaryPart.Size = roblox.Vector3.new(1, 1, 1)
		first.PrimaryPart:FindFirstChild("HoldPoint"):Destroy()
		local second = l.creature("Fish")
		assert(second ~= nil and second.PrimaryPart ~= nil, "second model")
		assert(second.PrimaryPart.Size == roblox.Vector3.new(6, 6, 6), "editing one model must not change the next")
		assert(second.PrimaryPart:FindFirstChild("HoldPoint") ~= nil, "the next model keeps its HoldPoint")
	end,

	props_are_models_without_holdpoint = function()
		local l = loader({ Anchor = entry({ kind = "prop" }) })
		local model = l.prop("Anchor")
		assert(model ~= nil and model:IsA("Model") and model.PrimaryPart ~= nil, "a prop is a Model with a PrimaryPart")
		assert(model.PrimaryPart:FindFirstChild("HoldPoint") == nil, "props have no HoldPoint")
	end,

	collect_merges_every_generated_group_and_reports_duplicates = function()
		local modules: { [string]: any } = {
			Generated = { LanternFish = entry() },
			["Generated.creatures"] = { NeonRay = entry(), LanternFish = entry() },
			["Generated.props"] = { Anchor = entry({ kind = "prop" }) },
		}
		local children: { any } = {}
		for name in modules do
			table.insert(children, {
				Name = name,
				IsA = function(_s: any, c: string)
					return c == "ModuleScript"
				end,
			})
		end
		table.insert(children, {
			Name = "Palette",
			IsA = function(_s: any, c: string)
				return c == "ModuleScript"
			end,
		})
		local folder = {
			GetChildren = function(): { any }
				return children
			end,
		}
		local manifest, problems = MeshLoader.collect(folder, function(child: any): any
			return modules[child.Name]
		end)
		assert(manifest.LanternFish and manifest.NeonRay and manifest.Anchor, "every group is merged")
		assert(manifest.Palette == nil, "only Generated and Generated.<group> are read")
		assert(#problems == 1 and string.find(problems[1], "LanternFish") ~= nil, "a duplicate id is reported")
	end,
}
