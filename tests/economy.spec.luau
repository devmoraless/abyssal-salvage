--!strict
local Economy = require("../src/shared/Economy")
local Fishing = require("../src/shared/Fishing")
local Profile = require("../src/shared/Profile")
local Remotes = require("../src/shared/Remotes")
local CreaturesConfig = require("../src/shared/Config/CreaturesConfig")
local EquipmentConfig = require("../src/shared/Config/EquipmentConfig")
local MutationsConfig = require("../src/shared/Config/MutationsConfig")

local function fish(id: string, speciesId: string, kg: number, mutationId: string): any
	return { id = id, speciesId = speciesId, kg = kg, mutationId = mutationId, value = 1, caughtAt = 1 }
end

local function meanKg(speciesId: string): number
	local species = CreaturesConfig.byId[speciesId]
	return (species.minKg + species.maxKg) / 2
end

local function profileWith(...: any): any
	local profile = Profile.default()
	for _, f in { ... } do
		local result = Profile.addCatch(profile, f)
		assert(result.ok, "fixture fish must fit in the inventory")
	end
	return profile
end

return {
	price_uses_species_weight_and_mutation = function()
		local base = CreaturesConfig.byId.LanternFish.baseValue
		local mean = meanKg("LanternFish")
		assert(
			Economy.price(fish("a", "LanternFish", mean, "Normal")) == base,
			"an average Normal fish pays the base value"
		)
		assert(
			Economy.price(fish("b", "LanternFish", mean * 2, "Normal")) == base * 2,
			"twice the average weight pays twice"
		)
		for _, mutation in MutationsConfig.list do
			local expected = math.floor(base * mutation.valueMultiplier + 0.5)
			local got = Economy.price(fish("c", "LanternFish", mean, mutation.id))
			assert(got == expected, mutation.id .. " pays " .. expected .. ", got " .. got)
		end
		assert(
			Economy.price(fish("d", "VoidDragon", meanKg("VoidDragon"), "Normal")) > base,
			"a rarer species pays more than the lanternfish"
		)
		-- One source of truth: the catch-time value is the same number.
		for _, species in CreaturesConfig.list do
			for _, mutation in MutationsConfig.list do
				local kg = species.minKg * 1.3
				local f = fish("e", species.id, kg, mutation.id)
				assert(
					Economy.price(f) == Fishing.valueOf(species.id, mutation.id, kg),
					"Economy.price and Fishing.valueOf agree for " .. species.id .. " " .. mutation.id
				)
			end
		end
	end,

	price_is_zero_for_anything_it_does_not_know = function()
		assert(Economy.price(fish("a", "Nessie", 5, "Normal")) == 0, "unknown species")
		assert(Economy.price(fish("b", "LanternFish", 5, "Plaid")) == 0, "unknown mutation")
		assert(Economy.price(fish("c", "LanternFish", 0 / 0, "Normal")) == 0, "NaN weight")
		assert(Economy.price(fish("d", "LanternFish", -3, "Normal")) == 0, "negative weight")
		assert(Economy.price(fish("e", "LanternFish", math.huge, "Normal")) == 0, "infinite weight")
		assert(Economy.price(5 :: any) == 0 and Economy.price(nil :: any) == 0, "not a table")
		-- A tampered `value` on the fish changes nothing: the price is computed, never read.
		local tampered = fish("f", "LanternFish", meanKg("LanternFish"), "Normal")
		tampered.value = 1e9
		assert(Economy.price(tampered) == CreaturesConfig.byId.LanternFish.baseValue, "value on the fish is ignored")
	end,

	selling_removes_the_fish_before_paying = function()
		local f = fish("x1", "LanternFish", meanKg("LanternFish"), "Normal")
		local profile = profileWith(f)
		local seenAtPayment: string? = nil
		local coins = profile.coins
		profile.coins = nil
		setmetatable(profile, {
			__index = function(_, key)
				if key == "coins" then
					return coins
				end
				return nil
			end,
			__newindex = function(t, key, value)
				if key == "coins" then
					-- The moment the balance changes, the fish must already be gone.
					seenAtPayment = if #rawget(t, "inventory") == 0 then "removed" else "still there"
					coins = value
				else
					rawset(t, key, value)
				end
			end,
		})
		local result = Economy.sell(profile, "x1")
		assert(result.ok == true, "the sale succeeds")
		assert(seenAtPayment == "removed", "the fish was " .. tostring(seenAtPayment) .. " when the coins were paid")
		assert(coins == CreaturesConfig.byId.LanternFish.baseValue, "the player was paid the price, got " .. coins)
		assert(#profile.inventory == 0, "and the inventory is empty")
	end,

	selling_twice_pays_once = function()
		local f = fish("x2", "LanternFish", meanKg("LanternFish"), "Normal")
		local profile = profileWith(f)
		local first = Economy.sell(profile, "x2")
		local coinsAfterFirst = profile.coins
		local second = Economy.sell(profile, "x2")
		assert(first.ok == true and coinsAfterFirst > 0, "the first sale pays")
		assert(second.ok == false and second.reason == "not_found", "the second sale is refused")
		assert(profile.coins == coinsAfterFirst, "and pays nothing")
		assert(Economy.sell(profile, "never-owned").ok == false, "a fish the player never had cannot be sold")
		assert(
			Economy.sell(profile, 5 :: any).ok == false and Economy.sell(profile, nil :: any).ok == false,
			"bad id type"
		)
	end,

	selling_the_carried_fish_clears_carried_and_says_so = function()
		local a = fish("a", "LanternFish", 5, "Normal")
		local b = fish("b", "NeonRay", 30, "Normal")
		local profile = profileWith(a, b)
		profile.carried = "a"
		local result = Economy.sell(profile, "b")
		assert(
			result.ok and result.wasCarried == false and profile.carried == "a",
			"selling another fish keeps carrying"
		)
		local carried = Economy.sell(profile, "a")
		assert(carried.ok and carried.wasCarried == true, "selling the carried fish is reported")
		assert(profile.carried == nil, "and the profile stops carrying it")
	end,

	sell_all_pays_the_sum_and_empties_the_backpack = function()
		local a = fish("a", "LanternFish", meanKg("LanternFish"), "Normal")
		local b = fish("b", "NeonRay", meanKg("NeonRay"), "Corrupt")
		local profile = profileWith(a, b)
		profile.carried = "b"
		local expected = Economy.price(a) + Economy.price(b)
		local result = Economy.sellAll(profile)
		assert(result.ok == true and result.paid == expected, "pays the sum, got " .. tostring(result.paid))
		assert(profile.coins == expected and #profile.inventory == 0, "coins in, backpack empty")
		assert(result.wasCarried == true and profile.carried == nil, "the carried fish went with it")
		local again = Economy.sellAll(profile)
		assert(
			again.ok == false and again.reason == "empty" and profile.coins == expected,
			"selling an empty backpack pays nothing"
		)
	end,

	upgrade_needs_enough_coins = function()
		local profile = Profile.default()
		local cost = EquipmentConfig.harpoons[2].cost
		profile.coins = cost - 1
		local check = Economy.canUpgrade(profile)
		assert(check.ok == false and check.reason == "not_enough_coins", "one coin short is not enough")
		local result = Economy.upgrade(profile)
		assert(result.ok == false and result.reason == "not_enough_coins", "the upgrade is refused")
		assert(
			profile.coins == cost - 1 and profile.harpoonLevel == 1,
			"nothing was charged and the level did not move"
		)
		profile.coins = cost
		assert(Economy.canUpgrade(profile).ok == true, "exactly the price is enough")
		local paid = Economy.upgrade(profile)
		assert(paid.ok == true and paid.level == 2 and paid.cost == cost, "the upgrade goes through")
		assert(profile.coins == 0 and profile.harpoonLevel == 2, "charged once, one level up")
	end,

	upgrade_cannot_skip_a_level = function()
		local profile = Profile.default()
		profile.coins = 1e6
		local result = Economy.upgrade(profile)
		assert(result.ok == true and profile.harpoonLevel == 2, "a rich player still goes up one level, not to the top")
		assert(profile.coins == 1e6 - EquipmentConfig.harpoons[2].cost, "and pays only that level's price")
		for expected = 3, 5 do
			assert(Economy.upgrade(profile).ok == true and profile.harpoonLevel == expected, "level " .. expected)
		end
		local top = Economy.upgrade(profile)
		local coinsAtTop = profile.coins
		assert(top.ok == false and top.reason == "max_level" and profile.harpoonLevel == 5, "level 5 is the last")
		assert(profile.coins == coinsAtTop, "a refused upgrade charges nothing")
		for _, bad in { 0, 6, 2.5, -1, 0 / 0, math.huge } do
			local broken = Profile.default()
			broken.coins = 1e6
			broken.harpoonLevel = bad
			local r = Economy.upgrade(broken)
			assert(
				r.ok == false and broken.coins == 1e6,
				"a corrupt level (" .. tostring(bad) .. ") is refused untouched"
			)
		end
		local noCoins = Profile.default()
		noCoins.coins = 0 / 0
		assert(Economy.upgrade(noCoins).ok == false, "a NaN balance cannot buy anything")
	end,

	the_snapshot_lists_the_backpack_with_server_prices_and_the_next_upgrade = function()
		local a = fish("a", "LanternFish", meanKg("LanternFish"), "Normal")
		local profile = profileWith(a)
		profile.coins = 40
		local snap = Economy.snapshot(profile)
		assert(snap.coins == 40 and snap.harpoonLevel == 1, "coins and level")
		assert(#snap.inventory == 1 and snap.inventory[1].id == "a", "one fish listed")
		assert(snap.inventory[1].price == Economy.price(a), "its price is the server's, not the fish's value field")
		assert(snap.total == Economy.price(a), "the sell total is the sum of the prices")
		assert(
			snap.nextUpgrade ~= nil
				and snap.nextUpgrade.level == 2
				and snap.nextUpgrade.cost == EquipmentConfig.harpoons[2].cost,
			"next upgrade"
		)
		profile.harpoonLevel = 5
		assert(Economy.snapshot(profile).nextUpgrade == nil, "no next upgrade at the top")
		local broken = Economy.snapshot({ coins = 5 } :: any)
		assert(
			broken.coins == 5 and #broken.inventory == 0 and broken.total == 0,
			"a profile without an inventory lists nothing"
		)
		local garbage = Economy.snapshot(7 :: any)
		assert(
			garbage.coins == 0 and garbage.harpoonLevel == 1 and #garbage.inventory == 0,
			"garbage gives an empty snapshot"
		)
	end,

	sell_all_empties_the_same_inventory_table = function()
		local profile = profileWith(fish("a", "LanternFish", 5, "Normal"), fish("b", "NeonRay", 30, "Normal"))
		local held = profile.inventory
		Economy.sellAll(profile)
		assert(
			profile.inventory == held and #held == 0,
			"a reference held across a yield sees the backpack empty, not a stale copy"
		)
	end,

	the_reach_for_the_server_check_is_a_sane_distance = function()
		assert(
			type(Economy.REACH_STUDS) == "number" and Economy.REACH_STUDS > 0 and Economy.REACH_STUDS < 100,
			"REACH_STUDS"
		)
	end,

	every_economy_remote_has_a_rate_limit = function()
		for _, name in { "SellCatch", "SellAll", "UpgradeHarpoon" } do
			local budget = Economy.RATE_LIMITS[name]
			assert(budget ~= nil and budget.calls > 0 and budget.window > 0, name .. " has a budget")
			assert(Remotes.events[name] == name, name .. " is a declared remote")
		end
	end,

	the_hud_fields_never_carry_the_backpack_and_the_shop_has_its_own_remote = function()
		local a = fish("a", "LanternFish", 5, "Normal")
		local profile = profileWith(a)
		profile.coins = 12
		profile.harpoonLevel = 3
		local fields = Economy.profileFields(profile)
		assert(fields.coins == 12 and fields.harpoonLevel == 3, "coins and level")
		assert((fields :: any).inventory == nil and (fields :: any).total == nil, "never the backpack")
		local garbage = Economy.profileFields(7 :: any)
		assert(garbage.coins == 0 and garbage.harpoonLevel == 1, "garbage gives the defaults")
		assert(
			Remotes.events.ShopUpdated == "ShopUpdated" and Remotes.direction.ShopUpdated == "S2C",
			"ShopUpdated is S2C"
		)
	end,
}
