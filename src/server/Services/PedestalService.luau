--!strict
-- Display pedestals on the server (spec.md, Status; GDD section 2.B). Thin glue over the pure src/shared/Pedestals,
-- tested in Lune: who holds a pedestal, which fish is the trophy, what the sign says and who is owed a tip are all
-- decided there. This file owns the remotes, the prompts, the models and the timer.
--
-- The client is hostile. ClaimPedestal and ReleasePedestal carry one value, the pedestal index, and it is only
-- accepted as an integer from 1 to 12. Everything else is the server's: the owner comes from the board, the trophy
-- from the player's own profile, the distance from the character the server sees, and both remotes (and the prompt)
-- are rate-limited per player. A player claims by the pedestal's ProximityPrompt, which this service adds; its
-- trigger goes through the same checks as the remote.
--
-- For other services, through `deps.PedestalService` (never required directly):
--   refresh(player)   call it after the player's inventory changes (a catch, a sale, a trade) so the pedestal shows
--                     the new best fish at once. Without the call the timer picks it up within TICK_SECONDS.
-- Optional hook, read only if it exists: deps.DataService.push(player) (AS-036) after a tip, so the HUD shows the coins.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assets = require(Shared:WaitForChild("Assets"))
local Pedestals = require(Shared:WaitForChild("Pedestals"))
local RateLimit = require(Shared:WaitForChild("RateLimit"))
local Net = require(Shared:WaitForChild("Net"))
local Showcase = require(Shared:WaitForChild("Showcase"))
local Theme = require(Shared:WaitForChild("Theme"))

local PROMPT_NAME = "PedestalPrompt"
local TROPHY_NAME = "Trophy"
local SIGN_NAME = "PedestalSign"
-- Studs. The sign is a BillboardGui sized in studs, so it shrinks with distance like the trophy does.
local TROPHY_GAP = 0.2 -- between the pedestal's top and the trophy
local SIGN_WIDTH = 9
local SIGN_HEIGHT = 4.5
local SIGN_GAP = 1
local SIGN_MAX_DISTANCE = 90

type Slot = {
	anchor: BasePart, -- the part the prompt and the sign hang from
	center: Vector3, -- what the claim distance is measured to
	top: Vector3, -- where the trophy rests
	prompt: ProximityPrompt,
	trophy: Model?,
	sign: BillboardGui?,
}

local PedestalService = {}
PedestalService.Priority = 20

local dataService: any
local board: Pedestals.Board
local limiter: RateLimit.Limiter
local slots: { [number]: Slot } = {}

-- Removes the trophy and the sign of a pedestal and offers it again.
local function clearDisplay(index: number)
	local slot = slots[index]
	if slot == nil then
		return
	end
	local trophy, sign = slot.trophy, slot.sign
	slot.trophy, slot.sign = nil, nil
	if trophy then
		trophy:Destroy()
	end
	if sign then
		sign:Destroy()
	end
	slot.prompt.ActionText = Pedestals.CLAIM_TEXT
end

-- The creature model for a pedestal: cleaned with Showcase.keep (nothing with scripts, seats, prompts or forces can
-- stand on a pedestal), scaled by weight and mutation, anchored and without collision. nil when it cannot be built.
local function buildTrophy(fish: any): Model?
	local ok, model = pcall(Assets.creature, fish.speciesId)
	if not ok or typeof(model) ~= "Instance" then
		return nil
	end
	if not model:IsA("Model") or not Showcase.keep(model) then
		model:Destroy()
		return nil
	end
	local doomed: { Instance } = {}
	for _, descendant in model:GetDescendants() do
		-- The model's own name tag goes too: the pedestal's sign already says what it is.
		if not Showcase.keep(descendant) or descendant:IsA("BillboardGui") then
			table.insert(doomed, descendant)
		end
	end
	for _, instance in doomed do
		instance:Destroy()
	end
	model:ScaleTo(Showcase.scale(fish.kg, fish.mutationId))
	local parts = 0
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			parts += 1
			part.Anchored = true
			part.Massless = true
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
		end
	end
	if parts == 0 then
		model:Destroy()
		return nil
	end
	model.Name = TROPHY_NAME
	return model
end

local function addLine(parent: Instance, name: string, text: string, font: Enum.Font, color: Color3, order: number)
	if text == "" then
		return
	end
	local line = Instance.new("TextLabel")
	line.Name = name
	line.RichText = false -- a display name is the player's own text: it is never read as markup
	line.Text = text
	line.Font = font
	line.TextColor3 = color
	line.TextScaled = true
	line.BackgroundTransparency = 1
	line.Size = UDim2.fromScale(1, 0.25)
	line.LayoutOrder = order
	line.Parent = parent
end

