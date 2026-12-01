--!strict
-- The trade screen (AS-020): asking another player, answering a request, and the trade itself: the other player's offer,
-- your backpack to choose what to offer, and Confirm / Cancel. A screen module for UIController: Open() builds it, Close()
-- removes it. It opens by itself when the server says a trade exists for this player (TradeStateChanged) and closes when
-- the server says it is over; the "Intercambiar" ProximityPrompt over another player's character asks for a trade (it
-- listens to the prompt service itself when it loads, so no other file has to know about it).
--
-- The client decides nothing: it shows what the server sent (the trade, the other player's name and your own backpack) and
-- every tap is a request (TradeRequest, TradeRespond, TradeSetOffer, TradeConfirm, TradeCancel). A confirmation names the
-- revision of the offer you were looking at, so confirming a stale screen does nothing.
--
-- Recipe: list. Hero: the other player's offer, what you are about to receive. Built only from the UI kit and the Theme.
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local CreaturesConfig = require(Shared:WaitForChild("Config"):WaitForChild("CreaturesConfig"))
local Theme = require(Shared:WaitForChild("Theme"))
local Trade = require(Shared:WaitForChild("Trade"))
local Kit = require("./kit")

-- Player-visible text, in Spanish.
local TEXT = {
	title = "Intercambio con %s",
	asked = "%s quiere intercambiar peces contigo.",
	waiting = "Esperando la respuesta de %s…",
	accept = "Aceptar",
	decline = "Rechazar",
	cancel = "Cancelar",
	theirOffer = "Recibes (%d)",
	myOffer = "Ofreces %d/%d",
	backpack = "Tu mochila",
	nothing = "Nada todavía.",
	emptyBackpack = "No tienes peces para ofrecer.",
	offer = "Ofrecer",
	remove = "Quitar",
	confirm = "Confirmar",
	confirmed = "Confirmado",
	settling = "Revisa (%ds)",
	statusMine = "Tú: %s",
	statusTheirs = "%s: %s",
	yes = "confirmó",
	no = "pendiente",
	row = "%s · %.1f kg · $%d",
	rowMutated = "%s (%s) · %.1f kg · $%d",
	showMine = "Mis peces",
	showTheirs = "Lo que recibo",
	gives = "Das: %s",
	receives = "Recibes: %s",
	summary = "%d %s · $%d",
	fishOne = "pez",
	fishMany = "peces",
	nothingSide = "nada",
}

local PANEL_WIDTH = 300
-- Of the screen height. Higher than the shop's: a trade has two lists and a modal covers the HUD anyway; only the bottom
-- third of a phone (thumbstick and jump button) has to stay free.
local PANEL_TOP = 0.08
local CHROME_HEIGHT = 265 -- design px of the panel that is not the scrolling body: title, header, summary, status, buttons
local MAX_OFFER = 6 -- the server's limit (Trade.MAX_OFFER): only for the counter
local MAX_ROWS = 60

local TradeScreen = {}

local state: any = nil
local latest: any = nil -- the last { trade = view } the server sent
local remotes: any = nil
local build: () -> () -- redraws the open screen from `latest` (defined below, used by the section switch)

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

local function fishText(fish: any): string
	local name = speciesName(fish.speciesId)
	local kg = if type(fish.kg) == "number" then fish.kg else 0
	local value = if type(fish.value) == "number" then fish.value else 0
	if type(fish.mutationId) == "string" and fish.mutationId ~= "Normal" then
		return string.format(TEXT.rowMutated, name, fish.mutationId, kg, value)
	end
	return string.format(TEXT.row, name, kg, value)
end

-- How tall the scrolling body is, in design px: what fits between the panel's top and the bottom third of the screen
-- (the thumbstick and jump button, Theme.hud.keepClearBottom), never under two rows and never over a PC-sized panel.
local function bodyHeight(): number
	local viewportHeight = workspace.CurrentCamera.ViewportSize.Y
	local scale = Kit.scaleFor(viewportHeight, Theme)
	local clearTop = viewportHeight * (1 - Theme.hud.keepClearBottom) / scale -- design px
	local panelTop = viewportHeight * PANEL_TOP / scale
	return math.clamp(math.floor(clearTop - panelTop - CHROME_HEIGHT), 2 * Theme.touchTarget, 6 * Theme.touchTarget)
end

local function newList(parent: any, name: string, height: number): any
	local list = Instance.new("ScrollingFrame")
	list.Name = name
	list.Size = UDim2.new(1, 0, 0, height)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 4
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.CanvasSize = UDim2.new()
	list.Parent = parent
	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, Theme.spacing.xs)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list
	return list
