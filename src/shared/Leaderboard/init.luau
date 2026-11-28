--!strict
-- Server podium and titles (spec.md, Status; GDD section 2.B). Pure: the clock is passed in, nothing here touches the
-- engine or Theme, so Lune tests it and LeaderboardService only moves Instances and fires the remote.
--
--   local board = Leaderboard.new({ clock = os.clock, species = CreaturesConfig.byId })
--   board:join(key, name)            -- a player arrived (key: their UserId). Joining again renames them
--   board:refresh(key, profile) -> boolean -- reads the live profile; true when their heaviest record is a new best
--   board:report(key, catch)  -> boolean   -- the same for one catch told by a caller; checked against `species`
--   board:leave(key)                 -- forgets everything about that player (calling it twice is harmless)
--   board:top()               -> { Row }   -- the heaviest catches, heaviest first, TOP_SIZE rows at most (a copy)
--   board:snapshot()          -> { top }   -- the LeaderboardUpdated payload, for a client that has just joined
--   board:titleOf(key)        -> string?   -- the title over that player's avatar; nil when they are not here
--   board:heaviestKg(key)     -> number?   -- 0 before their first catch; nil when they are not here
--   board:flush()             -> { top }?  -- the payload to broadcast now, or nil (nothing new, or too soon)
--   board:waitSeconds()       -> number?   -- how long until flush() can send what is pending; nil when nothing is
--
-- Decisions (stated in the task's PR):
--   * One row per player: their heaviest catch. Five rows are five different players.
--   * The title comes from the weight of the player's heaviest catch (the spec leaves the criterion open).
--   * On a tie the catch that was there first stays ahead.
--   * At most one broadcast per MIN_INTERVAL_SECONDS. A change inside the window is not lost: flush() returns it once
--     the window is over, and waitSeconds() says when. A change that was undone before going out is not sent.
--   * Two ways in, one result: refresh() (the profile, trusted: the server wrote it) and report() (a caller's catch,
--     checked against the species table). Both only ever raise a player's best, so the same catch arriving through
--     both is one row and one broadcast.

export type Clock = () -> number
-- What the board keeps of a catch. `mutationId` is nil when it is not known (a record whose fish was sold).
export type Catch = { speciesId: string, kg: number, mutationId: string? }
-- One line of the board, and of the LeaderboardUpdated payload (Remotes.luau).
export type Row = { name: string, speciesId: string, kg: number, mutationId: string? }
export type Payload = { top: { Row } }
export type Threshold = { minKg: number, title: string }
-- The weight range of each species (CreaturesConfig.byId fits). Without it report() checks only the shape.
export type SpeciesRanges = { [string]: { minKg: number, maxKg: number } }
export type Options = {
	clock: Clock,
	thresholds: { Threshold }?,
	size: number?,
	minInterval: number?,
	species: SpeciesRanges?,
}

type Entry = { name: string, order: number, best: Catch? }

local Leaderboard = {}
Leaderboard.__index = Leaderboard

export type Board = typeof(setmetatable(
	{} :: {
		_clock: Clock,
		_thresholds: { Threshold },
		_size: number,
		_interval: number,
		_entries: { [any]: Entry },
		_species: SpeciesRanges?,
		_counter: number,
		_sent: { Row },
		_sentAt: number?,
	},
	Leaderboard
))

Leaderboard.TOP_SIZE = 5
Leaderboard.MIN_INTERVAL_SECONDS = 1

-- TO VALIDATE (spec.md open question "Title thresholds": by heaviest catch, total catches or coins?). The four names
-- are the GDD's (section 2.B). The numbers are a first guess against CreaturesConfig: a Reef fish tops out near
-- 160 kg, the Twilight zone near 580 kg, and only the Abyss gives a catch over 2000 kg. They live here because
-- src/shared/Config has no title table yet; `title` and `new` take the table as a parameter so the Config owner can
-- move it there without touching the rules.
Leaderboard.TITLE_THRESHOLDS = {
	{ minKg = 0, title = "Novato del Muelle" },
	{ minKg = 100, title = "Buzo Veterano" },
	{ minKg = 500, title = "Cazador Abisal" },
	{ minKg = 2000, title = "Señor del Vacío" },
} :: { Threshold }

-- Player-visible text (Spanish). A row holds a display name, which the player chose: every label that shows these
-- strings keeps RichText off, so markup typed into a name is shown as plain characters.
Leaderboard.RICH_TEXT = false
Leaderboard.TEXT = {
	header = "Mayores capturas del servidor",
	empty = "Aún no hay capturas",
	unknownName = "?",
}

-- Tolerance for sums of fractions of a second (0.1 ten times is not exactly 1).
local EPSILON = 1e-9

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function isWeight(value: any): boolean
	return isFinite(value) and value > 0
end

-- The title for a player whose heaviest catch weighs `kg`: the one with the highest `minKg` they reach. A weight
-- that is not a usable number, or one under every threshold, gets the lowest title. `thresholds` may be in any order.
function Leaderboard.title(kg: any, thresholds: { Threshold }?): string
	local list = thresholds or Leaderboard.TITLE_THRESHOLDS
	local weight: number = if isFinite(kg) then kg else -math.huge
	local reached: Threshold?, lowest: Threshold? = nil, nil
	for _, threshold in list do
		if lowest == nil or threshold.minKg < lowest.minKg then
			lowest = threshold
		end
		if weight >= threshold.minKg and (reached == nil or threshold.minKg > reached.minKg) then
			reached = threshold
		end
	end
	local chosen = reached or lowest
	return if chosen then chosen.title else ""
end

-- The heaviest usable entry of `profile.records` (speciesId -> kg). (nil, 0) when there is none. On a tie, the
-- species whose id sorts first, so the answer never depends on the order of the table.
local function heaviestRecord(profile: any): (string?, number)
	if type(profile) ~= "table" or type(profile.records) ~= "table" then
		return nil, 0
	end
	local speciesId: string?, kg = nil, 0
	for id, value in profile.records do
		if type(id) == "string" and id ~= "" and isWeight(value) then
			if value > kg or (value == kg and speciesId ~= nil and id < speciesId) then
				speciesId, kg = id, value
			end
		end
	end
	return speciesId, kg
end

-- The mutation of the fish that set a record, if that fish is still in the inventory; nil when it is not known.
local function mutationOf(profile: any, speciesId: string, kg: number): string?
	if type(profile.inventory) ~= "table" then
		return nil
	end
	for _, fish in profile.inventory do
		if
			type(fish) == "table"
			and fish.speciesId == speciesId
			and fish.kg == kg
			and type(fish.mutationId) == "string"
		then
			return fish.mutationId
		end
	end
	return nil
end

-- The heaviest catch a stored profile remembers (`records`: speciesId -> kg), to put a player on the board when they
-- join. The mutation is read from the inventory when the record fish is still there; otherwise it is left unknown.
-- Returns nil for a profile without a usable record. Never errors on a damaged profile.
function Leaderboard.bestFromProfile(profile: any): Catch?
	local speciesId, kg = heaviestRecord(profile)
	if speciesId == nil then
		return nil
	end
	return { speciesId = speciesId, kg = kg, mutationId = mutationOf(profile, speciesId, kg) }
end

-- One line of the board as plain text: "1. Ana · Void Dragon (Colossal) · 4100.5 kg". `names` carries the display
-- names of the species and the mutation (the service reads them from Config); the species falls back to its id, and
-- a Normal or unknown mutation is not written. Show it with RichText off (Leaderboard.RICH_TEXT).
function Leaderboard.rowText(rank: number, row: Row, names: { species: string?, mutation: string? }?): string
	local what = (names and names.species) or row.speciesId
	local mutation = names and names.mutation
	if mutation ~= nil and row.mutationId ~= nil and row.mutationId ~= "Normal" then
		what = string.format("%s (%s)", what, mutation)
	end
	return string.format("%d. %s · %s · %.1f kg", rank, row.name, what, row.kg)
end

function Leaderboard.new(opts: Options): Board
	assert(type(opts) == "table" and type(opts.clock) == "function", "Leaderboard.new: a clock is required")
	local size = opts.size or Leaderboard.TOP_SIZE
	local interval = opts.minInterval or Leaderboard.MIN_INTERVAL_SECONDS
	assert(size >= 1 and interval >= 0, "Leaderboard.new: the size and the interval must be positive")
	return setmetatable({
		_clock = opts.clock,
		_thresholds = opts.thresholds or Leaderboard.TITLE_THRESHOLDS,
		_size = size,
		_interval = interval,
		_species = opts.species,
		_entries = {} :: { [any]: Entry },
		_counter = 0,
		_sent = {} :: { Row }, -- what the clients were last told
		_sentAt = nil :: number?,
	}, Leaderboard)
end

-- The clock's reading, or nil when it is not a usable number.
local function read(clock: Clock): number?
	local ok, value = pcall(clock)
	if not ok or not isFinite(value) then
		return nil
	end
	return value
end

local function sameRows(a: { Row }, b: { Row }): boolean
	if #a ~= #b then
		return false
	end
	for i, row in a do
		local other = b[i]
		if
			row.name ~= other.name
			or row.speciesId ~= other.speciesId
			or row.kg ~= other.kg
			or row.mutationId ~= other.mutationId
		then
			return false
		end
	end
	return true
end

-- A player arrived. They get a title at once and a row with their first catch. Joining again only renames them.
function Leaderboard.join(self: Board, key: any, name: any)
	if key == nil then
		return
	end
	local shown: string = if type(name) == "string" and name ~= "" then name else Leaderboard.TEXT.unknownName
	local entry = self._entries[key]
	if entry then
		entry.name = shown
	else
		self._entries[key] = { name = shown, order = 0, best = nil }
	end
end

-- A player left: their row, their title and their weight are gone.
function Leaderboard.leave(self: Board, key: any)
	if key ~= nil then
		self._entries[key] = nil
	end
end

-- Puts a catch on the player's row when it is heavier than what the row holds.
local function accept(self: Board, entry: Entry, speciesId: string, kg: number, mutationId: string?): boolean
	if entry.best ~= nil and kg <= entry.best.kg then
		return false
	end
	self._counter += 1
	entry.order = self._counter
	entry.best = { speciesId = speciesId, kg = kg, mutationId = mutationId }
	return true
end

-- A catch of the player `key`, told by a caller. True when it becomes their heaviest (their row and maybe their title
-- changed); false for a lighter or equal one, for a player who is not here, and for anything that is not a catch with
-- a species and a positive finite weight. A board that was given the species table also refuses a species that is
-- not in it and a weight outside that species' [minKg, maxKg]: Rng rolls a weight inside that range and nothing
-- multiplies it afterwards. Only speciesId, kg and mutationId are copied: the rest of a FishInstance stays private.
function Leaderboard.report(self: Board, key: any, catch: any): boolean
	local entry = if key ~= nil then self._entries[key] else nil
	if entry == nil or type(catch) ~= "table" then
		return false
	end
	local speciesId, kg, mutationId = catch.speciesId, catch.kg, catch.mutationId
	if type(speciesId) ~= "string" or speciesId == "" or not isWeight(kg) then
		return false
	end
	if mutationId ~= nil and type(mutationId) ~= "string" then
		return false
	end
	local known = self._species
	if known ~= nil then
		local species = known[speciesId]
		if species == nil or kg < species.minKg or kg > species.maxKg then
			return false
		end
	end
	return accept(self, entry, speciesId, kg, mutationId)
end

-- Reads the player's live profile and puts their heaviest record on their row if it beats what the row holds. True
-- when the row (and maybe the title) changed. Cheap when nothing did: it walks `records` (one number per species)
-- and looks into the inventory, for the mutation, only when there is a new best. A sale changes nothing here: the
-- record stays in the profile and the row keeps the mutation it already has. A catch that report() already put on
-- the row is not a change either, so the two routes never produce two rows or two broadcasts.
-- The profile is written by the server (Profile.addCatch, from the RNG), so a stored record is never refused, even
-- one that today's species table would refuse through report() (a balance change, a removed species).
function Leaderboard.refresh(self: Board, key: any, profile: any): boolean
	local entry = if key ~= nil then self._entries[key] else nil
	if entry == nil then
		return false
	end
	local speciesId, kg = heaviestRecord(profile)
	if speciesId == nil or (entry.best ~= nil and kg <= entry.best.kg) then
		return false
	end
	return accept(self, entry, speciesId, kg, mutationOf(profile, speciesId, kg))
end

function Leaderboard.top(self: Board): { Row }
	local ranked: { Entry } = {}
	for _, entry in self._entries do
		if entry.best ~= nil then
			table.insert(ranked, entry)
		end
	end
	table.sort(ranked, function(a: Entry, b: Entry): boolean
		local x, y = a.best :: Catch, b.best :: Catch
		if x.kg ~= y.kg then
			return x.kg > y.kg
		end
		return a.order < b.order
	end)
	local rows: { Row } = {}
	for i = 1, math.min(#ranked, self._size) do
		local entry = ranked[i]
		local best = entry.best :: Catch
		rows[i] = { name = entry.name, speciesId = best.speciesId, kg = best.kg, mutationId = best.mutationId }
	end
	return rows
end

function Leaderboard.snapshot(self: Board): Payload
	return { top = self:top() }
end

function Leaderboard.heaviestKg(self: Board, key: any): number?
	local entry = if key ~= nil then self._entries[key] else nil
	if entry == nil then
		return nil
	end
	return if entry.best then entry.best.kg else 0
end

function Leaderboard.titleOf(self: Board, key: any): string?
	local kg = self:heaviestKg(key)
	if kg == nil then
		return nil
	end
	return Leaderboard.title(kg, self._thresholds)
end

-- The payload to broadcast now, or nil: when the board equals what was last sent, when the last broadcast was less
-- than the interval ago, or when the clock is broken. Returning a payload counts as sending it.
function Leaderboard.flush(self: Board): Payload?
	local rows = self:top()
	if sameRows(rows, self._sent) then
		return nil
	end
	local now = read(self._clock)
	if now == nil then
		return nil
	end
	local sentAt = self._sentAt
	-- `now < sentAt` is a clock that jumped back: waiting for it to catch up could take forever, so send.
	if sentAt ~= nil and now >= sentAt and now - sentAt < self._interval - EPSILON then
		return nil
	end
	self._sent = rows
	self._sentAt = now
	return { top = self:top() }
end

-- Seconds until flush() can send the pending change: 0 when it can go now, nil when nothing is pending. With a
-- broken clock it asks to try again in one interval.
function Leaderboard.waitSeconds(self: Board): number?
	if sameRows(self:top(), self._sent) then
		return nil
	end
	local now = read(self._clock)
	if now == nil then
		return self._interval
	end
	local sentAt = self._sentAt
	if sentAt == nil or now < sentAt then
		return 0
	end
	local left = sentAt + self._interval - now
	return if left <= EPSILON then 0 else left
end

return Leaderboard
