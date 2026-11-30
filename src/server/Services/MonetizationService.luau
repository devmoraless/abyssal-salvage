--!strict
-- Game Passes and Developer Products on the server: thin glue over the pure src/shared/Purchases (the receipt ledger
-- and the pass cache, tested in Lune; its header has the full decision list). This file owns MarketplaceService, the
-- player events and the wiring to the other services.
--
-- For other services, through `deps.MonetizationService` (never required directly):
--   hasPass(player, "DoubleLuck" | "InfiniteStorage" | "AnomalyRadar" | "VIPBoat") -> boolean
--       From the cache: it never yields and never throws. false until the engine has said the player owns the pass
--       (so also while the join check is still running, and for a pass whose id is 0 in MonetizationConfig).
--
-- Never trust the client: there is no remote here. A client can open a purchase prompt by itself; what it gets is
-- decided only by ProcessReceipt (products) and by MarketplaceService:UserOwnsGamePassAsync (passes). The
-- PromptGamePassPurchaseFinished event can be fired by the buyer's client, so it only triggers a re-check with the
-- engine and never sets a pass by itself.
--
-- IDs and prices: only MonetizationConfig, filled by a human. While an id is 0 its pass is never owned and never asked
-- about, and its product is never granted.
--
-- "Save before granting" needs a save whose result this service can see:
--   deps.DataService.save(player) -> boolean     true ONLY when the profile was written with the session lock held
-- DataService does not expose it yet. Until it does, every receipt is answered NotProcessedYet and nothing is granted:
-- a purchase that cannot be confirmed stays open at Roblox. DO NOT put a Developer Product on sale before that exists.
-- What the products call once it does:
--   GlobalTotemBoost   -> deps.TotemService.activateByProduct(player.Name)  (nil = the buff is full: not granted, retried)
--   SummonCrimsonTide  -> deps.EventService.summonCrimsonTide()
--   AbyssalBaitPack    -> nothing: no bait exists yet (the Ghost Merchant task and an open question in spec.md), so a
--                         receipt for it is never granted and never acknowledged
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Purchases = require(Shared:WaitForChild("Purchases"))
local MonetizationConfig = require(Shared:WaitForChild("Config"):WaitForChild("MonetizationConfig"))

local MonetizationService = {}
MonetizationService.Priority = 30 -- after DataService (0), EventService (10) and TotemService (25)

-- The join check retries by itself for about 15 s (Purchases). If the engine still has not answered, ask again later,
-- a few times: the player keeps playing without the pass meanwhile, never blocked.
local LATER_ROUNDS = 3
local LATER_ROUND_SECONDS = 60

local dataService: any
local eventService: any
local totemService: any
local passes: Purchases.Passes? = nil
local receipts: Purchases.Receipts? = nil
local warnedNoSave = false

function MonetizationService.hasPass(player: any, passName: any): boolean
	local cache = passes
	if cache == nil or typeof(player) ~= "Instance" or not player:IsA("Player") then
		return false
	end
	return cache:has(player.UserId, passName)
end

-- When the event named `field` ends according to `service.getState()`, nil when it is not running or cannot be read.
local function endsAt(service: any, field: string): number?
	if service == nil or type(service.getState) ~= "function" then
		return nil
	end
	local ok, state = pcall(service.getState)
	local running = if ok and type(state) == "table" then state[field] else nil
	local value = if type(running) == "table" then running.endsAt else nil
	return if type(value) == "number" then value else nil
end

-- Each grant answers true only when the effect really got longer: a nil (the Totem refusing a full buff) or an
-- unchanged end time is NOT a grant, and Purchases keeps the receipt pending.
local grants: { [string]: Purchases.Grant } = {
	GlobalTotemBoost = function(player: any, _receipt: any): boolean
		local service = totemService
		if service == nil or type(service.activateByProduct) ~= "function" then
			return false
		end
		local before = endsAt(service, "totem")
		-- The name is only for the announcement every player sees; TotemService cleans it.
		return Purchases.extended(before, service.activateByProduct(player.Name))
	end,
	SummonCrimsonTide = function(_player: any, _receipt: any): boolean
		local service = eventService
		if service == nil or type(service.summonCrimsonTide) ~= "function" then
			return false
		end
		local before = endsAt(service, "crimsonTide")
		return Purchases.extended(before, service.summonCrimsonTide())
	end,
	-- AbyssalBaitPack: no entry on purpose (see the header).
}

