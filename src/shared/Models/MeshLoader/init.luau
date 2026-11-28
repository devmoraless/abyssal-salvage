--!strict
-- Builds AI-generated models from the text manifest (plan.md, AI-generated models). Only `approved` entries load.
-- Pure: nothing here calls game:GetService. The caller injects the engine pieces, so Lune tests it with fakes:
--   local manifest = MeshLoader.collect(script.Parent, require)            -- Generated + every Generated.<group>
--   local loader = MeshLoader.new({
--       env = { Instance = Instance, Vector3 = Vector3 },
--       assetService = game:GetService("AssetService"),                   -- :CreateMeshPartAsync(meshId)
--       manifest = manifest,
--       warn = warn,                                                      -- optional
--   })
--   loader.creature(speciesId) / loader.harpoon(level) / loader.prop(id)  -- a parentless instance, or nil
-- A nil return means "fall back" (low-poly, then placeholder): the game stays playable when a load fails.

export type Status = "candidate" | "approved" | "rejected"
export type Kind = "creature" | "harpoon" | "prop"
export type Entry = {
	kind: Kind,
	meshId: string,
	textureId: string,
	prompt: string,
	maxTriangles: number,
	baseScale: number, -- generated meshes come out about 1-2 studs
	holdOffset: { number }, -- {x, y, z} of HoldPoint (creature) or Tip (harpoon), in the mesh part's local space
	generatedAt: string, -- ISO date
	status: Status,
}
export type Deps = {
	env: any, -- { Instance, Vector3 }
	assetService: any, -- AssetService
	manifest: { [string]: Entry },
	warn: ((message: string) -> ())?,
}

local ASSET_ID_PATTERN = "^rbxassetid://%d+$"
local STATUSES = { candidate = true, approved = true, rejected = true }
local KINDS = { creature = true, harpoon = true, prop = true }

local MeshLoader = {}

local function isAssetId(value: any): boolean
	return type(value) == "string" and string.match(value, ASSET_ID_PATTERN) ~= nil
end

-- Is this entry well formed enough to load? Returns false plus the first reason.
function MeshLoader.validate(id: string, entry: any): (boolean, string?)
	if type(entry) ~= "table" then
		return false, id .. ": entry is not a table"
	end
	if not isAssetId(entry.meshId) then
		return false, id .. ": meshId must be rbxassetid://<number>"
	end
	if not isAssetId(entry.textureId) then
		return false, id .. ": textureId must be rbxassetid://<number>"
	end
	if not KINDS[entry.kind] then
		return false, id .. ": kind must be creature, harpoon or prop"
	end
	if not STATUSES[entry.status] then
		return false, id .. ": status must be candidate, approved or rejected"
	end
	if type(entry.baseScale) ~= "number" or entry.baseScale <= 0 then
		return false, id .. ": baseScale must be a positive number"
	end
	local offset = entry.holdOffset
	if
		type(offset) ~= "table"
		or type(offset[1]) ~= "number"
		or type(offset[2]) ~= "number"
		or type(offset[3]) ~= "number"
	then
		return false, id .. ": holdOffset must be {x, y, z}"
	end
	return true, nil
end

-- Merges `Generated` and every `Generated.<group>` ModuleScript found in `folder` (creatures and props each get their
-- own file, so their tasks never edit the same one). An id defined twice keeps the first and is listed in `problems`.
function MeshLoader.collect(folder: any, requireFn: (any) -> any): ({ [string]: any }, { string })
	local names: { any } = {}
	for _, child in folder:GetChildren() do
		if
			child:IsA("ModuleScript") and (child.Name == "Generated" or string.match(child.Name, "^Generated%.[%w_]+$"))
		then
			table.insert(names, child)
		end
	end
	table.sort(names, function(a, b)
		return a.Name < b.Name
	end)
	local manifest: { [string]: any } = {}
	local problems: { string } = {}
	for _, module in names do
		local ok, data = pcall(requireFn, module)
		if not ok or type(data) ~= "table" then
			table.insert(problems, module.Name .. ": could not be required")
			continue
		end
		for id, entry in data do
			if manifest[id] ~= nil then
				table.insert(problems, id .. ": defined twice, the entry in " .. module.Name .. " is ignored")
			else
				manifest[id] = entry
			end
		end
	end
	return manifest, problems
end

function MeshLoader.new(deps: Deps)
	local env = deps.env
	local report = deps.warn or warn
	-- One MeshPart per id (the expensive CreateMeshPartAsync runs once); callers get clones. false = the load failed.
	local templates: { [string]: any } = {}

	local function make(className: string, name: string, parent: any?): any
		local inst = env.Instance.new(className)
		inst.Name = name
		inst.Parent = parent
		return inst
	end

	local function template(id: string, entry: Entry): any?
		local cached = templates[id]
		if cached ~= nil then
			return cached or nil
		end
		local ok, built = pcall(function()
			return deps.assetService:CreateMeshPartAsync(entry.meshId)
		end)
		if not ok or built == nil then
			templates[id] = false
			report(string.format("MeshLoader: %s (%s) did not load: %s", id, entry.meshId, tostring(built)))
			return nil
		end
		built.TextureID = entry.textureId
		built.Size = built.Size * entry.baseScale
		templates[id] = built
		return built
	end

	local function attach(part: any, name: string, entry: Entry)
		local attachment = make("Attachment", name, part)
		attachment.Position = env.Vector3.new(entry.holdOffset[1], entry.holdOffset[2], entry.holdOffset[3])
	end

	-- The manifest entry for `id` when it is approved, valid and of the wanted kind; otherwise nil.
	local function approved(id: string, kind: Kind): Entry?
		local entry = deps.manifest[id]
		if entry == nil or entry.status ~= "approved" or entry.kind ~= kind then
			return nil
		end
		local ok, reason = MeshLoader.validate(id, entry)
		if not ok then
			report("MeshLoader: " .. tostring(reason))
			return nil
		end
		return entry
	end

	local self = {}

	function self.creature(speciesId: string): any?
		local entry = approved(speciesId, "creature")
		local source = if entry then template(speciesId, entry) else nil
		if not entry or not source then
			return nil
		end
		local model = make("Model", speciesId)
		local body = source:Clone()
		body.Name = "Body"
		body.Anchored = false
		body.Parent = model
		model.PrimaryPart = body
		attach(body, "HoldPoint", entry)
		return model
	end

	function self.harpoon(level: number): any?
		local id = "Harpoon_" .. tostring(level)
		local entry = approved(id, "harpoon")
		local source = if entry then template(id, entry) else nil
		if not entry or not source then
			return nil
		end
		local tool = make("Tool", id)
		local handle = source:Clone()
		handle.Name = "Handle"
		handle.Parent = tool
		attach(handle, "Tip", entry)
		return tool
	end

	function self.prop(id: string): any?
		local entry = approved(id, "prop")
		local source = if entry then template(id, entry) else nil
		if not entry or not source then
			return nil
		end
		local model = make("Model", id)
		local body = source:Clone()
		body.Name = "Body"
		body.Anchored = true
		body.Parent = model
		model.PrimaryPart = body
		return model
	end

	return self
end

return MeshLoader
