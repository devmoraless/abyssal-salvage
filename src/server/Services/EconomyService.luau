--!strict
-- Selling and the harpoon upgrade (spec §Economy). Thin glue: every rule (the price, the order of removing and paying,
-- the level sequence) lives in src/shared/Economy and is tested in Lune. This only owns the remotes.
--
-- The client names a fish id (SellCatch) or asks for "sell all" / "upgrade" and nothing else: no price, no level, no
-- amount. Each handler checks the rate limit, the argument type and that the player's profile is loaded, then asks
-- Economy to decide. No handler yields between the check and the change, so two requests cannot both pay for one fish.
-- After any change the server pushes the new snapshot to that player through ProfileUpdated (the HUD and the shop read it).
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy"))
local RateLimit = require(Shared:WaitForChild("RateLimit"))
local Remotes = require(Shared:WaitForChild("Remotes"))

local EconomyService = {}
EconomyService.Priority = 30 -- after DataService (0) and ShowcaseService (20)

local dataService: any
local showcaseService: any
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

local function push(player: Player, profile: any)
	getEvent("ProfileUpdated"):FireClient(player, Economy.snapshot(profile))
end

-- The profile of a player who is still in the game and whose data is loaded, or nil.
local function liveProfile(player: Player): any?
	if player.Parent == nil then
		return nil -- they left: do not touch or recreate any state for them
	end
	return dataService.get(player)
end

local function afterSale(player: Player, profile: any, result: any)
	if result.ok then
		if result.wasCarried then
			showcaseService.stopCarrying(player) -- the sold fish must leave the player's back too
		end
		push(player, profile)
	end
end

local function onSellCatch(player: Player, fishId: any)
	if not limiter:allow(player.UserId, "SellCatch") or type(fishId) ~= "string" then
		return
	end
	local profile = liveProfile(player)
	if profile == nil then
		return
	end
	afterSale(player, profile, Economy.sell(profile, fishId))
end

local function onSellAll(player: Player)
	if not limiter:allow(player.UserId, "SellAll") then
		return
	end
	local profile = liveProfile(player)
	if profile == nil then
		return
	end
	afterSale(player, profile, Economy.sellAll(profile))
end

local function onUpgrade(player: Player)
	if not limiter:allow(player.UserId, "UpgradeHarpoon") then
		return
	end
	local profile = liveProfile(player)
	if profile == nil then
		return
	end
	if Economy.upgrade(profile).ok then
		push(player, profile)
	end
end

function EconomyService.Init(deps: any)
	dataService = deps.DataService
	showcaseService = deps.ShowcaseService
	limiter = RateLimit.new(Economy.RATE_LIMITS, os.clock)
	for name in Economy.RATE_LIMITS do
		getEvent(name)
	end
	getEvent("ProfileUpdated")
end

function EconomyService.Start()
	getEvent("SellCatch").OnServerEvent:Connect(onSellCatch)
	getEvent("SellAll").OnServerEvent:Connect(onSellAll)
	getEvent("UpgradeHarpoon").OnServerEvent:Connect(onUpgrade)
	-- The HUD and the shop start from the real numbers, not from zeros.
	dataService.onLoaded(function(player: Player, profile: any)
		push(player, profile)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:forget(player.UserId)
	end)
end

return EconomyService
