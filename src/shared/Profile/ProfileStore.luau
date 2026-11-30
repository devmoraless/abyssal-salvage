--!strict
-- Moves a profile to and from a DataStore with a session lock. Pure: the store, the clock, the waiting and the
-- server id are injected (DataStore, os.time, task.wait and game.JobId in DataService; fakes in tests).
--
-- Rules (plan.md, Data):
--   * Only UpdateAsync, never GetAsync + SetAsync, so two servers cannot interleave a read-modify-write.
--   * Session lock: the record says which server (jobId) and which session (a token made at load) holds the profile,
--     and when it last saved. Nobody can load it, not even the same server, until the holder releases it or has been
--     silent for lockTimeout (10 min); every save refreshes it. The token is why a final save that is still retrying
--     after the player left cannot overwrite the session they started after rejoining the same server.
--   * A session that does not hold the lock never writes (a stale owner cannot overwrite the new owner data).
--   * Datastore errors are retried with exponential backoff and then reported, never swallowed.
--   * A record this server cannot read (newer version, corrupt) is left untouched and the load is refused.
-- UpdateAsync may run the transform several times: the transforms below only set local outcome variables.
local Profile = require("./")
local MemoryStore = require("./MemoryStore")

export type DataStoreLike = { UpdateAsync: (self: any, key: string, transform: (old: any) -> any) -> any }
export type Config = {
	store: DataStoreLike | MemoryStore.Store,
	jobId: string,
	now: () -> number, -- seconds, e.g. os.time
	wait: (seconds: number) -> (),
	lockTimeout: number?, -- default 600
	retries: number?, -- retries after the first try, default 4
	backoff: number?, -- first wait in seconds, doubled each time, default 1
	forcedSaveInterval: number?, -- seconds between a write of a profile and its next forced save, default 6
	forcedSaveMaxWait: number?, -- the longest a forced save waits before it is refused, default 30
}
export type LoadOptions = { lockRetries: number?, lockWait: number? }

local ProfileStore = {}
ProfileStore.__index = ProfileStore

-- Forced saves of one profile: `writing` while one is in the store, `group` while callers wait for the next one.
-- Both remember the thread doing the work: if it died (cancelled by its owner) the entry is void, so a caller that
-- will never come back cannot hold every later forced save of that profile.
type ForcedGroup = { done: boolean, ok: boolean, reason: string?, leader: thread }
type ForcedState = { writing: thread?, group: ForcedGroup? }

export type Store = typeof(setmetatable(
	{} :: {
		_config: Config,
		_sessions: { [any]: string },
		_counter: number,
		_wroteAt: { [any]: number },
		_forced: { [any]: ForcedState },
	},
	ProfileStore
))

function ProfileStore.new(config: Config): Store
	-- profile table -> session token; weak, so a dropped profile frees its entry
	return setmetatable({
		_config = config,
		_sessions = setmetatable({}, { __mode = "k" }),
		_counter = 0,
		_wroteAt = setmetatable({}, { __mode = "k" }),
		_forced = setmetatable({}, { __mode = "k" }),
	}, ProfileStore)
end

-- A lock stamped this far ahead of our clock is not clock skew, it is a bad record.
local FUTURE_LOCK_MARGIN_SECONDS = 600

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function keyFor(userId: number): string
	return "Player_" .. tostring(userId)
end

-- UpdateAsync with retries and backoff. True when the store answered; false and the last error otherwise.
local function update(self: Store, key: string, transform: (old: any) -> any): (boolean, string?)
	local config = self._config
	local retries = config.retries or 4
	local backoff = config.backoff or 1
	local store: any = config.store
	local lastError = "unknown"
	for attempt = 0, retries do
		local ok, err = pcall(store.UpdateAsync, store, key, transform)
		if ok then
			return true, nil
		end
		lastError = tostring(err)
		if attempt < retries then
			config.wait(backoff * 2 ^ attempt)
		end
	end
	return false, lastError
end

