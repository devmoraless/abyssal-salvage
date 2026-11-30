--!strict
local Analytics = require("../src/shared/Analytics")
local Profile = require("../src/shared/Profile")

-- A Fake of the engine's funnel API: it keeps every step it was given, in order, so a test asserts on what reached
-- the "dashboard", and it can be told to fail.
local function fakeEngine(): any
	local engine = { calls = {} :: { any }, failing = false }
	function engine.log(key: any, index: number, name: string)
		if engine.failing then
			error("analytics is down")
		end
		table.insert(engine.calls, { key = key, index = index, name = name })
	end
	-- "join,first_cast" for one player, in the order they were logged.
	function engine.namesOf(key: any): string
		local out = {}
		for _, call in engine.calls do
			if call.key == key then
				table.insert(out, call.name)
			end
		end
		return table.concat(out, ",")
	end
	return engine
end

local function newFunnel(): (any, any)
	local engine = fakeEngine()
	return Analytics.newFunnel({ log = engine.log }), engine
end

local fishCounter = 0
local function catchFish(profile: any)
	fishCounter += 1
	local added = Profile.addCatch(
		profile,
		{
			id = "fish-" .. fishCounter,
			speciesId = "sardine",
			mutationId = "none",
			kg = 1,
			value = 10,
			caughtAt = 1,
		} :: any
	)
	assert(added.ok, "the test fish must be stored")
end

-- What Economy.sell does to a profile: the fish leaves the backpack and coins arrive.
local function sellOne(profile: any)
	table.remove(profile.inventory, 1)
	profile.coins += 10
end

local function identity(userId: number, name: string, displayName: string?): any
	return { userId = userId, name = name, displayName = displayName or name }
end

-- A reporter with a sink that keeps the lines, a roster and a clock the test moves by hand.
local function newReporter(options: any?): (any, { string }, any, { now: number })
	local time = { now = 1000 }
	local function clock(): number
		return time.now
	end
	local lines: { string } = {}
	local roster = Analytics.newRoster({ clock = clock })
	local config: any = {
		clock = clock,
		sink = function(line: string)
			table.insert(lines, line)
		end,
		identities = function()
			return roster:identities()
		end,
		version = function()
			return roster:version()
		end,
	}
	if options then
		for key, value in options do
			config[key] = value
		end
	end
	return Analytics.newReporter(config), lines, roster, time
end

local function contains(text: string, needle: string): boolean
	return string.find(string.lower(text), string.lower(needle), 1, true) ~= nil
end

local cases = {}

-- ---------------------------------------------------------------- funnel

function cases.logs_each_funnel_step_once()
	local funnel, engine = newFunnel()
	local profile = Profile.default()
	funnel:load("ana", profile)
	assert(engine.namesOf("ana") == "join", "a new player logs join when the profile loads: " .. engine.namesOf("ana"))

	assert(funnel:step("ana", "first_cast") == true, "the first cast is logged")
	assert(funnel:step("ana", "first_cast") == false, "the second cast is not")
	catchFish(profile)
	funnel:observe("ana", profile)
	catchFish(profile)
	funnel:observe("ana", profile)
	sellOne(profile)
	funnel:observe("ana", profile)
	sellOne(profile)
	funnel:observe("ana", profile)
	funnel:step("ana", "first_catch")
	funnel:step("ana", "first_sale")
	funnel:load("ana", profile) -- a second load of the same player changes nothing

	assert(
		engine.namesOf("ana") == "join,first_cast,first_catch,first_sale",
		"each step once, in order: " .. engine.namesOf("ana")
	)
	local indexes = {}
	for _, call in engine.calls do
		table.insert(indexes, tostring(call.index))
	end
	assert(table.concat(indexes, ",") == "1,2,3,4", "the engine gets the step numbers: " .. table.concat(indexes, ","))

	-- The fifth step: the same player comes back (a new server, the stored profile).
	local later, laterEngine = newFunnel()
	later:load("ana", profile)
	later:observe("ana", profile)
	later:step("ana", "first_cast")
	later:load("ana", profile)
	assert(laterEngine.namesOf("ana") == "second_session", "back again: " .. laterEngine.namesOf("ana"))
	assert(laterEngine.calls[1].index == 5, "second session is step 5")
end

function cases.funnel_steps_are_a_closed_ordered_list()
	local names = {}
	for position, step in Analytics.STEPS do
		assert(step.index == position, "the index is the position")
		table.insert(names, step.name)
	end
	assert(
		table.concat(names, ",") == "join,first_cast,first_catch,first_sale,second_session",
		"the five steps of plan.md, in order: " .. table.concat(names, ",")
	)
	assert(table.isfrozen(Analytics.STEPS), "nobody adds a step at run time")
	assert(Analytics.FUNNEL_NAME ~= nil and Analytics.FUNNEL_NAME ~= "", "the funnel has a name")
end

function cases.unknown_or_internal_step_is_refused()
	local funnel, engine = newFunnel()
	funnel:load("ana", Profile.default())
	local ok, reason = funnel:step("ana", "first_purchase")
	assert(ok == false and reason == "unknown_step", "a name outside the list: " .. tostring(reason))
	for _, bad in { 42, {}, true, "" } :: { any } do
		local refused, why = funnel:step("ana", bad)
		assert(refused == false and why == "unknown_step", "not a step name: " .. tostring(why))
	end
	-- join and second_session are decided when the profile loads: no caller may claim them.
	local a, whyA = funnel:step("ana", "second_session")
	local b, whyB = funnel:step("ana", "join")
	assert(a == false and whyA == "not_reportable", "second_session from a caller: " .. tostring(whyA))
	assert(b == false and whyB == "not_reportable", "join from a caller: " .. tostring(whyB))
	assert(engine.namesOf("ana") == "join", "nothing else was logged: " .. engine.namesOf("ana"))
end

