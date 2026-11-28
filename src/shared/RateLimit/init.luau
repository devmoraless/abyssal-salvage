--!strict
-- Per-player, per-remote rate limiter for server remote handlers. Pure: the clock is injected (os.clock in the
-- service, a fake in tests). Sliding window: at most `calls` accepted calls in any span of `window` seconds, so there
-- is no double burst at a fixed-window boundary. Memory is bounded by calls per (player, remote), and `forget` drops
-- a player on PlayerRemoving.
export type Budget = { calls: number, window: number }
export type Key = number | string

local RateLimit = {}
RateLimit.__index = RateLimit

export type Limiter = typeof(setmetatable(
	{} :: {
		_budgets: { [string]: Budget },
		_clock: () -> number,
		_hits: { [Key]: { [string]: { number } } },
	},
	RateLimit
))

function RateLimit.new(budgets: { [string]: Budget }, clock: () -> number): Limiter
	return setmetatable({ _budgets = budgets, _clock = clock, _hits = {} }, RateLimit)
end

-- True when the call fits the budget (and is counted). A remote with no budget is refused: fail closed.
function RateLimit.allow(self: Limiter, player: Key, remote: string): boolean
	local budget = self._budgets[remote]
	if budget == nil then
		return false
	end
	local now = self._clock()
	local perPlayer = self._hits[player]
	if perPlayer == nil then
		perPlayer = {}
		self._hits[player] = perPlayer
	end
	local hits = perPlayer[remote]
	if hits == nil then
		hits = {}
		perPlayer[remote] = hits
	end
	-- Drop the hits that left the window (hits are in time order).
	local keepFrom = 1
	while keepFrom <= #hits and now - hits[keepFrom] >= budget.window do
		keepFrom += 1
	end
	if keepFrom > 1 then
		table.move(hits, keepFrom, #hits, 1)
		for i = #hits - keepFrom + 2, #hits do
			hits[i] = nil
		end
	end
	if #hits >= budget.calls then
		return false
	end
	table.insert(hits, now)
	return true
end

function RateLimit.forget(self: Limiter, player: Key)
	self._hits[player] = nil
end

function RateLimit.tracked(self: Limiter): number
	local n = 0
	for _ in self._hits do
		n += 1
	end
	return n
end

return RateLimit
