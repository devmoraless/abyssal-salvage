--!strict
-- Rules of the display pedestals (spec.md, Status; GDD section 2.B): who holds which pedestal, which fish is "their
-- best trophy", what the BillboardGui says, and who is owed a tip at a given time. PedestalService is thin glue over
-- these answers and cannot be loaded by Lune.
local Pedestals = require("../src/shared/Pedestals")
local EconomyConfig = require("../src/shared/Config/EconomyConfig")
local Profile = require("../src/shared/Profile")
local RateLimit = require("../src/shared/RateLimit")
local Remotes = require("../src/shared/Remotes")

local TIP = EconomyConfig.pedestalTip.coins
local EVERY = EconomyConfig.pedestalTip.everySeconds
local ANA, BETO, CARLA = 101, 202, 303

-- A clock the test moves by hand.
local function fakeClock(): (() -> number, (seconds: number) -> ())
	local now = 1000
	return function()
		return now
	end, function(seconds: number)
		now += seconds
	end
end

local function newBoard(): (any, (seconds: number) -> ())
	local clock, advance = fakeClock()
	return Pedestals.new(clock), advance
end

local function fish(id: string, speciesId: string, kg: number, mutationId: string, value: number?): any
	return { id = id, speciesId = speciesId, kg = kg, mutationId = mutationId, value = value or 10, caughtAt = 1 }
end

-- A fake wallet with state: the tips a board hands out are added to it, the way the service pays them.
local function payInto(wallet: { [number]: number }, tips: { any })
	for _, tip in tips do
		wallet[tip.userId] = (wallet[tip.userId] or 0) + tip.coins
	end
end

