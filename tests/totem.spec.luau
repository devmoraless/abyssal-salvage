--!strict
local Totem = require("../src/shared/Totem")
local EventsConfig = require("../src/shared/Config/EventsConfig")

local DURATION = EventsConfig.totem.durationSeconds

-- A clock the test moves by hand.
local function newClock(start: number): (() -> number, (number) -> ())
	local now = start
	return function()
		return now
	end, function(to: number)
		now = to
	end
end

local function profile(coins: number): any
	return { coins = coins }
end

return {
	activation_buffs_everyone_for_15_minutes = function()
		local clock, set = newClock(1000)
		local totem = Totem.new(clock)
		assert(totem:isActive() == false, "no buff before anyone activates")
		local none = totem:bonuses()
		assert(none.luck == 0 and none.biteSpeed == 0, "and no bonus")
		assert(next(totem:state()) == nil, "and nothing to tell the clients")

		local endsAt = totem:activate("Ana")
		assert(endsAt == 1000 + DURATION and DURATION == 15 * 60, "one activation lasts 15 minutes")
		assert(totem:isActive() == true, "the buff is on")
		local bonus = totem:bonuses()
		assert(bonus.luck == 0.25 and bonus.biteSpeed == 0.15, "+25 % luck and +15 % bite speed")
		local state = totem:state()
		assert(
			state.totem ~= nil and state.totem.endsAt == endsAt and state.totem.by == "Ana",
			"clients learn when and who"
		)

		set(1000 + DURATION - 1)
		assert(totem:isActive() == true, "still on one second before the end")
		set(1000 + DURATION)
		assert(totem:isActive() == false, "off at the end")
		assert(totem:bonuses().luck == 0, "the bonus goes with it")
		assert(next(totem:state()) == nil, "and the clients are told it is over")
	end,

	second_activation_extends_the_buff = function()
		local clock, set = newClock(0)
		local totem = Totem.new(clock)
		totem:activate("Ana")
		set(300)
		local endsAt = totem:activate("Beto")
		assert(endsAt == DURATION * 2, "a second activation adds one duration to the running buff, got " .. endsAt)
		assert(totem:state().totem.by == "Beto", "the latest benefactor is the one announced")
		set(DURATION + 100)
		assert(totem:isActive() == true, "the first fifteen minutes are over but the buff is still on")
		set(DURATION * 2)
		assert(totem:isActive() == false, "it ends when the extended time is over")
		-- After it ended, a new activation starts a fresh one from now.
		local fresh = totem:activate("Cata")
		assert(fresh == DURATION * 2 + DURATION, "a new buff starts from the current time, got " .. fresh)
	end,

	refuses_activation_without_enough_coins = function()
		local clock = newClock(0)
		local totem = Totem.new(clock)
		local price = Totem.coinPrice()
		assert(price > 0 and price == price and price < math.huge, "the price is a real number")
		local poor = profile(price - 1)
		local refused = totem:buy(poor, "Ana")
		assert(refused.ok == false and refused.reason == "not_enough_coins", "one coin short is refused")
		assert(poor.coins == price - 1, "and nothing is charged")
		assert(totem:isActive() == false, "and nothing is buffed")

		local exact = profile(price)
		local paid = totem:buy(exact, "Ana")
		assert(paid.ok == true and paid.paid == price, "exactly the price is enough")
		assert(exact.coins == 0, "it charged once, got " .. exact.coins)
		assert(totem:isActive() == true, "and the buff is on")

		local rich = profile(price * 3)
		totem:buy(rich, "Beto")
		assert(rich.coins == price * 2, "every activation charges once and no more")
	end,

	a_bad_profile_or_name_never_charges_or_throws = function()
		local clock = newClock(0)
		local totem = Totem.new(clock)
		for _, bad in { 0 / 0, math.huge, -5, "100" :: any } do
			local p = profile(0)
			p.coins = bad
			local result = totem:buy(p, "Ana")
			assert(result.ok == false, "a corrupt balance (" .. tostring(bad) .. ") cannot buy the totem")
		end
		assert(totem:buy(5 :: any, "Ana").ok == false, "not a profile")
		assert(totem:buy(profile(1e9), 5 :: any).ok == false, "not a name")
		assert(totem:isActive() == false, "nothing was activated")
		-- The announced name is plain text, capped, never empty.
		local long = Totem.cleanName(string.rep("x", 200))
		assert(#long <= Totem.MAX_NAME_LENGTH and #long > 0, "a long name is capped")
		assert(Totem.cleanName("") == nil and Totem.cleanName(5 :: any) == nil, "no name, no activation")
	end,

	an_unusable_clock_never_activates_a_buff = function()
		local totem = Totem.new(function()
			return 0 / 0
		end)
		assert(totem:activate("Ana") == nil, "a NaN clock cannot start a buff")
		assert(totem:isActive() == false, "and nothing is on")
		local broken = Totem.new(function()
			error("no clock")
		end)
		assert(broken:isActive() == false and broken:activate("Ana") == nil, "a clock that throws is not a buff either")
	end,

	the_product_activation_charges_no_coins_and_extends = function()
		local clock = newClock(0)
		local totem = Totem.new(clock)
		local first = totem:activate("Ana")
		local second = totem:activate("Ana")
		assert(first == DURATION and second == DURATION * 2, "a paid product extends exactly like a coin activation")
	end,

	the_announced_name_has_no_control_characters_or_markup = function()
		assert(Totem.cleanName("Ana\nBeto") == "AnaBeto", "a newline is dropped")
		assert(Totem.cleanName("<b>Ana</b>") == "bAna/b", "markup characters are dropped, the text stays")
		assert(Totem.cleanName("A&B") == "AB", "an ampersand is dropped")
		assert(Totem.cleanName("\0\1\2") == nil, "a name made only of control characters is no name")
		assert(Totem.cleanName("  Ana  ") == "Ana", "padding is trimmed")
		assert(Totem.cleanName("Ana\27[31m") == "Ana[31m", "an escape character is dropped")
		local clock = newClock(0)
		local totem = Totem.new(clock)
		assert(totem:activate("<>\n") == nil, "an activation with an unusable name does nothing")
		assert(totem:isActive() == false, "and nothing is on")
	end,

	the_buff_never_holds_more_than_one_hour = function()
		local clock, set = newClock(0)
		local totem = Totem.new(clock)
		assert(
			Totem.MAX_BUFF_SECONDS == 3600 and DURATION == 900,
			"the limit is one hour, one activation is 15 minutes"
		)
		for i = 1, 4 do
			assert(totem:activate("Ana") == DURATION * i, "activation " .. i .. " adds a full 15 minutes")
		end
		local full = totem:state().totem.endsAt
		assert(full == 3600, "four activations fill the hour exactly, got " .. tostring(full))
		assert(totem:activate("Beto") == nil, "a fifth cannot add anything")
		assert(totem:state().totem.endsAt == full and totem:state().totem.by == "Ana", "and the buff did not change")
		set(DURATION - 1)
		assert(
			totem:activate("Beto") == nil,
			"one second short of a free 15 minutes still refuses: no partial extensions"
		)
		set(DURATION)
		assert(
			totem:activate("Beto") == 3600 + DURATION,
			"once a full 15 minutes fit, it extends again, up to the hour from now"
		)
		assert(totem:state().totem.endsAt - DURATION <= Totem.MAX_BUFF_SECONDS, "never more than an hour ahead of now")
	end,

	a_full_buff_refuses_a_coin_purchase_without_charging = function()
		local clock = newClock(0)
		local totem = Totem.new(clock)
		for _ = 1, 4 do
			totem:activate("Ana")
		end
		local rich = profile(Totem.coinPrice() * 5)
		local refused = totem:buy(rich, "Beto")
		assert(refused.ok == false and refused.reason == "buff_full", "the purchase says the buff is full")
		assert(rich.coins == Totem.coinPrice() * 5, "and takes no coins")
		assert(totem:canExtend() == false, "canExtend says no at the limit")
		local fresh = Totem.new(clock)
		assert(fresh:canExtend() == true, "and yes when nothing is running")
	end,

	the_default_price_is_300_coins = function()
		-- The default, not coinPrice(): a price added to EventsConfig later overrides it without breaking this.
		assert(Totem.DEFAULT_COIN_PRICE == 300, "the price a human asked for, got " .. Totem.DEFAULT_COIN_PRICE)
	end,

	the_price_comes_from_config_and_both_agree = function()
		assert(EventsConfig.totem.coinPrice == 300, "EventsConfig holds the price a human chose")
		assert(Totem.coinPrice() == EventsConfig.totem.coinPrice, "the rules read it from Config")
	end,

	a_refused_activation_tells_the_player_why = function()
		local broke = Totem.refusalNotice("not_enough_coins")
		assert(broke ~= nil and string.find(broke.text, "$300", 1, true) ~= nil, "the message names the price")
		assert(broke ~= nil and broke.tone == "warning", "in the warning tone")
		local full = Totem.refusalNotice("buff_full")
		assert(
			full ~= nil and string.find(full.text, "45 minutos", 1, true) ~= nil,
			"the full message says when to come back"
		)
		assert(Totem.refusalNotice("corrupt_profile") == nil, "a corrupt profile is not the player's to fix")
		assert(Totem.refusalNotice("unavailable") == nil and Totem.refusalNotice(5) == nil, "no message for the rest")
		-- The messages are plain text a toast can show: no control characters, short.
		for _, reason in { "not_enough_coins", "buff_full" } do
			local notice = Totem.refusalNotice(reason)
			assert(
				notice ~= nil and #notice.text < 160 and string.find(notice.text, "%c") == nil,
				reason .. " text is short plain text"
			)
		end
	end,

	-- AS-042: the product is paid, the buff is on, and only then is everyone told. If telling throws (a remote, a chat
	-- filter), the activation must stand and the caller must still hear "extended", or ProcessReceipt answers
	-- NotProcessedYet and Roblox's retry grants a second 15 minutes for one payment.
	an_announcement_that_fails_does_not_undo_or_repeat_the_activation = function()
		local clock = newClock(1000)
		local totem = Totem.new(clock)
		local told: { string } = {}
		local warnings: { string } = {}
		local function warn(message: string)
			table.insert(warnings, message)
		end

		local endsAt = totem:activateThenTell("  Ana<b> ", function(name: string)
			table.insert(told, name)
			error("announcement down")
		end, warn)
		assert(endsAt == 1000 + DURATION, "the caller still gets when it ends, got " .. tostring(endsAt))
		assert(totem:isActive() == true, "the buff stays on")
		local state = totem:state()
		assert(
			state.totem ~= nil and state.totem.endsAt == 1000 + DURATION and state.totem.by == "Anab",
			"one duration and the cleaned benefactor, not two durations"
		)
		assert(#told == 1 and told[1] == "Anab", "the announcement was tried once, with the cleaned name")
		assert(
			#warnings == 1 and string.find(warnings[1], "announcement down", 1, true) ~= nil,
			"and the failure was warned once with its reason"
		)

		-- A refused activation (an unusable name) applies nothing and announces nothing.
		local refused = totem:activateThenTell("<>", function(name: string)
			table.insert(told, name)
		end, warn)
		assert(refused == nil and #told == 1, "no activation, no announcement")

		-- A buff already at its limit refuses too: nil, not announced.
		local full = Totem.new(clock)
		for _ = 1, 4 do
			assert(full:activate("Ana") ~= nil, "the first four fit in one hour")
		end
		local announced = 0
		local overflow = full:activateThenTell("Ana", function()
			announced += 1
		end, warn)
		assert(overflow == nil and announced == 0, "a full buff is refused and nothing is announced")

		-- With no warn function given, a failing announcement still cannot throw.
		local quiet = Totem.new(clock)
		local ok, result = pcall(function()
			return quiet:activateThenTell("Beto", function()
				error("boom")
			end)
		end)
		assert(ok and result == 1000 + DURATION, "a missing warn function never makes the call throw")

		-- The coin path announces the same way: a throwing announcement is warned, never raised.
		local coinWarnings = 0
		Totem.announce(
			function()
				error("chat down")
			end,
			"Ana",
			function()
				coinWarnings += 1
			end
		)
		assert(coinWarnings == 1, "Totem.announce warns instead of throwing")
	end,
}
