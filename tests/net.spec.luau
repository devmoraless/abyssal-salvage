--!strict
-- The one place that creates the remotes (plan.md, Contracts: the server creates them, the client waits for them).
-- Net is pure: the root (ReplicatedStorage in the engine) and the constructor (Instance.new) are passed in, so these
-- tests run it over real Instances from @lune/roblox. The services that call it cannot be loaded by Lune.
local roblox = require("@lune/roblox")
local Net = require("../src/shared/Net")
local Remotes = require("../src/shared/Remotes")

local Instance = roblox.Instance

local function newRoot(): any
	local root = Instance.new("Folder")
	root.Name = "ReplicatedStorage"
	return root
end

-- A constructor that counts what it builds, per class.
local function counting(): ((className: string) -> any, { [string]: number })
	local made: { [string]: number } = {}
	return function(className: string)
		made[className] = (made[className] or 0) + 1
		return Instance.new(className)
	end,
		made
end

local function childrenNamed(parent: any, name: string): number
	local count = 0
	for _, child in parent:GetChildren() do
		if child.Name == name then
			count += 1
		end
	end
	return count
end

-- The helper EventService, LeaderboardService and PedestalService still carry (copied from them on 2e4cd91), over
-- the same root and constructor. Net has to share the folder and the remotes with it, whichever runs first.
local function legacyGetEvent(root: any, name: string): any
	assert(Remotes.events[name] == name, "undeclared remote " .. name)
	local folder = root:FindFirstChild("Remotes")
	if folder == nil then
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = root
	end
	local existing = folder:FindFirstChild(name)
	if existing then
		return existing
	end
	local event = Instance.new("RemoteEvent")
	event.Name = name
	event.Parent = folder
	return event
end

local function refused(fn: () -> any): string
	local ok, err = pcall(fn)
	assert(ok == false, "the call must be refused with an error, it returned instead")
	return tostring(err)
end

local cases = {}

function cases.creates_the_remote_once()
	local root = newRoot()
	local new, made = counting()
	local first = Net.getEvent(root, new, "RequestCast")
	assert(first ~= nil, "getEvent returns the remote")
	assert(first.ClassName == "RemoteEvent", "it is a RemoteEvent, got " .. tostring(first.ClassName))
	assert(first.Name == "RequestCast", "named as declared, got " .. tostring(first.Name))
	local folder = root:FindFirstChild("Remotes")
	assert(folder ~= nil and folder.ClassName == "Folder", "it lives in a Folder named Remotes under the root")
	assert(first.Parent == folder, "the remote is <root>/Remotes/RequestCast")
	for _ = 1, 3 do
		assert(Net.getEvent(root, new, "RequestCast") == first, "every call returns the same RemoteEvent")
	end
	assert(childrenNamed(folder, "RequestCast") == 1, "one RequestCast, never a duplicate")
	assert(made.RemoteEvent == 1, "the constructor built one RemoteEvent, got " .. tostring(made.RemoteEvent))
	assert(made.Folder == 1, "and one Folder, got " .. tostring(made.Folder))
end

function cases.refuses_an_undeclared_name()
	local root = newRoot()
	local new, made = counting()
	local message = refused(function()
		return Net.getEvent(root, new, "GiveCoins")
	end)
	assert(string.find(message, "undeclared remote GiveCoins", 1, true), "a clear message, got: " .. message)
	assert(root:FindFirstChild("Remotes") == nil, "a refused name creates nothing, not even the folder")
	assert(next(made) == nil, "the constructor was never called")
	-- Not a string at all: refused with the same clear message, never a concatenation error.
	for _, bad in { 5 :: any, true, {} } do
		local text = refused(function()
			return Net.getEvent(root, new, bad)
		end)
		assert(string.find(text, "undeclared remote", 1, true), "a non-string name is undeclared, got: " .. text)
	end
	local missing = refused(function()
		return Net.getEvent(root, new, nil :: any)
	end)
	assert(string.find(missing, "undeclared remote", 1, true), "nil is undeclared, got: " .. missing)
	-- A key of the declaration tables themselves is not a remote.
	refused(function()
		return Net.getEvent(root, new, "events")
	end)
end

