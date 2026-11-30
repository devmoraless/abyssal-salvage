--!strict
-- ClientState (AS-039): the one client-side copy of the profile fields the UI shows. One script connects to
-- ProfileUpdated and calls `apply`; the HUD and the fishing controller read from the store, so who started first no
-- longer decides who got the event the server fires when the profile loads.
local fs = require("@lune/fs")
local ClientState = require("../src/shared/ClientState")
local EquipmentConfig = require("../src/shared/Config/EquipmentConfig")
local Profile = require("../src/shared/Profile")

local TOP_LEVEL = #EquipmentConfig.harpoons

-- A store that collects what it logs instead of printing it.
local function newStore(): (any, { string })
	local logged: { string } = {}
	local store = ClientState.new(function(message: string)
		table.insert(logged, message)
	end)
	return store, logged
end

-- A subscriber that remembers every value it was called with.
local function recorder(): ({ any }, (value: any) -> ())
	local seen: { any } = {}
	return seen, function(value: any)
		table.insert(seen, value)
	end
end

local function same(value: any, coins: number, level: number): boolean
	return type(value) == "table" and value.coins == coins and value.harpoonLevel == level
end

-- The repo root, from wherever the runner was started (`lune run tests` runs from the root; this also works from tests/).
local function repoRoot(): string
	for _, candidate in { ".", "..", "../.." } do
		if fs.isDir(candidate .. "/src/client") and fs.isDir(candidate .. "/tests") then
			return candidate
		end
	end
	error("the repo root (the folder with src/client and tests) was not found from the working directory")
end

local function luauFilesUnder(dir: string, into: { string })
	for _, entry in fs.readDir(dir) do
		local path = dir .. "/" .. entry
		if fs.isDir(path) then
			luauFilesUnder(path, into)
		elseif string.match(entry, "%.luau$") or string.match(entry, "%.lua$") then
			table.insert(into, path)
		end
	end
end

-- The code of a source file without its `--` comments (line and block), so a name in a comment is not counted.
local function withoutComments(source: string): string
	local code = string.gsub(source, "%-%-%[(=*)%[.-%]%1%]", "")
	code = string.gsub(code, "%-%-[^\n]*", "")
	return code
end

local function countOf(text: string, needle: string): number
	local n, from = 0, 1
	while true do
		local at, to = string.find(text, needle, from, true)
		if at == nil then
			return n
		end
		n += 1
		from = (to :: number) + 1
	end
end

local tests = {}

