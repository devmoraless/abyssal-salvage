--!strict
-- The daily streak screen (AS-016): the seven rewards as a strip, today's reward as the hero, and the claim button. A
-- screen module for UIController: Open() draws the latest view the server sent, Close() removes it. It opens itself once
-- per session when the server says there is something to claim (a player who joins on a new UTC day is offered that day's
-- reward at once), and redraws when the server sends a new view (after a claim).
--
-- The client only shows what the server sent (StreakUpdated: canClaim, nextDay, reward, rows) and asks through
-- ClaimDailyStreak. The server decides the day, the reward and whether it was already claimed.
--
-- Recipe: list. Hero: today's reward, the biggest text on the panel. The seven days sit in one row so the panel stays short
-- enough to clear the thumbstick and jump button on a phone. Built only from the UI kit and the Theme.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared:WaitForChild("Theme"))
local Kit = require("./kit")

-- Player-visible text, in Spanish.
local TEXT = {
	title = "Racha diaria",
	today = "Día %d de 7",
	tomorrow = "Vuelve mañana",
	tomorrowReward = "Mañana: $%d",
	reward = "$%d",
	claim = "Reclamar",
	close = "Cerrar",
}

local PANEL_WIDTH = 300
local DAYS = 7

local StreakScreen = {}

local state: any = nil
local latest: any = nil -- the last StreakUpdated view
local offered = false -- the screen opened itself already this session
local remotes: any = nil

local function claim()
	local event = if remotes then remotes:FindFirstChild("ClaimDailyStreak") else nil
	if event then
		(event :: RemoteEvent):FireServer()
	end
end

-- One day of the strip: its number on top and its reward below. Claimed days are dimmed, today stands out in the accent
-- color, the rest look like the panel.
local function tile(parent: any, kit: any, row: any, width: number)
	local box = Instance.new("Frame")
	box.Name = "Day" .. tostring(row.day)
	box.LayoutOrder = row.day
	box.Size = UDim2.fromOffset(width, 58)
	box.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = box
	local dayTone, rewardTone = "textMuted", "text"
	if row.state == "today" then
		box.BackgroundColor3 = Theme.color.accent
		dayTone, rewardTone = "accentText", "accentText"
	elseif row.state == "claimed" then
		box.BackgroundColor3 = Theme.color.surfaceRaised
		rewardTone = "textMuted"
	else
		box.BackgroundColor3 = Theme.color.surface
	end
	box.Parent = parent
	local dayLabel =
		kit.Label({ text = tostring(row.day), size = "small", tone = dayTone, align = "Center", parent = box })
	dayLabel.Size = UDim2.new(1, 0, 0, 22)
	local rewardLabel = kit.Label({
		text = tostring(row.reward),
		size = "body", -- the amount is what the player reads: not the smallest text size
		font = "number",
		tone = rewardTone,
		align = "Center",
		fit = true,
		parent = box,
	})
	rewardLabel.Position = UDim2.fromOffset(0, 22)
	rewardLabel.Size = UDim2.new(1, 0, 0, 32)
end

