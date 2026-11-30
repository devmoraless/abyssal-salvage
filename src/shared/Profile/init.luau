--!strict
-- Pure player profile (plan.md, Data): the shape, its versions and the rules that change it. No services, no
-- DataStore: ProfileStore moves it to and from disk and DataService wires it to players.
-- Every change to the shape bumps VERSION and ships a migration plus a Lune test that loads every older version.
-- A profile this server cannot read is refused (nil, reason), never repaired or overwritten: losing data is the
-- worst bug a live game can ship.
local EconomyConfig = require("./Config/EconomyConfig")
local EquipmentConfig = require("./Config/EquipmentConfig")
local Types = require("./Types")

export type PlayerData = Types.PlayerData
export type FishInstance = Types.FishInstance
export type AddCatchOptions = { inventoryCap: number?, infiniteStorage: boolean?, hardCap: number? }
export type AddCatchResult = { ok: true, isRecord: boolean } | { ok: false, reason: string }

local Profile = {}

Profile.VERSION = 1
-- Even InfiniteStorage stops here: a DataStore value is limited to 4 MB, and a profile that cannot be saved is lost.
Profile.HARD_INVENTORY_CAP = 1000
-- migrations[n] upgrades a profile of version n to version n + 1. None yet: version 1 is the first.
Profile.migrations = {} :: { [number]: (old: any) -> any }

function Profile.default(): PlayerData
	return {
		version = Profile.VERSION,
		coins = 0,
		harpoonLevel = 1,
		inventory = {},
		carried = nil,
		records = {},
		bestiary = {},
		streak = { day = 0, lastUtcDay = 0 },
		purchases = {},
		stats = { totalCatches = 0, heaviestKg = 0 },
	}
end

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- The one definition of a valid catch: addCatch checks a new one with it, and migrate checks every one already stored.
local function isValidFish(fish: any): boolean
	return type(fish) == "table"
		and type(fish.id) == "string"
		and fish.id ~= ""
		and type(fish.speciesId) == "string"
		and fish.speciesId ~= ""
		and type(fish.mutationId) == "string"
		and fish.mutationId ~= ""
		and isFiniteNumber(fish.kg)
		and fish.kg > 0
		and isFiniteNumber(fish.value)
		and fish.value >= 0
		and isFiniteNumber(fish.caughtAt)
end

local TABLE_FIELDS = { "inventory", "records", "bestiary", "streak", "purchases", "stats" }

-- Returns the profile of the current version, or nil and why. nil input is a brand new player.
function Profile.migrate(raw: any): (PlayerData?, string?)
	if raw == nil then
		return Profile.default(), nil
	end
	if type(raw) ~= "table" then
		return nil, "profile is not a table"
	end
	local version = raw.version
	if not isFiniteNumber(version) or version < 1 or version % 1 ~= 0 then
		return nil, "profile has no valid version"
	end
	if version > Profile.VERSION then
		return nil, string.format("profile version %d is newer than this server (%d)", version, Profile.VERSION)
	end
	local current = raw
	while current.version < Profile.VERSION do
		local step = Profile.migrations[current.version]
		if step == nil then
			return nil, "no migration from version " .. tostring(current.version)
		end
		current = step(current)
	end

	-- Fill what an older or partial profile does not have; refuse what is present but unusable.
	local defaults: any = Profile.default()
	if current.coins == nil then
		current.coins = defaults.coins
	end
	if not isFiniteNumber(current.coins) or current.coins < 0 then
		return nil, "coins is not a valid amount"
	end
	if current.harpoonLevel == nil then
		current.harpoonLevel = defaults.harpoonLevel
	end
	local level = current.harpoonLevel
	if not isFiniteNumber(level) or level % 1 ~= 0 or level < 1 or level > #EquipmentConfig.harpoons then
		return nil, "harpoonLevel is out of range"
	end
	for _, field in TABLE_FIELDS do
		if current[field] == nil then
			current[field] = defaults[field]
		elseif type(current[field]) ~= "table" then
			return nil, field .. " is not a table"
		end
	end
	if current.carried ~= nil and type(current.carried) ~= "string" then
		return nil, "carried is not an id"
	end

	-- Nested shapes: fill a missing number, refuse anything present but unusable, so the rules below never meet a
	-- value they cannot handle halfway through a change.
	for _, pair in
		{
			{ current.stats, "totalCatches" },
			{ current.stats, "heaviestKg" },
			{ current.streak, "day" },
			{ current.streak, "lastUtcDay" },
		}
	do
		local holder, key = pair[1], pair[2]
		if holder[key] == nil then
			holder[key] = 0
		elseif not isFiniteNumber(holder[key]) then
			return nil, key .. " is not a number"
		end
	end
	for _, owned in current.inventory do
		if not isValidFish(owned) then
			return nil, "inventory has an entry that is not a valid fish"
		end
	end
	for _, entry in current.bestiary do
		if type(entry) ~= "table" or not isFiniteNumber(entry.count) or type(entry.mutations) ~= "table" then
			return nil, "bestiary has an unusable entry"
		end
	end
	for _, kg in current.records do
		if not isFiniteNumber(kg) then
			return nil, "records has a value that is not a number"
		end
	end
	return current :: PlayerData, nil
