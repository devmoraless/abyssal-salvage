--!strict
-- Owner of player data (Priority 0: it loads before every service that needs a profile). Thin glue: the rules live in
-- src/shared/Profile (Profile, ProfileStore), tested in Lune with a fake store.
--
-- Safety rules this file must keep:
--   * A player whose profile did not load is kicked. We NEVER hand them a default profile: it could overwrite their
--     real data on the next save.
--   * Saves go through ProfileStore (UpdateAsync + session lock) on auto-save, PlayerRemoving and BindToClose.
--   * The profile table returned by get() is the live one: services change it in place; auto-save persists it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")

local ProfileModule = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Profile")
local Profile = require(ProfileModule)
local ProfileStore = require(ProfileModule:WaitForChild("ProfileStore"))
local MemoryStore = require(ProfileModule:WaitForChild("MemoryStore"))

local DATASTORE_NAME = "PlayerData_v1"
-- Studio playtests never touch the live data: another DataStore name, and another server id (below).
local STUDIO_DATASTORE_NAME = "PlayerData_v1_Studio"
local AUTOSAVE_SECONDS = 60
local SHUTDOWN_BUDGET_SECONDS = 25 -- BindToClose gives the server 30 s
local LOAD_LOCK_RETRIES = 5 -- a player teleporting between servers waits for the previous one to let go
local LOAD_LOCK_WAIT_SECONDS = 3

local KICK_MESSAGE = "We could not load your data, so we kept you out to protect it. Please rejoin in a minute."
local LOST_SESSION_MESSAGE = "Your session ended because your data is now open on another server. Please rejoin."

local DataService = {}
DataService.Priority = 0

local store: ProfileStore.Store
local profiles: { [Player]: Profile.PlayerData } = {}
local loadedCallbacks: { (Player, Profile.PlayerData) -> () } = {}
local shuttingDown = false
-- Final saves in flight (PlayerRemoving and BindToClose share it): the server must not close before they land.
local pendingReleases = 0
-- Loads in flight too: a load that ends after BindToClose started would hold the lock for 10 minutes if the server
-- closed first. It releases its own lock when it ends (shuttingDown), and BindToClose waits for it.
local pendingLoads = 0

-- The live profile of a player, or nil while it loads (or when the load failed and they are being kicked).
function DataService.get(player: Player): Profile.PlayerData?
	return profiles[player]
end

-- Runs `callback(player, profile)` for every profile already loaded and for each one that loads later.
function DataService.onLoaded(callback: (Player, Profile.PlayerData) -> ())
	table.insert(loadedCallbacks, callback)
	for player, profile in profiles do
		task.spawn(callback, player, profile)
	end
end

local function chooseStore(): any
	if not RunService:IsStudio() then
		return DataStoreService:GetDataStore(DATASTORE_NAME)
	end
	local real = DataStoreService:GetDataStore(STUDIO_DATASTORE_NAME)
	-- Studio without "Enable Studio Access to API Services" cannot reach the DataStore: playtest on an in-memory one.
	local ok = pcall(real.UpdateAsync, real, "__studio_probe", function()
		return nil
	end)
	if ok then
		return real
	end
	warn("[DataService] Studio has no DataStore access: profiles live in memory and are NOT saved")
	return MemoryStore.new()
end

-- Final save of a profile, counted while it runs so BindToClose can wait for it.
local function release(userId: number, profile: Profile.PlayerData, label: string)
	pendingReleases += 1
	local called, ok, reason = pcall(store.release, store, userId, profile)
	pendingReleases -= 1
	if not called then
		ok, reason = false, ok
	end
	if not ok then
		warn(
			string.format(
				"[DataService] %s for %d FAILED (%s): progress since the last auto-save is lost",
				label,
				userId,
				tostring(reason)
			)
		)
	end
end

-- This server no longer owns the profile: stop playing it, because it can never be saved from here.
local function dropSession(player: Player, userId: number)
	profiles[player] = nil
	warn(string.format("[DataService] lost the session of %d to another server: kicking", userId))
	player:Kick(LOST_SESSION_MESSAGE)
end

local function onPlayerAdded(player: Player)
	pendingLoads += 1
	local profile, reason =
		store:load(player.UserId, { lockRetries = LOAD_LOCK_RETRIES, lockWait = LOAD_LOCK_WAIT_SECONDS })
	pendingLoads -= 1
	if player.Parent == nil or shuttingDown then
		-- They left (or the server is closing) while the load was running: give the lock back instead of holding
		-- it for 10 minutes.
		if profile then
			release(player.UserId, profile, "release after an abandoned load")
		end
		return
	end
	if profile == nil then
		warn(
			string.format(
				"[DataService] could not load %d (%s): kicking, nothing is overwritten",
				player.UserId,
				tostring(reason)
			)
		)
		player:Kick(KICK_MESSAGE)
		return
	end
	profiles[player] = profile
	for _, callback in loadedCallbacks do
		task.spawn(callback, player, profile)
	end
end

local function onPlayerRemoving(player: Player)
	local profile = profiles[player]
	profiles[player] = nil
	if profile == nil then
		return
	end
	release(player.UserId, profile, "final save")
end

local function autoSaveLoop()
	while true do
		task.wait(AUTOSAVE_SECONDS)
		if shuttingDown then
			return
		end
		for player, profile in profiles do
			task.spawn(function()
				local ok, reason = store:save(player.UserId, profile)
				if ok then
					return
				end
				if reason == "lock_lost" and profiles[player] == profile then
					dropSession(player, player.UserId)
				else
					warn(string.format("[DataService] auto-save for %d failed (%s)", player.UserId, tostring(reason)))
				end
			end)
		end
	end
end

local function onClose()
	shuttingDown = true
	for player, profile in profiles do
		profiles[player] = nil
		task.spawn(release, player.UserId, profile, "shutdown save")
	end
	-- Wait for every final save in flight, the ones started here and the ones PlayerRemoving started earlier.
	local startedAt = os.clock()
	while (pendingReleases > 0 or pendingLoads > 0) and os.clock() - startedAt < SHUTDOWN_BUDGET_SECONDS do
		task.wait(0.1)
	end
end

function DataService.Init(_deps: any)
	store = ProfileStore.new({
		store = chooseStore(),
		jobId = if game.JobId ~= "" then game.JobId else "studio-" .. HttpService:GenerateGUID(false),
		now = os.time,
		wait = task.wait,
	})
end

function DataService.Start()
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	game:BindToClose(onClose)
	task.spawn(autoSaveLoop)
end

return DataService
