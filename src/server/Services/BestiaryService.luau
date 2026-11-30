--!strict
-- Answers GetBestiary (a RemoteFunction declared in Remotes.luau): the player's own bestiary, as the screen needs it.
-- Thin glue over src/shared/Bestiary (the snapshot, tested in Lune): the client sends nothing, the server reads that
-- player's profile and returns only the species they caught with their count, record and found mutations. It never
-- returns coins, the inventory or anything else, and a player only ever gets their own data.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Bestiary = require(Shared:WaitForChild("Bestiary"))
local Net = require(Shared:WaitForChild("Net"))
local RateLimit = require(Shared:WaitForChild("RateLimit"))

local BestiaryService = {}
BestiaryService.Priority = 30 -- after DataService (0)

-- Opening the screen is a tap; a loop of invokes is not.
local RATE_LIMITS = { GetBestiary = { calls = 6, window = 10 } }

local dataService: any
local limiter: RateLimit.Limiter

-- The player's snapshot, or nil when they left, are spamming, or their data is not loaded yet.
local function onInvoke(player: Player): { [string]: any }?
	if player.Parent == nil or not limiter:allow(player.UserId, "GetBestiary") then
		return nil
	end
	local profile = dataService.get(player)
	if profile == nil then
		return nil
	end
	return Bestiary.snapshot(profile)
end

function BestiaryService.Init(deps: any)
	dataService = deps.DataService
	limiter = RateLimit.new(RATE_LIMITS, os.clock)
	Net.getFunction(ReplicatedStorage, Instance.new, "GetBestiary").OnServerInvoke = onInvoke
end

function BestiaryService.Start()
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:forget(player.UserId)
	end)
end

return BestiaryService
