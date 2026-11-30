--!strict
local Streak = require("../src/shared/Streak")
local EconomyConfig = require("../src/shared/Config/EconomyConfig")

local DAY = 86400
local REWARDS = EconomyConfig.streakRewards

-- A moment inside UTC day number `day` (days since 1970-01-01), `seconds` after its midnight.
local function at(day: number, seconds: number?): number
	return day * DAY + (seconds or 0)
end

local function profile(day: number, lastUtcDay: number, coins: number?): any
	return { coins = coins or 0, streak = { day = day, lastUtcDay = lastUtcDay } }
end

local BASE = 20000

return {
	next_utc_day_advances_the_streak = function()
		local p = profile(2, BASE)
		-- The next UTC day, even one second after midnight, offers day 3.
		local status = Streak.status(p.streak, at(BASE + 1, 1))
		assert(
			status.canClaim == true and status.nextDay == 3,
			"the next day offers day 3, got " .. tostring(status.nextDay)
		)
		local result = Streak.claim(p, at(BASE + 1, 1))
		assert(result.ok == true and result.day == 3, "the claim goes to day 3")
		assert(p.streak.day == 3 and p.streak.lastUtcDay == BASE + 1, "and the profile remembers it")
		assert(p.coins == REWARDS[3] and result.reward == REWARDS[3], "and pays day 3's reward")
		-- The very first claim ever starts at day 1.
		local fresh = profile(0, 0)
		local first = Streak.claim(fresh, at(BASE, 5))
		assert(first.ok == true and first.day == 1 and fresh.coins == REWARDS[1], "a new player starts at day 1")
	end,

	missed_day_resets_to_one = function()
		local p = profile(5, BASE)
		-- Skipping one whole UTC day breaks the streak.
		local status = Streak.status(p.streak, at(BASE + 2))
		assert(status.canClaim == true and status.nextDay == 1, "a missed day offers day 1 again")
		local result = Streak.claim(p, at(BASE + 2, 100))
		assert(result.ok == true and result.day == 1, "the claim restarts at day 1")
		assert(p.streak.day == 1 and p.coins == REWARDS[1], "with day 1's reward, not day 6's")
		-- Many days away is the same.
		local old = profile(6, BASE - 400)
		assert(Streak.claim(old, at(BASE)).day == 1, "a long absence restarts at day 1")
		-- 23 hours later but still the next UTC day counts as consecutive; the day number is what matters.
		local late = profile(1, BASE)
		assert(Streak.claim(late, at(BASE + 1, DAY - 1)).day == 2, "the last second of the next day still counts")
	end,

	day_seven_wraps_to_one = function()
		local p = profile(7, BASE)
		local status = Streak.status(p.streak, at(BASE + 1))
		assert(status.canClaim == true and status.nextDay == 1, "after day 7 the cycle starts again at 1")
		local result = Streak.claim(p, at(BASE + 1))
		assert(result.ok == true and result.day == 1 and p.streak.day == 1, "the claim wraps to day 1")
		assert(p.coins == REWARDS[1], "and pays day 1's reward")
		-- Walk a whole week: 1..7 in order.
		local walker = profile(0, 0)
		for expected = 1, 7 do
			local r = Streak.claim(walker, at(BASE + expected))
			assert(r.ok == true and r.day == expected, "day " .. expected .. " in order")
		end
		local total = 0
		for i = 1, 7 do
			total += REWARDS[i]
		end
		assert(walker.coins == total, "a full week pays the 7 rewards, got " .. walker.coins)
	end,

	same_day_claims_once = function()
		local p = profile(0, 0)
		local first = Streak.claim(p, at(BASE, 10))
		assert(first.ok == true, "the first claim of the day works")
		local coins = p.coins
		for _, seconds in { 10, 11, 3600, DAY - 1 } do
			local again = Streak.claim(p, at(BASE, seconds))
			assert(
				again.ok == false and again.reason == "already_claimed",
				"claiming again at +" .. seconds .. " s is refused"
			)
		end
		assert(p.coins == coins and p.streak.day == 1, "and nothing changed")
		local status = Streak.status(p.streak, at(BASE, 500))
		assert(status.canClaim == false, "the status says there is nothing to claim today")
	end,

	a_bad_clock_or_a_future_day_never_pays = function()
		local p = profile(2, BASE)
		for _, bad in { 0 / 0, math.huge, -math.huge, "now" :: any } do
			local r = Streak.claim(p, bad)
			assert(r.ok == false, "an unusable clock (" .. tostring(bad) .. ") cannot claim")
		end
		assert(p.coins == 0 and p.streak.day == 2, "and nothing changed")
		-- A last claim that is in the future (a clock that went backwards) is refused, not paid again.
		local future = profile(3, BASE + 5)
		local r = Streak.claim(future, at(BASE))
		assert(r.ok == false and future.coins == 0, "a streak dated in the future cannot claim")
	end,

	a_corrupt_profile_never_pays_or_throws = function()
		for _, bad in { 5 :: any, "x" :: any, {} :: any } do
			assert(Streak.claim(bad, at(BASE)).ok == false, "not a profile")
		end
		for _, streak in
			{
				{ day = 9, lastUtcDay = BASE - 1 },
				{ day = 1.5, lastUtcDay = BASE - 1 },
				{ day = -1, lastUtcDay = 0 },
				{ day = 1, lastUtcDay = 0 / 0 },
			}
		do
			local p = { coins = 0, streak = streak }
			assert(
				Streak.claim(p :: any, at(BASE)).ok == false,
				"a corrupt streak (" .. tostring(streak.day) .. ") is refused"
			)
			assert(p.coins == 0, "and pays nothing")
		end
		local nan = { coins = 0 / 0, streak = { day = 1, lastUtcDay = BASE - 1 } }
		assert(Streak.claim(nan :: any, at(BASE)).ok == false, "a NaN balance is refused")
		assert(Streak.claim({ coins = 0 } :: any, at(BASE)).ok == false, "a profile without a streak is refused")
	end,

	the_rewards_are_the_seven_config_values_and_all_positive = function()
		assert(#REWARDS == 7, "seven days")
		for day = 1, 7 do
			assert(type(REWARDS[day]) == "number" and REWARDS[day] > 0, "day " .. day .. " pays a positive number")
			assert(day == 1 or REWARDS[day] >= REWARDS[day - 1], "the rewards grow (GDD: increasing rewards)")
		end
	end,

	the_view_lists_seven_rows_with_the_hero_reward = function()
		-- Claimable today at day 3: days 1-2 claimed, day 3 is today, 4-7 upcoming.
		local p = profile(2, BASE)
		local view = Streak.view(p.streak, at(BASE + 1))
		assert(view.canClaim == true and view.nextDay == 3 and view.reward == REWARDS[3], "the hero is today's reward")
		assert(#view.rows == 7, "seven rows")
		local expected = { "claimed", "claimed", "today", "upcoming", "upcoming", "upcoming", "upcoming" }
		for i = 1, 7 do
			assert(
				view.rows[i].day == i and view.rows[i].reward == REWARDS[i],
				"row " .. i .. " has its day and reward"
			)
			assert(
				view.rows[i].state == expected[i],
				"row " .. i .. " is " .. expected[i] .. ", got " .. view.rows[i].state
			)
		end
		-- Already claimed today at day 3: 1-3 claimed, none is today, and the hero is tomorrow's reward.
		local done = profile(3, BASE)
		local after = Streak.view(done.streak, at(BASE, 50))
		assert(
			after.canClaim == false and after.nextDay == 4 and after.reward == REWARDS[4],
			"come back tomorrow for day 4"
		)
		for i = 1, 7 do
			assert(after.rows[i].state ~= "today", "no row is today once claimed")
		end
		assert(after.rows[3].state == "claimed" and after.rows[4].state == "upcoming", "claimed up to day 3")
		-- After a missed day the view shows a fresh week starting at day 1.
		local lost = Streak.view(profile(5, BASE).streak, at(BASE + 3))
		assert(
			lost.nextDay == 1 and lost.rows[1].state == "today" and lost.rows[2].state == "upcoming",
			"a missed day shows day 1"
		)
		-- A corrupt streak gives a safe view, not an error.
		local safe = Streak.view({ day = 99, lastUtcDay = 0 / 0 } :: any, at(BASE))
		assert(#safe.rows == 7 and safe.canClaim == false, "a corrupt streak cannot claim and still draws seven rows")
	end,

	the_toasts_say_what_happened = function()
		local p = profile(2, BASE)
		local claimed = Streak.claimedNotice(Streak.claim(p, at(BASE + 1)))
		assert(claimed ~= nil and claimed.tone == "success", "a successful claim has a success toast")
		assert(string.find(claimed.text, "día 3", 1, true) ~= nil, "it names the day")
		assert(string.find(claimed.text, "$" .. REWARDS[3], 1, true) ~= nil, "and the coins")
		local again = Streak.refusalNotice(Streak.claim(p, at(BASE + 1, 5)).reason)
		assert(
			again ~= nil and again.tone == "warning" and string.find(again.text, "mañana", 1, true) ~= nil,
			"a second claim says come back tomorrow"
		)
		assert(
			Streak.refusalNotice("corrupt_profile") == nil and Streak.refusalNotice("bad_clock") == nil,
			"no toast for what the player cannot fix"
		)
		assert(
			Streak.claimedNotice({ ok = false, reason = "x" }) == nil and Streak.claimedNotice(5) == nil,
			"no success toast for a refusal"
		)
		for _, notice in { claimed, again } do
			assert(#notice.text < 160 and string.find(notice.text, "%c") == nil, "short plain text")
		end
	end,
}