return {
	has_twelve_pedestals_from_the_config = function()
		assert(Pedestals.COUNT == 12, "GDD 2.B: 12 pedestals, got " .. tostring(Pedestals.COUNT))
		assert(Pedestals.COUNT == EconomyConfig.pedestalCount, "the count comes from EconomyConfig")
		local board = newBoard()
		for index = 1, 12 do
			assert(board:ownerOf(index) == nil, "pedestal " .. index .. " starts free")
		end
	end,

	claims_a_free_pedestal = function()
		local board = newBoard()
		local result = board:claim(ANA, 3, 0)
		assert(result.ok == true, "a free pedestal is claimed: " .. tostring(result.reason))
		assert(result.index == 3, "the result names the pedestal")
		assert(board:ownerOf(3) == ANA, "the board remembers the owner")
		assert(board:pedestalOf(ANA) == 3, "and the owner's pedestal")
		assert(board:ownerOf(4) == nil, "the other pedestals stay free")
		-- The last pedestal is as claimable as the first.
		assert(board:claim(BETO, 12, 0).ok == true, "pedestal 12 exists")
		assert(board:ownerOf(12) == BETO, "pedestal 12 has its owner")
	end,

	refuses_a_taken_pedestal = function()
		local board = newBoard()
		assert(board:claim(ANA, 5, 0).ok == true, "setup: Ana claims 5")
		local result = board:claim(BETO, 5, 0)
		assert(result.ok == false, "a taken pedestal is refused")
		assert(result.reason == "taken", "reason is taken, got " .. tostring(result.reason))
		assert(board:ownerOf(5) == ANA, "the owner did not change")
		assert(board:pedestalOf(BETO) == nil, "the second player holds nothing")
	end,

	one_pedestal_per_player = function()
		local board = newBoard()
		assert(board:claim(ANA, 1, 0).ok == true, "setup: Ana claims 1")
		local second = board:claim(ANA, 2, 0)
		assert(second.ok == false, "a second pedestal is refused")
		assert(second.reason == "has_pedestal", "reason is has_pedestal, got " .. tostring(second.reason))
		assert(board:ownerOf(2) == nil, "pedestal 2 stays free")
		assert(board:pedestalOf(ANA) == 1, "Ana keeps pedestal 1")
		-- Claiming the one they already hold changes nothing either.
		local again = board:claim(ANA, 1, 0)
		assert(again.ok == false and again.reason == "already_yours", "claiming your own again is a no-op")
		local held = 0
		for index = 1, Pedestals.COUNT do
			if board:ownerOf(index) == ANA then
				held += 1
			end
		end
		assert(held == 1, "exactly one pedestal is Ana's, got " .. held)
	end,

	frees_the_pedestal_when_the_owner_leaves = function()
		local board = newBoard()
		assert(board:claim(ANA, 7, 0).ok == true, "setup: Ana claims 7")
		board:setTrophy(ANA, "fish-1")
		local freed = board:leave(ANA)
		assert(freed == 7, "leave reports the pedestal it freed, got " .. tostring(freed))
		assert(board:ownerOf(7) == nil, "the pedestal is free again")
		assert(board:pedestalOf(ANA) == nil, "the player holds nothing")
		assert(board:trophyOf(ANA) == nil, "the trophy is forgotten")
		assert(board:claim(BETO, 7, 0).ok == true, "someone else can claim it now")
		assert(board:leave(CARLA) == nil, "a player with no pedestal leaves without a trace")
	end,

	leaving_drops_every_per_player_entry = function()
		local board, advance = newBoard()
		for i, userId in { ANA, BETO, CARLA } do
			assert(board:claim(userId, i, 0).ok == true, "setup claim " .. i)
			board:setTrophy(userId, "fish-" .. i)
		end
		assert(board:tracked() == 3, "three players tracked, got " .. board:tracked())
		advance(EVERY)
		board:collectTips()
		board:leave(ANA)
		board:release(BETO, 2)
		board:leave(CARLA)
		assert(board:tracked() == 0, "nothing is kept for players who left or released, got " .. board:tracked())
	end,

	refuses_an_index_that_is_not_an_integer_from_1_to_12 = function()
		local board = newBoard()
		local hostile: { any } = { 0, 13, -1, 1.5, 0 / 0, math.huge, -math.huge, "1", true, {}, 2 ^ 53 }
		for _, index in hostile do
			assert(Pedestals.validIndex(index) == false, "not a pedestal index: " .. tostring(index))
			local claimed = board:claim(ANA, index, 0)
			assert(claimed.ok == false and claimed.reason == "invalid_index", "claim refuses " .. tostring(index))
			assert(claimed.suspicious == true, "an impossible index is flagged")
			local released = board:release(ANA, index)
			assert(released.ok == false and released.reason == "invalid_index", "release refuses " .. tostring(index))
		end
		assert(board:claim(ANA, nil, 0).reason == "invalid_index", "a missing index is refused")
		assert(board:release(ANA, nil).reason == "invalid_index", "a missing index is refused on release")
		assert(board:tracked() == 0, "a refused claim leaves no state behind")
		for index = 1, 12 do
			assert(Pedestals.validIndex(index) == true, index .. " is a pedestal index")
		end
	end,

	refuses_a_claim_from_too_far = function()
		local board = newBoard()
		local far: { any } = { Pedestals.CLAIM_DISTANCE + 0.01, 500, math.huge, 0 / 0, -1, "0", {} }
		for _, distance in far do
			local result = board:claim(ANA, 1, distance)
			assert(result.ok == false and result.reason == "too_far", "refused at " .. tostring(distance))
		end
		-- No distance at all (the server could not measure it: no character) is refused, never waved through.
		assert(board:claim(ANA, 1, nil).reason == "too_far", "an unknown distance is refused")
		assert(board:ownerOf(1) == nil, "the pedestal stays free")
		assert(board:claim(ANA, 1, Pedestals.CLAIM_DISTANCE).ok == true, "the limit itself is close enough")
		assert(Pedestals.CLAIM_DISTANCE > 0 and Pedestals.CLAIM_DISTANCE <= 30, "the reach is a few studs")
	end,

	only_the_owner_releases_a_pedestal = function()
		local board = newBoard()
		assert(board:claim(ANA, 4, 0).ok == true, "setup: Ana claims 4")
		local foreign = board:release(BETO, 4)
		assert(foreign.ok == false and foreign.reason == "not_owner", "another player cannot release it")
		assert(board:ownerOf(4) == ANA, "Ana still holds it")
		local wrong = board:release(ANA, 9)
		assert(wrong.ok == false and wrong.reason == "not_owner", "Ana cannot release one she does not hold")
		assert(board:ownerOf(4) == ANA, "a wrong index releases nothing")
		local released = board:release(ANA, 4)
		assert(released.ok == true and released.index == 4, "the owner releases it")
		assert(board:ownerOf(4) == nil and board:pedestalOf(ANA) == nil, "it is free again")
		assert(board:claim(ANA, 9, 0).ok == true, "after releasing, the player may claim another one")
	end,

	pays_a_tip_each_interval = function()
		local board, advance = newBoard()
		local wallet: { [number]: number } = {}
		assert(board:claim(ANA, 2, 0).ok == true, "setup: Ana claims 2")
		board:setTrophy(ANA, "fish-1")
		assert(#board:collectTips() == 0, "nothing is owed at the moment of the claim")
		advance(EVERY - 1)
		assert(#board:collectTips() == 0, "nothing is owed before the interval is over")
		advance(1)
		local tips = board:collectTips()
		assert(#tips == 1, "one tip after one interval, got " .. #tips)
		assert(tips[1].userId == ANA and tips[1].index == 2, "the tip names the owner and the pedestal")
		assert(tips[1].coins == TIP, "the amount comes from EconomyConfig, got " .. tostring(tips[1].coins))
		payInto(wallet, tips)
		-- Asking again in the same instant pays nothing: no double pay.
		payInto(wallet, board:collectTips())
		assert(wallet[ANA] == TIP, "one tip so far, got " .. tostring(wallet[ANA]))
		-- A timer that ticks every few seconds pays once per interval, and the schedule does not drift.
		for _ = 1, 4 * EVERY do
			advance(1)
			payInto(wallet, board:collectTips())
		end
		assert(wallet[ANA] == 5 * TIP, "five intervals pay five tips, got " .. tostring(wallet[ANA]))
		assert(wallet[BETO] == nil, "a player with no pedestal earns nothing")
	end,

	a_stalled_timer_pays_one_tip_not_a_burst = function()
		local board, advance = newBoard()
		local wallet: { [number]: number } = {}
		assert(board:claim(ANA, 1, 0).ok == true, "setup")
		board:setTrophy(ANA, "fish-1")
		advance(10 * EVERY + 3) -- the server hung for ten intervals
		payInto(wallet, board:collectTips())
		assert(wallet[ANA] == TIP, "one tip, not ten, got " .. tostring(wallet[ANA]))
		payInto(wallet, board:collectTips())
		advance(EVERY - 1)
		payInto(wallet, board:collectTips())
		assert(wallet[ANA] == TIP, "the next tip waits a whole interval after the late one")
		advance(1)
		payInto(wallet, board:collectTips())
		assert(wallet[ANA] == 2 * TIP, "then the schedule goes on, got " .. tostring(wallet[ANA]))
	end,

	no_tip_after_release_or_leave = function()
		local board, advance = newBoard()
		assert(board:claim(ANA, 1, 0).ok == true and board:claim(BETO, 2, 0).ok == true, "setup")
		board:setTrophy(ANA, "fish-a")
		board:setTrophy(BETO, "fish-b")
		advance(EVERY - 1)
		assert(board:release(ANA, 1).ok == true, "Ana releases just before the tip")
		board:leave(BETO)
		advance(5 * EVERY)
		assert(#board:collectTips() == 0, "nobody is owed anything after releasing or leaving")
	end,

	claiming_and_releasing_never_pays_sooner = function()
		-- Honest player: holds one pedestal for ten intervals.
		local honest, advanceHonest = newBoard()
		local honestWallet: { [number]: number } = {}
		honest:claim(ANA, 1, 0)
		honest:setTrophy(ANA, "fish-1")
		-- Farmer: releases and claims again (hopping between pedestals) every few seconds for the same time.
		local farm, advanceFarm = newBoard()
		local farmWallet: { [number]: number } = {}
		farm:claim(ANA, 1, 0)
		farm:setTrophy(ANA, "fish-1")
		local index = 1
		for second = 1, 10 * EVERY do
			advanceHonest(1)
			payInto(honestWallet, honest:collectTips())
			advanceFarm(1)
			payInto(farmWallet, farm:collectTips())
			if second % 7 == 0 then
				assert(farm:release(ANA, index).ok == true, "farmer releases")
				index = index % Pedestals.COUNT + 1
				assert(farm:claim(ANA, index, 0).ok == true, "farmer claims again")
				farm:setTrophy(ANA, "fish-1")
				payInto(farmWallet, farm:collectTips())
			end
		end
		assert(honestWallet[ANA] == 10 * TIP, "holding pays one tip per interval, got " .. tostring(honestWallet[ANA]))
		assert((farmWallet[ANA] or 0) <= honestWallet[ANA], "claim and release never earns more than holding")
		-- And a release right after a tip followed by a new claim does not bring the next tip forward.
		local board, advance = newBoard()
		local wallet: { [number]: number } = {}
		board:claim(BETO, 3, 0)
		board:setTrophy(BETO, "fish-2")
		advance(EVERY)
		payInto(wallet, board:collectTips())
		board:release(BETO, 3)
		board:claim(BETO, 4, 0)
		board:setTrophy(BETO, "fish-2")
		advance(EVERY - 1)
		payInto(wallet, board:collectTips())
		assert(wallet[BETO] == TIP, "a new claim waits a whole interval, got " .. tostring(wallet[BETO]))
	end,

	no_tip_without_a_trophy_on_display = function()
		local board, advance = newBoard()
		local wallet: { [number]: number } = {}
		assert(board:claim(ANA, 1, 0).ok == true, "setup")
		advance(3 * EVERY)
		payInto(wallet, board:collectTips())
		assert(wallet[ANA] == nil, "an empty pedestal exhibits nothing and earns nothing")
		-- The interval starts when a trophy goes up, not when the pedestal was claimed.
		board:setTrophy(ANA, "fish-1")
		payInto(wallet, board:collectTips())
		advance(EVERY - 1)
		payInto(wallet, board:collectTips())
		assert(wallet[ANA] == nil, "no back pay for the time it stood empty")
		advance(1)
		payInto(wallet, board:collectTips())
		assert(wallet[ANA] == TIP, "one interval with a trophy pays one tip")
		-- Swapping the trophy for another fish keeps the schedule; taking it away stops it.
		advance(EVERY - 1)
		board:setTrophy(ANA, "fish-2")
		advance(1)
		payInto(wallet, board:collectTips())
		assert(wallet[ANA] == 2 * TIP, "a new best fish does not restart the interval")
		board:setTrophy(ANA, nil)
		advance(4 * EVERY)
		payInto(wallet, board:collectTips())
		assert(wallet[ANA] == 2 * TIP, "no trophy, no tips")
	end,

	set_trophy_reports_a_change_only_when_the_fish_changes = function()
		local board = newBoard()
		assert(board:setTrophy(ANA, "fish-1") == false, "a player with no pedestal shows nothing")
		assert(board:trophyOf(ANA) == nil and board:tracked() == 0, "and no state is created for them")
		board:claim(ANA, 1, 0)
		assert(board:setTrophy(ANA, nil) == false, "still empty: nothing to redraw")
		assert(board:setTrophy(ANA, "fish-1") == true, "the first trophy is a change")
		assert(board:trophyOf(ANA) == "fish-1", "the board remembers which fish is up")
		assert(board:setTrophy(ANA, "fish-1") == false, "the same fish again is not a change")
		assert(board:setTrophy(ANA, "fish-2") == true, "another fish is a change")
		assert(board:setTrophy(ANA, nil) == true, "taking it down is a change")
		assert(board:trophyOf(ANA) == nil, "nothing is up")
	end,

	best_trophy_is_the_heaviest_fish_in_the_inventory = function()
		local profile: any = Profile.default()
		assert(Pedestals.bestTrophy(profile) == nil, "an empty inventory has no trophy")
		-- A record survives selling the fish, but a fish that is gone cannot be shown.
		profile.records.VoidDragon = 9000
		profile.stats.heaviestKg = 9000
		assert(Pedestals.bestTrophy(profile) == nil, "records alone are not a trophy")
		table.insert(profile.inventory, fish("a", "LanternFish", 12, "Normal", 900))
		table.insert(profile.inventory, fish("b", "NeonRay", 40, "Normal", 20))
		table.insert(profile.inventory, fish("c", "LanternFish", 15, "Colossal", 5000))
		local best = Pedestals.bestTrophy(profile)
		assert(best ~= nil and best.id == "b", "the heaviest wins, not the most valuable")
		-- Same weight: the more valuable one, then the lower id, so every server picks the same fish.
		table.insert(profile.inventory, fish("d", "NeonRay", 40, "Corrupt", 60))
		assert(Pedestals.bestTrophy(profile).id == "d", "a tie in weight goes to the more valuable fish")
		table.insert(profile.inventory, 1, fish("e", "NeonRay", 40, "Corrupt", 60))
		assert(Pedestals.bestTrophy(profile).id == "d", "a full tie goes to the lower id, wherever it sits")
		-- Selling the best one moves the trophy to the next.
		for i = #profile.inventory, 1, -1 do
			if profile.inventory[i].kg == 40 then
				table.remove(profile.inventory, i)
			end
		end
		assert(Pedestals.bestTrophy(profile).id == "c", "after the sale the next heaviest is the trophy")
		-- Entries that are not a valid fish are skipped, never shown and never an error.
		local odd: any =
			{ inventory = { 5, "x", { id = "z", kg = 0 / 0 }, { id = "y", speciesId = "NeonRay", kg = "9" } } }
		assert(Pedestals.bestTrophy(odd) == nil, "unusable entries are skipped")
		assert(Pedestals.bestTrophy(nil) == nil and Pedestals.bestTrophy({}) == nil, "no profile, no trophy")
	end,

	display_is_spanish_and_names_the_owner = function()
		local card = Pedestals.display(fish("a", "LanternFish", 12.345, "Bioluminescent"), "Ana")
		assert(card.name == "Abyssal Lanternfish", "the species name comes from CreaturesConfig, got " .. card.name)
		assert(card.mutation == "Mutación: Bioluminiscente", "mutation in Spanish (GDD 3.C), got " .. card.mutation)
		assert(card.weight == "12,3 kg", "one decimal, with a comma, got " .. card.weight)
		assert(card.owner == "Dueño: Ana", "the owner line, got " .. card.owner)
		assert(card.mutationId == "Bioluminescent", "the id picks the color in Theme.mutation")
		assert(Pedestals.display(fish("b", "NeonRay", 1500, "Colossal"), "B").weight == "1500,0 kg", "big weights")
		assert(
			Pedestals.display(fish("c", "NeonRay", 20, "Corrupt"), "B").mutation == "Mutación: Corrupto",
			"Corrupto"
		)
		assert(Pedestals.display(fish("d", "NeonRay", 20, "Normal"), "B").mutation == "Mutación: Normal", "Normal")
		-- Unknown ids still give a readable card instead of an error.
		local unknown = Pedestals.display(fish("e", "GhostWhale", 20, "Shiny"), "B")
		assert(unknown.name == "Ghost Whale", "an unknown species shows its id with spaces, got " .. unknown.name)
		assert(unknown.mutation == "Mutación: Normal" and unknown.mutationId == "Normal", "unknown mutation is Normal")
		-- A display name is the player's own text: it is shown as it is (the labels have RichText off), and something
		-- that is not a sane name becomes a neutral word.
		local tagged = Pedestals.display(fish("f", "NeonRay", 20, "Normal"), "<b>x</b>")
		assert(tagged.owner == "Dueño: <b>x</b>", "markup is kept as literal text, got " .. tagged.owner)
		for _, bad in { 5, "", string.rep("a", 200), "\255\254" } :: { any } do
			local card2 = Pedestals.display(fish("g", "NeonRay", 20, "Normal"), bad)
			assert(card2.owner == "Dueño: Jugador", "an unusable name is replaced, got " .. card2.owner)
		end
		assert(Pedestals.EMPTY_TEXT ~= "" and Pedestals.CLAIM_TEXT ~= "", "the prompt and the empty sign have text")
		-- A claimed pedestal whose owner has no fish still names the owner.
		local empty = Pedestals.display(nil, "Ana")
		assert(empty.name == Pedestals.EMPTY_TEXT and empty.owner == "Dueño: Ana", "the empty sign names the owner")
		assert(empty.mutation == "" and empty.weight == "", "and has no fish lines")
	end,

	credit_adds_whole_coins_and_refuses_bad_amounts = function()
		local profile: any = Profile.default()
		profile.coins = 40
		assert(Pedestals.credit(profile, TIP) == true, "a tip is credited")
		assert(profile.coins == 40 + TIP, "the coins went up by the tip, got " .. profile.coins)
		for _, amount in { 0, -5, 1.5, 0 / 0, math.huge, "5", {} } :: { any } do
			assert(Pedestals.credit(profile, amount) == false, "refused amount: " .. tostring(amount))
		end
		assert(Pedestals.credit(profile, nil) == false, "a missing amount is refused")
		assert(profile.coins == 40 + TIP, "a refused credit changes nothing")
		-- A profile that is missing or whose coins are unusable is left alone.
		assert(Pedestals.credit(nil, TIP) == false, "no profile (not loaded yet): nothing is paid")
		local broken: any = { coins = "many" }
		assert(Pedestals.credit(broken, TIP) == false and broken.coins == "many", "corrupt coins are not touched")
		local negative: any = { coins = -3 }
		assert(Pedestals.credit(negative, TIP) == false and negative.coins == -3, "negative coins are not touched")
	end,

	both_remotes_are_declared_and_rate_limited = function()
		for _, name in { "ClaimPedestal", "ReleasePedestal" } do
			assert(Remotes.events[name] == name, name .. " is declared in Remotes")
			assert(Remotes.direction[name] == "C2S", name .. " is client to server")
			local budget = Pedestals.RATE_LIMITS[name]
			assert(budget ~= nil and budget.calls >= 1 and budget.window > 0, name .. " has a budget")
			-- The service's limiter, with a fake clock: the budget is spent, then refills after the window.
			local clock, advance = fakeClock()
			local limiter = RateLimit.new(Pedestals.RATE_LIMITS, clock)
			for call = 1, budget.calls do
				assert(limiter:allow(ANA, name) == true, name .. " call " .. call .. " fits the budget")
			end
			assert(limiter:allow(ANA, name) == false, name .. " over budget is dropped")
			assert(limiter:allow(BETO, name) == true, "the budget is per player")
			advance(budget.window)
			assert(limiter:allow(ANA, name) == true, "the budget comes back after the window")
		end
	end,
}
