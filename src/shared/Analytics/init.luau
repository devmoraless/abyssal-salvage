--!strict
-- Pure rules of observability (plan.md, Observability): which onboarding funnel step is logged for whom, and what an
-- error report may contain. No services and no game:GetService: the engine's analytics call, the log sink, the clock
-- and the list of players are injected, so Lune tests all of it. AnalyticsService (server) is the glue.
--
-- The funnel: join -> first_cast -> first_catch -> first_sale -> second_session, one closed list. For each player:
--   funnel:load(key, profile)     when their profile loads. Reads what the profile proves (Analytics.evidence), then
--                                 logs `join` for a new player or `second_session` for one who played before.
--   funnel:step(key, stepName)    a caller saw first_cast, first_catch or first_sale happen. Logged at most once.
--   funnel:observe(key, profile)  the same, read from the live profile (a catch or a sale leaves a trace there).
--   funnel:leave(key, profile?)   the player is leaving: one last look at the profile (when given), then forget.
-- A step that cannot happen without an earlier one (a catch without a cast, a sale without a catch) logs the missing
-- earlier steps first, so the funnel never shows a later step without the ones it implies.
--
-- Error reports: Analytics.scrub removes player names, display names, user ids and the player part of instance paths;
-- a reporter (Analytics.newReporter) caps, deduplicates and rate-limits what goes to the sink, and never throws.
local Analytics = {}

export type Step = { index: number, name: string }
export type Identity = { userId: number, name: string, displayName: string }
export type Evidence = { returning: boolean, done: { [string]: boolean } }

-- The funnel these steps feed: the engine's one-time onboarding funnel (LogOnboardingFunnelStepEvent).
Analytics.FUNNEL_NAME = "Onboarding"

local STEPS: { Step } = {
	{ index = 1, name = "join" },
	{ index = 2, name = "first_cast" },
	{ index = 3, name = "first_catch" },
	{ index = 4, name = "first_sale" },
	{ index = 5, name = "second_session" },
}
for _, step in STEPS do
	table.freeze(step)
end
Analytics.STEPS = table.freeze(STEPS)

local STEP_INDEX: { [string]: number } = {}
for _, step in STEPS do
	STEP_INDEX[step.name] = step.index
end

-- What a step implies, in funnel order. join and second_session are decided by load and are not listed: no caller
-- may claim them.
local IMPLIES: { [string]: { string } } = {
	first_cast = {},
	first_catch = { "first_cast" },
	first_sale = { "first_cast", "first_catch" },
}
-- The steps a profile can show, in funnel order.
local OBSERVABLE = { "first_catch", "first_sale" }

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- What a stored profile proves about the player's past. It reads only fields that gameplay writes (catches, the
-- backpack, records, the bestiary, the harpoon level), never coins, the streak or purchases: another service may
-- write those while the profile is loading (a daily reward, a pass), and that must not make a new player look like
-- one who came back.
--   returning          there is a trace of an earlier session
--   done.first_cast    they caught something once, so they cast once
--   done.first_catch   stats.totalCatches > 0, or a fish, a record or a bestiary entry exists
--   done.first_sale    stats.totalCatches is greater than the fish in the backpack: selling is the only way a fish
--                      leaves it (Economy.sell, Economy.sellAll)
-- It never throws and never changes the profile; an unusable profile proves nothing.
function Analytics.evidence(profile: any): Evidence
	local done: { [string]: boolean } = {}
	if type(profile) ~= "table" then
		return { returning = false, done = done }
	end
	local stats = rawget(profile, "stats")
	local inventory = rawget(profile, "inventory")
	local records = rawget(profile, "records")
	local bestiary = rawget(profile, "bestiary")
	local level = rawget(profile, "harpoonLevel")
	local catches = if type(stats) == "table" then rawget(stats, "totalCatches") else nil
	local kept = if type(inventory) == "table" then #inventory else nil

	local caught = (isFiniteNumber(catches) and catches > 0)
		or (kept ~= nil and kept > 0)
		or (type(records) == "table" and next(records) ~= nil)
		or (type(bestiary) == "table" and next(bestiary) ~= nil)
	if caught then
		done.first_cast = true
		done.first_catch = true
	end
	if isFiniteNumber(catches) and kept ~= nil and catches > kept then
		done.first_cast = true
		done.first_catch = true
		done.first_sale = true
	end
	local returning = next(done) ~= nil or (isFiniteNumber(level) and level > 1)
	return { returning = returning, done = done }
