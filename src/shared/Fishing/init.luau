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

-- Why a cast was refused, for the player (AS-035) ---------------------------------------------------------------
-- The ONE closed list of every reason a cast can be refused with: each reason `Fishing.cast` returns, plus the flag
-- FishingService raises itself (`not_a_vector3`). Each one is either explained to the player or flagged:
--   explained = true   an honest player can land here; the server sends CastRefused { reason } and the client shows
--                      `message` (player-visible text is Spanish).
--   explained = false  only a modified client lands here; it counts a strike and NOTHING is sent, so probing the
--                      server's checks tells an exploiter nothing. No message exists for it.
-- `bite = true`: the server may be counting the cooldown of a cancelled bite, so the client waits it out.
-- A reason added to `Fishing.cast` without a row here fails tests/fishing.spec (the_set_of_cast_refusal_reasons_is_closed)
-- and, until then, is not sent (castRefusalPayload) and shows the generic message (castRefusalMessage).
export type CastRefusal = { explained: boolean, message: string?, bite: boolean? }
Fishing.CAST_REFUSALS = {
	busy = {
		explained = true,
		bite = true,
		message = "Tu lanzamiento anterior seguía en curso. Espera unos segundos y vuelve a lanzar.",
	},
	cooldown = {
		explained = true,
		bite = true,
		message = "Soltaste una picada hace un momento. Espera unos segundos y vuelve a lanzar.",
	},
	no_zone = { explained = true, message = "Ahí no hay zona de pesca. Lanza al agua de una zona de pesca." },
	zone_locked = {
		explained = true,
		message = "Esa zona necesita un arpón mejor. Mejora tu arpón para pescar ahí.",
	},
	inventory_full = { explained = true, message = "Tu inventario está lleno. Vende capturas para seguir pescando." },
	invalid_point = { explained = false },
	too_far = { explained = false },
	not_a_vector3 = { explained = false },
} :: { [string]: CastRefusal }
-- Shown for any reason the client does not know (the reason is untrusted text from the network: never displayed).
Fishing.CAST_REFUSAL_FALLBACK = "No se pudo lanzar. Inténtalo de nuevo."
-- Added to CANCEL_COOLDOWN_SECONDS on the client: the server starts its cooldown when the cancel ARRIVES.
Fishing.CLIENT_RECAST_MARGIN_SECONDS = 0.5

-- rawget on purpose: a reason such as "__index" must never reach a metatable, now or later.
local function castRefusal(reason: any): CastRefusal?
	if type(reason) ~= "string" then
		return nil
	end
	return rawget(Fishing.CAST_REFUSALS :: any, reason)
end

-- Server: what to send with CastRefused for a result of `cast` (or `flag`), or nil to send nothing. Nothing is sent
-- for a result that counted a strike, whatever its reason, nor for a reason that is not explained in the list. The
-- payload is a new table with the reason only: `retryAfter`, `strikes` and the rest never leave the server.
function Fishing.castRefusalPayload(result: any): { reason: string }?
	if type(result) ~= "table" or result.ok ~= false or result.suspicious == true then
		return nil
	end
	local refusal = castRefusal(result.reason)
	if refusal == nil or refusal.explained ~= true then
		return nil
	end
	return { reason = result.reason }
end

-- Client: the text to show for a CastRefused reason. Anything unknown, flagged or not a string: the generic text.
function Fishing.castRefusalMessage(reason: any): string
	local refusal = castRefusal(reason)
	if refusal == nil or refusal.explained ~= true or type(refusal.message) ~= "string" then
		return Fishing.CAST_REFUSAL_FALLBACK
	end
	return refusal.message :: string
end

local function biteCooldown(base: number): number
	return math.max(base, Fishing.CANCEL_COOLDOWN_SECONDS + Fishing.CLIENT_RECAST_MARGIN_SECONDS)
end

