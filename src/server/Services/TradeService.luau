--!strict
-- Trading between players on the server: thin glue over the pure src/shared/Trade (the state machine, the swap rules, the
-- player messages), tested in Lune. This file owns the remotes, the players, the "Intercambiar" prompt over each character,
-- the timer and what happens around a swap.
--
-- The client names a player, a trade id, a list of fish ids and a revision, and nothing else: it never sends a fish, a
-- weight or a price. Every handler checks the rate limit and the argument types, that the player is still here and that
-- their profile is loaded, then asks Trade to decide; the fish come from the SERVER's profile of whoever offers them.
--
-- For other services: nothing, TradeService offers no API.
-- Needs through `deps`: DataService (get, push, save), ShowcaseService (stopCarrying), MonetizationService (hasPass).
--
-- Known limit: the swap changes two profiles in memory at once, but DataStore saves one key at a time. A crash between the
-- two saves can leave a fish in both (or neither) of the saved profiles. Both are saved right after the swap, one after
-- the other; closing it completely needs a transaction DataService does not have.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Economy = require(Shared:WaitForChild("Economy"))
local Net = require(Shared:WaitForChild("Net"))
local RateLimit = require(Shared:WaitForChild("RateLimit"))
local Trade = require(Shared:WaitForChild("Trade"))

local TradeService = {}
TradeService.Priority = 35 -- after DataService (0), ShowcaseService (20) and MonetizationService (30)

-- A person taps a few buttons, never hundreds.
local LIMITS = {
	TradeRequest = { calls = 3, window = 10 },
	TradeRespond = { calls = 6, window = 10 },
	TradeSetOffer = { calls = 12, window = 10 },
	TradeConfirm = { calls = 8, window = 10 },
	TradeCancel = { calls = 6, window = 10 },
} :: { [string]: { calls: number, window: number } }

local EXPIRE_EVERY_SECONDS = 5
local MAX_BACKPACK_ROWS = 60 -- what the client is shown of its own backpack
local PROMPT_NAME = "TradePrompt"

local dataService: any
local showcaseService: any
local monetizationService: any
local trades: Trade.Machine
local limiter: RateLimit.Limiter
local stateChanged: RemoteEvent

-- Runs one step and warns instead of throwing: after the swap the fish have already moved, so a failing remote must not
-- undo or repeat anything, nor skip the next step.
local function guarded(label: string, step: () -> ())
	local ok, problem = pcall(step)
	if not ok then
		warn(string.format("[TradeService] %s failed: %s", label, tostring(problem)))
	end
end

local function playerOf(userId: number): Player?
	local player = Players:GetPlayerByUserId(userId)
	if player ~= nil and player.Parent ~= nil then
		return player
	end
	return nil
end

local function notice(player: Player, reason: string)
	local message = Trade.notice(reason)
	if message ~= nil then
		Net.getEvent(ReplicatedStorage, Instance.new, "Notice"):FireClient(player, message)
	end
end

-- What this player's screen shows of the trade: the pure view, the other player's name and the player's own backpack (the
-- client has no other way to know which fish it may offer; the server decides when an offer is made).
local function payloadFor(userId: number, id: number): { [string]: any }?
	local view = trades:view(id, userId)
	if view == nil then
		return nil
	end
	local partner = playerOf(view.partner)
	view.partnerName = if partner then partner.Name else "?"
	local backpack: { any } = {}
	local player = playerOf(userId)
	local profile = if player then dataService.get(player) else nil
	if profile ~= nil and type(profile.inventory) == "table" then
		for index, owned in profile.inventory do
			if index > MAX_BACKPACK_ROWS then
				break
			end
			table.insert(backpack, {
				id = owned.id,
				speciesId = owned.speciesId,
				kg = owned.kg,
				mutationId = owned.mutationId,
				value = owned.value,
			})
		end
	end
	view.backpack = backpack
	return { trade = view }
end

local function send(userId: number, payload: { [string]: any })
	local player = playerOf(userId)
	if player ~= nil then
		stateChanged:FireClient(player, payload)
	end
end

local function sendState(userId: number, id: number)
	local payload = payloadFor(userId, id)
	if payload ~= nil then
		send(userId, payload)
	end
end

local function sendBoth(a: number, b: number, id: number)
	sendState(a, id)
	sendState(b, id)
end

-- Tells a player their trade is over and why (the screen closes; the reason is also a toast).
local function sendClosed(userId: number, reason: string)
	send(userId, { closed = true, reason = reason })
	local player = playerOf(userId)
	if player ~= nil then
		notice(player, reason)
	end
end

local function infiniteStorage(player: Player): boolean
	local service = monetizationService
	local hasPass = if service ~= nil then service.hasPass else nil
	return type(hasPass) == "function" and hasPass(player, "InfiniteStorage") == true
end

