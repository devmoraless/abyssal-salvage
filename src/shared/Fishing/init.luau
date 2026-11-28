--!strict
-- Server-side fishing state machine (spec.md, Fishing; GDD section 6). Pure: the clock, the random source, the catch
-- roll and the id generator are injected, so Lune tests it without Studio. FishingService wires it to remotes.
--
--   idle -> cast -> waiting -> bite -> extract -> idle        (one session per player)
--   cancel from waiting -> idle; cancel from bite -> idle plus a recast cooldown
--
-- The client decides nothing: it asks to cast at a point and asks to extract. The server checks distance, zone against
-- harpoon, the session, and the time since the bite; it rolls the catch at the bite and keeps it. The client only ever
-- learns the minigame difficulty (plus the species with the Anomaly Radar) until the extraction is accepted.
-- Impossible requests are refused and counted as strikes; STRIKE_LIMIT strikes ask the caller for a kick.
local CreaturesConfig = require("./Config/CreaturesConfig")
local MutationsConfig = require("./Config/MutationsConfig")
local EquipmentConfig = require("./Config/EquipmentConfig")

export type RandomLike = { NextNumber: (self: any) -> number }
export type Deps = {
	clock: () -> number, -- monotonic seconds (os.clock) for every interval
	timestamp: () -> number, -- os.time, written into the fish
	random: RandomLike, -- only used for the bite delay
	roll: (zoneTier: number, context: any) -> { speciesId: string, kg: number, mutationId: string },
	newFishId: () -> string,
}
export type Point = { X: number, Y: number, Z: number }
export type CastRequest = {
	origin: Point, -- the player's HumanoidRootPart position, read on the server
	point: Point, -- where the client says it cast
	zoneTier: number?, -- DepthTier of the zone containing the point, found on the server; nil when in no zone
	harpoonLevel: number, -- from the profile
	inventoryFull: boolean?,
	radar: boolean?, -- owns the Anomaly Radar pass
	biteSpeedBonus: number?, -- fraction, e.g. 0.15 with the Global Totem
	context: any?, -- handed to `roll` (luck sources, Crimson Tide)
}

local Fishing = {}
Fishing.__index = Fishing

Fishing.MAX_CAST_DISTANCE = 65 -- studs
Fishing.MIN_EXTRACT_SECONDS = 2.0 -- after the bite
Fishing.BITE_TOLERANCE_SECONDS = 0.5 -- a timer that fires a hair early is not an early bite
Fishing.STRIKE_LIMIT = 8
-- Only strikes this recent count, so rare honest races over a long session never add up to a kick.
Fishing.STRIKE_WINDOW_SECONDS = 120
-- TO VALIDATE: the GDD only says "a random interval".
Fishing.BITE_DELAY_SECONDS = { min = 3, max = 9 }
-- TO VALIDATE: seconds before a new cast is accepted after cancelling a bite. The catch is rolled at the bite, so
-- without this a client could throw bites away for free until the difficulty (or the radar species) looked good.
Fishing.CANCEL_COOLDOWN_SECONDS = 5
-- Budgets per player and remote (RateLimit). Over budget the call is dropped.
Fishing.RATE_LIMITS = {
	RequestCast = { calls = 4, window = 10 },
	SubmitExtraction = { calls = 4, window = 10 },
	CancelFishing = { calls = 6, window = 10 },
} :: { [string]: { calls: number, window: number } }

local ANNOUNCED_RARITIES = { Epic = true, Mythic = true, Singularity = true } :: { [string]: boolean }
local ANNOUNCED_MUTATIONS = { Colossal = true } :: { [string]: boolean }

export type Machine = typeof(setmetatable(
	{} :: {
		_deps: Deps,
		_sessions: { [any]: any },
		_strikes: { [any]: { number } }, -- per player: the clock times of recent strikes
		_cooldowns: { [any]: number }, -- per player: the clock time from which a cast is accepted again
		_nextSession: number,
	},
	Fishing
))

function Fishing.new(deps: Deps): Machine
	return setmetatable({ _deps = deps, _sessions = {}, _strikes = {}, _cooldowns = {}, _nextSession = 0 }, Fishing)
