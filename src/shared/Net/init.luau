--!strict
-- The one place that creates the remotes: <root>/Remotes/<name> (plan.md, Contracts). The server creates them in a
-- service's Init, the client waits for them by name (ReplicatedStorage:WaitForChild("Remotes"):WaitForChild(name)).
-- Net never waits and has no client side: a client that called it would create a remote nobody listens to.
--
-- Pure: the root and the constructor are passed in, so Lune tests it with real Instances.
--   local event = Net.getEvent(ReplicatedStorage, Instance.new, "RequestCast")
--
-- Every call is idempotent and returns the same Instance. It errors, creating nothing, when:
--   the name is not declared in Remotes.luau (events for getEvent, functions for getFunction);
--   the name is declared as the other kind (a RemoteFunction asked for as an event, or the reverse);
--   <root>/Remotes exists and is not a Folder;
--   <root>/Remotes/<name> exists and is not exactly the class asked for (it is never replaced or returned).
-- It shares the folder and the remotes with the older per-service helpers, whichever runs first.
local Remotes = require("./Remotes")

export type Declaration = {
	events: { [string]: string },
	functions: { [string]: string },
}

type NewInstance = (className: string) -> Instance

local FOLDER = "Remotes"

local Net = {}

local function isDeclared(names: { [string]: string }?, name: string): boolean
	return type(name) == "string" and names ~= nil and rawget(names, name) == name
end

local function get(
	root: Instance,
	newInstance: NewInstance,
	name: string,
	className: string,
	wanted: { [string]: string }?,
	other: { [string]: string }?
): Instance
	if not isDeclared(wanted, name) then
		if isDeclared(other, name) then
			local otherClass = if className == "RemoteEvent" then "RemoteFunction" else "RemoteEvent"
			error(`remote {name} is declared as a {otherClass} in Remotes.luau, not a {className}`, 3)
		end
		error("undeclared remote " .. tostring(name), 3)
	end
	local folder = root:FindFirstChild(FOLDER)
	if folder == nil then
		local created = newInstance("Folder")
		created.Name = FOLDER
		created.Parent = root
		folder = created
	elseif folder.ClassName ~= "Folder" then
		error(`{root.Name}.{FOLDER} is a {folder.ClassName}, not a Folder: remote {name} was not created`, 3)
	end
	local existing = (folder :: Instance):FindFirstChild(name)
	if existing then
		if existing.ClassName ~= className then
			error(`{FOLDER}.{name} already exists as a {existing.ClassName}, not a {className}`, 3)
		end
		return existing
	end
	local remote = newInstance(className)
	remote.Name = name
	remote.Parent = folder
	return remote
end

-- The RemoteEvent declared as `name` in Remotes.events, created on the first call. `declared` replaces Remotes.luau
-- (for tests); the services never pass it.
function Net.getEvent(root: Instance, newInstance: NewInstance, name: string, declared: Declaration?): RemoteEvent
	local source: Declaration = declared or Remotes
	return get(root, newInstance, name, "RemoteEvent", source.events, source.functions) :: RemoteEvent
end

-- The RemoteFunction declared as `name` in Remotes.functions, created on the first call.
function Net.getFunction(root: Instance, newInstance: NewInstance, name: string, declared: Declaration?): RemoteFunction
	local source: Declaration = declared or Remotes
	return get(root, newInstance, name, "RemoteFunction", source.functions, source.events) :: RemoteFunction
end

return Net
