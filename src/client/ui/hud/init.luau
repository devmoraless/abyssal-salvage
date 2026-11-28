--!strict
-- The HUD shell (AS-004): coins, harpoon level, the zone the player is in, and a slot for the event banner. Built only
-- from the UI kit and the Theme, so it follows whichever direction the design lock picked.
--
-- Layout: everything lives in the TOP of the screen (Theme.hud.keepClearBottom keeps the lower third free), because the
-- mobile thumbstick sits bottom left and the jump button bottom right. Two chips in a row, the zone chip under them,
-- the banner slot under that. A screen module: UIController opens it by name ("hud"); HudController does that at start.
--
-- Data: other code calls HUD.setCoins / setHarpoonLevel / setBanner. When the server fires ProfileUpdated (its payload is
-- "the profile fields the UI shows"), the HUD listens and calls the setters itself.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared:WaitForChild("Theme"))
local MapLayout = require(Shared:WaitForChild("MapLayout"))
local Kit = require("./kit")
local Strings = require("@self/Strings")

local ZONE_REFRESH_SECONDS = 0.25

local HUD = {}

local state: any = nil

-- Opens the HUD (does nothing when it is already open).
function HUD.Open()
	if state ~= nil then
		return
	end
	local player = Players.LocalPlayer
	local camera = workspace.CurrentCamera
	local kit = Kit.create({
		env = { Instance = Instance, UDim = UDim, UDim2 = UDim2, Vector2 = Vector2, Enum = Enum },
		theme = Theme,
	})
	local screen = kit.Screen({
		name = "HUD",
		parent = player:WaitForChild("PlayerGui"),
		displayOrder = 1,
		viewportHeight = camera.ViewportSize.Y,
	})
	local hud = Theme.hud
	local margin = hud.margin

	-- Row 1: coins and harpoon, top left, under the Roblox top bar.
	local row = Instance.new("Frame")
	row.Name = "Row"
	row.BackgroundTransparency = 1
	row.Position = UDim2.fromOffset(margin, margin)
	row.Size = UDim2.new(1, -margin * 2, 0, hud.rowHeight)
	row.Parent = screen.Gui
	local rowLayout = Instance.new("UIListLayout")
	rowLayout.FillDirection = Enum.FillDirection.Horizontal
	rowLayout.Padding = UDim.new(0, Theme.spacing.sm)
	rowLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rowLayout.Parent = row

	local coinsChip = kit.Panel({
		name = "Coins",
		size = UDim2.fromOffset(hud.coinsWidth, hud.rowHeight),
		padding = Theme.spacing.sm,
		center = true,
		parent = row,
	})
	local coinsLabel = kit.Label({
		text = Strings.coins(0),
		fit = true,
		size = "title",
		font = "number",
		align = "Center",
		name = "Value",
		parent = coinsChip,
	})

	local harpoonChip = kit.Panel({
		name = "Harpoon",
		size = UDim2.fromOffset(hud.harpoonWidth, hud.rowHeight),
		padding = Theme.spacing.sm,
		center = true,
		parent = row,
	})
	harpoonChip.LayoutOrder = 2
	local harpoonLabel = kit.Label({
		text = Strings.harpoonChip(1),
		fit = true,
		font = "title",
		align = "Center",
		name = "Value",
		parent = harpoonChip,
	})

	-- Row 2: the zone the player is in, centered.
	local zoneY = margin + hud.rowHeight + Theme.spacing.sm
	local zoneChip = kit.Panel({
		name = "Zone",
		size = UDim2.fromOffset(hud.zoneWidth, hud.chipHeight),
		position = UDim2.new(0.5, 0, 0, zoneY),
		padding = Theme.spacing.xs,
		center = true,
		parent = screen.Gui,
	})
	zoneChip.AnchorPoint = Vector2.new(0.5, 0)
	local zoneLabel = kit.Label({
		text = "",
		size = "small",
		tone = "textMuted",
		align = "Center",
		name = "Value",
		parent = zoneChip,
	})

	-- Row 3: the slot an event (Crimson Tide, Sonar Totem, Ghost Merchant) puts its banner in. Empty and invisible until used.
	local bannerY = zoneY + hud.chipHeight + Theme.spacing.sm
	local bannerSlot = Instance.new("Frame")
	bannerSlot.Name = "EventBanner"
	bannerSlot.BackgroundTransparency = 1
	bannerSlot.AnchorPoint = Vector2.new(0.5, 0)
	bannerSlot.Position = UDim2.new(0.5, 0, 0, bannerY)
	bannerSlot.Size = UDim2.new(1, -margin * 2, 0, hud.rowHeight)
	local bannerLimit = Instance.new("UISizeConstraint")
	bannerLimit.MaxSize = Vector2.new(hud.bannerWidth, hud.rowHeight)
	bannerLimit.Parent = bannerSlot
	bannerSlot.Parent = screen.Gui

	-- Toasts go below the banner slot.
	local toasts = kit.Toasts({ top = bannerY + hud.rowHeight + Theme.spacing.sm, parent = screen.Gui })

	state = {
		kit = kit,
		screen = screen,
		coinsLabel = coinsLabel,
		harpoonLabel = harpoonLabel,
		zoneLabel = zoneLabel,
		bannerSlot = bannerSlot,
		toasts = toasts,
		connections = {},
		elapsed = ZONE_REFRESH_SECONDS,
	}

	-- Keep the UIScale in step with the window.
	table.insert(
		state.connections,
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			kit.fit(screen, camera.ViewportSize.Y)
		end)
	)

	-- The zone label follows the player a few times a second, not every frame.
	table.insert(
		state.connections,
		RunService.Heartbeat:Connect(function(dt: number)
			state.elapsed += dt
			if state.elapsed < ZONE_REFRESH_SECONDS then
				return
			end
			state.elapsed = 0
			local character = player.Character
			local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
			if root and root:IsA("BasePart") then
				local p = root.Position
				zoneLabel.Text = Strings.zoneLabel .. ": " .. Strings.zoneAt(MapLayout, p.X, p.Z)
			end
		end)
	)

	-- ProfileUpdated is created by the server when a service first fires it: wait for it without blocking.
	task.spawn(function()
		local remotes = ReplicatedStorage:WaitForChild("Remotes", 30)
		local event = if remotes then remotes:WaitForChild("ProfileUpdated", 30) else nil
		if event == nil or state == nil then
			return
		end
		table.insert(
			state.connections,
			(event :: RemoteEvent).OnClientEvent:Connect(function(payload: any)
				if type(payload) ~= "table" then
					return
				end
				if type(payload.coins) == "number" then
					HUD.setCoins(payload.coins)
				end
				if type(payload.harpoonLevel) == "number" then
					HUD.setHarpoonLevel(payload.harpoonLevel)
				end
			end)
		)
	end)
