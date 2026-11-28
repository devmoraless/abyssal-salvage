--!strict
local Leaderboard = require("../src/shared/Leaderboard")
local Remotes = require("../src/shared/Remotes")
local Profile = require("../src/shared/Profile")
local CreaturesConfig = require("../src/shared/Config/CreaturesConfig")

local function catch(speciesId: string, kg: number, mutationId: string?): any
	return { speciesId = speciesId, kg = kg, mutationId = mutationId }
end

-- A board on a clock the test moves by hand.
local function newBoard(): (any, { now: number })
	local time = { now = 1000 }
	local board = Leaderboard.new({
		clock = function()
			return time.now
		end,
	})
	return board, time
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

local function weights(top: { any }): string
	local out = {}
	for _, row in top do
		table.insert(out, tostring(row.kg))
	end
	return table.concat(out, ",")
end

-- A board that knows the real species table, as LeaderboardService builds it.
local function strictBoard(): (any, { now: number })
	local time = { now = 1000 }
	local board = Leaderboard.new({
		clock = function()
			return time.now
		end,
		species = CreaturesConfig.byId,
	})
	return board, time
end

-- A whole FishInstance, as Profile.addCatch stores it.
local function stored(id: string, speciesId: string, kg: number, mutationId: string): any
	return { id = id, speciesId = speciesId, kg = kg, mutationId = mutationId, value = 10, caughtAt = 1000 }
end

