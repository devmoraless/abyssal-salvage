--!strict
-- Crimson Tide scheduler (spec.md, Events; GDD section 2.C). Pure: the clock is passed in, so Lune tests it with a
-- clock it moves by hand and EventService passes the server's. Numbers come from Config/EventsConfig.
--
--   local scheduler = Events.new(clock)      -- the first tide is one interval after this call
--   scheduler:step()        -> boolean       -- call it on a timer; true = the state changed, tell the clients
--   scheduler:summon()      -> endsAt?       -- starts a tide now, or adds one duration to the running one
--   scheduler:isActive()    -> boolean       -- what the RNG asks before a roll
--   scheduler:state()       -> ServerEventState with only the crimsonTide field ({} while no tide runs)
--   scheduler:nextChangeAt() -> number       -- when the next step can change something
--
-- The automatic tides sit on a fixed grid, one every `everySeconds` from the start: a summon never moves the grid.
-- A scheduled start that lands inside a summoned tide keeps it running at least its own full duration. A tide the
-- timer missed entirely (the server stalled) is not replayed late.
local EventsConfig = require("./Config/EventsConfig")

export type Clock = () -> number
export type TideConfig = { everySeconds: number, durationSeconds: number }
export type State = { crimsonTide: { endsAt: number }? }

local Events = {}
Events.__index = Events

export type Scheduler = typeof(setmetatable(
	{} :: { _clock: Clock, _every: number, _lasts: number, _nextStartAt: number, _endsAt: number? },
	Events
))

-- The clock's reading, or nil when it is not a usable number (NaN, infinite, not a number at all).
local function read(clock: Clock): number?
	local ok, value = pcall(clock)
	if not ok or type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
		return nil
	end
	return value
end

-- `config` defaults to EventsConfig.crimsonTide; tests may pass another one.
function Events.new(clock: Clock, config: TideConfig?): Scheduler
	local tide: TideConfig = config or EventsConfig.crimsonTide
	assert(tide.everySeconds > 0 and tide.durationSeconds > 0, "Events.new: the interval and duration must be positive")
	local now = read(clock)
	assert(now ~= nil, "Events.new: the clock must return a number")
	return setmetatable({
		_clock = clock,
		_every = tide.everySeconds,
		_lasts = tide.durationSeconds,
		_nextStartAt = now + tide.everySeconds,
		_endsAt = nil :: number?,
	}, Events)
end

-- Brings the scheduler up to the clock: ends a tide whose time is up and starts the scheduled one that is due.
-- Returns true when what clients were last told (running or not, and until when) is no longer right.
function Events.step(self: Scheduler): boolean
	local now = read(self._clock)
	if now == nil then
		return false
	end
	local before = self._endsAt
	if self._endsAt ~= nil and now >= self._endsAt then
		self._endsAt = nil
	end
	if now >= self._nextStartAt then
		-- Only the latest start that is due can still be running; the ones before it ended earlier.
		local missed = math.floor((now - self._nextStartAt) / self._every)
		local startedAt = self._nextStartAt + missed * self._every
		local finish = startedAt + self._lasts
		if now < finish and (self._endsAt == nil or finish > self._endsAt) then
			self._endsAt = finish
		end
		self._nextStartAt = startedAt + self._every
	end
	return self._endsAt ~= before
end

-- Starts a tide now, or extends the running one by one duration. Returns when it ends (nil only if the clock is
-- broken and nothing was running). Who may summon (a product, an admin) is the caller's business.
function Events.summon(self: Scheduler): number?
	local now = read(self._clock)
	if now == nil then
		return self._endsAt
	end
	local endsAt = self._endsAt
	if endsAt ~= nil and now < endsAt then
		endsAt += self._lasts
	else
		endsAt = now + self._lasts
	end
	self._endsAt = endsAt
	return endsAt
end

function Events.isActive(self: Scheduler): boolean
	local endsAt = self._endsAt
	if endsAt == nil then
		return false
	end
	local now = read(self._clock)
	return now == nil or now < endsAt
end

-- A fresh table every time: the caller may send it or change it.
function Events.state(self: Scheduler): State
	local endsAt = self._endsAt
	if endsAt ~= nil and self:isActive() then
		return { crimsonTide = { endsAt = endsAt } }
	end
	return {}
end

function Events.nextChangeAt(self: Scheduler): number
	local endsAt = self._endsAt
	if endsAt ~= nil then
		return math.min(endsAt, self._nextStartAt)
	end
	return self._nextStartAt
end

-- The paid summon in the order that matters: apply first, then publish. `tell(scheduler)` is glue (Lighting, a remote)
-- and may throw; the tide is already running by then, so a throw is warned and swallowed, never raised: a raise would
-- make the caller answer "not processed" and the retry would extend the tide a second time for one payment.
-- Returns what `summon` returns.
function Events.summonThenTell(self: Scheduler, tell: (Scheduler) -> (), warn: ((message: string) -> ())?): number?
	local endsAt = self:summon()
	local ok, problem = pcall(tell, self)
	if not ok and warn ~= nil then
		pcall(warn, "[Events] publishing the summoned tide failed: " .. tostring(problem))
	end
	return endsAt
end

return Events
