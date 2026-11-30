--!strict
-- The shop (AS-012): the sell list and the harpoon upgrade. A screen module for UIController: Open("sell" | "upgrade")
-- builds it, Close removes it. The SellNPC and UpgradeNPC ProximityPrompts open it (it listens to the prompt service
-- itself when it loads, so no other file has to know about it).
--
-- The client only shows numbers the server sent (ProfileUpdated carries the backpack with each fish's price and the next
-- upgrade) and asks through SellCatch, SellAll and UpgradeHarpoon. It decides nothing: a tapped button is a request.
--
-- Recipe: list. Hero: the sell total, the biggest text on the panel. Built only from the UI kit and the Theme.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared:WaitForChild("Theme"))
local CreaturesConfig = require(Shared:WaitForChild("Config"):WaitForChild("CreaturesConfig"))
local Kit = require("./kit")

-- Player-visible text, in Spanish.
local TEXT = {
	sellTitle = "Vender capturas",
	upgradeTitle = "Mejorar arpón",
	total = "Total: $%d",
	empty = "No llevas capturas.",
	sell = "Vender",
	sellAll = "Vender todo",
	close = "Cerrar",
	level = "Arpón actual: nivel %d",
	nextLevel = "Siguiente: nivel %d",
	cost = "$%d",
	upgrade = "Mejorar",
	maxLevel = "Nivel máximo alcanzado.",
	needCoins = "Te faltan $%d.",
	row = "%s · %.1f kg · $%d",
	rowMutated = "%s (%s) · %.1f kg · $%d",
}

local PANEL_WIDTH = 300
local LIST_HEIGHT = 200
local MAX_ROWS = 60 -- the backpack is capped well under this; a hostile payload cannot build an endless list

local ShopScreen = {}

local state: any = nil
local latest: any = nil -- the last ProfileUpdated snapshot
local mode = "sell"
local remotes: any = nil

local function fire(name: string, ...: any)
	local event = if remotes then remotes:FindFirstChild(name) else nil
	if event then
		(event :: RemoteEvent):FireServer(...)
	end
end

local function speciesName(speciesId: any): string
	local species = if type(speciesId) == "string" then CreaturesConfig.byId[speciesId] else nil
	return if species then species.name else "?"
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
	local snap = latest
	if type(snap) ~= "table" then
		kit.Label({ text = TEXT.empty, tone = "textMuted", align = "Center", parent = panel })
	elseif mode == "sell" then
		local inventory = if type(snap.inventory) == "table" then snap.inventory else {}
		kit.Label({
			text = string.format(TEXT.total, if type(snap.total) == "number" then snap.total else 0),
			size = "display",
			font = "number",
			tone = "accent",
			align = "Center",
			name = "Total",
			parent = panel,
		})
		if #inventory == 0 then
			kit.Label({ text = TEXT.empty, tone = "textMuted", align = "Center", parent = panel })
		else
			local list = Instance.new("ScrollingFrame")
			list.Name = "List"
			list.Size = UDim2.new(1, 0, 0, LIST_HEIGHT)
			list.BackgroundTransparency = 1
			list.BorderSizePixel = 0
			list.ScrollBarThickness = 4
			list.AutomaticCanvasSize = Enum.AutomaticSize.Y
			list.CanvasSize = UDim2.new()
			list.Parent = panel
			local layout = Instance.new("UIListLayout")
			layout.Padding = UDim.new(0, Theme.spacing.xs)
			layout.SortOrder = Enum.SortOrder.LayoutOrder
			layout.Parent = list
			for index, fish in inventory do
				if index > MAX_ROWS then
					break
				end
				if type(fish) == "table" and type(fish.id) == "string" then
					local row = Instance.new("Frame")
					row.Name = "Row"
					row.LayoutOrder = index
					row.BackgroundTransparency = 1
					row.Size = UDim2.new(1, -Theme.spacing.sm, 0, Theme.touchTarget)
					row.Parent = list
					local name = speciesName(fish.speciesId)
					local text = if fish.mutationId ~= "Normal" and type(fish.mutationId) == "string"
						then string.format(TEXT.rowMutated, name, fish.mutationId, fish.kg or 0, fish.price or 0)
						else string.format(TEXT.row, name, fish.kg or 0, fish.price or 0)
					local label = kit.Label({ text = text, size = "body", fit = true, parent = row })
					label.Size = UDim2.new(1, -92, 1, 0)
					local fishId = fish.id
					local button = kit.Button({
						text = TEXT.sell,
						kind = "secondary",
						width = 84,
						onClick = function()
							fire("SellCatch", fishId)
						end,
						parent = row,
					})
					button.AnchorPoint = Vector2.new(1, 0)
					button.Position = UDim2.fromScale(1, 0)
				end
			end
			kit.Button({
				text = TEXT.sellAll,
				kind = "primary",
				width = PANEL_WIDTH - Theme.spacing.md * 2,
				onClick = function()
					fire("SellAll")
				end,
				name = "SellAll",
				parent = panel,
			})
		end
	else
		local level = if type(snap.harpoonLevel) == "number" then snap.harpoonLevel else 1
		local nextUpgrade = snap.nextUpgrade
		kit.Label({ text = string.format(TEXT.level, level), align = "Center", parent = panel })
		if type(nextUpgrade) == "table" then
			kit.Label({
				text = string.format(TEXT.nextLevel, nextUpgrade.level),
				size = "title",
				align = "Center",
				fit = true,
				name = "Next",
				parent = panel,
			})
			-- The hero of this screen: what the next level costs.
			kit.Label({
				text = string.format(TEXT.cost, nextUpgrade.cost),
				size = "display",
				font = "number",
				tone = "accent",
				align = "Center",
				fit = true, -- shrink to the panel instead of touching its edges
				name = "Cost",
				parent = panel,
			})
			local coins = if type(snap.coins) == "number" then snap.coins else 0
			if coins < nextUpgrade.cost then
				kit.Label({
					text = string.format(TEXT.needCoins, nextUpgrade.cost - coins),
					tone = "warning",
					align = "Center",
					parent = panel,
				})
			end
			kit.Button({
				text = TEXT.upgrade,
				kind = if coins >= nextUpgrade.cost then "primary" else "secondary", -- looks unavailable until it can be bought
				width = PANEL_WIDTH - Theme.spacing.md * 2,
				onClick = function()
					fire("UpgradeHarpoon")
				end,
				name = "Upgrade",
				parent = panel,
			})
		else
			kit.Label({ text = TEXT.maxLevel, tone = "textMuted", align = "Center", parent = panel })
		end
	end
	kit.Button({
		text = TEXT.close,
		kind = "secondary",
		width = PANEL_WIDTH - Theme.spacing.md * 2,
		onClick = function()
			ShopScreen.Close()
		end,
		name = "Close",
		parent = panel,
	})
