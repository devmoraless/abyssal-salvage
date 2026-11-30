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

-- AS-038 (forced saves). One server whose store calls can be held "in flight". A job is a forced save running in its
-- own coroutine: inside a job every wait and every held store call yields, and `step` lets it run to its next stop.
-- On the test's own thread a wait only moves the clock. `maxInFlight` is how many UpdateAsync calls ran at once.
local function forcedWorld(overrides: { [string]: any }?)
	local time = 1000
	local waits: { number } = {}
	local mem = MemoryStore.new()
	local jobs: { [thread]: boolean } = {}
	local state = { hold = false, inFlight = 0, maxInFlight = 0 }
	mem.onCall = function()
		if state.hold and jobs[coroutine.running()] then
			coroutine.yield()
		end
	end
	local counting = {
		UpdateAsync = function(_self: any, key: string, transform: (any) -> any): any
			state.inFlight += 1
			state.maxInFlight = math.max(state.maxInFlight, state.inFlight)
			local ok, result = pcall(mem.UpdateAsync, mem, key, transform)
			state.inFlight -= 1
			if not ok then
				error(result, 0)
			end
			return result
		end,
	}
	local settings: { [string]: any } = {
		store = counting,
		jobId = "A",
		now = function(): number
			return time
		end,
		wait = function(seconds: number)
			table.insert(waits, seconds)
			time += seconds
			if jobs[coroutine.running()] then
				coroutine.yield()
			end
		end,
		retries = 1,
		backoff = 1,
	}
	for name, value in overrides or {} do
		settings[name] = value
	end
	local function step(job: any)
		assert(not job.done, "the job already ended")
		local ok, err = coroutine.resume(job.thread)
		assert(ok, "the job threw: " .. tostring(err))
	end
	local function start(fn: () -> (any, any)): any
		local job = { done = false, ok = nil :: any, reason = nil :: any, thread = nil :: any }
		job.thread = coroutine.create(function()
			job.ok, job.reason = fn()
			job.done = true
		end)
		jobs[job.thread] = true
		step(job)
		return job
	end
	local function finish(job: any)
		local steps = 0
		while not job.done do
			step(job)
			steps += 1
			assert(steps < 2000, "the job never ended")
		end
	end
	return {
		mem = mem,
		waits = waits,
		state = state,
		settings = settings,
		store = ProfileStore.new(settings :: any),
		start = start,
		step = step,
		finish = finish,
		now = function(): number
			return time
		end,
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

	-- ── AS-038: a save that reports its result (ProfileStore.forceSave, behind DataService.save) ──────────────────

	save_reports_true_only_after_a_write_with_the_lock_held = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		p.purchases["R1"] = false -- what ProcessReceipt does before it asks for the save
		w.state.hold = true
		local job = w.start(function()
			return w.store:forceSave(7, p)
		end)
		assert(not job.done, "no answer while the write is still in flight")
		assert(w.mem.data["Player_7"].profile.purchases["R1"] == nil, "and nothing is on disk yet")
		w.advance(5)
		w.step(job)
		assert(
			job.done and job.ok == true and job.reason == nil,
			"true once the write landed: " .. tostring(job.reason)
		)
		local record = w.mem.data["Player_7"]
		assert(record.profile.purchases["R1"] == false, "the pending mark is on disk")
		assert(record.lockedBy == "A" and record.sessionId ~= nil, "under this server's lock, which it keeps")
		assert(record.lockedAt == 1005, "and the lock was refreshed by that write, got " .. tostring(record.lockedAt))
		assert(w.mem.calls == 2, "one load and one write, got " .. w.mem.calls)
		local other = ProfileStore.new({ store = w.mem, jobId = "B", now = w.now, wait = function() end })
		local taken, why = other:load(7)
		assert(taken == nil and why == "locked", "another server is still kept out")
	end,

	save_reports_false_when_the_lock_was_lost = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		-- Another server took the profile over. UpdateAsync does not fail: the transform cancels the write.
		local record = w.mem.data["Player_7"]
		record.lockedBy, record.sessionId = "B", "B:1:1"
		record.profile.coins = 123
		p.purchases["R1"] = false
		local ok, why = w.store:forceSave(7, p)
		assert(ok == false and why == "lock_lost", "a cancelled write is not a save: " .. tostring(why))
		local after = w.mem.data["Player_7"]
		assert(after.lockedBy == "B" and after.profile.coins == 123, "the other server's record is intact")
		assert(after.profile.purchases["R1"] == nil, "and our mark never reached it")

		-- A table this store never loaded holds no lock: refused without a request.
		local calls = w.mem.calls
		local ok2, why2 = w.store:forceSave(7, { purchases = {} } :: any)
		assert(ok2 == false and why2 == "lock_lost" and w.mem.calls == calls, "never loaded: " .. tostring(why2))

		-- A profile already released (the player left) is refused too.
		local q = w.store:load(8)
		assert(q ~= nil and w.store:release(8, q))
		local ok3, why3 = w.store:forceSave(8, q)
		assert(ok3 == false and why3 == "lock_lost", "released: " .. tostring(why3))
		assert(w.mem.data["Player_8"].lockedBy == nil, "and it did not take the lock back")
	end,

	save_reports_false_when_the_store_fails = function()
		local w = forcedWorld() -- 1 try + 1 retry
		local p = w.store:load(7)
		assert(p ~= nil)
		p.purchases["R1"] = false
		w.mem.calls = 0
		w.mem.failures = 100
		local ok, why = w.store:forceSave(7, p)
		assert(ok == false and why == "datastore", "all attempts failed: " .. tostring(why))
		assert(w.mem.calls == 2, "the same retries as every save, got " .. w.mem.calls)
		assert(table.concat(w.waits, ",") == "1", "and the same backoff, got " .. table.concat(w.waits, ","))
		assert(w.mem.data["Player_7"].profile.purchases["R1"] == nil, "nothing was written")
		w.mem.failures = 0
		assert(w.store:forceSave(7, p) == true, "once the store is back the same profile saves")
		assert(w.mem.data["Player_7"].profile.purchases["R1"] == false, "and now it is on disk")
	end,

	a_forced_save_whose_write_was_applied_but_reported_an_error_is_false = function()
		-- false is "not confirmed", not "not on disk": the caller must treat it as unsaved.
		local mem = MemoryStore.new()
		local broken = false
		local flaky = {
			UpdateAsync = function(_self: any, key: string, transform: (any) -> any): any
				local result = mem:UpdateAsync(key, transform)
				if broken then
					error("simulated: applied, then the call reported an error")
				end
				return result
			end,
		}
		local w = forcedWorld({ store = flaky })
		local p = w.store:load(7)
		assert(p ~= nil)
		p.purchases["R1"] = false
		broken = true
		local ok, why = w.store:forceSave(7, p)
		assert(ok == false and why == "datastore", "an error is never reported as saved: " .. tostring(why))
	end,

	two_saves_at_once_do_not_interleave = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		p.purchases["R1"] = false
		w.state.hold = true
		local first = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.state.hold = false
		p.purchases["R2"] = false -- a second purchase, marked after the first save began
		local second = w.start(function()
			return w.store:forceSave(7, p)
		end)
		assert(not first.done and not second.done, "both are waiting")
		assert(w.mem.calls == 2, "only the first reached the store (1 load + 1 write), got " .. w.mem.calls)
		w.step(first)
		assert(first.done and first.ok == true, "the first lands")
		assert(not second.done, "the second is not answered by a write that began before its call")
		local firstAt = w.mem.data["Player_7"].lockedAt
		w.finish(second)
		assert(second.ok == true, "the second then makes its own write: " .. tostring(second.reason))
		assert(w.mem.calls == 3, "two writes in total, got " .. w.mem.calls)
		assert(w.state.maxInFlight == 1, "never two requests for the key at once, got " .. w.state.maxInFlight)
		local record = w.mem.data["Player_7"]
		assert(
			record.profile.purchases["R1"] == false and record.profile.purchases["R2"] == false,
			"both marks on disk"
		)
		assert(
			record.lockedAt - firstAt >= 6,
			"and the second write kept its distance, got " .. (record.lockedAt - firstAt)
		)
	end,

	a_waiting_save_is_answered_by_its_own_write_not_the_one_in_flight = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		w.state.hold = true
		local first = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.state.hold = false
		local second = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.step(first)
		assert(first.ok == true, "the first write landed")
		w.mem.failures = 100 -- the store breaks before the second caller's write
		w.finish(second)
		assert(
			second.ok == false and second.reason == "datastore",
			"so the second is false: " .. tostring(second.reason)
		)
	end,

	callers_waiting_together_share_one_later_write = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		w.state.hold = true
		local first = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.state.hold = false
		p.purchases["R2"] = false
		local second = w.start(function()
			return w.store:forceSave(7, p)
		end)
		p.purchases["R3"] = false
		local third = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.step(first)
		w.finish(second)
		w.finish(third)
		assert(first.ok == true and second.ok == true and third.ok == true, "all three confirmed")
		assert(
			w.mem.calls == 3,
			"1 load + 2 writes: the two that waited share a write that began after both, got " .. w.mem.calls
		)
		assert(w.state.maxInFlight == 1, "one request at a time, got " .. w.state.maxInFlight)
		local purchases = w.mem.data["Player_7"].profile.purchases
		assert(purchases["R2"] == false and purchases["R3"] == false, "and it carries both marks")
	end,

	every_caller_of_a_refused_write_gets_false = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		w.state.hold = true
		local first = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.state.hold = false
		local second = w.start(function()
			return w.store:forceSave(7, p)
		end)
		local third = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.step(first)
		assert(first.ok == true)
		local record = w.mem.data["Player_7"]
		record.lockedBy, record.sessionId = "B", "B:1:1" -- taken over while the other two wait
		w.finish(second)
		w.finish(third)
		assert(second.ok == false and second.reason == "lock_lost", "the one that wrote: " .. tostring(second.reason))
		assert(third.ok == false and third.reason == "lock_lost", "the one that shared it: " .. tostring(third.reason))
		assert(w.mem.data["Player_7"].lockedBy == "B", "the new owner's record is intact")
	end,

	forced_saves_keep_a_minimum_interval_per_player = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		assert(w.store:forceSave(7, p) == true and #w.waits == 0, "the first forced save is immediate")
		p.coins = 5
		assert(w.store:forceSave(7, p) == true, "a second one right after is not refused")
		assert(table.concat(w.waits, ",") == "6", "it waits out the interval, got " .. table.concat(w.waits, ","))
		local record = w.mem.data["Player_7"]
		assert(
			record.lockedAt == 1006 and record.profile.coins == 5,
			"and then writes, got " .. tostring(record.lockedAt)
		)
		w.advance(6)
		assert(w.store:forceSave(7, p) == true and #w.waits == 1, "after the interval there is no wait")
		-- The auto-save writes the same key, so it counts too.
		w.advance(100)
		assert(w.store:save(7, p), "auto-save")
		w.advance(2)
		assert(w.store:forceSave(7, p) == true)
		assert(table.concat(w.waits, ",") == "6,4", "only the remainder, got " .. table.concat(w.waits, ","))
		-- Another player is not held back by this one.
		local q = w.store:load(8)
		assert(q ~= nil)
		assert(w.store:forceSave(8, q) == true and #w.waits == 2, "the interval is per player")
	end,

	the_forced_save_interval_is_a_setting = function()
		local w = forcedWorld({ forcedSaveInterval = 10 })
		local p = w.store:load(7)
		assert(p ~= nil)
		assert(w.store:forceSave(7, p) == true and w.store:forceSave(7, p) == true)
		assert(table.concat(w.waits, ",") == "10", "got " .. table.concat(w.waits, ","))
		local none = forcedWorld({ forcedSaveInterval = 0 })
		local q = none.store:load(7)
		assert(q ~= nil)
		assert(none.store:forceSave(7, q) == true and none.store:forceSave(7, q) == true and #none.waits == 0)
	end,

	a_forced_save_that_would_wait_too_long_is_refused_and_nothing_gets_stuck = function()
		local w = forcedWorld({ forcedSaveMaxWait = 3 })
		local p = w.store:load(7)
		assert(p ~= nil)
		w.state.hold = true
		local first = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.state.hold = false
		local second = w.start(function()
			return w.store:forceSave(7, p)
		end)
		local third = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.finish(second) -- the first never comes back within the limit
		w.finish(third)
		assert(second.ok == false and second.reason == "busy", "refused, not held forever: " .. tostring(second.reason))
		assert(
			third.ok == false and third.reason == "busy",
			"and so is the one waiting with it: " .. tostring(third.reason)
		)
		assert(w.mem.calls == 2, "neither reached the store, got " .. w.mem.calls)
		w.step(first)
		assert(first.done and first.ok == true, "the slow one still lands and says so")
		p.coins = 8
		w.advance(6)
		assert(w.store:forceSave(7, p) == true, "and the next call works: a refusal starves nobody")
		assert(w.mem.data["Player_7"].profile.coins == 8)
		assert(w.state.maxInFlight == 1)
	end,

	a_wait_longer_than_the_limit_is_refused_before_it_starts = function()
		-- The interval alone can never hold a caller longer than the limit.
		local w = forcedWorld({ forcedSaveInterval = 50, forcedSaveMaxWait = 30 })
		local p = w.store:load(7)
		assert(p ~= nil)
		assert(w.store:forceSave(7, p) == true)
		local calls = w.mem.calls
		local ok, why = w.store:forceSave(7, p)
		assert(ok == false and why == "busy" and #w.waits == 0 and w.mem.calls == calls, "got " .. tostring(why))
		w.advance(21)
		assert(w.store:forceSave(7, p) == true, "29 s left is within the limit")
		assert(table.concat(w.waits, ",") == "29", "got " .. table.concat(w.waits, ","))
	end,

	a_forced_save_overlapping_the_auto_save_leaves_the_latest_state_under_the_lock = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		p.purchases["R1"] = false
		w.state.hold = true
		local job = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.state.hold = false
		p.coins = 9
		assert(w.store:save(7, p), "the auto-save is not blocked or changed by a forced save in flight")
		p.coins = 10
		w.step(job)
		assert(job.done and job.ok == true, "the forced save still lands: " .. tostring(job.reason))
		local record = w.mem.data["Player_7"]
		assert(
			record.profile.coins == 10,
			"the write that lands last carries the latest state, got " .. record.profile.coins
		)
		assert(record.profile.purchases["R1"] == false and record.lockedBy == "A", "with the mark, under the lock")
	end,

	a_forced_save_that_lands_after_the_player_left_is_false_and_writes_nothing = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		w.state.hold = true
		local job = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.state.hold = false
		p.coins = 3
		assert(w.store:release(7, p), "the leave save lands first and frees the lock")
		p.coins = 999 -- anything done to the table afterwards must never reach the disk
		w.step(job)
		assert(job.done and job.ok == false and job.reason == "lock_lost", "got " .. tostring(job.reason))
		local record = w.mem.data["Player_7"]
		assert(record.lockedBy == nil and record.profile.coins == 3, "the released record is untouched and still free")
		local other = ProfileStore.new({ store = w.mem, jobId = "B", now = w.now, wait = function() end })
		assert((other:load(7) :: any).coins == 3, "the next server gets the leave save")
	end,

	a_forced_save_is_false_when_the_lock_is_taken_while_it_is_in_flight = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		w.state.hold = true
		local job = w.start(function()
			return w.store:forceSave(7, p)
		end)
		local record = w.mem.data["Player_7"]
		record.lockedBy, record.sessionId = "B", "B:1:1"
		record.profile.coins = 50
		p.coins = 1
		w.step(job)
		assert(job.done and job.ok == false and job.reason == "lock_lost", "got " .. tostring(job.reason))
		assert(
			w.mem.data["Player_7"].profile.coins == 50 and w.mem.data["Player_7"].lockedBy == "B",
			"B's data is intact"
		)
	end,

	a_forced_save_is_false_when_the_caller_says_the_profile_is_no_longer_live = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		-- Not live before the write (the player left, the server is closing): no request is spent.
		local calls = w.mem.calls
		local ok, why = w.store:forceSave(7, p, function()
			return false
		end)
		assert(ok == false and why == "not_live" and w.mem.calls == calls, "got " .. tostring(why))
		-- Stops being live while the write is in flight: the write lands, the answer is still false.
		local live = true
		p.purchases["R1"] = false
		w.state.hold = true
		local job = w.start(function()
			return w.store:forceSave(7, p, function()
				return live
			end)
		end)
		live = false
		w.step(job)
		assert(job.done and job.ok == false and job.reason == "not_live", "got " .. tostring(job.reason))
		assert(w.mem.data["Player_7"].profile.purchases["R1"] == false, "false here means unconfirmed, not unwritten")
		-- Live all along: true.
		w.state.hold = false
		assert(w.store:forceSave(7, p, function()
			return true
		end) == true)
	end,

	a_caller_that_shared_a_write_is_false_when_the_profile_was_released_before_it_was_told = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		w.state.hold = true
		local first = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.state.hold = false
		local second = w.start(function()
			return w.store:forceSave(7, p)
		end)
		local third = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.step(first)
		while not second.done do
			w.step(second)
		end
		assert(second.ok == true, "the write was applied under the lock: " .. tostring(second.reason))
		assert(not third.done, "the caller sharing it has not been told yet")
		assert(w.store:release(7, p), "the player leaves in between")
		w.finish(third)
		assert(
			third.ok == false and third.reason == "released",
			"never true for a released profile: " .. tostring(third.reason)
		)
	end,

	a_forced_save_never_throws = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		local called, ok = pcall(w.store.forceSave, w.store, 7, nil :: any)
		assert(called and ok == false, "no profile")
		called, ok = pcall(w.store.forceSave, w.store, 7, "profile" :: any)
		assert(called and ok == false, "not a profile")
		called, ok = pcall(w.store.forceSave, w.store, 7, p, function(): boolean
			error("boom")
		end)
		assert(called and ok == false, "a liveness check that throws is not live")
		called, ok = pcall(w.store.forceSave, w.store, 7, p, function(): any
			return "yes"
		end)
		assert(called and ok == false, "only exactly true is live")
		local broken = forcedWorld({
			store = {
				UpdateAsync = function()
					error({ code = 502 })
				end,
			},
		})
		local q = broken.store:load(7)
		assert(q == nil, "a store that only throws loads nothing")
		w.advance(10)
		assert(w.store:forceSave(7, p) == true, "and after all of that the store still saves")
	end,

	a_forced_save_whose_caller_was_cancelled_does_not_block_the_next_one = function()
		local w = forcedWorld()
		local p = w.store:load(7)
		assert(p ~= nil)
		-- Cancelled while its request was in the store.
		w.state.hold = true
		local first = w.start(function()
			return w.store:forceSave(7, p)
		end)
		w.state.hold = false
		-- Cancelled while it was waiting for its turn, with another caller waiting on it.
		local second = w.start(function()
			return w.store:forceSave(7, p)
		end)
		local third = w.start(function()
			return w.store:forceSave(7, p)
		end)
		coroutine.close(first.thread)
		coroutine.close(second.thread)
		p.coins = 4
		assert(w.store:forceSave(7, p) == true, "a caller that will never come back holds nobody")
		assert(w.mem.data["Player_7"].profile.coins == 4)
		w.finish(third)
		assert(
			third.ok == false and third.reason == "busy",
			"the one left waiting on it is refused: " .. tostring(third.reason)
		)
	end,
}
