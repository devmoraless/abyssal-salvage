--!strict
-- Selling and the harpoon upgrade (spec §Economy). Thin glue: every rule (the price, the order of removing and paying,
-- the level sequence) lives in src/shared/Economy and is tested in Lune. This only owns the remotes.
--
-- The client names a fish id (SellCatch) or asks for "sell all" / "upgrade" and nothing else: no price, no level, no
-- amount. Each handler checks the rate limit, the argument type and that the player's profile is loaded, then asks
-- Economy to decide. No handler yields between the check and the change, so two requests cannot both pay for one fish.
-- After any change the server pushes the new numbers to that player: the shop reads ShopUpdated, the HUD ProfileUpdated.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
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

-- Sends the player what changed: the shop's own view (backpack, prices, next upgrade) through ShopUpdated, and the coins
-- and harpoon level the HUD shows through the one producer of ProfileUpdated when it exists (DataService.push, AS-036).
-- Without it (that task not merged yet) a minimal ProfileUpdated with just those two fields goes out, never the backpack.
local function push(player: Player, profile: any)
	getEvent("ShopUpdated"):FireClient(player, Economy.snapshot(profile))
	if type(dataService.push) == "function" then
		dataService.push(player)
	else
		getEvent("ProfileUpdated"):FireClient(player, Economy.profileFields(profile))
	end
end

-- The profile of a player who is still in the game and whose data is loaded, or nil.
local function liveProfile(player: Player): any?
	if player.Parent == nil then
		return nil -- they left: do not touch or recreate any state for them
	end
	return dataService.get(player)
end

-- Is this player standing at `npcName` (SellNPC or UpgradeNPC)? The prompt only appears near the NPC on the client, but
-- a client can fire the remote from anywhere, so the server measures. Fails closed: no map piece or no character, no sale.
local function isNear(player: Player, npcName: string): boolean
	local map = workspace:FindFirstChild("Map")
	local rig = if map then map:FindFirstChild("CentralRig") else nil
	local npc = if rig then rig:FindFirstChild(npcName) else nil
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if npc == nil or root == nil or not npc:IsA("PVInstance") or not root:IsA("BasePart") then
		return false
	end
	return ((npc :: PVInstance):GetPivot().Position - (root :: BasePart).Position).Magnitude <= Economy.REACH_STUDS
end

-- The shared start of every handler: the player is still here, the rate limit allows it, they stand at the right NPC and
-- their profile is loaded. The limiter runs after the leaver check so a request that arrives after PlayerRemoving cannot
-- create a new entry for them.
local function begin(player: Player, remote: string, npcName: string): any?
	if player.Parent == nil or not limiter:allow(player.UserId, remote) then
		return nil
	end
	if not isNear(player, npcName) then
		return nil
	end
	return liveProfile(player)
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
	if type(fishId) ~= "string" then
		return
	end
	local profile = begin(player, "SellCatch", "SellNPC")
	if profile == nil then
		return
	end
	afterSale(player, profile, Economy.sell(profile, fishId))
end

local function onSellAll(player: Player)
	local profile = begin(player, "SellAll", "SellNPC")
	if profile == nil then
		return
	end
	afterSale(player, profile, Economy.sellAll(profile))
end

local function onUpgrade(player: Player)
	local profile = begin(player, "UpgradeHarpoon", "UpgradeNPC")
	if profile == nil then
		return
	end
	if Economy.upgrade(profile).ok then
		push(player, profile)
	end
end

-- The snapshot is pushed when a player opens a shop, so fish caught since the last sale are on the list. The server hears
-- the same prompt trigger the client does (the engine only fires it inside the prompt's activation distance).
local function onPromptTriggered(prompt: ProximityPrompt, player: Player)
	local current: Instance? = prompt.Parent
	while current ~= nil do
		if current.Name == "SellNPC" or current.Name == "UpgradeNPC" then
			local profile = liveProfile(player)
			if profile ~= nil then
				push(player, profile)
			end
			return
		end
		current = current.Parent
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
	getEvent("ShopUpdated")
end

function EconomyService.Start()
	getEvent("SellCatch").OnServerEvent:Connect(onSellCatch)
	getEvent("SellAll").OnServerEvent:Connect(onSellAll)
	getEvent("UpgradeHarpoon").OnServerEvent:Connect(onUpgrade)
	ProximityPromptService.PromptTriggered:Connect(onPromptTriggered)
	-- The HUD and the shop start from the real numbers, not from zeros.
	dataService.onLoaded(function(player: Player, profile: any)
		push(player, profile)
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:forget(player.UserId)
	end)
end

return EconomyService