end

function ShopScreen.Close()
	if state ~= nil then
		state.screen.Gui:Destroy()
		state = nil
	end
end

function ShopScreen.Open(which: any)
	ShopScreen.Close()
	mode = if which == "upgrade" then "upgrade" else "sell"
	local camera = workspace.CurrentCamera
	local kit = Kit.create({
		env = { Instance = Instance, UDim = UDim, UDim2 = UDim2, Vector2 = Vector2, Enum = Enum },
		theme = Theme,
	})
	local screen = kit.Screen({
		name = "Shop",
		parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		displayOrder = 5,
		viewportHeight = camera.ViewportSize.Y,
	})
	local panel = kit.Panel({
		title = if mode == "sell" then TEXT.sellTitle else TEXT.upgradeTitle,
		size = UDim2.fromOffset(PANEL_WIDTH, 0),
		position = UDim2.fromScale(0.5, 0.2),
		name = "Panel",
		parent = screen.Gui,
	})
	panel.AnchorPoint = Vector2.new(0.5, 0)
	state = { screen = screen, kit = kit, panel = panel }
	build()
end

-- The server's snapshot arrives after every sale or upgrade: redraw with the new numbers.
local function onSnapshot(snapshot: any)
	if type(snapshot) ~= "table" then
		return
	end
	latest = snapshot
	build()
end

-- Which shop does this prompt belong to? It looks up the prompt's ancestors for the NPC the map names (MapLayout).
local function shopFor(prompt: ProximityPrompt): string?
	local current: Instance? = prompt.Parent
	while current ~= nil do
		if current.Name == "SellNPC" then
			return "sell"
		elseif current.Name == "UpgradeNPC" then
			return "upgrade"
		end
		current = current.Parent
	end
	return nil
end

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
	if player ~= Players.LocalPlayer then
		return
	end
	local which = shopFor(prompt)
	if which ~= nil then
		ShopScreen.Open(which)
	end
end)

task.spawn(function()
	local folder = ReplicatedStorage:WaitForChild("Remotes", 30)
	if folder == nil then
		return
	end
	remotes = folder
	local event = folder:WaitForChild("ProfileUpdated", 30)
	if event ~= nil then
		(event :: RemoteEvent).OnClientEvent:Connect(onSnapshot)
	end
end)

return ShopScreen