-- Both confirmed: swap. Everything after the swap is protected and cannot undo it.
local function attemptSwap(id: number, aId: number, bId: number)
	local a, b = playerOf(aId), playerOf(bId)
	if a == nil or b == nil then
		trades:leave(aId)
		sendClosed(aId, "partner_left")
		sendClosed(bId, "partner_left")
		return
	end
	local profileA, profileB = dataService.get(a), dataService.get(b)
	if profileA == nil or profileB == nil then
		trades:leave(aId)
		sendClosed(aId, "cancelled")
		sendClosed(bId, "cancelled")
		return
	end
	-- What each side offers, read before the swap removes the trade: it decides who is saved first.
	local askerView = trades:view(id, aId)
	local result = trades:swap(id, { [aId] = profileA, [bId] = profileB }, {
		infinite = { [aId] = infiniteStorage(a), [bId] = infiniteStorage(b) },
	})
	if not result.ok then
		-- Tell both why. The trade is gone (a fish left) or still open and waiting for new confirmations (no room).
		notice(a, result.reason)
		notice(b, result.reason)
		if trades:view(id, aId) ~= nil then
			sendBoth(aId, bId, id)
		else
			sendClosed(aId, "offer_changed")
			sendClosed(bId, "offer_changed")
		end
		return
	end
	-- The fish have moved. A fish that changed owner stops being carried by the former owner.
	for _, side in { { a, profileA, aId }, { b, profileB, bId } } do
		local player, profile, userId = side[1], side[2], side[3]
		if Trade.carriedLost(profile, result.moved[userId]) then
			guarded("stopping a carried fish that was traded", function()
				if showcaseService ~= nil and type(showcaseService.stopCarrying) == "function" then
					showcaseService.stopCarrying(player)
				else
					profile.carried = nil
				end
			end)
		end
	end
	for _, side in { { a, profileA }, { b, profileB } } do
		local player, profile = side[1], side[2]
		guarded("refreshing the backpack", function()
			Net.getEvent(ReplicatedStorage, Instance.new, "ShopUpdated"):FireClient(player, Economy.snapshot(profile))
		end)
		guarded("refreshing the profile", function()
			if type(dataService.push) == "function" then
				dataService.push(player)
			end
		end)
	end
	guarded("telling the players", function()
		sendClosed(aId, "done")
		sendClosed(bId, "done")
	end)
	-- Save both now rather than at the next auto-save. The two profiles are two DataStore keys written one after the
	-- other, so the player who gave the most is saved first (and a failed save is tried once more): a crash in between
	-- then loses a trade at worst, it cannot leave a fish in two saved profiles.
	local first, second = a, b
	if askerView ~= nil then
		local order = Trade.saveOrder(aId, bId, askerView.mine, askerView.theirs)
		if order[1] == bId then
			first, second = b, a
		end
	end
	task.spawn(function()
		local giverSaved = false
		guarded("saving after a trade", function()
			if type(dataService.save) ~= "function" then
				return
			end
			giverSaved = dataService.save(first) == true
			if not giverSaved then
				task.wait(1)
				giverSaved = dataService.save(first) == true
			end
			if not giverSaved then
				warn("[TradeService] the profile of " .. first.Name .. " was not saved after a trade")
			end
		end)
		-- If the giver could not be saved, saving the receiver now could leave a fish in two saved profiles: leave both to
		-- the auto-save instead.
		if not giverSaved then
			return
		end
		guarded("saving after a trade", function()
			if dataService.save(second) ~= true then
				warn("[TradeService] the profile of " .. second.Name .. " was not saved after a trade")
			end
		end)
	end)
end

-- Common start of the handlers: the player is here, the rate limit allows it and their profile is loaded.
local function begin(player: Player, remote: string): any?
	if player.Parent == nil or not limiter:allow(player.UserId, remote) then
		return nil
	end
	return dataService.get(player)
end

local function onRequest(player: Player, targetUserId: any)
	local profile = begin(player, "TradeRequest")
	if profile == nil or type(targetUserId) ~= "number" then
		return
	end
	local target = if targetUserId == targetUserId then playerOf(targetUserId) else nil
	if target == nil then
		notice(player, "offline")
		return
	end
	if dataService.get(target) == nil then
		notice(player, "offline")
		return
	end
	local result = trades:request(player.UserId, target.UserId)
	if not result.ok then
		notice(player, result.reason)
		return
	end
	sendBoth(player.UserId, target.UserId, result.id)
end

local function onRespond(player: Player, id: any, accept: any)
	if begin(player, "TradeRespond") == nil then
		return
	end
	local before = if type(id) == "number" then trades:view(id, player.UserId) else nil
	local result = trades:respond(player.UserId, id, accept)
	if not result.ok then
		notice(player, result.reason)
		if before ~= nil and result.reason == "expired" then
			sendClosed(before.partner, "expired")
			sendClosed(player.UserId, "expired")
		end
		return
	end
	if before == nil then
		return
	end
	if result.state == "open" then
		sendBoth(player.UserId, before.partner, id :: number)
	else
		sendClosed(before.partner, "declined")
		send(player.UserId, { closed = true, reason = "cancelled" })
	end
