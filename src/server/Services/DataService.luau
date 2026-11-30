--!strict
-- Owner of player data (Priority 0: it loads before every service that needs a profile). Thin glue: the rules live in
-- src/shared/Profile (Profile, ProfileStore), tested in Lune with a fake store.
--
-- Safety rules this file must keep:
--   * A player whose profile did not load is kicked. We NEVER hand them a default profile: it could overwrite their
--     real data on the next save.
--   * Saves go through ProfileStore (UpdateAsync + session lock) on auto-save, PlayerRemoving and BindToClose.
--   * The profile table returned by get() is the live one: services change it in place; auto-save persists it.
--   * The only profile data that leaves the server is Profile.uiFields (coins and harpoon level), sent by push() to
--     that one player over ProfileUpdated. The profile table itself is never sent, and no remote reaches this file:
--     nothing here listens to a client.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local DataStoreService = game:GetService("DataStoreService")
local HttpService = game:GetService("HttpService")

local ProfileModule = ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Profile")
local Profile = require(ProfileModule)
local ProfileStore = require(ProfileModule:WaitForChild("ProfileStore"))
local MemoryStore = require(ProfileModule:WaitForChild("MemoryStore"))
local Net = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Net"))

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
-- Server to client only (Remotes.luau). nil if Init could not create it: then push does nothing.
local profileUpdated: RemoteEvent? = nil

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

-- Sends the player's own UI fields (Profile.uiFields: { coins, harpoonLevel }, nothing else) to that player's client.
-- Runs once when their profile loads; a service that changes coins or the harpoon level calls it right after, every
-- time (it always sends: what it sends is two numbers, and a client must never be left with an old amount).
-- Returns whether it was sent. It never yields and never throws: it does nothing for anything that is not a Player, a
-- player who left, or one whose profile is not loaded (still loading, kicked, session lost, shutting down). The
-- pcall is there because callers run it in the middle of their own work (a sale, the tips loop): telling the HUD
-- must not be able to break that, nor the load that calls it below.
function DataService.push(player: any): boolean
	local remote = profileUpdated
	if remote == nil or typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent == nil then
		return false
	end
	local profile = profiles[player]
	if profile == nil then
		return false
	end
	local ok, reason = pcall(function()
		remote:FireClient(player, Profile.uiFields(profile))
	end)
	if not ok then
		warn(string.format("[DataService] could not send ProfileUpdated to %d (%s)", player.UserId, tostring(reason)))
	end
	return ok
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

-- Writes the player's live profile now and tells whether it is on disk. true ONLY when a write that began after this
-- call was applied while this server held the session lock, and the profile is still this player's live one when the
-- answer is given: so everything the caller did to the profile before calling is saved. false for anything else:
-- not a Player, a player who left, no loaded profile, the server closing, the lock lost, the DataStore failing after
-- its retries, a wait longer than the limit ("busy"), or any error. false means "not confirmed". It yields (the
-- DataStore request, and up to a few seconds when saves come close together). It never throws.
-- It is the auto-save's own write, asked for early: ProfileStore.forceSave calls ProfileStore.save and holds the
-- rules (one forced write per profile at a time, the interval between them), tested in tests/datastore.spec.luau.
-- A lost lock found here gets the auto-save's reaction, under the same condition: dropSession, once.
-- MonetizationService waits for this inside ProcessReceipt and grants a product only on true.
function DataService.save(player: any): boolean
	local called, saved = pcall(function(): boolean
		if (store :: any) == nil or shuttingDown then
			return false
		end
		if typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent == nil then
			return false
		end
		local profile = profiles[player]
		if profile == nil then
			return false
		end
		local who: Player = player
		local userId = who.UserId
		local ok, reason = store:forceSave(userId, profile, function(): boolean
			return not shuttingDown and who.Parent ~= nil and profiles[who] == profile
		end)
		if ok == true then
			return true
		end
		if reason == "lock_lost" and profiles[who] == profile then
			dropSession(who, userId)
		else
			warn(string.format("[DataService] forced save for %d failed (%s)", userId, tostring(reason)))
		end
		return false
	end)
	if not called then
		warn("[DataService] forced save threw: " .. tostring(saved))
	end
	return called and saved == true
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
	-- Last, after the profile is in place and the callbacks ran: the client learns its coins and harpoon level.
	DataService.push(player)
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
	-- After the store, and never fatal: without this remote the HUD keeps its defaults, but without the store (if this
	-- Init failed) nobody's data would load. Created here, at server start, because the clients wait for it by name.
	local created, result = pcall(Net.getEvent, ReplicatedStorage, Instance.new, "ProfileUpdated")
	if created then
		profileUpdated = result
	else
		warn("[DataService] ProfileUpdated was not created, the HUD will not update: " .. tostring(result))
	end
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
