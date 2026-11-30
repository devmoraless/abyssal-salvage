--!strict
-- The Global Sonar Totem on the server: thin glue over src/shared/Totem (the buff, its extension and the coin purchase,
-- tested in Lune). This file owns the remotes, the announcement, the ripples and the clock.
--
-- For other services, through `deps.TotemService` (never required directly):
--   isActive() -> boolean                     bonuses() -> { luck, biteSpeed }
--   getState() -> { totem = { endsAt, by }? } the totem field of ServerEventState
--   activateByProduct(name) -> endsAt?        the GlobalTotemBoost Developer Product (MonetizationService, after the
--                                             purchase is granted); it starts or extends the buff exactly like coins.
--                                             It returns nil when it applied nothing (no usable name, or the buff already
--                                             holds an hour and cannot take another 15 minutes): the caller must
--                                             then NOT report the purchase as granted, or the buyer pays for no buff
-- FishingService already asks `deps.EventService.isTotemActive()`; EventService forwards to this service (see the request
-- in the PR). The client sends nothing but "activate" (ActivateTotem, no arguments); who pays, how much and for how long is
-- decided here, and the server measures that the player is at the totem.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RateLimit = require(Shared:WaitForChild("RateLimit"))
local Net = require(Shared:WaitForChild("Net"))
local Theme = require(Shared:WaitForChild("Theme"))
local Totem = require(Shared:WaitForChild("Totem"))

local TotemService = {}
TotemService.Priority = 25 -- after DataService (0) and EventService (10)

local REACH_STUDS = 24 -- how far from the totem a player may be; the prompt's own distance is smaller
local WATER_Y = -1.9 -- just under the sea surface MapLayout builds (top at y = -2)
local RIPPLE_EVERY_SECONDS = 3
local RIPPLE_SECONDS = 5
local RIPPLE_FROM, RIPPLE_TO = 60, 220 -- diameters in studs: it starts under the platform and spreads into the sea

local totem: Totem.Machine
local dataService: any
local eventService: any
local limiter: RateLimit.Limiter
local stateChanged: RemoteEvent
local rippling = false
local lastRequest: { [number]: number } = {} -- UserId -> os.clock() of their last accepted request
local DEBOUNCE_SECONDS = 2
local HOLD_SECONDS = 1 -- hold the prompt this long: a stray tap must not spend the player's coins

local function clock(): number
	return Workspace:GetServerTimeNow()
end

local function totemModel(): Instance?
	local map = Workspace:FindFirstChild("Map")
	local rig = if map then map:FindFirstChild("CentralRig") else nil
	return if rig then rig:FindFirstChild("GlobalTotem") else nil
end

-- Is this player standing at the totem? The prompt only appears near it on the client, but a client can fire the remote
-- from anywhere, so the server measures. Fails closed: no totem, no character, no activation.
local function isNear(player: Player): boolean
	local model = totemModel()
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if model == nil or root == nil or not model:IsA("PVInstance") or not root:IsA("BasePart") then
		return false
	end
	return ((model :: PVInstance):GetPivot().Position - (root :: BasePart).Position).Magnitude <= REACH_STUDS
end

-- The whole ServerEventState: the Crimson Tide EventService owns, plus the totem. EventStateChanged replaces what the
-- client knows, so a message with only one of the two would erase the other.
local function fullState(): { [string]: any }
	local state: { [string]: any } = {}
	if eventService ~= nil and type(eventService.getState) == "function" then
		for key, value in eventService.getState() do
			state[key] = value
		end
	end
	for key, value in totem:state() do
		state[key] = value
	end
	return state
end

local function publish()
	stateChanged:FireAllClients(fullState())
end

-- One ring that starts under the platform and spreads over the sea while it fades: the totem is working.
local function ripple()
	local model = totemModel()
	if model == nil or not model:IsA("PVInstance") then
		return
	end
	local center = (model :: PVInstance):GetPivot().Position
	local ring = Instance.new("Part")
	ring.Name = "TotemRipple"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Material = Enum.Material.Neon
	ring.Color = Theme.color.accent
	ring.Transparency = 0.5
	local rotation = CFrame.Angles(0, 0, math.rad(90)) -- a cylinder lies along X: stand it up
	ring.Size = Vector3.new(0.2, RIPPLE_FROM, RIPPLE_FROM)
	ring.CFrame = CFrame.new(center.X, WATER_Y, center.Z) * rotation
	ring.Parent = Workspace
	local tween =
		TweenService:Create(ring, TweenInfo.new(RIPPLE_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.2, RIPPLE_TO, RIPPLE_TO),
			Transparency = 1,
		})
	tween:Play()
	task.delay(RIPPLE_SECONDS + 0.2, function()
		ring:Destroy()
	end)
end

