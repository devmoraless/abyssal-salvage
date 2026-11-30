--!strict
local EquipmentConfig = require("../src/shared/Config/EquipmentConfig")
local Profile = require("../src/shared/Profile")

local function fish(id: string, speciesId: string, kg: number, mutationId: string): any
	return { id = id, speciesId = speciesId, kg = kg, mutationId = mutationId, value = 10, caughtAt = 1000 }
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

-- A deep copy and a deep comparison, to prove a function left the profile exactly as it was.
local function deepCopy(value: any): any
	if type(value) ~= "table" then
		return value
	end
	local copy = {}
	for k, v in value do
		copy[k] = deepCopy(v)
	end
	return copy
end

local function deepEqual(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b or (a ~= a and b ~= b) -- NaN is equal to NaN here
	end
	for k, v in a do
		if not deepEqual(v, b[k]) then
			return false
		end
	end
	for k in b do
		if a[k] == nil then
			return false
		end
	end
	return true
end

-- uiFields must answer exactly { coins = number, harpoonLevel = number }: a plain table with those two keys.
local function assertUiFields(fields: any, coins: number, harpoonLevel: number, what: string)
	assert(type(fields) == "table", what .. ": a table")
	assert(getmetatable(fields) == nil, what .. ": a plain table, no metatable")
	assert(count(fields) == 2, what .. ": exactly two keys, got " .. count(fields))
	assert(fields.coins == coins, `{what}: coins {tostring(fields.coins)}, expected {coins}`)
	assert(
		fields.harpoonLevel == harpoonLevel,
		`{what}: harpoonLevel {tostring(fields.harpoonLevel)}, expected {harpoonLevel}`
	)
end

return {
	new_player_gets_a_default_v1_profile = function()
		local p = Profile.default()
		assert(p.version == 1, "version 1")
		assert(p.coins == 0, "starts with no coins")
		assert(p.harpoonLevel == 1, "starts with the rusty harpoon")
		assert(#p.inventory == 0 and p.carried == nil, "empty inventory, nothing carried")
		assert(
			count(p.records) == 0 and count(p.bestiary) == 0 and count(p.purchases) == 0,
			"no records, bestiary or purchases"
		)
		assert(p.streak.day == 0 and p.streak.lastUtcDay == 0, "streak at zero")
		assert(p.stats.totalCatches == 0 and p.stats.heaviestKg == 0, "stats at zero")
		local other = Profile.default()
		other.inventory[1] = fish("x", "LanternFish", 5, "Normal")
		other.stats.totalCatches = 9
		assert(#p.inventory == 0 and p.stats.totalCatches == 0, "two defaults never share tables")
	end,

	add_catch_updates_record_and_bestiary = function()
		local p = Profile.default()
		local first = Profile.addCatch(p, fish("a", "LanternFish", 10, "Normal"), { inventoryCap = 5 })
		assert(first.ok and first.isRecord, "the first catch of a species is a record")
		local lighter = Profile.addCatch(p, fish("b", "LanternFish", 8, "Corrupt"), { inventoryCap = 5 })
		assert(lighter.ok and not lighter.isRecord, "a lighter catch is not a record")
		local heavier = Profile.addCatch(p, fish("c", "LanternFish", 12.5, "Normal"), { inventoryCap = 5 })
		assert(heavier.ok and heavier.isRecord, "a heavier catch is a record")
		assert(p.records.LanternFish == 12.5, "record keeps the heaviest kg")
		assert(#p.inventory == 3, "all three are in the inventory")
		local entry = p.bestiary.LanternFish
		assert(entry.count == 3, "bestiary counts every catch")
		assert(entry.mutations.Normal == true and entry.mutations.Corrupt == true, "bestiary remembers each mutation")
		assert(entry.mutations.Colossal == nil, "and only the ones caught")
		assert(p.stats.totalCatches == 3 and p.stats.heaviestKg == 12.5, "stats follow")
		Profile.addCatch(p, fish("d", "VoidDragon", 2000, "Colossal"), { inventoryCap = 5 })
		assert(p.stats.heaviestKg == 2000 and p.records.VoidDragon == 2000, "heaviest across species")
	end,

	inventory_full_refuses_a_catch_without_infinite_storage = function()
		local p = Profile.default()
		for i = 1, 2 do
			assert(Profile.addCatch(p, fish("f" .. i, "NeonRay", 20 + i, "Normal"), { inventoryCap = 2 }).ok, "fits")
		end
		local refused = Profile.addCatch(p, fish("f3", "NeonRay", 60, "Colossal"), { inventoryCap = 2 })
		assert(not refused.ok and refused.reason == "inventory_full", "refused when full")
		assert(#p.inventory == 2, "the inventory did not grow")
		assert(p.records.NeonRay == 22 and p.stats.totalCatches == 2, "a refused catch changes no record or stat")
		assert(p.bestiary.NeonRay.mutations.Colossal == nil, "nor the bestiary")
		local rich =
			Profile.addCatch(p, fish("f4", "NeonRay", 61, "Normal"), { inventoryCap = 2, infiniteStorage = true })
		assert(rich.ok and #p.inventory == 3, "InfiniteStorage ignores the cap")
	end,

	add_catch_rejects_invalid_and_duplicate_fish = function()
		local p = Profile.default()
		local opts = { inventoryCap = 5 }
		assert(not Profile.addCatch(p, fish("a", "LanternFish", 0, "Normal"), opts).ok, "zero kg")
		assert(not Profile.addCatch(p, fish("a", "LanternFish", -3, "Normal"), opts).ok, "negative kg")
		assert(not Profile.addCatch(p, fish("a", "LanternFish", 0 / 0, "Normal"), opts).ok, "NaN kg")
		assert(not Profile.addCatch(p, fish("a", "LanternFish", math.huge, "Normal"), opts).ok, "infinite kg")
		assert(not Profile.addCatch(p, { id = "a" } :: any, opts).ok, "missing fields")
		assert(#p.inventory == 0 and p.stats.totalCatches == 0, "nothing was added")
		assert(Profile.addCatch(p, fish("a", "LanternFish", 5, "Normal"), opts).ok, "valid fish")
		local again = Profile.addCatch(p, fish("a", "LanternFish", 5, "Normal"), opts)
		assert(not again.ok and again.reason == "duplicate_fish", "the same id twice is refused")
		assert(p.stats.totalCatches == 1, "and not counted twice")
	end,

	migrate_accepts_v1_fills_missing_fields_and_refuses_newer_versions = function()
		local fromDisk = { version = 1, coins = 250, harpoonLevel = 3, inventory = {}, records = { NeonRay = 40 } }
		local p, err = Profile.migrate(fromDisk)
		assert(p ~= nil and err == nil, "a v1 profile loads")
		assert(p.coins == 250 and p.harpoonLevel == 3 and p.records.NeonRay == 40, "its data is kept")
		assert(
			p.stats ~= nil and p.streak ~= nil and p.purchases ~= nil and p.bestiary ~= nil,
			"missing fields are filled"
		)
		local fresh = Profile.migrate(nil)
		assert(fresh ~= nil and fresh.version == 1, "no data means a new profile")
		local newer, why = Profile.migrate({ version = 2, coins = 1 })
		assert(newer == nil and why ~= nil, "a profile from a newer version is refused, never downgraded")
		local junk = Profile.migrate("hello" :: any)
		assert(junk == nil, "not a table")
		assert(Profile.migrate({ coins = 1 }) == nil, "no version")
		for from in Profile.migrations do
			assert(from < Profile.VERSION, "a migration goes from an older version")
		end
	end,

	migrate_refuses_malformed_nested_data_and_fills_missing_subfields = function()
		local p = Profile.migrate({ version = 1, stats = {}, streak = {} })
		assert(p ~= nil and p.stats.totalCatches == 0 and p.stats.heaviestKg == 0, "missing stats are filled")
		assert(p.streak.day == 0 and p.streak.lastUtcDay == 0, "missing streak fields are filled")
		assert(
			Profile.migrate({ version = 1, stats = { totalCatches = "many", heaviestKg = 0 } }) == nil,
			"bad stat type"
		)
		assert(Profile.migrate({ version = 1, inventory = { 5 } }) == nil, "an inventory entry that is not a table")
		assert(
			Profile.migrate({ version = 1, inventory = { { id = 7 } } }) == nil,
			"an inventory entry without a string id"
		)
		assert(
			Profile.migrate({ version = 1, bestiary = { NeonRay = 5 } }) == nil,
			"a bestiary entry that is not a table"
		)
		assert(
			Profile.migrate({ version = 1, bestiary = { NeonRay = { count = 1 } } }) == nil,
			"a bestiary entry without mutations"
		)
		assert(
			Profile.migrate({ version = 1, records = { NeonRay = "heavy" } }) == nil,
			"a record that is not a number"
		)
	end,

	add_catch_changes_nothing_when_the_profile_is_corrupt = function()
		local p: any = Profile.default()
		p.bestiary.NeonRay = 5
		local result = Profile.addCatch(p, fish("a", "NeonRay", 20, "Normal"), { inventoryCap = 5 })
		assert(not result.ok and result.reason == "corrupt_profile", "refused before touching anything")
		assert(#p.inventory == 0 and p.stats.totalCatches == 0 and p.records.NeonRay == nil, "all or nothing")
		local q: any = Profile.default()
		q.stats = {}
		assert(
			not Profile.addCatch(q, fish("b", "NeonRay", 20, "Normal"), { inventoryCap = 5 }).ok,
			"stats without numbers"
		)
		assert(#q.inventory == 0, "and nothing was inserted")
	end,

	infinite_storage_still_has_a_hard_cap_so_the_profile_stays_saveable = function()
		local p = Profile.default()
		local opts = { inventoryCap = 2, infiniteStorage = true, hardCap = 3 }
		for i = 1, 3 do
			assert(Profile.addCatch(p, fish("h" .. i, "NeonRay", 20 + i, "Normal"), opts).ok, "under the hard cap")
		end
		local refused = Profile.addCatch(p, fish("h4", "NeonRay", 99, "Normal"), opts)
		assert(not refused.ok and refused.reason == "inventory_full", "even InfiniteStorage stops at the hard cap")
		assert(Profile.HARD_INVENTORY_CAP >= 500, "the default hard cap is generous")
	end,

	migrate_refuses_inventory_entries_that_are_not_valid_fish = function()
		local valid = { id = "ok", speciesId = "NeonRay", kg = 20, mutationId = "Normal", value = 55, caughtAt = 5 }
		local p = Profile.migrate({ version = 1, inventory = { valid } })
		assert(p ~= nil and #p.inventory == 1, "a valid fish loads")
		local function broken(change: any): any
			local fish = table.clone(valid)
			for k, v in change do
				fish[k] = if v == "REMOVE" then nil else v
			end
			return { version = 1, inventory = { fish } }
		end
		assert(Profile.migrate(broken({ kg = -3 })) == nil, "negative weight")
		assert(Profile.migrate(broken({ kg = 0 / 0 })) == nil, "NaN weight")
		assert(Profile.migrate(broken({ kg = math.huge })) == nil, "infinite weight")
		assert(Profile.migrate(broken({ value = "free" })) == nil, "value that is not a number")
		assert(Profile.migrate(broken({ speciesId = "REMOVE" })) == nil, "missing species")
		assert(Profile.migrate(broken({ mutationId = "" })) == nil, "empty mutation")
		assert(Profile.migrate(broken({ caughtAt = "yesterday" })) == nil, "caughtAt that is not a number")
		assert(Profile.migrate(broken({ id = "REMOVE" })) == nil, "missing id")
	end,

	ui_fields_are_only_coins_and_harpoon_level = function()
		local p = Profile.default()
		p.coins = 1250
		p.harpoonLevel = 3
		local fields = Profile.uiFields(p)
		assertUiFields(fields, 1250, 3, "a normal profile")
		assertUiFields(Profile.uiFields(Profile.default()), 0, 1, "a new player")
		for level = 1, #EquipmentConfig.harpoons do
			p.harpoonLevel = level
			assertUiFields(Profile.uiFields(p), 1250, level, "harpoon level " .. level)
		end

		-- Every call answers a new table that is never the profile: changing the answer changes nothing else.
		p.harpoonLevel = 3
		local again = Profile.uiFields(p)
		assert(fields ~= (p :: any) and again ~= (p :: any) and again ~= fields, "a new table on every call")
		fields.coins = 999999
		fields.harpoonLevel = 5
		assert(p.coins == 1250 and p.harpoonLevel == 3, "changing the answer does not change the profile")
		assertUiFields(Profile.uiFields(p), 1250, 3, "nor the next answer")

		-- The profile is the live table services change in place: the next call sees the new values.
		p.coins += 5
		p.harpoonLevel = 4
		assertUiFields(Profile.uiFields(p), 1255, 4, "after a change in place")
	end,

	ui_fields_never_expose_the_inventory_or_the_purchases = function()
		local p: any = Profile.default()
		p.coins = 77
		p.harpoonLevel = 2
		assert(Profile.addCatch(p, fish("secret-fish", "LanternFish", 10, "Normal")).ok, "a fish in the inventory")
		p.carried = "secret-fish"
		p.purchases["receipt-123"] = true
		p.streak = { day = 3, lastUtcDay = 20000 }
		-- A field a later version adds must not leave the server unless uiFields names it.
		p.futureSecret = "added by a later version"
		p.futureTable = { token = "x" }
		local before = deepCopy(p)

		local fields: any = Profile.uiFields(p)
		assertUiFields(fields, 77, 2, "a full profile")
		for key, value in fields do
			assert(key == "coins" or key == "harpoonLevel", "unexpected key " .. tostring(key))
			assert(type(value) == "number", key .. " is a plain number, never a table of the profile")
		end
		for key in p do
			if key ~= "coins" and key ~= "harpoonLevel" then
				assert(fields[key] == nil, key .. " must never be in what the client gets")
			end
		end
		for _, key in { "version", "inventory", "carried", "records", "bestiary", "streak", "purchases", "stats" } do
			assert(p[key] ~= nil, key .. " is set in this profile, so the check below means something")
			assert(fields[key] == nil, key .. " must never be in what the client gets")
		end
		assert(deepEqual(before, p), "the profile is left exactly as it was")

		-- Even when coins or harpoonLevel hold a table (a corrupt profile), no table of the profile gets out.
		local corrupt: any = Profile.default()
		corrupt.coins = corrupt.inventory
		corrupt.harpoonLevel = corrupt.purchases
		assertUiFields(Profile.uiFields(corrupt), 0, 1, "tables where the numbers should be")
	end,

	ui_fields_survive_a_profile_with_bad_values = function()
		local maxLevel = #EquipmentConfig.harpoons
		local defaults = Profile.default()
		local nan = 0 / 0

		-- No profile at all, or something that is not a table: the same defaults a new profile has, never an error.
		assertUiFields(Profile.uiFields(nil), defaults.coins, defaults.harpoonLevel, "nil")
		for _, notAProfile: any in { 5, "profile", true, false, print } do
			local ok, fields = pcall(Profile.uiFields, notAProfile)
			assert(ok, "must not throw on a " .. type(notAProfile))
			assertUiFields(fields, defaults.coins, defaults.harpoonLevel, "a " .. type(notAProfile))
		end
		assertUiFields(Profile.uiFields({}), defaults.coins, defaults.harpoonLevel, "an empty table")

		-- coins: a finite amount of zero or more, shown whole (rounded down, never up); anything else is the default.
		local badCoins: { { any } } = {
			{ "missing", nil, defaults.coins },
			{ "a string", "1000", defaults.coins },
			{ "a boolean", true, defaults.coins },
			{ "a table", { 1000 }, defaults.coins },
			{ "NaN", nan, defaults.coins },
			{ "infinite", math.huge, defaults.coins },
			{ "minus infinite", -math.huge, defaults.coins },
			{ "negative", -1, defaults.coins },
			{ "a negative fraction", -0.5, defaults.coins },
			{ "a fraction", 12.9, 12 },
			{ "a fraction under one", 0.5, 0 },
			{ "zero", 0, 0 },
			{ "a big amount", 2 ^ 53, 2 ^ 53 },
		}
		for _, case in badCoins do
			local p: any = Profile.default()
			p.coins = case[2]
			p.harpoonLevel = 3
			local before = deepCopy(p)
			local ok, fields = pcall(Profile.uiFields, p)
			assert(ok, "coins " .. case[1] .. ": must not throw")
			assertUiFields(fields, case[3], 3, "coins " .. case[1])
			assert(deepEqual(before, p), "coins " .. case[1] .. ": the profile is not repaired or changed")
		end
		local minusZero: any = Profile.default()
		minusZero.coins = -0
		assert(tostring(Profile.uiFields(minusZero).coins) == "0", "minus zero is sent as 0")

		-- harpoonLevel: a whole level that exists in EquipmentConfig; anything else is the default (the first harpoon).
		local badLevels: { { any } } = {
			{ "missing", nil },
			{ "a string", "3" },
			{ "a boolean", true },
			{ "a table", { 3 } },
			{ "NaN", nan },
			{ "infinite", math.huge },
			{ "minus infinite", -math.huge },
			{ "zero", 0 },
			{ "negative", -2 },
			{ "a fraction", 2.5 },
			{ "one past the last harpoon", maxLevel + 1 },
			{ "far out of range", 1e9 },
		}
		for _, case in badLevels do
			local p: any = Profile.default()
			p.coins = 40
			p.harpoonLevel = case[2]
			local before = deepCopy(p)
			local ok, fields = pcall(Profile.uiFields, p)
			assert(ok, "harpoonLevel " .. case[1] .. ": must not throw")
			assertUiFields(fields, 40, defaults.harpoonLevel, "harpoonLevel " .. case[1])
			assert(deepEqual(before, p), "harpoonLevel " .. case[1] .. ": the profile is not repaired or changed")
		end

		-- Both bad at once, and a table that answers through a metatable (never the shape of a stored profile).
		assertUiFields(
			Profile.uiFields({ coins = nan, harpoonLevel = "5" }),
			defaults.coins,
			defaults.harpoonLevel,
			"both bad"
		)
		local trap = setmetatable({}, {
			__index = function()
				error("uiFields must not run code of the profile")
			end,
		})
		local ok, fields = pcall(Profile.uiFields, trap)
		assert(ok, "a metatable must not make it throw")
		assertUiFields(fields, defaults.coins, defaults.harpoonLevel, "a table with a metatable")
	end,

	-- uiFields and migrate must agree on which stored values are good: what a loaded profile holds is what the HUD shows.
	ui_fields_show_what_migrate_accepts_and_default_what_it_refuses = function()
		local maxLevel = #EquipmentConfig.harpoons
		local defaults = Profile.default()
		for _, level: any in { -1, 0, 0.5, 1, 1.5, 2, maxLevel - 1, maxLevel, maxLevel + 0.5, maxLevel + 1, 0 / 0, "2" } do
			local loaded = Profile.migrate({ version = 1, harpoonLevel = level })
			local shown = Profile.uiFields({ version = 1, harpoonLevel = level }).harpoonLevel
			if loaded then
				assert(shown == loaded.harpoonLevel, "a level migrate accepts is shown as it is: " .. tostring(level))
			else
				assert(shown == defaults.harpoonLevel, "a level migrate refuses is the default: " .. tostring(level))
			end
		end
		for _, coins: any in { -5, 0, 1, 250, 1e12, math.huge, 0 / 0, "9" } do
			local loaded = Profile.migrate({ version = 1, coins = coins })
			local shown = Profile.uiFields({ version = 1, coins = coins }).coins
			if loaded then
				assert(shown == loaded.coins, "whole coins migrate accepts are shown as they are: " .. tostring(coins))
			else
				assert(shown == defaults.coins, "coins migrate refuses are the default: " .. tostring(coins))
			end
		end
		local fresh = Profile.migrate(nil)
		assert(fresh ~= nil, "a new player")
		assertUiFields(Profile.uiFields(fresh), defaults.coins, defaults.harpoonLevel, "a new player")
	end,
}