end

local function onSetOffer(player: Player, id: any, fishIds: any)
	local profile = begin(player, "TradeSetOffer")
	if profile == nil then
		return
	end
	local result = trades:setOffer(player.UserId, id, fishIds, profile.inventory)
	local view = if type(id) == "number" then trades:view(id, player.UserId) else nil
	if not result.ok then
		notice(player, result.reason)
		if view ~= nil then
			sendState(player.UserId, id :: number) -- put the player's screen back to what is real
		end
		return
	end
	if view ~= nil then
		sendBoth(player.UserId, view.partner, id :: number)
	end
end

local function onConfirm(player: Player, id: any, revision: any)
	if begin(player, "TradeConfirm") == nil then
		return
	end
	local view = if type(id) == "number" then trades:view(id, player.UserId) else nil
	local result = trades:confirm(player.UserId, id, revision)
	if not result.ok then
		notice(player, result.reason)
		if view ~= nil then
			sendState(player.UserId, id :: number)
		end
		return
	end
	if view == nil then
		return
	end
	sendBoth(player.UserId, view.partner, id :: number)
	if result.both then
		attemptSwap(id :: number, player.UserId, view.partner)
	end
end

local function onCancel(player: Player, id: any)
	if begin(player, "TradeCancel") == nil then
		return
	end
	local result = trades:cancel(player.UserId, id)
	if not result.ok then
		return
	end
	sendClosed(result.other, "cancelled")
	send(player.UserId, { closed = true, reason = "cancelled" })
end

local function onLeaving(player: Player)
	limiter:forget(player.UserId)
	local result = trades:leave(player.UserId)
	if result.ok then
		sendClosed(result.other, "partner_left")
	end
end

-- Puts "Intercambiar" over a character so a player can ask another one by walking up to them. The prompt only carries the
-- target's id; the server decides everything when the request arrives (including refusing the player's own prompt).
local function addPrompt(player: Player, character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if root == nil or not root:IsA("BasePart") or player.Parent == nil or player.Character ~= character then
		return
	end
	if root:FindFirstChild(PROMPT_NAME) ~= nil then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = PROMPT_NAME
	prompt.ActionText = "Intercambiar"
	prompt.ObjectText = player.Name
	prompt.HoldDuration = 0.4
	prompt.MaxActivationDistance = 10
	prompt.RequiresLineOfSight = false
	prompt:SetAttribute("TargetUserId", player.UserId)
	prompt.Parent = root
end

function TradeService.Init(deps: any)
	dataService = deps.DataService
	showcaseService = deps.ShowcaseService
	monetizationService = deps.MonetizationService
	trades = Trade.new(os.clock, { settleSeconds = Trade.SETTLE_SECONDS })
	limiter = RateLimit.new(LIMITS, os.clock)
	stateChanged = Net.getEvent(ReplicatedStorage, Instance.new, "TradeStateChanged")
	for name in LIMITS do
		Net.getEvent(ReplicatedStorage, Instance.new, name)
	end
	Net.getEvent(ReplicatedStorage, Instance.new, "Notice")
	Net.getEvent(ReplicatedStorage, Instance.new, "ShopUpdated")
end

function TradeService.Start()
	Net.getEvent(ReplicatedStorage, Instance.new, "TradeRequest").OnServerEvent:Connect(onRequest)
	Net.getEvent(ReplicatedStorage, Instance.new, "TradeRespond").OnServerEvent:Connect(onRespond)
	Net.getEvent(ReplicatedStorage, Instance.new, "TradeSetOffer").OnServerEvent:Connect(onSetOffer)
	Net.getEvent(ReplicatedStorage, Instance.new, "TradeConfirm").OnServerEvent:Connect(onConfirm)
	Net.getEvent(ReplicatedStorage, Instance.new, "TradeCancel").OnServerEvent:Connect(onCancel)
	Players.PlayerRemoving:Connect(onLeaving)

	local function watch(player: Player)
		player.CharacterAdded:Connect(function(character: Model)
			task.spawn(addPrompt, player, character)
		end)
		if player.Character ~= nil then
			task.spawn(addPrompt, player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end

	-- Requests nobody answers and trades nobody touches close by themselves. One failing tick is warned and the loop
	-- goes on.
	task.spawn(function()
		while true do
			task.wait(EXPIRE_EVERY_SECONDS)
			local ok, closed = pcall(function()
				return trades:expire()
			end)
			if not ok then
				warn("[TradeService] expiring trades failed: " .. tostring(closed))
			else
				for _, entry in closed do
					for _, userId in entry.users do
						guarded("telling a player their trade expired", function()
							sendClosed(userId, entry.reason)
						end)
					end
				end
			end
		end
	end)
end

return TradeService
