--!strict
-- The Ghost Merchant's shop (AS-019): the baits he sells, what is left of each, and the time he has. A screen module for
-- UIController: Open() builds it, Close() removes it. The ProximityPrompt of the GhostMerchant model opens it (it listens
-- to the prompt service itself when it loads, so no other file has to know about it).
--
-- The client only shows what the server sent: EventStateChanged carries `merchant = { endsAt, stock }` while he is on the
-- dock (and none while he is away), and the prices come from the shared config. A tapped button is a request
-- (BuyMerchantItem with an item id and nothing else): the server decides, charges once and sends the new stock to everyone.
--
-- TRAP FOR WHOEVER BUILDS THE NEXT EVENT UI: a RemoteEvent hands the events that arrived before anyone listened to its FIRST
-- connection only (see HudController). EventStateChanged had no client listener before this file, so this is that first
-- connection: it keeps the last state it saw and a banner for the Crimson Tide or the Totem must read it from here
-- (MerchantScreen.eventState()) instead of connecting a second time, or it would miss the state sent when the player joined.
--
-- Recipe: list. Hero: the time he has left, the biggest text on the panel. Built only from the UI kit and the Theme.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ClientState = require(Shared:WaitForChild("ClientState"))
local Merchant = require(Shared:WaitForChild("Merchant"))
local Theme = require(Shared:WaitForChild("Theme"))
local Kit = require("./kit")

-- Player-visible text, in Spanish.
local TEXT = {
	title = "Mercader Fantasma",
	leaves = "Se va en %s",
	away = "El mercader ya se fue. Vuelve a la próxima hora.",
	price = "%s · $%d",
	left = "Quedan %d",
	buy = "Comprar",
	soldOut = "Agotado",
	close = "Cerrar",
}

local PANEL_WIDTH = 300
local PANEL_TOP = 0.2 -- of the screen height
local ROW_HEIGHT = Theme.touchTarget -- two lines of text next to a button: the minimum touch target keeps the panel short
local BUTTON_WIDTH = 96

local MerchantScreen = {}

local state: any = nil
local latest: any = nil -- the `merchant` field of the last EventStateChanged: { endsAt, stock }? (nil while he is away)
local lastEvents: any = nil -- the whole last EventStateChanged payload, for the next event UI (see the trap above)
local remotes: any = nil

local function fire(name: string, ...: any)
	local event = if remotes then remotes:FindFirstChild(name) else nil
	if event then
		(event :: RemoteEvent):FireServer(...)
	end
end

-- Seconds until he leaves, on the clock the server shares with every client; 0 when he is not here.
local function remaining(): number
	local merchant = latest
	if type(merchant) ~= "table" or type(merchant.endsAt) ~= "number" then
		return 0
	end
	return math.max(0, merchant.endsAt - workspace:GetServerTimeNow())
end

local function stockOf(itemId: string): number
	local merchant = latest
	local stock = if type(merchant) == "table" then merchant.stock else nil
	local count = if type(stock) == "table" then stock[itemId] else nil
	return if type(count) == "number" then count else 0
end

-- The bottom row: Close, full width.
local function addClose(kit: any, panel: any)
	kit.Button({
		text = TEXT.close,
		kind = "secondary",
		width = PANEL_WIDTH - Theme.spacing.md * 2,
		onClick = function()
			MerchantScreen.Close()
		end,
		name = "Close",
		parent = panel,
	})
end

