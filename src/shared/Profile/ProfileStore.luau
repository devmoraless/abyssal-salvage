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
}
export type LoadOptions = { lockRetries: number?, lockWait: number? }

local ProfileStore = {}
ProfileStore.__index = ProfileStore

export type Store = typeof(setmetatable(
	{} :: { _config: Config, _sessions: { [any]: string }, _counter: number },
	ProfileStore
))

function ProfileStore.new(config: Config): Store
	-- profile table -> session token; weak, so a dropped profile frees its entry
	return setmetatable(
		{ _config = config, _sessions = setmetatable({}, { __mode = "k" }), _counter = 0 },
		ProfileStore
	)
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

-- Auto-save and mid-session saves: keeps the lock and refreshes its timestamp.
function ProfileStore.save(self: Store, userId: number, profile: Profile.PlayerData): (boolean, string?)
	return write(self, userId, profile, true)
end

-- Final save when the player leaves: writes the profile and frees the lock for the next server.
function ProfileStore.release(self: Store, userId: number, profile: Profile.PlayerData): (boolean, string?)
	return write(self, userId, profile, false)
end

return ProfileStore
