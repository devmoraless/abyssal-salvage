--!strict
local Minigame = require("../src/shared/Minigame")
local Cast = require("../src/shared/Minigame/Cast")
local MapLayout = require("../src/shared/MapLayout")
local Remotes = require("../src/shared/Remotes")
local Fishing = require("../src/shared/Fishing")
local RateLimit = require("../src/shared/RateLimit")
local EquipmentConfig = require("../src/shared/Config/EquipmentConfig")
local CreaturesConfig = require("../src/shared/Config/CreaturesConfig")

-- Lune has no Random: a seeded Park-Miller generator with the one method the minigame needs (NextNumber() in [0, 1)).
local function seeded(seed: number)
	local state = seed
	return {
		NextNumber = function(_self: any): number
			state = (state * 16807) % 2147483647
			return (state - 1) / 2147483646
		end,
	}
end

local function near(a: number, b: number, tolerance: number?): boolean
	return math.abs(a - b) <= (tolerance or 1e-9)
end

-- A state where nothing moves by itself: the target stands still and never turns, so a test controls the overlap.
local function still(overrides: any?): any
	local opts = {
		difficulty = 1,
		visorBonus = 0,
		random = seeded(1),
		bar = 0.5,
		target = 0.5,
		progress = 0.5,
		targetVelocity = 0,
		turnIn = math.huge,
	}
	for k, v in overrides or {} do
		opts[k] = v
	end
	return Minigame.new(opts)
end

-- Fires `count` RequestCast calls at the REAL limiter with a fake clock; call i arrives at
-- offset + (i - 1) * spacing + jitter(i). Returns how many the server would have dropped.
local function refusedCasts(spacing: number, count: number, offset: number, jitter: ((i: number) -> number)?): number
	local now = 0
	local limiter = RateLimit.new(Fishing.RATE_LIMITS, function()
		return now
	end)
	local refused = 0
	for i = 1, count do
		now = offset + (i - 1) * spacing + (if jitter then jitter(i) else 0)
		if not limiter:allow(1, "RequestCast") then
			refused += 1
		end
	end
	return refused
end

-- An honest client against the REAL limiter, the way FishingController behaves: it casts, the cast ends `hold(i)`
-- seconds later, and only then the cooldown starts. Leaving a cast sends at most ONE SubmitExtraction (when `submit`
-- says so) and at most ONE CancelFishing. Returns the dropped calls per remote.
local function playCasts(
	limits: any,
	cooldown: number,
	count: number,
	hold: (i: number) -> number,
	submit: ((i: number) -> boolean)?
): { [string]: number }
	local now = 0
	local limiter = RateLimit.new(limits, function()
		return now
	end)
	local refused = { RequestCast = 0, SubmitExtraction = 0, CancelFishing = 0 }
	local function send(remote: string)
		if not limiter:allow(1, remote) then
			refused[remote] += 1
		end
	end
	for i = 1, count do
		send("RequestCast")
		now += hold(i)
		if submit and submit(i) then
			send("SubmitExtraction")
		end
		send("CancelFishing")
		now += cooldown
	end
	return refused
end