local function addRow(kit: any, list: any, index: number, item: any, coins: number)
	local row = Instance.new("Frame")
	row.Name = "Row_" .. item.id
	row.LayoutOrder = index
	row.BackgroundTransparency = 1
	row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	row.Parent = list

	local left = stockOf(item.id)
	local text = Instance.new("Frame")
	text.Name = "Text"
	text.BackgroundTransparency = 1
	text.Size = UDim2.new(1, -(BUTTON_WIDTH + Theme.spacing.sm), 1, 0)
	text.Parent = row
	local layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = text
	local name = kit.Label({
		text = string.format(TEXT.price, Merchant.displayName(item.id), item.price),
		size = "body",
		fit = true,
		name = "Name",
		parent = text,
	})
	name.Size = UDim2.fromScale(1, 0.55)
	name.LayoutOrder = 1
	local stock = kit.Label({
		text = if left > 0 then string.format(TEXT.left, left) else TEXT.soldOut,
		size = "small",
		tone = if left > 0 then "textMuted" else "warning",
		fit = true,
		name = "Stock",
		parent = text,
	})
	stock.Size = UDim2.fromScale(1, 0.45)
	stock.LayoutOrder = 2

	local itemId = item.id
	local buy = kit.Button({
		text = if left > 0 then TEXT.buy else TEXT.soldOut,
		-- Looks available only when it can be bought; the server still decides.
		kind = if left > 0 and coins >= item.price then "primary" else "secondary",
		width = BUTTON_WIDTH,
		onClick = function()
			if stockOf(itemId) > 0 then
				fire("BuyMerchantItem", itemId)
			end
		end,
		name = "Buy",
		parent = row,
	})
	buy.AnchorPoint = Vector2.new(1, 0.5)
	buy.Position = UDim2.fromScale(1, 0.5)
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
	state.timeLabel = nil
	if remaining() <= 0 then
		kit.Label({ text = TEXT.away, tone = "textMuted", align = "Center", wrap = true, name = "Away", parent = panel })
		addClose(kit, panel)
		return
	end
	-- The hero: how long he stays. The timer below keeps it ticking without rebuilding the list.
	state.timeLabel = kit.Label({
		text = string.format(TEXT.leaves, Merchant.formatRemaining(remaining())),
		size = "display",
		font = "number",
		tone = "accent",
		align = "Center",
		fit = true,
		name = "Time",
		parent = panel,
	})
	local items = Merchant.items()
	local list = Instance.new("Frame")
	list.Name = "List"
	list.BackgroundTransparency = 1
	list.Size = UDim2.new(1, 0, 0, #items * (ROW_HEIGHT + Theme.spacing.xs))
	list.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, Theme.spacing.xs)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	local coins = ClientState.get().coins
	for index, item in items do
		addRow(kit, list, index, item, coins)
	end
	addClose(kit, panel)
end

function MerchantScreen.Close()
	if state ~= nil then
		state.unsubscribe()
		state.screen.Gui:Destroy()
		state = nil
	end
end

function MerchantScreen.Open()
	MerchantScreen.Close()
	local camera = workspace.CurrentCamera
	local kit = Kit.create({
		env = { Instance = Instance, UDim = UDim, UDim2 = UDim2, Vector2 = Vector2, Enum = Enum },
		theme = Theme,
	})
	local screen = kit.Screen({
		name = "Merchant",
		parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		displayOrder = 5,
		viewportHeight = camera.ViewportSize.Y,
	})
	local panel = kit.Panel({
		title = TEXT.title,
		size = UDim2.fromOffset(PANEL_WIDTH, 0),
		position = UDim2.fromScale(0.5, PANEL_TOP),
		name = "Panel",
		parent = screen.Gui,
	})
	panel.AnchorPoint = Vector2.new(0.5, 0)
	local mine: any = { screen = screen, kit = kit, panel = panel, timeLabel = nil }
	state = mine
	-- Coins change after a purchase or a sale: redraw so the buttons show what the player can afford.
	local first = true
	mine.unsubscribe = ClientState.subscribe(function()
		if first then
			first = false -- subscribe calls back at once with the current value; build() below draws it
			return
		end
		build()
	end)
	build()
	-- The clock: runs only while this very screen is open, and redraws when his time is up.
	task.spawn(function()
		while state == mine do
			task.wait(0.5)
			if state ~= mine then
				return
			end
			if remaining() <= 0 then
				build()
			elseif mine.timeLabel ~= nil then
				mine.timeLabel.Text = string.format(TEXT.leaves, Merchant.formatRemaining(remaining()))
			end
		end
	end)
end

-- The last whole EventStateChanged payload this client saw (a copy of the reference, do not change it), for the next
-- event UI that must not open a second connection to the remote.
function MerchantScreen.eventState(): any
	return lastEvents
end

-- The server's state arrives when he comes or leaves, after every purchase (the stock), and when a player joins.
local function onEvents(payload: any)
	if type(payload) ~= "table" then
		return
	end
	lastEvents = payload
	latest = payload.merchant
	build()
end

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
	if player ~= Players.LocalPlayer then
		return
	end
	local current: Instance? = prompt.Parent
	while current ~= nil do
		if current.Name == "GhostMerchant" then
			MerchantScreen.Open()
			return
		end
		current = current.Parent
	end
end)

task.spawn(function()
	local folder = ReplicatedStorage:WaitForChild("Remotes", 30)
	if folder == nil then
		return
	end
	remotes = folder
	local event = folder:WaitForChild("EventStateChanged", 30)
	if event ~= nil then
		(event :: RemoteEvent).OnClientEvent:Connect(onEvents)
	end
end)

return MerchantScreen
