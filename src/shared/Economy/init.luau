--!strict
-- The rules of the economy (spec §Economy): what a fish is worth, selling it, and buying the next harpoon level. Pure
-- functions over the profile, so Lune tests them with no Studio; EconomyService (server glue) calls them and owns the
-- remotes. The client never sends a price or a level: it names a fish id, nothing else.
--
-- Every function checks first and changes the profile last, so a refusal (or a corrupt profile) leaves it untouched.
local CreaturesConfig = require("./Config/CreaturesConfig")
local MutationsConfig = require("./Config/MutationsConfig")
local EquipmentConfig = require("./Config/EquipmentConfig")

export type SellResult = { ok: true, paid: number, wasCarried: boolean } | { ok: false, reason: string }
export type UpgradeCheck = { ok: true, cost: number, nextLevel: number } | { ok: false, reason: string }
export type UpgradeResult = { ok: true, level: number, cost: number } | { ok: false, reason: string }

local Economy = {}

-- How far from SellNPC or UpgradeNPC a player may be, in studs, for the server to accept a sale or an upgrade. The
-- prompt's own activation distance is smaller; the margin covers lag and the size of the NPC.
Economy.REACH_STUDS = 24

-- Per-player budgets for the three remotes (RateLimit): a human taps a sell button a few times, never hundreds.
Economy.RATE_LIMITS = {
	SellCatch = { calls = 12, window = 10 },
	SellAll = { calls = 3, window = 10 },
	UpgradeHarpoon = { calls = 3, window = 10 },
} :: { [string]: { calls: number, window: number } }

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- What a fish sells for: base value x mutation multiplier x (weight / species average weight), rounded. It is computed
-- from Config every time and `fish.value` is never read, so a stale or tampered value on the fish cannot change it.
-- TO VALIDATE (spec §Open questions): the GDD does not say how weight enters; this is the proposed formula, and it is
-- the same one Fishing.valueOf writes at the catch, so the two numbers agree.
-- A fish it does not recognize is worth 0: a bad payload must never throw or pay.
function Economy.price(fish: any): number
	if type(fish) ~= "table" or type(fish.speciesId) ~= "string" or type(fish.mutationId) ~= "string" then
		return 0
	end
	local species = CreaturesConfig.byId[fish.speciesId]
	local mutation = MutationsConfig.byId[fish.mutationId]
	if species == nil or mutation == nil or not isFiniteNumber(fish.kg) or fish.kg <= 0 then
		return 0
	end
	local middle = (species.minKg + species.maxKg) / 2
	return math.floor(species.baseValue * mutation.valueMultiplier * (fish.kg / middle) + 0.5)
end

local function validProfile(profile: any): boolean
	return type(profile) == "table" and type(profile.inventory) == "table" and isFiniteNumber(profile.coins)
end

-- Sells one fish by id. The fish leaves the inventory first, then the coins are added, so the same fish can never be
-- paid twice. `wasCarried` tells the caller to stop the player carrying it (ShowcaseService.stopCarrying).
function Economy.sell(profile: any, fishId: any): SellResult
	if not validProfile(profile) then
		return { ok = false, reason = "corrupt_profile" }
	end
	if type(fishId) ~= "string" or fishId == "" then
		return { ok = false, reason = "not_found" }
	end
	local index: number? = nil
	for i, owned in profile.inventory do
		if type(owned) == "table" and owned.id == fishId then
			index = i
			break
		end
	end
	if index == nil then
		return { ok = false, reason = "not_found" }
	end
	local fish = profile.inventory[index]
	local paid = Economy.price(fish)
	table.remove(profile.inventory, index)
	local wasCarried = profile.carried == fishId
	if wasCarried then
		profile.carried = nil
	end
	profile.coins += paid
	return { ok = true, paid = paid, wasCarried = wasCarried }
end

