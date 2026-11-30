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
--   funnel:leave(key)             forget the player.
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

	-- Reads the live profile and logs what it now proves (a first catch, a first sale). Returns the names logged.
	function funnel.observe(_self: any, key: any, profile: any): { string }
		local logged: { string } = {}
		local done = if key ~= nil then players[key] else nil
		if done == nil then
			return logged
		end
		local evidence = Analytics.evidence(profile)
		for _, name in OBSERVABLE do
			if evidence.done[name] and not done[name] then
				mark(key, done, name, logged)
			end
		end
		return logged
	end

	function funnel.leave(_self: any, key: any)
		if key ~= nil and players[key] ~= nil then
			players[key] = nil
			count -= 1
		end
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
-- A user id shorter than this is not searched for: it would also erase line numbers and counts. Every account
-- created since 2006 has a longer one.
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
function Analytics.newRoster(config: RosterConfig)
	local clock = config.clock
	local present: { [number]: Identity } = {}
	local recent: { { who: Identity, leftAt: number } } = {}
	local roster = {}

	local function dropRecent(userId: number)
		for i = #recent, 1, -1 do
			if recent[i].who.userId == userId then
				table.remove(recent, i)
			end
		end
	end

	function roster.join(_self: any, userId: any, name: any, displayName: any)
		if not isFiniteNumber(userId) then
			return
		end
		dropRecent(userId)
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
		table.insert(recent, { who = who, leftAt = clock() })
		while #recent > Analytics.MAX_RECENT do
			table.remove(recent, 1)
		end
	end

	-- Everyone to scrub now: who is here, then who left less than RECENT_SECONDS ago.
	function roster.identities(_self: any): { Identity }
		local now = clock()
		while recent[1] ~= nil and now - recent[1].leftAt >= Analytics.RECENT_SECONDS do
			table.remove(recent, 1)
		end
		local out: { Identity } = {}
		for _, who in present do
			table.insert(out, who)
		end
		for _, entry in recent do
			table.insert(out, entry.who)
		end
		return out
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

export type ReporterConfig = {
	clock: () -> number,
	sink: (line: string) -> (),
	identities: () -> { Identity },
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
function Analytics.newReporter(config: ReporterConfig)
	local clock, sink, identities = config.clock, config.sink, config.identities
	local entries: { [string]: { pending: number, lastSent: number?, lastSeen: number } } = {}
	local size = 0
	local windowStart: number? = nil
	local sentInWindow = 0
	local suppressed = 0
	local busy = false
	local reporter = {}

	-- True when the line went out. A full window drops it and counts it; the next window says how many.
	local function send(now: number, line: string): boolean
		if windowStart == nil or now - windowStart >= Analytics.REPORT_INTERVAL_SECONDS or now < windowStart then
			windowStart = now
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

	local function forgetOldest()
		local oldestKey: string? = nil
		local oldestSeen = math.huge
		for key, entry in entries do
			if entry.lastSeen < oldestSeen then
				oldestKey, oldestSeen = key, entry.lastSeen
			end
		end
		if oldestKey ~= nil then
			entries[oldestKey] = nil
			size -= 1
		end
	end

	local function handle(message: any, trace: any, scriptPath: any): boolean
		local who = identities()
		local cleanMessage = Analytics.scrub(oneLine(message), who, Analytics.MAX_MESSAGE)
		local now = clock()
		local entry = entries[cleanMessage]
		if entry == nil then
			if size >= Analytics.MAX_KEYS then
				forgetOldest()
			end
			entry = { pending = 0, lastSent = nil, lastSeen = now }
			entries[cleanMessage] = entry
			size += 1
		end
		entry.pending += 1
		entry.lastSeen = now
		local lastSent = entry.lastSent
		if lastSent ~= nil and now >= lastSent and now - lastSent < Analytics.REPORT_INTERVAL_SECONDS then
			return false -- counted; it goes out with the next report of this error
		end
		local line = string.format(
			"%s count=%d script=%s message=%s trace=%s",
			Analytics.REPORT_PREFIX,
			entry.pending,
			Analytics.scrub(oneLine(scriptPath), who, Analytics.MAX_SCRIPT),
			cleanMessage,
			Analytics.scrub(oneLine(trace), who, Analytics.MAX_TRACE)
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
	-- or the identities do: a failure in here is dropped, and so is an error raised while it is reporting (the
	-- error handler never reports itself). If the identities cannot be read nothing is sent: an unscrubbed report
	-- is worse than none.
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

	return reporter
end

return Analytics
