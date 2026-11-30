--!strict
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local Fishing = require("../src/shared/Fishing")
local CreaturesConfig = require("../src/shared/Config/CreaturesConfig")
local Remotes = require("../src/shared/Remotes")

local ORIGIN = { X = 0, Y = 10, Z = 0 }

local function point(distance: number): any
	return { X = distance, Y = 10, Z = 0 }
end

-- A machine with a fake clock, a fixed roll and a fixed random (0.5 = the middle of the bite delay).
local function setup(roll: any?)
	local t = 0
	local rolled: { any } = {}
	local fixed = roll or { speciesId = "LanternFish", kg = 10.25, mutationId = "Normal" }
	local counter = 0
	local fishing = Fishing.new({
		clock = function(): number
			return t
		end,
		timestamp = function(): number
			return 1700000000
		end,
		random = {
			NextNumber = function(_self: any): number
				return 0.5
			end,
		},
		roll = function(zone: number, context: any): any
			table.insert(rolled, { zone = zone, context = context })
			return fixed
		end,
		newFishId = function(): string
			counter += 1
			return "fish-" .. counter
		end,
	})
	local world = {
		fishing = fishing,
		rolled = rolled,
		advance = function(dt: number)
			t += dt
		end,
		setRoll = function(newRoll: any)
			fixed = newRoll
		end,
	}
	return world
end

-- Pass NONE to remove a field (a nil value cannot travel inside the overrides table).
local NONE = {}

local function request(overrides: any?): any
	local base = { origin = ORIGIN, point = point(30), zoneTier = 1, harpoonLevel = 1 }
	for k, v in overrides or {} do
		base[k] = if v == NONE then nil else v
	end
	return base
end

-- Casts and lets the bite delay pass, returning the bite result.
local function toBite(w: any, key: number, overrides: any?): any
	local cast = w.fishing:cast(key, request(overrides))
	assert(cast.ok, "setup cast must succeed: " .. tostring(cast.reason))
	w.advance(20)
	local bite = w.fishing:bite(key, cast.sessionId)
	assert(bite.ok, "setup bite must succeed: " .. tostring(bite.reason))
	return bite
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

-- AS-035: one way to make the machine return each refusal `Fishing.cast` has. A reason found in the source of
-- `Fishing.cast` without a scenario here fails the_set_of_cast_refusal_reasons_is_closed.
local CAST_REFUSAL_SCENARIOS: { [string]: () -> any } = {
	busy = function(): any
		local w = setup()
		assert(w.fishing:cast(1, request()).ok, "setup cast")
		return w.fishing:cast(1, request())
	end,
	cooldown = function(): any
		local w = setup()
		toBite(w, 1)
		w.fishing:cancel(1)
		return w.fishing:cast(1, request())
	end,
	invalid_point = function(): any
		return setup().fishing:cast(1, request({ point = "far" }))
	end,
	too_far = function(): any
		return setup().fishing:cast(1, request({ point = point(Fishing.MAX_CAST_DISTANCE + 1) }))
	end,
	no_zone = function(): any
		return setup().fishing:cast(1, request({ zoneTier = NONE }))
	end,
	zone_locked = function(): any
		return setup().fishing:cast(1, request({ zoneTier = 2, harpoonLevel = 1 }))
	end,
	inventory_full = function(): any
		return setup().fishing:cast(1, request({ inventoryFull = true }))
	end,
}

-- Reasons the service flags itself through `Fishing.flag` before the machine sees the cast.
local SERVICE_CAST_FLAGS = { "not_a_vector3" }

-- Every refusal reason written in the body of `Fishing.cast`, read from the source: a reason added there later
-- shows up here without anybody remembering to list it.
local function castReasonsInSource(): { [string]: boolean }
	local source = fs.readFile("src/shared/Fishing/init.luau")
	local from = string.find(source, "function Fishing.cast(", 1, true)
	assert(from ~= nil, "Fishing.cast not found in the source")
	local to = string.find(source, "\nend", from, true)
	assert(to ~= nil, "the end of Fishing.cast not found in the source")
	local body = string.sub(source, from :: number, to :: number)
	local reasons: { [string]: boolean } = {}
	for reason in string.gmatch(body, 'refuse%(self, key, "([%w_]+)"') do
		reasons[reason] = true
	end
	for reason in string.gmatch(body, 'reason = "([%w_]+)"') do
		reasons[reason] = true
	end
	return reasons
end

-- AS-041. Fakes of the three services the fishing flow tells about a cast and a catch. They keep state the way the
-- real ones do (a funnel that logs a step once, a board with the best fish, a trophy), so a test asserts what each
-- of them ended up knowing, not only that it was called. `log` is every call in the order it arrived, with the
-- number of arguments it got.
local ANA = { Name = "AnaTheDiver", UserId = 7 }

local function listeners(): any
	local w: any = { log = {}, steps = {}, best = {}, refreshes = {}, warnings = {} }
	local function record(what: string, ...: any)
		table.insert(w.log, what .. "/" .. select("#", ...))
	end
	w.deps = {
		AnalyticsService = {
			step = function(player: any, stepName: any, ...: any): boolean
				record("AnalyticsService.step", player, stepName, ...)
				local done = w.steps[player] or {}
				w.steps[player] = done
				if table.find(done, stepName) then
					return false
				end
				table.insert(done, stepName)
				return true
			end,
		},
		LeaderboardService = {
			report = function(player: any, fish: any, ...: any): boolean
				record("LeaderboardService.report", player, fish, ...)
				w.best[player] = fish
				return true
			end,
		},
		PedestalService = {
			refresh = function(player: any, ...: any)
				record("PedestalService.refresh", player, ...)
				w.refreshes[player] = (w.refreshes[player] or 0) + 1
			end,
		},
	}
	w.notifier = Fishing.newNotifier({
		warn = function(message: string)
			table.insert(w.warnings, message)
		end,
	})
	return w
end

local function sameList(got: any, want: { string }, what: string)
	assert(type(got) == "table", what .. ": expected a list, got " .. type(got))
	local a, b = table.concat(got, ", "), table.concat(want, ", ")
	assert(a == b, string.format("%s: expected [%s], got [%s]", what, b, a))
end

local CATCH_ORDER = { "AnalyticsService.step", "LeaderboardService.report", "PedestalService.refresh" }