return {
	keeps_the_five_heaviest_catches = function()
		local board = newBoard()
		assert(#board:top() == 0, "an empty server has an empty board")
		local kgs = { 40, 900, 12, 310, 75, 2200, 150 }
		for i, kg in kgs do
			board:join(i, "Player" .. i)
			assert(board:report(i, catch("NeonRay", kg, "Normal")) == true, "a first catch is the player's best")
		end
		local top = board:top()
		assert(#top == Leaderboard.TOP_SIZE and #top == 5, "only five rows: " .. #top)
		assert(weights(top) == "2200,900,310,150,75", "heaviest first: " .. weights(top))
		assert(top[1].name == "Player6" and top[2].name == "Player2", "each row carries who caught it")
		assert(top[1].speciesId == "NeonRay" and top[1].mutationId == "Normal", "and what it was")

		-- One row per player: a lighter catch of someone on the board changes nothing...
		assert(board:report(6, catch("LanternFish", 10, "Normal")) == false, "a lighter catch is not a new best")
		assert(weights(board:top()) == "2200,900,310,150,75", "the board keeps the heavier one")
		-- ...and a heavier one replaces their row instead of adding a second.
		assert(board:report(5, catch("VoidDragon", 5000, "Colossal")) == true, "a heavier catch is a new best")
		top = board:top()
		assert(weights(top) == "5000,2200,900,310,150", "the player moved up: " .. weights(top))
		assert(top[1].name == "Player5" and top[1].speciesId == "VoidDragon" and top[1].mutationId == "Colossal")
		local seen = {}
		for _, row in top do
			assert(seen[row.name] == nil, row.name .. " appears twice")
			seen[row.name] = true
		end

		-- Someone outside the top five gets in by beating the fifth.
		assert(board:report(3, catch("SunkenRelic", 151, "Corrupt")) == true)
		assert(weights(board:top()) == "5000,2200,900,310,151", "the fifth was pushed out: " .. weights(board:top()))
		-- A tie does not move whoever was there first.
		assert(board:report(1, catch("SunkenRelic", 151, "Normal")) == true)
		top = board:top()
		assert(top[5].name == "Player3", "on a tie the earlier catch stays ahead: " .. top[5].name)

		-- What top() returns is a copy: changing it cannot change the board.
		top[1].kg = 1
		table.clear(top)
		assert(weights(board:top()) == "5000,2200,900,310,151", "the board is not reachable through top()")
	end,

	a_player_leaving_drops_from_the_board = function()
		local board = newBoard()
		for i, kg in { 600, 500, 400, 300, 200, 100 } do
			board:join(i, "Player" .. i)
			board:report(i, catch("AstralJelly", kg, "Normal"))
		end
		assert(weights(board:top()) == "600,500,400,300,200")
		board:leave(2)
		local top = board:top()
		assert(weights(top) == "600,400,300,200,100", "the row is gone and the sixth moved up: " .. weights(top))
		for _, row in top do
			assert(row.name ~= "Player2", "the player who left is still on the board")
		end
		assert(board:titleOf(2) == nil and board:heaviestKg(2) == nil, "nothing is kept about a player who left")
		-- A catch reported for someone who is not here (a late callback) does not bring them back.
		assert(board:report(2, catch("VoidDragon", 6000, "Normal")) == false, "a player who left cannot report")
		assert(weights(board:top()) == "600,400,300,200,100", "and the board did not change")
		board:leave(2) -- leaving twice is harmless
		board:leave(999) -- and so is someone who never joined
		for i = 1, 6 do
			board:leave(i)
		end
		assert(#board:top() == 0, "everyone left: the board is empty")
		-- Rejoining starts clean: the old catch does not come back by itself.
		board:join(1, "Player1")
		assert(#board:top() == 0 and board:heaviestKg(1) == 0, "a rejoin starts without a catch")
	end,

	title_follows_the_thresholds = function()
		-- The default table (To validate): by the weight of the player's heaviest catch.
		local expected: { { any } } = {
			{ 0, "Novato del Muelle" },
			{ 99.9, "Novato del Muelle" },
			{ 100, "Buzo Veterano" },
			{ 499.9, "Buzo Veterano" },
			{ 500, "Cazador Abisal" },
			{ 1999.9, "Cazador Abisal" },
			{ 2000, "Señor del Vacío" },
			{ 6500, "Señor del Vacío" },
		}
		for _, case in expected do
			local got = Leaderboard.title(case[1])
			assert(got == case[2], case[1] .. " kg should be " .. case[2] .. ", got " .. tostring(got))
		end
		assert(#Leaderboard.TITLE_THRESHOLDS == 4, "the four titles of the GDD")
		-- A weight that is not a usable number gets the first title, never an error.
		for _, bad in { -5, 0 / 0, math.huge, -math.huge, "900" :: any, false :: any } do
			assert(Leaderboard.title(bad) == "Novato del Muelle", "hostile weight " .. tostring(bad))
		end
		assert(Leaderboard.title(nil :: any) == "Novato del Muelle", "no weight at all")
		-- The thresholds are a parameter (a Config table can replace the default), in any order.
		local custom = { { minKg = 50, title = "B" }, { minKg = 0, title = "A" }, { minKg = 700, title = "C" } }
		assert(Leaderboard.title(49, custom) == "A" and Leaderboard.title(50, custom) == "B")
		assert(Leaderboard.title(699, custom) == "B" and Leaderboard.title(700, custom) == "C")
		assert(Leaderboard.title(10, { { minKg = 20, title = "Only" } }) == "Only", "below every threshold: the lowest")

		-- On a board the title follows the player's heaviest catch.
		local board = newBoard()
		assert(board:titleOf(1) == nil, "no title for someone who is not here")
		board:join(1, "Ana")
		assert(board:titleOf(1) == "Novato del Muelle", "a player without a catch is a novice")
		board:report(1, catch("SpectralSquid", 120, "Normal"))
		assert(board:titleOf(1) == "Buzo Veterano")
		board:report(1, catch("LanternFish", 5, "Normal"))
		assert(board:titleOf(1) == "Buzo Veterano", "a lighter catch does not take a title away")
		board:report(1, catch("VoidDragon", 2500, "Corrupt"))
		assert(board:titleOf(1) == "Señor del Vacío" and board:heaviestKg(1) == 2500)
		local other = Leaderboard.new({
			clock = function()
				return 0
			end,
			thresholds = custom,
		})
		other:join(1, "Ana")
		other:report(1, catch("NeonRay", 60, "Normal"))
		assert(other:titleOf(1) == "B", "a board uses the thresholds it was given")
	end,

	update_goes_out_at_most_once_a_second = function()
		local board, time = newBoard()
		assert(board:flush() == nil and board:waitSeconds() == nil, "nothing to say about an empty board")
		board:join(1, "Ana")
		assert(board:flush() == nil, "joining without a catch changes nothing on the board")
		board:report(1, catch("NeonRay", 30, "Normal"))
		assert(board:waitSeconds() == 0, "the first change may go out at once")
		local first = board:flush()
		assert(first ~= nil and #first.top == 1 and first.top[1].kg == 30, "the first change goes out")
		assert(board:flush() == nil and board:waitSeconds() == nil, "nothing new: nothing goes out")

		-- Ten changes in the same half second: none of them goes out before the second is over.
		for i = 1, 10 do
			time.now += 0.05
			board:report(1, catch("NeonRay", 30 + i, "Normal"))
			assert(board:flush() == nil, "a second update inside the window at +" .. i * 0.05)
		end
		local wait = board:waitSeconds()
		assert(wait ~= nil and math.abs(wait - 0.5) < 1e-6, "half the window is left: " .. tostring(wait))
		time.now += 0.49
		assert(board:flush() == nil, "still inside the window")
		time.now += 0.01
		local second = board:flush()
		assert(second ~= nil and second.top[1].kg == 40, "one update with the latest state when the window ends")
		assert(board:flush() == nil, "and only one")

		-- Count over a long burst: a change every 100 ms for 10 s can never produce more than one update a second.
		local sent, lastAt = 0, -math.huge
		for i = 1, 100 do
			time.now += 0.1
			board:report(1, catch("NeonRay", 100 + i, "Normal"))
			if board:flush() then
				assert(time.now - lastAt >= Leaderboard.MIN_INTERVAL_SECONDS - 1e-6, "two updates too close")
				sent, lastAt = sent + 1, time.now
			end
		end
		assert(sent >= 9 and sent <= 10, "about one a second over ten seconds: " .. sent)
	end,

	a_change_inside_the_window_goes_out_when_it_ends = function()
		local board, time = newBoard()
		board:join(1, "Ana")
		board:join(2, "Beto")
		board:report(1, catch("NeonRay", 30, "Normal"))
		assert(board:flush() ~= nil)
		time.now += 0.2
		board:report(2, catch("AstralJelly", 90, "Bioluminescent"))
		assert(board:flush() == nil, "inside the window")
		local wait = board:waitSeconds()
		assert(wait ~= nil and math.abs(wait - 0.8) < 1e-6, "the caller is told how long to wait: " .. tostring(wait))
		time.now += 0.8
		local late = board:flush()
		assert(late ~= nil and #late.top == 2 and late.top[1].name == "Beto", "the change was kept, not lost")
		-- A player leaving is a change too, and it also waits for the window.
		time.now += 0.3
		board:leave(2)
		assert(board:flush() == nil and board:waitSeconds() ~= nil, "the leave is pending")
		time.now += 0.7
		local afterLeave = board:flush()
		assert(afterLeave ~= nil and #afterLeave.top == 1 and afterLeave.top[1].name == "Ana")
		-- A clock that jumps back never blocks the board for more than one window.
		board:report(1, catch("NeonRay", 60, "Normal"))
		time.now -= 500
		local stuck = board:waitSeconds()
		assert(stuck ~= nil and stuck <= Leaderboard.MIN_INTERVAL_SECONDS, "a clock going back: " .. tostring(stuck))
		assert(board:flush() ~= nil, "and the update still goes out")
		-- A broken clock sends nothing and asks to try again in a window.
		board:report(1, catch("NeonRay", 61, "Normal"))
		time.now = 0 / 0
		assert(board:flush() == nil, "a broken clock sends nothing")
		assert(board:waitSeconds() == Leaderboard.MIN_INTERVAL_SECONDS, "and asks to try again in a window")
	end,

	nothing_goes_out_when_the_top_did_not_change = function()
		local board, time = newBoard()
		for i, kg in { 600, 500, 400, 300, 200 } do
			board:join(i, "Player" .. i)
			board:report(i, catch("AstralJelly", kg, "Normal"))
		end
		assert(board:flush() ~= nil)
		time.now += 5
		-- A sixth player below the fifth, a lighter catch and that player's leave: the five rows are the same.
		board:join(6, "Player6")
		board:report(6, catch("LanternFish", 9, "Normal"))
		board:report(1, catch("LanternFish", 9, "Normal"))
		assert(board:waitSeconds() == nil and board:flush() == nil, "the top five did not change")
		board:leave(6)
		assert(board:flush() == nil, "someone outside the top five left")
		-- A change undone before it went out is not a change (the clients already show this board).
		board:join(7, "Player7")
		board:report(7, catch("VoidDragon", 3000, "Normal"))
		board:leave(7)
		assert(board:waitSeconds() == nil and board:flush() == nil, "back to what was sent")
		-- A rename of someone on the board is a change.
		board:join(1, "Renamed")
		local renamed = board:flush()
		assert(renamed ~= nil and renamed.top[1].name == "Renamed" and renamed.top[1].kg == 600, "the catch stays")
	end,

	hostile_catches_are_refused = function()
		local board = newBoard()
		board:join(1, "Ana")
		local bad: { any } = {
			false,
			"fish",
			42,
			{},
			{ speciesId = "NeonRay" },
			{ kg = 10 },
			{ speciesId = "", kg = 10 },
			{ speciesId = 7, kg = 10 },
			{ speciesId = "NeonRay", kg = "10" },
			{ speciesId = "NeonRay", kg = 0 },
			{ speciesId = "NeonRay", kg = -3 },
			{ speciesId = "NeonRay", kg = 0 / 0 },
			{ speciesId = "NeonRay", kg = math.huge },
			{ speciesId = "NeonRay", kg = 10, mutationId = 5 },
		}
		for i, value in bad do
			assert(board:report(1, value) == false, "bad catch #" .. i .. " was accepted")
		end
		assert(board:report(1, nil) == false, "nil is not a catch")
		assert(#board:top() == 0 and board:heaviestKg(1) == 0, "nothing reached the board")
		-- The board copies only the fields it shows: nothing else of a FishInstance travels to other players.
		local fish = { id = "guid", speciesId = "NeonRay", kg = 20, mutationId = "Corrupt", value = 999, caughtAt = 5 }
		assert(board:report(1, fish) == true)
		fish.kg = 9999 -- changing the caller's table afterwards does not change the board
		local row = board:top()[1]
		assert(row.kg == 20 and count(row) == 4, "only name, speciesId, kg and mutationId: " .. count(row))
		-- A name that is not a usable string never reaches a label.
		board:join(2, nil :: any)
		board:join(3, "")
		board:report(2, catch("NeonRay", 50, "Normal"))
		board:report(3, catch("NeonRay", 60, "Normal"))
		for _, r in board:top() do
			assert(type(r.name) == "string" and r.name ~= "", "every row has a printable name")
		end

		-- (re-review) A board that knows the species table refuses what the game cannot produce: a species that is not
		-- in CreaturesConfig, and a weight outside that species' range (Rng rolls inside it; nothing multiplies a weight).
		local strict = strictBoard()
		strict:join(1, "Ana")
		assert(strict:report(1, { speciesId = "NoSuchFish", kg = 1e300 }) == false, "an unknown species was accepted")
		assert(strict:report(1, catch("NoSuchFish", 50, "Normal")) == false, "an unknown species with a sane weight")
		assert(strict:report(1, catch("VoidDragon", 1e300, "Normal")) == false, "a weight far over the species range")
		local dragon = CreaturesConfig.byId.VoidDragon
		assert(strict:report(1, catch("VoidDragon", dragon.maxKg + 0.01, "Colossal")) == false, "just over the maximum")
		assert(strict:report(1, catch("VoidDragon", dragon.minKg - 0.01, "Normal")) == false, "just under the minimum")
		assert(strict:report(1, catch("NeonRay", 900, "Normal")) == false, "a ray cannot weigh 900 kg")
		assert(#strict:top() == 0 and strict:heaviestKg(1) == 0, "nothing reached the strict board")
		-- Every weight the RNG can roll is accepted, both ends included, for every species.
		for _, species in CreaturesConfig.list do
			local each = strictBoard()
			each:join(1, "Ana")
			assert(each:report(1, catch(species.id, species.minKg, "Normal")) == true, species.id .. " at its minimum")
			assert(
				each:report(1, catch(species.id, species.maxKg, "Colossal")) == true,
				species.id .. " at its maximum"
			)
			assert(each:top()[1].kg == species.maxKg)
		end
	end,

	seed_comes_from_the_profile_records = function()
		assert(Leaderboard.bestFromProfile(nil) == nil and Leaderboard.bestFromProfile({}) == nil, "no profile")
		assert(Leaderboard.bestFromProfile({ records = {}, inventory = {} }) == nil, "a new player has no catch")
		local profile: any = {
			records = { LanternFish = 12, VoidDragon = 4100.5, NeonRay = 60 },
			inventory = {
				{ id = "a", speciesId = "NeonRay", kg = 60, mutationId = "Corrupt", value = 1, caughtAt = 1 },
				{
					id = "b",
					speciesId = "VoidDragon",
					kg = 900,
					mutationId = "Bioluminescent",
					value = 1,
					caughtAt = 1,
				},
			},
		}
		local best = Leaderboard.bestFromProfile(profile)
		assert(best ~= nil and best.speciesId == "VoidDragon" and best.kg == 4100.5, "the heaviest record")
		-- The record fish was sold: its mutation is unknown, and it is not invented.
		assert(best.mutationId == nil, "an unknown mutation stays unknown: " .. tostring(best.mutationId))
		table.insert(
			profile.inventory,
			{ id = "c", speciesId = "VoidDragon", kg = 4100.5, mutationId = "Colossal", value = 1, caughtAt = 1 }
		)
		best = Leaderboard.bestFromProfile(profile)
		assert(best ~= nil and best.mutationId == "Colossal", "the record fish is still in the inventory")
		-- Damaged records are skipped, never an error.
		local damaged: any = { records = { A = "x", B = -1, C = 0 / 0, D = math.huge, [5] = 10, E = 7 }, inventory = 3 }
		best = Leaderboard.bestFromProfile(damaged)
		assert(best ~= nil and best.speciesId == "E" and best.kg == 7, "only the usable record counts")
		-- Two records with the same weight: always the same answer.
		local tie: any = { records = { Zeta = 50, Alpha = 50 } }
		for _ = 1, 5 do
			local picked = Leaderboard.bestFromProfile(tie)
			assert(picked ~= nil and picked.speciesId == "Alpha", "a tie is broken by name")
		end
		-- A seed goes on the board like any catch.
		local board = newBoard()
		board:join(1, "Ana")
		assert(board:report(1, Leaderboard.bestFromProfile(profile)) == true)
		assert(board:top()[1].kg == 4100.5 and board:titleOf(1) == "Señor del Vacío")
	end,

	payload_matches_the_remote_contract = function()
		assert(Remotes.events.LeaderboardUpdated == "LeaderboardUpdated", "the remote is declared")
		assert(Remotes.direction.LeaderboardUpdated == "S2C_ALL", "and goes to every client")
		local board = newBoard()
		assert(count(board:snapshot()) == 1 and #board:snapshot().top == 0, "an empty board is { top = {} }")
		for i = 1, 7 do
			board:join(i, "Player" .. i)
			board:report(i, catch("NeonRay", i * 10, if i % 2 == 0 then "Corrupt" else nil))
		end
		local payload = board:flush()
		assert(payload ~= nil and count(payload) == 1, "the payload is { top }")
		assert(#payload.top == 5, "five rows at most")
		for _, row in payload.top do
			assert(type(row.name) == "string" and type(row.speciesId) == "string" and type(row.kg) == "number")
			assert(row.mutationId == nil or type(row.mutationId) == "string")
			for key in row do
				assert(
					key == "name" or key == "speciesId" or key == "kg" or key == "mutationId",
					"a field outside the contract: " .. tostring(key)
				)
			end
		end
		-- snapshot() is what a client that has just joined gets: the same shape, and it does not consume the update.
		board:report(1, catch("NeonRay", 500, "Normal"))
		local snapshot = board:snapshot()
		assert(snapshot.top[1].kg == 500 and #snapshot.top == 5)
		assert(board:waitSeconds() ~= nil, "the pending update is still pending")
	end,

	row_text_is_plain_and_in_spanish = function()
		local names = { species = "Void Dragon", mutation = "Colossal" }
		local row = { name = "Ana", speciesId = "VoidDragon", kg = 4100.46, mutationId = "Colossal" }
		local text = Leaderboard.rowText(1, row, names)
		assert(text == "1. Ana · Void Dragon (Colossal) · 4100.5 kg", text)
		-- A Normal or unknown mutation is not written; an unknown species falls back to its id.
		local plain = { name = "Beto", speciesId = "NeonRay", kg = 20, mutationId = "Normal" }
		text = Leaderboard.rowText(2, plain, { species = "Neon Manta Ray", mutation = "Normal" })
		assert(text == "2. Beto · Neon Manta Ray · 20.0 kg", text)
		local unknown = { name = "Caro", speciesId = "Mystery", kg = 7.5 }
		text = Leaderboard.rowText(3, unknown)
		assert(text == "3. Caro · Mystery · 7.5 kg", text)
		-- Markup in a display name is text, not markup: the row is built to be shown with RichText off.
		local sneaky = { name = "<b>x</b>", speciesId = "NeonRay", kg = 1, mutationId = "Normal" }
		text = Leaderboard.rowText(4, sneaky, { species = "Neon Manta Ray" })
		assert(text == "4. <b>x</b> · Neon Manta Ray · 1.0 kg", text)
		assert(Leaderboard.RICH_TEXT == false, "labels that show these strings must keep RichText off")
		assert(Leaderboard.TEXT.header == "Mayores capturas del servidor", "the header is in Spanish")
		assert(Leaderboard.TEXT.empty == "Aún no hay capturas", "and so is the empty board")
	end,

	-- The reviewer's reproduction: a catch stored with the real Profile.addCatch is picked up from the live profile.
	a_catch_stored_in_the_profile_reaches_the_board = function()
		local board = strictBoard()
		local profile = Profile.default()
		board:join(1, "Ana")
		assert(board:refresh(1, profile) == false, "a new profile has nothing to show")
		assert(#board:top() == 0 and board:titleOf(1) == "Novato del Muelle")
		local added = Profile.addCatch(profile, stored("f1", "VoidDragon", 2500, "Corrupt"))
		assert(added.ok == true, "the profile took the catch")
		assert(#board:top() == 0, "the board has not looked at the profile yet")
		assert(board:refresh(1, profile) == true, "the refresh sees the new record")
		local row = board:top()[1]
		assert(
			row ~= nil and row.name == "Ana" and row.speciesId == "VoidDragon" and row.kg == 2500,
			"the row is there"
		)
		assert(row.mutationId == "Corrupt", "with its mutation: the fish is in the inventory")
		assert(board:titleOf(1) == "Señor del Vacío", "and the title follows: " .. tostring(board:titleOf(1)))
		local payload = board:flush()
		assert(payload ~= nil and payload.top[1].kg == 2500, "the change goes out")
		-- Nothing new in the profile: the next ticks do nothing and send nothing.
		for _ = 1, 3 do
			assert(board:refresh(1, profile) == false, "an unchanged profile is not a change")
		end
		assert(board:waitSeconds() == nil and board:flush() == nil)
		-- A heavier catch of another species takes the row.
		assert(Profile.addCatch(profile, stored("f2", "VoidDragon", 6000, "Colossal")).ok)
		assert(board:refresh(1, profile) == true)
		assert(board:top()[1].kg == 6000 and board:top()[1].mutationId == "Colossal" and #board:top() == 1)
	end,

	a_lighter_catch_in_the_profile_changes_nothing = function()
		local board, time = strictBoard()
		local profile = Profile.default()
		board:join(1, "Ana")
		assert(Profile.addCatch(profile, stored("f1", "SpectralSquid", 300, "Normal")).ok)
		assert(board:refresh(1, profile) == true and board:titleOf(1) == "Buzo Veterano")
		assert(board:flush() ~= nil)
		time.now += 5
		-- A lighter fish of the same species, and a first (record) catch of a lighter species.
		assert(Profile.addCatch(profile, stored("f2", "SpectralSquid", 200, "Colossal")).ok)
		local second = Profile.addCatch(profile, stored("f3", "LanternFish", 12, "Corrupt"))
		assert(second.ok and second.isRecord == true, "a record for its species, not for the player")
		assert(board:refresh(1, profile) == false, "neither is the player's heaviest")
		local row = board:top()[1]
		assert(row.speciesId == "SpectralSquid" and row.kg == 300 and row.mutationId == "Normal", "the row is the same")
		assert(board:titleOf(1) == "Buzo Veterano" and board:waitSeconds() == nil and board:flush() == nil)
	end,

	selling_the_record_fish_keeps_the_row = function()
		local board, time = strictBoard()
		local profile = Profile.default()
		board:join(1, "Ana")
		assert(Profile.addCatch(profile, stored("f1", "CrystalLeviathan", 1200, "Bioluminescent")).ok)
		assert(board:refresh(1, profile) == true)
		assert(board:flush() ~= nil)
		time.now += 5
		-- Selling takes the fish out of the inventory; the record stays in the profile.
		table.clear(profile.inventory)
		assert(profile.records.CrystalLeviathan == 1200, "records survive a sale")
		assert(board:refresh(1, profile) == false, "a sale is not a change for the board")
		local row = board:top()[1]
		assert(row ~= nil and row.kg == 1200, "the row is still there")
		assert(row.mutationId == "Bioluminescent", "and keeps the mutation it was caught with during this session")
		assert(board:titleOf(1) == "Cazador Abisal" and board:flush() == nil, "nothing is sent")
		-- After a rejoin the row comes back from the record alone: the weight is known, the mutation is not.
		board:leave(1)
		board:join(1, "Ana")
		assert(board:refresh(1, profile) == true)
		row = board:top()[1]
		assert(
			row.speciesId == "CrystalLeviathan" and row.kg == 1200 and row.mutationId == nil,
			"unknown, not invented"
		)
	end,

	a_reported_catch_seen_again_by_the_refresh_is_not_sent_twice = function()
		-- report() first (an event-driven caller), then the timer reads the same catch from the profile.
		local board, time = strictBoard()
		local profile = Profile.default()
		board:join(1, "Ana")
		local fish = stored("f1", "ChronosAnomaly", 2100, "Corrupt")
		assert(Profile.addCatch(profile, fish).ok)
		assert(board:report(1, fish) == true)
		assert(board:flush() ~= nil, "one broadcast")
		time.now += 5
		assert(board:refresh(1, profile) == false, "the refresh finds what report already said")
		assert(#board:top() == 1 and board:waitSeconds() == nil and board:flush() == nil, "no second row or broadcast")
		-- The other order: the timer first, then a late report of the same fish.
		local fish2 = stored("f2", "VoidDragon", 5000, "Colossal")
		assert(Profile.addCatch(profile, fish2).ok)
		assert(board:refresh(1, profile) == true)
		assert(board:flush() ~= nil)
		time.now += 5
		assert(board:report(1, fish2) == false, "the same catch again is not a new best")
		assert(#board:top() == 1 and board:top()[1].kg == 5000 and board:flush() == nil)
	end,

	refresh_ignores_players_who_are_not_here = function()
		local board = strictBoard()
		local profile = Profile.default()
		assert(Profile.addCatch(profile, stored("f1", "VoidDragon", 3000, "Normal")).ok)
		assert(board:refresh(1, profile) == false, "never joined")
		board:join(1, "Ana")
		assert(board:refresh(1, nil) == false, "the profile is not loaded")
		assert(board:refresh(1, 5 :: any) == false and board:refresh(1, {}) == false, "not a profile")
		assert(board:refresh(nil, profile) == false, "no player")
		assert(board:refresh(1, profile) == true)
		board:leave(1)
		board:leave(1) -- leaving twice is harmless
		assert(board:refresh(1, profile) == false, "a tick that lands after the leave does not bring them back")
		assert(#board:top() == 0 and board:titleOf(1) == nil)
	end,

	a_stored_record_is_never_refused = function()
		-- The profile is written by the server (Profile.addCatch, from the RNG): its records are trusted even when
		-- today's species table would refuse the same catch through report(), as after a balance change.
		local time = { now = 0 }
		local narrow = Leaderboard.new({
			clock = function()
				return time.now
			end,
			species = { NeonRay = { minKg = 16, maxKg = 30 } },
		})
		local profile = Profile.default()
		assert(Profile.addCatch(profile, stored("f1", "NeonRay", 68, "Normal")).ok) -- legal when it was caught
		assert(Profile.addCatch(profile, stored("f2", "SunkenRelic", 50, "Normal")).ok) -- a species since removed
		narrow:join(1, "Ana")
		assert(narrow:report(1, stored("f1", "NeonRay", 68, "Normal")) == false, "report() uses today's range")
		assert(narrow:refresh(1, profile) == true, "the stored record is shown")
		assert(narrow:top()[1].kg == 68 and narrow:top()[1].speciesId == "NeonRay")
		-- And with the real config every catch the RNG can produce survives a store and a refresh.
		for _, species in CreaturesConfig.list do
			local board = strictBoard()
			local each = Profile.default()
			board:join(1, "Ana")
			assert(Profile.addCatch(each, stored("x", species.id, species.maxKg, "Colossal")).ok)
			assert(board:refresh(1, each) == true and board:top()[1].kg == species.maxKg, species.id)
		end
	end,
}
