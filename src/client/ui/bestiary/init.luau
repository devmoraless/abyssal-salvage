--!strict
-- The bestiary screen (AS-017): every species by zone, the unseen ones as "???" silhouettes, and for the selected species
-- its record as the hero, with its count and the mutations found. A screen module for UIController: Open() draws the
-- bestiary, Close() removes it. It also puts a small "Bestiario" button on the left edge (clear of the HUD at the top and
-- of the thumbstick at the bottom) that opens and closes it, so a phone player can reach it without a keyboard.
--
-- The client asks the server for its own bestiary (GetBestiary, a RemoteFunction) every time the screen opens and only
-- shows what comes back: src/shared/Bestiary.view turns that snapshot into rows, so an unseen species can never show its
-- name, rarity or record. Recipe: list. Hero: the record of the selected species. Built only from the UI kit and the Theme.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared:WaitForChild("Theme"))
local Bestiary = require(Shared:WaitForChild("Bestiary"))
local Kit = require("./kit")

-- Player-visible text, in Spanish.
local TEXT = {
	title = "Bestiario %d/%d",
	launcher = "Bestiario",
	close = "Cerrar",
	empty = "Aún no has capturado nada.",
	record = "%.1f kg",
	noRecord = "Sin récord",
	detailOne = "%d captura · %s",
	detailMany = "%d capturas · %s",
	noMutations = "sin mutaciones",
	rowSeen = "%s  x%d",
	loading = "Cargando…",
}

local PANEL_WIDTH = 300
local PANEL_TOP = 0.2 -- of the screen height
local CHROME_HEIGHT = 226 -- design px of the panel that is not the list: title, hero, close button and padding
local ROW_STEP = Theme.touchTarget + Theme.spacing.xs
local NO_TOUCH_KEEP_CLEAR = 0.1 -- of the screen height kept free at the bottom when there is no touch screen

local BestiaryScreen = {}

local state: any = nil
local latest: any = nil -- the last snapshot the server sent
local selectedId: string? = nil
local refreshing = false

-- How tall the list is, in design px: as many rows as fit between the panel's top and the bottom third of the screen
-- (the thumbstick and jump button, Theme.hud.keepClearBottom), never fewer than two and never more than six. The list
-- scrolls for the rest: on a phone that is two rows.
local function listHeight(): number
	local viewportHeight = workspace.CurrentCamera.ViewportSize.Y
	local scale = Kit.scaleFor(viewportHeight, Theme)
	-- Only a touch screen has the thumbstick and jump button to keep clear; with a mouse the list may use more height.
	local clearFraction = if UserInputService.TouchEnabled then Theme.hud.keepClearBottom else NO_TOUCH_KEEP_CLEAR
	local clearTop = viewportHeight * (1 - clearFraction) / scale
	local panelTop = viewportHeight * PANEL_TOP / scale
	local rows = math.clamp(math.floor((clearTop - panelTop - CHROME_HEIGHT) / ROW_STEP), 2, 8)
	return rows * ROW_STEP
end

local function build()
	if state == nil then
		return
	end
	local kit, panel = state.kit, state.panel
	for _, child in panel:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local view = Bestiary.view(latest, selectedId)
	-- The title carries the progress: 3/9.
	kit.Label({
		text = string.format(TEXT.title, view.seenCount, view.total),
		size = "title",
		font = "title",
		name = "Title",
		parent = panel,
	})
	local hero = view.hero
	if hero then
		kit.Label({
			text = hero.name,
			size = "small",
			tone = "textMuted",
			align = "Center",
			fit = true,
			name = "HeroName",
			parent = panel,
		})
		-- The hero: the record of the selected species, at the full display size.
		kit.Label({
			text = if hero.recordKg then string.format(TEXT.record, hero.recordKg) else TEXT.noRecord,
			size = "display",
			font = "number",
			tone = "accent",
			align = "Center",
			name = "Record",
			parent = panel,
		})
		local selected = view.selected
		local found = if selected and #selected.foundMutations > 0
			then table.concat(selected.foundMutations, ", ")
			else TEXT.noMutations
		kit.Label({
			text = string.format(if hero.count == 1 then TEXT.detailOne else TEXT.detailMany, hero.count, found),
			size = "small",
			align = "Center",
			fit = true,
			name = "Detail",
			parent = panel,
		})
	else
		kit.Label({ text = TEXT.empty, tone = "textMuted", align = "Center", name = "Empty", parent = panel })
	end
	local list = Instance.new("ScrollingFrame")
	list.Name = "List"
	list.Size = UDim2.new(1, 0, 0, listHeight())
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
	local order = 0
	for _, zone in view.zones do
		order += 1
		local header = kit.Label({
			text = zone.name,
			size = "small",
			tone = "textMuted",
			name = "Zone" .. zone.zone,
			parent = list,
		})
		header.LayoutOrder = order
		for _, row in zone.rows do
			order += 1
			local rowId = row.id
			local isSelected = view.selected ~= nil and view.selected.id == rowId
			local text = if row.seen then string.format(TEXT.rowSeen, row.name, row.count) else row.name
			local button = kit.Button({
				text = text,
				kind = if isSelected then "primary" else "secondary",
				width = PANEL_WIDTH - Theme.spacing.md * 2 - Theme.spacing.sm,
				onClick = function()
					if row.seen then
						selectedId = rowId
						build()
					end
				end,
				name = "Row_" .. rowId,
				parent = list,
			})
			button.LayoutOrder = order
		end
	end
	local close = kit.Button({
		text = TEXT.close,
		kind = "secondary",
		width = PANEL_WIDTH - Theme.spacing.md * 2,
		onClick = function()
			BestiaryScreen.Close()
		end,
		name = "Close",
		parent = panel,
	})
	close.LayoutOrder = order + 1
