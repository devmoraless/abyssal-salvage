--!strict
-- The Ghost Merchant rules (AS-019): when he is on the dock, how much is left, what a purchase checks and charges. Pure:
-- the clock is a hand-moved fake, the profile a plain table, so none of it needs Studio.
local Merchant = require("../src/shared/Merchant")
local EventsConfig = require("../src/shared/Config/EventsConfig")

local HOUR = 60 * 60
local TEN_MINUTES = 10 * 60

-- A clock the test moves by hand.
local function newClock(start: number): (() -> number, (number) -> ())
	local now = start
	return function()
		return now
	end, function(to: number)
		now = to
	end
end

-- Small made-up numbers, so a test can sell out the stock in a few purchases.
local config = {
	durationSeconds = TEN_MINUTES,
	everySeconds = HOUR,
	items = {
		AbyssalLure = { price = 100, stock = 2 },
		VoidLure = { price = 1000, stock = 1 },
	},
}

local function profile(coins: number): any
	return { coins = coins }
end

return {
	appears_for_10_minutes_each_hour = function()
		local clock, set = newClock(5 * HOUR)
		local merchant = Merchant.new(clock, config)
		assert(merchant:isOpen() == true, "he is on the dock at the start of the hour")
		local state = merchant:state()
		assert(
			state.merchant ~= nil and state.merchant.endsAt == 5 * HOUR + TEN_MINUTES,
			"clients learn when he leaves (10 minutes after the hour)"
		)

		set(5 * HOUR + TEN_MINUTES - 1)
		assert(merchant:isOpen() == true, "still there on the last second")
		set(5 * HOUR + TEN_MINUTES)
		assert(merchant:isOpen() == false, "gone after 10 minutes")
		assert(next(merchant:state()) == nil, "and there is nothing to tell the clients while he is away")
		set(6 * HOUR - 1)
		assert(merchant:isOpen() == false, "away for the rest of the hour")
		assert(merchant:nextChangeAt() == 6 * HOUR, "he comes back on the next hour")
		set(6 * HOUR)
		assert(merchant:isOpen() == true, "back on the next hour")
		local again = merchant:state()
		assert(again.merchant ~= nil and again.merchant.endsAt == 6 * HOUR + TEN_MINUTES, "for another 10 minutes")

		-- The timer asks `step`: true exactly when what clients were told is no longer right.
		local c2, set2 = newClock(HOUR + 30)
		local timed = Merchant.new(c2, config)
		assert(timed:step() == true, "first look: he is here, tell the clients")
		assert(timed:step() == false, "nothing changed since")
		set2(HOUR + TEN_MINUTES)
		assert(timed:step() == true, "he left: tell the clients")
		assert(timed:step() == false, "and again nothing")
		assert(timed:nextChangeAt() == 2 * HOUR, "the timer sleeps until the next hour")
		set2(2 * HOUR)
		assert(timed:step() == true, "he is back")

		-- The real config says the same thing.
		assert(EventsConfig.merchant.durationSeconds == TEN_MINUTES and EventsConfig.merchant.everySeconds == HOUR)

		-- A clock that is not a number never opens the shop.
		local broken = Merchant.new(function(): number
			return 0 / 0
		end, config)
		assert(broken:isOpen() == false and next(broken:state()) == nil, "a broken clock leaves him away")
		local ok, result = pcall(function()
			return broken:buy(profile(10000), "AbyssalLure")
		end)
		assert(ok and result.ok == false, "and a purchase is refused without throwing")
	end,

	stock_runs_out_for_the_whole_server = function()
		local clock, set = newClock(3 * HOUR + 60)
		local merchant = Merchant.new(clock, config)
		local state = merchant:state()
		assert(
			state.merchant ~= nil and state.merchant.stock.AbyssalLure == 2 and state.merchant.stock.VoidLure == 1,
			"the visit starts with the stock from the config, even for a server that opened mid-visit"
		)

		local ana, beto = profile(1000), profile(1000)
		local first = merchant:buy(ana, "AbyssalLure")
		assert(first.ok == true and first.ok and first.left == 1, "the first one is sold, one left")
		local second = merchant:buy(beto, "AbyssalLure")
		assert(second.ok == true and second.ok and second.left == 0, "another player buys the last one")
		local third = merchant:buy(profile(1000), "AbyssalLure")
		assert(third.ok == false and third.reason == "sold_out", "the next player finds it sold out")
		assert(merchant:stockOf("AbyssalLure") == 0, "stock is the server's, not each player's")
		local told = merchant:state()
		assert(
			told.merchant ~= nil and told.merchant.stock.AbyssalLure == 0 and told.merchant.stock.VoidLure == 1,
			"everyone is told it is sold out, and only that item"
		)
		assert(ana.coins == 900 and beto.coins == 900, "each buyer paid once")

		-- Sold out hides nothing else, and the next visit restocks.
		set(4 * HOUR)
		local next = merchant:state()
		assert(
			next.merchant ~= nil and next.merchant.stock.AbyssalLure == 2 and next.merchant.stock.VoidLure == 1,
			"the next visit has a fresh stock"
		)
		assert(merchant:buy(profile(500), "AbyssalLure").ok == true, "and it can be bought again")
	end,

	buying_needs_coins_and_stock = function()
		local clock, set = newClock(2 * HOUR)
		local merchant = Merchant.new(clock, config)

		-- Not enough coins: nothing changes anywhere.
		local poor = profile(99)
		local refused = merchant:buy(poor, "AbyssalLure")
		assert(refused.ok == false and refused.reason == "not_enough_coins", "99 coins do not buy a 100 coin lure")
		assert(poor.coins == 99 and merchant:stockOf("AbyssalLure") == 2, "no coins taken and no stock taken")

		-- Exactly enough: the profile is charged once, the stock goes down once.
		local exact = profile(100)
		local bought = merchant:buy(exact, "AbyssalLure")
		assert(bought.ok == true and bought.ok and bought.paid == 100 and bought.itemId == "AbyssalLure", "bought")
		assert(exact.coins == 0 and merchant:stockOf("AbyssalLure") == 1, "charged once, one fewer in stock")

		-- Something that is not an item of the shop, or not even a string.
		local rich = profile(5000)
		for _, bad in { "Harpoon_5", "", "abyssallure", 7, true, {}, 0 / 0 } do
			local result = merchant:buy(rich, bad :: any)
			assert(result.ok == false and result.reason == "unknown_item", tostring(bad) .. " is not for sale")
		end
		assert(rich.coins == 5000, "and costs nothing")

		-- A profile that is not a profile.
		for _, bad in { "x", 5, { coins = "many" }, { coins = 0 / 0 }, { coins = math.huge } } do
			local result = merchant:buy(bad :: any, "AbyssalLure")
			assert(result.ok == false and result.reason == "corrupt_profile", "a corrupt profile is refused")
		end
		assert(merchant:stockOf("AbyssalLure") == 1, "and takes no stock")

		-- Sold out comes before the coins are looked at, and is told apart from being poor.
		assert(merchant:buy(profile(1000), "VoidLure").ok == true, "the only VoidLure goes")
		local late = profile(0)
		local out = merchant:buy(late, "VoidLure")
		assert(
			out.ok == false and out.reason == "sold_out",
			"sold out wins over not enough coins, got " .. tostring(out.ok)
		)

		-- Out of the visit nothing can be bought, however rich.
		set(2 * HOUR + TEN_MINUTES)
		local closed = merchant:buy(profile(100000), "AbyssalLure")
		assert(closed.ok == false and closed.reason == "closed", "he has left")
		assert(merchant:stockOf("AbyssalLure") == 0, "and there is nothing in stock while he is away")
	end,

	the_shop_list_is_the_config_sorted_by_price = function()
		local list = Merchant.items(config)
		assert(#list == 2 and list[1].id == "AbyssalLure" and list[2].id == "VoidLure", "cheapest first")
		assert(list[1].price == 100 and list[1].stock == 2, "with its price and stock")
		-- The real config sells at least one bait, every price and stock a positive whole number.
		local real = Merchant.items()
		assert(#real >= 1, "the shop sells something")
		for _, item in real do
			assert(item.price > 0 and item.price % 1 == 0, item.id .. " has a whole positive price")
			assert(item.stock > 0 and item.stock % 1 == 0, item.id .. " has a whole positive stock")
		end
	end,

	-- The words the player reads (Spanish, plain text): a name for every item the config sells, a message for each
	-- refusal the player can act on, and the time he has left as m:ss.
	every_item_has_a_name_and_every_refusal_a_message = function()
		for _, item in Merchant.items() do
			local name = Merchant.displayName(item.id)
			assert(name ~= item.id and #name > 3, item.id .. " has a Spanish display name, not just its id")
		end
		assert(Merchant.displayName("NotAnItem") == "NotAnItem", "an unknown id is shown as it is, never an error")
		assert(Merchant.displayName(7 :: any) == "?", "and a non-string as a question mark")

		for _, reason in { "closed", "sold_out", "not_enough_coins" } do
			local notice = Merchant.refusalNotice(reason, "AbyssalLure")
			assert(notice ~= nil and notice.tone == "warning", reason .. " tells the player in the warning tone")
			assert(#notice.text < 160 and string.find(notice.text, "%c") == nil, reason .. " is short plain text")
		end
		local poor = Merchant.refusalNotice("not_enough_coins", "AbyssalLure")
		assert(poor ~= nil and string.find(poor.text, "800", 1, true) ~= nil, "the message names the price")
		for _, reason in { "unknown_item", "corrupt_profile", "unavailable", "stub", 5 :: any } do
			assert(
				Merchant.refusalNotice(reason, "AbyssalLure") == nil,
				tostring(reason) .. " is not the player's to fix"
			)
		end
		local done = Merchant.purchaseNotice("AbyssalLure", 800)
		assert(string.find(done.text, "Cebo Abisal", 1, true) ~= nil and done.tone == "success", "a purchase says what")

		assert(Merchant.formatRemaining(600) == "10:00", "ten minutes")
		assert(Merchant.formatRemaining(599.2) == "10:00", "rounded up, so it never shows 0:00 while he is still here")
		assert(Merchant.formatRemaining(61) == "1:01", "a minute and a second")
		assert(Merchant.formatRemaining(9) == "0:09", "seconds are padded")
		assert(Merchant.formatRemaining(0) == "0:00" and Merchant.formatRemaining(-5) == "0:00", "never negative")
		assert(
			Merchant.formatRemaining(0 / 0) == "0:00" and Merchant.formatRemaining("x" :: any) == "0:00",
			"nor a number that is not one"
		)
	end,
}
