--!strict
local ProfileStore = require("../src/shared/Profile/ProfileStore")
local MemoryStore = require("../src/shared/Profile/MemoryStore")

-- Two servers share one MemoryStore; each has its own jobId. The clock and the waits are fakes.
local function world()
	local time = 1000
	local waits: { number } = {}
	local mem = MemoryStore.new()
	local state = { onWait = nil :: (() -> ())? }
	local function server(jobId: string)
		return ProfileStore.new({
			store = mem,
			jobId = jobId,
			now = function(): number
				return time
			end,
			wait = function(seconds: number)
				table.insert(waits, seconds)
				if state.onWait then
					state.onWait()
				end
			end,
			lockTimeout = 600,
			retries = 3,
			backoff = 1,
		})
	end
	return {
		mem = mem,
		waits = waits,
		state = state,
		server = server,
		advance = function(dt: number)
			time += dt
		end,
	}
end

return {
	second_server_cannot_load_a_locked_profile = function()
		local w = world()
		local a, b = w.server("A"), w.server("B")
		local pa, errA = a:load(7)
		assert(pa ~= nil and errA == nil, "server A loads a new player")
		local pb, errB = b:load(7)
		assert(pb == nil and errB == "locked", "server B must not load a profile A holds: " .. tostring(errB))
		pa.coins = 50
		assert(a:save(7, pa), "A is unaffected and keeps saving")
		assert(a:release(7, pa), "A releases on PlayerRemoving")
		local pb2 = b:load(7)
		assert(pb2 ~= nil and pb2.coins == 50, "after the release B sees A's last data")
	end,

	stale_lock_can_be_taken_over = function()
		local w = world()
		local a, b = w.server("A"), w.server("B")
		local pa = a:load(7)
		assert(pa ~= nil)
		pa.coins = 10
		assert(a:save(7, pa), "A saved once and then crashed")
		w.advance(599)
		local early, err = b:load(7)
		assert(early == nil and err == "locked", "a lock younger than 10 minutes is respected")
		w.advance(2) -- 601 s after A's last save
		local pb = b:load(7)
		assert(pb ~= nil and pb.coins == 10, "a lock older than 10 minutes can be taken over, keeping the data")
		pb.coins = 99
		assert(b:save(7, pb), "B saves as the new owner")
		pa.coins = 5
		local ok, why = a:save(7, pa)
		assert(not ok and why == "lock_lost", "the old owner cannot overwrite B's data: " .. tostring(why))
		local c = w.server("C")
		assert(b:release(7, pb), "B releases")
		assert((c:load(7) :: any).coins == 99, "B's data survived A's late save")
	end,

	save_retries_then_reports_failure = function()
		local w = world()
		local a = w.server("A")
		local pa = a:load(7)
		assert(pa ~= nil)
		pa.coins = 77
		w.mem.calls = 0
		w.mem.failures = 100
		local ok, err = a:save(7, pa)
		assert(not ok and err == "datastore", "all attempts failed: it must say so, not pretend: " .. tostring(err))
		assert(w.mem.calls == 4, "1 try + 3 retries, got " .. w.mem.calls)
		assert(table.concat(w.waits, ",") == "1,2,4", "exponential backoff, got " .. table.concat(w.waits, ","))
		assert(pa.coins == 77, "the caller still has the profile in memory")
		w.mem.failures = 0
		assert(a:save(7, pa), "once the store is back, the same profile saves")
	end,

	save_succeeds_after_transient_failures = function()
		local w = world()
		local a = w.server("A")
		local pa = a:load(7)
		assert(pa ~= nil)
		pa.coins = 5
		w.mem.calls = 0
		w.mem.failures = 2
		assert(a:save(7, pa), "two failures then a success counts as saved")
		assert(w.mem.calls == 3, "3 calls, got " .. w.mem.calls)
		w.advance(1000)
		local fresh = w.server("Z"):load(7)
		assert(fresh ~= nil and fresh.coins == 5, "and the data really arrived")
	end,

	load_retries_when_the_datastore_throws = function()
		local w = world()
		w.mem.failures = 2
		local p, err = w.server("A"):load(1)
		assert(p ~= nil and err == nil, "a throttled load succeeds on a retry")
		w.mem.failures = 100
		local none, why = w.server("B"):load(2)
		assert(none == nil and why == "datastore", "and reports datastore when it never answers")
	end,

	load_waits_for_the_previous_server_to_release = function()
		local w = world()
		local a, b = w.server("A"), w.server("B")
		local pa = a:load(7)
		assert(pa ~= nil)
		pa.coins = 31
		-- A releases while B is waiting between attempts (a player teleporting between servers).
		w.state.onWait = function()
			a:release(7, pa)
			w.state.onWait = nil
		end
		local pb = b:load(7, { lockRetries = 3, lockWait = 2 })
		assert(pb ~= nil and pb.coins == 31, "B got the profile once A let go")
		assert(table.concat(w.waits, ",") == "2", "B waited once, got " .. table.concat(w.waits, ","))
		local c = w.server("C")
		local never, err = c:load(7, { lockRetries = 2, lockWait = 1 })
		assert(never == nil and err == "locked", "B still holds it: C gives up after its retries")
	end,

	save_never_overwrites_a_profile_it_does_not_hold = function()
		local w = world()
		local a = w.server("A")
		local pa = a:load(7)
		assert(pa ~= nil)
		local key = "Player_7"
		local record = w.mem.data[key]
		record.lockedBy = "B"
		record.profile.coins = 123
		pa.coins = 1
		local ok, err = a:save(7, pa)
		assert(not ok and err == "lock_lost", "refused")
		assert(
			w.mem.data[key].profile.coins == 123 and w.mem.data[key].lockedBy == "B",
			"the other server's record is intact"
		)
		local releasedOk, releasedErr = a:release(7, pa)
		assert(not releasedOk and releasedErr == "lock_lost", "release is refused too")
		assert(w.mem.data[key].lockedBy == "B", "and does not free B's lock")
	end,

	a_profile_from_a_newer_version_is_neither_loaded_nor_touched = function()
		local w = world()
		w.mem.data["Player_9"] = { lockedBy = nil, profile = { version = 99, coins = 5 } }
		local p, err = w.server("A"):load(9)
		assert(p == nil and err == "unreadable", "refused: " .. tostring(err))
		assert(
			w.mem.data["Player_9"].profile.version == 99 and w.mem.data["Player_9"].lockedBy == nil,
			"left exactly as found"
		)
	end,

	save_refreshes_the_lock_so_a_live_server_is_never_stale = function()
		local w = world()
		local a, b = w.server("A"), w.server("B")
		local pa = a:load(7)
		assert(pa ~= nil)
		w.advance(500)
		assert(a:save(7, pa), "auto-save")
		w.advance(200) -- 700 s since the load, 200 s since the save
		local pb, err = b:load(7)
		assert(pb == nil and err == "locked", "the lock follows the last save, not the first load")
	end,

	a_new_player_round_trips_through_the_store = function()
		local w = world()
		local a = w.server("A")
		local pa = a:load(3)
		assert(pa ~= nil and pa.version == 1 and pa.coins == 0, "default v1 profile")
		pa.coins = 12
		pa.inventory[1] = { id = "x", speciesId = "NeonRay", kg = 20, mutationId = "Normal", value = 55, caughtAt = 5 }
		assert(a:release(3, pa))
		local back = w.server("B"):load(3)
		assert(back ~= nil and back.coins == 12 and back.inventory[1].speciesId == "NeonRay", "everything came back")
		assert(back ~= pa, "a copy, not the same table")
	end,

	a_late_release_from_an_old_session_cannot_overwrite_the_new_one_on_the_same_server = function()
		local w = world()
		local a = w.server("J")
		local p1 = a:load(7)
		assert(p1 ~= nil)
		p1.coins = 0
		-- The player left and the final save hits a failing store; while it waits to retry, they rejoin this server.
		w.mem.failures = 1
		local rejoined: any, rejoinErr: string? = "unset", nil
		w.state.onWait = function()
			rejoined, rejoinErr = a:load(7)
			w.state.onWait = nil
		end
		assert(a:release(7, p1), "the old session's final save eventually lands")
		assert(
			rejoined == nil and rejoinErr == "locked",
			"a rejoin must wait for the old session to finish: " .. tostring(rejoinErr)
		)
		local p2 = a:load(7)
		assert(p2 ~= nil, "once the old session released, the same server can load again")
		p2.coins = 500
		assert(a:save(7, p2), "the new session saves")
		local ok, why = a:save(7, p1)
		assert(not ok and why == "lock_lost", "the old session's profile can no longer write: " .. tostring(why))
		assert(a:release(7, p2), "the new session releases")
		assert((w.server("K"):load(7) :: any).coins == 500, "the new session's progress survived")
	end,

	a_session_that_lost_a_stale_lock_on_the_same_server_cannot_write = function()
		local w = world()
		local a = w.server("J")
		local p1 = a:load(7)
		assert(p1 ~= nil)
		w.advance(601)
		local p2 = a:load(7)
		assert(p2 ~= nil, "a stale lock can be taken over, even by the same server")
		p2.coins = 40
		local ok, why = a:save(7, p1)
		assert(not ok and why == "lock_lost", "the first session is no longer the owner: " .. tostring(why))
		assert(a:save(7, p2), "the second session is")
	end,

	a_corrupt_lock_timestamp_counts_as_stale_instead_of_locking_the_player_out = function()
		local w = world()
		w.mem.data["Player_5"] = { lockedBy = "B", lockedAt = "yesterday", profile = { version = 1, coins = 3 } }
		local p = w.server("A"):load(5)
		assert(p ~= nil and p.coins == 3, "a lock with a bad timestamp is taken over")
		w.mem.data["Player_6"] = { lockedBy = "B", lockedAt = math.huge, profile = { version = 1, coins = 4 } }
		local q = w.server("A"):load(6)
		assert(q ~= nil and q.coins == 4, "so is one that never expires")
	end,

	a_load_that_was_applied_but_errored_is_not_locked_out_by_its_own_lock = function()
		-- The store applied the write (the lock is taken) and then reported an error: the retry meets its own lock.
		local w = world()
		local applied = false
		local flaky = {
			UpdateAsync = function(_self: any, key: string, transform: (any) -> any): any
				local result = w.mem:UpdateAsync(key, transform)
				if not applied then
					applied = true
					error("simulated: the write was applied but the call reported an error")
				end
				return result
			end,
		}
		local time = 1000
		local store = ProfileStore.new({
			store = flaky,
			jobId = "A",
			now = function(): number
				return time
			end,
			wait = function() end,
			retries = 3,
		})
		local profile, err = store:load(7)
		assert(profile ~= nil and err == nil, "the retry must recognise its own lock, got " .. tostring(err))
		assert(w.mem.data["Player_7"].lockedBy == "A", "and the lock is still ours")
		profile.coins = 9
		assert(store:save(7, profile), "so the session can save")
		local other, otherErr = w.server("B"):load(7)
		assert(other == nil and otherErr == "locked", "another server is still kept out")
	end,

	a_lock_dated_in_the_future_counts_as_stale = function()
		local w = world() -- the clock reads 1000
		-- A little ahead is clock skew between servers: still a real lock.
		w.mem.data["Player_1"] = { lockedBy = "B", lockedAt = 1100, profile = { version = 1, coins = 1 } }
		local near, err = w.server("A"):load(1)
		assert(near == nil and err == "locked", "a lock a few minutes ahead is still honoured")
		-- Far ahead is a corrupt record or a broken clock: it would lock the player out until then.
		w.mem.data["Player_2"] = { lockedBy = "B", lockedAt = 1000 + 100000, profile = { version = 1, coins = 2 } }
		local far = w.server("A"):load(2)
		assert(far ~= nil and far.coins == 2, "a lock dated far in the future counts as stale")
	end,
}