-- The save ProcessReceipt waits for. Without a DataService function that reports the result, the answer is "not
-- saved", which keeps every receipt unprocessed.
local function saveNow(player: any): boolean
	local save = if dataService ~= nil then dataService.save else nil
	if type(save) ~= "function" then
		if not warnedNoSave then
			warnedNoSave = true
			warn(
				"[MonetizationService] DataService.save(player) does not exist: no purchase can be confirmed or granted"
			)
		end
		return false
	end
	return (save(player)) == true
end

local function processReceipt(receiptInfo: any): Enum.ProductPurchaseDecision
	local ledger = receipts
	local ok, decision = pcall(function(): string
		if ledger == nil then
			return Purchases.NOT_PROCESSED_YET
		end
		return (ledger:process(receiptInfo))
	end)
	if ok and decision == Purchases.GRANTED then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

local function checkPasses(player: Player)
	local cache = passes
	if cache == nil then
		return
	end
	local userId = player.UserId
	for round = 0, LATER_ROUNDS do
		if player.Parent == nil then
			return
		end
		local ok, complete = pcall(cache.load, cache, userId)
		if ok and complete == true then
			return
		end
		if round < LATER_ROUNDS then
			task.wait(LATER_ROUND_SECONDS)
		end
	end
	if player.Parent ~= nil then
		warn("[MonetizationService] a game pass check never got an answer from the engine: treated as not owned")
	end
end

local function onPassPurchaseFinished(player: any, passId: any, wasPurchased: any)
	local cache = passes
	if cache == nil or typeof(player) ~= "Instance" or not player:IsA("Player") or player.Parent == nil then
		return
	end
	-- Yields while it asks the engine; the flag alone grants nothing.
	pcall(cache.confirmPurchase, cache, player.UserId, passId, wasPurchased)
end

function MonetizationService.Init(deps: any)
	dataService = deps.DataService
	eventService = deps.EventService
	totemService = deps.TotemService
	passes = Purchases.newPasses({
		passes = MonetizationConfig.gamePasses,
		owns = function(userId: number, passId: number): boolean
			return MarketplaceService:UserOwnsGamePassAsync(userId, passId)
		end,
		wait = task.wait,
		warn = warn,
	})
	receipts = Purchases.newReceipts({
		products = MonetizationConfig.products,
		grants = grants,
		findPlayer = function(userId: number): any
			return Players:GetPlayerByUserId(userId)
		end,
		getProfile = function(player: any): any
			return if dataService ~= nil then dataService.get(player) else nil
		end,
		save = saveNow,
		warn = warn,
	})
end

function MonetizationService.Start()
	-- A product on sale with no way to confirm a save can never be granted: say so now, by name, so it shows before a
	-- player pays and not at the first receipt (saveNow keeps its own warning for that receipt).
	local hasSave = dataService ~= nil and type(dataService.save) == "function"
	for _, name in Purchases.unsellable(MonetizationConfig.products, hasSave) do
		warn(
			string.format(
				"[MonetizationService] %s is on sale but DataService.save(player) does not exist: its receipts will not be granted until it does",
				name
			)
		)
	end
	MarketplaceService.ProcessReceipt = processReceipt
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(onPassPurchaseFinished)
	Players.PlayerAdded:Connect(checkPasses)
	Players.PlayerRemoving:Connect(function(player: Player)
		local cache = passes
		if cache ~= nil then
			cache:forget(player.UserId)
		end
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(checkPasses, player)
	end
end

return MonetizationService
