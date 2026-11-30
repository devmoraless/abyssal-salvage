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
	clock: (() -> number)?, -- seconds, defaults to os.clock; only the failure retry window reads it
	spawn: ((any, ...any) -> ())?, -- task.spawn in Studio; runs the load in its own thread, resumes waiting callers
}

local FAILURE_RETRY_SECONDS = 60
local MAX_BASE_SCALE = 100 -- a generated mesh is 1-2 studs; 100 is already a 150-stud model
local WAKE = {} -- the token that ends a caller's wait for a load
local ASSET_ID_PATTERN = "^rbxassetid://%d+$"
local STATUSES = { candidate = true, approved = true, rejected = true }
local KINDS = { creature = true, harpoon = true, prop = true }

local MeshLoader = {}

local function isAssetId(value: any): boolean
	return type(value) == "string" and string.match(value, ASSET_ID_PATTERN) ~= nil
end

-- A number that is neither NaN nor infinite (NaN is the only value not equal to itself).
local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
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
	if not isFinite(entry.baseScale) or entry.baseScale <= 0 or entry.baseScale > MAX_BASE_SCALE then
		return false, id .. ": baseScale must be a number above 0 and at most " .. MAX_BASE_SCALE
	end
	local offset = entry.holdOffset
	if type(offset) ~= "table" or not isFinite(offset[1]) or not isFinite(offset[2]) or not isFinite(offset[3]) then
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
	local clock = deps.clock or os.clock
	-- Studio has `task`, Lune does not (its tests inject task.spawn): the default uses the coroutine library. Like
	-- task.spawn it takes a function to run in a new thread, or a suspended thread to resume, plus arguments.
	local start: (any, ...any) -> () = deps.spawn
		or function(work: any, ...: any)
			if type(work) == "thread" then
				coroutine.resume(work, ...)
			else
				coroutine.wrap(work)(...)
			end
		end
	-- One MeshPart per id (the expensive CreateMeshPartAsync runs once); callers get clones.
	local templates: { [string]: any } = {}

	local function make(className: string, name: string, parent: any?): any
		local inst = env.Instance.new(className)
		inst.Name = name
		inst.Parent = parent
		return inst
	end

	-- Callers that arrive while an id is loading wait for that one load instead of starting their own.
	local waiting: { [string]: { thread } } = {}
	local failedAt: { [string]: number } = {}

	-- Runs in its own thread. Every exit path clears the pending marker and wakes the waiters that are still alive.
	local function load(id: string, entry: Entry)
		local ok, built = pcall(function()
			local part = deps.assetService:CreateMeshPartAsync(entry.meshId)
			part.TextureID = entry.textureId
			part.Size = part.Size * entry.baseScale
			return part
		end)
		local succeeded = ok and built ~= nil
		if succeeded then
			templates[id] = built
			failedAt[id] = nil
		else
			failedAt[id] = clock()
		end
		local queued = waiting[id]
		waiting[id] = nil
		if not succeeded then
			pcall(report, string.format("MeshLoader: %s (%s) did not load: %s", id, entry.meshId, tostring(built)))
		end
		for _, thread in queued or {} do
			if coroutine.status(thread) == "suspended" then -- a cancelled caller is dead: skip it
				start(thread, WAKE)
			end
		end
	end

	local function template(id: string, entry: Entry): any?
		local cached = templates[id]
		if cached then
			return cached
		end
		-- A failed id (moderation hold, outage) is not retried on every call, but it is retried after a while.
		local failed = failedAt[id]
		if failed ~= nil and clock() - failed < FAILURE_RETRY_SECONDS then
			return nil
		end
		local queue = waiting[id]
		if queue == nil then
			queue = {}
			waiting[id] = queue
			-- The load runs in its own thread, so cancelling or killing this caller cannot strand the others.
			start(load, id, entry)
			if waiting[id] ~= queue then
				return templates[id] or nil -- it finished without yielding
			end
		end
		table.insert(queue, coroutine.running())
		-- Only our token ends the wait: a thread woken early by other code goes back to waiting.
		repeat
			local woken = coroutine.yield()
		until woken == WAKE
		return templates[id] or nil
	end

	local function attach(part: any, name: string, entry: Entry)
		local attachment = make("Attachment", name, part)
		attachment.Position = env.Vector3.new(entry.holdOffset[1], entry.holdOffset[2], entry.holdOffset[3])
	end

	-- The manifest entry for `id` when it is approved, valid and of the wanted kind; otherwise nil.
	local function approved(id: string, kind: Kind): Entry?
		local entry = deps.manifest[id]
		-- A hand-edited manifest may hold anything: check the type before indexing it.
		if type(entry) ~= "table" or entry.status ~= "approved" or entry.kind ~= kind then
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