-- The BillboardGui above a claimed pedestal: name, mutation, weight and owner. Every color and font is Theme's.
local function buildSign(slot: Slot, card: Pedestals.Card, trophyHeight: number): BillboardGui
	local sign = Instance.new("BillboardGui")
	sign.Name = SIGN_NAME
	sign.Size = UDim2.fromScale(SIGN_WIDTH, SIGN_HEIGHT)
	sign.StudsOffsetWorldSpace =
		Vector3.new(0, slot.top.Y - slot.anchor.Position.Y + trophyHeight + SIGN_GAP + SIGN_HEIGHT / 2, 0)
	sign.MaxDistance = SIGN_MAX_DISTANCE
	sign.AlwaysOnTop = false
	sign.LightInfluence = 0
	sign.Adornee = slot.anchor

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Size = UDim2.fromScale(1, 1)
	panel.BackgroundColor3 = Theme.color.surface
	panel.BackgroundTransparency = Theme.panel.transparency
	panel.BorderSizePixel = 0
	panel.Parent = sign
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.1, 0)
	corner.Parent = panel
	local stroke = Instance.new("UIStroke")
	stroke.Color = Theme.color.outline
	stroke.Thickness = Theme.stroke.thickness
	stroke.Parent = panel
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0.06, 0)
	padding.PaddingBottom = UDim.new(0.06, 0)
	padding.PaddingLeft = UDim.new(0.04, 0)
	padding.PaddingRight = UDim.new(0.04, 0)
	padding.Parent = panel
	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Vertical
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Parent = panel

	local mutationColor = (Theme.mutation :: any)[card.mutationId] or Theme.color.text
	addLine(panel, "FishName", card.name, Theme.font.title, Theme.color.text, 1)
	addLine(panel, "Mutation", card.mutation, Theme.font.body, mutationColor, 2)
	addLine(panel, "Weight", card.weight, Theme.font.number, Theme.color.text, 3)
	addLine(panel, "Owner", card.owner, Theme.font.body, Theme.color.textMuted, 4)
	sign.Parent = slot.anchor
	return sign
end

-- Draws pedestal `index` for its owner: the trophy (if they have a fish) and the sign.
local function render(index: number, player: Player, fish: any)
	local slot = slots[index]
	if slot == nil then
		return
	end
	clearDisplay(index)
	slot.prompt.ActionText = Pedestals.RELEASE_TEXT
	local trophyHeight = 0
	local model = if fish then buildTrophy(fish) else nil
	-- Building a model may yield (a generated mesh): the pedestal may have changed hands or fish meanwhile.
	local userId = player.UserId
	if board:ownerOf(index) ~= userId or board:trophyOf(userId) ~= (if fish then fish.id else nil) or slot.sign then
		if model then
			model:Destroy()
		end
		return
	end
	if model then
		local boxCFrame, boxSize = model:GetBoundingBox()
		local target = slot.top + Vector3.new(0, boxSize.Y / 2 + TROPHY_GAP, 0)
		model:PivotTo(model:GetPivot() + (target - boxCFrame.Position))
		model.Parent = slot.anchor
		slot.trophy = model
		trophyHeight = boxSize.Y + TROPHY_GAP
	end
	slot.sign = buildSign(slot, Pedestals.display(fish, player.DisplayName), trophyHeight)
end

-- Shows the player's current best fish on their pedestal. Cheap when nothing changed. Other services call it
-- through deps after they change the inventory; a player with no pedestal is ignored.
function PedestalService.refresh(player: Player)
	local userId = player.UserId
	local index = board:pedestalOf(userId)
	if index == nil then
		return
	end
	local slot = slots[index]
	-- A profile that is not there (not loaded yet, or lost to another server) shows nothing and earns nothing.
	local fish = Pedestals.bestTrophy(dataService.get(player))
	local changed = board:setTrophy(userId, if fish then fish.id else nil)
	if changed or (slot ~= nil and slot.sign == nil) then
		render(index, player, fish)
	end
end

-- Studs from the player's character to the pedestal, as the server sees them. nil when it cannot be measured (no
-- pedestal on the map, no character): the board refuses an unknown distance.
local function distanceTo(player: Player, index: any): number?
	local slot = if Pedestals.validIndex(index) then slots[index] else nil
	local character = player.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if slot == nil or root == nil or not root:IsA("BasePart") then
		return nil
	end
	return (root.Position - slot.center).Magnitude
end

local function flag(player: Player, what: string, index: any)
	-- Only the type is logged: the value itself is whatever the client chose to send.
	warn(string.format("[PedestalService] %d sent an impossible %s index (%s)", player.UserId, what, typeof(index)))
end

local function onClaim(player: Player, index: any)
	if not limiter:allow(player.UserId, "ClaimPedestal") then
		return
	end
	if player.Parent == nil or dataService.get(player) == nil then
		return -- they left, or their profile is not loaded yet: no state is created for them
	end
	local result = board:claim(player.UserId, index, distanceTo(player, index))
	if not result.ok then
		if result.suspicious then
			flag(player, "claim", index)
		end
		return
	end
	PedestalService.refresh(player)
end

local function onRelease(player: Player, index: any)
	if not limiter:allow(player.UserId, "ReleasePedestal") then
		return
	end
	local result = board:release(player.UserId, index)
	if not result.ok then
		if result.suspicious then
			flag(player, "release", index)
		end
		return
	end
	clearDisplay(index)
end