end

-- The bottom row: up to two buttons side by side, so the panel stays short enough to clear the thumbstick.
local function addActions(kit: any, panel: any, actions: { any })
	local row = Instance.new("Frame")
	row.Name = "Actions"
	row.BackgroundTransparency = 1
	row.Size = UDim2.new(1, 0, 0, Theme.touchTarget)
	row.Parent = panel
	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, Theme.spacing.sm)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = row
	local innerWidth = PANEL_WIDTH - Theme.spacing.md * 2
	local width = (innerWidth - Theme.spacing.sm * (#actions - 1)) / #actions
	for index, action in actions do
		local button = kit.Button({
			text = action.text,
			kind = action.kind,
			width = width,
			onClick = action.onClick,
			name = action.name,
			parent = row,
		})
		button.LayoutOrder = index
	end
end

local function offeredSet(view: any): { [string]: boolean }
	local set: { [string]: boolean } = {}
	if type(view.mine) == "table" then
		for _, fish in view.mine do
			if type(fish) == "table" and type(fish.id) == "string" then
				set[fish.id] = true
			end
		end
	end
	return set
end

-- The ids to offer after tapping `fishId`: the ones already offered, plus it or minus it, in backpack order.
local function toggled(view: any, fishId: string): { string }
	local set = offeredSet(view)
	set[fishId] = if set[fishId] then nil else true
	local ids: { string } = {}
	if type(view.backpack) == "table" then
		for _, fish in view.backpack do
			if type(fish) == "table" and set[fish.id] then
				table.insert(ids, fish.id)
			end
		end
	end
	return ids
end

local function buildOpen(kit: any, panel: any, view: any)
	local theirs = if type(view.theirs) == "table" then view.theirs else {}
	local mine = if type(view.mine) == "table" then view.mine else {}
	local backpack = if type(view.backpack) == "table" then view.backpack else {}
	-- One list at a time, because a phone has room for about four rows: what the other player offers (the hero: what you
	-- are about to receive) or your own backpack to choose what to offer. A switch next to the section title changes it;
	-- it starts on your backpack until you have offered something.
	if state.tab == nil then
		state.tab = if #mine == 0 then "mine" else "theirs"
	end
	local tab = state.tab
	local header = Instance.new("Frame")
	header.Name = "Header"
	header.BackgroundTransparency = 1
	header.Size = UDim2.new(1, 0, 0, Theme.touchTarget)
	header.Parent = panel
	local heading = kit.Label({
		text = if tab == "theirs"
			then string.format(TEXT.theirOffer, #theirs)
			else string.format(TEXT.myOffer, #mine, MAX_OFFER),
		size = "title",
		tone = "accent",
		font = "number",
		fit = true,
		name = "Heading",
		parent = header,
	})
	heading.Size = UDim2.new(1, -128, 1, 0)
	local switch = kit.Button({
		text = if tab == "theirs" then TEXT.showMine else TEXT.showTheirs,
		kind = "secondary",
		width = 120,
		onClick = function()
			state.tab = if tab == "theirs" then "mine" else "theirs"
			build()
		end,
		name = "Switch",
		parent = header,
	})
	switch.AnchorPoint = Vector2.new(1, 0)
	switch.Position = UDim2.fromScale(1, 0)

	local body = newList(panel, "Body", bodyHeight())
	if tab == "theirs" then
		if #theirs == 0 then
			kit.Label({ text = TEXT.nothing, tone = "textMuted", name = "TheirNothing", parent = body })
		end
		for index, fish in theirs do
			if index > MAX_ROWS then
				break
			end
			local label =
				kit.Label({ text = fishText(fish), size = "body", fit = true, name = "TheirFish", parent = body })
			label.LayoutOrder = index
		end
	else
		if #backpack == 0 then
			kit.Label({ text = TEXT.emptyBackpack, tone = "textMuted", name = "EmptyBackpack", parent = body })
		end
		local offered = offeredSet(view)
		for index, fish in backpack do
			if index > MAX_ROWS then
				break
			end
			if type(fish) == "table" and type(fish.id) == "string" then
				local row = Instance.new("Frame")
				row.Name = "Row_" .. fish.id
				row.LayoutOrder = index
				row.BackgroundTransparency = 1
				row.Size = UDim2.new(1, -Theme.spacing.sm, 0, Theme.touchTarget)
				row.Parent = body
				local label = kit.Label({
					text = fishText(fish),
					size = "body",
					tone = if offered[fish.id] then "accent" else "text",
					fit = true,
					parent = row,
				})
				label.Size = UDim2.new(1, -92, 1, 0)
				local fishId = fish.id
				local button = kit.Button({
					text = if offered[fish.id] then TEXT.remove else TEXT.offer,
					kind = "secondary", -- the offered rows are told apart by their text, so Confirm stays the one filled button
					width = 84,
					onClick = function()
						fire("TradeSetOffer", view.id, toggled(view, fishId))
					end,
					name = "Toggle",
					parent = row,
				})
				button.AnchorPoint = Vector2.new(1, 0)
				button.Position = UDim2.fromScale(1, 0)
			end
		end
	end

	-- What you give against what you receive, on both tabs, right above Confirm: the lists show one side at a time, but
	-- nobody should confirm a swap without seeing both. An empty side reads "nada" in the warning tone.
	local function summaryLine(template: string, name: string, list: { any })
		local totals = Trade.totals(list)
		local empty = totals.count == 0
		kit.Label({
			text = string.format(
				template,
				if empty
					then TEXT.nothingSide
					else string.format(
						TEXT.summary,
						totals.count,
						if totals.count == 1 then TEXT.fishOne else TEXT.fishMany,
						totals.value
					)
			),
			size = "body",
			font = "number",
			tone = if empty then "warning" else "text",
			fit = true,
			name = name,
			parent = panel,
		})
	end
	summaryLine(TEXT.gives, "SummaryGive", mine)
	summaryLine(TEXT.receives, "SummaryReceive", theirs)

	kit.Label({
		text = string.format(TEXT.statusMine, if view.myConfirmed then TEXT.yes else TEXT.no)
			.. "  ·  "
			.. string.format(
				TEXT.statusTheirs,
				view.partnerName or "?",
				if view.theirConfirmed then TEXT.yes else TEXT.no
			),
		size = "small",
		tone = if view.myConfirmed and view.theirConfirmed then "success" else "textMuted",
		fit = true,
		name = "Status",
		parent = panel,
	})
	-- The server refuses a confirmation for a few seconds after any offer change, so there is time to read what it is now:
	-- the button looks unavailable until then and the screen redraws itself when the wait is over.
	local waitLeft = if type(latest) == "table" and type(latest.unlockAt) == "number"
		then math.max(0, latest.unlockAt - os.clock())
		else 0
	if waitLeft > 0 then
		local current = latest
		task.delay(waitLeft + 0.05, function()
			if state ~= nil and latest == current then
				build()
			end
		end)
	end
	local canConfirm = (#mine + #theirs) > 0 and not view.myConfirmed and waitLeft <= 0
	addActions(kit, panel, {
		{
			text = if view.myConfirmed
				then TEXT.confirmed
				elseif waitLeft > 0 then string.format(TEXT.settling, math.ceil(waitLeft))
				else TEXT.confirm,
			kind = if canConfirm then "primary" else "secondary", -- looks unavailable until it can be pressed
			name = "Confirm",
			onClick = function()
				if canConfirm then
					fire("TradeConfirm", view.id, view.revision)
				end
			end,
		},
		{
			text = TEXT.cancel,
			kind = "secondary",
			name = "Cancel",
			onClick = function()
				fire("TradeCancel", view.id)
			end,
		},
	})
end

function build()
	if state == nil then
		return
	end
	local kit, panel = state.kit, state.panel
	for _, child in panel:GetChildren() do
		if child:IsA("GuiObject") and child.Name ~= "Title" then
			child:Destroy()
		end
	end
	local view = if type(latest) == "table" then latest.trade else nil
	if type(view) ~= "table" then
		return
	end
	state.title.Text = string.format(TEXT.title, view.partnerName or "?")
	if view.state == "pending" then
		if view.incoming then
			kit.Label({
				text = string.format(TEXT.asked, view.partnerName or "?"),
				align = "Center",
				wrap = true,
				name = "Asked",
				parent = panel,
			})
			addActions(kit, panel, {
				{
					text = TEXT.accept,
					kind = "primary",
					name = "Accept",
					onClick = function()
						fire("TradeRespond", view.id, true)
					end,
				},
				{
					text = TEXT.decline,
					kind = "secondary",
					name = "Decline",
					onClick = function()
						fire("TradeRespond", view.id, false)
					end,
				},
			})
		else
			kit.Label({
				text = string.format(TEXT.waiting, view.partnerName or "?"),
				tone = "textMuted",
				align = "Center",
				wrap = true,
				name = "Waiting",
				parent = panel,
			})
			addActions(kit, panel, {
				{
					text = TEXT.cancel,
					kind = "secondary",
					name = "Cancel",
					onClick = function()
						fire("TradeCancel", view.id)
					end,
				},
			})
		end
		return
	end
	buildOpen(kit, panel, view)
end

function TradeScreen.Close()
	if state ~= nil then
		state.screen.Gui:Destroy()
		state = nil
	end
end

function TradeScreen.Open()
	TradeScreen.Close()
	local camera = workspace.CurrentCamera
	local kit = Kit.create({
		env = { Instance = Instance, UDim = UDim, UDim2 = UDim2, Vector2 = Vector2, Enum = Enum },
		theme = Theme,
	})
	local screen = kit.Screen({
		name = "Trade",
		parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		displayOrder = 6,
		viewportHeight = camera.ViewportSize.Y,
	})
	local panel = kit.Panel({
		title = string.format(TEXT.title, "?"),
		size = UDim2.fromOffset(PANEL_WIDTH, 0),
		position = UDim2.fromScale(0.5, PANEL_TOP),
		name = "Panel",
		parent = screen.Gui,
	})
	panel.AnchorPoint = Vector2.new(0.5, 0)
	state = { screen = screen, kit = kit, panel = panel, title = panel:FindFirstChild("Title") }
	build()
end

-- The server's word about this player's trade: a state to show, or that it is over.
local function onState(payload: any)
	if type(payload) ~= "table" then
		return
	end
	if payload.closed == true then
		latest = nil
		TradeScreen.Close()
		return
	end
	if type(payload.trade) ~= "table" then
		return
	end
	latest = payload
	-- The server's `settle` is whole seconds left before a confirmation counts: remember when that is on this clock.
	local settle = payload.trade.settle
	payload.unlockAt = os.clock() + (if type(settle) == "number" then settle else 0)
	if state == nil then
		TradeScreen.Open()
	else
		build()
	end
end

ProximityPromptService.PromptTriggered:Connect(function(prompt: ProximityPrompt, player: Player)
	if player ~= Players.LocalPlayer or prompt.Name ~= "TradePrompt" then
		return
	end
	local target = prompt:GetAttribute("TargetUserId")
	if type(target) == "number" and target ~= Players.LocalPlayer.UserId then
		fire("TradeRequest", target)
	end
end)

-- The prompt over your own character is of no use to you: hide it on this client.
local function hideOwnPrompt(character: Model)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if root == nil then
		return
	end
	local function check(child: Instance)
		if child:IsA("ProximityPrompt") and child.Name == "TradePrompt" then
			child.Enabled = false
		end
	end
	for _, child in root:GetChildren() do
		check(child)
	end
	root.ChildAdded:Connect(check)
end
Players.LocalPlayer.CharacterAdded:Connect(hideOwnPrompt)
if Players.LocalPlayer.Character ~= nil then
	task.spawn(hideOwnPrompt, Players.LocalPlayer.Character)
end

task.spawn(function()
	local folder = ReplicatedStorage:WaitForChild("Remotes", 30)
	if folder == nil then
		return
	end
	remotes = folder
	local event = folder:WaitForChild("TradeStateChanged", 30)
	if event ~= nil then
		(event :: RemoteEvent).OnClientEvent:Connect(onState)
	end
end)

return TradeScreen
