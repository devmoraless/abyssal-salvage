--!strict
local RateLimit = require("../src/shared/RateLimit")

local function fakeClock()
	local t = 0
	return function(): number
		return t
	end, function(dt: number)
		t += dt
	end
end

return {
	rate_limit_blocks_the_call_over_the_budget = function()
		local now = fakeClock()
		local limiter = RateLimit.new({ RequestCast = { calls = 3, window = 1 } }, now)
		for i = 1, 3 do
			assert(limiter:allow(101, "RequestCast"), "call " .. i .. " is inside the budget")
		end
		assert(not limiter:allow(101, "RequestCast"), "the 4th call in the window must be refused")
		assert(limiter:allow(202, "RequestCast"), "another player has their own budget")
	end,

	rate_limit_resets_after_the_window = function()
		local now, advance = fakeClock()
		local limiter = RateLimit.new({ SellAll = { calls = 2, window = 5 } }, now)
		assert(limiter:allow(1, "SellAll") and limiter:allow(1, "SellAll"), "budget used")
		assert(not limiter:allow(1, "SellAll"), "over budget")
		advance(4.9)
		assert(not limiter:allow(1, "SellAll"), "still inside the window")
		advance(0.2)
		assert(limiter:allow(1, "SellAll"), "the window passed: the budget is back")
	end,

	rate_limit_forgets_a_player_who_left = function()
		local now = fakeClock()
		local limiter = RateLimit.new({ RequestCast = { calls = 1, window = 60 } }, now)
		limiter:allow(1, "RequestCast")
		limiter:allow(2, "RequestCast")
		assert(limiter:tracked() == 2, "two players tracked")
		limiter:forget(1)
		assert(limiter:tracked() == 1, "a player who left must not stay in memory")
		assert(limiter:allow(1, "RequestCast"), "a returning player starts with a fresh budget")
	end,

	rate_limit_is_per_remote_and_refuses_unknown_remotes = function()
		local now = fakeClock()
		local limiter = RateLimit.new({ A = { calls = 1, window = 10 }, B = { calls = 1, window = 10 } }, now)
		assert(limiter:allow(1, "A"), "A first call")
		assert(limiter:allow(1, "B"), "B has its own budget")
		assert(not limiter:allow(1, "A"), "A is spent")
		assert(not limiter:allow(1, "Nope"), "a remote with no budget is refused (fail closed)")
	end,

	rate_limit_slides_instead_of_allowing_a_burst_at_the_boundary = function()
		local now, advance = fakeClock()
		local limiter = RateLimit.new({ X = { calls = 2, window = 10 } }, now)
		advance(9)
		assert(limiter:allow(1, "X") and limiter:allow(1, "X"), "two calls late in the window")
		advance(2) -- 11s since t=0, but both calls are only 2s old
		assert(not limiter:allow(1, "X"), "no double burst across a fixed-window boundary")
	end,
}
