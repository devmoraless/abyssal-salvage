--!strict
-- Crimson Tide on the server: thin glue over the pure src/shared/Events (when a tide runs) and Events/Atmosphere
-- (what Lighting looks like), both tested in Lune. This file only owns the timer, the Lighting service and the remote.
--
-- For other services, through `deps.EventService` (never required directly):
--   isCrimsonTideActive() -> boolean      FishingService reads it into the roll's context: RNG applies the x2.5
--   summonCrimsonTide()   -> endsAt?      starts a tide now or extends the running one (the Summon product, AS-018)
--   isTotemActive()       -> boolean   FishingService reads it: the Global Totem (TotemService) adds luck and bite speed
--   getState()            -> ServerEventState with the crimsonTide and totem fields
-- Clients get EventStateChanged with { crimsonTide = { endsAt }? } on every change and when they join; `endsAt` is on
-- the clock of Workspace:GetServerTimeNow(), which clients share. The Totem and the Merchant are other tasks.
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Events = require(Shared:WaitForChild("Events"))
local Atmosphere = require(Shared:WaitForChild("Events"):WaitForChild("Atmosphere"))
local Net = require(Shared:WaitForChild("Net"))
local Theme = require(Shared:WaitForChild("Theme"))

local EventService = {}
EventService.Priority = 10

-- The longest the timer sleeps: a tide starts or ends at most this late.
local MAX_SLEEP_SECONDS = 1

local scheduler: Events.Scheduler?
local atmosphere: any
local stateChanged: RemoteEvent
local totemService: any -- deps.TotemService, never required directly
local merchantService: any -- deps.MerchantService, never required directly

local function clock(): number
	return Workspace:GetServerTimeNow()
end

-- Everything the clients should know: the Crimson Tide this service owns plus the Global Totem TotemService owns and the
-- Ghost Merchant MerchantService owns. EventStateChanged REPLACES what a client holds, so a message with only some of
-- them would erase the others.
local function fullState(current: Events.Scheduler?): { [string]: any }
	local state: { [string]: any } = {}
	if current then
		for key, value in current:state() do
			state[key] = value
		end
	end
	for _, other in { totemService, merchantService } do
		if other ~= nil and type(other.getState) == "function" then
			for key, value in other.getState() do
				state[key] = value
			end
		end
	end
	return state
end

-- Makes the world and the clients match the scheduler.
local function publish(current: Events.Scheduler)
	-- The sky is a visual: if it fails, the clients must still hear about the tide (their timer and the HUD depend on it).
	local ok, problem = pcall(atmosphere.set, atmosphere, current:isActive())
	if not ok then
		warn("[EventService] changing the atmosphere failed: " .. tostring(problem))
	end
	stateChanged:FireAllClients(fullState(current))
end

function EventService.isCrimsonTideActive(): boolean
	return scheduler ~= nil and scheduler:isActive()
end

-- FishingService asks this before a roll: the Global Totem adds luck and bite speed while it runs (TotemService).
function EventService.isTotemActive(): boolean
	return totemService ~= nil and type(totemService.isActive) == "function" and totemService.isActive() == true
end

function EventService.getState(): { [string]: any }
	return fullState(scheduler)
end

-- Starts a tide now, or extends the running one. Returns when it ends; nil before Init. The caller has already
-- decided the summon is paid for: no client can reach this.
function EventService.summonCrimsonTide(): number?
	local current = scheduler
	if current == nil then
		return nil
	end
	-- Apply, then publish, in the pure module: whatever the publish does, the caller hears when the tide ends and the
	-- purchase is granted once (a throw here would answer NotProcessedYet and Roblox's retry would extend it again).
	return current:summonThenTell(publish, warn)
end

function EventService.Init(deps: any)
	totemService = deps.TotemService -- optional: without it the state is the tide alone
	merchantService = deps.MerchantService -- optional too: the Ghost Merchant is its own task
	scheduler = Events.new(clock)
	atmosphere = Atmosphere.new(Lighting, {
		theme = Theme,
		newEffect = function()
			return Instance.new("ColorCorrectionEffect")
		end,
	})
	stateChanged = Net.getEvent(ReplicatedStorage, Instance.new, "EventStateChanged")
end

function EventService.Start()
	local current = scheduler :: Events.Scheduler
	-- Someone who joins in the middle of a tide learns about it at once.
	Players.PlayerAdded:Connect(function(player: Player)
		stateChanged:FireClient(player, fullState(current))
	end)
	task.spawn(function()
		while true do
			-- One failing tick is warned and the loop goes on: without this one error would end the tides for good.
			local ok, problem = pcall(function()
				if current:step() then
					publish(current)
				end
			end)
			local sleep = MAX_SLEEP_SECONDS
			if ok then
				local readOk, wait = pcall(function()
					return math.clamp(current:nextChangeAt() - clock(), 0, MAX_SLEEP_SECONDS)
				end)
				if readOk and type(wait) == "number" and wait == wait then
					sleep = wait
				end
			else
				-- A failing tick sleeps the full second, so a persistent error warns once a second, not once a frame.
				warn("[EventService] a timer tick failed: " .. tostring(problem))
			end
			task.wait(sleep)
		end
	end)
end

return EventService
