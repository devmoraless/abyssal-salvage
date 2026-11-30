--!strict
-- The one place that creates the remotes (plan.md, Contracts: the server creates them, the client waits for them).
-- Net is pure: the root (ReplicatedStorage in the engine) and the constructor (Instance.new) are passed in, so these
-- tests run it over real Instances from @lune/roblox. The services that call it cannot be loaded by Lune.
local fs = require("@lune/fs")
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

-- AS-040: Net is the only code that creates a remote. The services cannot be loaded by Lune, so this reads their
-- source text (paths from the repository root, the working directory of `lune run tests`, as in fishing.spec).
local SERVICES_DIR = "src/server/Services"
local REMOTE_CLASSES = { "RemoteEvent", "RemoteFunction", "UnreliableRemoteEvent" }
local HELPER_NAMES = { "getEvent", "getFunction", "getRemote" }
local REMOTE_USES = { "OnServerEvent", "OnServerInvoke", "FireClient", "FireAllClients", "InvokeClient" }
local QUOTE = "[\"'`]"

-- The source with every comment removed (line comments and --[[ ]] / --[=[ ]=] blocks) and every line break kept, so
-- a line number in the result is the line number in the file. Strings stay: the class names live in them.
local function withoutComments(source: string): string
	local out: { string } = {}
	local i, n = 1, #source
	while i <= n do
		local c = string.sub(source, i, i)
		local blockLevel = if c == "-" then string.match(source, "^%-%-%[(=*)%[", i) else nil
		local longLevel = if c == "[" then string.match(source, "^%[(=*)%[", i) else nil
		if blockLevel then
			local _, last = string.find(source, "]" .. blockLevel .. "]", i, true)
			local stop = last or n
			for _ in string.gmatch(string.sub(source, i, stop), "\n") do
				table.insert(out, "\n")
			end
			i = stop + 1
		elseif c == "-" and string.sub(source, i, i + 1) == "--" then
			i = string.find(source, "\n", i, true) or n + 1
		elseif c == '"' or c == "'" or c == "`" then
			local j = i + 1
			while j <= n do
				local d = string.sub(source, j, j)
				if d == "\\" then
					j += 2
				elseif d == c or d == "\n" then
					break
				else
					j += 1
				end
			end
			table.insert(out, string.sub(source, i, j))
			i = j + 1
		elseif longLevel then
			local _, last = string.find(source, "]" .. longLevel .. "]", i, true)
			local stop = last or n
			table.insert(out, string.sub(source, i, stop))
			i = stop + 1
		else
			table.insert(out, c)
			i += 1
		end
	end
	return table.concat(out)
end

-- Every way a service source gets a remote without Net, as "line N: what". Empty when the file is clean.
--   1. Instance.new with a remote class written as a literal (any quote, with or without parentheses);
--   2. a folder named "Remotes" (`.Name = "Remotes"`): Net owns that folder;
--   3. a local helper called getEvent, getFunction or getRemote: the call is Net.getEvent(ReplicatedStorage,
--      Instance.new, name), written where the remote is needed;
--   4. a file that listens to or fires a remote and never calls Net.getEvent or Net.getFunction.
-- Limits of a text check: a class name that reaches Instance.new through a variable or a concatenation, a remote
-- cloned from another Instance and a constructor hidden behind an alias (`local new = Instance.new`) are not seen;
-- rule 4 still catches a file that does any of these without calling Net at all. Comments are ignored, and
-- Net.getEvent(ReplicatedStorage, Instance.new, name) is not a finding: it passes Instance.new with no class.
local function remotesMadeWithoutNet(source: string): { string }
	local found: { string } = {}
	local code = withoutComments(source)
	local usesNet = string.find(code, "Net%.getEvent") ~= nil or string.find(code, "Net%.getFunction") ~= nil
	local lineNumber = 0
	local reportedUse = false
	for line in string.gmatch(code .. "\n", "(.-)\r?\n") do
		lineNumber += 1
		for _, className in REMOTE_CLASSES do
			if string.find(line, "Instance%.new%s*%(?%s*" .. QUOTE .. className .. QUOTE) then
				table.insert(found, `line {lineNumber}: creates a {className} itself`)
			end
		end
		if string.find(line, "%.Name%s*=%s*" .. QUOTE .. "Remotes" .. QUOTE) then
			table.insert(found, `line {lineNumber}: names a folder Remotes itself`)
		end
		for _, helper in HELPER_NAMES do
			if
				string.find(line, "function%s+" .. helper .. "%s*[%(<]")
				or string.find(line, "local%s+" .. helper .. "%s*[=:]")
			then
				table.insert(found, `line {lineNumber}: has a local {helper} helper`)
			end
		end
		if not usesNet and not reportedUse then
			for _, use in REMOTE_USES do
				if string.find(line, use, 1, true) then
					table.insert(found, `line {lineNumber}: uses {use} and never calls Net.getEvent or Net.getFunction`)
					reportedUse = true
					break
				end
			end
		end
	end
	return found