end

export type FunnelConfig = { log: ((key: any, index: number, name: string) -> ())? }

-- `config.log(key, index, name)` sends one step to the engine. `key` is whatever the caller uses for a player (the
-- Player on the server): it is only compared and handed back, never read. A log that throws is swallowed, and the
-- step stays decided, so a broken analytics call can neither break the caller nor be retried on every later call.
function Analytics.newFunnel(config: FunnelConfig)
	local log = config.log
	local players: { [any]: { [string]: boolean } } = {}
	local count = 0
	local funnel = {}

	local function emit(key: any, done: { [string]: boolean }, name: string, logged: { string })
		done[name] = true
		table.insert(logged, name)
		if log ~= nil then
			pcall(log, key, STEP_INDEX[name], name)
		end
	end

	-- Logs `name` and, before it, every step it implies that is still missing.
	local function mark(key: any, done: { [string]: boolean }, name: string, logged: { string })
		for _, earlier in IMPLIES[name] do
			if not done[earlier] then
				emit(key, done, earlier, logged)
			end
		end
		emit(key, done, name, logged)
	end

	-- The profile of `key` loaded. Returns the names it logged: { "join" } for a new player, { "second_session" }
	-- for one whose profile shows an earlier session, {} when there is no profile or the player is already loaded.
	function funnel.load(_self: any, key: any, profile: any): { string }
		local logged: { string } = {}
		if key == nil or type(profile) ~= "table" or players[key] ~= nil then
			return logged
		end
		local evidence = Analytics.evidence(profile)
		local done = evidence.done
		players[key] = done
		count += 1
		if evidence.returning then
			-- Their join was their first session's: it is not logged again.
			done.join = true
			emit(key, done, "second_session", logged)
		else
			emit(key, done, "join", logged)
		end
		return logged
	end

	-- A caller saw the step happen. True when it was logged now; otherwise false and why: "unknown_step" (not in
	-- the list), "not_reportable" (join and second_session are decided by load), "not_loaded" (no profile yet, or
	-- the player left), "already_logged".
	function funnel.step(_self: any, key: any, name: any): (boolean, string?)
		if type(name) ~= "string" or STEP_INDEX[name] == nil then
			return false, "unknown_step"
		end
		if IMPLIES[name] == nil then
			return false, "not_reportable"
		end
		local done = if key ~= nil then players[key] else nil
		if done == nil then
			return false, "not_loaded"
		end
		if done[name] then
			return false, "already_logged"
		end
		mark(key, done, name, {})
		return true, nil
	end

	-- Logs what `profile` now proves and `done` does not have yet.
	local function look(key: any, done: { [string]: boolean }, profile: any, logged: { string })
		local evidence = Analytics.evidence(profile)
		for _, name in OBSERVABLE do
			if evidence.done[name] and not done[name] then
				mark(key, done, name, logged)
			end
		end
	end

	-- Reads the live profile and logs what it now proves (a first catch, a first sale). Returns the names logged.
	function funnel.observe(_self: any, key: any, profile: any): { string }
		local logged: { string } = {}
		local done = if key ~= nil then players[key] else nil
		if done == nil then
			return logged
		end
		look(key, done, profile, logged)
		return logged
	end

	-- The player is leaving. `profile`, when given, is read one last time (the same look as observe), so a first
	-- catch or a first sale since the last observe is not lost; then the player is forgotten. Returns the names
	-- logged: {} for a player who never loaded or already left, without a profile, or with nothing new. The player
	-- is forgotten first, so nothing that happens during the last look can leave them behind.
	function funnel.leave(_self: any, key: any, profile: any?): { string }
		local logged: { string } = {}
		local done = if key ~= nil then players[key] else nil
		if done == nil then
			return logged
		end
		players[key] = nil
		count -= 1
		if profile ~= nil then
			look(key, done, profile, logged)
		end
		return logged
	end

	-- How many players it remembers.
	function funnel.size(_self: any): number
		return count
	end

	return funnel
