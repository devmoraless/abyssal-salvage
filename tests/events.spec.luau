--!strict
local roblox = require("@lune/roblox")
local Events = require("../src/shared/Events")
local Atmosphere = require("../src/shared/Events/Atmosphere")
local EventsConfig = require("../src/shared/Config/EventsConfig")
local Remotes = require("../src/shared/Remotes")

local EVERY = EventsConfig.crimsonTide.everySeconds
local LASTS = EventsConfig.crimsonTide.durationSeconds

-- A clock the test moves by hand: the scheduler never reads real time.
local function fakeClock(start: number)
	local clock = { now = start }
	function clock.read(): number
		return clock.now
	end
	return clock
end

-- Moves the clock to `at` and steps once: what the server's timer does.
local function stepAt(scheduler: any, clock: any, at: number): boolean
	clock.now = at
	return scheduler:step()
end

local function endsAt(scheduler: any): number?
	local tide = scheduler:state().crimsonTide
	return if tide then tide.endsAt else nil
end

local function fakeTheme(): any
	return {
		color = {
			bg = roblox.Color3.fromRGB(6, 16, 26),
			text = roblox.Color3.fromRGB(214, 240, 245),
			danger = roblox.Color3.fromRGB(255, 92, 92),
		},
	}
end

local function newLighting(): any
	return roblox.Instance.new("DataModel"):GetService("Lighting")
end

local function newAtmosphere(lighting: any): any
	return Atmosphere.new(lighting, {
		theme = fakeTheme(),
		newEffect = function()
			return roblox.Instance.new("ColorCorrectionEffect")
		end,
	})
end

local function isRed(color: any): boolean
	return color.R > color.G * 1.5 and color.R > color.B * 1.5
end

local function effects(lighting: any): { any }
	local found = {}
	for _, child in lighting:GetChildren() do
		if child.ClassName == "ColorCorrectionEffect" then
			table.insert(found, child)
		end
	end
	return found
end