function tests.a_late_subscriber_gets_the_current_value()
	local store = newStore()
	-- The load-time event arrives before anyone subscribed (the fishing controller is still waiting for its remotes).
	assert(store.apply({ coins = 340, harpoonLevel = 3 }) == true, "a valid payload is applied")
	local seen, listen = recorder()
	store.subscribe(listen)
	assert(#seen == 1, "the subscriber is called at once, expected 1 call, got " .. #seen)
	assert(same(seen[1], 340, 3), "and it is called with the value that arrived before it subscribed")
	assert(same(store.get(), 340, 3), "get() reads the same value synchronously")
	-- A second late one, after another update: it gets the newest value only.
	store.apply({ coins = 500, harpoonLevel = 4 })
	local later, listenLater = recorder()
	store.subscribe(listenLater)
	assert(#later == 1 and same(later[1], 500, 4), "a later subscriber gets only the newest value")
end

function tests.every_subscriber_hears_an_update()
	local store = newStore()
	local hud, listenHud = recorder()
	local fishing, listenFishing = recorder()
	local third, listenThird = recorder()
	store.subscribe(listenHud)
	store.subscribe(listenFishing)
	store.subscribe(listenThird)
	store.apply({ coins = 75, harpoonLevel = 2 })
	for name, seen in { hud = hud, fishing = fishing, third = third } do
		assert(#seen == 2, name .. " expected the replay and the update (2 calls), got " .. #seen)
		assert(same(seen[2], 75, 2), name .. " did not hear the update")
	end
	store.apply({ coins = 80, harpoonLevel = 2 })
	for name, seen in { hud = hud, fishing = fishing, third = third } do
		assert(#seen == 3 and same(seen[3], 80, 2), name .. " did not hear the second update")
	end
end

function tests.a_bad_payload_keeps_the_previous_value()
	local store = newStore()
	store.apply({ coins = 120, harpoonLevel = 2 })
	local seen, listen = recorder()
	store.subscribe(listen)
	local nan = 0 / 0
	local bad: { any } = {
		"coins",
		42,
		true,
		function() end,
		{},
		{ coins = "999", harpoonLevel = "5" },
		{ coins = nan, harpoonLevel = nan },
		{ coins = math.huge, harpoonLevel = math.huge },
		{ coins = -math.huge, harpoonLevel = -math.huge },
		{ coins = -1, harpoonLevel = 0 },
		{ coins = 10.5, harpoonLevel = 2.5 },
		{ coins = {}, harpoonLevel = {} },
		{ coins = true, harpoonLevel = false },
		{ harpoonLevel = TOP_LEVEL + 1 },
		{ harpoonLevel = -3 },
		{ Coins = 1, HarpoonLevel = 3 },
		{ 999, 5 },
	}
	for index, payload in bad do
		assert(store.apply(payload) == false, "bad payload " .. index .. " was reported as a change")
		assert(same(store.get(), 120, 2), "bad payload " .. index .. " changed the value")
	end
	assert(store.apply(nil) == false and same(store.get(), 120, 2), "a nil payload changes nothing")
	assert(#seen == 1, "no subscriber is told about a payload that changed nothing, got " .. #seen .. " calls")
end

function tests.before_any_payload_the_value_is_the_defaults()
	local store = newStore()
	local defaults = Profile.default()
	assert(same(store.get(), 0, 1), "get() before any payload is 0 coins and harpoon level 1")
	assert(
		same(store.get(), defaults.coins, defaults.harpoonLevel),
		"the defaults are the values a new profile starts with"
	)
	-- A subscriber gets them at once: the HUD draws `$ 0` and level 1 anyway, the fishing controller starts at level 1.
	local seen, listen = recorder()
	store.subscribe(listen)
	assert(#seen == 1 and same(seen[1], 0, 1), "a subscriber gets the defaults straight away")
	-- A new player's first payload equals the defaults: nothing changed, nobody is told again.
	assert(store.apply({ coins = 0, harpoonLevel = 1 }) == false, "a first payload equal to the defaults is no change")
	assert(#seen == 1, "and it notifies nobody")
end

function tests.a_partly_valid_payload_applies_only_the_valid_field()
	local store = newStore()
	store.apply({ coins = 10, harpoonLevel = 2 })
	local seen, listen = recorder()
	store.subscribe(listen)
	assert(store.apply({ coins = 55 }) == true, "coins alone is applied")
	assert(same(store.get(), 55, 2), "a missing level keeps the previous level")
	assert(store.apply({ harpoonLevel = 3 }) == true, "the level alone is applied")
	assert(same(store.get(), 55, 3), "missing coins keep the previous coins")
	assert(store.apply({ coins = "many", harpoonLevel = 4 }) == true, "a valid level next to bad coins is applied")
	assert(same(store.get(), 55, 4), "bad coins keep the previous coins")
	assert(store.apply({ coins = 60, harpoonLevel = 99 }) == true, "valid coins next to a bad level are applied")
	assert(same(store.get(), 60, 4), "a level that is not a harpoon keeps the previous level")
	assert(#seen == 5, "the replay and one call per change, got " .. #seen)
	-- Fields the store does not know never get in.
	store.apply({ coins = 61, harpoonLevel = 4, inventory = { "fish" }, version = 9 })
	local value: any = store.get()
	assert(value.inventory == nil and value.version == nil, "an unknown field is not stored")
end

function tests.the_level_range_is_the_one_in_equipment_config()
	local store = newStore()
	for level = 1, TOP_LEVEL do
		store.apply({ harpoonLevel = level })
		assert(store.get().harpoonLevel == level, "level " .. level .. " is a harpoon and is accepted")
	end
	assert(store.apply({ harpoonLevel = TOP_LEVEL + 1 }) == false, "one past the top level is refused")
	assert(store.get().harpoonLevel == TOP_LEVEL, "and the top level stays")
	assert(store.apply({ coins = 0 }) == false or store.get().coins == 0, "zero coins is a valid amount")
	store.apply({ coins = 2 ^ 40 })
	assert(store.get().coins == 2 ^ 40, "a large whole amount is accepted")
end

function tests.what_the_server_sends_is_accepted_as_is()
	local store = newStore()
	local profile = Profile.default()
	profile.coins = 1234
	profile.harpoonLevel = TOP_LEVEL
	local payload = Profile.uiFields(profile)
	assert(store.apply(payload) == true, "the payload of Profile.uiFields is applied")
	assert(same(store.get(), 1234, TOP_LEVEL), "with both of its fields")
	-- The store keeps its own copy: changing the payload afterwards does not reach it.
	payload.coins = 1
	assert(store.get().coins == 1234, "the store does not keep the payload table")
end

function tests.an_unchanged_update_notifies_nobody()
	local store = newStore()
	store.apply({ coins = 9, harpoonLevel = 2 })
	local seen, listen = recorder()
	store.subscribe(listen)
	assert(store.apply({ coins = 9, harpoonLevel = 2 }) == false, "the same values again are no change")
	assert(store.apply({ coins = 9 }) == false, "the same coins alone are no change")
	assert(#seen == 1, "only the replay was delivered, got " .. #seen)
	assert(store.apply({ coins = 10, harpoonLevel = 2 }) == true, "a real change is one")
	assert(#seen == 2, "and it is delivered once")
end

function tests.a_subscriber_that_errors_does_not_stop_the_others()
	local store, logged = newStore()
	local before, listenBefore = recorder()
	local after, listenAfter = recorder()
	store.subscribe(listenBefore)
	local unsubscribeBroken = store.subscribe(function(_value: any)
		error("the HUD is gone")
	end)
	assert(type(unsubscribeBroken) == "function", "subscribe returns even when the replay errors")
	assert(#logged == 1, "the error in the replay is logged, got " .. #logged .. " lines")
	store.subscribe(listenAfter)
	local ok, result = pcall(store.apply, { coins = 5, harpoonLevel = 2 })
	assert(ok and result == true, "apply does not throw when a subscriber does: " .. tostring(result))
	assert(same(store.get(), 5, 2), "the value is stored all the same")
	assert(#before == 2 and same(before[2], 5, 2), "the subscriber before the broken one heard it")
	assert(#after == 2 and same(after[2], 5, 2), "the subscriber after the broken one heard it")
	assert(#logged == 2, "the error in the update is logged too")
	assert(string.find(logged[2], "the HUD is gone", 1, true) ~= nil, "the log line carries the error: " .. logged[2])
	-- The broken one stays subscribed (it is called again) until it unsubscribes.
	store.apply({ coins = 6 })
	assert(#logged == 3, "the broken subscriber is still called")
	unsubscribeBroken()
	store.apply({ coins = 7 })
	assert(#logged == 3 and #after == 4, "and no longer after it unsubscribes")
end

function tests.unsubscribing_stops_the_updates()
	local store = newStore()
	local kept, listenKept = recorder()
	local gone, listenGone = recorder()
	store.subscribe(listenKept)
	local unsubscribe = store.subscribe(listenGone)
	store.apply({ coins = 1 })
	unsubscribe()
	unsubscribe() -- twice is harmless
	store.apply({ coins = 2 })
	assert(#gone == 2, "nothing after unsubscribing (the replay and one update), got " .. #gone)
	assert(#kept == 3 and same(kept[3], 2, 1), "the other subscriber is untouched")
	-- The same function subscribed twice is two subscriptions; ending one keeps the other.
	local twice, listenTwice = recorder()
	local first = store.subscribe(listenTwice)
	store.subscribe(listenTwice)
	first()
	store.apply({ coins = 3 })
	assert(#twice == 3, "two replays and one update for the subscription that is left, got " .. #twice)
end

function tests.changing_the_subscribers_during_a_notification_is_safe()
	local store = newStore()
	local calls: { string } = {}
	local late, listenLate = recorder()
	local unsubscribeSecond: () -> () = function() end
	local armed = false
	store.subscribe(function(_value: any)
		table.insert(calls, "first")
		if armed then
			armed = false
			unsubscribeSecond() -- removes the next one while the list is being walked
			store.subscribe(listenLate) -- and adds one
		end
	end)
	unsubscribeSecond = store.subscribe(function(_value: any)
		table.insert(calls, "second")
	end)
	store.subscribe(function(_value: any)
		table.insert(calls, "third")
	end)
	table.clear(calls)
	armed = true
	store.apply({ coins = 8 })
	assert(table.concat(calls, ",") == "first,third", "expected first,third, got " .. table.concat(calls, ","))
	assert(#late == 1 and same(late[1], 8, 1), "the one added meanwhile got its replay once, not the update twice")
	table.clear(calls)
	store.apply({ coins = 9 })
	assert(table.concat(calls, ",") == "first,third", "the removed one stays removed: " .. table.concat(calls, ","))
	assert(#late == 2 and same(late[2], 9, 1), "and the added one hears the next update")
end

function tests.an_update_made_by_a_subscriber_leaves_everyone_on_the_newest_value()
	local store = newStore()
	local last: { [string]: any } = {}
	store.subscribe(function(value: any)
		last.first = value
		if value.coins == 1 then
			store.apply({ coins = 2 }) -- a subscriber that reacts by updating again
		end
	end)
	store.subscribe(function(value: any)
		last.second = value
	end)
	store.apply({ coins = 1 })
	assert(same(store.get(), 2, 1), "the inner update won")
	assert(same(last.first, 2, 1), "the first subscriber ends on the newest value")
	assert(same(last.second, 2, 1), "the second is not left on the older value")
end

function tests.a_reader_cannot_change_the_stored_value()
	local store = newStore()
	store.apply({ coins = 40, harpoonLevel = 2 })
	local handed: any = nil
	store.subscribe(function(value: any)
		handed = value
	end)
	for _, value in { store.get(), handed } do
		pcall(function()
			value.coins = 999999
			value.harpoonLevel = 5
		end)
	end
	assert(same(store.get(), 40, 2), "writing to a value that was handed out does not change the store")
end

function tests.subscribing_something_that_is_not_a_function_is_an_error()
	local store = newStore()
	for _, bad in { 5, "callback", {}, true } :: { any } do
		assert(not pcall(store.subscribe, bad), "subscribe accepted " .. typeof(bad))
	end
	assert(not pcall(store.subscribe, nil), "subscribe accepted nil")
	assert(store.apply({ coins = 1 }) == true, "and the store still works")
end

function tests.stores_are_separate_and_the_module_is_the_shared_one()
	local a = newStore()
	local b = newStore()
	a.apply({ coins = 11, harpoonLevel = 2 })
	assert(same(b.get(), 0, 1), "one store does not see another's value")
	-- The module itself is the instance every client script shares. Leave it as it was found.
	assert(type(ClientState.get) == "function" and type(ClientState.apply) == "function", "the module is a store")
	assert(type(ClientState.subscribe) == "function", "with subscribe")
	local seen, listen = recorder()
	local unsubscribe = ClientState.subscribe(listen)
	assert(#seen == 1 and same(seen[1], ClientState.get().coins, ClientState.get().harpoonLevel), "it replays")
	unsubscribe()
	assert(same(ClientState.get(), 0, 1), "no test wrote to the shared store")
end

-- Keeps the bug fixed: a second connection to ProfileUpdated would again split the queued load-time event.
-- Limits of a check that reads text: it sees only src/client; it finds the name ProfileUpdated written in code (as a
-- string or as a field, comments removed), so a name built at run time or a remote reached without its name would
-- pass; the comment remover is plain pattern matching, so a `--` inside a string hides the rest of that line. It does
-- not prove the connection happens at run time: that is the Studio check of the task (docs/playtest.md item 1.5).
function tests.only_one_client_file_connects_to_profile_updated()
	local root = repoRoot()
	local files: { string } = {}
	luauFilesUnder(root .. "/src/client", files)
	assert(#files >= 5, "expected the client sources under src/client, found " .. #files .. " files")
	local owner = root .. "/src/client/Controllers/HudController.luau"
	local mentions: { string } = {}
	for _, path in files do
		if string.find(withoutComments(fs.readFile(path)), "ProfileUpdated", 1, true) then
			table.insert(mentions, path)
		end
	end
	table.sort(mentions)
	assert(
		#mentions == 1 and mentions[1] == owner,
		"only HudController.luau may name ProfileUpdated in code, found: " .. table.concat(mentions, ", ")
	)
	local code = withoutComments(fs.readFile(owner))
	assert(countOf(code, "OnClientEvent") == 1, "HudController connects to exactly one remote")
	assert(countOf(code, "OnClientEvent:Connect(ClientState.apply)") == 1, "and hands its payload to ClientState.apply")
	-- The two consumers read the store.
	for _, path in { root .. "/src/client/Controllers/FishingController.luau", root .. "/src/client/ui/hud/init.luau" } do
		local consumer = withoutComments(fs.readFile(path))
		assert(
			string.find(consumer, 'WaitForChild("ClientState")', 1, true) ~= nil,
			path .. " does not require ClientState"
		)
		assert(
			string.find(consumer, "ClientState.get(", 1, true) ~= nil
				or string.find(consumer, "ClientState.subscribe(", 1, true) ~= nil,
			path .. " does not read ClientState"
		)
	end
end

return tests