end

-- ---------------------------------------------------------------- scrubbing

Analytics.PLAYER_TOKEN = "<player>"
Analytics.INSTANCE_TOKEN = "<instance>"
Analytics.ID_TOKEN = "<id>"
Analytics.TRUNCATED = "..."
Analytics.MAX_MESSAGE = 300
Analytics.MAX_TRACE = 600
Analytics.MAX_SCRIPT = 120
Analytics.MAX_LINE = 1200
-- A user id shorter than this is not searched for as a bare number: it would also erase line numbers and counts.
-- The price: an account whose id has fewer digits keeps its id in a report when the id stands alone in the text (how
-- many such accounts still play is not known here). Its name, its display name and its Players.<name> path are
-- replaced like anyone's.
Analytics.MIN_ID_DIGITS = 5
-- Children of Workspace that are not characters, so their name is kept in a path.
Analytics.WORKSPACE_KEPT = table.freeze({ Map = true, Terrain = true, Camera = true })

-- Work is bounded for a huge input: only this many times the final length is read.
local PRE_CUT_FACTOR = 4
-- After such a cut the tail may hold part of a name, so at least this many bytes are dropped from the end.
local TAIL_GUARD = 96

-- While scrubbing, a replacement is one control byte, expanded at the end: so a name that is part of "<player>"
-- (say "play") can never match inside a replacement already made.
local MARK_PLAYER, MARK_INSTANCE, MARK_ID = "\0", "\1", "\2"

-- Replaces every occurrence of `needle` in `text`, compared as plain text and in any case. Never a Lua pattern.
local function replacePlain(text: string, lowerText: string, needle: string, mark: string): (string, string)
	local lowerNeedle = string.lower(needle)
	local first = string.find(lowerText, lowerNeedle, 1, true)
	if first == nil then
		return text, lowerText
	end
	local out: { string } = {}
	local from = 1
	local at: number?, to: number? = first, first + #lowerNeedle - 1
	while at ~= nil and to ~= nil do
		table.insert(out, string.sub(text, from, at - 1))
		table.insert(out, mark)
		from = to + 1
		at, to = string.find(lowerText, lowerNeedle, from, true)
	end
	table.insert(out, string.sub(text, from))
	local result = table.concat(out)
	return result, string.lower(result)
end

-- Cuts to `max` bytes without splitting a UTF-8 character, and says so.
local function cap(text: string, max: number, alreadyCut: boolean): string
	if #text <= max then
		return if alreadyCut then text .. Analytics.TRUNCATED else text
	end
	local cut = math.max(max, 0)
	while cut > 0 do
		local nextByte = string.byte(text, cut + 1)
		if nextByte == nil or nextByte < 0x80 or nextByte > 0xBF then
			break
		end
		cut -= 1
	end
	return string.sub(text, 1, cut) .. Analytics.TRUNCATED
end

