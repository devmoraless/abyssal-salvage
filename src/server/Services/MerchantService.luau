--!strict
-- The Ghost Merchant on the server: thin glue over the pure src/shared/Merchant (when he is on the dock, the stock, what a
-- purchase checks and charges), tested in Lune. This file owns the timer, the stand he appears at, the remote and the
-- clients' view of him.
--
-- For other services, through `deps.MerchantService` (never required directly):
--   isOpen()         -> boolean          is he on the dock right now
--   getState()       -> ServerEventState with the merchant field ({} while he is away): EventService merges it into
--                                        EventStateChanged, which REPLACES what a client holds
--   baitsOf(player)  -> { [itemId]: n }  what this player bought this session (a copy)
--
-- What a bait DOES is an open question in spec.md (a human decides). Until then a purchase is real (coins charged, stock
-- taken, announced) but the bait is only counted here, in memory: it is not saved in the profile (that needs a profile
-- version and a migration) and nothing reads it yet, so it is lost when the player leaves.
--
-- The client names an item id and nothing else: no price, no amount. The handler checks the rate limit, the argument,
-- that the player stands at the stand and that their profile is loaded, then asks Merchant to decide. It does not yield
-- between the check and the change, so two requests cannot both take the last item.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy"))
local Merchant = require(Shared:WaitForChild("Merchant"))
local Net = require(Shared:WaitForChild("Net"))
local RateLimit = require(Shared:WaitForChild("RateLimit"))
local Theme = require(Shared:WaitForChild("Theme"))

local MerchantService = {}
MerchantService.Priority = 27 -- after DataService (0), EventService (10) and TotemService (25), before Monetization (30)

-- A person taps a buy button a few times, never hundreds.
local LIMITS = { BuyMerchantItem = { calls = 6, window = 10 } } :: { [string]: { calls: number, window: number } }

-- The longest the timer sleeps: he arrives or leaves at most this late.
local MAX_SLEEP_SECONDS = 1
local MAX_ITEM_ID_LENGTH = 40

local dataService: any
local eventService: any -- deps.EventService, never required directly
local machine: Merchant.Machine?
local limiter: RateLimit.Limiter
local stateChanged: RemoteEvent
local stand: Model? = nil
local warnedNoSpawn = false
local owned: { [number]: { [string]: number } } = {}

local function clock(): number
	return Workspace:GetServerTimeNow()
end

-- Runs one step and warns instead of throwing: the purchase is already charged when these run, so a failing announcement
-- must neither undo it nor skip the next step.
local function guarded(label: string, step: () -> ())
	local ok, problem = pcall(step)
	if not ok then
		warn(string.format("[MerchantService] %s failed: %s", label, tostring(problem)))
	end
end

function MerchantService.isOpen(): boolean
	return machine ~= nil and machine:isOpen()
end

function MerchantService.getState(): { [string]: any }
	return if machine ~= nil then machine:state() else {}
end

function MerchantService.baitsOf(player: any): { [string]: number }
	local copy: { [string]: number } = {}
	local mine = if typeof(player) == "Instance" and player:IsA("Player") then owned[player.UserId] else nil
	if mine ~= nil then
		for id, count in mine do
			copy[id] = count
		end
	end
	return copy
end

-- Everyone's view of the world: the tide, the totem and the merchant together (EventStateChanged replaces the state).
local function fullState(): { [string]: any }
	if eventService ~= nil and type(eventService.getState) == "function" then
		return eventService.getState()
	end
	return MerchantService.getState()
end

local function publish()
	stateChanged:FireAllClients(fullState())
end

-- Where he stands: the GhostMerchantSpawn marker MapService built, or nil before the map exists.
local function spawnPoint(): Vector3?
	local map = Workspace:FindFirstChild("Map")
	local rig = if map then map:FindFirstChild("CentralRig") else nil
	local marker = if rig then rig:FindFirstChild("GhostMerchantSpawn") else nil
	if marker ~= nil and marker:IsA("BasePart") then
		return marker.Position
	end
	return nil
end

local function part(model: Model, name: string, shape: Enum.PartType, size: Vector3, position: Vector3): Part
	local piece = Instance.new("Part")
	piece.Name = name
	piece.Shape = shape
	piece.Size = size
	piece.Position = position
	piece.Anchored = true
	piece.CanCollide = false
	piece.Material = Enum.Material.SmoothPlastic
	piece.Parent = model
	return piece
end

