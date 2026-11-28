--!strict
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
}