end

-- Puts a catch in the inventory and updates the record, the bestiary and the stats, all or nothing. The catch comes
-- from the server's RNG; the checks here are a last line of defence, not a substitute for validating remotes.
function Profile.addCatch(profile: PlayerData, fish: FishInstance, opts: AddCatchOptions?): AddCatchResult
	if not isValidFish(fish) then
		return { ok = false, reason = "invalid_fish" }
	end
	-- Every check comes before the first change, so a refusal (or a corrupt profile) leaves nothing half done.
	local stats = profile.stats
	local entry = profile.bestiary[fish.speciesId]
	local previous = profile.records[fish.speciesId] or 0
	if
		type(stats) ~= "table"
		or not isFiniteNumber(stats.totalCatches)
		or not isFiniteNumber(stats.heaviestKg)
		or not isFiniteNumber(previous)
		or (
			entry ~= nil
			and (type(entry) ~= "table" or not isFiniteNumber(entry.count) or type(entry.mutations) ~= "table")
		)
	then
		return { ok = false, reason = "corrupt_profile" }
	end
	for _, owned in profile.inventory do
		if type(owned) ~= "table" then
			return { ok = false, reason = "corrupt_profile" }
		end
		if owned.id == fish.id then
			return { ok = false, reason = "duplicate_fish" }
		end
	end
	local cap = if opts and opts.inventoryCap then opts.inventoryCap else EconomyConfig.inventoryCap
	local hardCap = if opts and opts.hardCap then opts.hardCap else Profile.HARD_INVENTORY_CAP
	local infinite = opts ~= nil and opts.infiniteStorage == true
	if #profile.inventory >= hardCap or (not infinite and #profile.inventory >= cap) then
		return { ok = false, reason = "inventory_full" }
	end

	table.insert(profile.inventory, fish)
	local isRecord = fish.kg > previous
	if isRecord then
		profile.records[fish.speciesId] = fish.kg
	end
	if entry == nil then
		entry = { count = 0, mutations = {} }
		profile.bestiary[fish.speciesId] = entry
	end
	entry.count += 1
	entry.mutations[fish.mutationId] = true
	profile.stats.totalCatches += 1
	if fish.kg > profile.stats.heaviestKg then
		profile.stats.heaviestKg = fish.kg
	end
	return { ok = true, isRecord = isRecord }
end

export type UiFields = { coins: number, harpoonLevel: number }

-- What the UI falls back to: the same values a new profile starts with.
local UI_DEFAULTS = Profile.default()

-- The ONLY part of a profile that leaves the server (ProfileUpdated, AS-036): what the HUD and the fishing client show.
-- An allow-list: the answer is always a new table with exactly these two numbers, built key by key and never by
-- copying the profile, so a field added to the profile later stays on the server until someone names it here.
-- It never throws and never changes or repairs the profile. A value migrate would refuse (not a number, NaN,
-- infinite, negative, a level that is not a harpoon in EquipmentConfig) is sent as the default instead, and coins are
-- sent whole, rounded down. Showing a field to the client means adding it here, with its test and a security review.
function Profile.uiFields(profile: any): UiFields
	local coins: any, level: any = nil, nil
	if type(profile) == "table" then
		-- rawget: a stored profile is plain data, and this must not run code if it is ever handed something else.
		coins = rawget(profile, "coins")
		level = rawget(profile, "harpoonLevel")
	end
	return {
		coins = if isFiniteNumber(coins) and coins > 0 then math.floor(coins) else UI_DEFAULTS.coins,
		harpoonLevel = if isFiniteNumber(level)
				and level % 1 == 0
				and level >= 1
				and level <= #EquipmentConfig.harpoons
			then level
			else UI_DEFAULTS.harpoonLevel,
	}
end

return Profile
