--!strict
-- Thin glue between the remotes and the pure state machine in src/shared/Fishing. Everything the client sends is
-- untrusted: it is type-checked, rate-limited per player and per remote, and the server reads the player's position,
-- zone, harpoon and passes itself. The client never decides a catch, a weight, a price or a currency change.
--
-- Services come from `deps` (never required directly): DataService and RNGService. These hooks are optional and are
-- read only if the service exists, so this one works before the others land:
--   deps.EventService.isCrimsonTideActive() -> boolean      deps.EventService.isTotemActive() -> boolean
--   deps.MonetizationService.hasPass(player, "DoubleLuck" | "InfiniteStorage" | "AnomalyRadar") -> boolean
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Fishing = require(Shared:WaitForChild("Fishing"))
local Profile = require(Shared:WaitForChild("Profile"))
local RateLimit = require(Shared:WaitForChild("RateLimit"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Config = Shared:WaitForChild("Config")
local CreaturesConfig = require(Config:WaitForChild("CreaturesConfig"))
local MutationsConfig = require(Config:WaitForChild("MutationsConfig"))
local EconomyConfig = require(Config:WaitForChild("EconomyConfig"))
local EventsConfig = require(Config:WaitForChild("EventsConfig"))

local KICK_MESSAGE = "You were removed for sending impossible fishing requests."

local FishingService = {}
FishingService.Priority = 10

local dataService: any
local rngService: any
local services: any = {}
local machine: Fishing.Machine
local limiter: RateLimit.Limiter
local events: { [string]: RemoteEvent } = {}

-- Remotes are created here, idempotently: ReplicatedStorage.Remotes.<name>. Clients wait for them by name.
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

local function isActive(serviceName: string, method: string): boolean
	local service = services[serviceName]
	local fn = if service then service[method] else nil
	if type(fn) ~= "function" then
		return false
	end
	-- A hook that throws counts as "not active": another service must never be able to break every cast.
	local ok, value = pcall(fn)
	return ok and value == true
end

local function hasPass(player: Player, pass: string): boolean
	local service = services.MonetizationService
	local fn = if service then service.hasPass else nil
	if type(fn) ~= "function" then
		return false
	end
	local ok, value = pcall(fn, player, pass)
	return ok and value == true
end

-- Highest DepthTier among the FishingZones that contain the point (zones may overlap), nil when it is in none.
local function zoneTierAt(point: Vector3): number?
	local map = Workspace:FindFirstChild("Map")
	local zones = if map then map:FindFirstChild("FishingZones") else nil
	if zones == nil then
		return nil
	end
	local best: number? = nil
	for _, zone in zones:GetChildren() do
		local tier = zone:GetAttribute("DepthTier")
		if zone:IsA("BasePart") and type(tier) == "number" then
			local localPoint = zone.CFrame:PointToObjectSpace(point)
			local half = zone.Size / 2
			if
				math.abs(localPoint.X) <= half.X
				and math.abs(localPoint.Y) <= half.Y
				and math.abs(localPoint.Z) <= half.Z
			then
				if best == nil or tier > best then
					best = tier
				end
			end
		end
	end
	return best
end

-- Logs a flagged request and removes the player once they have sent too many.
local function handleRefusal(player: Player, what: string, result: any)
	if result.suspicious ~= true then
		return
	end
	warn(
		string.format(
			"[FishingService] %d sent an impossible %s: %s (strike %d)",
			player.UserId,
			what,
			tostring(result.reason),
			result.strikes or 0
		)
	)
	if result.kick == true then
		player:Kick(KICK_MESSAGE)
	end
end

-- Tells the player who cast why the cast was refused, and only that: the rule (which refusals are explained) and the
-- payload ({ reason } and nothing else) are Fishing.castRefusalPayload. A flagged refusal gets nothing at all, so a
-- modified client cannot tell it from a cast that is waiting for its bite.
local function explainRefusal(player: Player, result: any)
	local payload = Fishing.castRefusalPayload(result)
	if payload ~= nil then
		events.CastRefused:FireClient(player, payload)
	end
end

local function luckContext(player: Player, profile: any): any
	return {
		harpoonLevel = profile.harpoonLevel,
		totem = isActive("EventService", "isTotemActive"),
		doubleLuck = hasPass(player, "DoubleLuck"),
		crimsonTide = isActive("EventService", "isCrimsonTideActive"),
	}
end

-- The bite timer. A timer that fires a hair before the machine's own clock says "not_yet": try again shortly
-- instead of leaving the session stuck in waiting.
local BITE_RETRIES = 4
local BITE_RETRY_SECONDS = 0.5

local function tryBite(player: Player, userId: number, sessionId: string, retriesLeft: number)
	if player.Parent == nil then
		return
	end
	local bite = machine:bite(userId, sessionId)
	if bite.ok then
		-- Only the difficulty (and the species with the Anomaly Radar): the catch stays on the server.
		events.BiteTriggered:FireClient(player, { difficulty = bite.difficulty, speciesId = bite.speciesId })
	elseif bite.reason == "not_yet" and retriesLeft > 0 then
		task.delay(BITE_RETRY_SECONDS, tryBite, player, userId, sessionId, retriesLeft - 1)
	end
end

local function onRequestCast(player: Player, point: any)
	if not limiter:allow(player.UserId, "RequestCast") then
		return
	end
	if typeof(point) ~= "Vector3" then
		handleRefusal(player, "cast", machine:flag(player.UserId, "not_a_vector3"))
		return
	end
	local profile = dataService.get(player)
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if profile == nil or root == nil or not root:IsA("BasePart") then
		return
	end
	local context = luckContext(player, profile)
	local infinite = hasPass(player, "InfiniteStorage")
	local inventorySize = #profile.inventory
	local radar = hasPass(player, "AnomalyRadar")
	-- hasPass may yield: if the player left meanwhile, do not open a session nobody will ever close.
	if player.Parent == nil then
		return
	end
	local result = machine:cast(player.UserId, {
		origin = root.Position,
		point = point,
		zoneTier = zoneTierAt(point),
		harpoonLevel = profile.harpoonLevel,
		inventoryFull = inventorySize >= Profile.HARD_INVENTORY_CAP
			or (not infinite and inventorySize >= EconomyConfig.inventoryCap),
		radar = radar,
		biteSpeedBonus = if context.totem then EventsConfig.totem.biteSpeedBonus else 0,
		context = context,
	})
	if not result.ok then
		handleRefusal(player, "cast", result)
		explainRefusal(player, result)
		return
	end
	task.delay(result.biteAfter, tryBite, player, player.UserId, result.sessionId, BITE_RETRIES)
end

local function announcementText(player: Player, fish: any): string
	local species = CreaturesConfig.byId[fish.speciesId]
	local mutation = MutationsConfig.byId[fish.mutationId]
	local what = if fish.mutationId == "Normal" then species.name else mutation.name .. " " .. species.name
	return string.format("%s caught a %s (%.1f kg)!", player.DisplayName, what, fish.kg)
end

local function onSubmitExtraction(player: Player)
	if not limiter:allow(player.UserId, "SubmitExtraction") then
		return
	end
	-- Read everything the storing needs BEFORE the machine consumes the session: if the profile is gone (for example
	-- after a lost lock) the rolled fish must stay in the session, not vanish without a trace.
	local profile = dataService.get(player)
	if profile == nil then
		return
	end
	local infinite = hasPass(player, "InfiniteStorage")
	-- hasPass may yield: if the player left meanwhile, PlayerRemoving already cleared the session and the strikes, so
	-- an extract now would be refused as "no_bite" and leave a strike behind for a player who is gone.
	if player.Parent == nil then
		return
	end
	local result = machine:extract(player.UserId)
	if not result.ok then
		handleRefusal(player, "extraction", result)
		return
	end
	local fish = result.fish
	local added = Profile.addCatch(profile, fish, {
		inventoryCap = EconomyConfig.inventoryCap,
		infiniteStorage = infinite,
	})
	if not added.ok then
		-- The cast already refuses a full inventory, so this is rare (a trade landed in between): the catch is lost.
		warn(
			string.format("[FishingService] could not store a catch for %d: %s", player.UserId, tostring(added.reason))
		)
		return
	end
	events.CatchRevealed:FireClient(player, { fish = fish, isRecord = added.isRecord })
	if result.announce then
		events.GlobalAnnouncement:FireAllClients({ text = announcementText(player, fish), mutationId = fish.mutationId })
	end
end

local function onCancelFishing(player: Player)
	if limiter:allow(player.UserId, "CancelFishing") then
		machine:cancel(player.UserId)
	end
end

function FishingService.Init(deps: any)
	services = deps
	dataService = deps.DataService
	rngService = deps.RNGService
	machine = Fishing.new({
		clock = os.clock,
		timestamp = os.time,
		random = Random.new(),
		roll = function(zone: number, context: any)
			return rngService.roll(zone, context)
		end,
		newFishId = function(): string
			return HttpService:GenerateGUID(false)
		end,
	})
	limiter = RateLimit.new(Fishing.RATE_LIMITS, os.clock)
	for _, name in
		{
			"BiteTriggered",
			"CastRefused",
			"CatchRevealed",
			"GlobalAnnouncement",
			"RequestCast",
			"SubmitExtraction",
			"CancelFishing",
		}
	do
		events[name] = getEvent(name)
	end
end

function FishingService.Start()
	events.RequestCast.OnServerEvent:Connect(onRequestCast)
	events.SubmitExtraction.OnServerEvent:Connect(onSubmitExtraction)
	events.CancelFishing.OnServerEvent:Connect(onCancelFishing)
	Players.PlayerRemoving:Connect(function(player: Player)
		machine:leave(player.UserId)
		limiter:forget(player.UserId)
	end)
end

return FishingService
