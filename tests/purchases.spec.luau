--!strict
-- Purchases: the receipt ledger (Developer Products) and the game pass cache. Everything outside the rules is a Fake
-- with state: a world of players and profiles with a store whose save can be told to fail, throw or hang, and a
-- marketplace that owns passes, can throw and counts its calls. The tests assert outcomes (what was granted, what the
-- profile and the disk hold), never "it was called".
local Purchases = require("../src/shared/Purchases")
local MonetizationConfig = require("../src/shared/Config/MonetizationConfig")
local Profile = require("../src/shared/Profile")
local Rng = require("../src/shared/Rng")

local GRANTED = "PurchaseGranted"
local NOT_YET = "NotProcessedYet"

-- Made-up IDs, only for these tests: the real ones are 0 in MonetizationConfig until a human creates the products.
local PRODUCTS = { GlobalTotemBoost = 9001, SummonCrimsonTide = 9002, AbyssalBaitPack = 9003 }
local PASSES = { DoubleLuck = 501, InfiniteStorage = 502, AnomalyRadar = 503, VIPBoat = 0 }

local ANA, BETO = 11, 22

-- A server with players, their live profiles and a store. `saveMode` is what the next saves do:
--   "ok" writes the profile to disk and answers true; "fail" answers false; "throw" errors; "hang" yields until the
--   test resumes the coroutine (the resumed value is the save's answer); a function is called and its result returned.
local function world()
	local w: any = {
		players = {},
		profiles = {},
		disk = {},
		saveMode = "ok",
		saves = 0,
		warnings = {},
		granted = {}, -- one entry per effect that really happened: "Product:purchaseId:userId"
		grantMode = {}, -- product name -> "ok" | "refuse" | "throw"
	}
	function w.join(userId: number, name: string, purchases: { [string]: boolean }?): any
		local player = { UserId = userId, Name = name }
		w.players[userId] = player
		local profile = Profile.default()
		for id, value in purchases or {} do
			profile.purchases[id] = value
		end
		w.profiles[player] = profile
		return player
	end
	local function writeToDisk(player: any)
		local copy = {}
		for id, value in w.profiles[player].purchases do
			copy[id] = value
		end
		w.disk[player.UserId] = copy
	end
	local function grantFor(product: string)
		return function(player: any, receipt: any): boolean
			local mode = w.grantMode[product] or "ok"
			if mode == "throw" then
				error("the effect blew up")
			elseif mode == "refuse" then
				return false
			end
			-- The ledger rule itself: by the time an effect happens, the purchase is already on disk.
			local saved = w.disk[player.UserId]
			assert(saved ~= nil and saved[receipt.PurchaseId] ~= nil, "granted before the purchase was saved")
			table.insert(w.granted, string.format("%s:%s:%d", product, receipt.PurchaseId, player.UserId))
			return true
		end
	end
	w.deps = {
		products = PRODUCTS,
		-- AbyssalBaitPack has no grant on purpose: nothing implements bait yet (AS-019).
		grants = { GlobalTotemBoost = grantFor("GlobalTotemBoost"), SummonCrimsonTide = grantFor("SummonCrimsonTide") },
		findPlayer = function(userId: number): any
			return w.players[userId]
		end,
		getProfile = function(player: any): any
			return w.profiles[player]
		end,
		save = function(player: any): any
			w.saves += 1
			local mode = w.saveMode
			if type(mode) == "function" then
				return mode(player, writeToDisk)
			elseif mode == "throw" then
				error("datastore exploded")
			elseif mode == "fail" then
				return false
			elseif mode == "hang" then
				local answer = coroutine.yield()
				if answer == true then
					writeToDisk(player)
				end
				return answer
			end
			writeToDisk(player)
			return true
		end,
		warn = function(message: string)
			table.insert(w.warnings, message)
		end,
	}
	return w
end

local function receipt(purchaseId: string, userId: number, productId: number): any
	return { PurchaseId = purchaseId, PlayerId = userId, ProductId = productId, CurrencySpent = 50 }
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

local function noWarningNames(w: any, ...: string)
	for _, message in w.warnings do
		for _, secret in { ... } do
			assert(string.find(message, secret, 1, true) == nil, "a warning names the player: " .. message)
		end
	end
end

-- A marketplace that owns passes. `owned[userId][passId] = true`; `failures` makes the next N calls throw;
-- `hang` makes a call yield until the test resumes it.
local function marketplace()
	local m: any = { owned = {}, calls = {}, failures = 0, hang = false, waits = {}, warnings = {} }
	function m.own(userId: number, passId: number)
		m.owned[userId] = m.owned[userId] or {}
		m.owned[userId][passId] = true
	end
	function m.passes(config: { [string]: number }?, extra: any?): any
		local options: any = {
			passes = config or PASSES,
			owns = function(userId: number, passId: number): boolean
				table.insert(m.calls, string.format("%d:%d", userId, passId))
				if m.hang then
					coroutine.yield()
				end
				if m.failures > 0 then
					m.failures -= 1
					error("HTTP 500")
				end
				return m.owned[userId] ~= nil and m.owned[userId][passId] == true
			end,
			wait = function(seconds: number)
				table.insert(m.waits, seconds)
				if m.onWait then
					m.onWait(seconds)
				end
			end,
			warn = function(message: string)
				table.insert(m.warnings, message)
			end,
		}
		for key, value in extra or {} do
			options[key] = value
		end
		return Purchases.newPasses(options)
	end
	return m
end

-- Runs `fn` in its own coroutine and returns what it returned. A call that should answer at once but instead waits
-- (a Fake told to hang) fails here with a message, instead of suspending the test runner's own thread.
local function mustNotWait(what: string, fn: () -> ...any): ...any
	local thread = coroutine.create(fn)
	local results = table.pack(coroutine.resume(thread))
	assert(results[1], tostring(results[2]))
	assert(coroutine.status(thread) == "dead", what .. " waited instead of answering at once")
	return table.unpack(results, 2, results.n)
end

local function fish(id: string): any
	return { id = id, speciesId = "NeonRay", kg = 5, mutationId = "Normal", value = 10, caughtAt = 1 }
end

return {
	-- ── Receipts ────────────────────────────────────────────────────────────────────────────────────────────────

	grants_a_receipt_once = function()
		local w = world()
		local ana = w.join(ANA, "AnaSecreta")
		w.join(BETO, "Beto")
		local receipts = Purchases.newReceipts(w.deps)

		local decision = receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide))
		assert(decision == GRANTED, "a paid, saved and granted receipt is PurchaseGranted, got " .. tostring(decision))
		assert(#w.granted == 1 and w.granted[1] == "SummonCrimsonTide:p-1:11", "the Tide was summoned once, for Ana")
		assert(w.profiles[ana].purchases["p-1"] == true, "the purchase is marked granted in the buyer's profile")
		assert(
			w.disk[ANA] ~= nil and w.disk[ANA]["p-1"] ~= nil,
			"and it was saved (the grant Fake checks: before the effect)"
		)
		assert(count(w.profiles[w.players[BETO]].purchases) == 0, "nobody else's profile is touched")

		-- Roblox calls again with the same PurchaseId (it never saw our answer): nothing more is granted.
		assert(
			receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide)) == GRANTED,
			"the retry is acknowledged"
		)
		assert(#w.granted == 1, "but the Tide is not summoned twice")

		-- Another purchase of the same product is another receipt: it is granted, once.
		assert(receipts:process(receipt("p-2", ANA, PRODUCTS.GlobalTotemBoost)) == GRANTED, "a second purchase")
		assert(#w.granted == 2 and w.granted[2] == "GlobalTotemBoost:p-2:11", "calls the Totem grant")
		assert(#w.warnings == 0, "a clean purchase warns about nothing")
	end,

	duplicate_receipt_grants_nothing = function()
		-- The profile came from disk already holding the purchase as granted (another server did it earlier).
		local w = world()
		local ana = w.join(ANA, "Ana", { ["old-1"] = true })
		local receipts = Purchases.newReceipts(w.deps)
		local decision, reason = receipts:process(receipt("old-1", ANA, PRODUCTS.GlobalTotemBoost))
		assert(
			decision == GRANTED and reason == "duplicate",
			"a receipt already granted is acknowledged, got " .. tostring(reason)
		)
		assert(#w.granted == 0, "and grants nothing")
		assert(w.saves == 0, "and needs no save")
		assert(
			w.profiles[ana].purchases["old-1"] == true and count(w.profiles[ana].purchases) == 1,
			"the ledger is unchanged"
		)

		-- Even when the product was taken off sale since (its id is gone from Config), the old receipt is closed.
		w.deps.products = { GlobalTotemBoost = 0, SummonCrimsonTide = 0, AbyssalBaitPack = 0 }
		local later = Purchases.newReceipts(w.deps)
		assert(later:process(receipt("old-1", ANA, PRODUCTS.GlobalTotemBoost)) == GRANTED, "still acknowledged")
		assert(#w.granted == 0, "still nothing granted")
	end,

	failed_save_returns_not_processed_yet = function()
		local w = world()
		local ana = w.join(ANA, "Ana")
		local receipts = Purchases.newReceipts(w.deps)
		w.saveMode = "fail"
		local decision, reason = receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide))
		assert(decision == NOT_YET and reason == "save_failed", "no confirmed save, no grant: " .. tostring(reason))
		assert(#w.granted == 0, "nothing was granted")
		assert(w.profiles[ana].purchases["p-1"] == nil, "the record was rolled back: memory never says more than disk")
		assert(w.disk[ANA] == nil, "and nothing reached the disk")

		-- Roblox retries later, the store works again: the player gets what they paid for, once.
		w.saveMode = "ok"
		assert(receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide)) == GRANTED, "the retry goes through")
		assert(#w.granted == 1 and w.profiles[ana].purchases["p-1"] == true, "granted once on the retry")
	end,

	save_that_throws_returns_not_processed_yet = function()
		local w = world()
		local ana = w.join(ANA, "Ana")
		local receipts = Purchases.newReceipts(w.deps)
		w.saveMode = "throw"
		local decision, reason = receipts:process(receipt("p-1", ANA, PRODUCTS.GlobalTotemBoost))
		assert(
			decision == NOT_YET and reason == "save_failed",
			"a save that throws is a failed save: " .. tostring(reason)
		)
		assert(#w.granted == 0 and w.profiles[ana].purchases["p-1"] == nil, "nothing granted, record rolled back")
		w.saveMode = "ok"
		assert(receipts:process(receipt("p-1", ANA, PRODUCTS.GlobalTotemBoost)) == GRANTED, "a retry still works")
		assert(#w.granted == 1, "and grants once")
	end,

	only_a_true_answer_confirms_a_save = function()
		for _, answer in { "nil", 1, "ok", {} } :: { any } do
			local w = world()
			local ana = w.join(ANA, "Ana")
			w.saveMode = function(): any
				if answer == "nil" then
					return nil
				end
				return answer
			end
			local receipts = Purchases.newReceipts(w.deps)
			local decision = receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide))
			assert(decision == NOT_YET, "a save answering " .. tostring(answer) .. " is not confirmed")
			assert(#w.granted == 0 and w.profiles[ana].purchases["p-1"] == nil, "so nothing is granted or kept")
		end
	end,

	without_a_save_function_nothing_is_ever_granted = function()
		local w = world()
		w.join(ANA, "Ana")
		w.deps.save = nil
		local receipts = Purchases.newReceipts(w.deps)
		assert(
			receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide)) == NOT_YET,
			"no way to save: not processed"
		)
		assert(#w.granted == 0, "and nothing granted on hope")
	end,

	receipt_for_an_absent_player_is_not_processed = function()
		local w = world()
		local beto = w.join(BETO, "Beto") -- someone else is online; the buyer is not
		local receipts = Purchases.newReceipts(w.deps)
		local decision, reason = receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide))
		assert(decision == NOT_YET and reason == "player_absent", "the buyer is not here: " .. tostring(reason))
		assert(#w.granted == 0 and w.saves == 0, "nothing granted, nothing saved")
		assert(count(w.profiles[beto].purchases) == 0, "and never recorded in somebody else's profile")
	end,

	receipt_without_a_loaded_profile_is_not_processed = function()
		local w = world()
		local ana = w.join(ANA, "Ana")
		w.profiles[ana] = nil -- still loading, or the session was lost
		local receipts = Purchases.newReceipts(w.deps)
		local decision, reason = receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide))
		assert(decision == NOT_YET and reason == "profile_not_loaded", "no profile, no purchase: " .. tostring(reason))
		assert(#w.granted == 0 and w.saves == 0, "nothing granted, nothing saved")

		-- A profile whose ledger is unusable is refused too, and left as it is.
		local broken = Profile.default();
		(broken :: any).purchases = "corrupt"
		w.profiles[ana] = broken
		local again, why = receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide))
		assert(again == NOT_YET and why == "profile_not_loaded", "a profile without a ledger is not usable")
		assert((broken :: any).purchases == "corrupt" and #w.granted == 0, "untouched, nothing granted")
	end,

	grant_that_fails_after_the_save_is_retried_not_lost = function()
		for _, mode in { "refuse", "throw" } do
			local w = world()
			local ana = w.join(ANA, "Ana")
			local receipts = Purchases.newReceipts(w.deps)
			-- The Totem refuses (its buff is full) or the effect errors, after the purchase was saved.
			w.grantMode.GlobalTotemBoost = mode
			local decision, reason = receipts:process(receipt("p-1", ANA, PRODUCTS.GlobalTotemBoost))
			assert(
				decision == NOT_YET and reason == "grant_failed",
				mode .. ": no effect, not granted: " .. tostring(reason)
			)
			assert(#w.granted == 0, "nothing happened for the player")
			assert(
				w.profiles[ana].purchases["p-1"] == false,
				"the purchase stays pending (false), never granted (true)"
			)
			assert(w.disk[ANA]["p-1"] == false, "pending on disk as well")

			-- Roblox retries: a pending purchase is NOT a duplicate, so the player still gets the effect, once.
			w.grantMode.GlobalTotemBoost = "ok"
			local retry = receipts:process(receipt("p-1", ANA, PRODUCTS.GlobalTotemBoost))
			assert(retry == GRANTED and #w.granted == 1, mode .. ": the retry grants once")
			assert(w.profiles[ana].purchases["p-1"] == true, "and only now is it marked granted")
			assert(
				receipts:process(receipt("p-1", ANA, PRODUCTS.GlobalTotemBoost)) == GRANTED,
				"a later duplicate is closed"
			)
			assert(#w.granted == 1, "without a second effect")
		end
	end,

	pending_purchase_from_disk_is_granted_on_retry = function()
		-- The server shut down between the save and the grant: the next server loads the purchase as pending.
		local w = world()
		local ana = w.join(ANA, "Ana", { ["p-1"] = false })
		local receipts = Purchases.newReceipts(w.deps)
		local decision = receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide))
		assert(decision == GRANTED and #w.granted == 1, "a pending purchase is granted when Roblox retries it")
		assert(w.profiles[ana].purchases["p-1"] == true, "and then marked granted")

		-- And when that retry's save fails, the pending mark it found is kept, not erased.
		local w2 = world()
		local ana2 = w2.join(ANA, "Ana", { ["p-9"] = false })
		w2.saveMode = "fail"
		local second = Purchases.newReceipts(w2.deps)
		assert(second:process(receipt("p-9", ANA, PRODUCTS.SummonCrimsonTide)) == NOT_YET, "failed save: not yet")
		assert(w2.profiles[ana2].purchases["p-9"] == false and #w2.granted == 0, "still pending, nothing granted")
	end,

	concurrent_duplicate_receipt_grants_once = function()
		local w = world()
		local ana = w.join(ANA, "Ana")
		local receipts = Purchases.newReceipts(w.deps)
		w.saveMode = "hang"
		local first: any = nil
		local running = coroutine.create(function()
			first = receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide))
		end)
		assert(coroutine.resume(running))
		assert(coroutine.status(running) == "suspended" and first == nil, "the first call is waiting for its save")

		-- The same receipt arrives again while the first is still saving.
		local second, reason = mustNotWait("the second call", function()
			return receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide))
		end)
		assert(second == NOT_YET and reason == "in_flight", "the second call backs off: " .. tostring(reason))
		assert(#w.granted == 0 and w.saves == 1, "it neither grants nor starts a second save")
		assert(w.profiles[ana].purchases["p-1"] == false, "and it leaves the first call's pending mark alone")

		-- A different purchase is not held up by the first one.
		w.saveMode = "ok"
		assert(
			receipts:process(receipt("p-2", ANA, PRODUCTS.GlobalTotemBoost)) == GRANTED,
			"another PurchaseId goes on"
		)
		assert(#w.granted == 1, "one effect so far: p-2")

		assert(coroutine.resume(running, true)) -- the first save lands
		assert(first == GRANTED and #w.granted == 2, "the first call grants, once")
		assert(
			receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide)) == GRANTED,
			"later retries are duplicates"
		)
		assert(#w.granted == 2, "one Tide for p-1, never two")
	end,

	player_who_leaves_during_the_save_is_not_granted = function()
		-- The buyer leaves while the save is in the air.
		local w = world()
		local ana = w.join(ANA, "Ana")
		local receipts = Purchases.newReceipts(w.deps)
		w.saveMode = function(player: any, writeToDisk: (any) -> ()): boolean
			writeToDisk(player)
			w.players[ANA] = nil
			w.profiles[player] = nil
			return true
		end
		local decision, reason = receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide))
		assert(
			decision == NOT_YET and reason == "player_left",
			"gone by the time the save landed: " .. tostring(reason)
		)
		assert(#w.granted == 0, "nothing is granted into a session that is over")
		assert(w.disk[ANA]["p-1"] == false, "the purchase is pending on disk, so the retry on rejoin grants it")

		-- Rejoin: a new profile from disk, and Roblox retries.
		w.saveMode = "ok"
		w.join(ANA, "Ana", w.disk[ANA])
		assert(receipts:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide)) == GRANTED, "granted after rejoining")
		assert(#w.granted == 1, "once")

		-- The session is replaced (same player object, another profile table) during the save: also refused.
		local w2 = world()
		local ana2 = w2.join(ANA, "Ana")
		local stale = w2.profiles[ana2]
		w2.saveMode = function(player: any, writeToDisk: (any) -> ()): boolean
			writeToDisk(player)
			w2.profiles[player] = Profile.default()
			return true
		end
		local other = Purchases.newReceipts(w2.deps)
		assert(
			other:process(receipt("p-5", ANA, PRODUCTS.SummonCrimsonTide)) == NOT_YET,
			"the profile changed under us"
		)
		assert(#w2.granted == 0 and stale.purchases["p-5"] ~= true, "nothing granted, nothing marked granted")
		assert(ana ~= nil)
	end,

	unknown_or_unconfigured_product_is_never_granted = function()
		local w = world()
		local ana = w.join(ANA, "AnaSecreta")
		local receipts = Purchases.newReceipts(w.deps)

		local unknown, why = receipts:process(receipt("p-1", ANA, 777123))
		assert(unknown == NOT_YET and why == "unknown_product", "a product id that is not in Config: " .. tostring(why))
		assert(string.find(w.warnings[#w.warnings], "777123", 1, true) ~= nil, "the warning names the product id")

		-- AbyssalBaitPack has an id here but nothing can grant bait yet: it is refused before anything is recorded.
		local bait, baitWhy = receipts:process(receipt("p-2", ANA, PRODUCTS.AbyssalBaitPack))
		assert(bait == NOT_YET and baitWhy == "not_grantable", "a product with no grant: " .. tostring(baitWhy))
		assert(string.find(w.warnings[#w.warnings], "AbyssalBaitPack", 1, true) ~= nil, "the warning names the product")

		-- A grant for a name outside the closed product set is never used.
		w.deps.products = { GlobalTotemBoost = 9001, FreeCoins = 4242 }
		w.deps.grants.FreeCoins = function(): boolean
			table.insert(w.granted, "FreeCoins")
			return true
		end
		local open = Purchases.newReceipts(w.deps)
		assert(open:process(receipt("p-3", ANA, 4242)) == NOT_YET, "only the three products of the GDD exist")

		assert(#w.granted == 0 and w.saves == 0, "nothing granted, nothing saved")
		assert(count(w.profiles[ana].purchases) == 0, "and nothing recorded: a later, grantable retry starts clean")
		noWarningNames(w, "AnaSecreta", tostring(ANA))
	end,

	real_config_is_inert_while_ids_are_zero = function()
		local w = world()
		w.join(ANA, "Ana")
		w.deps.products = MonetizationConfig.products
		local receipts = Purchases.newReceipts(w.deps)
		for _, productId in { 0, 1, 9001 } do
			local decision, reason = receipts:process(receipt("p-" .. productId, ANA, productId))
			assert(decision == NOT_YET and reason == "unknown_product", "id " .. productId .. " is not for sale")
		end
		assert(#w.granted == 0 and w.saves == 0, "an id of 0 never matches a receipt, not even ProductId 0")

		local m = marketplace()
		m.own(ANA, 0)
		local passes = m.passes(MonetizationConfig.gamePasses)
		assert(passes:load(ANA) == true, "nothing to check is a finished check")
		assert(#m.calls == 0, "a pass with id 0 never reaches MarketplaceService")
		for _, name in Purchases.PASS_NAMES do
			assert(passes:has(ANA, name) == false, name .. " is not owned while it is not for sale")
		end
		assert(
			passes:confirmPurchase(ANA, 0, true) == false and #m.calls == 0,
			"and a purchase event for id 0 is ignored"
		)
	end,

	two_products_with_the_same_id_are_both_refused = function()
		local w = world()
		w.join(ANA, "Ana")
		w.deps.products = { GlobalTotemBoost = 9001, SummonCrimsonTide = 9001, AbyssalBaitPack = 0 }
		local receipts = Purchases.newReceipts(w.deps)
		local decision, reason = receipts:process(receipt("p-1", ANA, 9001))
		assert(
			decision == NOT_YET and reason == "unknown_product",
			"an ambiguous id grants neither: " .. tostring(reason)
		)
		assert(#w.granted == 0, "nothing granted")
	end,

	bad_product_ids_in_config_never_match = function()
		local w = world()
		w.join(ANA, "Ana")
		w.deps.products = { GlobalTotemBoost = -5, SummonCrimsonTide = 1.5, AbyssalBaitPack = "9003" }
		local receipts = Purchases.newReceipts(w.deps)
		for _, productId in { -5, 1.5, 9003 } do
			assert(receipts:process(receipt("p", ANA, productId)) == NOT_YET, "only a positive whole number is an id")
		end
		assert(#w.granted == 0, "nothing granted")
	end,

	process_never_throws = function()
		local w = world()
		w.join(ANA, "AnaSecreta")
		local receipts = Purchases.newReceipts(w.deps)
		local bad: { any } = {
			false,
			"receipt",
			{},
			{ PurchaseId = "", PlayerId = ANA, ProductId = 9001 },
			{ PurchaseId = 5, PlayerId = ANA, ProductId = 9001 },
			{ PurchaseId = "p", PlayerId = "11", ProductId = 9001 },
			{ PurchaseId = "p", PlayerId = ANA, ProductId = "9001" },
			{ PurchaseId = "p", PlayerId = 0 / 0, ProductId = 9001 },
		}
		for index, value in bad do
			local ok, decision, reason = pcall(receipts.process, receipts, value)
			assert(
				ok and decision == NOT_YET and reason == "bad_receipt",
				"malformed receipt " .. index .. " is refused"
			)
		end
		local okNil, decisionNil = pcall(receipts.process, receipts, nil)
		assert(okNil and decisionNil == NOT_YET, "a nil receipt too")

		-- Every dependency blowing up ends the same way: NotProcessedYet, nothing granted, no error out.
		w.deps.findPlayer = function()
			error("Players is gone")
		end
		local a, da = pcall(receipts.process, receipts, receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide))
		assert(a and da == NOT_YET, "findPlayer throwing")

		local w2 = world()
		w2.join(ANA, "AnaSecreta")
		w2.deps.getProfile = function()
			error("DataService is gone")
		end
		w2.deps.warn = function()
			error("even the log is broken")
		end
		local r2 = Purchases.newReceipts(w2.deps)
		local b, db = pcall(r2.process, r2, receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide))
		assert(b and db == NOT_YET, "getProfile and warn throwing")
		local c, dc = pcall(r2.process, r2, receipt("p-2", ANA, 31337))
		assert(c and dc == NOT_YET, "an unknown product with a broken log")

		-- A call that errored does not leave its PurchaseId stuck "in flight".
		w2.deps.getProfile = function(player: any): any
			return w2.profiles[player]
		end
		assert(r2:process(receipt("p-1", ANA, PRODUCTS.SummonCrimsonTide)) == GRANTED, "the retry after an error works")
		assert(#w.granted == 0 and #w2.granted == 1, "one grant in all, after the fault was gone")
		noWarningNames(w, "AnaSecreta")
	end,

	a_no_op_activation_is_not_a_grant = function()
		-- What the service uses to tell "the Tide or the Totem really got longer" from a nil or an unchanged end time.
		assert(Purchases.extended(nil, 1600) == true, "nothing was running and now it ends at 1600")
		assert(Purchases.extended(1600, 2200) == true, "a running one got longer")
		assert(Purchases.extended(1600, 1600) == false, "the same end time is a no-op")
		assert(Purchases.extended(1600, 1000) == false, "a shorter one is not a grant")
		assert(Purchases.extended(nil, nil) == false, "nil is a refusal (the Totem's buff is full)")
		assert(Purchases.extended(1600, nil) == false, "nil is a refusal even while one runs")
		assert(Purchases.extended(nil, 0 / 0) == false and Purchases.extended(nil, math.huge) == false, "not a time")
		assert(
			Purchases.extended(nil, "1600" :: any) == false and Purchases.extended(nil, true :: any) == false,
			"not a number"
		)
		assert(Purchases.extended("x" :: any, 1600) == true, "an unreadable 'before' counts as nothing running")
	end,

	-- ── Game passes ─────────────────────────────────────────────────────────────────────────────────────────────

	owned_pass_applies_its_effect = function()
		local m = marketplace()
		m.own(ANA, PASSES.DoubleLuck)
		m.own(ANA, PASSES.InfiniteStorage)
		m.own(BETO, PASSES.AnomalyRadar)
		local passes = m.passes()
		assert(passes:has(ANA, "DoubleLuck") == false, "before the check, nobody owns anything")
		assert(passes:load(ANA) == true and passes:load(BETO) == true, "the join check finished for both")

		-- The same shape the callers use: (who, pass name) -> boolean, answered from the cache.
		local expected = {
			[ANA] = { DoubleLuck = true, InfiniteStorage = true, AnomalyRadar = false, VIPBoat = false },
			[BETO] = { DoubleLuck = false, InfiniteStorage = false, AnomalyRadar = true, VIPBoat = false },
		}
		local callsAfterLoad = #m.calls
		for userId, byName in expected do
			for name, owned in byName do
				assert(
					passes:has(userId, name) == owned,
					string.format("%d %s should be %s", userId, name, tostring(owned))
				)
			end
		end
		assert(#m.calls == callsAfterLoad, "asking never calls the engine: the answer comes from the cache")
		assert(passes:has(33, "DoubleLuck") == false, "a player who was never checked owns nothing")

		-- And the effect, through the rules that consume the answer today.
		-- InfiniteStorage: Profile.addCatch ignores the backpack cap for the owner and enforces it for everyone else.
		for _, userId in { ANA, BETO } do
			local profile = Profile.default()
			local options = { inventoryCap = 1, infiniteStorage = passes:has(userId, "InfiniteStorage") }
			assert(Profile.addCatch(profile, fish("a"), options).ok, "the first catch always fits")
			local second = Profile.addCatch(profile, fish("b"), options)
			assert(second.ok == (userId == ANA), "past the cap only with the pass, user " .. userId)
		end
		-- DoubleLuck: Rng.luck doubles the multiplier for the owner.
		local withPass = Rng.luck(1, true, passes:has(ANA, "DoubleLuck"))
		local without = Rng.luck(1, true, passes:has(BETO, "DoubleLuck"))
		assert(withPass == (1 + without) * 2 - 1 and withPass > without, "the owner rolls with double luck")

		-- A closed set of names: anything else is false, and says so once.
		assert(passes:has(ANA, "FreeEverything") == false, "an unknown pass is never owned")
		assert(passes:has(ANA, "FreeEverything") == false and #m.warnings == 1, "warned once, not on every cast")
		assert(string.find(m.warnings[1], "FreeEverything", 1, true) ~= nil, "the warning names the pass")
		assert(
			passes:has(ANA, nil :: any) == false and passes:has(nil :: any, "DoubleLuck") == false,
			"nonsense is false"
		)
	end,

	pass_with_id_zero_is_never_owned_and_never_asked = function()
		local m = marketplace()
		m.own(ANA, 0)
		local passes = m.passes()
		passes:load(ANA)
		assert(passes:has(ANA, "VIPBoat") == false, "VIPBoat has id 0 here: not for sale, not owned")
		for _, call in m.calls do
			assert(call ~= "11:0", "the engine is never asked about id 0")
		end
		assert(#m.calls == 3, "one question per pass that is for sale, got " .. #m.calls)
	end,

	pass_check_retries_then_defaults_to_not_owned = function()
		local m = marketplace()
		m.own(ANA, PASSES.DoubleLuck)
		local passes = m.passes({ DoubleLuck = 501 }, { retries = 3, backoff = 2 })

		-- Two failures, then the engine answers: the retry upgrades the answer.
		m.failures = 2
		assert(passes:load(ANA) == true, "it kept trying until the engine answered")
		assert(passes:has(ANA, "DoubleLuck") == true, "and the owner is recognised")
		assert(#m.waits == 2 and m.waits[1] == 2 and m.waits[2] == 4, "with a growing wait between tries")

		-- The engine never answers for Beto: bounded tries, then "not owned", and the check reports it is unfinished.
		m.failures = 99
		m.own(BETO, PASSES.DoubleLuck)
		local before = #m.calls
		assert(passes:load(BETO) == false, "the check gave up")
		assert(#m.calls - before == 4, "after 1 try + 3 retries, got " .. (#m.calls - before))
		assert(passes:has(BETO, "DoubleLuck") == false, "an unknown answer is 'not owned'")

		-- A later round, once the engine is back, upgrades the answer.
		m.failures = 0
		assert(passes:load(BETO) == true and passes:has(BETO, "DoubleLuck") == true, "the later retry upgrades it")
		-- A finished check is not repeated.
		local settled = #m.calls
		assert(passes:load(BETO) == true and #m.calls == settled, "nothing left to ask")
	end,

	pass_answer_is_false_while_the_first_check_is_in_flight = function()
		local m = marketplace()
		m.own(ANA, PASSES.DoubleLuck)
		local passes = m.passes({ DoubleLuck = 501 })
		m.hang = true
		local done: any = nil
		local running = coroutine.create(function()
			done = passes:load(ANA)
		end)
		assert(coroutine.resume(running))
		assert(coroutine.status(running) == "suspended", "the engine has not answered yet")
		assert(passes:has(ANA, "DoubleLuck") == false, "callers get an immediate false, they are never made to wait")
		local again = mustNotWait("the second check", function()
			return passes:load(ANA)
		end)
		assert(again == false and #m.calls == 1, "a second check for the same player does not pile up")
		m.hang = false
		assert(coroutine.resume(running))
		assert(done == true and passes:has(ANA, "DoubleLuck") == true, "the answer arrives and the cache is upgraded")
	end,

	spoofed_pass_purchase_event_is_not_trusted = function()
		local m = marketplace()
		local passes = m.passes()
		passes:load(ANA)
		local calls = #m.calls

		-- The client says "I bought DoubleLuck"; the engine says the player does not own it.
		assert(passes:confirmPurchase(ANA, PASSES.DoubleLuck, true) == false, "the event alone grants nothing")
		assert(passes:has(ANA, "DoubleLuck") == false, "no pass without the engine's word")
		local asked = #m.calls - calls
		assert(asked >= 2 and asked <= 6, "it re-checked a bounded number of times, got " .. asked)

		-- Not purchased, an id that is not one of ours, or a player we are not tracking: the engine is not even asked.
		calls = #m.calls
		assert(passes:confirmPurchase(ANA, PASSES.DoubleLuck, false) == false, "a cancelled prompt")
		assert(passes:confirmPurchase(ANA, PASSES.DoubleLuck, "true" :: any) == false, "a flag that is not a boolean")
		assert(passes:confirmPurchase(ANA, 123456, true) == false, "somebody else's pass")
		assert(passes:confirmPurchase(ANA, "501" :: any, true) == false, "an id that is not a number")
		assert(passes:confirmPurchase(77, PASSES.DoubleLuck, true) == false, "a player with no session here")
		assert(#m.calls == calls, "none of those reached the engine")

		-- Spamming the event while a re-check runs does not multiply the engine calls.
		-- (The Fake's wait runs inside the re-check, so the outcome is kept here and asserted after it.)
		local spam: any = nil
		m.onWait = function()
			m.onWait = nil
			local during = #m.calls
			local answer = passes:confirmPurchase(ANA, PASSES.AnomalyRadar, true)
			spam = { answer = answer, asked = #m.calls - during }
		end
		passes:confirmPurchase(ANA, PASSES.AnomalyRadar, true)
		assert(spam ~= nil, "the spam case ran")
		assert(spam.answer == false, "already re-checking this pass")
		assert(spam.asked == 0, "the second event asked the engine nothing, got " .. spam.asked)
		assert(passes:has(ANA, "AnomalyRadar") == false, "still not owned")
	end,

	bought_pass_is_cached_once_the_engine_confirms = function()
		local m = marketplace()
		local passes = m.passes()
		passes:load(ANA)
		assert(passes:has(ANA, "InfiniteStorage") == false, "not owned at join")

		-- A real purchase: the engine still answers "no" at first (it caches the old answer), then "yes".
		m.onWait = function()
			if #m.waits == 2 then
				m.own(ANA, PASSES.InfiniteStorage)
			end
		end
		assert(passes:confirmPurchase(ANA, PASSES.InfiniteStorage, true) == true, "confirmed by the engine")
		assert(passes:has(ANA, "InfiniteStorage") == true, "the pass works without rejoining")
		assert(passes:has(ANA, "DoubleLuck") == false and passes:has(BETO, "InfiniteStorage") == false, "only that one")

		-- An engine error during the re-check is retried, not taken as an answer.
		m.onWait = nil
		m.own(ANA, PASSES.AnomalyRadar)
		m.failures = 1
		assert(passes:confirmPurchase(ANA, PASSES.AnomalyRadar, true) == true, "one error, then confirmed")
		-- Already owned: confirmed at once, no engine call.
		local calls = #m.calls
		assert(passes:confirmPurchase(ANA, PASSES.AnomalyRadar, true) == true and #m.calls == calls, "already cached")
	end,

	leaving_clears_the_pass_cache = function()
		local m = marketplace()
		m.own(ANA, PASSES.DoubleLuck)
		local passes = m.passes({ DoubleLuck = 501 })
		passes:load(ANA)
		assert(passes:has(ANA, "DoubleLuck") == true, "owned")
		passes:forget(ANA)
		assert(passes:has(ANA, "DoubleLuck") == false, "gone with the player")

		-- A check still in the air when the player leaves writes nothing, not even into their next session.
		m.hang = true
		local running = coroutine.create(function()
			passes:load(ANA)
		end)
		assert(coroutine.resume(running))
		passes:forget(ANA) -- they left
		m.hang = false
		m.owned[ANA] = nil -- and the next session's check says "not owned"
		assert(passes:load(ANA) == true and passes:has(ANA, "DoubleLuck") == false, "the new session: not owned")
		m.own(ANA, PASSES.DoubleLuck)
		assert(coroutine.resume(running)) -- the old check finally answers "owned"
		assert(passes:has(ANA, "DoubleLuck") == false, "the old session's answer does not leak into the new one")
		passes:forget(ANA)
		passes:forget(ANA) -- forgetting twice, or someone never seen, is harmless
		passes:forget(999)
	end,

	-- AS-042: without DataService.save no receipt can ever be granted. The service must say so when it starts, naming
	-- the products that are on sale, not at the first receipt of a player who already paid.
	a_product_on_sale_without_a_confirmed_save_is_reported = function()
		local names = Purchases.unsellable(PRODUCTS, false)
		assert(
			#names == 3
				and names[1] == "GlobalTotemBoost"
				and names[2] == "SummonCrimsonTide"
				and names[3] == "AbyssalBaitPack",
			"every product with an id above 0 is named, in the order of Purchases.PRODUCT_NAMES, got "
				.. table.concat(names, ",")
		)
		assert(#Purchases.unsellable(PRODUCTS, true) == 0, "with a save that reports its result, nothing is reported")

		-- Only a product that is really on sale counts: 0 is "not for sale yet", garbage is not an id, and a name outside
		-- the closed set of products is never one, whatever id it has.
		local mixed: any =
			{ GlobalTotemBoost = 9001, SummonCrimsonTide = 0, AbyssalBaitPack = -5, Other = 9999, More = 0 / 0 }
		local some = Purchases.unsellable(mixed, false)
		assert(#some == 1 and some[1] == "GlobalTotemBoost", "only the one on sale, got " .. table.concat(some, ","))

		-- The real config has every id at 0 until a human creates the products: nothing to report yet.
		assert(#Purchases.unsellable(MonetizationConfig.products, false) == 0, "an unsold shop warns about nothing")

		-- A broken config table never throws.
		local ok, broken = pcall(Purchases.unsellable, nil, false)
		assert(ok and #broken == 0, "a missing table is an empty report")
	end,
}
