--!strict
local Minigame = require("../src/shared/Minigame")
local Cast = require("../src/shared/Minigame/Cast")
local MapLayout = require("../src/shared/MapLayout")
local Remotes = require("../src/shared/Remotes")
local Fishing = require("../src/shared/Fishing")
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
}