-- Returns `text` with nothing in it that names a player. The rules, in order:
--   1. the path segment after `Players.` becomes <player>, whoever it is (also someone who left long ago);
--   2. the path segment after `Workspace.` becomes <instance> unless it is in WORKSPACE_KEPT (a character model is
--      named after its player);
--   3. the name and the display name of every identity given become <player>, wherever they appear, in any case,
--      also inside a longer word (a mangled word costs nothing, a leaked name does), longest names first;
--   4. a run of digits that is exactly the user id of an identity becomes <id> (ids of MIN_ID_DIGITS or more).
-- Then, if `maxLength` is given, the result is cut to it (plus the TRUNCATED mark). The cut comes after the
-- scrubbing, so it cannot leave half a name. Text with none of the above comes out unchanged. Never throws for a
-- list of identities; anything that is not a string becomes one first (nil is "").
function Analytics.scrub(text: any, identities: { Identity }, maxLength: number?): string
	if text == nil then
		return ""
	end
	local work: string = if type(text) == "string" then text else tostring(text)
	if work == "" then
		return ""
	end

	local needles: { string } = {}
	local ids: { [string]: boolean } = {}
	local longest = 0
	if type(identities) == "table" then
		for _, who in identities do
			if type(who) ~= "table" then
				continue
			end
			for _, name in { who.name, who.displayName } :: { any } do
				if type(name) == "string" and name ~= "" then
					table.insert(needles, name)
					longest = math.max(longest, #name)
				end
			end
			if isFiniteNumber(who.userId) then
				local digits = string.format("%.0f", math.abs(who.userId))
				if #digits >= Analytics.MIN_ID_DIGITS then
					ids[digits] = true
				end
			end
		end
	end
	table.sort(needles, function(a: string, b: string)
		if #a ~= #b then
			return #a > #b
		end
		return a < b
	end)

	local preCut = false
	if maxLength ~= nil and #work > maxLength * PRE_CUT_FACTOR then
		work = string.sub(work, 1, math.max(maxLength, 0) * PRE_CUT_FACTOR)
		preCut = true
	end

	-- The three marker bytes mean something below: none may come in from outside.
	work = string.gsub(work, "[%z\1\2]", "?")
	work = string.gsub(work, "(Players%.)[%w_]+", "%1" .. MARK_PLAYER)
	work = string.gsub(work, "[Ww]orkspace%.[%w_]+", function(path: string): string
		local dot = #"Workspace."
		if Analytics.WORKSPACE_KEPT[string.sub(path, dot + 1)] then
			return path
		end
		return string.sub(path, 1, dot) .. MARK_INSTANCE
	end)
	local lowered = string.lower(work)
	for _, needle in needles do
		work, lowered = replacePlain(work, lowered, needle, MARK_PLAYER)
	end
	if next(ids) ~= nil then
		work = string.gsub(work, "%d+", function(run: string): string
			return if ids[run] then MARK_ID else run
		end)
	end
	if preCut then
		work = string.sub(work, 1, math.max(#work - math.max(TAIL_GUARD, longest), 0))
	end

	work = string.gsub(work, "[%z\1\2]", {
		[MARK_PLAYER] = Analytics.PLAYER_TOKEN,
		[MARK_INSTANCE] = Analytics.INSTANCE_TOKEN,
		[MARK_ID] = Analytics.ID_TOKEN,
	})
	if maxLength ~= nil then
		work = cap(work, maxLength, preCut)
	end
	return work
end

-- ---------------------------------------------------------------- roster

-- A player who left is still scrubbed for this long: errors about a leaver arrive right after they go.
Analytics.RECENT_SECONDS = 600
Analytics.MAX_RECENT = 100

export type RosterConfig = { clock: () -> number }

-- Who is in the server and who left a moment ago: the identities Analytics.scrub must remove. Bounded: a leaver is
-- kept RECENT_SECONDS, and at most MAX_RECENT of them. It lives in server memory only and is never logged.
-- roster:version() is a number that changes whenever the identities may have: a reporter uses it to know that what
-- it learnt about a raw message is out of date.
function Analytics.newRoster(config: RosterConfig)
	local clock = config.clock
	local present: { [number]: Identity } = {}
	local recent: { { who: Identity, leftAt: number } } = {}
	local changes = 0
	local roster = {}

	local function dropRecent(userId: number)
		for i = #recent, 1, -1 do
			if recent[i].who.userId == userId then
				table.remove(recent, i)
			end
		end
	end

	-- Forgets the leavers whose time is up.
	local function expire()
		local now = clock()
		while recent[1] ~= nil and now - recent[1].leftAt >= Analytics.RECENT_SECONDS do
			table.remove(recent, 1)
			changes += 1
		end
	end

	function roster.join(_self: any, userId: any, name: any, displayName: any)
		if not isFiniteNumber(userId) then
			return
		end
		dropRecent(userId)
		changes += 1
		present[userId] = {
			userId = userId,
			name = if type(name) == "string" then name else "",
			displayName = if type(displayName) == "string" then displayName else "",
		}
	end

	function roster.leave(_self: any, userId: any)
		local who = if isFiniteNumber(userId) then present[userId] else nil
		if who == nil then
			return
		end
		present[userId] = nil
		changes += 1
		table.insert(recent, { who = who, leftAt = clock() })
		while #recent > Analytics.MAX_RECENT do
			table.remove(recent, 1)
		end
	end

	-- Everyone to scrub now: who is here, then who left less than RECENT_SECONDS ago.
	function roster.identities(_self: any): { Identity }
		expire()
		local out: { Identity } = {}
		for _, who in present do
			table.insert(out, who)
		end
		for _, entry in recent do
			table.insert(out, entry.who)
		end
		return out
	end

	-- Changes on every join and leave and when a leaver is forgotten (checked here, so the answer is current even
	-- if nobody asked for the identities since). Equal answers mean identities() would list the same people.
	function roster.version(_self: any): number
		expire()
		return changes
	end

	return roster
end

-- ---------------------------------------------------------------- reporter

Analytics.REPORT_PREFIX = "[ServerError]"
-- The same error is reported at once the first time, then at most once per interval, with how many times it
-- happened since. The interval is also the window of the overall limit.
Analytics.REPORT_INTERVAL_SECONDS = 60
-- Distinct errors remembered; a new one beyond this replaces the one seen longest ago.
Analytics.MAX_KEYS = 50
-- Lines sent per window, whatever the errors are (messages that differ every time would otherwise all be "first").
Analytics.MAX_REPORTS_PER_WINDOW = 20
-- After the clock went backwards, this many readings in a row that do not, spanning the interval, before a window
-- may again start on time an earlier window already used (see startsNewWindow).
Analytics.CLOCK_TRUST_READINGS = 20
-- Raw (unscrubbed) messages remembered so a repeat is counted without being scrubbed again; see newReporter.
-- Never more of them than keys, and a longer message is never remembered: at most MAX_RAW_KEYS * MAX_RAW_BYTES
-- bytes of raw text are held, in server memory only.
Analytics.MAX_RAW_KEYS = 50
Analytics.MAX_RAW_BYTES = 4096

export type ReporterConfig = {
	clock: () -> number,
	sink: (line: string) -> (),
	identities: () -> { Identity },
	-- Optional. A value that changes whenever identities() may answer differently (roster:version()). With it, the
	-- reporter remembers which key a raw message scrubbed to; without it, it remembers no raw message.
	version: (() -> any)?,
	-- Optional, for tests that count the work: stands in for Analytics.scrub. Never set on the server.
	scrub: ((text: any, identities: { Identity }, maxLength: number?) -> string)?,
}

-- Control characters (line breaks too) become a separator, so a report is one line.
local function oneLine(value: any): string
	if value == nil then
		return ""
	end
	local text: string = if type(value) == "string" then value else tostring(value)
	return (string.gsub(text, "%c+", " | "))
end

-- `config.sink(line)` receives each report: one line, at most MAX_LINE bytes,
--   [ServerError] count=N script=<path> message=<text> trace=<text>
-- with every part scrubbed (Analytics.scrub with `config.identities()`) and capped. Nothing else leaves it.
--
-- Scrubbing is the expensive part, so an error that cannot be reported now is only counted, without it:
--   * the window is full and the raw message is not a remembered one: it adds one to `suppressed`, nothing else;
--   * the raw message is a remembered one (same text, same roster version) and its error was reported less than
--     the interval ago, or the window is full: it adds one to that error's count (and to `suppressed` when the
--     window is what stopped it), exactly as if it had been scrubbed.
-- Why this cannot leak: a line is only ever built further down, from the results of scrub() called in that same
-- call with the identities of that moment. The remembered raw messages are used as table keys to find a counter;
-- they are never written anywhere, never part of a line, dropped when their error is evicted, when the roster
-- version changes and when there are too many, and bounded (MAX_RAW_KEYS, MAX_RAW_BYTES).
function Analytics.newReporter(config: ReporterConfig)
	local clock, sink, identities = config.clock, config.sink, config.identities
	local scrub: (any, { Identity }, number?) -> string = if type(config.scrub) == "function"
		then config.scrub :: any
		else Analytics.scrub
	local version: (() -> any)? = if type(config.version) == "function" then config.version else nil
	-- `lastSeen` and `seen` are positions in the order of arrival (`sequence`), not times: "seen longest ago" then
	-- has an answer whatever the clock says.
	local entries: { [string]: { pending: number, lastSent: number?, lastSeen: number } } = {}
	local size = 0
	local raws: { [string]: { key: string, seen: number } } = {}
	local rawCount = 0
	local rawVersion: any = nil
	local sequence = 0
	local lastNow = 0
	local windowStart: number? = nil
	-- Where the last window that came with a new budget began. `windowStart` is earlier than this only after the
	-- clock went backwards.
	local budgetStart = 0
	-- The readings since the clock last went backwards or was not a number: where they began and how many.
	local steadyFrom = 0
	local steadyReadings = 0
	local sentInWindow = 0
	local suppressed = 0
	local busy = false
	local reporter = {}

	-- The time, and what a faulty clock is not allowed to do with it. Called once per report.
	--   * A reading that is not a finite number (NaN compares false with everything, so no window would ever end
	--     and no error would ever be "recent") is replaced by the last good one: time stands still until the clock
	--     works again.
	--   * A reading earlier than the start of the window moves that start back to it and keeps what the window
	--     already sent: going backwards is never a new budget.
	local function readClock(): number
		local now = clock()
		if not isFiniteNumber(now) then
			steadyReadings = 0
			return lastNow
		end
		if steadyReadings == 0 or now < lastNow then
			steadyFrom = now
			steadyReadings = 1
		else
			steadyReadings += 1
		end
		lastNow = now
		if windowStart ~= nil and now < windowStart then
			windowStart = now
		end
		return now
	end

	-- True when a line offered now opens a window with a new budget: the interval has passed since this window
	-- began, and either
	--   * it has also passed since the last window that got a budget began (always so on a clock that never went
	--     backwards: this is then the whole rule, as it always was), so no stretch of clock time is used twice; or
	--   * the clock went backwards at some point, and has since given CLOCK_TRUST_READINGS readings in a row, none
	--     earlier than the one before, that span the interval: it is believed again.
	-- Without the second, one spike far forward would silence the reporter until the clock got there again;
	-- with only "the interval has passed since this window began", a clock that swings back and forth would get a
	-- new budget on every swing forward.
	local function startsNewWindow(now: number): boolean
		if windowStart == nil then
			return true
		end
		if now - windowStart < Analytics.REPORT_INTERVAL_SECONDS then
			return false
		end
		if now - budgetStart >= Analytics.REPORT_INTERVAL_SECONDS then
			return true
		end
		return steadyReadings >= Analytics.CLOCK_TRUST_READINGS
			and now - steadyFrom >= Analytics.REPORT_INTERVAL_SECONDS
	end

	-- True when this error was reported less than the interval ago. A report "in the future" (the clock went
	-- backwards since) counts from now instead: the error is neither reported every time nor silenced until the
	-- clock gets back there.
	local function sentRecently(entry: { lastSent: number? }, now: number): boolean
		local sentAt = entry.lastSent
		if sentAt == nil then
			return false
		end
		if now < sentAt then
			entry.lastSent = now
			return true
		end
		return now - sentAt < Analytics.REPORT_INTERVAL_SECONDS
	end

	-- True when a line offered now would be dropped: what `send` decides, known before paying for the line.
	local function windowIsFull(now: number): boolean
		return not startsNewWindow(now) and sentInWindow >= Analytics.MAX_REPORTS_PER_WINDOW
	end

	-- True when the line went out. A full window drops it and counts it; the next window says how many.
	local function send(now: number, line: string): boolean
		if startsNewWindow(now) then
			windowStart = now
			budgetStart = now
			sentInWindow = 0
			if suppressed > 0 then
				local dropped = suppressed
				suppressed = 0
				sentInWindow += 1
				sink(string.format("%s suppressed=%d", Analytics.REPORT_PREFIX, dropped))
			end
		end
		if sentInWindow >= Analytics.MAX_REPORTS_PER_WINDOW then
			suppressed += 1
			return false
		end
		sentInWindow += 1
		sink(string.sub(line, 1, Analytics.MAX_LINE))
		return true
	end

	local function forgetRaws()
		if rawCount > 0 then
			table.clear(raws)
			rawCount = 0
		end
	end

	-- Forgets the error seen longest ago, and every raw message that led to it.
	local function forgetOldest()
		local oldestKey: string? = nil
		local oldestSeen = math.huge
		for key, entry in entries do
			if entry.lastSeen < oldestSeen then
				oldestKey, oldestSeen = key, entry.lastSeen
			end
		end
		if oldestKey == nil then
			return
		end
		entries[oldestKey] = nil
		size -= 1
		for raw, known in raws do
			if known.key == oldestKey then
				raws[raw] = nil
				rawCount -= 1
			end
		end
	end

	-- `raw` scrubbed to `key` (an error that exists). The raw message seen longest ago makes room.
	local function remember(raw: string, key: string)
		local known = raws[raw]
		if known ~= nil then
			known.key, known.seen = key, sequence
			return
		end
		if rawCount >= Analytics.MAX_RAW_KEYS then
			local oldestRaw: string? = nil
			local oldestSeen = math.huge
			for other, entry in raws do
				if entry.seen < oldestSeen then
					oldestRaw, oldestSeen = other, entry.seen
				end
			end
			if oldestRaw ~= nil then
				raws[oldestRaw] = nil
				rawCount -= 1
			end
		end
		raws[raw] = { key = key, seen = sequence }
		rawCount += 1
	end

	local function handle(message: any, trace: any, scriptPath: any): boolean
		sequence += 1
		local now = readClock()
		local full = windowIsFull(now)

		-- The cheap answers first: no scrub, no list of identities.
		local raw: string? = nil
		if version ~= nil then
			local current = version()
			if current ~= rawVersion then
				rawVersion = current
				forgetRaws() -- the same text may scrub differently now
			end
			if type(message) == "string" and #message <= Analytics.MAX_RAW_BYTES then
				raw = message
			end
		end
		local known = if raw ~= nil then raws[raw] else nil
		local knownEntry = if known ~= nil then entries[known.key] else nil
		if known ~= nil and knownEntry ~= nil then
			local recent = sentRecently(knownEntry, now)
			if recent or full then
				known.seen = sequence
				knownEntry.pending += 1
				knownEntry.lastSeen = sequence
				if not recent then
					suppressed += 1 -- it was due, and the window dropped it
				end
				return false
			end
		elseif full then
			suppressed += 1
			return false
		end

		-- It may be reported, or it is not known yet: scrub it.
		local who = identities()
		local cleanMessage = scrub(oneLine(message), who, Analytics.MAX_MESSAGE)
		if type(cleanMessage) ~= "string" then
			error("scrub must return a string")
		end
		local entry = entries[cleanMessage]
		if entry == nil then
			if size >= Analytics.MAX_KEYS then
				forgetOldest()
			end
			entry = { pending = 0, lastSent = nil, lastSeen = sequence }
			entries[cleanMessage] = entry
			size += 1
		end
		if raw ~= nil then
			remember(raw, cleanMessage)
		end
		entry.pending += 1
		entry.lastSeen = sequence
		if sentRecently(entry, now) then
			return false -- counted; it goes out with the next report of this error
		end
		local line = string.format(
			"%s count=%d script=%s message=%s trace=%s",
			Analytics.REPORT_PREFIX,
			entry.pending,
			scrub(oneLine(scriptPath), who, Analytics.MAX_SCRIPT),
			cleanMessage,
			scrub(oneLine(trace), who, Analytics.MAX_TRACE)
		)
		if not send(now, line) then
			return false
		end
		entry.pending = 0
		entry.lastSent = now
		return true
	end

	-- One error: the message, the stack trace and the full name of the script, as ScriptContext.Error gives them.
	-- True when a line was sent to the sink. It never throws, whatever it is given and whatever the sink, the clock
	-- the identities or the version do: a failure in here is dropped, and so is an error raised while it is
	-- reporting (the error handler never reports itself). If the identities or the version cannot be read nothing
	-- is sent: an unscrubbed report is worse than none.
	function reporter.report(_self: any, message: any, trace: any, scriptPath: any): boolean
		if busy then
			return false
		end
		busy = true
		local ok, sent = pcall(handle, message, trace, scriptPath)
		busy = false
		return ok and sent == true
	end

	-- How many distinct errors it remembers.
	function reporter.size(_self: any): number
		return size
	end

	-- How many raw messages it remembers (never more than MAX_RAW_KEYS; 0 without `config.version`).
	function reporter.rawSize(_self: any): number
		return rawCount
	end

	return reporter
end

return Analytics