-- Takes the lock and returns the profile, or nil and one of: "locked" (another server holds it),
-- "unreadable" (the stored profile cannot be used, left untouched), "datastore" (the store kept failing).
function ProfileStore.load(self: Store, userId: number, opts: LoadOptions?): (Profile.PlayerData?, string?)
	local config = self._config
	local lockTimeout = config.lockTimeout or 600
	local lockRetries = if opts and opts.lockRetries then opts.lockRetries else 0
	local lockWait = if opts and opts.lockWait then opts.lockWait else 3
	local key = keyFor(userId)
	self._counter += 1
	local token = string.format("%s:%s:%d", config.jobId, tostring(config.now()), self._counter)

	local loaded: Profile.PlayerData? = nil
	local failure: string? = nil
	for attempt = 0, lockRetries do
		loaded, failure = nil, nil
		local ok = update(self, key, function(old: any): any
			loaded, failure = nil, nil
			local now = config.now()
			local migrated: Profile.PlayerData?
			if old == nil then
				migrated = (Profile.migrate(nil))
			else
				if type(old) ~= "table" or old.profile == nil then
					failure = "unreadable"
					return nil
				end
				-- Held (by anyone, this server included) and not stale: wait. A lock this very load wrote (its token)
				-- is ours: the store may have applied the write and still reported an error, and the retry must not
				-- be locked out by its own lock. A bad timestamp counts as stale, so a corrupt record cannot lock a
				-- player out forever, and neither can one dated far ahead (a broken clock): a few minutes ahead is
				-- ordinary clock skew between servers and is still honoured.
				if old.lockedBy ~= nil and old.sessionId ~= token then
					local lockedAt = old.lockedAt
					local stale = not isFiniteNumber(lockedAt)
						or now - lockedAt >= lockTimeout
						or lockedAt - now > FUTURE_LOCK_MARGIN_SECONDS
					if not stale then
						failure = "locked"
						return nil
					end
				end
				migrated = (Profile.migrate(old.profile))
			end
			if migrated == nil then
				failure = "unreadable"
				return nil
			end
			loaded = migrated
			return { lockedBy = config.jobId, sessionId = token, lockedAt = now, profile = migrated }
		end)
		if not ok then
			return nil, "datastore"
		end
		if loaded ~= nil then
			self._sessions[loaded] = token
			return loaded, nil
		end
		if failure == "locked" and attempt < lockRetries then
			config.wait(lockWait)
		else
			break
		end
	end
	return nil, failure
end

-- Writes `profile` and refreshes the lock. Refused ("lock_lost") when this server no longer holds the profile.
local function write(self: Store, userId: number, profile: Profile.PlayerData, keepLock: boolean): (boolean, string?)
	local config = self._config
	local token = self._sessions[profile]
	if token == nil then
		return false, "lock_lost" -- this table was never loaded by this store, so it holds nothing
	end
	local outcome: string? = nil
	local ok = update(self, keyFor(userId), function(old: any): any
		outcome = nil
		if type(old) ~= "table" or old.lockedBy ~= config.jobId or old.sessionId ~= token then
			outcome = "lock_lost"
			return nil
		end
		outcome = "ok"
		if keepLock then
			return { lockedBy = config.jobId, sessionId = token, lockedAt = config.now(), profile = profile }
		end
		return { lockedBy = nil, sessionId = nil, lockedAt = nil, profile = profile }
	end)
	if not ok then
		return false, "datastore"
	end
	if outcome == "ok" then
		if not keepLock then
			self._sessions[profile] = nil
		end
		return true, nil
	end
	return false, outcome
end

-- Auto-save and mid-session saves: keeps the lock and refreshes its timestamp. This is the only way a live profile
-- is written; forceSave below goes through it. It also notes when this profile was last sent to the store, which
-- only forceSave reads.
function ProfileStore.save(self: Store, userId: number, profile: Profile.PlayerData): (boolean, string?)
	local ok, reason = write(self, userId, profile, true)
	if type(profile) == "table" then
		self._wroteAt[profile] = self._config.now()
	end
	return ok, reason
end

-- Final save when the player leaves: writes the profile and frees the lock for the next server.
function ProfileStore.release(self: Store, userId: number, profile: Profile.PlayerData): (boolean, string?)
	return write(self, userId, profile, false)
end

-- ── Forced saves (AS-038): a save whose answer a purchase can wait for ───────────────────────────────────────────
-- TO VALIDATE in a live server. The least time between a write of one profile (forced or auto-save) and its next
-- forced write. Basis, none of it measured here: Roblox is commonly said to throttle writes to one key that come
-- within about 6 s of each other, and to give a server about 10 write requests per player per minute; 6 s keeps a
-- player's forced saves at 10 a minute at most. Override: Config.forcedSaveInterval.
local FORCED_SAVE_MIN_INTERVAL_SECONDS = 6
-- The longest a forced save waits (for its turn and for the interval) before it is refused with "busy". The caller is
-- ProcessReceipt, which may yield but must not be held open without limit; Roblox sends a refused receipt again.
-- Override: Config.forcedSaveMaxWait.
local FORCED_SAVE_MAX_WAIT_SECONDS = 30
local FORCED_SAVE_POLL_SECONDS = 0.25

local function isLiveNow(isLive: (() -> boolean)?): boolean
	if isLive == nil then
		return true
	end
	local called, live = pcall(isLive)
	return called and live == true
end