-- Sells the whole backpack. Same order: everything leaves first, then one payment.
function Economy.sellAll(profile: any): SellResult
	if not validProfile(profile) then
		return { ok = false, reason = "corrupt_profile" }
	end
	if #profile.inventory == 0 then
		return { ok = false, reason = "empty" }
	end
	local paid = 0
	local carriedId = profile.carried
	local wasCarried = false
	for _, owned in profile.inventory do
		paid += Economy.price(owned)
		if type(owned) == "table" and carriedId ~= nil and owned.id == carriedId then
			wasCarried = true
		end
	end
	table.clear(profile.inventory) -- the same table, so nothing holding it across a yield can see the fish twice
	if wasCarried then
		profile.carried = nil
	end
	profile.coins += paid
	return { ok = true, paid = paid, wasCarried = wasCarried }
end

-- Can this profile buy the next harpoon level right now? Levels go up one at a time, in order.
function Economy.canUpgrade(profile: any): UpgradeCheck
	if not validProfile(profile) then
		return { ok = false, reason = "corrupt_profile" }
	end
	local level = profile.harpoonLevel
	if not isFiniteNumber(level) or level % 1 ~= 0 or level < 1 or level > #EquipmentConfig.harpoons then
		return { ok = false, reason = "corrupt_profile" }
	end
	local nextHarpoon = EquipmentConfig.harpoons[level + 1]
	if nextHarpoon == nil then
		return { ok = false, reason = "max_level" }
	end
	if profile.coins < nextHarpoon.cost then
		return { ok = false, reason = "not_enough_coins" }
	end
	return { ok = true, cost = nextHarpoon.cost, nextLevel = nextHarpoon.level }
end

-- Charges the next level once and raises the harpoon by exactly one.
function Economy.upgrade(profile: any): UpgradeResult
	local check = Economy.canUpgrade(profile)
	if not check.ok then
		return { ok = false, reason = check.reason }
	end
	profile.coins -= check.cost
	profile.harpoonLevel = check.nextLevel
	return { ok = true, level = check.nextLevel, cost = check.cost }
end

-- The two fields the HUD shows (the minimal ProfileUpdated payload): coins and harpoon level, never the backpack.
function Economy.profileFields(profile: any): { coins: number, harpoonLevel: number }
	local coins = 0
	local level = 1
	if type(profile) == "table" then
		if isFiniteNumber(profile.coins) then
			coins = profile.coins
		end
		if isFiniteNumber(profile.harpoonLevel) then
			level = profile.harpoonLevel
		end
	end
	return { coins = coins, harpoonLevel = level }
end

-- What the shop shows (the ShopUpdated payload): coins, harpoon level, the backpack with each fish's price as the
-- server computes it, the total of a "sell all", and the next upgrade (nil at the top). A corrupt profile gives an empty
-- snapshot rather than an error.
function Economy.snapshot(profile: any)
	local inventory: { { id: string, speciesId: string, kg: number, mutationId: string, price: number } } = {}
	local total = 0
	local coins = 0
	local level = 1
	if type(profile) == "table" then
		if isFiniteNumber(profile.coins) then
			coins = profile.coins
		end
		if isFiniteNumber(profile.harpoonLevel) then
			level = profile.harpoonLevel
		end
		if type(profile.inventory) == "table" then
			for _, owned in profile.inventory do
				if type(owned) == "table" and type(owned.id) == "string" then
					local price = Economy.price(owned)
					total += price
					table.insert(inventory, {
						id = owned.id,
						speciesId = owned.speciesId,
						kg = owned.kg,
						mutationId = owned.mutationId,
						price = price,
					})
				end
			end
		end
	end
	local nextHarpoon = EquipmentConfig.harpoons[level + 1]
	return {
		coins = coins,
		harpoonLevel = level,
		inventory = inventory,
		total = total,
		nextUpgrade = if nextHarpoon then { level = nextHarpoon.level, cost = nextHarpoon.cost } else nil,
	}
end

return Economy