end

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- A real Vector3 is not a table (it is a vector or userdata), so read X, Y and Z on whatever arrives, guarded: a
-- number, a boolean, a function or a string has no components, and anything with a NaN or infinite one is refused.
local function isPoint(p: any): boolean
	local kind = type(p)
	if kind ~= "table" and kind ~= "userdata" and kind ~= "vector" then
		return false
	end
	local ok, x, y, z = pcall(function()
		return p.X, p.Y, p.Z
	end)
	return ok and isFinite(x) and isFinite(y) and isFinite(z)
end

-- The deepest zone a harpoon level opens: the best unlocksZone among the harpoons up to that level.
function Fishing.maxZone(harpoonLevel: any): number
	if not isFinite(harpoonLevel) then
		return 0
	end
	local best = 0
	for _, harpoon in EquipmentConfig.harpoons do
		if harpoon.level <= harpoonLevel and harpoon.unlocksZone ~= nil and harpoon.unlocksZone > best then
			best = harpoon.unlocksZone
		end
	end
	return best
end

-- TO VALIDATE: the GDD gives a base value per species and a multiplier per mutation, not how weight enters. Here a
-- fish of average weight pays the base value, a heavier one pays proportionally more.
function Fishing.valueOf(speciesId: string, mutationId: string, kg: number): number
	local species = CreaturesConfig.byId[speciesId]
	local mutation = MutationsConfig.byId[mutationId]
	local middle = (species.minKg + species.maxKg) / 2
	return math.floor(species.baseValue * mutation.valueMultiplier * (kg / middle) + 0.5)
end

-- The strikes of a player that are still inside the window (older ones are dropped).
local function recentStrikes(self: Machine, key: any): { number }
	local list = self._strikes[key]
	if list == nil then
		return {}
	end
	local now = self._deps.clock()
	local kept: { number } = {}
	for _, at in list do
		if now - at < Fishing.STRIKE_WINDOW_SECONDS then
			table.insert(kept, at)
		end
	end
	self._strikes[key] = if #kept > 0 then kept else nil
	return kept
end

local function strike(self: Machine, key: any): number
	local list = recentStrikes(self, key)
	table.insert(list, self._deps.clock())
	self._strikes[key] = list
	return #list
end

local function refuse(self: Machine, key: any, reason: string, suspicious: boolean): any
	if not suspicious then
		return { ok = false, reason = reason }
	end
	local strikes = strike(self, key)
	return { ok = false, reason = reason, suspicious = true, strikes = strikes, kick = strikes >= Fishing.STRIKE_LIMIT }
end

function Fishing.state(self: Machine, key: any): string
	local session = self._sessions[key]
	return if session then session.state else "idle"
end

function Fishing.strikes(self: Machine, key: any): number
	return #recentStrikes(self, key)
end

-- Seconds left before the player may cast again after cancelling a bite; 0 when there is no cooldown.
function Fishing.cooldown(self: Machine, key: any): number
	local castAgainAt = self._cooldowns[key]
	if castAgainAt == nil then
		return 0
	end
	local left = castAgainAt - self._deps.clock()
	if left <= 0 then
		self._cooldowns[key] = nil
		return 0
	end
	return left
end

-- For a check the machine cannot make itself (for example the remote argument was not a Vector3): count the strike.
function Fishing.flag(self: Machine, key: any, reason: string): any
	return refuse(self, key, reason, true)
end