function cases.shares_one_remotes_folder()
	local root = newRoot()
	local new, made = counting()
	local cast = Net.getEvent(root, new, "RequestCast")
	local carry = Net.getEvent(root, new, "CarryCatch")
	local profile = Net.getFunction(root, new, "GetProfile")
	assert(cast ~= nil and carry ~= nil and profile ~= nil, "the three remotes exist")
	assert(cast ~= carry, "two names are two remotes")
	assert(cast.Parent == carry.Parent and carry.Parent == profile.Parent, "all of them share one parent")
	assert(childrenNamed(root, "Remotes") == 1, "one Remotes folder under the root")
	assert(made.Folder == 1, "the folder was built once, got " .. tostring(made.Folder))
	assert(#cast.Parent:GetChildren() == 3, "the folder holds exactly the three remotes")
	-- Another root is another game: nothing is shared across roots.
	local other = newRoot()
	assert(Net.getEvent(other, new, "RequestCast") ~= cast, "a different root gets its own remote")
	assert(#root:FindFirstChild("Remotes"):GetChildren() == 3, "and the first root is untouched")
end

function cases.reuses_a_folder_and_a_remote_that_already_exist()
	local root = newRoot()
	local folder = Instance.new("Folder")
	folder.Name = "Remotes"
	folder.Parent = root
	local existing = Instance.new("RemoteEvent")
	existing.Name = "SellAll"
	existing.Parent = folder
	local new, made = counting()
	assert(Net.getEvent(root, new, "SellAll") == existing, "the remote someone else created is returned")
	assert(next(made) == nil, "nothing was built")
	local fresh = Net.getEvent(root, new, "SellCatch")
	assert(fresh ~= nil and fresh.Parent == folder, "a new remote goes into the folder that was already there")
	assert(made.Folder == nil, "no second folder")
end

function cases.cooperates_with_the_copies_still_in_other_services()
	-- A service with its own copy runs first, then Net.
	local root = newRoot()
	local new, made = counting()
	local theirs = legacyGetEvent(root, "EventStateChanged")
	local same = legacyGetEvent(root, "RequestCast")
	assert(Net.getEvent(root, new, "RequestCast") == same, "Net returns the remote the copy created")
	local mine = Net.getEvent(root, new, "CarryCatch")
	assert(mine ~= nil and mine.Parent == theirs.Parent, "Net uses the folder the copy created")
	assert(made.Folder == nil and made.RemoteEvent == 1, "Net built only the one remote that was missing")
	-- Net runs first, then the copy.
	local root2 = newRoot()
	local first = Net.getEvent(root2, new, "LeaderboardUpdated")
	assert(first ~= nil, "Net creates the remote")
	assert(legacyGetEvent(root2, "LeaderboardUpdated") == first, "the copy returns the remote Net created")
	assert(legacyGetEvent(root2, "ClaimPedestal").Parent == first.Parent, "the copy uses the folder Net created")
	for _, tree in { root, root2 } do
		assert(childrenNamed(tree, "Remotes") == 1, "one Remotes folder in either order")
		local seen: { [string]: boolean } = {}
		for _, child in tree:FindFirstChild("Remotes"):GetChildren() do
			assert(seen[child.Name] == nil, child.Name .. " was created twice")
			seen[child.Name] = true
		end
	end
end

function cases.refuses_a_child_of_the_wrong_class()
	for _, className in { "Folder", "RemoteFunction", "BindableEvent", "UnreliableRemoteEvent" } do
		local root = newRoot()
		local folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = root
		local impostor = Instance.new(className)
		impostor.Name = "RequestCast"
		impostor.Parent = folder
		local new, made = counting()
		local message = refused(function()
			return Net.getEvent(root, new, "RequestCast")
		end)
		assert(string.find(message, "RequestCast", 1, true), "the message names the remote, got: " .. message)
		assert(string.find(message, className, 1, true), "and the class it found, got: " .. message)
		assert(next(made) == nil, "nothing is created next to the impostor")
		assert(#folder:GetChildren() == 1 and impostor.Parent == folder, "the impostor is left alone, not replaced")
	end
end

function cases.refuses_a_remotes_child_that_is_not_a_folder()
	local root = newRoot()
	local impostor = Instance.new("RemoteEvent")
	impostor.Name = "Remotes"
	impostor.Parent = root
	local new, made = counting()
	local message = refused(function()
		return Net.getEvent(root, new, "RequestCast")
	end)
	assert(string.find(message, "Remotes", 1, true), "the message names the folder, got: " .. message)
	assert(string.find(message, "RemoteEvent", 1, true), "and the class it found, got: " .. message)
	assert(next(made) == nil and #impostor:GetChildren() == 0, "nothing is created inside or beside it")
end

function cases.does_not_hand_out_a_function_as_an_event()
	local root = newRoot()
	local new, made = counting()
	for name in Remotes.functions do
		local message = refused(function()
			return Net.getEvent(root, new, name)
		end)
		assert(string.find(message, "RemoteFunction", 1, true), name .. ": the message says why, got: " .. message)
	end
	for _, name in { "RequestCast", "ProfileUpdated" } do
		local message = refused(function()
			return Net.getFunction(root, new, name)
		end)
		assert(string.find(message, "RemoteEvent", 1, true), name .. ": the message says why, got: " .. message)
	end
	assert(next(made) == nil and root:FindFirstChild("Remotes") == nil, "nothing was created")
end

function cases.get_function_creates_the_remote_function_once()
	local root = newRoot()
	local new, made = counting()
	local first = Net.getFunction(root, new, "GetProfile")
	assert(first ~= nil and first.ClassName == "RemoteFunction", "getFunction returns a RemoteFunction")
	assert(
		first.Name == "GetProfile" and first.Parent == root:FindFirstChild("Remotes"),
		"at <root>/Remotes/GetProfile"
	)
	assert(Net.getFunction(root, new, "GetProfile") == first, "the same one on every call")
	assert(made.RemoteFunction == 1 and made.Folder == 1, "built once")
	local message = refused(function()
		return Net.getFunction(root, new, "GetCoins")
	end)
	assert(string.find(message, "undeclared remote GetCoins", 1, true), "a clear message, got: " .. message)
	-- An event sitting where the function should be is refused, not returned.
	local root2 = newRoot()
	local event = Net.getEvent(root2, new, "RequestCast")
	event.Name = "GetBestiary"
	local wrong = refused(function()
		return Net.getFunction(root2, new, "GetBestiary")
	end)
	assert(string.find(wrong, "RemoteEvent", 1, true), "the message names the class it found, got: " .. wrong)
end

function cases.creates_every_declared_remote()
	local root = newRoot()
	local new = counting()
	local total = 0
	for key, name in Remotes.events do
		assert(key == name, "Remotes.events." .. key .. " must be its own name")
		assert(Remotes.functions[name] == nil, name .. " is declared as an event and as a function")
		assert(Net.getEvent(root, new, name).ClassName == "RemoteEvent", name .. " is created as a RemoteEvent")
		total += 1
	end
	for key, name in Remotes.functions do
		assert(key == name, "Remotes.functions." .. key .. " must be its own name")
		assert(Net.getFunction(root, new, name).ClassName == "RemoteFunction", name .. " is a RemoteFunction")
		total += 1
	end
	assert(total > 0, "the declaration is not empty")
	local got = #root:FindFirstChild("Remotes"):GetChildren()
	assert(got == total, "one Instance per declared remote: " .. got .. " for " .. total)
end

function cases.takes_the_declaration_as_an_optional_fourth_argument()
	local declared = { events = { Ping = "Ping" }, functions = { Ask = "Ask" } }
	local root = newRoot()
	local new = counting()
	local ping = Net.getEvent(root, new, "Ping", declared)
	assert(ping ~= nil and ping.ClassName == "RemoteEvent" and ping.Name == "Ping", "an injected event is created")
	local ask = Net.getFunction(root, new, "Ask", declared)
	assert(ask ~= nil and ask.ClassName == "RemoteFunction", "an injected function is created")
	refused(function()
		return Net.getEvent(root, new, "RequestCast", declared) -- real, but not in this declaration
	end)
	refused(function()
		return Net.getEvent(root, new, "Ping") -- without the fourth argument the real Remotes.luau decides
	end)
	-- A key that maps to another name is not a declaration of that key.
	refused(function()
		return Net.getEvent(root, new, "Alias", { events = { Alias = "Ping" }, functions = {} })
	end)
end

return cases