-- Ripples every few seconds for as long as the buff runs. One loop at a time: an extension keeps the same loop going.
local function startRipples()
	if rippling then
		return
	end
	rippling = true
	task.spawn(function()
		while totem:isActive() do
			pcall(ripple) -- a visual that fails must not end the loop, or the "buff is over" message would never go out
			task.wait(RIPPLE_EVERY_SECONDS)
		end
		rippling = false
		publish() -- the buff ended: tell the clients (EventService only speaks about the tide)
	end)
end

-- Runs one step of the announcement and warns instead of throwing, so one failing step never skips the next one.
local function guarded(label: string, step: () -> ())
	local ok, problem = pcall(step)
	if not ok then
		warn(string.format("[TotemService] %s failed: %s", label, tostring(problem)))
	end
end

-- What every activation does once the buff is on, however it was paid: tell the clients, name the benefactor, ripples.
-- Each step is protected on its own: the buff is already applied (and paid for), and the ripples loop is what sends the
-- "buff is over" message, so it must start even when the publish or the announcement fails.
local function afterActivation(name: string)
	guarded("publishing the totem state", publish)
	guarded("the announcement", function()
		Net.getEvent(ReplicatedStorage, Instance.new, "GlobalAnnouncement"):FireAllClients({
			text = string.format(
				"%s activó el Tótem de Sonar Global: más suerte y picadas más rápidas para todos.",
				name
			),
		})
	end)
	guarded("starting the ripples", startRipples)
end

function TotemService.isActive(): boolean
	return totem ~= nil and totem:isActive()
end

function TotemService.bonuses(): Totem.Bonuses
	return if totem ~= nil then totem:bonuses() else { luck = 0, biteSpeed = 0 }
end

function TotemService.getState(): { [string]: any }
	return if totem ~= nil then totem:state() else {}
end

-- The Developer Product path. The caller (MonetizationService) has already granted the purchase; no client can reach this.
function TotemService.activateByProduct(name: any): number?
	if totem == nil then
		return nil
	end
	-- Apply, then tell, in the pure module: whatever the announcement does, the caller hears when the buff ends and the
	-- purchase is granted once (a throw here would answer NotProcessedYet and Roblox's retry would grant it again).
	return totem:activateThenTell(name, afterActivation, warn)
end

-- The coin path: a player at the totem asks to activate it. Everything is checked before anything changes.
local function request(player: Player)
	if player.Parent == nil or not limiter:allow(player.UserId, "ActivateTotem") then
		return
	end
	-- The prompt and the remote are two ways in to the same paid action: one press must never charge twice.
	local now = os.clock()
	local last = lastRequest[player.UserId]
	if last ~= nil and now - last < DEBOUNCE_SECONDS then
		return
	end
	lastRequest[player.UserId] = now
	if not isNear(player) then
		return
	end
	local profile = dataService.get(player)
	if profile == nil then
		return
	end
	local result = totem:buy(profile, player.Name)
	if not result.ok then
		-- Tell this player why nothing happened (a toast through Notice); the rate limit and the debounce bound how often.
		local notice = Totem.refusalNotice(result.reason)
		if notice then
			Net.getEvent(ReplicatedStorage, Instance.new, "Notice"):FireClient(player, notice)
		end
		return
	end
	Totem.announce(afterActivation, Totem.cleanName(player.Name) :: string, warn)
	-- The coins changed: refresh the HUD through the one producer of ProfileUpdated when it exists (AS-036).
	if type(dataService.push) == "function" then
		dataService.push(player)
	end
end

local function onPromptTriggered(prompt: ProximityPrompt, player: Player)
	local current: Instance? = prompt.Parent
	while current ~= nil do
		if current.Name == "GlobalTotem" then
			request(player)
			return
		end
		current = current.Parent
	end
end

function TotemService.Init(deps: any)
	dataService = deps.DataService
	eventService = deps.EventService
	totem = Totem.new(clock)
	limiter = RateLimit.new({ ActivateTotem = { calls = 3, window = 10 } }, os.clock)
	stateChanged = Net.getEvent(ReplicatedStorage, Instance.new, "EventStateChanged")
	Net.getEvent(ReplicatedStorage, Instance.new, "ActivateTotem")
	Net.getEvent(ReplicatedStorage, Instance.new, "GlobalAnnouncement")
	Net.getEvent(ReplicatedStorage, Instance.new, "Notice")
end

function TotemService.Start()
	Net.getEvent(ReplicatedStorage, Instance.new, "ActivateTotem").OnServerEvent:Connect(request)
	ProximityPromptService.PromptTriggered:Connect(onPromptTriggered)
	Players.PlayerAdded:Connect(function(player: Player)
		stateChanged:FireClient(player, fullState())
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		limiter:forget(player.UserId)
		lastRequest[player.UserId] = nil
	end)
	-- MapLayout builds the prompt with no hold time; make the paid action need a short hold.
	local model = totemModel()
	local prompt = if model then model:FindFirstChildWhichIsA("ProximityPrompt", true) else nil
	if prompt then
		prompt.HoldDuration = HOLD_SECONDS
	end
end

return TotemService