-- Starts a session when the cast passes every check; otherwise changes nothing.
function Fishing.cast(self: Machine, key: any, request: CastRequest): any
	if self._sessions[key] ~= nil then
		return refuse(self, key, "busy", false)
	end
	-- Not a strike: an honest client that cancelled a bite and casts again too soon lands here.
	local cooldown = Fishing.cooldown(self, key)
	if cooldown > 0 then
		return { ok = false, reason = "cooldown", retryAfter = cooldown }
	end
	if type(request) ~= "table" or not isPoint(request.origin) or not isPoint(request.point) then
		return refuse(self, key, "invalid_point", true)
	end
	local dx, dy, dz =
		request.point.X - request.origin.X, request.point.Y - request.origin.Y, request.point.Z - request.origin.Z
	if math.sqrt(dx * dx + dy * dy + dz * dz) > Fishing.MAX_CAST_DISTANCE then
		return refuse(self, key, "too_far", true)
	end
	local tier = request.zoneTier
	if not isFinite(tier) or tier % 1 ~= 0 or tier < 1 then
		return refuse(self, key, "no_zone", false)
	end
	if tier > Fishing.maxZone(request.harpoonLevel) then
		return refuse(self, key, "zone_locked", false)
	end
	if request.inventoryFull == true then
		return refuse(self, key, "inventory_full", false)
	end

	local bonus = request.biteSpeedBonus
	local speed = 1 + (if isFinite(bonus) and (bonus :: number) > 0 then bonus :: number else 0)
	local range = Fishing.BITE_DELAY_SECONDS
	local delay = (range.min + self._deps.random:NextNumber() * (range.max - range.min)) / speed
	self._nextSession += 1
	local id = tostring(self._nextSession)
	self._sessions[key] = {
		id = id,
		state = "waiting",
		zoneTier = tier,
		biteAt = self._deps.clock() + delay,
		radar = request.radar == true,
		context = request.context,
	}
	return { ok = true, sessionId = id, biteAfter = delay }
end

-- The bite delay ended: roll the catch in memory and tell the client only the difficulty.
-- `sessionId` ties the call to the cast that scheduled it, so a stale timer cannot bite a newer session.
function Fishing.bite(self: Machine, key: any, sessionId: string?): any
	local session = self._sessions[key]
	if session == nil or session.state ~= "waiting" then
		return { ok = false, reason = "no_session" }
	end
	if sessionId ~= nil and session.id ~= sessionId then
		return { ok = false, reason = "stale_session" }
	end
	local now = self._deps.clock()
	if now + Fishing.BITE_TOLERANCE_SECONDS < session.biteAt then
		return { ok = false, reason = "not_yet" }
	end
	local ok, rolled = pcall(self._deps.roll, session.zoneTier, session.context)
	local species = if ok and type(rolled) == "table" then CreaturesConfig.byId[rolled.speciesId] else nil
	if species == nil or MutationsConfig.byId[rolled.mutationId] == nil then
		self._sessions[key] = nil -- the roll failed: end the session instead of leaving the player stuck
		return { ok = false, reason = "roll_failed" }
	end
	session.state = "bite"
	session.biteTime = now
	session.fish = {
		id = self._deps.newFishId(),
		speciesId = rolled.speciesId,
		kg = rolled.kg,
		mutationId = rolled.mutationId,
		value = Fishing.valueOf(rolled.speciesId, rolled.mutationId, rolled.kg),
		caughtAt = self._deps.timestamp(),
	}
	return { ok = true, difficulty = species.difficulty, speciesId = if session.radar then rolled.speciesId else nil }
end

-- Accepts the extraction of the precomputed catch, once, and only 2.0 s or more after the bite.
function Fishing.extract(self: Machine, key: any): any
	local session = self._sessions[key]
	if session == nil or session.state ~= "bite" then
		return refuse(self, key, "no_bite", true)
	end
	if self._deps.clock() - session.biteTime < Fishing.MIN_EXTRACT_SECONDS then
		return refuse(self, key, "too_fast", true) -- the bite stays: an honest client can retry
	end
	self._sessions[key] = nil
	local fish = session.fish
	local species = CreaturesConfig.byId[fish.speciesId]
	local announce = ANNOUNCED_RARITIES[species.rarity] == true or ANNOUNCED_MUTATIONS[fish.mutationId] == true
	return { ok = true, fish = fish, announce = announce }
end

-- The player gave up (or the game asked to stop): drop the session. True when there was one.
-- Giving up a bite throws a rolled catch away, so the next cast waits CANCEL_COOLDOWN_SECONDS; giving up while only
-- waiting costs nothing, because nothing was rolled yet.
function Fishing.cancel(self: Machine, key: any): boolean
	local session = self._sessions[key]
	if session == nil then
		return false
	end
	self._sessions[key] = nil
	if session.state == "bite" then
		self._cooldowns[key] = self._deps.clock() + Fishing.CANCEL_COOLDOWN_SECONDS
	end
	return true
end

-- PlayerRemoving: forget the session, the strikes and the cooldown.
function Fishing.leave(self: Machine, key: any)
	self._sessions[key] = nil
	self._strikes[key] = nil
	self._cooldowns[key] = nil
end

return Fishing