end

function HUD.Close()
	if state == nil then
		return
	end
	local old = state
	state = nil
	for _, connection in old.connections do
		connection:Disconnect()
	end
	old.screen.Gui:Destroy()
end

function HUD.setCoins(amount: number)
	if state then
		state.coinsLabel.Text = Strings.coins(amount)
	end
end

function HUD.setHarpoonLevel(level: number)
	if state then
		state.harpoonLabel.Text = Strings.harpoonChip(level)
	end
end

-- The empty Frame an event puts its banner in (top center, under the zone chip). nil while the HUD is closed.
function HUD.bannerSlot(): Frame?
	return if state then state.bannerSlot else nil
end

-- Shows `text` in the banner slot as a panel (tone: any Theme.color key for its border), or clears it with nil.
function HUD.setBanner(text: string?, tone: string?)
	if state == nil then
		return
	end
	local slot = state.bannerSlot
	local old = slot:FindFirstChild("Banner")
	if old then
		old:Destroy()
	end
	if text == nil then
		return
	end
	local panel = state.kit.Panel({
		name = "Banner",
		size = UDim2.fromScale(1, 1),
		padding = Theme.spacing.sm,
		center = true,
		parent = slot,
	})
	local stroke = panel:FindFirstChildOfClass("UIStroke")
	if stroke and tone and Theme.color[tone] then
		stroke.Color = Theme.color[tone]
	end
	state.kit.Label({ text = text, font = "title", align = "Center", tone = tone or "text", parent = panel })
end

-- A short message under the banner: tone is a Theme.color key (success, warning, danger, accent).
function HUD.toast(text: string, tone: string?, seconds: number?)
	if state then
		state.toasts.show(text, tone, seconds)
	end
end

return HUD