return {
	bar_rises_while_held_and_falls_when_released = function()
		local s = still({ bar = 0.5 })
		local before = s.bar
		Minigame.step(s, 0.1, true)
		assert(near(s.bar, before + Minigame.RISE_SPEED * 0.1), "held: the bar rises at RISE_SPEED, got " .. s.bar)
		local high = s.bar
		Minigame.step(s, 0.1, false)
		assert(near(s.bar, high - Minigame.FALL_SPEED * 0.1), "released: it falls at FALL_SPEED, got " .. s.bar)
		-- It stays on the track: holding forever tops out, releasing forever bottoms out, with the whole visor inside.
		for _ = 1, 100 do
			Minigame.step(s, 0.1, true)
		end
		assert(near(s.bar, 1 - s.barSize / 2), "the top of the visor stops at the top of the track")
		for _ = 1, 100 do
			Minigame.step(s, 0.1, false)
		end
		assert(near(s.bar, s.barSize / 2), "the bottom of the visor stops at the bottom of the track")
	end,

	progress_fills_only_on_overlap = function()
		local over = still({ bar = 0.5, target = 0.5, progress = 0.5 })
		Minigame.step(over, 0.1, false) -- the bar drifts down a little, the target is still inside it
		assert(over.progress > 0.5, "overlapping raises progress, got " .. over.progress)
		assert(near(over.progress, 0.5 + Minigame.FILL_RATE * 0.1), "at FILL_RATE")
		local away = still({ bar = 0.2, target = 0.9, progress = 0.5 })
		Minigame.step(away, 0.1, false)
		assert(away.progress < 0.5, "no overlap lowers it, got " .. away.progress)
		assert(near(away.progress, 0.5 - Minigame.DRAIN_RATE * 0.1), "at DRAIN_RATE")
		-- The edge of the visor counts, a hair outside does not.
		local s = still({ bar = 0.5, target = 0.5 + Minigame.barSizeFor(0) / 2 - 1e-6, progress = 0.5 })
		Minigame.step(s, 1e-9, false)
		assert(s.progress >= 0.5, "just inside the visor still fills")
	end,

	progress_never_goes_below_zero = function()
		local s = still({ bar = 0.15, target = 0.95, progress = 0.01 })
		for _ = 1, 500 do
			Minigame.step(s, 0.1, false)
			assert(s.progress >= 0, "progress went negative: " .. s.progress)
		end
		assert(s.progress == 0, "and it rests at exactly 0")
	end,

	visor_bonus_widens_the_bar = function()
		local base = Minigame.barSizeFor(0)
		assert(base > 0 and base < 1, "a sensible base size")
		local previous = base
		for _, harpoon in EquipmentConfig.harpoons do
			local size = Minigame.barSizeFor(harpoon.viewerBonus)
			assert(size >= previous, "a better harpoon never shrinks the visor: level " .. harpoon.level)
			assert(
				near(size, base * (1 + harpoon.viewerBonus)),
				"the bonus is a fraction of the base size: level " .. harpoon.level
			)
			previous = size
		end
		assert(
			Minigame.barSizeFor(0.16) > Minigame.barSizeFor(0),
			"the Void Harpoon's +16 % is wider than the Rusty one"
		)
		assert(Minigame.barSizeFor(1000) <= 0.9, "capped, so a hostile bonus cannot make the minigame trivial")
		assert(Minigame.barSizeFor(0 / 0) == base and Minigame.barSizeFor(-1) == base, "a bad bonus counts as none")
		local s = Minigame.new({ difficulty = 1, visorBonus = 0.16, random = seeded(3) })
		assert(near(s.barSize, base * 1.16), "the state carries the widened visor")
	end,

	difficulty_speeds_up_the_target = function()
		local function pathLength(difficulty: number): number
			local s = Minigame.new({ difficulty = difficulty, visorBonus = 0, random = seeded(99), target = 0.5 })
			local total, last = 0, s.target
			for _ = 1, 600 do
				Minigame.step(s, 0.05, false)
				total += math.abs(s.target - last)
				last = s.target
			end
			return total
		end
		local easy = CreaturesConfig.byId.LanternFish.difficulty -- 0.85
		local hard = CreaturesConfig.byId.VoidDragon.difficulty -- 2.25
		local slow, fast = pathLength(easy), pathLength(hard)
		assert(fast > slow, "a harder species moves its target farther in the same time")
		-- The speed itself is proportional to the difficulty (the distance is not exactly, because the target bounces
		-- off the ends of the track at different moments): same seed, same draws, so the first speed shows it exactly.
		local function firstSpeed(difficulty: number): number
			local g = Minigame.new({ difficulty = difficulty, visorBonus = 0, random = seeded(99), target = 0.5 })
			Minigame.step(g, 0.05, false)
			return math.abs(g.targetVelocity)
		end
		assert(
			near(firstSpeed(hard) / firstSpeed(easy), hard / easy, 1e-9),
			"the speed is proportional to the difficulty"
		)
		-- The target never leaves the track.
		local s = Minigame.new({ difficulty = hard, visorBonus = 0, random = seeded(5) })
		for _ = 1, 2000 do
			Minigame.step(s, 0.05, false)
			assert(s.target >= 0 and s.target <= 1, "the target left the track: " .. s.target)
		end
	end,

	an_honest_player_is_never_faster_than_the_server_allows = function()
		-- Filling takes at least 1 / FILL_RATE seconds even with a perfect overlap: that must be longer than the 2.0 s
		-- the server demands after the bite, or an honest extraction would be refused and flagged.
		assert(Minigame.MIN_SECONDS_TO_FILL == 1 / Minigame.FILL_RATE, "one definition of the minimum")
		assert(Minigame.MIN_SECONDS_TO_FILL >= Fishing.MIN_EXTRACT_SECONDS + 1, "with a full second of margin")
		local s = still({ progress = 0, bar = 0.5, target = 0.5 })
		local t = 0
		while not s.done and t < 60 do
			-- Hold just enough to keep the target inside the visor: the best a player can do.
			Minigame.step(s, 0.05, s.bar < s.target)
			t += 0.05
		end
		assert(s.done, "a perfect player does finish")
		assert(t >= Fishing.MIN_EXTRACT_SECONDS, "but not before the server's minimum: " .. t)
	end,

	progress_stops_at_one_and_marks_the_minigame_done = function()
		local s = still({ progress = 0.99 })
		assert(s.done == false, "not done at 0.99")
		Minigame.step(s, 0.5, true)
		assert(s.progress == 1 and s.done == true, "full progress is done")
		Minigame.step(s, 0.5, false)
		assert(s.progress == 1 and s.done == true, "and stays done: it cannot be un-finished")
	end,

	hostile_time_steps_are_ignored_or_capped = function()
		local s = still({ progress = 0.5 })
		for _, dt in { 0 / 0, -1, 0, math.huge, "fast" :: any } do
			local before = { bar = s.bar, target = s.target, progress = s.progress }
			Minigame.step(s, dt, true)
			if type(dt) ~= "number" or dt ~= dt or dt <= 0 then
				assert(
					s.bar == before.bar and s.target == before.target and s.progress == before.progress,
					"a bad dt changes nothing: " .. tostring(dt)
				)
			end
			assert(s.bar == s.bar and s.target == s.target and s.progress == s.progress, "no NaN gets in")
		end
		local big = still({ bar = 0.1, progress = 0.5 })
		Minigame.step(big, 10, true) -- a long hitch is capped, it must not teleport the bar from bottom to top
		assert(
			big.bar <= 0.1 + Minigame.RISE_SPEED * Minigame.MAX_STEP + 1e-9,
			"a huge step is capped at MAX_STEP: " .. big.bar
		)
	end,

	the_same_seed_plays_the_same_game = function()
		local function play(): { number }
			local s = Minigame.new({ difficulty = 1.45, visorBonus = 0.08, random = seeded(42) })
			local trace = {}
			for i = 1, 200 do
				Minigame.step(s, 0.05, i % 7 < 4)
				table.insert(trace, s.target * 1000 + s.bar * 10 + s.progress)
			end
			return trace
		end
		local a, b = play(), play()
		for i = 1, #a do
			assert(a[i] == b[i], "step " .. i .. " differs")
		end
	end,

	the_cast_zone_rule_matches_the_servers = function()
		-- FishingService.zoneTierAt: the highest DepthTier among the zones that contain the point. Here the same rule over the
		-- MapLayout data, so the client can say "no fishing zone there" at once instead of casting and waiting for a bite that
		-- the server will never send.
		local function at(x: number, y: number, z: number): number?
			return Cast.zoneTier(MapLayout, { X = x, Y = y, Z = z })
		end
		assert(at(0, -2, -110) == 1, "the middle of the Reef is zone 1")
		assert(at(0, -2, -64) == 1, "just past the Reef's near edge")
		assert(at(0, -2, -214) == 2, "the Twilight belt is zone 2")
		assert(at(0, -2, -318) == 3, "the Abyss is zone 3")
		assert(
			at(0, -2, -55) == 1,
			"the water right in front of the deck is the Reef (AS-034: it used to be in no zone)"
		)
		assert(at(60, -2, -35) == 1, "and so is the water beside the platform (AS-034)")
		assert(at(0, -2, -162) == nil, "nor the gap between two belts")
		assert(at(400, -2, -100) == nil, "nor water far to the side")
		assert(at(0, 3, -100) == nil, "a point above the water (on the dock, say) is not a fishing point")
		assert(Cast.zoneTier(MapLayout, { X = 0 / 0, Y = -2, Z = -100 }) == nil, "NaN is no zone")
		assert(Cast.zoneTier(MapLayout, "far" :: any) == nil, "not a point is no zone")
	end,

	the_cast_ray_must_skip_the_invisible_zone_parts = function()
		-- The zones are invisible Parts with CanQuery on (GDD section 4), and their top face (y = 0) sits above the sea
		-- (y = -2), so a raycast reaches them BEFORE the water. A cast that does not exclude them never sees water inside a
		-- zone. This pins the numbers that cause it, so a change to the layout cannot silently remove the need.
		for _, zone in MapLayout.zones do
			local top = zone.center.y + zone.size.y / 2
			assert(top > MapLayout.seaLevel, zone.name .. " reaches above the sea: a ray hits it before the water")
		end
		assert(
			Cast.IGNORE_FOLDER == "FishingZones",
			"the controller excludes Workspace.Map.FishingZones from its raycast"
		)
	end,

	the_remotes_the_controller_uses_are_declared = function()
		for _, name in { "RequestCast", "SubmitExtraction", "CancelFishing" } do
			assert(
				Remotes.events[name] == name and Remotes.direction[name] == "C2S",
				name .. " is a client-to-server remote"
			)
		end
		for _, name in { "BiteTriggered", "CatchRevealed" } do
			assert(
				Remotes.events[name] == name and Remotes.direction[name] == "S2C",
				name .. " is a server-to-client remote"
			)
		end
	end,

	a_locked_zone_names_the_harpoon_that_opens_it = function()
		-- The server refuses a cast into a zone the harpoon has not unlocked and says nothing. The client therefore tells the
		-- player which harpoon opens the zone they aimed at (GDD section 3.A: level 2 opens Twilight, level 4 the Abyss).
		assert(Cast.unlockLevel(EquipmentConfig, 1) == 1, "the Reef is open from the start")
		assert(Cast.unlockLevel(EquipmentConfig, 2) == 2, "the Titanium Harpoon opens the Twilight belt")
		assert(Cast.unlockLevel(EquipmentConfig, 3) == 4, "the Quantum Harpoon opens the Abyss")
		assert(
			Cast.unlockLevel(EquipmentConfig, 4) == nil and Cast.unlockLevel(EquipmentConfig, 0) == nil,
			"there is no zone 4 or 0"
		)
		assert(
			Cast.zoneName(MapLayout, 2) == "ZonaCrepuscular" and Cast.zoneName(MapLayout, 3) == "Abismo",
			"the layout names the zone of a tier"
		)
		assert(Cast.zoneName(MapLayout, 9) == nil, "an unknown tier has no name")
		-- Whatever the zone, the level it names must really unlock that zone for the server's rule.
		for tier = 1, 3 do
			local level = Cast.unlockLevel(EquipmentConfig, tier)
			assert(
				level ~= nil and Fishing.maxZone(level) >= tier,
				"level " .. tostring(level) .. " must open zone " .. tier
			)
			assert(level == 1 or Fishing.maxZone(level - 1) < tier, "and the level before it must not")
		end
	end,

	the_cast_cooldown_respects_the_servers_rate_limit = function()
		-- AS-037: after AS-035 a refused cast is answered in about 0.1 s, so the client's cooldown is the only thing between
		-- an honest player who keeps clicking a locked zone and the RequestCast rate limit (a dropped cast is silent: the
		-- player is back to the 14 s wait). The cooldown comes from the server's own table, and here it is proven against
		-- the server's own limiter.
		local budget = Fishing.RATE_LIMITS.RequestCast
		local cooldown = Cast.cooldownSeconds(Fishing.RATE_LIMITS)
		local jitter = Cast.RATE_LIMIT_JITTER_SECONDS
		assert(cooldown >= budget.window / budget.calls, "at least the window over the budget, got " .. cooldown)
		assert(jitter > 0, "there is a margin for the network")
		assert(
			near(cooldown, (budget.window + jitter) / budget.calls),
			"derived from Fishing.RATE_LIMITS: (window + jitter) / calls, got " .. cooldown
		)
		assert(cooldown < 4, "and still short enough to play, got " .. cooldown)
		-- Not typed: another table gives another number.
		local half = { RequestCast = { calls = 2, window = 10 }, SubmitExtraction = budget, CancelFishing = budget }
		assert(near(Cast.cooldownSeconds(half), (10 + jitter) / 2), "half the budget, twice the wait")

		-- The property: casts spaced by exactly the cooldown, for many windows and from any start, are never dropped.
		for _, offset in { 0, 0.05, 1.3, 2.49, 2.5, 7.77, 9.999, 10, 123.456 } do
			assert(
				refusedCasts(cooldown, 400, offset) == 0,
				"a cast every " .. cooldown .. " s from " .. offset .. " s must never be dropped"
			)
		end
		-- With the network delaying some casts and not others (up to the margin), still none: the worst case is a late
		-- cast followed, a full budget later, by one that is not late at all.
		for phase = 0, budget.calls do
			local function worst(i: number): number
				return if i % (budget.calls + 1) == phase then jitter * 0.99 else 0
			end
			assert(refusedCasts(cooldown, 400, 0, worst) == 0, "a late cast then punctual ones, phase " .. phase)
		end
		local random = seeded(7)
		local function noisy(_i: number): number
			return random:NextNumber() * jitter * 0.99
		end
		assert(refusedCasts(cooldown, 2000, 0, noisy) == 0, "random latency inside the margin")

		-- The bug this replaces: the old typed 1.5 s. The fifth cast lands inside the window of the first and is dropped.
		assert(refusedCasts(1.5, 5, 0) == 1, "1.5 s between casts trips the limit on the fifth cast")
		assert(refusedCasts(1.6, 400, 0) > 0, "and so does 1.5 s plus the 0.1 s of a refusal")
	end,

	the_bare_window_over_budget_is_the_edge_of_the_sliding_window = function()
		-- Why the formula is safe for THIS limiter: it is a sliding window that counts accepted calls and drops a hit once
		-- it is `window` old or more, so with a spacing of d the call after a full budget arrives calls * d after the
		-- oldest hit, and passes when calls * d >= window. Exactly window / calls is the edge; the margin is on top of it.
		local budget = Fishing.RATE_LIMITS.RequestCast
		local edge = Cast.minSpacing(budget, 0)
		assert(near(edge, budget.window / budget.calls), "with no margin: window / calls, got " .. edge)
		assert(refusedCasts(edge, 400, 0) == 0, "exactly on the edge the oldest hit has just left the window")
		assert(refusedCasts(edge - 0.01, 400, 0) > 0, "a hair under the edge is dropped: the edge is tight")
		assert(
			near(Cast.minSpacing(budget, 1), (budget.window + 1) / budget.calls),
			"the margin is spread over the budget"
		)
	end,

	cast_then_cancel_at_the_cooldown_never_trips_any_fishing_limit = function()
		-- Every cast the client leaves sends one CancelFishing (AS-035: also on every CastRefused and on the submitted
		-- timeout) and at most one SubmitExtraction, each with its own budget. The cooldown starts when the cast ENDS, so
		-- none of the three can come faster than the casts do.
		local limits = Fishing.RATE_LIMITS
		local cooldown = Cast.cooldownSeconds(limits)
		for _, name in Cast.PER_CAST_REMOTES do
			assert(limits[name] ~= nil, name .. " has a budget in Fishing.RATE_LIMITS")
			assert(cooldown >= limits[name].window / limits[name].calls, "the cooldown covers the budget of " .. name)
		end
		local holds: { [string]: (i: number) -> number } = {
			["cancelled at once"] = function()
				return 0
			end,
			["refused in 0.1 s"] = function()
				return 0.1
			end,
			["the 14 s timeout"] = function()
				return 14
			end,
			["a mix"] = function(i: number)
				return ({ 0, 0.1, 3, 0, 0, 14, 0.1, 0.1 })[i % 8 + 1]
			end,
		}
		for label, hold in holds do
			local refused = playCasts(limits, cooldown, 400, hold, function(i: number)
				return i % 2 == 0
			end)
			for name, dropped in refused do
				assert(dropped == 0, label .. ": " .. name .. " was dropped " .. dropped .. " times")
			end
		end
		-- The old 1.5 s trips RequestCast in the same play (refused in 0.1 s, click again as soon as the client lets you).
		local old = playCasts(limits, 1.5, 400, holds["refused in 0.1 s"])
		assert(old.RequestCast > 0, "the 1.5 s cooldown was the bug")

		-- If a budget of the other remotes were ever the tightest, the cooldown follows it.
		local tightCancel = {
			RequestCast = { calls = 4, window = 10 },
			SubmitExtraction = { calls = 4, window = 10 },
			CancelFishing = { calls = 1, window = 10 },
		}
		local slow = Cast.cooldownSeconds(tightCancel)
		assert(slow >= 10, "the tightest budget of the three sets the cooldown, got " .. slow)
		local refused = playCasts(tightCancel, slow, 100, holds["cancelled at once"])
		assert(refused.CancelFishing == 0 and refused.RequestCast == 0, "and then nothing is dropped either")
	end,

	a_missing_or_broken_budget_never_lets_the_client_cast = function()
		-- The limiter refuses a remote that has no budget (fail closed). The client mirrors it: no number, no cast.
		local ok = { calls = 4, window = 10 }
		local broken: { any } = {
			{},
			{ RequestCast = ok, SubmitExtraction = ok },
			{ RequestCast = { calls = 0, window = 10 }, SubmitExtraction = ok, CancelFishing = ok },
			{ RequestCast = { calls = -1, window = 10 }, SubmitExtraction = ok, CancelFishing = ok },
			{ RequestCast = { calls = 4, window = 0 / 0 }, SubmitExtraction = ok, CancelFishing = ok },
			{ RequestCast = { calls = 4, window = -10 }, SubmitExtraction = ok, CancelFishing = ok },
			{ RequestCast = { calls = "4", window = 10 }, SubmitExtraction = ok, CancelFishing = ok },
			{ RequestCast = ok, SubmitExtraction = ok, CancelFishing = "many" },
		}
		for i, limits in broken do
			assert(Cast.cooldownSeconds(limits) == math.huge, "broken table " .. i .. " must never allow a cast")
		end
		assert(
			Cast.cooldownSeconds(nil :: any) == math.huge and Cast.cooldownSeconds("x" :: any) == math.huge,
			"no table"
		)
		assert(Cast.minSpacing(nil :: any, 1) == math.huge, "no budget")
		assert(Cast.minSpacing(ok, -5) == ok.window / ok.calls, "a negative margin counts as none")
		assert(Cast.minSpacing(ok, 0 / 0) == ok.window / ok.calls, "and so does NaN")
	end,

	every_way_back_to_idle_waits_at_least_the_cast_cooldown = function()
		-- The controller passes its base cooldown (Cast.cooldownSeconds) into the Fishing helpers of AS-035. Whatever the
		-- route, the wait is never under the base, and giving up a bite still waits the server's cooldown.
		local base = Cast.cooldownSeconds(Fishing.RATE_LIMITS)
		assert(base > 0 and base < math.huge, "a real number of seconds, got " .. base)
		local afterBite = Fishing.CANCEL_COOLDOWN_SECONDS + Fishing.CLIENT_RECAST_MARGIN_SECONDS
		for _, phase in { "idle", "waiting", "tension", "submitted" } do
			assert(Fishing.recastCooldownAfter(phase, base) >= base, "leaving " .. phase .. " waits the base or more")
		end
		assert(Fishing.recastCooldownAfter("waiting", base) == base, "a cancel while waiting: the base")
		assert(Fishing.recastCooldownAfter("tension", base) >= afterBite, "giving up a bite: the server's cooldown")
		assert(Fishing.recastCooldownAfter("submitted", base) >= afterBite, "an unanswered extraction: the same")
		for reason in Fishing.CAST_REFUSALS do
			assert(
				Fishing.recastCooldownAfterRefusal(reason, base) >= base,
				"refused (" .. reason .. "): the base or more"
			)
		end
		assert(Fishing.recastCooldownAfterRefusal("made_up", base) == base, "an unknown reason: the base")
		assert(Fishing.recastCooldownAfterRefusal(nil, base) == base, "no reason: the base")
	end,
}