-- Client: seconds to wait before the next cast after leaving `phase` (the FishingController's phase) without a
-- catch. In "tension" and "submitted" the server session is in `bite` (BiteTriggered arrived), so giving it up
-- starts the server's cooldown: wait that long instead of being refused. Otherwise `base`, the client's own.
function Fishing.recastCooldownAfter(phase: any, base: number): number
	if phase == "tension" or phase == "submitted" then
		return biteCooldown(base)
	end
	return base
end

-- Client: the same after a CastRefused. The server does not say how long is left (the payload is the reason only),
-- so the whole cooldown is waited.
function Fishing.recastCooldownAfterRefusal(reason: any, base: number): number
	local refusal = castRefusal(reason)
	if refusal ~= nil and refusal.explained == true and refusal.bite == true then
		return biteCooldown(base)
	end
	return base
end

-- AS-041. Who is told about a fishing event. The machine above knows nothing of this: FishingService calls
-- notify() after a cast was accepted and after a catch was stored in the profile, and what it tells is:
--
--   "cast"    AnalyticsService.step(player, "first_cast")
--   "catch"   AnalyticsService.step(player, "first_catch")   the funnel first: it is the cheapest and never yields
--             LeaderboardService.report(player, fish)        then the board, with the fish as it was stored
--             PedestalService.refresh(player)                last: it may build a trophy model, which can yield
--
-- Each listener is looked up in `deps` at the moment of the event (so a fake, or a service that lands later, is
-- found), is skipped when the service or the function is not there, and runs inside a pcall in the thread `spawn`
-- gives it. FishingService injects task.spawn: the listener starts at once, and if it yields (the pedestal does)
-- the fishing flow goes on without waiting for it. Without `spawn` the call is inline, which is what Lune tests
-- need for plain listeners. A listener's error never leaves notify(), never stops the next listener and is never an
-- answer to the player: it is added to the report and warned about once per listener name. The warning carries no
-- detail on purpose: an error's text may name a player (PROJECT.md principle 1).
export type NotifyReport = {
	told: { string }, -- listeners that were called, in order
	skipped: { string }, -- listeners that are not in `deps` (no service, or no such function)
	failed: { string }, -- listeners that threw; one that throws after yielding is added when it happens
}
export type NotifierConfig = {
	spawn: ((run: () -> ()) -> any)?, -- task.spawn in the engine; nil runs each listener inline
	warn: ((message: string) -> ())?, -- warn in the engine; nil stays silent
}
export type Notifier = { notify: (deps: any, event: any, player: any, fish: any?) -> NotifyReport }
type Listener = { name: string, service: string, method: string, args: (player: any, fish: any) -> ...any }

local LISTENERS: { [string]: { Listener } } = {
	cast = {
		{
			name = "AnalyticsService.step",
			service = "AnalyticsService",
			method = "step",
			args = function(player: any, _fish: any): ...any
				return player, "first_cast"
			end,
		},
	},
	catch = {
		{
			name = "AnalyticsService.step",
			service = "AnalyticsService",
			method = "step",
			args = function(player: any, _fish: any): ...any
				return player, "first_catch"
			end,
		},
		{
			name = "LeaderboardService.report",
			service = "LeaderboardService",
			method = "report",
			args = function(player: any, fish: any): ...any
				return player, fish
			end,
		},
		{
			name = "PedestalService.refresh",
			service = "PedestalService",
			method = "refresh",
			args = function(player: any, _fish: any): ...any
				return player
			end,
		},
	},
}

-- The names above per event, in the order they are told. For tests and for readers; notify() does not use it.
Fishing.LISTENER_ORDER = {} :: { [string]: { string } }
for event, list in LISTENERS do
	local names = {}
	for i, listener in list do
		names[i] = listener.name
	end
	Fishing.LISTENER_ORDER[event] = table.freeze(names)
end
table.freeze(Fishing.LISTENER_ORDER)

local function inline(run: () -> ())
	run()
end

function Fishing.newNotifier(config: NotifierConfig?): Notifier
	local start = if config and config.spawn then config.spawn else inline
	local warnFn = if config then config.warn else nil
	local warned: { [string]: boolean } = {}

	local function fail(report: NotifyReport, name: string)
		table.insert(report.failed, name)
		if warnFn ~= nil and not warned[name] then
			warned[name] = true
			pcall(
				warnFn,
				string.format("[Fishing] listener %s failed after a fishing event; the catch is not affected", name)
			)
		end
	end

	local notifier = {}

	-- `event` is "cast" (player) or "catch" (player, fish); anything else tells nobody. Never throws, and never
	-- yields unless `spawn` does.
	function notifier.notify(deps: any, event: any, player: any, fish: any?): NotifyReport
		local report: NotifyReport = { told = {}, skipped = {}, failed = {} }
		local list = if type(event) == "string" then LISTENERS[event] else nil
		if list == nil then
			return report
		end
		for _, listener in list do
			local service = if type(deps) == "table" then deps[listener.service] else nil
			local fn = if type(service) == "table" then service[listener.method] else nil
			if type(fn) ~= "function" then
				table.insert(report.skipped, listener.name)
				continue
			end
			table.insert(report.told, listener.name)
			local started = pcall(start, function()
				if not pcall(fn, listener.args(player, fish)) then
					fail(report, listener.name)
				end
			end)
			if not started then
				fail(report, listener.name)
			end
		end
		return report
	end

	return notifier
end

return Fishing