return {
	accepts_a_cast_in_range_in_an_unlocked_zone = function()
		local w = setup()
		local res = w.fishing:cast(1, request())
		assert(res.ok, "a cast 30 studs away in zone 1 with the rusty harpoon is fine: " .. tostring(res.reason))
		assert(w.fishing:state(1) == "waiting", "the session is waiting for a bite")
		assert(
			res.biteAfter >= 3 and res.biteAfter <= 9,
			"the bite delay is random inside its range: " .. tostring(res.biteAfter)
		)
		assert(type(res.sessionId) == "string", "the session has an id for its timer")
		assert(w.fishing:cast(2, request({ zoneTier = 2, harpoonLevel = 2 })).ok, "zone 2 with the titanium harpoon")
		assert(w.fishing:cast(3, request({ zoneTier = 3, harpoonLevel = 4 })).ok, "zone 3 with the quantum harpoon")
		assert(
			w.fishing:cast(4, request({ zoneTier = 1, harpoonLevel = 5 })).ok,
			"a better harpoon still fishes shallow zones"
		)
		local fast = w.fishing:cast(5, request({ biteSpeedBonus = 0.5 }))
		assert(
			fast.ok and math.abs(fast.biteAfter - 6 / 1.5) < 1e-9,
			"bite speed shortens the delay: " .. tostring(fast.biteAfter)
		)
	end,

	rejects_a_cast_beyond_65_studs = function()
		local w = setup()
		assert(w.fishing:cast(1, request({ point = point(65) })).ok, "exactly 65 studs is allowed")
		w.fishing:leave(1)
		local far = w.fishing:cast(1, request({ point = point(65.01) }))
		assert(not far.ok and far.reason == "too_far" and far.suspicious == true, "65.01 studs is refused and flagged")
		assert(w.fishing:state(1) == "idle", "a refused cast changes nothing")
		local diagonal = w.fishing:cast(2, request({ point = { X = 50, Y = 10, Z = 50 } }))
		assert(not diagonal.ok and diagonal.reason == "too_far", "the distance counts every axis (70.7 studs)")
		local high = w.fishing:cast(3, request({ point = { X = 0, Y = 200, Z = 0 } }))
		assert(not high.ok and high.reason == "too_far", "and so does height")
		assert(w.fishing:strikes(1) == 1 and w.fishing:strikes(2) == 1, "each flagged attempt is counted")
	end,

	rejects_a_cast_in_a_locked_zone = function()
		local w = setup()
		local two = w.fishing:cast(1, request({ zoneTier = 2, harpoonLevel = 1 }))
		assert(not two.ok and two.reason == "zone_locked", "zone 2 needs the titanium harpoon")
		local three = w.fishing:cast(1, request({ zoneTier = 3, harpoonLevel = 3 }))
		assert(not three.ok and three.reason == "zone_locked", "the bioluminescent harpoon opens no new zone")
		local ok = w.fishing:cast(1, request({ zoneTier = 3, harpoonLevel = 4 }))
		assert(ok.ok, "the quantum harpoon opens the Abyss")
		w.fishing:leave(1)
		assert(not w.fishing:cast(1, request({ zoneTier = 3, harpoonLevel = 0 })).ok, "level 0 opens nothing")
		assert(not w.fishing:cast(1, request({ zoneTier = 1, harpoonLevel = 0 / 0 })).ok, "NaN level opens nothing")
		assert(w.fishing:strikes(1) == 0, "trying a zone you have not unlocked is not cheating, only refused")
		assert(w.fishing:state(1) == "idle", "a refused cast changes nothing")
		local land = w.fishing:cast(2, request({ zoneTier = NONE }))
		assert(not land.ok and land.reason == "no_zone", "a point that is in no fishing zone is refused")
	end,

	rejects_extraction_before_2_seconds = function()
		local w = setup()
		toBite(w, 1)
		local early = w.fishing:extract(1)
		assert(
			not early.ok and early.reason == "too_fast" and early.suspicious == true,
			"no time has passed: refused and flagged"
		)
		assert(w.fishing:state(1) == "bite", "the bite is still there for an honest retry")
		w.advance(1.99)
		assert(not w.fishing:extract(1).ok, "1.99 s is still too fast")
		w.advance(0.02)
		local late = w.fishing:extract(1)
		assert(late.ok and late.fish ~= nil, "2.01 s after the bite is accepted")
		local w2 = setup()
		toBite(w2, 1)
		w2.advance(2)
		assert(w2.fishing:extract(1).ok, "exactly 2.0 s is accepted")
	end,

	rejects_extraction_without_a_bite = function()
		local w = setup()
		local idle = w.fishing:extract(1)
		assert(not idle.ok and idle.reason == "no_bite" and idle.suspicious == true, "no session at all")
		assert(w.fishing:cast(1, request()).ok)
		local waiting = w.fishing:extract(1)
		assert(not waiting.ok and waiting.reason == "no_bite", "still waiting for the bite")
		assert(w.fishing:state(1) == "waiting", "and the wait goes on")
		local w2 = setup()
		toBite(w2, 1)
		w2.advance(5)
		assert(w2.fishing:extract(1).ok, "the first extraction of a bite works")
		local twice = w2.fishing:extract(1)
		assert(
			not twice.ok and twice.reason == "no_bite" and twice.suspicious == true,
			"a second extraction for the same bite is refused"
		)
		assert(w2.fishing:state(1) == "idle", "and the session is over")
		assert(w2.fishing:strikes(1) == 1, "flagged once")
	end,

	bite_sends_only_difficulty = function()
		local w = setup({ speciesId = "SunkenRelic", kg = 100, mutationId = "Corrupt" })
		local bite = toBite(w, 1)
		assert(bite.difficulty == CreaturesConfig.byId.SunkenRelic.difficulty, "it carries the species difficulty")
		local allowed = { ok = true, difficulty = true, speciesId = true }
		for key in bite do
			assert(allowed[key], "the bite result leaks '" .. tostring(key) .. "' to the client")
		end
		assert(bite.speciesId == nil, "without the Anomaly Radar the species stays secret")
		assert(
			bite.kg == nil and bite.mutationId == nil and bite.fish == nil and bite.value == nil,
			"no weight, mutation or fish"
		)
		local radar =
			toBite(setup({ speciesId = "SunkenRelic", kg = 100, mutationId = "Corrupt" }), 1, { radar = true })
		assert(radar.speciesId == "SunkenRelic", "with the Anomaly Radar the species ID is sent")
		assert(radar.kg == nil and radar.mutationId == nil, "but still no weight or mutation")
		w.advance(5)
		local fish = w.fishing:extract(1).fish
		assert(
			fish.speciesId == "SunkenRelic" and fish.kg == 100 and fish.mutationId == "Corrupt",
			"the catch was kept on the server"
		)
		assert(w.rolled[1].zone == 1, "the catch is rolled for the zone that was cast into")
	end,

	a_second_cast_while_a_session_is_active_changes_nothing = function()
		local w = setup()
		local first = w.fishing:cast(1, request())
		assert(first.ok)
		local second = w.fishing:cast(1, request({ point = point(10) }))
		assert(not second.ok and second.reason == "busy" and not second.suspicious, "one session per player")
		w.advance(20)
		assert(w.fishing:bite(1, first.sessionId).ok, "the first session is untouched")
		assert(w.fishing:cast(2, request()).ok, "another player has their own session")
	end,

	bad_cast_payloads_are_flagged_and_change_nothing = function()
		local w = setup()
		for _, bad in
			{
				{ point = "far" },
				{ point = { X = 0 / 0, Y = 10, Z = 0 } },
				{ point = { X = math.huge, Y = 10, Z = 0 } },
				{ point = { X = "1", Y = 10, Z = 0 } },
				{ origin = { X = 0 / 0, Y = 0, Z = 0 } },
			}
		do
			local res = w.fishing:cast(1, request(bad))
			assert(
				not res.ok and res.reason == "invalid_point" and res.suspicious == true,
				"bad payload " .. tostring(bad.point)
			)
		end
		assert(w.fishing:state(1) == "idle", "nothing was started")
		assert(w.fishing:strikes(1) == 5, "each one was counted")
	end,

	a_full_inventory_refuses_the_cast_instead_of_losing_the_catch = function()
		local w = setup()
		local res = w.fishing:cast(1, request({ inventoryFull = true }))
		assert(not res.ok and res.reason == "inventory_full" and not res.suspicious, "sell something first")
		assert(w.fishing:state(1) == "idle", "no session was started")
	end,

	the_bite_cannot_come_early_and_a_stale_timer_cannot_hit_a_newer_session = function()
		local w = setup()
		local first = w.fishing:cast(1, request())
		assert(first.ok)
		w.advance(1)
		local early = w.fishing:bite(1, first.sessionId)
		assert(not early.ok and early.reason == "not_yet", "the delay has not ended")
		assert(w.fishing:cancel(1), "cancel an active session")
		assert(w.fishing:state(1) == "idle", "cancel ends it")
		local second = w.fishing:cast(1, request())
		assert(second.ok and second.sessionId ~= first.sessionId, "a new session has a new id")
		w.advance(20)
		local stale = w.fishing:bite(1, first.sessionId)
		assert(not stale.ok and stale.reason == "stale_session", "the first timer must not bite the second session")
		assert(w.fishing:bite(1, second.sessionId).ok, "its own timer does")
		assert(not w.fishing:cancel(2), "cancel with no session is a no-op")
	end,

	big_catches_are_announced_to_everyone = function()
		local cases = {
			{ roll = { speciesId = "ReactorCore", kg = 300, mutationId = "Normal" }, announce = true, why = "Epic" },
			{
				roll = { speciesId = "CrystalLeviathan", kg = 900, mutationId = "Normal" },
				announce = true,
				why = "Epic",
			},
			{
				roll = { speciesId = "ChronosAnomaly", kg = 1500, mutationId = "Normal" },
				announce = true,
				why = "Mythic",
			},
			{
				roll = { speciesId = "VoidDragon", kg = 3000, mutationId = "Normal" },
				announce = true,
				why = "Singularity",
			},
			{
				roll = { speciesId = "LanternFish", kg = 5, mutationId = "Colossal" },
				announce = true,
				why = "Colossal",
			},
			{
				roll = { speciesId = "SunkenRelic", kg = 100, mutationId = "Corrupt" },
				announce = false,
				why = "Rare Corrupt",
			},
			{
				roll = { speciesId = "LanternFish", kg = 5, mutationId = "Normal" },
				announce = false,
				why = "Common Normal",
			},
			{
				roll = { speciesId = "NeonRay", kg = 30, mutationId = "Bioluminescent" },
				announce = false,
				why = "Uncommon",
			},
		}
		for _, case in cases do
			local w = setup(case.roll)
			toBite(w, 1)
			w.advance(3)
			local res = w.fishing:extract(1)
			assert(
				res.ok and res.announce == case.announce,
				case.why .. " announce should be " .. tostring(case.announce)
			)
		end
	end,

	the_value_follows_base_price_mutation_and_weight = function()
		local function valueOf(roll: any): number
			local w = setup(roll)
			toBite(w, 1)
			w.advance(3)
			return w.fishing:extract(1).fish.value
		end
		assert(
			valueOf({ speciesId = "LanternFish", kg = 10.25, mutationId = "Normal" }) == 22,
			"average weight pays the base value"
		)
		assert(valueOf({ speciesId = "LanternFish", kg = 10.25, mutationId = "Colossal" }) == 110, "Colossal pays x5")
		assert(
			valueOf({ speciesId = "LanternFish", kg = 18, mutationId = "Normal" }) == 39,
			"a heavier fish pays more: 22 * 18 / 10.25"
		)
		assert(valueOf({ speciesId = "LanternFish", kg = 2.5, mutationId = "Normal" }) == 5, "and a lighter one less")
		local w = setup()
		toBite(w, 1)
		w.advance(3)
		local fish = w.fishing:extract(1).fish
		assert(fish.id == "fish-1" and fish.caughtAt == 1700000000, "id and timestamp are set on the server")
	end,

	leaving_clears_the_session_and_the_strikes = function()
		local w = setup()
		toBite(w, 1)
		w.fishing:extract(1) -- too fast: a strike
		assert(w.fishing:strikes(1) == 1)
		w.fishing:leave(1)
		assert(w.fishing:state(1) == "idle" and w.fishing:strikes(1) == 0, "a player who left leaves nothing behind")
		local bad
		for _ = 1, Fishing.STRIKE_LIMIT do
			bad = w.fishing:extract(2)
		end
		assert(bad.kick == true, "enough flagged attempts ask for a kick")
		assert(w.fishing:extract(3).kick ~= true, "one does not")
	end,

	every_fishing_remote_has_a_rate_limit = function()
		for _, name in { "RequestCast", "SubmitExtraction", "CancelFishing" } do
			local budget = Fishing.RATE_LIMITS[name]
			assert(budget ~= nil and budget.calls > 0 and budget.window > 0, name .. " needs a budget")
			assert(
				Remotes.events[name] == name and Remotes.direction[name] == "C2S",
				name .. " is a declared client-to-server remote"
			)
		end
		assert(count(Fishing.RATE_LIMITS) == 3, "only the three client remotes of fishing")
	end,

	real_vector3_values_are_accepted_for_origin_and_point = function()
		-- The server passes HumanoidRootPart.Position and the remote's point: real Vector3 values, not tables.
		local w = setup()
		local res = w.fishing:cast(1, {
			origin = roblox.Vector3.new(0, 10, 0),
			point = roblox.Vector3.new(30, 10, 0),
			zoneTier = 1,
			harpoonLevel = 1,
		})
		assert(res.ok, "an honest cast with real Vector3 values must work: " .. tostring(res.reason))
		assert(w.fishing:strikes(1) == 0, "and must not count as a strike")
		local far = w.fishing:cast(2, {
			origin = roblox.Vector3.new(0, 10, 0),
			point = roblox.Vector3.new(66, 10, 0),
			zoneTier = 1,
			harpoonLevel = 1,
		})
		assert(not far.ok and far.reason == "too_far", "the distance is still measured with real vectors")
		local nan = w.fishing:cast(3, {
			origin = roblox.Vector3.new(0, 10, 0),
			point = roblox.Vector3.new(0 / 0, 10, 0),
			zoneTier = 1,
			harpoonLevel = 1,
		})
		assert(not nan.ok and nan.reason == "invalid_point", "NaN inside a real vector is still refused")
		for _, junk in { 5, true, print, "x" } do
			local res2 = w.fishing:cast(
				4,
				{ origin = junk, point = roblox.Vector3.new(1, 1, 1), zoneTier = 1, harpoonLevel = 1 }
			)
			assert(not res2.ok and res2.reason == "invalid_point", "a " .. type(junk) .. " is not a point")
		end
	end,

	a_request_flagged_outside_the_machine_still_counts_as_a_strike = function()
		local w = setup()
		local res = w.fishing:flag(1, "not_a_vector3")
		assert(
			not res.ok and res.suspicious == true and res.strikes == 1 and res.reason == "not_a_vector3",
			"flag counts a strike"
		)
		for _ = 1, Fishing.STRIKE_LIMIT - 1 do
			res = w.fishing:flag(1, "not_a_vector3")
		end
		assert(res.kick == true, "repeating it eventually asks for a kick")
	end,

	strikes_fade_with_time_so_honest_races_do_not_add_up = function()
		local w = setup()
		for _ = 1, Fishing.STRIKE_LIMIT - 1 do
			w.fishing:flag(1, "race")
		end
		assert(w.fishing:strikes(1) == Fishing.STRIKE_LIMIT - 1, "just under the limit")
		w.advance(Fishing.STRIKE_WINDOW_SECONDS + 1)
		assert(w.fishing:strikes(1) == 0, "old strikes no longer count")
		local res = w.fishing:flag(1, "race")
		assert(res.strikes == 1 and res.kick ~= true, "a long session of rare honest races is never kicked")
		for _ = 1, Fishing.STRIKE_LIMIT do
			res = w.fishing:flag(2, "burst")
		end
		assert(res.kick == true, "but a burst inside the window still is")
	end,

	cancel_from_a_bite_starts_a_cooldown = function()
		assert(Fishing.CANCEL_COOLDOWN_SECONDS == 5, "5 s by default (to validate)")
		local w = setup()
		assert(w.fishing:cooldown(1) == 0, "a player who has not cancelled anything has no cooldown")
		toBite(w, 1)
		assert(w.fishing:cooldown(1) == 0, "a bite alone starts no cooldown")
		assert(w.fishing:cancel(1), "cancelling a bite still ends the session")
		assert(w.fishing:state(1) == "idle", "the session is over")
		assert(
			w.fishing:cooldown(1) == Fishing.CANCEL_COOLDOWN_SECONDS,
			"throwing a bite away starts the full recast cooldown: " .. tostring(w.fishing:cooldown(1))
		)
		w.advance(2)
		assert(w.fishing:cooldown(1) == Fishing.CANCEL_COOLDOWN_SECONDS - 2, "and it counts down with the clock")
		assert(w.fishing:cooldown(2) == 0, "the cooldown belongs to the player who cancelled, nobody else")
	end,

	cancel_while_waiting_has_no_cooldown = function()
		local w = setup()
		assert(w.fishing:cast(1, request()).ok)
		w.advance(1)
		assert(w.fishing:cancel(1), "cancel while waiting for the bite")
		assert(w.fishing:cooldown(1) == 0, "nothing was rolled yet, so there is nothing to re-roll: no cooldown")
		local again = w.fishing:cast(1, request())
		assert(again.ok, "the next cast is accepted at once: " .. tostring(again.reason))
		assert(not w.fishing:cancel(2), "cancel with no session is a no-op")
		assert(w.fishing:cooldown(2) == 0, "and starts no cooldown either")
	end,

	a_cast_during_the_cooldown_is_refused_without_a_strike = function()
		local w = setup()
		toBite(w, 1)
		w.fishing:cancel(1)
		local res = w.fishing:cast(1, request())
		assert(not res.ok and res.reason == "cooldown", "refused with a reason: " .. tostring(res.reason))
		assert(res.suspicious ~= true and res.kick ~= true, "an impatient player is not a cheater")
		assert(
			res.retryAfter == Fishing.CANCEL_COOLDOWN_SECONDS,
			"it says how long is left: " .. tostring(res.retryAfter)
		)
		assert(w.fishing:state(1) == "idle", "a refused cast starts no session")
		assert(#w.rolled == 1, "and rolls nothing new")
		for _ = 1, Fishing.STRIKE_LIMIT + 1 do
			res = w.fishing:cast(1, request())
		end
		assert(not res.ok and res.reason == "cooldown" and res.kick ~= true, "mashing the cast button never kicks")
		assert(w.fishing:strikes(1) == 0, "no strike was counted")
		assert(w.fishing:cast(2, request()).ok, "another player casts freely meanwhile")
	end,

	the_cooldown_ends = function()
		local w = setup()
		toBite(w, 1)
		w.fishing:cancel(1)
		w.advance(Fishing.CANCEL_COOLDOWN_SECONDS - 1)
		local early = w.fishing:cast(1, request())
		assert(not early.ok and early.reason == "cooldown" and early.retryAfter == 1, "one second left: still refused")
		w.advance(1)
		assert(w.fishing:cooldown(1) == 0, "the cooldown is over")
		local cast = w.fishing:cast(1, request())
		assert(cast.ok, "a cast once the cooldown has passed is accepted: " .. tostring(cast.reason))
		w.advance(20)
		assert(w.fishing:bite(1, cast.sessionId).ok, "and that session bites as usual")
		w.advance(3)
		assert(w.fishing:extract(1).ok, "and is extracted as usual")
		assert(w.fishing:cooldown(1) == 0, "an extraction starts no cooldown")
		assert(w.fishing:cast(1, request()).ok, "so the next cast is immediate")
		local w2 = setup()
		toBite(w2, 1)
		w2.fishing:cancel(1)
		w2.fishing:leave(1)
		assert(w2.fishing:cooldown(1) == 0, "a player who left leaves no cooldown behind")
	end,

	-- AS-035 · tell the player why a cast was refused ------------------------------------------------------------

	every_non_flag_refusal_has_a_reason_the_client_can_show = function()
		local explained: { string } = {}
		local messages: { [string]: string } = {}
		for reason, produce in CAST_REFUSAL_SCENARIOS do
			local res = produce()
			assert(
				not res.ok and res.reason == reason,
				"the scenario for " .. reason .. " gave " .. tostring(res.reason)
			)
			if res.suspicious ~= true then
				table.insert(explained, reason)
				local entry = Fishing.CAST_REFUSALS[reason]
				assert(entry ~= nil and entry.explained == true, reason .. " is not a flag, so it must be explained")
				local payload = Fishing.castRefusalPayload(res)
				assert(type(payload) == "table", reason .. " must produce a CastRefused payload")
				assert(payload.reason == reason, reason .. ": the payload carries the reason")
				assert(
					count(payload) == 1,
					reason .. ": the payload is exactly { reason }, nothing else leaves the server"
				)
				assert(payload ~= res, reason .. ": the payload is a new table, never the machine's result")
				local message = Fishing.castRefusalMessage(payload.reason)
				assert(type(message) == "string" and #message > 0, reason .. " needs a message")
				assert(
					message ~= Fishing.CAST_REFUSAL_FALLBACK,
					reason .. " needs its own message, not the generic one"
				)
				assert(message == entry.message, reason .. ": the message comes from the closed table")
				assert(string.find(message, reason, 1, true) == nil, reason .. ": the raw reason is never shown")
				assert(messages[message] == nil, reason .. " shares its message with " .. tostring(messages[message]))
				messages[message] = reason
			end
		end
		table.sort(explained)
		assert(
			table.concat(explained, ",") == "busy,cooldown,inventory_full,no_zone,zone_locked",
			"the non-flag refusals are busy, cooldown, inventory_full, no_zone and zone_locked, got "
				.. table.concat(explained, ",")
		)
		-- A locked zone tells the player what to do about it (GDD 3.A: a better harpoon opens it).
		assert(
			string.find(Fishing.castRefusalMessage("zone_locked"), "arpón", 1, true) ~= nil,
			"zone_locked says a better harpoon is needed"
		)
	end,

	flagged_refusals_are_not_explained = function()
		local flagged = 0
		for reason, produce in CAST_REFUSAL_SCENARIOS do
			local res = produce()
			if res.suspicious == true then
				flagged += 1
				assert(res.strikes == 1, reason .. " still counts its strike")
				local entry = Fishing.CAST_REFUSALS[reason]
				assert(
					entry ~= nil and entry.explained == false,
					reason .. " is a flag, so it is classified as not explained"
				)
				assert(entry.message == nil, reason .. " has no message at all")
				assert(Fishing.castRefusalPayload(res) == nil, reason .. " must send nothing to the client")
				assert(
					Fishing.castRefusalMessage(reason) == Fishing.CAST_REFUSAL_FALLBACK,
					reason .. " shows only the generic message even if a client is told it"
				)
			end
		end
		assert(flagged == 2, "too_far and invalid_point are the flags of Fishing.cast, got " .. flagged)

		-- The flag the service raises itself (the argument was not a Vector3) is silent too.
		local w = setup()
		local outside = w.fishing:flag(1, "not_a_vector3")
		assert(outside.suspicious == true and Fishing.castRefusalPayload(outside) == nil, "not_a_vector3 sends nothing")
		assert(Fishing.CAST_REFUSALS.not_a_vector3.explained == false, "not_a_vector3 is classified as a flag")
		-- Whatever the reason says, a result that counted a strike is never explained.
		local disguised = w.fishing:flag(1, "busy")
		assert(
			disguised.suspicious == true and Fishing.castRefusalPayload(disguised) == nil,
			"a strike is never explained"
		)
		assert(w.fishing:strikes(1) == 2, "both were counted")
		-- A reason nobody classified is not sent either, and neither is a success or garbage.
		assert(Fishing.castRefusalPayload({ ok = false, reason = "made_up" }) == nil, "unclassified: silent")
		assert(Fishing.castRefusalPayload({ ok = false, reason = 42 }) == nil, "not a string: silent")
		assert(Fishing.castRefusalPayload({ ok = true, reason = "busy" }) == nil, "an accepted cast has no refusal")
		assert(Fishing.castRefusalPayload(nil) == nil, "nothing in, nothing out")

		-- Flagged and in cooldown at once: the order of the checks in Fishing.cast decides (cooldown first), no strike
		-- is counted, and only the reason leaves: not retryAfter.
		local w2 = setup()
		toBite(w2, 1)
		w2.fishing:cancel(1)
		local both = w2.fishing:cast(1, request({ point = point(Fishing.MAX_CAST_DISTANCE + 100) }))
		assert(not both.ok and both.reason == "cooldown" and both.retryAfter ~= nil, "the cooldown check comes first")
		assert(w2.fishing:strikes(1) == 0, "and it counts no strike")
		local payload = Fishing.castRefusalPayload(both)
		assert(type(payload) == "table" and payload.reason == "cooldown", "it is explained as a cooldown")
		assert(payload.retryAfter == nil and count(payload) == 1, "retryAfter stays on the server")
	end,

	the_set_of_cast_refusal_reasons_is_closed = function()
		local inSource = castReasonsInSource()
		assert(count(inSource) >= 7, "expected the 7 reasons of Fishing.cast or more, found " .. count(inSource))
		for reason in inSource do
			local entry = Fishing.CAST_REFUSALS[reason]
			assert(
				type(entry) == "table" and type(entry.explained) == "boolean",
				"Fishing.cast returns '" .. reason .. "' but CAST_REFUSALS does not say if it is explained or flagged"
			)
			assert(CAST_REFUSAL_SCENARIOS[reason] ~= nil, "add a scenario for '" .. reason .. "' to this spec")
		end
		local known: { [string]: boolean } = {}
		for reason in inSource do
			known[reason] = true
		end
		for _, reason in SERVICE_CAST_FLAGS do
			known[reason] = true
			local entry = Fishing.CAST_REFUSALS[reason]
			assert(entry ~= nil and entry.explained == false, reason .. " is flagged by the service: never explained")
		end
		assert(count(Fishing.CAST_REFUSALS) > 0, "the closed table is not empty")
		for reason, entry in Fishing.CAST_REFUSALS do
			assert(known[reason] == true, "CAST_REFUSALS lists '" .. reason .. "', which no cast returns any more")
			if entry.explained then
				assert(
					type(entry.message) == "string" and #entry.message > 0,
					reason .. " is explained: needs a message"
				)
			else
				assert(entry.message == nil, reason .. " is flagged: it must have no message")
			end
		end
	end,

	an_unknown_reason_shows_the_generic_message = function()
		local generic = Fishing.CAST_REFUSAL_FALLBACK
		assert(type(generic) == "string" and #generic > 0, "there is a generic message")
		for _, reason in { "made_up", "", "BUSY", "busy ", "<b>hola</b>", "__index", "explained" } do
			local message = Fishing.castRefusalMessage(reason)
			assert(message == generic, "'" .. reason .. "' is unknown: generic message, got " .. tostring(message))
		end
		-- The reason is untrusted text from the network: anything that is not a string gets the generic message too.
		for _, reason in { 42, true, {}, { reason = "busy" }, function() end } :: { any } do
			assert(Fishing.castRefusalMessage(reason) == generic, "a " .. type(reason) .. " gets the generic message")
		end
		assert(Fishing.castRefusalMessage(nil) == generic, "nil gets the generic message")
	end,

	the_client_waits_out_the_bite_cooldown_after_giving_up_a_bite = function()
		local base = 1.5
		local long = Fishing.CANCEL_COOLDOWN_SECONDS + Fishing.CLIENT_RECAST_MARGIN_SECONDS
		assert(Fishing.CLIENT_RECAST_MARGIN_SECONDS > 0, "a margin for the network delay of the cancel")
		-- The client phases in which the server session is in `bite`: the tension, and after SubmitExtraction.
		for _, phase in { "tension", "submitted" } do
			local wait = Fishing.recastCooldownAfter(phase, base)
			assert(wait >= Fishing.CANCEL_COOLDOWN_SECONDS, phase .. ": at least the server's cooldown, got " .. wait)
			assert(wait == long, phase .. ": the server's cooldown plus the margin")
		end
		for _, phase in { "waiting", "idle", "made_up" } do
			assert(
				Fishing.recastCooldownAfter(phase, base) == base,
				phase .. ": nothing was rolled, the short cooldown"
			)
		end
		assert(Fishing.recastCooldownAfter(nil, base) == base, "no phase: the short cooldown")
		assert(Fishing.recastCooldownAfter("tension", long + 10) == long + 10, "never shorter than the client's own")

		-- A refusal that says the server may still be counting a bite cooldown: wait it out, do not get refused again.
		assert(Fishing.recastCooldownAfterRefusal("cooldown", base) == long, "cooldown: wait the whole cooldown")
		assert(Fishing.recastCooldownAfterRefusal("busy", base) == long, "busy: the stale session may have been a bite")
		for _, reason in { "no_zone", "zone_locked", "inventory_full", "too_far", "made_up", 42, false } :: { any } do
			assert(Fishing.recastCooldownAfterRefusal(reason, base) == base, tostring(reason) .. ": the short cooldown")
		end
		assert(Fishing.recastCooldownAfterRefusal(nil, base) == base, "no reason: the short cooldown")

		-- Against the real machine: a cast sent that long after the cancel is accepted.
		local w = setup()
		toBite(w, 1)
		w.fishing:cancel(1)
		w.advance(Fishing.recastCooldownAfter("tension", base))
		assert(w.fishing:cast(1, request()).ok, "the honest player is not refused")
	end,

	-- AS-041: the fishing flow tells the funnel, the board and the pedestal about a cast and a catch.
	after_a_catch_every_listener_is_told_once = function()
		local w = listeners()
		local fish = { id = "fish-1", speciesId = "LanternFish", kg = 10.25, mutationId = "Normal", caughtAt = 1 }
		local report = w.notifier.notify(w.deps, "catch", ANA, fish)

		-- Once each, in the documented order, with exactly the arguments the real services take.
		sameList(
			w.log,
			{ "AnalyticsService.step/2", "LeaderboardService.report/2", "PedestalService.refresh/1" },
			"calls"
		)
		sameList(Fishing.LISTENER_ORDER.catch, CATCH_ORDER, "the documented order")
		-- What each service now knows.
		sameList(w.steps[ANA], { "first_catch" }, "the funnel")
		assert(rawequal(w.best[ANA], fish), "the board got the very table the catch flow stored, not a copy")
		assert(w.best[ANA].kg == 10.25 and w.best[ANA].speciesId == "LanternFish", "the fish is unchanged")
		assert(w.refreshes[ANA] == 1, "the pedestal was refreshed once")
		sameList(report.told, CATCH_ORDER, "told")
		sameList(report.skipped, {}, "skipped")
		sameList(report.failed, {}, "failed")
		assert(#w.warnings == 0, "nothing to warn about")

		-- A second catch tells everyone once more: the notifier keeps no per-player memory (the funnel does).
		local second = { id = "fish-2", speciesId = "LanternFish", kg = 11, mutationId = "Normal", caughtAt = 2 }
		w.notifier.notify(w.deps, "catch", ANA, second)
		assert(#w.log == 6, "three more calls, got " .. #w.log)
		assert(rawequal(w.best[ANA], second), "the board saw the second fish")
		assert(w.refreshes[ANA] == 2, "the pedestal was refreshed again")
		sameList(w.steps[ANA], { "first_catch" }, "the funnel still has the step once")
	end,

	a_listener_that_errors_does_not_stop_the_others = function()
		local fish = { id = "fish-1", speciesId = "LanternFish", kg = 10.25, mutationId = "Normal", caughtAt = 1 }
		local members = {
			{ name = "AnalyticsService.step", service = "AnalyticsService", method = "step" },
			{ name = "LeaderboardService.report", service = "LeaderboardService", method = "report" },
			{ name = "PedestalService.refresh", service = "PedestalService", method = "refresh" },
		}
		for _, broken in members do
			local w = listeners()
			w.deps[broken.service][broken.method] = function(player: any)
				error("boom for " .. player.Name)
			end
			local ok, report = pcall(w.notifier.notify, w.deps, "catch", ANA, fish)
			assert(ok, broken.name .. " threw and the error reached the fishing flow: " .. tostring(report))
			sameList(report.told, CATCH_ORDER, broken.name .. " broken: told")
			sameList(report.failed, { broken.name }, broken.name .. " broken: failed")
			-- The other two did their work.
			if broken.service ~= "AnalyticsService" then
				sameList(w.steps[ANA], { "first_catch" }, broken.name .. " broken: the funnel")
			end
			if broken.service ~= "LeaderboardService" then
				assert(rawequal(w.best[ANA], fish), broken.name .. " broken: the board still got the fish")
			end
			if broken.service ~= "PedestalService" then
				assert(w.refreshes[ANA] == 1, broken.name .. " broken: the pedestal was still refreshed")
			end
			-- One warning that names the listener and nothing about the player or the error's own text.
			assert(#w.warnings == 1, broken.name .. " broken: one warning, got " .. #w.warnings)
			local warning = w.warnings[1]
			assert(string.find(warning, broken.name, 1, true) ~= nil, "the warning names the listener: " .. warning)
			assert(string.find(warning, ANA.Name, 1, true) == nil, "the warning has no player name: " .. warning)
			assert(string.find(warning, "boom", 1, true) == nil, "the warning has no error text: " .. warning)
			assert(string.find(warning, tostring(ANA.UserId), 1, true) == nil, "nor a user id: " .. warning)
			-- It fails again on the next catch: still reported, still not stopping the others, not warned twice.
			local again = w.notifier.notify(w.deps, "catch", ANA, fish)
			sameList(again.failed, { broken.name }, broken.name .. " broken twice: failed")
			sameList(again.told, CATCH_ORDER, broken.name .. " broken twice: told")
			assert(#w.warnings == 1, "one warning per listener name, got " .. #w.warnings)
		end

		-- Every listener broken at once: all three are tried, each is warned about once, nothing escapes.
		local w = listeners()
		for _, member in members do
			w.deps[member.service][member.method] = function()
				error({ code = 500 }) -- an error that is not a string
			end
		end
		local report = w.notifier.notify(w.deps, "catch", ANA, fish)
		sameList(report.failed, CATCH_ORDER, "all broken: failed")
		assert(#w.warnings == 3, "one warning each, got " .. #w.warnings)
		-- A warn that itself throws is not allowed to break the flow either.
		local loud = Fishing.newNotifier({
			warn = function()
				error("warn is broken")
			end,
		})
		assert(pcall(loud.notify, w.deps, "catch", ANA, fish), "a broken warn must not reach the fishing flow")
	end,

	a_missing_listener_is_skipped = function()
		local fish = { id = "fish-1", speciesId = "LanternFish", kg = 10.25, mutationId = "Normal", caughtAt = 1 }

		-- A service that has not landed (or was removed from deps).
		local w = listeners()
		w.deps.LeaderboardService = nil
		local report = w.notifier.notify(w.deps, "catch", ANA, fish)
		sameList(report.skipped, { "LeaderboardService.report" }, "no service: skipped")
		sameList(report.told, { "AnalyticsService.step", "PedestalService.refresh" }, "no service: told")
		sameList(report.failed, {}, "no service: failed")
		sameList(w.steps[ANA], { "first_catch" }, "no service: the funnel still learnt it")
		assert(w.refreshes[ANA] == 1, "no service: the pedestal was still refreshed")
		assert(#w.warnings == 0, "a missing listener is not a failure: no warning")

		-- A service without the function.
		w = listeners()
		w.deps.PedestalService = {}
		report = w.notifier.notify(w.deps, "catch", ANA, fish)
		sameList(report.skipped, { "PedestalService.refresh" }, "no function: skipped")
		sameList(report.told, { "AnalyticsService.step", "LeaderboardService.report" }, "no function: told")
		assert(rawequal(w.best[ANA], fish), "no function: the board still got the fish")

		-- A member with the right name that is not a function, and a service that is not a table.
		for _, junk in { "soon", 42, true, {} } :: { any } do
			w = listeners()
			w.deps.AnalyticsService.step = junk
			w.deps.PedestalService = junk
			local ok, result = pcall(w.notifier.notify, w.deps, "catch", ANA, fish)
			assert(ok, type(junk) .. " in place of a listener threw: " .. tostring(result))
			sameList(result.skipped, { "AnalyticsService.step", "PedestalService.refresh" }, type(junk) .. ": skipped")
			sameList(result.told, { "LeaderboardService.report" }, type(junk) .. ": told")
			sameList(result.failed, {}, type(junk) .. ": failed")
			assert(rawequal(w.best[ANA], fish), type(junk) .. ": the board still got the fish")
			assert(#w.warnings == 0, type(junk) .. ": no warning")
		end

		-- No services at all: before the others land, or with deps that are not a table.
		w = listeners()
		for _, deps in { {}, false, "deps", 3 } :: { any } do
			local ok, result = pcall(w.notifier.notify, deps, "catch", ANA, fish)
			assert(ok, "deps of type " .. type(deps) .. " threw: " .. tostring(result))
			sameList(result.skipped, CATCH_ORDER, "nothing to tell: skipped")
			sameList(result.told, {}, "nothing to tell: told")
		end
		local ok, result = pcall(w.notifier.notify, nil, "cast", ANA)
		assert(ok, "nil deps threw: " .. tostring(result))
		sameList(result.skipped, { "AnalyticsService.step" }, "nil deps on a cast: skipped")
		assert(#w.log == 0, "nobody was called")
	end,

	a_cast_tells_only_the_funnel = function()
		local w = listeners()
		local report = w.notifier.notify(w.deps, "cast", ANA)
		sameList(w.log, { "AnalyticsService.step/2" }, "calls")
		sameList(Fishing.LISTENER_ORDER.cast, { "AnalyticsService.step" }, "the documented order")
		sameList(w.steps[ANA], { "first_cast" }, "the funnel")
		assert(w.best[ANA] == nil, "a cast is not a catch: the board is not told")
		assert(w.refreshes[ANA] == nil, "a cast changes no inventory: the pedestal is not told")
		sameList(report.told, { "AnalyticsService.step" }, "told")
		sameList(report.skipped, {}, "skipped")
		-- Every accepted cast tells the funnel; logging the step once is the funnel's job, and it does it.
		w.notifier.notify(w.deps, "cast", ANA)
		sameList(w.log, { "AnalyticsService.step/2", "AnalyticsService.step/2" }, "calls after two casts")
		sameList(w.steps[ANA], { "first_cast" }, "the funnel after two casts")
		-- Then the catch: the funnel has both steps, in the order they happened.
		w.notifier.notify(w.deps, "catch", ANA, { id = "f", speciesId = "LanternFish", kg = 10, mutationId = "Normal" })
		sameList(w.steps[ANA], { "first_cast", "first_catch" }, "the funnel after the catch")
	end,

	an_unknown_event_tells_nobody = function()
		local w = listeners()
		for _, event in { "sale", "Catch", "", 1, true, {} } :: { any } do
			local ok, report = pcall(w.notifier.notify, w.deps, event, ANA, { speciesId = "LanternFish" })
			assert(ok, "event " .. tostring(event) .. " threw: " .. tostring(report))
			sameList(report.told, {}, "told")
			sameList(report.skipped, {}, "skipped")
			sameList(report.failed, {}, "failed")
		end
		local ok, report = pcall(w.notifier.notify, w.deps, nil, ANA)
		assert(ok and #report.told == 0, "no event at all tells nobody")
		assert(#w.log == 0, "nobody was called")
		assert(#w.warnings == 0, "and nothing was warned")
	end,

	a_listener_that_yields_does_not_hold_the_fishing_flow = function()
		-- The service injects task.spawn; here a coroutine does the same job: the listener runs at once, up to its
		-- first yield, and the caller goes on. PedestalService.refresh can yield (it may load a mesh).
		local threads: { thread } = {}
		local warnings: { string } = {}
		local notifier = Fishing.newNotifier({
			spawn = function(run: () -> ())
				local thread = coroutine.create(run)
				table.insert(threads, thread)
				local ok, problem = coroutine.resume(thread)
				assert(ok, tostring(problem))
			end,
			warn = function(message: string)
				table.insert(warnings, message)
			end,
		})
		local w = listeners()
		local fish = { id = "fish-1", speciesId = "LanternFish", kg = 10.25, mutationId = "Normal", caughtAt = 1 }
		local built = false
		w.deps.PedestalService.refresh = function(player: any)
			coroutine.yield() -- building the trophy
			built = true
			error("the mesh failed for " .. player.Name)
		end
		-- The first listener yields too: the board, after it, must hear about the catch before it ends.
		local stepDone = false
		local realStep = w.deps.AnalyticsService.step
		w.deps.AnalyticsService.step = function(player: any, stepName: any)
			coroutine.yield()
			stepDone = true
			return realStep(player, stepName)
		end

		local report = notifier.notify(w.deps, "catch", ANA, fish)
		assert(#threads == 3, "each listener got its own thread, got " .. #threads)
		assert(not stepDone and not built, "notify came back while two listeners were still waiting")
		assert(rawequal(w.best[ANA], fish), "the board was told without waiting for the funnel")
		sameList(report.told, CATCH_ORDER, "told")
		sameList(report.failed, {}, "nothing has failed yet")

		-- The slow ones end later: the funnel learns the step, and the failure after the yield is still caught,
		-- added to the same report and warned about once.
		for _, thread in threads do
			if coroutine.status(thread) == "suspended" then
				local ok, problem = coroutine.resume(thread)
				assert(ok, "an error escaped the listener's thread: " .. tostring(problem))
			end
		end
		assert(stepDone and built, "both listeners ran to their end")
		sameList(w.steps[ANA], { "first_catch" }, "the funnel")
		sameList(report.failed, { "PedestalService.refresh" }, "failed, once it happened")
		assert(#warnings == 1, "one warning, got " .. #warnings)
		assert(string.find(warnings[1], ANA.Name, 1, true) == nil, "the warning has no player name")
	end,

	a_spawn_that_throws_does_not_stop_the_others = function()
		local calls = 0
		local flaky = Fishing.newNotifier({
			spawn = function(run: () -> ())
				calls += 1
				if calls == 1 then
					error("no thread for you")
				end
				run()
			end,
		})
		local w = listeners()
		local fish = { id = "fish-1", speciesId = "LanternFish", kg = 10.25, mutationId = "Normal", caughtAt = 1 }
		local ok, result = pcall(flaky.notify, w.deps, "catch", ANA, fish)
		assert(ok, "a broken spawn reached the fishing flow: " .. tostring(result))
		sameList(result.failed, { "AnalyticsService.step" }, "failed")
		assert(rawequal(w.best[ANA], fish) and w.refreshes[ANA] == 1, "the others were told")
	end,

	telling_the_listeners_changes_nothing_in_the_fishing_machine = function()
		-- The catch the machine hands out goes to the listeners as it is; a listener's failure is no strike, no
		-- open session and no refusal of the next cast (the notifier never sees the machine).
		local w = setup()
		toBite(w, 1)
		w.advance(Fishing.MIN_EXTRACT_SECONDS)
		local result = w.fishing:extract(1)
		assert(result.ok, "the extraction is accepted")
		local l = listeners()
		l.deps.LeaderboardService.report = function()
			error("the board is down")
		end
		local report = l.notifier.notify(l.deps, "catch", ANA, result.fish)
		sameList(report.failed, { "LeaderboardService.report" }, "failed")
		assert(result.ok and result.fish.kg == 10.25, "the catch is still the catch")
		assert(w.fishing:state(1) == "idle", "the session is over as before")
		assert(w.fishing:strikes(1) == 0, "no strike for a listener's failure")
		assert(w.fishing:cast(1, request()).ok, "the next cast is accepted as before")
	end,
}