end

function cases.no_service_creates_a_remote_by_itself()
	assert(fs.isDir(SERVICES_DIR), SERVICES_DIR .. " must be readable: run the tests from the repository root")
	local names: { string } = {}
	for _, name in fs.readDir(SERVICES_DIR) do
		if string.match(name, "%.luau$") then
			table.insert(names, name)
		end
	end
	table.sort(names)
	assert(#names >= 10, "expected the services under " .. SERVICES_DIR .. ", read only " .. #names .. " files")
	local problems: { string } = {}
	local throughNet = 0
	for _, name in names do
		local source = fs.readFile(SERVICES_DIR .. "/" .. name)
		if string.find(withoutComments(source), "Net%.get") then
			throughNet += 1
		end
		for _, finding in remotesMadeWithoutNet(source) do
			table.insert(problems, SERVICES_DIR .. "/" .. name .. " " .. finding)
		end
	end
	-- error(message, 0), not assert: a message that carries a position is cut near 500 characters, and every file
	-- and line has to reach the reader.
	if #problems > 0 then
		error(
			"assertion failed: "
				.. #problems
				.. " places get a remote without Net (use Net.getEvent(ReplicatedStorage, Instance.new, name)):\n  "
				.. table.concat(problems, "\n  "),
			0
		)
	end
	-- The scan read real service code: remotes do go through Net.
	assert(throughNet > 0, "no service under " .. SERVICES_DIR .. " calls Net: the scan did not read the real services")
end

-- The check above is only as good as its patterns: each way of making a remote is caught, on its line, and what
-- is allowed (comments, the Net call, other Instances) is not.
function cases.the_source_check_catches_each_way_and_ignores_comments()
	local function expect(source: string, wanted: { string })
		local got = table.concat(remotesMadeWithoutNet(source), " | ")
		local want = table.concat(wanted, " | ")
		if got ~= want then
			error("assertion failed: for\n" .. source .. "\nexpected [" .. want .. "], got [" .. got .. "]", 0)
		end
	end
	local net = "local e = Net.getEvent(ReplicatedStorage, Instance.new, name)\n"
	expect(net .. 'local r = Instance.new("RemoteEvent")', { "line 2: creates a RemoteEvent itself" })
	expect(net .. "\n\nlocal r = Instance.new('RemoteFunction')", { "line 4: creates a RemoteFunction itself" })
	expect(
		net .. 'local r = Instance.new "UnreliableRemoteEvent"',
		{ "line 2: creates a UnreliableRemoteEvent itself" }
	)
	expect(net .. 'local r = Instance.new( "RemoteEvent", folder )', { "line 2: creates a RemoteEvent itself" })
	expect(net .. "local r = Instance.new(`RemoteFunction`)", { "line 2: creates a RemoteFunction itself" })
	expect(net .. 'folder.Name = "Remotes"', { "line 2: names a folder Remotes itself" })
	expect(net .. "local function getEvent(name: string): RemoteEvent\nend", { "line 2: has a local getEvent helper" })
	expect(net .. "local getFunction = function() end", { "line 2: has a local getFunction helper" })
	expect(
		"local remote = ReplicatedStorage.Remotes.SellAll\nremote.OnServerEvent:Connect(onSellAll)",
		{ "line 2: uses OnServerEvent and never calls Net.getEvent or Net.getFunction" }
	)
	expect("-- Net.getEvent is how it should be done\nremote:FireAllClients(1)\nremote:FireClient(p)", {
		"line 2: uses FireAllClients and never calls Net.getEvent or Net.getFunction",
	})
	-- A block comment hides nothing after it and keeps the line numbers.
	expect(net .. '--[[ old:\nInstance.new("RemoteEvent")\n]] local r = Instance.new("RemoteEvent")', {
		"line 4: creates a RemoteEvent itself",
	})
	-- Allowed.
	expect(net, {})
	expect(net .. 'Net.getEvent(ReplicatedStorage, Instance.new, "SellAll").OnServerEvent:Connect(onSellAll)', {})
	expect('local ok, e = pcall(Net.getEvent, ReplicatedStorage, Instance.new, "ProfileUpdated")\ne:FireClient(p)', {})
	expect('Net.getFunction(ReplicatedStorage, Instance.new, "GetBestiary").OnServerInvoke = onInvoke', {})
	expect(net .. '-- Instance.new("RemoteEvent") was here\nlocal x = 1 -- folder.Name = "Remotes"', {})
	expect(net .. '--[=[\nInstance.new("RemoteFunction")\nlocal function getEvent() end\n]=]', {})
	expect(
		net .. 'local part = Instance.new("Part")\nlocal folder = Instance.new("Folder")\nfolder.Name = "Trophies"',
		{}
	)
	expect(net .. 'local Remotes = require(Shared:WaitForChild("Remotes"))\nprint("-- not a comment")', {})
	expect("local function getTitle(player: Player): string?\nend\nfunction Service.getEventState() end", {})
end

return cases
