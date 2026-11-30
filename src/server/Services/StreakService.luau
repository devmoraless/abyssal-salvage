--!strict
-- The 7-day daily streak on the server: thin glue over src/shared/Streak (the day math, the claim and the reward, tested
-- in Lune). This file owns the remotes and the clock (os.time(), UTC seconds).
--
-- The client sends nothing but "claim" (ClaimDailyStreak, no arguments): which day it is, whether it was already
-- claimed and how much it pays are decided here. When a player's data loads, and after every claim, the server sends
-- that player the screen's view through StreakUpdated; the client opens the screen when there is something to claim.
-- Messages ("day 3: +$100", "come back tomorrow") go through Notice. The coins reach the HUD through DataService.push.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RateLimit = require(Shared:WaitForChild("RateLimit"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Streak = require(Shared:WaitForChild("Streak"))

local StreakService = {}
StreakService.Priority = 30 -- after DataService (0)

local RATE_LIMITS = { ClaimDailyStreak = { calls = 3, window = 10 } }

local dataService: any
local limiter: RateLimit.Limiter

-- Remotes are created idempotently under ReplicatedStorage.Remotes (the same way FishingService does it).
local function getEvent(name: string): RemoteEvent
	assert(Remotes.events[name] == name, "undeclared remote " .. name)
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	if folder == nil then
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = ReplicatedStorage
	end
	local existing = folder:FindFirstChild(name)
	if existing then
		return existing :: RemoteEvent
	end
	local event = Instance.new("RemoteEvent")
	event.Name = name
	event.Parent = folder
	return event
end

local function pushView(player: Player, profile: any)
	getEvent("StreakUpdated"):FireClient(player, Streak.view(profile.streak, os.time()))
end

local function notice(player: Player, message: { text: string, tone: string }?)
	if message then
		getEvent("Notice"):FireClient(player, message)
	end
end

local function onClaim(player: Player)
	if player.Parent == nil or not limiter:allow(player.UserId, "ClaimDailyStreak") then
		return -- they left, or they are spamming: do not touch or create any state for them
	end
	local profile = dataService.get(player)
	if profile == nil then
		return
	end
	local result = Streak.claim(profile, os.time())
	if not result.ok then
		notice(player, Streak.refusalNotice(result.reason))
		return
	end
	notice(player, Streak.claimedNotice(result))
	pushView(player, profile)
	-- The coins changed: the HUD learns through the one producer of ProfileUpdated.
	if type(dataService.push) == "function" then
		dataService.push(player)
	end
end

function StreakService.Init(deps: any)
	dataService = deps.DataService
	limiter = RateLimit.new(RATE_LIMITS, os.clock)
	getEvent("ClaimDailyStreak")
	getEvent("StreakUpdated")
	getEvent("Notice")
end

function StreakService.Start()
	getEvent("ClaimDailyStreak").OnServerEvent:Connect(onClaim)
	-- A player who joins on a new UTC day is offered that day's reward at once.
	dataService.onLoaded(function(player: Player, profile: any)
		pushView(player, profile)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:forget(player.UserId)
	end)
end

return StreakService