-- The prompt of pedestal `index`: its owner releases it, anyone else asks to claim it. Same checks as the remotes.
local function onPrompt(player: Player, index: number)
	if board:ownerOf(index) == player.UserId then
		onRelease(player, index)
	else
		onClaim(player, index)
	end
end

local function onPlayerRemoving(player: Player)
	local index = board:leave(player.UserId)
	if index then
		clearDisplay(index)
	end
	limiter:forget(player.UserId)
end

-- One pedestal of the map: a Part (the layout's) or a hand-made Model with a part in it.
local function adopt(index: number, pedestal: Instance)
	local anchor: BasePart? = nil
	local boxCFrame: CFrame, boxSize: Vector3
	if pedestal:IsA("BasePart") then
		anchor, boxCFrame, boxSize = pedestal, pedestal.CFrame, pedestal.Size
	elseif pedestal:IsA("Model") then
		anchor = pedestal.PrimaryPart or pedestal:FindFirstChildWhichIsA("BasePart", true)
		boxCFrame, boxSize = pedestal:GetBoundingBox()
	end
	if anchor == nil then
		warn(string.format("[PedestalService] Pedestal_%d has no part: it cannot be claimed", index))
		return
	end
	local found = anchor:FindFirstChild(PROMPT_NAME)
	local prompt: ProximityPrompt
	if found and found:IsA("ProximityPrompt") then
		prompt = found
	else
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = PROMPT_NAME
		prompt.Parent = anchor
	end
	prompt.ObjectText = Pedestals.PROMPT_OBJECT_TEXT
	prompt.ActionText = Pedestals.CLAIM_TEXT
	prompt.HoldDuration = 0.5
	prompt.MaxActivationDistance = Pedestals.PROMPT_DISTANCE
	prompt.RequiresLineOfSight = false -- the trophy stands between the player and the pedestal
	slots[index] = {
		anchor = anchor,
		center = boxCFrame.Position,
		top = boxCFrame.Position + Vector3.new(0, boxSize.Y / 2, 0),
		prompt = prompt,
		trophy = nil,
		sign = nil,
	}
	prompt.Triggered:Connect(function(player: Player)
		onPrompt(player, index)
	end)
end

-- Pays one tip on the server, into the live profile DataService holds (its auto-save persists it).
local function pay(tip: Pedestals.Tip)
	local player = Players:GetPlayerByUserId(tip.userId)
	if player == nil then
		return
	end
	if not Pedestals.credit(dataService.get(player), tip.coins) then
		return
	end
	local push = dataService.push -- AS-036: tells the player's HUD about the new coins; absent until it lands
	if type(push) == "function" then
		push(player)
	end
end

-- Every TICK_SECONDS: follow each owner's best fish, then pay the tips that are due.
-- Each pedestal and each tip is protected on its own: one broken pedestal (a model that failed, a profile in a bad
-- state) is warned and the other eleven still follow their owners and pay their tips.
local function step()
	for index = 1, Pedestals.COUNT do
		local ok, problem = pcall(function()
			local userId = board:ownerOf(index)
			if userId then
				local player = Players:GetPlayerByUserId(userId)
				if player then
					PedestalService.refresh(player)
				else
					-- PlayerRemoving already frees it; this only catches an owner the event somehow missed.
					board:leave(userId)
					clearDisplay(index)
				end
			end
		end)
		if not ok then
			warn(string.format("[PedestalService] pedestal %d failed: %s", index, tostring(problem)))
		end
	end
	for _, tip in board:collectTips() do
		local ok, problem = pcall(pay, tip)
		if not ok then
			warn("[PedestalService] paying a tip failed: " .. tostring(problem))
		end
	end
end

function PedestalService.Init(deps: any)
	dataService = deps.DataService
	board = Pedestals.new(os.clock)
	limiter = RateLimit.new(Pedestals.RATE_LIMITS, os.clock)
	Net.getEvent(ReplicatedStorage, Instance.new, "ClaimPedestal")
	Net.getEvent(ReplicatedStorage, Instance.new, "ReleasePedestal")
end

function PedestalService.Start()
	-- Assets is the only code that reads Workspace.Map; MapService (Priority -1) has already built it.
	local folder = Assets.map():FindFirstChild("DisplayPedestals")
	for index = 1, Pedestals.COUNT do
		local pedestal = if folder then folder:FindFirstChild("Pedestal_" .. index) else nil
		if pedestal then
			adopt(index, pedestal)
		else
			warn(string.format("[PedestalService] Pedestal_%d is missing from the map", index))
		end
	end
	Net.getEvent(ReplicatedStorage, Instance.new, "ClaimPedestal").OnServerEvent:Connect(onClaim)
	Net.getEvent(ReplicatedStorage, Instance.new, "ReleasePedestal").OnServerEvent:Connect(onRelease)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	task.spawn(function()
		while true do
			task.wait(Pedestals.TICK_SECONDS)
			local ok, problem = pcall(step :: () -> any)
			if not ok then
				warn("[PedestalService] step failed: " .. tostring(problem))
			end
		end
	end)
end

return PedestalService