-- The body of forceSave. One caller per group does the waiting and the write; the others wait for its answer.
local function forced(
	self: Store,
	userId: number,
	profile: Profile.PlayerData,
	isLive: (() -> boolean)?
): (boolean, string?)
	local config = self._config
	local interval = config.forcedSaveInterval or FORCED_SAVE_MIN_INTERVAL_SECONDS
	local maxWait = config.forcedSaveMaxWait or FORCED_SAVE_MAX_WAIT_SECONDS
	local state = self._forced[profile]
	if state == nil then
		state = { writing = nil, group = nil }
		self._forced[profile] = state
	end
	local waited = 0

	-- A group that has not started its write yet: that write will begin after this call, so it carries everything
	-- this caller already did to the profile. Join it and take its answer.
	local open = state.group
	if open ~= nil and coroutine.status(open.leader) == "dead" then
		open, state.group = nil, nil -- its leader was cancelled: nobody will write for it
	end
	if open ~= nil then
		while not open.done do
			if waited >= maxWait or coroutine.status(open.leader) == "dead" then
				return false, "busy"
			end
			config.wait(FORCED_SAVE_POLL_SECONDS)
			waited += FORCED_SAVE_POLL_SECONDS
		end
		return open.ok, open.reason
	end

	-- Otherwise this caller leads a new group. A write already in flight began before this call, so its answer says
	-- nothing about this caller's changes: wait for it to end, never join it and never run beside it.
	local me = coroutine.running()
	local group: ForcedGroup = { done = false, ok = false, reason = nil, leader = me }
	state.group = group
	local ok: boolean, reason: string? = false, "error"
	local called, err = pcall(function(): any
		while state.writing ~= nil and coroutine.status(state.writing) ~= "dead" do
			if waited >= maxWait then
				reason = "busy"
				return nil
			end
			config.wait(FORCED_SAVE_POLL_SECONDS)
			waited += FORCED_SAVE_POLL_SECONDS
		end
		-- The interval. An auto-save may land during the wait, so look again afterwards.
		while true do
			local last = self._wroteAt[profile]
			-- Never more than one interval, whatever the clock did in between.
			local remaining = if last ~= nil then math.min(last + interval - config.now(), interval) else 0
			if remaining <= 0 then
				break
			end
			if waited + remaining > maxWait then
				reason = "busy"
				return nil
			end
			config.wait(remaining)
			waited += remaining
		end
		-- From here on a new caller starts the next group: its changes may come after this write's snapshot.
		state.group = nil
		if not isLiveNow(isLive) then
			reason = "not_live"
			return nil
		end
		state.writing = me
		ok, reason = ProfileStore.save(self, userId, profile)
		return nil
	end)
	if state.writing == me then
		state.writing = nil
	end
	if state.group == group then
		state.group = nil
	end
	if not called then
		ok, reason = false, "error: " .. tostring(err)
	end
	group.ok, group.reason, group.done = ok, reason, true
	return ok, reason
end

-- Writes `profile` now, through ProfileStore.save (the same UpdateAsync, lock check and retries as the auto-save),
-- and reports it: true ONLY when that write was applied while this session held the lock, the write began after
-- this call (so it carries the profile as it was at the call, or newer), and the profile is still held and live when
-- the answer is given. It yields. It never throws. false comes with a reason:
--   "lock_lost"  this session does not hold the profile (taken over, released, or never loaded): nothing was written
--   "datastore"  the store kept failing after the retries (the write may still have been applied: unconfirmed)
--   "busy"       it would have waited longer than the limit for its turn or for the interval: nothing was written
--   "not_live"   isLive() was not exactly true, before the write (nothing written) or after it
--   "released"   the profile was released (final save) before the answer could be given
--   "error..."   anything unexpected
-- false means "not confirmed", never "certainly not on disk". Saves of one profile never run two at a time from
-- here: a call made while a forced write is in flight waits for it and then gets a write of its own, shared with
-- every other call that was waiting. It may overlap an auto-save or a release of the same profile: each of those is
-- its own UpdateAsync whose transform checks the lock again and takes the profile as it is at that moment, so the
-- one that lands last leaves the latest state, and nothing lands after a release.
-- `isLive` (optional) is the owner's own check that the profile is still the live one of a player who is still here.
function ProfileStore.forceSave(
	self: Store,
	userId: number,
	profile: Profile.PlayerData,
	isLive: (() -> boolean)?
): (boolean, string?)
	if type(profile) ~= "table" then
		return false, "lock_lost"
	end
	local called, ok, reason = pcall(forced, self, userId, profile, isLive)
	if not called then
		return false, "error: " .. tostring(ok)
	end
	if ok ~= true then
		return false, reason or "error"
	end
	if self._sessions[profile] == nil then
		return false, "released"
	end
	if not isLiveNow(isLive) then
		return false, "not_live"
	end
	return true, nil
end

return ProfileStore
