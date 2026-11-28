--!strict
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
}