function cases.returning_player_logs_second_session_not_join()
	local profile = Profile.default()
	catchFish(profile)
	local funnel, engine = newFunnel()
	local logged = funnel:load("ben", profile)
	assert(
		engine.namesOf("ben") == "second_session",
		"a profile with a catch has played before: " .. engine.namesOf("ben")
	)
	assert(#logged == 1 and logged[1] == "second_session", "load says what it logged")
	-- Their lifetime firsts are behind them: nothing they do today is a first.
	assert(funnel:step("ben", "first_cast") == false, "not their first cast ever")
	assert(funnel:step("ben", "first_catch") == false, "not their first catch ever")
	catchFish(profile)
	funnel:observe("ben", profile)
	assert(engine.namesOf("ben") == "second_session", "still only the return: " .. engine.namesOf("ben"))
	-- They never sold: that first is still ahead.
	sellOne(profile)
	funnel:observe("ben", profile)
	assert(engine.namesOf("ben") == "second_session,first_sale", "the first sale ever: " .. engine.namesOf("ben"))
end

function cases.evidence_reads_only_what_gameplay_writes()
	local fresh = Analytics.evidence(Profile.default())
	assert(fresh.returning == false, "a default profile is a new player")
	assert(next(fresh.done) == nil, "with nothing done")

	-- Coins, the streak and purchases may be written by other services while the profile loads (a daily reward, a
	-- pass): they must not turn a new player into a returning one.
	local gifted = Profile.default()
	gifted.coins = 500
	gifted.streak = { day = 1, lastUtcDay = 20000 }
	gifted.purchases = { receipt = true }
	local evidence = Analytics.evidence(gifted)
	assert(evidence.returning == false, "coins, streak and purchases are not proof of an earlier session")
	assert(next(evidence.done) == nil, "nor of a sale")

	local caught = Profile.default()
	catchFish(caught)
	local one = Analytics.evidence(caught)
	assert(one.returning == true, "a catch is proof")
	assert(one.done.first_cast == true and one.done.first_catch == true, "a catch implies a cast")
	assert(one.done.first_sale == nil, "every catch is still in the backpack: nothing was sold")
	sellOne(caught)
	assert(Analytics.evidence(caught).done.first_sale == true, "more catches than fish kept: one was sold")

	local upgraded = Profile.default()
	upgraded.harpoonLevel = 2
	assert(Analytics.evidence(upgraded).returning == true, "a better harpoon is proof of an earlier session")

	for _, junk in { 0, "profile", false, {}, { stats = "x", inventory = 5 } } :: { any } do
		local result = Analytics.evidence(junk)
		assert(result.returning == false and next(result.done) == nil, "an unusable profile proves nothing")
	end
	assert(Analytics.evidence(nil).returning == false, "nil proves nothing")
end

function cases.later_step_logs_the_steps_it_implies_first()
	-- A sale reported before anyone reported the cast or the catch: nobody sells without both, so the funnel gets
	-- the missing steps first, in order, and each still only once.
	local funnel, engine = newFunnel()
	funnel:load("cy", Profile.default())
	assert(funnel:step("cy", "first_sale") == true, "the sale is logged")
	assert(engine.namesOf("cy") == "join,first_cast,first_catch,first_sale", "in order: " .. engine.namesOf("cy"))
	assert(funnel:step("cy", "first_catch") == false, "the implied catch is not logged again")
	assert(funnel:step("cy", "first_cast") == false, "nor the cast")

	-- A catch seen in the profile with no cast reported (today nobody reports casts): the cast is logged with it.
	local other, otherEngine = newFunnel()
	local profile = Profile.default()
	other:load("di", profile)
	catchFish(profile)
	local logged = other:observe("di", profile)
	assert(
		otherEngine.namesOf("di") == "join,first_cast,first_catch",
		"catch implies cast: " .. otherEngine.namesOf("di")
	)
	assert(table.concat(logged, ",") == "first_cast,first_catch", "observe says what it logged")
end

function cases.player_not_loaded_or_gone_is_ignored_and_forgotten()
	local funnel, engine = newFunnel()
	local ok, reason = funnel:step("eve", "first_cast")
	assert(ok == false and reason == "not_loaded", "before the profile loads: " .. tostring(reason))
	assert(#funnel:observe("eve", Profile.default()) == 0, "observe before load does nothing")
	assert(#funnel:load("eve", nil) == 0, "a load with no profile is not a load")
	assert(funnel:step("eve", "first_cast") == false, "still not loaded")
	assert(#engine.calls == 0, "nothing was logged")
	assert(funnel:size() == 0, "and nothing is kept")

	for i = 1, 50 do
		funnel:load("player" .. i, Profile.default())
	end
	assert(funnel:size() == 50, "one entry per loaded player")
	for i = 1, 50 do
		funnel:leave("player" .. i)
	end
	funnel:leave("nobody") -- leaving twice, or without ever loading, is fine
	assert(funnel:size() == 0, "a player who leaves is forgotten: the table cannot grow for the server's life")
	local gone, why = funnel:step("player1", "first_cast")
	assert(gone == false and why == "not_loaded", "a step for someone who left is ignored")
end

function cases.failing_engine_cannot_break_the_funnel()
	local funnel, engine = newFunnel()
	engine.failing = true
	local ok, logged = pcall(function()
		return funnel:load("fay", Profile.default())
	end)
	assert(ok, "a throwing engine call does not escape: " .. tostring(logged))
	assert(
		pcall(function()
			funnel:step("fay", "first_cast")
		end),
		"nor from step"
	)
	engine.failing = false
	-- No retry storm: a step that failed to send is not sent again on every later call.
	assert(funnel:step("fay", "first_cast") == false, "the step stays decided")
	assert(#engine.calls == 0, "nothing reached the engine while it was down")
	assert(funnel:step("fay", "first_catch") == true, "and the funnel goes on")
	assert(engine.namesOf("fay") == "first_catch", "with the next step: " .. engine.namesOf("fay"))

	-- A funnel built with no log at all still decides, and never throws.
	local silent = Analytics.newFunnel({})
	assert(
		pcall(function()
			silent:load("gus", Profile.default())
			silent:step("gus", "first_cast")
		end),
		"no engine at all is fine"
	)
end

-- ---------------------------------------------------------------- scrubbing

function cases.error_reports_carry_no_player_names()
	local reporter, lines, roster = newReporter()
	roster:join(4821337, "xX_Shark99_Xx", "Sharky")
	roster:join(77120045, "ana_lopez", "Ana")
	local reported = reporter:report(
		"Players.xX_Shark99_Xx.PlayerGui.Hud:14: could not pay Sharky (4821337): Ana has no coins",
		"Workspace.ana_lopez.Humanoid, line 3\nServerScriptService.Server.Services.EconomyService, line 80 - function sell",
		"Workspace.ana_lopez.Animate"
	)
	assert(reported == true, "the first error is reported")
	assert(#lines == 1, "as one line")
	local line = lines[1]
	for _, secret in { "Shark", "ana_lopez", "Ana", "Sharky", "4821337", "77120045" } do
		assert(not contains(line, secret), "the report must not contain " .. secret .. ": " .. line)
	end
	assert(contains(line, "Players.<player>.PlayerGui.Hud:14"), "the path keeps its shape: " .. line)
	assert(contains(line, "EconomyService, line 80"), "the trace keeps what is not a name: " .. line)
	assert(not string.find(line, "\n", 1, true), "one line, no line breaks")

	-- A player who has just left is still scrubbed: errors about a leaver arrive right after they go.
	roster:leave(4821337)
	reporter:report("Sharky left with xX_Shark99_Xx's data unsaved", "", nil)
	assert(#lines == 2, "a different error is a new report")
	assert(not contains(lines[2], "Shark"), "the leaver's names are still removed: " .. lines[2])
end

function cases.scrub_replaces_names_as_plain_text()
	local people = {
		identity(111111, "a.b-c[d]%e", "50%.off"), -- every character that is magic in a Lua pattern
		identity(222222, "Mike", "MIKE THE GREAT"),
	}
	local out = Analytics.scrub("kicked a.b-c[d]%e and 50%.off today", people)
	assert(out == "kicked <player> and <player> today", "pattern characters are plain text: " .. out)
	assert(Analytics.scrub("axb-c[d]%e", people) == "axb-c[d]%e", "a dot in a name is a dot, not any character")

	out = Analytics.scrub("mike, MIKE and mIkE; Mike the Great too", people)
	assert(out == "<player>, <player> and <player>; <player> too", "any case: " .. out)

	-- Inside an ordinary word the name still goes: a mangled word costs nothing, a leaked name does.
	out = Analytics.scrub("the Mikes microphone", { identity(1, "Mike"), identity(2, "micro") })
	assert(out == "the <player>s <player>phone", "a name inside a word is removed too: " .. out)

	-- A name that is part of the replacement text, or of another name, does not corrupt the output.
	out = Analytics.scrub("player Bob and Bobby", { identity(1, "Bob"), identity(2, "Bobby"), identity(3, "play") })
	assert(out == "<player>er <player> and <player>", "longest first, tokens are never rescanned: " .. out)

	assert(Analytics.scrub("nothing here", { identity(1, "", "") }) == "nothing here", "an empty name matches nothing")

	-- Control bytes in the input cannot pass for a replacement mark.
	out = Analytics.scrub(
		"a" .. string.char(0) .. "b" .. string.char(1) .. "c" .. string.char(2) .. "d Bob",
		{ identity(1, "Bob") }
	)
	assert(out == "a?b?c?d <player>", "control bytes are neutralized: " .. out)
end

function cases.scrub_replaces_paths_and_ids()
	local nobody = {}
	-- Even with no roster at all (someone long gone), the segment after Players. is never kept.
	local out = Analytics.scrub("Players.OldFriend_7.PlayerGui.Shop is not a valid member", nobody)
	assert(out == "Players.<player>.PlayerGui.Shop is not a valid member", "after Players.: " .. out)
	out = Analytics.scrub("Workspace.OldFriend_7.Humanoid died; workspace.someone.Head too", nobody)
	assert(out == "Workspace.<instance>.Humanoid died; workspace.<instance>.Head too", "character models: " .. out)
	out = Analytics.scrub("Workspace.Map.CentralRig.SellNPC is missing", nobody)
	assert(out == "Workspace.Map.CentralRig.SellNPC is missing", "the map is not a player: " .. out)

	local people = { identity(1234567890, "Zed"), identity(-12, "StudioTester") }
	out = Analytics.scrub("could not load 1234567890 (key p_1234567890) at line 212, code 12", people)
	assert(
		out == "could not load <id> (key p_<id>) at line 212, code 12",
		"a present player's id, not other numbers: " .. out
	)
	out = Analytics.scrub("stamp 91234567890 and 12345678901", people)
	assert(
		out == "stamp 91234567890 and 12345678901",
		"a longer number that only contains the id is left alone: " .. out
	)
end

function cases.scrub_leaves_clean_text_alone_and_caps_length()
	local people = { identity(123456, "Quartz", "Onyx") }
	local clean = "ServerScriptService.Server.Services.FishingService:212: attempt to index nil with 'kg'"
	assert(Analytics.scrub(clean, people) == clean, "no names: unchanged")
	assert(Analytics.scrub("", people) == "", "empty stays empty")
	assert(Analytics.scrub(nil, people) == "", "nil is empty")
	assert(type(Analytics.scrub(42 :: any, people)) == "string", "anything else becomes text")

	local long = string.rep("x", Analytics.MAX_MESSAGE + 500)
	local capped = Analytics.scrub(long, people, Analytics.MAX_MESSAGE)
	assert(#capped <= Analytics.MAX_MESSAGE + #Analytics.TRUNCATED, "capped: " .. #capped)
	assert(string.sub(capped, 1, Analytics.MAX_MESSAGE) == string.rep("x", Analytics.MAX_MESSAGE), "the head is kept")
	assert(string.sub(capped, -#Analytics.TRUNCATED) == Analytics.TRUNCATED, "and marked as cut")

	-- The cut cannot leave half a name behind: scrubbing happens before the cut.
	local edge = string.rep("y", 96) .. "Quartz" .. string.rep("z", 50)
	local cut = Analytics.scrub(edge, people, 99)
	assert(not contains(cut, "Qua"), "a name across the cut is not half kept: " .. cut)

	-- A huge message is cut before the work, and its tail is dropped rather than risk a partial name.
	local huge = string.rep("Quartz ", 100000)
	local result = Analytics.scrub(huge, people, 200)
	assert(#result <= 200 + #Analytics.TRUNCATED, "bounded output: " .. #result)
	assert(not contains(result, "Qua") and not contains(result, "rtz"), "no fragment of the name: " .. result)

	-- A cut never ends in the middle of a UTF-8 character.
	local accents = Analytics.scrub(string.rep("é", 40), {}, 5)
	assert(utf8.len(accents) ~= nil, "still valid UTF-8 after the cut")
end

function cases.roster_remembers_recent_leavers_for_a_bounded_time()
	local time = { now = 0 }
	local roster = Analytics.newRoster({
		clock = function()
			return time.now
		end,
	})
	roster:join(1, "Ana", "Anita")
	roster:join(2, "Ben", "Ben")
	assert(#roster:identities() == 2, "both are here")
	roster:leave(1)
	assert(#roster:identities() == 2, "a leaver is still known for a while")
	time.now = Analytics.RECENT_SECONDS + 1
	local left = roster:identities()
	assert(#left == 1 and left[1].name == "Ben", "and then forgotten")

	-- Many players passing through cannot make it grow without bound.
	for i = 10, 10 + Analytics.MAX_RECENT * 3 do
		roster:join(i, "guest" .. i, "Guest")
		roster:leave(i)
	end
	assert(#roster:identities() <= Analytics.MAX_RECENT + 1, "bounded: " .. #roster:identities())
	roster:leave(999) -- someone never seen
	roster:join(2, "Ben", "Ben") -- joining twice keeps one entry
	local bens = 0
	for _, who in roster:identities() do
		if who.name == "Ben" then
			bens += 1
		end
	end
	assert(bens == 1, "one entry per player")
end

-- ---------------------------------------------------------------- reporter

function cases.same_error_in_a_loop_is_reported_at_a_bounded_rate()
	local reporter, lines, _, time = newReporter()
	for _ = 1, 5000 do
		reporter:report("attempt to index nil with 'kg'", "FishingService, line 212", "FishingService")
	end
	assert(#lines == 1, "one report for 5000 identical errors: " .. #lines)
	assert(contains(lines[1], "count=1 "), "the first one, at once: " .. lines[1])

	time.now += Analytics.REPORT_INTERVAL_SECONDS
	reporter:report("attempt to index nil with 'kg'", "FishingService, line 212", "FishingService")
	assert(#lines == 2, "after the interval, one more")
	assert(contains(lines[2], "count=5000 "), "with how many happened since the last report: " .. lines[2])

	-- Two players hitting the same bug are one error: the key is the scrubbed message.
	local other, otherLines, roster = newReporter()
	roster:join(555555, "Ana", "Ana")
	roster:join(666666, "Ben", "Ben")
	other:report("Players.Ana.PlayerGui.Hud:3: boom for Ana", "", nil)
	other:report("Players.Ben.PlayerGui.Hud:3: boom for Ben", "", nil)
	assert(#otherLines == 1, "the same error for two players is one report: " .. #otherLines)
end

function cases.distinct_errors_are_bounded_in_memory_and_in_rate()
	local reporter, lines, _, time = newReporter()
	for i = 1, Analytics.MAX_KEYS * 10 do
		reporter:report("unique failure number " .. i, "", nil)
	end
	assert(reporter:size() <= Analytics.MAX_KEYS, "distinct keys kept are bounded: " .. reporter:size())
	assert(
		#lines == Analytics.MAX_REPORTS_PER_WINDOW,
		"and so are the lines per window, whatever the messages say: " .. #lines
	)

	-- The next window says how many were dropped, then goes on.
	time.now += Analytics.REPORT_INTERVAL_SECONDS
	reporter:report("a new failure", "", nil)
	local dropped = Analytics.MAX_KEYS * 10 - Analytics.MAX_REPORTS_PER_WINDOW
	assert(
		contains(lines[#lines - 1], "suppressed=" .. dropped),
		"the dropped reports are counted: " .. lines[#lines - 1]
	)
	assert(contains(lines[#lines], "a new failure"), "and reporting goes on: " .. lines[#lines])
end

function cases.reporter_never_throws_and_never_reports_itself()
	-- A sink that fails.
	local reporter = Analytics.newReporter({
		clock = function()
			return 0
		end,
		sink = function()
			error("the log is broken")
		end,
		identities = function()
			return {}
		end,
	})
	local ok, result = pcall(function()
		return reporter:report("boom", "trace", "Script")
	end)
	assert(ok and result == false, "a failing sink is swallowed: " .. tostring(result))

	-- A sink whose own work raises an error that comes back into the reporter: it is dropped, not reported again.
	local depth, lines = 0, {}
	local looping: any
	looping = Analytics.newReporter({
		clock = function()
			return 0
		end,
		sink = function(line: string)
			depth += 1
			assert(depth < 5, "the reporter called itself")
			table.insert(lines, line)
			looping:report("error inside the error handler " .. depth, "", nil)
		end,
		identities = function()
			return {}
		end,
	})
	assert(looping:report("boom", "", nil) == true, "the outer error is reported")
	assert(#lines == 1 and depth == 1, "the error raised while reporting is not: " .. #lines)

	-- If the names cannot be read, nothing is sent: an unscrubbed report is worse than none.
	local sent = 0
	local blind = Analytics.newReporter({
		clock = function()
			return 0
		end,
		sink = function()
			sent += 1
		end,
		identities = function()
			error("no roster")
		end,
	})
	assert(blind:report("Sharky broke it", "", nil) == false and sent == 0, "no names, no report")

	-- Junk arguments, as an engine event might hand over.
	local junk, junkLines = newReporter()
	assert(
		pcall(function()
			junk:report(nil, nil, nil)
			junk:report({} :: any, 5 :: any, true :: any)
		end),
		"anything is accepted"
	)
	for _, line in junkLines do
		assert(type(line) == "string" and #line <= Analytics.MAX_LINE, "and what is sent is a bounded line")
	end
end

function cases.report_line_is_bounded_and_structured()
	local reporter, lines, roster = newReporter()
	roster:join(31415926, "Pim", "Pim")
	reporter:report(string.rep("m", 5000), string.rep("t\n", 5000), string.rep("s", 5000))
	assert(#lines == 1, "one line")
	assert(#lines[1] <= Analytics.MAX_LINE, "bounded length: " .. #lines[1])
	assert(
		string.sub(lines[1], 1, #Analytics.REPORT_PREFIX) == Analytics.REPORT_PREFIX,
		"a prefix to search the log by"
	)
	assert(contains(lines[1], "message=") and contains(lines[1], "trace=") and contains(lines[1], "script="), "fields")
	assert(not contains(lines[1], "31415926"), "the report carries no user id of its own")
end

-- ---------------------------------------------------------------- AS-043: the cheap path, the last look, the clock

-- A scrub that counts its calls and otherwise is the real one: the tests assert on how much work was done AND on
-- what came out.
local function countingScrub(): (any, { calls: number })
	local counter = { calls = 0 }
	return function(text: any, who: any, maxLength: number?): string
		counter.calls += 1
		return Analytics.scrub(text, who, maxLength)
	end,
		counter
end

function cases.a_full_window_skips_the_scrub()
	local scrub, counter = countingScrub()
	local reporter, lines, roster, time = newReporter({ scrub = scrub })
	roster:join(555555, "Ana", "Ana")
	local raw = "Players.Ana.PlayerGui.Hud:3: boom for Ana 555555"

	-- One repeated raw message is scrubbed for its report (message, script and trace) and then only counted.
	assert(reporter:report(raw, "trace of Ana", "Players.Ana.Script") == true, "the first one is reported")
	assert(counter.calls == 3, "one report scrubs its three parts: " .. counter.calls)
	for _ = 1, 1000 do
		assert(reporter:report(raw, "trace of Ana", "Players.Ana.Script") == false, "a repeat is only counted")
	end
	assert(counter.calls == 3, "1000 repeats of one raw message cost no scrub: " .. counter.calls)
	assert(#lines == 1, "and no line: " .. #lines)

	-- Fill the window with other errors.
	for i = 1, Analytics.MAX_REPORTS_PER_WINDOW - 1 do
		reporter:report("unique failure number " .. i, "", nil)
	end
	assert(#lines == Analytics.MAX_REPORTS_PER_WINDOW, "the window is full: " .. #lines)

	-- Now nothing can be reported: nothing is scrubbed, whatever arrives.
	local before = counter.calls
	for i = 1, 500 do
		assert(
			reporter:report("storm " .. i .. " for Ana 555555", "trace of Ana", "Players.Ana.Script") == false,
			"a full window reports nothing"
		)
	end
	for _ = 1, 100 do
		reporter:report(raw, "trace of Ana", "Players.Ana.Script")
	end
	assert(counter.calls == before, "a full window costs no scrub: " .. (counter.calls - before))
	assert(#lines == Analytics.MAX_REPORTS_PER_WINDOW, "and sends no line: " .. #lines)
	assert(reporter:size() <= Analytics.MAX_KEYS, "keys stay bounded: " .. reporter:size())
	assert(reporter:rawSize() <= Analytics.MAX_RAW_KEYS, "raw messages kept stay bounded: " .. reporter:rawSize())

	-- The next window still says how many were dropped and how many times the repeated error happened.
	time.now += Analytics.REPORT_INTERVAL_SECONDS
	assert(reporter:report(raw, "trace of Ana", "Players.Ana.Script") == true, "the next window reports again")
	assert(#lines == Analytics.MAX_REPORTS_PER_WINDOW + 2, "the dropped count and the error: " .. #lines)
	assert(
		lines[#lines - 1] == Analytics.REPORT_PREFIX .. " suppressed=500",
		"every error skipped unscrubbed is counted as dropped: " .. lines[#lines - 1]
	)
	assert(
		lines[#lines]
			== "[ServerError] count=1101 script=Players.<player>.Script message=Players.<player>.PlayerGui.Hud:3: boom for <player> <id> trace=trace of <player>",
		"the repeats are counted on their error, and the line is what it always was: " .. lines[#lines]
	)
	for _, line in lines do
		assert(not contains(line, "Ana") and not contains(line, "555555"), "nothing unscrubbed went out: " .. line)
	end
end

function cases.two_raw_messages_with_one_scrubbed_key_still_merge()
	local scrub, counter = countingScrub()
	local reporter, lines, roster, time = newReporter({ scrub = scrub })
	roster:join(555555, "Ana", "Ana")
	roster:join(666666, "Ben", "Ben")
	local ana = "Players.Ana.PlayerGui.Hud:3: boom for Ana"
	local ben = "Players.Ben.PlayerGui.Hud:3: boom for Ben"

	assert(reporter:report(ana, "", nil) == true, "the first player's error is reported")
	for _ = 1, 3 do
		assert(reporter:report(ben, "", nil) == false, "the same bug for another player is the same error")
	end
	for _ = 1, 2 do
		reporter:report(ana, "", nil)
	end
	assert(#lines == 1, "one line for one bug: " .. #lines)
	assert(reporter:size() == 1, "one key: " .. reporter:size())
	assert(reporter:rawSize() == 2, "two raw messages lead to it: " .. reporter:rawSize())
	-- 3 for the report, then 1 the first time the second raw message is seen (to learn its key).
	assert(counter.calls == 4, "each raw message is scrubbed once, not per occurrence: " .. counter.calls)

	time.now += Analytics.REPORT_INTERVAL_SECONDS
	assert(reporter:report(ben, "", nil) == true, "after the interval it is reported again")
	assert(
		lines[2] == "[ServerError] count=6 script= message=Players.<player>.PlayerGui.Hud:3: boom for <player> trace=",
		"both players' errors are counted on the one key: " .. lines[2]
	)
end

function cases.a_roster_change_forgets_what_raw_messages_scrubbed_to()
	local scrub, counter = countingScrub()
	local reporter, lines, roster, time = newReporter({ scrub = scrub })
	local raw = "boom for Cleo 424242"

	-- Nobody called Cleo is known: the text is clean as far as anyone can tell (as it always was).
	reporter:report(raw, "", nil)
	reporter:report(raw, "", nil)
	assert(#lines == 1 and counter.calls == 3, "reported once, counted once: " .. counter.calls)

	-- Cleo joins. The same raw text now scrubs differently: what was learnt about it is thrown away.
	roster:join(424242, "Cleo", "Cleo")
	assert(reporter:report(raw, "", nil) == true, "it is a new error now, scrubbed again")
	assert(reporter:rawSize() == 1, "only the new answer is kept: " .. reporter:rawSize())
	assert(
		lines[2] == "[ServerError] count=1 script= message=boom for <player> <id> trace=",
		"with the name and the id gone: " .. lines[2]
	)
	local before = counter.calls
	for _ = 1, 10 do
		reporter:report(raw, "", nil)
	end
	assert(counter.calls == before, "and then it is cheap again: " .. (counter.calls - before))
	time.now += Analytics.REPORT_INTERVAL_SECONDS
	reporter:report(raw, "", nil)
	assert(contains(lines[3], "count=11 ") and not contains(lines[3], "Cleo"), "counted, never named: " .. lines[3])
	for index = 2, #lines do
		assert(
			not contains(lines[index], "Cleo") and not contains(lines[index], "424242"),
			"no line after the join names the player: " .. lines[index]
		)
	end

	-- A leaver stops being scrubbed after RECENT_SECONDS (today's rule): the cached answer goes with them, so the
	-- reporter says what a reporter without the cheap path says.
	local function leaverStory(options: any): { string }
		local subject, out, people, clock = newReporter(options)
		people:join(777777, "Dario", "Dario")
		subject:report("boom for Dario", "", nil)
		people:leave(777777)
		subject:report("boom for Dario", "", nil)
		clock.now += Analytics.RECENT_SECONDS + 1
		subject:report("boom for Dario", "", nil)
		subject:report("boom for Dario", "", nil)
		return out
	end
	local cheap = leaverStory(nil)
	local plain = leaverStory({ version = false })
	assert(#cheap == #plain and #cheap == 2, "the same lines with and without the cheap path: " .. #cheap)
	for index, line in plain do
		assert(cheap[index] == line, "line " .. index .. " is the same: " .. cheap[index])
	end
end

function cases.the_cheap_path_keeps_both_tables_bounded()
	local reporter, lines, roster, time = newReporter()
	roster:join(555555, "Ana", "Ana")
	-- Many raw messages for few keys, and many keys: neither table may pass its cap, in any window.
	for round = 1, 6 do
		for i = 1, Analytics.MAX_RAW_KEYS * 3 do
			reporter:report("bug " .. (i % 7) .. " for Ana, attempt " .. i .. " of round " .. round, "", nil)
			assert(reporter:size() <= Analytics.MAX_KEYS, "keys: " .. reporter:size())
			assert(reporter:rawSize() <= Analytics.MAX_RAW_KEYS, "raw messages: " .. reporter:rawSize())
		end
		time.now += Analytics.REPORT_INTERVAL_SECONDS
	end
	assert(Analytics.MAX_RAW_KEYS <= Analytics.MAX_KEYS, "never more raw messages than keys")

	-- A key that is evicted takes its raw messages with it.
	local small, _, _, clock = newReporter()
	small:report("the first error", "", nil)
	assert(small:rawSize() == 1, "kept while its key is")
	clock.now += Analytics.REPORT_INTERVAL_SECONDS -- a new window, so the next ones are scrubbed and stored
	for i = 1, Analytics.MAX_KEYS do
		small:report("another error " .. i, "", nil)
		if i % Analytics.MAX_REPORTS_PER_WINDOW == 0 then
			clock.now += Analytics.REPORT_INTERVAL_SECONDS
		end
	end
	assert(small:size() == Analytics.MAX_KEYS, "the oldest key was replaced: " .. small:size())
	local scrub, counter = countingScrub()
	local checked, checkedLines, _, checkedClock = newReporter({ scrub = scrub })
	checked:report("the first error", "", nil)
	checkedClock.now += Analytics.REPORT_INTERVAL_SECONDS
	for i = 1, Analytics.MAX_KEYS do
		checked:report("another error " .. i, "", nil)
		if i % Analytics.MAX_REPORTS_PER_WINDOW == 0 then
			checkedClock.now += Analytics.REPORT_INTERVAL_SECONDS
		end
	end
	local before = counter.calls
	checkedClock.now += Analytics.REPORT_INTERVAL_SECONDS
	assert(checked:report("the first error", "", nil) == true, "an evicted error is new again")
	assert(counter.calls == before + 3, "and is scrubbed again, not answered from memory: " .. (counter.calls - before))
	assert(contains(checkedLines[#checkedLines], "count=1 "), "with a fresh count: " .. checkedLines[#checkedLines])

	-- A very long raw message is never kept (memory), and is still reported like any other.
	local long = string.rep("m", Analytics.MAX_RAW_BYTES + 1)
	local big, bigLines = newReporter()
	assert(big:report(long, "", nil) == true, "reported")
	big:report(long, "", nil)
	assert(big:rawSize() == 0, "but not remembered raw: " .. big:rawSize())
	assert(#bigLines == 1 and big:size() == 1, "and still one error: " .. #bigLines)
	assert(#lines > 0, "the storm above was reported")
end

function cases.without_a_roster_version_no_raw_message_is_kept()
	local scrub, counter = countingScrub()
	local reporter, lines, roster, time = newReporter({ scrub = scrub, version = false })
	roster:join(555555, "Ana", "Ana")
	for _ = 1, 10 do
		reporter:report("boom for Ana", "", nil)
	end
	assert(reporter:rawSize() == 0, "nothing raw is remembered: " .. reporter:rawSize())
	assert(#lines == 1, "one line: " .. #lines)
	assert(counter.calls == 3 + 9, "every repeat is scrubbed, as before: " .. counter.calls)
	time.now += Analytics.REPORT_INTERVAL_SECONDS
	reporter:report("boom for Ana", "", nil)
	assert(lines[2] == "[ServerError] count=10 script= message=boom for <player> trace=", "counted: " .. lines[2])

	-- A full window still costs nothing.
	for i = 1, Analytics.MAX_REPORTS_PER_WINDOW do
		reporter:report("unique failure number " .. i, "", nil)
	end
	local before = counter.calls
	for i = 1, 50 do
		reporter:report("storm " .. i, "", nil)
	end
	assert(counter.calls == before, "no scrub in a full window: " .. (counter.calls - before))

	-- A version that cannot be read: nothing is sent, as when the names cannot be read.
	local sent = 0
	local blind = Analytics.newReporter({
		clock = function()
			return 0
		end,
		sink = function()
			sent += 1
		end,
		identities = function()
			return {}
		end,
		version = function()
			error("no roster")
		end,
	} :: any)
	assert(blind:report("boom", "", nil) == false and sent == 0, "no version, no report")
end

function cases.roster_version_changes_when_the_identities_do()
	local time = { now = 0 }
	local roster = Analytics.newRoster({
		clock = function()
			return time.now
		end,
	})
	local v0 = roster:version()
	assert(roster:version() == v0, "nothing happened: the same version")
	roster:join(1, "Ana", "Anita")
	local v1 = roster:version()
	assert(v1 ~= v0, "a join changes it")
	roster:leave(1)
	local v2 = roster:version()
	time.now = Analytics.RECENT_SECONDS + 1
	local v3 = roster:version()
	assert(v3 ~= v2, "a leaver who is forgotten changes it, without anyone asking for the identities first")
	assert(#roster:identities() == 0 and roster:version() == v3, "and reading the identities then changes nothing")
end

function cases.a_step_reached_just_before_leaving_is_logged()
	-- A first catch after the last tick and before leaving.
	local funnel, engine = newFunnel()
	local profile = Profile.default()
	funnel:load("ana", profile)
	funnel:step("ana", "first_cast")
	funnel:observe("ana", profile) -- the last tick: nothing yet
	catchFish(profile)
	local logged = funnel:leave("ana", profile)
	assert(engine.namesOf("ana") == "join,first_cast,first_catch", "the catch is logged: " .. engine.namesOf("ana"))
	assert(type(logged) == "table" and table.concat(logged, ",") == "first_catch", "and leave says so")
	assert(funnel:size() == 0, "and the player is forgotten")
	funnel:leave("ana", profile)
	assert(engine.namesOf("ana") == "join,first_cast,first_catch", "leaving twice logs nothing more")

	-- A first sale in the last moment, for a player who had already caught something.
	local seller = Profile.default()
	funnel:load("ben", seller)
	catchFish(seller)
	funnel:observe("ben", seller)
	sellOne(seller)
	funnel:leave("ben", seller)
	assert(
		engine.namesOf("ben") == "join,first_cast,first_catch,first_sale",
		"the sale is logged exactly once: " .. engine.namesOf("ben")
	)

	-- Nothing new: nothing logged.
	local idle = Profile.default()
	funnel:load("cleo", idle)
	assert(#funnel:leave("cleo", idle) == 0, "a player with nothing new logs nothing")
	assert(engine.namesOf("cleo") == "join", "only the join: " .. engine.namesOf("cleo"))
	local returning = Profile.default()
	catchFish(returning)
	sellOne(returning)
	funnel:load("dario", returning)
	assert(#funnel:leave("dario", returning) == 0, "what an earlier session did is not logged again")
	assert(engine.namesOf("dario") == "second_session", "only the return: " .. engine.namesOf("dario"))

	-- A caller reported the step first (FishingService does), then the leave sees it in the profile: once.
	local direct = Profile.default()
	funnel:load("eve", direct)
	funnel:step("eve", "first_cast")
	catchFish(direct)
	assert(funnel:step("eve", "first_catch") == true, "the direct call logs it")
	assert(#funnel:leave("eve", direct) == 0, "the leave does not log it again")
	assert(engine.namesOf("eve") == "join,first_cast,first_catch", "once: " .. engine.namesOf("eve"))
	-- The other order: the leave saw it, a late direct call finds the player gone.
	local late = Profile.default()
	funnel:load("finn", late)
	catchFish(late)
	funnel:leave("finn", late)
	assert(funnel:step("finn", "first_catch") == false, "a call after the leave logs nothing")
	assert(engine.namesOf("finn") == "join,first_cast,first_catch", "once: " .. engine.namesOf("finn"))

	-- A player whose profile never loaded, a leave with no profile, and a profile that is junk.
	assert(#funnel:leave("ghost", Profile.default()) == 0, "never loaded: nothing")
	local full = Profile.default()
	catchFish(full)
	assert(#funnel:leave("ghost", full) == 0 and engine.namesOf("ghost") == "", "even with a catch in the profile")
	funnel:load("hana", Profile.default())
	assert(#funnel:leave("hana") == 0 and funnel:size() == 0, "no profile given: only forgotten")
	funnel:load("ivo", Profile.default())
	assert(#funnel:leave("ivo", 5 :: any) == 0 and funnel:size() == 0, "junk for a profile: only forgotten")

	-- An engine that fails during the last look cannot stop the leave.
	local broken, brokenEngine = newFunnel()
	local last = Profile.default()
	broken:load("jo", last)
	catchFish(last)
	brokenEngine.failing = true
	assert(
		pcall(function()
			broken:leave("jo", last)
		end),
		"a failing engine is swallowed"
	)
	assert(broken:size() == 0, "and the player is still forgotten")
end

function cases.a_nan_clock_cannot_grow_the_keys()
	local nan = 0 / 0
	local time = { now = nan }
	local lines: { string } = {}
	local reporter = Analytics.newReporter({
		clock = function()
			return time.now
		end,
		sink = function(line: string)
			table.insert(lines, line)
		end,
		identities = function()
			return {}
		end,
	})
	assert(
		pcall(function()
			for i = 1, Analytics.MAX_KEYS * 10 do
				reporter:report("unique failure number " .. i, "", nil)
			end
		end),
		"nothing throws"
	)
	assert(reporter:size() <= Analytics.MAX_KEYS, "the keys stay under their cap: " .. reporter:size())
	assert(#lines >= 1, "it still reports")
	assert(#lines <= Analytics.MAX_REPORTS_PER_WINDOW, "and not without limit: " .. #lines)

	-- The same error in a loop, with a broken clock from the start: one line, not one per error.
	local loopLines: { string } = {}
	local loop = Analytics.newReporter({
		clock = function()
			return nan
		end,
		sink = function(line: string)
			table.insert(loopLines, line)
		end,
		identities = function()
			return {}
		end,
	})
	for _ = 1, 100 do
		loop:report("boom", "", nil)
	end
	assert(#loopLines == 1, "an identical error is still reported once: " .. #loopLines)

	-- When the clock works again, so does the reporter: it does not stay silent for ever.
	time.now = 5000
	assert(reporter:report("after the clock came back", "", nil) == true, "reporting goes on")
	local dropped = Analytics.MAX_KEYS * 10 - Analytics.MAX_REPORTS_PER_WINDOW
	assert(
		lines[#lines - 1] == Analytics.REPORT_PREFIX .. " suppressed=" .. dropped,
		"with what was dropped meanwhile: " .. lines[#lines - 1]
	)
	assert(contains(lines[#lines], "after the clock came back"), "and the new error: " .. lines[#lines])

	-- A clock that breaks in the middle: time stands still at the last good reading, then goes on.
	local good, goodLines, _, goodTime = newReporter()
	good:report("boom", "", nil)
	goodTime.now = nan
	for _ = 1, 10 do
		good:report("boom", "", nil)
	end
	assert(#goodLines == 1, "no time passed as far as it can tell: " .. #goodLines)
	goodTime.now = 1000 + Analytics.REPORT_INTERVAL_SECONDS
	good:report("boom", "", nil)
	assert(contains(goodLines[2], "count=11 "), "nothing was lost while the clock was broken: " .. goodLines[2])

	-- The roster with the same broken clock stays bounded too.
	local roster = Analytics.newRoster({
		clock = function()
			return nan
		end,
	})
	for i = 1, Analytics.MAX_RECENT * 3 do
		roster:join(i, "guest" .. i, "Guest")
		roster:leave(i)
	end
	assert(#roster:identities() <= Analytics.MAX_RECENT, "bounded: " .. #roster:identities())
end

-- ---------------------------------------------------------------- AS-043: a clock that cannot be trusted

-- A reporter on a clock the test scripts reading by reading (the reporter reads it exactly once per report: no
-- roster here, which would read it too). `readings` counts them.
local function scriptedReporter(read: (index: number) -> number): (any, { string }, { readings: number })
	local state = { readings = 0 }
	local lines: { string } = {}
	local reporter = Analytics.newReporter({
		clock = function()
			state.readings += 1
			return read(state.readings)
		end,
		sink = function(line: string)
			table.insert(lines, line)
		end,
		identities = function()
			return {}
		end,
	})
	return reporter, lines, state
end

local function reportUnique(reporter: any, howMany: number, tag: string): number
	local sent = 0
	for i = 1, howMany do
		if reporter:report(tag .. " failure number " .. i, "", nil) then
			sent += 1
		end
	end
	return sent
end

function cases.a_backwards_clock_keeps_the_limit()
	-- The reviewer's case: every reading is a little earlier than the one before.
	local forwardFrom: number? = nil
	local last = 0
	local reporter, lines, state = scriptedReporter(function(index: number): number
		if forwardFrom == nil then
			last = 1e6 - index * 0.016
		else
			last += 1
		end
		return last
	end)
	reportUnique(reporter, 6000, "backwards")
	assert(
		#lines == Analytics.MAX_REPORTS_PER_WINDOW,
		"a clock running backwards gets one window's lines, not one per error: " .. #lines
	)
	assert(reporter:size() <= Analytics.MAX_KEYS, "keys stay bounded: " .. reporter:size())

	-- Once it runs forward again, reporting resumes by itself: after a full interval of steady readings.
	forwardFrom = state.readings
	local resumedAfter: number? = nil
	for i = 1, 200 do
		if reporter:report("forward failure number " .. i, "", nil) then
			resumedAfter = i
			break
		end
	end
	assert(
		resumedAfter == Analytics.REPORT_INTERVAL_SECONDS,
		"it resumes after one interval: " .. tostring(resumedAfter)
	)
	local dropped = 6000 - Analytics.MAX_REPORTS_PER_WINDOW + Analytics.REPORT_INTERVAL_SECONDS - 1
	assert(
		lines[#lines - 1] == Analytics.REPORT_PREFIX .. " suppressed=" .. dropped,
		"and says what was dropped meanwhile: " .. lines[#lines - 1]
	)
	assert(contains(lines[#lines], "forward failure number 60"), "then the error: " .. lines[#lines])
	-- And then it is an ordinary reporter: one window's lines per interval.
	local before = #lines
	reportUnique(reporter, 59, "same window") -- 59 more seconds: still the window that just opened
	assert(
		#lines == before + Analytics.MAX_REPORTS_PER_WINDOW - 2,
		"the rest of that window's budget: " .. #lines - before
	)

	-- One error in a loop on the same clock: reported once, not every time the clock is behind its last report.
	local loop, loopLines = scriptedReporter(function(index: number): number
		return 1e6 - index * 0.016
	end)
	for _ = 1, 6000 do
		loop:report("boom", "", nil)
	end
	assert(#loopLines == 1, "the same error is still one report: " .. #loopLines)
end

function cases.an_alternating_clock_keeps_the_limit()
	-- Far forward, far back, for ever: the forward swing lands on time a window already used.
	local reporter, lines = scriptedReporter(function(index: number): number
		return if index % 2 == 1 then 1e9 else -1e9
	end)
	reportUnique(reporter, 6000, "alternating")
	assert(#lines == Analytics.MAX_REPORTS_PER_WINDOW, "one window's lines: " .. #lines)
	assert(reporter:size() <= Analytics.MAX_KEYS, "keys stay bounded: " .. reporter:size())

	-- Starting on the low side: the first swing forward is a jump like any other (one more window), the rest are not.
	local low, lowLines = scriptedReporter(function(index: number): number
		return if index % 2 == 1 then -1e9 else 1e9
	end)
	reportUnique(low, 6000, "alternating")
	assert(#lowLines <= Analytics.MAX_REPORTS_PER_WINDOW + 1, "the first reading, then one window: " .. #lowLines)

	-- The forward swing lands a little lower every time: time no window used, but the clock just went backwards.
	local drifting, driftingLines = scriptedReporter(function(index: number): number
		return if index % 2 == 1 then 1e9 - index * 100 else -1e9
	end)
	reportUnique(drifting, 6000, "drifting")
	assert(#driftingLines == Analytics.MAX_REPORTS_PER_WINDOW, "still one window's lines: " .. #driftingLines)

	-- A cycle of three readings far apart: each is new once.
	local cycle, cycleLines = scriptedReporter(function(index: number): number
		return ({ 0, 1e6, 1e9 })[index % 3 + 1]
	end)
	reportUnique(cycle, 6000, "cycle")
	assert(
		#cycleLines <= 3 * Analytics.MAX_REPORTS_PER_WINDOW,
		"at most a window per reading never seen: " .. #cycleLines
	)

	-- One error in a loop: the per-error interval cannot be used to get around the window either.
	local loop, loopLines = scriptedReporter(function(index: number): number
		return if index % 2 == 1 then 1e9 else -1e9
	end)
	for _ = 1, 6000 do
		loop:report("boom", "", nil)
	end
	assert(#loopLines <= Analytics.MAX_REPORTS_PER_WINDOW, "bounded by the window: " .. #loopLines)

	-- A clock that returns garbage: a window opens only on a reading later than every one before it, so the lines
	-- are bounded by how many such readings there were (counted here, independently).
	local seed = 12345
	local highest = -math.huge
	local records = 0
	local garbage, garbageLines = scriptedReporter(function(): number
		seed = (seed * 1103515245 + 12345) % 2147483648
		local reading = seed / 2147483648 * 2e9 - 1e9
		if reading > highest then
			highest = reading
			records += 1
		end
		return reading
	end)
	reportUnique(garbage, 6000, "garbage")
	assert(records < 60, "the test clock is garbage, not a clock: " .. records)
	assert(
		#garbageLines <= records * Analytics.MAX_REPORTS_PER_WINDOW,
		"a window needs a reading later than all before: " .. #garbageLines .. " lines, " .. records .. " such readings"
	)
	assert(garbage:size() <= Analytics.MAX_KEYS, "keys stay bounded: " .. garbage:size())
end

function cases.a_single_clock_jump_recovers_by_itself()
	-- One jump back: no new budget for it, and after an interval of steady readings everything is as before.
	local now = 1000
	local back, backLines = scriptedReporter(function(): number
		return now
	end)
	reportUnique(back, 30, "before")
	assert(#backLines == Analytics.MAX_REPORTS_PER_WINDOW, "a full window: " .. #backLines)
	now = 10
	reportUnique(back, 30, "after the jump back")
	assert(#backLines == Analytics.MAX_REPORTS_PER_WINDOW, "the jump back is not a new window: " .. #backLines)
	local resumedAfter: number? = nil
	for i = 1, 200 do
		now += 1
		if back:report("steady failure number " .. i, "", nil) then
			resumedAfter = i
			break
		end
	end
	assert(
		resumedAfter == Analytics.REPORT_INTERVAL_SECONDS,
		"one interval later it reports: " .. tostring(resumedAfter)
	)
	assert(
		backLines[#backLines - 1] == Analytics.REPORT_PREFIX .. " suppressed=" .. (10 + 30 + 59),
		"nothing was lost from the count: " .. backLines[#backLines - 1]
	)

	-- One jump forward is time passing, as it always was: a new window.
	now = 1000
	local forward, forwardLines = scriptedReporter(function(): number
		return now
	end)
	reportUnique(forward, 30, "before")
	now = 1e9
	reportUnique(forward, 30, "after the jump forward")
	assert(
		forwardLines[Analytics.MAX_REPORTS_PER_WINDOW + 1] == Analytics.REPORT_PREFIX .. " suppressed=10",
		"the new window starts with the count: " .. forwardLines[Analytics.MAX_REPORTS_PER_WINDOW + 1]
	)
	assert(#forwardLines == 2 * Analytics.MAX_REPORTS_PER_WINDOW, "one more window: " .. #forwardLines)
	-- The spike ends and the clock is back where it was: no new window for coming back, and it does not stay
	-- silent until the clock reaches the spike again.
	now = 1001
	reportUnique(forward, 30, "after the spike")
	assert(#forwardLines == 2 * Analytics.MAX_REPORTS_PER_WINDOW, "coming back is not a new window: " .. #forwardLines)
	resumedAfter = nil
	for i = 1, 200 do
		now += 1
		if forward:report("steady failure number " .. i, "", nil) then
			resumedAfter = i
			break
		end
	end
	assert(
		resumedAfter == Analytics.REPORT_INTERVAL_SECONDS,
		"one interval later it reports: " .. tostring(resumedAfter)
	)

	-- An error last reported "in the future" (during the spike) is neither silenced for ever nor reported every
	-- time: its interval starts again from the first reading after the clock came back.
	now = 1000
	local keyed, keyedLines = scriptedReporter(function(): number
		return now
	end)
	keyed:report("boom", "", nil)
	now = 1e9
	keyed:report("boom", "", nil)
	assert(#keyedLines == 2, "reported before and during the spike: " .. #keyedLines)
	now = 1001
	for _ = 1, 10 do
		keyed:report("boom", "", nil)
	end
	assert(#keyedLines == 2, "not every time the clock is behind the last report: " .. #keyedLines)
	now = 1001 + Analytics.REPORT_INTERVAL_SECONDS - 1
	keyed:report("boom", "", nil)
	assert(#keyedLines == 2, "nor before its interval: " .. #keyedLines)
	now = 1001 + Analytics.REPORT_INTERVAL_SECONDS
	assert(keyed:report("boom", "", nil) == true, "and not silenced: it is reported an interval later")
	assert(contains(keyedLines[3], "count=12 "), "with everything counted: " .. keyedLines[3])
end

function cases.an_infinite_clock_reading_is_a_broken_clock()
	for _, broken in { math.huge, -math.huge } do
		local now = broken
		local reporter, lines = scriptedReporter(function(): number
			return now
		end)
		reportUnique(reporter, 6000, "infinite")
		assert(#lines == Analytics.MAX_REPORTS_PER_WINDOW, "one window's lines: " .. #lines)
		assert(reporter:size() <= Analytics.MAX_KEYS, "keys stay bounded: " .. reporter:size())
		now = 5000
		assert(reporter:report("after the clock came back", "", nil) == true, "reporting goes on")
		assert(
			lines[#lines - 1] == Analytics.REPORT_PREFIX .. " suppressed=" .. (6000 - Analytics.MAX_REPORTS_PER_WINDOW),
			"with what was dropped: " .. lines[#lines - 1]
		)
	end

	-- Good readings with broken ones in between: the broken ones are no time at all.
	local index = 0
	local mixed, mixedLines = scriptedReporter(function(): number
		index += 1
		return if index % 2 == 0 then 0 / 0 else 1000 + index * 0.016
	end)
	reportUnique(mixed, 3000, "mixed") -- 48 seconds of clock time
	assert(#mixedLines == Analytics.MAX_REPORTS_PER_WINDOW, "one window: " .. #mixedLines)
	reportUnique(mixed, 3000, "mixed again") -- 96 seconds in all: a second window, as on a good clock
	assert(#mixedLines == 2 * Analytics.MAX_REPORTS_PER_WINDOW, "and the next when its time comes: " .. #mixedLines)
end

return cases