local function build()
	if state == nil then
		return
	end
	local kit, panel = state.kit, state.panel
	for _, child in panel:GetChildren() do
		if child:IsA("GuiObject") and child.Name ~= "Title" then
			child:Destroy()
		end
	end
	local view = latest
	if type(view) ~= "table" or type(view.rows) ~= "table" then
		kit.Label({ text = TEXT.tomorrow, tone = "textMuted", align = "Center", parent = panel })
	else
		if view.canClaim then
			kit.Label({
				text = string.format(TEXT.today, view.nextDay),
				size = "title",
				align = "Center",
				name = "Day",
				parent = panel,
			})
			-- The hero: what today pays, at the full display size (no auto-shrink: it would make it smaller than the day line).
			-- Four characters at most ("$500") fit the panel at that size.
			kit.Label({
				text = string.format(TEXT.reward, view.reward),
				size = "display",
				font = "number",
				tone = "accent",
				align = "Center",
				name = "Reward",
				parent = panel,
			})
		else
			kit.Label({ text = TEXT.tomorrow, size = "title", align = "Center", name = "Day", parent = panel })
			kit.Label({
				text = string.format(TEXT.tomorrowReward, view.reward),
				size = "body",
				tone = "textMuted",
				align = "Center",
				name = "Reward",
				parent = panel,
			})
		end
		local strip = Instance.new("Frame")
		strip.Name = "Strip"
		strip.BackgroundTransparency = 1
		strip.Size = UDim2.new(1, 0, 0, 58)
		strip.Parent = panel
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.Padding = UDim.new(0, Theme.spacing.xs)
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Parent = strip
		local innerWidth = PANEL_WIDTH - Theme.spacing.md * 2
		local width = math.floor((innerWidth - Theme.spacing.xs * (DAYS - 1)) / DAYS)
		for index, row in view.rows do
			if index <= DAYS and type(row) == "table" and type(row.day) == "number" then
				tile(strip, kit, row, width)
			end
		end
	end
	-- The bottom row: the primary action (only when there is something to claim) next to Close, side by side so the panel
	-- stays short enough to clear the thumbstick and jump button.
	local actions = Instance.new("Frame")
	actions.Name = "Actions"
	actions.BackgroundTransparency = 1
	actions.Size = UDim2.new(1, 0, 0, Theme.touchTarget)
	actions.Parent = panel
	local actionsLayout = Instance.new("UIListLayout")
	actionsLayout.FillDirection = Enum.FillDirection.Horizontal
	actionsLayout.Padding = UDim.new(0, Theme.spacing.sm)
	actionsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	actionsLayout.Parent = actions
	local innerWidth = PANEL_WIDTH - Theme.spacing.md * 2
	local canClaim = type(view) == "table" and view.canClaim == true
	local buttonWidth = if canClaim then (innerWidth - Theme.spacing.sm) / 2 else innerWidth
	if canClaim then
		local button = kit.Button({
			text = TEXT.claim,
			kind = "primary",
			width = buttonWidth,
			onClick = claim,
			name = "Claim",
			parent = actions,
		})
		button.LayoutOrder = 1
	end
	local close = kit.Button({
		text = TEXT.close,
		kind = "secondary",
		width = buttonWidth,
		onClick = function()
			StreakScreen.Close()
		end,
		name = "Close",
		parent = actions,
	})
	close.LayoutOrder = 2
end

function StreakScreen.Close()
	if state ~= nil then
		state.viewportConnection:Disconnect()
		state.screen.Gui:Destroy()
		state = nil
	end
end

function StreakScreen.Open()
	StreakScreen.Close()
	local camera = workspace.CurrentCamera
	local kit = Kit.create({
		env = { Instance = Instance, UDim = UDim, UDim2 = UDim2, Vector2 = Vector2, Enum = Enum },
		theme = Theme,
	})
	local screen = kit.Screen({
		name = "Streak",
		parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		displayOrder = 4, -- above the catch card (3), below the shop (5) and the notices (6)
		viewportHeight = camera.ViewportSize.Y,
	})
	local panel = kit.Panel({
		title = TEXT.title,
		size = UDim2.fromOffset(PANEL_WIDTH, 0),
		position = UDim2.fromScale(0.5, 0.2),
		name = "Panel",
		parent = screen.Gui,
	})
	panel.AnchorPoint = Vector2.new(0.5, 0)
	-- This screen opens itself when the player joins, before the window has its final size: scale it again whenever the
	-- viewport changes, or it stays at the smallest scale and looks tiny next to the other screens.
	local viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
		kit.fit(screen, camera.ViewportSize.Y)
	end)
	state = { screen = screen, kit = kit, panel = panel, viewportConnection = viewportConnection }
	build()
end

-- The server's view arrives when the data loads and after every claim.
local function onView(view: any)
	if type(view) ~= "table" then
		return
	end
	latest = view
	if view.canClaim == true and not offered then
		offered = true
		StreakScreen.Open() -- a new day: offer the reward without the player having to find a button
	else
		build()
	end
end

task.spawn(function()
	local folder = ReplicatedStorage:WaitForChild("Remotes", 30)
	if folder == nil then
		return
	end
	remotes = folder
	local event = folder:WaitForChild("StreakUpdated", 30)
	if event ~= nil then
		(event :: RemoteEvent).OnClientEvent:Connect(onView)
	end
end)

return StreakScreen