-- A cloaked figure with a lantern and a ProximityPrompt, drawn with simple Parts and the Theme's colors (the game must
-- stay playable without a generated model). Only while he is on the dock.
local function showStand()
	if stand ~= nil and stand.Parent ~= nil then
		return
	end
	local origin = spawnPoint()
	if origin == nil then
		if not warnedNoSpawn then
			warnedNoSpawn = true
			warn(
				"[MerchantService] Map/CentralRig/GhostMerchantSpawn does not exist: the merchant has no place to stand"
			)
		end
		return
	end
	local model = Instance.new("Model")
	model.Name = "GhostMerchant"
	local body = part(model, "Body", Enum.PartType.Block, Vector3.new(2.4, 4.4, 2.4), origin + Vector3.new(0, 2.3, 0))
	body.Color = Theme.color.surfaceRaised
	body.Transparency = 0.2
	local head = part(model, "Head", Enum.PartType.Ball, Vector3.new(2, 2, 2), origin + Vector3.new(0, 5.4, 0))
	head.Color = Theme.color.text
	head.Transparency = 0.3
	local lantern = part(model, "Lantern", Enum.PartType.Ball, Vector3.new(1, 1, 1), origin + Vector3.new(2, 3.4, 0))
	lantern.Color = Theme.color.accent
	lantern.Material = Enum.Material.Neon
	local light = Instance.new("PointLight")
	light.Color = Theme.color.accent
	light.Range = 14
	light.Parent = lantern
	model.PrimaryPart = body

	local tag = Instance.new("BillboardGui")
	tag.Name = "NameTag"
	tag.Size = UDim2.fromOffset(180, 40)
	tag.StudsOffset = Vector3.new(0, 4.4, 0)
	tag.AlwaysOnTop = true
	tag.Parent = head
	local text = Instance.new("TextLabel")
	text.Name = "Text"
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Text = "Mercader Fantasma"
	text.TextColor3 = Theme.color.accent
	text.TextScaled = true
	text.TextStrokeTransparency = 0.4
	text.Parent = tag

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "Prompt"
	prompt.ActionText = "Comprar"
	prompt.ObjectText = "Mercader Fantasma"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = 14
	prompt.Parent = body

	local map = Workspace:FindFirstChild("Map")
	model.Parent = if map then map else Workspace
	stand = model
end

local function hideStand()
	if stand ~= nil then
		stand:Destroy()
		stand = nil
	end
end

-- Is this player standing at the stand? The prompt only shows near him on the client, but a client can fire the remote
-- from anywhere, so the server measures. Fails closed: no stand or no character, no sale.
local function isNear(player: Player): boolean
	local model = stand
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if model == nil or model.Parent == nil or root == nil or not root:IsA("BasePart") then
		return false
	end
	return (model:GetPivot().Position - (root :: BasePart).Position).Magnitude <= Economy.REACH_STUDS
end

local function notify(player: Player, notice: { text: string, tone: string })
	Net.getEvent(ReplicatedStorage, Instance.new, "Notice"):FireClient(player, notice)
end

local function onBuy(player: Player, itemId: any)
	if player.Parent == nil or not limiter:allow(player.UserId, "BuyMerchantItem") then
		return
	end
	local current = machine
	if current == nil or type(itemId) ~= "string" or #itemId > MAX_ITEM_ID_LENGTH then
		return
	end
	if not isNear(player) then
		return
	end
	local profile = dataService.get(player)
	if profile == nil then
		return
	end
	local result = current:buy(profile, itemId)
	if not result.ok then
		-- Tell this player why, and what the shop really holds (their view may be a purchase behind).
		local notice = Merchant.refusalNotice(result.reason, itemId)
		if notice ~= nil then
			guarded("the refusal notice", function()
				notify(player, notice)
			end)
		end
		guarded("refreshing the shop view", function()
			stateChanged:FireClient(player, fullState())
		end)
		return
	end
	-- Charged and taken from the stock. Everything below is told AFTER the change and protected, so a failing remote
	-- cannot undo the purchase or make it happen twice.
	local mine = owned[player.UserId]
	if mine == nil then
		mine = {}
		owned[player.UserId] = mine
	end
	mine[itemId] = (mine[itemId] or 0) + 1
	guarded("the purchase notice", function()
		notify(player, Merchant.purchaseNotice(itemId, result.paid))
	end)
	guarded("the coins update", function()
		if type(dataService.push) == "function" then
			dataService.push(player)
		end
	end)
	guarded("publishing the new stock", publish)
end

-- One timer tick: he came or left since the last one, so the world and the clients match.
local function tick(current: Merchant.Machine)
	if not current:step() then
		return
	end
	if current:isOpen() then
		guarded("setting up the stand", showStand)
		guarded("the arrival announcement", function()
			Net.getEvent(ReplicatedStorage, Instance.new, "GlobalAnnouncement"):FireAllClients({
				text = "El Mercader Fantasma llegó al muelle: cebos míticos de stock limitado durante 10 minutos.",
			})
		end)
	else
		guarded("removing the stand", hideStand)
	end
	guarded("publishing the merchant state", publish)
end

function MerchantService.Init(deps: any)
	dataService = deps.DataService
	eventService = deps.EventService
	machine = Merchant.new(clock)
	limiter = RateLimit.new(LIMITS, os.clock)
	stateChanged = Net.getEvent(ReplicatedStorage, Instance.new, "EventStateChanged")
	Net.getEvent(ReplicatedStorage, Instance.new, "BuyMerchantItem")
	Net.getEvent(ReplicatedStorage, Instance.new, "Notice")
	Net.getEvent(ReplicatedStorage, Instance.new, "GlobalAnnouncement")
end

function MerchantService.Start()
	local current = machine :: Merchant.Machine
	Net.getEvent(ReplicatedStorage, Instance.new, "BuyMerchantItem").OnServerEvent:Connect(onBuy)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:forget(player.UserId)
		owned[player.UserId] = nil
	end)
	task.spawn(function()
		while true do
			-- One failing tick is warned and the loop goes on; after a failure it sleeps the full second so a
			-- persistent error warns once a second, not once a frame.
			local ok, problem = pcall(tick, current)
			local sleep = MAX_SLEEP_SECONDS
			if ok then
				local readOk, wait = pcall(function()
					return math.clamp(current:nextChangeAt() - clock(), 0, MAX_SLEEP_SECONDS)
				end)
				if readOk and type(wait) == "number" and wait == wait then
					sleep = wait
				end
			else
				warn("[MerchantService] a timer tick failed: " .. tostring(problem))
			end
			task.wait(sleep)
		end
	end)
end

return MerchantService
