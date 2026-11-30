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

return cases
