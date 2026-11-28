--!strict
-- Pure service loader: no game:GetService at require time, so Lune tests it without Studio.
-- The entry points (src/server/init.server.luau, src/client/init.client.luau) collect the modules of
-- Services/ or Controllers/ and hand them to `run`. Nobody edits an entry point to add a service.
export type Service = { Priority: number?, Init: ((deps: { [string]: Service }) -> ())?, Start: (() -> ())? }
export type Log = (message: string) -> ()

local DEFAULT_PRIORITY = 100

local Loader = {}

-- Lower Priority first; equal or missing Priority falls back to the name so the order is deterministic.
local function sortedNames(services: { [string]: Service }): { string }
	local names: { string } = {}
	for name in services do
		table.insert(names, name)
	end
	table.sort(names, function(a: string, b: string)
		local pa = services[a].Priority or DEFAULT_PRIORITY
		local pb = services[b].Priority or DEFAULT_PRIORITY
		if pa ~= pb then
			return pa < pb
		end
		return a < b
	end)
	return names
end

-- Calls every Init(deps) in Priority order, then every Start(). `deps` is the table of all services by name.
-- A module that errors is logged and the rest still load; one whose Init failed never gets Start.
function Loader.run(services: { [string]: Service }, log: Log)
	local names = sortedNames(services)
	local failed: { [string]: boolean } = {}
	for _, name in names do
		local init = services[name].Init
		if init then
			local ok, err = pcall(init, services)
			if not ok then
				failed[name] = true
				log(string.format("[Loader] %s.Init failed: %s", name, tostring(err)))
			end
		end
	end
	for _, name in names do
		local start = services[name].Start
		if start and not failed[name] then
			local ok, err = pcall(start)
			if not ok then
				log(string.format("[Loader] %s.Start failed: %s", name, tostring(err)))
			end
		end
	end
end

-- Requires every ModuleScript child of `container` (anything with GetChildren) and keys it by Name.
-- `container` may be nil: Rojo drops empty folders, so Services/ does not exist until the first service lands.
-- `requireFn` is injected (the entry passes the engine's `require`). A module that fails to load, or does not return
-- a table, is logged and skipped.
function Loader.collect(container: any?, requireFn: (any) -> any, log: Log): { [string]: Service }
	local services: { [string]: Service } = {}
	if container == nil then
		return services
	end
	for _, child in container:GetChildren() do
		if child.ClassName == "ModuleScript" then
			local ok, result = pcall(requireFn, child)
			if ok and type(result) ~= "table" then
				ok, result = false, "module returned " .. type(result) .. ", expected a table"
			end
			if ok then
				services[child.Name] = result
			else
				log(string.format("[Loader] require %s failed: %s", child.Name, tostring(result)))
			end
		end
	end
	return services
end

return Loader