return {
	tide_starts_every_30_minutes = function()
		assert(EVERY == 30 * 60, "the config says 30 minutes")
		local clock = fakeClock(1000)
		local scheduler = Events.new(clock.read)
		assert(scheduler:isActive() == false, "no tide when the server starts")
		assert(stepAt(scheduler, clock, 1000 + EVERY - 1) == false, "nothing changes one second before")
		assert(scheduler:isActive() == false, "not active one second before the 30 minutes")
		assert(stepAt(scheduler, clock, 1000 + EVERY) == true, "the start is a change to announce")
		assert(scheduler:isActive() == true, "active at 30 minutes")
		-- The second and third tides start 30 minutes after the previous START, not after its end.
		for n = 2, 3 do
			local start = 1000 + n * EVERY
			stepAt(scheduler, clock, start - 1)
			assert(scheduler:isActive() == false, "tide " .. n .. " has not started one second early")
			assert(stepAt(scheduler, clock, start) == true, "tide " .. n .. " starts on the dot")
			assert(scheduler:isActive() == true, "tide " .. n .. " is active")
			assert(endsAt(scheduler) == start + LASTS, "tide " .. n .. " ends 10 minutes after its start")
		end
	end,

	tide_lasts_10_minutes = function()
		assert(LASTS == 10 * 60, "the config says 10 minutes")
		local clock = fakeClock(0)
		local scheduler = Events.new(clock.read)
		stepAt(scheduler, clock, EVERY)
		assert(endsAt(scheduler) == EVERY + LASTS, "clients are told when it ends")
		assert(stepAt(scheduler, clock, EVERY + LASTS - 1) == false, "nothing changes while it runs")
		assert(scheduler:isActive() == true, "still active one second before the 10 minutes")
		assert(stepAt(scheduler, clock, EVERY + LASTS) == true, "the end is a change to announce")
		assert(scheduler:isActive() == false, "over at 10 minutes")
		assert(endsAt(scheduler) == nil, "the field is nil while the tide is not running")
		assert(stepAt(scheduler, clock, EVERY + LASTS + 1) == false, "the end is announced once")
	end,

	summon_starts_the_tide_now = function()
		local clock = fakeClock(0)
		local scheduler = Events.new(clock.read)
		clock.now = 100
		assert(scheduler:summon() == 100 + LASTS, "summon returns when the tide ends")
		assert(scheduler:isActive() == true, "active at once, without waiting for a step")
		assert(endsAt(scheduler) == 100 + LASTS, "it lasts the usual 10 minutes from now")
		assert(stepAt(scheduler, clock, 100 + LASTS) == true, "and ends like any other tide")
		assert(scheduler:isActive() == false, "over")
		-- A summon does not move the automatic schedule.
		assert(stepAt(scheduler, clock, EVERY) == true, "the scheduled tide still starts at 30 minutes")
		assert(endsAt(scheduler) == EVERY + LASTS, "with its own 10 minutes")
	end,

	summon_during_a_tide_extends_it = function()
		local clock = fakeClock(0)
		local scheduler = Events.new(clock.read)
		clock.now = 100
		scheduler:summon()
		clock.now = 400
		assert(scheduler:summon() == 100 + 2 * LASTS, "a second summon adds 10 minutes to the end")
		assert(endsAt(scheduler) == 100 + 2 * LASTS, "the new end is what clients get")
		assert(stepAt(scheduler, clock, 100 + LASTS) == false, "the old end does nothing")
		assert(scheduler:isActive() == true, "still active past the original end")
		assert(stepAt(scheduler, clock, 100 + 2 * LASTS) == true, "it ends at the extended time")
		assert(scheduler:isActive() == false, "over")
		-- The same on a scheduled tide.
		stepAt(scheduler, clock, EVERY)
		clock.now = EVERY + 5
		assert(scheduler:summon() == EVERY + 2 * LASTS, "a scheduled tide is extended too")
	end,

	scheduled_start_during_a_summoned_tide_keeps_it_running = function()
		local clock = fakeClock(0)
		local scheduler = Events.new(clock.read)
		clock.now = EVERY - 60
		scheduler:summon() -- would end at EVERY - 60 + LASTS
		assert(stepAt(scheduler, clock, EVERY) == true, "the end moved: announce it")
		assert(endsAt(scheduler) == EVERY + LASTS, "the scheduled tide runs its full 10 minutes")
		-- A longer summoned tide is never cut short by the schedule.
		clock.now = 0
		local long = Events.new(clock.read)
		clock.now = EVERY - 60
		long:summon()
		long:summon()
		assert(stepAt(long, clock, EVERY) == false, "nothing to announce")
		assert(endsAt(long) == EVERY - 60 + 2 * LASTS, "the later end wins")
	end,

	a_late_step_does_not_replay_missed_tides = function()
		local clock = fakeClock(0)
		local scheduler = Events.new(clock.read)
		-- The timer stalled past a whole tide: it is not started late, and the schedule stays on its grid.
		assert(stepAt(scheduler, clock, EVERY + LASTS + 5) == false, "a tide that is already over is not announced")
		assert(scheduler:isActive() == false, "not active")
		assert(stepAt(scheduler, clock, 2 * EVERY + 30) == true, "the next one starts, 30 seconds late")
		assert(endsAt(scheduler) == 2 * EVERY + LASTS, "and still ends on the grid")
		assert(scheduler:nextChangeAt() == 2 * EVERY + LASTS, "the next change is its end")
		stepAt(scheduler, clock, 2 * EVERY + LASTS)
		assert(scheduler:nextChangeAt() == 3 * EVERY, "then the next scheduled start")
	end,

	state_has_the_shape_of_the_remote = function()
		assert(Remotes.events.EventStateChanged == "EventStateChanged", "the remote is declared")
		assert(Remotes.direction.EventStateChanged == "S2C_ALL", "and goes to every client")
		local clock = fakeClock(0)
		local scheduler = Events.new(clock.read)
		assert(next(scheduler:state()) == nil, "no event running: an empty ServerEventState")
		scheduler:summon()
		local state = scheduler:state()
		assert(type(state.crimsonTide) == "table" and state.crimsonTide.endsAt == LASTS, "crimsonTide = { endsAt }")
		-- A snapshot is a copy: a caller cannot change the scheduler through it.
		state.crimsonTide.endsAt = 0
		assert(endsAt(scheduler) == LASTS, "state() hands out a copy")
	end,

	a_broken_clock_changes_nothing = function()
		local value: any = 0
		local scheduler = Events.new(function()
			return value
		end)
		value = 0 / 0
		assert(scheduler:step() == false, "a NaN clock changes nothing")
		assert(scheduler:isActive() == false, "and starts nothing")
		value = "soon"
		assert(scheduler:step() == false, "nor does a string")
		value = EVERY
		assert(scheduler:step() == true, "and it works again once the clock does")
	end,

	tide_turns_fog_and_color_correction_red = function()
		local lighting = newLighting()
		local atmosphere = newAtmosphere(lighting)
		assert(#effects(lighting) == 0, "no effect before the tide")
		atmosphere:set(true)
		assert(isRed(lighting.FogColor), "the fog is red")
		local found = effects(lighting)
		assert(#found == 1, "one ColorCorrectionEffect under Lighting")
		assert(isRed(found[1].TintColor), "its tint is red")
		assert(found[1].Name == Atmosphere.EFFECT_NAME, "named so nobody mistakes it for the map's own")
		-- Setting it twice adds no second effect.
		atmosphere:set(true)
		assert(#effects(lighting) == 1, "still one effect")
	end,

	lighting_is_restored_after_the_tide = function()
		local lighting = newLighting()
		local before = roblox.Color3.fromRGB(40, 80, 120)
		lighting.FogColor = before
		local own = roblox.Instance.new("ColorCorrectionEffect")
		own.Name = "MapGrade"
		own.Parent = lighting
		local atmosphere = newAtmosphere(lighting)
		atmosphere:set(false)
		assert(lighting.FogColor == before, "ending a tide that never started changes nothing")
		atmosphere:set(true)
		atmosphere:set(true) -- a repeated start must not save the red as "the color before"
		assert(lighting.FogColor ~= before, "red while active")
		atmosphere:set(false)
		assert(lighting.FogColor == before, "the fog color from before is back")
		local left = effects(lighting)
		assert(#left == 1 and left[1] == own, "our effect is gone and the map's own is untouched")
		-- And it works again for the next tide.
		atmosphere:set(true)
		assert(isRed(lighting.FogColor) and #effects(lighting) == 2, "red again on the next tide")
		atmosphere:set(false)
		assert(lighting.FogColor == before and #effects(lighting) == 1, "and restored again")
	end,

	-- AS-042: a paid summon starts the tide and then publishes it (Lighting and the clients). If the publish throws, the
	-- tide must stand and the caller must still hear when it ends, or ProcessReceipt answers NotProcessedYet and the
	-- retry adds a second tide for one payment.
	a_publish_that_fails_does_not_repeat_the_summon = function()
		local clock = fakeClock(0)
		local scheduler = Events.new(clock.read)
		clock.now = 100
		local warnings: { string } = {}
		local function warn(message: string)
			table.insert(warnings, message)
		end

		local calls = 0
		local result = scheduler:summonThenTell(function(_: any)
			calls += 1
			error("lighting down")
		end, warn)
		assert(result == 100 + LASTS, "the caller still gets when the tide ends, got " .. tostring(result))
		assert(scheduler:isActive() == true, "the tide is running")
		assert(endsAt(scheduler) == 100 + LASTS, "one duration, not two")
		assert(calls == 1, "the publish was tried once, not retried")
		assert(
			#warnings == 1 and string.find(warnings[1], "lighting down", 1, true) ~= nil,
			"the failure was warned once with its reason"
		)

		-- A publish that works sees the state the summon just made, and a second summon extends by one duration.
		local seen: number? = nil
		local second = scheduler:summonThenTell(function(current: any)
			seen = endsAt(current)
		end, warn)
		assert(
			second == 100 + 2 * LASTS and seen == second,
			"the publish sees the new end, and the extension is one duration"
		)
		assert(#warnings == 1, "a publish that works warns nothing")

		-- With no warn function given, a failing publish still cannot throw.
		local quiet = Events.new(clock.read)
		local ok, value = pcall(function()
			return quiet:summonThenTell(function()
				error("boom")
			end)
		end)
		assert(ok and value == 100 + LASTS, "a missing warn function never makes the call throw")
	end,
}
