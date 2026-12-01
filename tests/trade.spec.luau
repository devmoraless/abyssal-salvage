--!strict
-- Safe trading between two players (AS-020, spec §Trading): request, accept, set offers, double confirm; any offer
-- change clears both confirmations; the swap moves both sides or neither. Pure: the clock and the profiles are fakes, so
-- every case here is a plain table and a number the test moves by hand.
local Trade = require("../src/shared/Trade")
local EconomyConfig = require("../src/shared/Config/EconomyConfig")

local ANA, BETO, CARLA = 11, 22, 33

local function newClock(start: number): (() -> number, (number) -> ())
	local now = start
	return function()
		return now
	end, function(to: number)
		now = to
	end
end

local function fish(id: string, speciesId: string, kg: number, mutationId: string?): any
	return { id = id, speciesId = speciesId, kg = kg, mutationId = mutationId or "Normal", value = 50, caughtAt = 1 }
end

local function profile(inventory: { any }, carried: string?): any
	return { coins = 100, inventory = inventory, carried = carried }
end

-- A snapshot of what an inventory holds, to prove a refused swap changed nothing (ids, order and every field).
local function dump(inventory: { any }): string
	local parts: { string } = {}
	for _, owned in inventory do
		table.insert(
			parts,
			string.format(
				"%s/%s/%s/%s/%s",
				owned.id,
				owned.speciesId,
				tostring(owned.kg),
				owned.mutationId,
				tostring(owned.value)
			)
		)
	end
	return table.concat(parts, "|")
end

local function ids(list: { any }): { string }
	local out: { string } = {}
	for _, owned in list do
		table.insert(out, owned.id)
	end
	table.sort(out)
	return out
end

-- Two players with a trade that is open (requested and accepted).
local function opened(trades: any): number
	local requested = trades:request(ANA, BETO)
	assert(requested.ok == true, "the request is accepted")
	local answered = trades:respond(BETO, requested.id, true)
	assert(answered.ok == true and answered.state == "open", "the trade is open")
	return requested.id
end

-- Ana offers a1, Beto offers b1, and both confirm: the trade is ready to swap.
local function ready(trades: any, ana: any, beto: any): number
	local id = opened(trades)
	local offerA = trades:setOffer(ANA, id, { "a1" }, ana.inventory)
	assert(offerA.ok == true, "Ana's offer is accepted")
	local offerB = trades:setOffer(BETO, id, { "b1" }, beto.inventory)
	assert(offerB.ok == true, "Beto's offer is accepted")
	local revision = offerB.revision
	assert(trades:confirm(ANA, id, revision).ok == true, "Ana confirms")
	local last = trades:confirm(BETO, id, revision)
	assert(last.ok == true and last.both == true, "Beto confirms: both have")
	return id
end

local function pair(): (any, any)
	local ana = profile({ fish("a1", "LanternFish", 8), fish("a2", "NeonRay", 40), fish("a3", "SunkenRelic", 90) })
	local beto = profile({ fish("b1", "AstralJelly", 80), fish("b2", "SpectralSquid", 200) })
	return ana, beto
end

