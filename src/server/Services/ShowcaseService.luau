--!strict
-- Carrying a catch: clones the creature model, scales it by weight and welds it to the player (GDD section 2.B).
-- Thin glue: the answers (how big, may this player carry it) come from src/shared/Showcase, tested in Lune.
--
-- The client only asks "carry fish X" or "stop" through CarryCatch. Everything else is decided here: the fish must be in
-- the player's own inventory, the model and its scale come from the server, and the carried id is kept in the profile
-- (profile.carried) so it survives a respawn. AS-012 (selling) should call ShowcaseService.stopCarrying(player) when the
-- carried fish is sold, through deps.ShowcaseService.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assets = require(Shared:WaitForChild("Assets"))
local RateLimit = require(Shared:WaitForChild("RateLimit"))
local Net = require(Shared:WaitForChild("Net"))
local Showcase = require(Shared:WaitForChild("Showcase"))

local ShowcaseService = {}
ShowcaseService.Priority = 20

local dataService: any
local limiter: RateLimit.Limiter
local visuals: { [Player]: Model } = {}
-- Assets.creature can yield (the first load of a generated mesh): while an attach waits, another one can start. Each attach
-- takes a ticket first and keeps its model only if it is still the latest afterwards.
local tickets = Showcase.newTickets()

local function clearVisual(player: Player)
	local model = visuals[player]
	visuals[player] = nil
	if model then
		model:Destroy()
	end
end

-- Destroys everything in the model that Showcase.keep refuses, before the model goes near a character.
local function sanitize(model: Model)
	local doomed: { Instance } = {}
	for _, descendant in model:GetDescendants() do
		if not Showcase.keep(descendant) then
			table.insert(doomed, descendant)
		end
	end
	for _, instance in doomed do
		instance:Destroy()
	end
end

-- Puts the model of `fish` on the player's character, scaled, held in front of them. Welded, massless, without
-- collision and invisible to raycasts, so it never pushes the player around, snags on the map or hides the prompts and
-- the aim of other players.
local function attach(player: Player, fish: any)
	clearVisual(player)
	local ticket = tickets.take(player)
	if player.Parent == nil then
		return
	end
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if root == nil or not root:IsA("BasePart") then
		return
	end
	local model = Assets.creature(fish.speciesId) -- may yield: the first load of a generated mesh
	-- It may have waited: a newer carry, stopping, the player leaving or a respawn can have happened meanwhile. A stale
	-- carry destroys its model; otherwise two models would be welded to one character and the first could never be removed.
	if
		model == nil
		or not tickets.isCurrent(player, ticket)
		or player.Parent == nil
		or player.Character ~= character
		or root.Parent ~= character
	then
		if model ~= nil then
			model:Destroy()
		end
		return
	end
	local primary = model.PrimaryPart
	if primary == nil then
		model:Destroy()
		return
	end
	sanitize(model)
	model:ScaleTo(Showcase.scale(fish.kg, fish.mutationId))
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = false
			part.Massless = true
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.CastShadow = false
		end
	end
	-- Hold the creature's HoldPoint just in front of the chest, a little farther out for a bigger model.
	local hold = primary:FindFirstChild("HoldPoint")
	local holdOffset = if hold and hold:IsA("Attachment") then hold.CFrame else CFrame.new()
	local size = model:GetExtentsSize()
	local target = root.CFrame * CFrame.new(0, 1, -(2 + size.Z / 2))
	-- Move the WHOLE model so that the primary part lands where it should. Setting primary.CFrame alone would leave
	-- every other part of a multi-part model where it was built, and the welds below would freeze it there.
	local desiredPrimary = target * holdOffset:Inverse()
	model:PivotTo(desiredPrimary * primary.CFrame:ToObjectSpace(model:GetPivot()))
	model.Parent = character
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = root
	weld.Part1 = primary
	weld.Parent = primary
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and part ~= primary then
			local inner = Instance.new("WeldConstraint")
			inner.Part0 = primary
			inner.Part1 = part
			inner.Parent = part
		end
	end
	visuals[player] = model
end

-- Stops carrying (for example because the fish was sold) and clears what the profile remembers.
function ShowcaseService.stopCarrying(player: Player)
	local profile = dataService.get(player)
	if profile then
		profile.carried = nil
	end
	tickets.cancel(player) -- a carry still waiting for its mesh must not appear after this
	clearVisual(player)
end

local function onCarry(player: Player, fishId: any)
	if not limiter:allow(player.UserId, "CarryCatch") then
		return
	end
	if player.Parent == nil then
		return -- they left: do not recreate any state for them
	end
	local profile = dataService.get(player)
	if profile == nil then
		return
	end
	local ok, fish = Showcase.canCarry(profile, fishId)
	if not ok then
		return -- unknown or foreign id: nothing changes
	end
	if fish == nil then
		ShowcaseService.stopCarrying(player)
		return
	end
	profile.carried = fish.id
	attach(player, fish)
end

-- Re-applies the carried fish after a respawn or a rejoin, if it is still in the inventory.
local function restore(player: Player)
	local profile = dataService.get(player)
	if profile == nil or profile.carried == nil then
		return
	end
	-- A character that has just spawned may not have its root part yet: wait for it (a few seconds at most).
	local character = player.Character
	if character then
		character:WaitForChild("HumanoidRootPart", 5)
	end
	if player.Parent == nil then
		return
	end
	local ok, fish = Showcase.canCarry(profile, profile.carried)
	if ok and fish ~= nil then
		attach(player, fish)
	else
		profile.carried = nil -- the fish is gone (sold or traded): forget it
	end
end

function ShowcaseService.Init(deps: any)
	dataService = deps.DataService
	limiter = RateLimit.new(Showcase.RATE_LIMITS, os.clock)
	Net.getEvent(ReplicatedStorage, Instance.new, "CarryCatch")
end

function ShowcaseService.Start()
	Net.getEvent(ReplicatedStorage, Instance.new, "CarryCatch").OnServerEvent:Connect(onCarry)
	dataService.onLoaded(function(player: Player)
		player.CharacterAdded:Connect(function()
			task.defer(restore, player)
		end)
		if player.Character then
			restore(player)
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		tickets.forget(player)
		clearVisual(player)
		limiter:forget(player.UserId)
	end)
end

return ShowcaseService