end

-- Asks the server for this player's bestiary and redraws when it arrives. A refusal (rate limit, data not loaded yet) or
-- a failed invoke keeps what is already drawn.
local function refresh()
	if refreshing then
		return
	end
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = if folder then folder:FindFirstChild("GetBestiary") else nil
	if remote == nil or not remote:IsA("RemoteFunction") then
		return
	end
	refreshing = true
	task.spawn(function()
		local ok, snapshot = pcall(function()
			return (remote :: RemoteFunction):InvokeServer()
		end)
		refreshing = false
		if ok and type(snapshot) == "table" then
			latest = snapshot
			build()
		end
	end)
end

function BestiaryScreen.Close()
	if state ~= nil then
		state.viewportConnection:Disconnect()
		state.screen.Gui:Destroy()
		state = nil
	end
end

function BestiaryScreen.Open()
	BestiaryScreen.Close()
	local camera = workspace.CurrentCamera
	local kit = Kit.create({
		env = { Instance = Instance, UDim = UDim, UDim2 = UDim2, Vector2 = Vector2, Enum = Enum },
		theme = Theme,
	})
	local screen = kit.Screen({
		name = "Bestiary",
		parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		displayOrder = 5, -- above the daily streak (4), which opens by itself at join and must not show through this one
		viewportHeight = camera.ViewportSize.Y,
	})
	local panel = kit.Panel({
		size = UDim2.fromOffset(PANEL_WIDTH, 0),
		position = UDim2.fromScale(0.5, PANEL_TOP),
		name = "Panel",
		parent = screen.Gui,
	})
	panel.AnchorPoint = Vector2.new(0.5, 0)
	-- Scale again whenever the viewport changes: a window that is still being sized must not leave the smallest scale.
	local viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
		kit.fit(screen, camera.ViewportSize.Y)
	end)
	state = { screen = screen, kit = kit, panel = panel, viewportConnection = viewportConnection }
	build()
	refresh()
end

-- The launcher: one small persistent button on the left edge, at 45 % of the height (the HUD is at the top, the thumbstick
-- and jump button at the bottom). It opens the bestiary, or closes it when it is already open.
task.spawn(function()
	local gui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local camera = workspace.CurrentCamera
	local kit = Kit.create({
		env = { Instance = Instance, UDim = UDim, UDim2 = UDim2, Vector2 = Vector2, Enum = Enum },
		theme = Theme,
	})
	local screen = kit.Screen({
		name = "BestiaryLauncher",
		parent = gui,
		displayOrder = 1,
		viewportHeight = camera.ViewportSize.Y,
	})
	local button = kit.Button({
		text = TEXT.launcher,
		kind = "secondary",
		width = 104,
		onClick = function()
			if state ~= nil then
				BestiaryScreen.Close()
			else
				BestiaryScreen.Open()
			end
		end,
		name = "Launcher",
		parent = screen.Gui,
	})
	button.Position = UDim2.new(0, Theme.spacing.sm, 0.45, 0)
	camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
		kit.fit(screen, camera.ViewportSize.Y)
	end)
end)

return BestiaryScreen