return {
	a_request_needs_two_different_free_players_and_the_other_one_to_answer = function()
		local clock, set = newClock(1000)
		local trades = Trade.new(clock)
		assert(trades:request(ANA, ANA).ok == false, "nobody trades with themselves")
		for _, bad in { 0 / 0, math.huge, -1, 1.5, "7", true } do
			assert(trades:request(ANA, bad :: any).ok == false, tostring(bad) .. " is not a player")
			assert(trades:request(bad :: any, BETO).ok == false, tostring(bad) .. " cannot ask either")
		end
		local first = trades:request(ANA, BETO)
		assert(first.ok == true, "a request between two players")
		assert(trades:request(ANA, CARLA).ok == false and trades:request(CARLA, ANA).ok == false, "Ana is busy")
		assert(trades:request(CARLA, BETO).ok == false, "so is Beto, with a request waiting")
		-- Only the one who was asked answers; the one who asked cannot accept their own request.
		assert(trades:respond(ANA, first.id, true).ok == false, "the requester cannot accept")
		assert(trades:respond(CARLA, first.id, true).ok == false, "a third player cannot answer")
		assert(trades:respond(BETO, 999, true).ok == false, "an unknown trade")
		local declined = trades:respond(BETO, first.id, false)
		assert(declined.ok == true and declined.state == "declined", "a refusal closes it")
		assert(trades:activeOf(ANA) == nil and trades:activeOf(BETO) == nil, "both are free again")
		-- A request nobody answers expires and frees both.
		local second = trades:request(ANA, BETO)
		assert(second.ok == true, "they can ask again")
		set(1000 + Trade.REQUEST_SECONDS + 1)
		local late = trades:respond(BETO, second.id, true)
		assert(late.ok == false and late.reason == "expired", "an old request cannot be accepted")
		assert(trades:activeOf(ANA) == nil, "and it no longer holds Ana")
	end,

	changing_an_offer_clears_both_confirmations = function()
		local trades = Trade.new((newClock(1000)))
		local ana, beto = pair()
		local id = opened(trades)
		local offer = trades:setOffer(ANA, id, { "a1" }, ana.inventory)
		local both = trades:setOffer(BETO, id, { "b1" }, beto.inventory)
		assert(both.revision > offer.revision, "every offer change is a new revision")
		assert(trades:confirm(ANA, id, both.revision).ok == true, "Ana confirms what she sees")
		local viewBefore = trades:view(id, BETO)
		assert(viewBefore.theirConfirmed == true and viewBefore.myConfirmed == false, "Beto sees Ana's confirmation")

		-- Beto changes his offer after Ana confirmed: BOTH confirmations are gone.
		local changed = trades:setOffer(BETO, id, { "b1", "b2" }, beto.inventory)
		assert(changed.ok == true and changed.revision > both.revision, "a new revision")
		local viewAfter = trades:view(id, ANA)
		assert(viewAfter.myConfirmed == false and viewAfter.theirConfirmed == false, "nobody is confirmed any more")
		-- What Ana saw before is stale: confirming the old revision does nothing, so a swap cannot slip in.
		local stale = trades:confirm(ANA, id, both.revision)
		assert(stale.ok == false and stale.reason == "stale_revision", "a confirmation of an old offer is refused")
		assert(trades:confirm(BETO, id, changed.revision).ok == true, "Beto confirms the new offer")
		local last = trades:confirm(ANA, id, changed.revision)
		assert(last.ok == true and last.both == true, "only when both confirm the same offer")

		-- Even setting the very same offer again clears them (any call is a change as far as the other player knows).
		trades:setOffer(ANA, id, { "a1" }, ana.inventory)
		local again = trades:view(id, BETO)
		assert(again.myConfirmed == false and again.theirConfirmed == false, "re-sending an offer clears both")
		-- The same goes for the first player changing their own offer.
		local fresh = trades:view(id, ANA).revision
		trades:confirm(ANA, id, fresh)
		trades:confirm(BETO, id, fresh)
		trades:setOffer(ANA, id, { "a2" }, ana.inventory)
		local cleared = trades:view(id, ANA)
		assert(cleared.myConfirmed == false and cleared.theirConfirmed == false, "and by the one who offers")
	end,

	swap_needs_both_confirmations = function()
		local trades = Trade.new((newClock(1000)))
		local ana, beto = pair()
		local id = opened(trades)
		trades:setOffer(ANA, id, { "a1" }, ana.inventory)
		local offer = trades:setOffer(BETO, id, { "b1" }, beto.inventory)
		local beforeA, beforeB = dump(ana.inventory), dump(beto.inventory)
		local profiles = { [ANA] = ana, [BETO] = beto }

		local none = trades:swap(id, profiles, {})
		assert(none.ok == false and none.reason == "not_both_confirmed", "nobody confirmed")
		assert(trades:confirm(ANA, id, offer.revision).ok == true, "Ana confirms")
		local half = trades:swap(id, profiles, {})
		assert(half.ok == false and half.reason == "not_both_confirmed", "only one confirmed")
		assert(dump(ana.inventory) == beforeA and dump(beto.inventory) == beforeB, "nothing moved")
		assert(trades:view(id, ANA) ~= nil, "and the trade is still open")

		-- A trade where nobody offers anything cannot be confirmed.
		local empty = Trade.new((newClock(1000)))
		local emptyId = opened(empty)
		local view = empty:view(emptyId, ANA)
		local nothing = empty:confirm(ANA, emptyId, view.revision)
		assert(nothing.ok == false and nothing.reason == "empty_trade", "there is nothing to trade")

		-- Confirming is not allowed outside an open trade, or by someone who is not in it.
		assert(trades:confirm(CARLA, id, offer.revision).ok == false, "a stranger cannot confirm")
		assert(trades:confirm(BETO, 999, 1).ok == false, "an unknown trade")
		assert(trades:confirm(BETO, id, "x" :: any).ok == false, "the revision must be a number")
		local pending = Trade.new((newClock(1000)))
		local waiting = pending:request(ANA, BETO)
		assert(pending:confirm(ANA, waiting.id, 1).ok == false, "a request that is not accepted cannot be confirmed")
		assert(pending:setOffer(ANA, waiting.id, { "a1" }, ana.inventory).ok == false, "nor receive an offer")
	end,

	swap_is_all_or_nothing = function()
		local trades = Trade.new((newClock(1000)))
		local ana, beto = pair()
		local id = ready(trades, ana, beto)
		local profiles = { [ANA] = ana, [BETO] = beto }
		local a2, b2 = ana.inventory[2], beto.inventory[2]

		-- A corrupt profile on either side stops the whole swap before anything changes.
		local beforeA, beforeB = dump(ana.inventory), dump(beto.inventory)
		for _, broken in { "x", {}, { inventory = "many" }, { inventory = { "not a fish" } } } do
			local result = trades:swap(id, { [ANA] = ana, [BETO] = broken :: any }, {})
			assert(result.ok == false, "a corrupt profile for Beto is refused")
			local other = trades:swap(id, { [ANA] = broken :: any, [BETO] = beto }, {})
			assert(other.ok == false, "a corrupt profile for Ana is refused")
		end
		assert(trades:swap(id, { [ANA] = ana }, {}).ok == false, "a missing profile is refused")
		assert(dump(ana.inventory) == beforeA and dump(beto.inventory) == beforeB, "a refused swap changed nothing")

		-- The good swap: both sides move, and only those fish.
		local result = trades:swap(id, profiles, {})
		assert(result.ok == true, "the swap happens, got " .. tostring(result.reason))
		assert(
			table.concat(ids(ana.inventory), ",") == "a2,a3,b1",
			"Ana gave a1 and got b1: " .. table.concat(ids(ana.inventory), ",")
		)
		assert(
			table.concat(ids(beto.inventory), ",") == "a1,b2",
			"Beto gave b1 and got a1: " .. table.concat(ids(beto.inventory), ",")
		)
		assert(ana.inventory[2] == a2 or ana.inventory[1] == a2, "the fish Ana kept are the same objects")
		assert(beto.inventory[2] == b2 or beto.inventory[1] == b2, "and Beto's")
		assert(#ana.inventory + #beto.inventory == 5, "no fish was created or lost")
		-- The fish that moved are intact (same species, weight, mutation, price).
		for _, owned in beto.inventory do
			if owned.id == "a1" then
				assert(
					owned.speciesId == "LanternFish"
						and owned.kg == 8
						and owned.mutationId == "Normal"
						and owned.value == 50,
					"a1 is intact"
				)
			end
		end
		assert(
			table.concat(result.moved[ANA], ",") == "a1" and table.concat(result.moved[BETO], ",") == "b1",
			"the result says who gave what"
		)
		assert(trades:activeOf(ANA) == nil and trades:activeOf(BETO) == nil, "the trade is over")
		-- The same swap cannot happen twice.
		local again = trades:swap(id, profiles, {})
		assert(again.ok == false, "a finished trade cannot be swapped again")
		assert(#ana.inventory + #beto.inventory == 5, "and nothing moved the second time")

		-- A one-sided trade (a gift) is allowed.
		local gift = Trade.new((newClock(1000)))
		local giftId = opened(gift)
		local x, y = pair()
		gift:setOffer(ANA, giftId, { "a1", "a2" }, x.inventory)
		local view = gift:view(giftId, ANA)
		gift:confirm(ANA, giftId, view.revision)
		gift:confirm(BETO, giftId, view.revision)
		local given = gift:swap(giftId, { [ANA] = x, [BETO] = y }, {})
		assert(given.ok == true and #x.inventory == 1 and #y.inventory == 4, "two fish for nothing")
	end,

	trade_fails_if_a_fish_was_sold = function()
		local trades = Trade.new((newClock(1000)))
		local ana, beto = pair()
		local id = ready(trades, ana, beto)
		local profiles = { [ANA] = ana, [BETO] = beto }

		-- Ana sells a1 (it leaves her inventory) after both confirmed.
		local sold = table.remove(ana.inventory, 1)
		assert(sold.id == "a1", "a1 is gone")
		local beforeA, beforeB = dump(ana.inventory), dump(beto.inventory)
		local result = trades:swap(id, profiles, {})
		assert(
			result.ok == false and result.reason == "offer_changed",
			"the swap fails, got " .. tostring(result.reason)
		)
		assert(
			dump(ana.inventory) == beforeA and dump(beto.inventory) == beforeB,
			"nothing moved, Beto did not get a1 and Ana did not get b1"
		)
		assert(trades:activeOf(ANA) == nil and trades:activeOf(BETO) == nil, "the trade is closed, not left to retry")

		-- The same goes for Beto's fish, and for a fish whose id is still there but is another fish.
		local second = Trade.new((newClock(1000)))
		local c, d = pair()
		local readyId = ready(second, c, d)
		d.inventory[1] = fish("b1", "VoidDragon", 3500) -- same id, not the fish that was offered
		local swapped = second:swap(readyId, { [ANA] = c, [BETO] = d }, {})
		assert(
			swapped.ok == false and swapped.reason == "offer_changed",
			"a different fish under the same id is not the offered one"
		)
		assert(#c.inventory == 3 and #d.inventory == 2, "nothing moved")
	end,

	leaving_cancels_the_trade = function()
		local trades = Trade.new((newClock(1000)))
		local ana, beto = pair()
		local id = ready(trades, ana, beto)
		local left = trades:leave(ANA)
		assert(left.ok == true and left.id == id and left.other == BETO, "Ana leaving closes it and says who to tell")
		assert(trades:view(id, BETO) == nil and trades:activeOf(BETO) == nil, "Beto is free")
		local swap = trades:swap(id, { [ANA] = ana, [BETO] = beto }, {})
		assert(swap.ok == false, "a trade that was cancelled cannot be swapped")
		assert(#ana.inventory == 3 and #beto.inventory == 2, "nothing moved")
		assert(trades:leave(ANA).ok == false and trades:leave(CARLA).ok == false, "leaving with no trade is nothing")

		-- A request still waiting is cancelled too, from either side.
		local waiting = Trade.new((newClock(1000)))
		local request = waiting:request(ANA, BETO)
		local askedLeft = waiting:leave(BETO)
		assert(
			askedLeft.ok == true and askedLeft.other == ANA and askedLeft.id == request.id,
			"the one asked leaving ends the request"
		)
		assert(waiting:activeOf(ANA) == nil, "and Ana is free")

		-- Cancelling by hand is only for the people in the trade.
		local manual = Trade.new((newClock(1000)))
		local manualId = opened(manual)
		assert(manual:cancel(CARLA, manualId).ok == false, "a stranger cannot cancel")
		local cancelled = manual:cancel(BETO, manualId)
		assert(cancelled.ok == true and cancelled.other == ANA, "a participant can")
		assert(manual:cancel(BETO, manualId).ok == false, "and only once")
	end,

	an_offer_can_only_hold_fish_the_player_owns = function()
		local trades = Trade.new((newClock(1000)))
		local ana, beto = pair()
		local id = opened(trades)
		local function refused(userId: number, list: any, inventory: any, why: string)
			local result = trades:setOffer(userId, id, list, inventory)
			assert(result.ok == false, why)
		end
		refused(ANA, { "b1" }, ana.inventory, "Ana cannot offer Beto's fish")
		refused(ANA, { "a1", "a1" }, ana.inventory, "the same fish twice")
		refused(ANA, { "nope" }, ana.inventory, "a fish nobody owns")
		refused(ANA, { 7 }, ana.inventory, "an id that is not a string")
		refused(ANA, { "" }, ana.inventory, "an empty id")
		refused(ANA, "a1", ana.inventory, "a list that is a string")
		refused(ANA, { "a1" }, "not an inventory", "an inventory that is not one")
		refused(CARLA, { "a1" }, ana.inventory, "a stranger cannot make an offer")
		local tooMany: { string } = {}
		local crowd = {}
		for index = 1, Trade.MAX_OFFER + 1 do
			table.insert(tooMany, "f" .. index)
			table.insert(crowd, fish("f" .. index, "LanternFish", 5))
		end
		refused(ANA, tooMany, crowd, "more fish than an offer may hold")
		local limit: { string } = {}
		for index = 1, Trade.MAX_OFFER do
			table.insert(limit, "f" .. index)
		end
		assert(trades:setOffer(ANA, id, limit, crowd).ok == true, "exactly the limit is fine")
		assert(
			trades:setOffer(BETO, id, {}, beto.inventory).ok == true,
			"an empty offer is fine to make (a gift for the other side)"
		)
		-- A refused offer changes nothing: Ana's last good offer is still what Beto sees.
		local before = trades:view(id, BETO).theirs
		trades:setOffer(ANA, id, { "ghost" }, ana.inventory)
		assert(#trades:view(id, BETO).theirs == #before, "a refused offer leaves the old one")
	end,

	the_swap_respects_the_backpack_cap_and_infinite_storage = function()
		local cap = EconomyConfig.inventoryCap
		local function crowded(prefix: string, count: number): { any }
			local list: { any } = {}
			for index = 1, count do
				table.insert(list, fish(prefix .. index, "LanternFish", 5))
			end
			return list
		end
		-- Beto's backpack is full; he gives one fish and gets two: over the cap by one.
		local ana = profile({ fish("a1", "NeonRay", 40), fish("a2", "SunkenRelic", 90) })
		local beto = profile(crowded("b", cap))
		local trades = Trade.new((newClock(1000)))
		local id = opened(trades)
		trades:setOffer(ANA, id, { "a1", "a2" }, ana.inventory)
		local offer = trades:setOffer(BETO, id, { "b1" }, beto.inventory)
		trades:confirm(ANA, id, offer.revision)
		trades:confirm(BETO, id, offer.revision)
		local beforeA, beforeB = dump(ana.inventory), dump(beto.inventory)
		local full = trades:swap(id, { [ANA] = ana, [BETO] = beto }, {})
		assert(full.ok == false and full.reason == "inventory_full", "Beto has no room, got " .. tostring(full.reason))
		assert(dump(ana.inventory) == beforeA and dump(beto.inventory) == beforeB, "nothing moved")
		local view = trades:view(id, ANA)
		assert(
			view ~= nil and view.myConfirmed == false and view.theirConfirmed == false,
			"the trade stays open and both must confirm again"
		)

		-- With the InfiniteStorage pass the cap does not apply...
		local second = trades:view(id, ANA).revision
		trades:confirm(ANA, id, second)
		trades:confirm(BETO, id, second)
		local passed = trades:swap(id, { [ANA] = ana, [BETO] = beto }, { infinite = { [BETO] = true } })
		assert(passed.ok == true and #beto.inventory == cap + 1, "Beto with the pass can hold " .. (cap + 1))

		-- ...but the hard cap (what a profile can hold and still be saved) always does.
		local hardAna = profile({ fish("a1", "NeonRay", 40), fish("a2", "SunkenRelic", 90) })
		local hardBeto = profile(crowded("h", 5))
		local hard = Trade.new((newClock(1000)))
		local hardId = opened(hard)
		hard:setOffer(ANA, hardId, { "a1", "a2" }, hardAna.inventory)
		local hardOffer = hard:setOffer(BETO, hardId, { "h1" }, hardBeto.inventory)
		hard:confirm(ANA, hardId, hardOffer.revision)
		hard:confirm(BETO, hardId, hardOffer.revision)
		local blocked = hard:swap(
			hardId,
			{ [ANA] = hardAna, [BETO] = hardBeto },
			{ infinite = { [BETO] = true }, hardCap = 5 }
		)
		assert(
			blocked.ok == false and blocked.reason == "inventory_full",
			"even the infinite pass stops at the hard cap"
		)
	end,

	-- The words a player reads (Spanish, plain text, a toast through Notice): a message for every refusal and every way a
	-- trade can end that the player did not cause themselves and can act on.
	every_reason_a_player_can_act_on_has_a_short_message = function()
		for _, reason in
			{
				"self",
				"busy",
				"expired",
				"too_many_fish",
				"fish_not_owned",
				"inventory_full",
				"offer_changed",
				"empty_trade",
				"stale_revision",
				"declined",
				"cancelled",
				"partner_left",
				"idle",
				"done",
				"offline",
			}
		do
			local notice = Trade.notice(reason)
			assert(notice ~= nil, reason .. " has a message")
			assert(
				#notice.text > 8 and #notice.text < 120 and string.find(notice.text, "%c") == nil,
				reason .. " is short plain text"
			)
			assert(notice.tone == "warning" or notice.tone == "success", reason .. " has a tone the Theme knows")
		end
		assert(Trade.notice("done").tone == "success", "a finished trade is good news")
		assert(
			string.find(Trade.notice("too_many_fish").text, tostring(Trade.MAX_OFFER), 1, true) ~= nil,
			"the limit is named"
		)
		-- What the player did not cause and cannot fix says nothing: a bad id, a bad profile, an unknown reason.
		for _, quiet in { "bad_player", "bad_input", "bad_offer", "corrupt_profile", "unknown_trade", "stub", 5 :: any } do
			assert(Trade.notice(quiet) == nil, tostring(quiet) .. " is not for the player")
		end
	end,

	each_player_sees_their_own_side_and_nobody_else_sees_the_trade = function()
		local trades = Trade.new((newClock(1000)))
		local ana, beto = pair()
		local id = opened(trades)
		trades:setOffer(ANA, id, { "a1", "a2" }, ana.inventory)
		trades:setOffer(BETO, id, { "b1" }, beto.inventory)
		local mine, theirs = trades:view(id, ANA), trades:view(id, BETO)
		assert(mine.partner == BETO and theirs.partner == ANA, "each sees the other")
		assert(
			table.concat(ids(mine.mine), ",") == "a1,a2" and table.concat(ids(mine.theirs), ",") == "b1",
			"Ana's view"
		)
		assert(
			table.concat(ids(theirs.mine), ",") == "b1" and table.concat(ids(theirs.theirs), ",") == "a1,a2",
			"Beto's view is the mirror"
		)
		assert(mine.state == "open" and mine.revision == theirs.revision, "same state, same revision")
		assert(
			trades:view(id, CARLA) == nil and trades:view(999, ANA) == nil,
			"a stranger and an unknown trade see nothing"
		)
		-- The view is a copy: whoever receives it cannot change the trade through it.
		mine.mine[1].kg = 9999
		mine.theirs[1].speciesId = "VoidDragon"
		local fresh = trades:view(id, ANA)
		assert(fresh.mine[1].kg == 8 and fresh.theirs[1].speciesId == "AstralJelly", "the trade kept its own copy")
		-- A request that was not answered yet shows who asked and who was asked.
		local waiting = Trade.new((newClock(1000)))
		local request = waiting:request(CARLA, ANA)
		local asked, asker = waiting:view(request.id, ANA), waiting:view(request.id, CARLA)
		assert(
			asked.state == "pending" and asked.incoming == true and asker.incoming == false,
			"the one asked sees an incoming request"
		)
	end,

	a_carried_fish_that_moves_is_reported_so_its_owner_stops_carrying_it = function()
		local ana = profile({ fish("a1", "NeonRay", 40) }, "a1")
		assert(Trade.carriedLost(ana, { "a1" }) == true, "the carried fish left")
		assert(Trade.carriedLost(ana, { "a2" }) == false, "another fish left")
		assert(Trade.carriedLost(profile({}, nil), { "a1" }) == false, "nothing carried")
		assert(
			Trade.carriedLost("x" :: any, { "a1" }) == false and Trade.carriedLost(ana, "x" :: any) == false,
			"bad input is false"
		)
		-- And the swap tells the service exactly which fish each side gave.
		local trades = Trade.new((newClock(1000)))
		local beto = profile({ fish("b1", "AstralJelly", 80) })
		local id = ready(trades, ana, beto)
		local result = trades:swap(id, { [ANA] = ana, [BETO] = beto }, {})
		assert(
			result.ok == true and Trade.carriedLost(ana, result.moved[ANA]) == true,
			"Ana's carried fish was among those she gave"
		)
	end,

	totals_count_the_fish_and_add_their_value = function()
		local list = { fish("a1", "NeonRay", 40), fish("a2", "AstralJelly", 80) }
		list[2].value = 5200
		local totals = Trade.totals(list)
		assert(totals.count == 2 and totals.value == 5250, "two fish, 50 + 5200")
		local none = Trade.totals({})
		assert(none.count == 0 and none.value == 0, "nothing offered is zero, not nil")
		local mixed = Trade.totals({ fish("a1", "NeonRay", 40), "x", { value = "9" }, false } :: any)
		assert(mixed.count == 1 and mixed.value == 50, "rows that are not fish are skipped")
		local bad = Trade.totals("x" :: any)
		assert(bad.count == 0 and bad.value == 0, "a list that is not a table is empty")
	end,

	-- The scam: the other player looks at a good offer, you swap it for a bad one in the same instant and confirm, and the
	-- Confirm button under their finger now carries the new revision. The server gives them time to read.
	a_confirm_right_after_an_offer_change_is_refused_until_it_settles = function()
		local clock, set = newClock(1000)
		local trades = Trade.new(clock, { settleSeconds = Trade.SETTLE_SECONDS })
		local ana, beto = pair()
		local id = opened(trades)
		assert(trades:setOffer(ANA, id, { "a1" }, ana.inventory).ok == true, "Ana offers a1")
		assert(trades:setOffer(BETO, id, { "b1" }, beto.inventory).ok == true, "Beto offers b1")
		set(1000 + Trade.SETTLE_SECONDS)
		-- Ana swaps her offer for another fish and confirms at once.
		local changed = trades:setOffer(ANA, id, { "a2" }, ana.inventory)
		local early = trades:confirm(ANA, id, changed.revision)
		assert(early.ok == false and early.reason == "too_soon", "nobody confirms in the instant the offer changed")
		local theirs = trades:confirm(BETO, id, changed.revision)
		assert(theirs.ok == false and theirs.reason == "too_soon", "the other player has time to read too")
		assert(trades:view(id, BETO).myConfirmed == false, "a refused confirmation does not count")
		set(1000 + Trade.SETTLE_SECONDS + Trade.SETTLE_SECONDS - 1)
		assert(trades:confirm(BETO, id, changed.revision).reason == "too_soon", "still inside the wait")
		set(1000 + 2 * Trade.SETTLE_SECONDS)
		assert(trades:confirm(BETO, id, changed.revision).ok == true, "after the wait a confirmation counts")
		-- A machine built without the wait (the default) keeps confirming at once: the rule is the service's choice.
		local plain = Trade.new((newClock(1000)))
		local plainId = opened(plain)
		local offer = plain:setOffer(ANA, plainId, { "a1" }, ana.inventory)
		assert(plain:confirm(ANA, plainId, offer.revision).ok == true, "no wait configured, no wait enforced")
	end,

	the_view_says_how_many_seconds_are_left_before_a_confirmation_counts = function()
		local clock, set = newClock(1000)
		local trades = Trade.new(clock, { settleSeconds = 3 })
		local ana = pair()
		local id = opened(trades)
		assert(trades:view(id, ANA).settle == 0, "nothing offered yet, nothing to wait for")
		trades:setOffer(ANA, id, { "a1" }, ana.inventory)
		assert(trades:view(id, BETO).settle == 3, "three seconds from the change")
		set(1001.5)
		assert(trades:view(id, BETO).settle == 2, "a part of a second still counts as one more (1.5 left rounds up)")
		set(1004)
		assert(trades:view(id, ANA).settle == 0, "the wait is over")
	end,

	the_player_who_gave_more_is_saved_first_so_a_crash_cannot_duplicate_a_fish = function()
		local function offer(value: number): { any }
			local row = fish("x", "NeonRay", 40)
			row.value = value
			return { row }
		end
		local order = Trade.saveOrder(ANA, BETO, offer(100), offer(5200))
		assert(order[1] == BETO and order[2] == ANA, "Beto gave the most: he is saved first")
		order = Trade.saveOrder(ANA, BETO, offer(5200), offer(100))
		assert(order[1] == ANA and order[2] == BETO, "Ana gave the most: she is saved first")
		order = Trade.saveOrder(ANA, BETO, {}, offer(100))
		assert(order[1] == BETO, "a gift: the giver is saved first, not the one who confirmed last")
		order = Trade.saveOrder(ANA, BETO, offer(70), offer(70))
		assert(order[1] == ANA and order[2] == BETO, "a tie keeps the asker first")
	end,

	the_wait_before_confirming_has_a_message_for_the_player = function()
		local notice = Trade.notice("too_soon")
		assert(notice ~= nil and notice.tone == "warning" and #notice.text > 0, "too_soon explains itself")
	end,

	idle_and_unanswered_trades_expire = function()
		local clock, set = newClock(1000)
		local trades = Trade.new(clock)
		local ana, beto = pair()
		local id = opened(trades)
		trades:setOffer(ANA, id, { "a1" }, ana.inventory)
		-- Any action counts as activity: an active trade does not expire.
		set(1000 + Trade.IDLE_SECONDS - 10)
		trades:setOffer(BETO, id, { "b1" }, beto.inventory)
		set(1000 + Trade.IDLE_SECONDS + 5)
		assert(#trades:expire() == 0 and trades:activeOf(ANA) == id, "still active")
		set(1000 + 2 * Trade.IDLE_SECONDS + 100)
		local closed = trades:expire()
		assert(
			#closed == 1 and closed[1].id == id and closed[1].reason == "idle",
			"an idle trade is closed and reported"
		)
		local users = closed[1].users
		assert(table.find(users, ANA) ~= nil and table.find(users, BETO) ~= nil, "with both players to tell")
		assert(trades:activeOf(ANA) == nil and trades:activeOf(BETO) == nil, "and both are free")
		-- A request nobody answered is reported as expired.
		local request = trades:request(CARLA, ANA)
		set(2000 + 3 * Trade.IDLE_SECONDS)
		local expired = trades:expire()
		assert(
			#expired == 1 and expired[1].id == request.id and expired[1].reason == "expired",
			"an unanswered request expires"
		)
	end,
}
