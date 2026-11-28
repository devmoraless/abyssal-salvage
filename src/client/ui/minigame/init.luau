--!strict
-- The extraction screen (AS-008): a panel with the status and the progress bar, a Cancel button, and the TENSION BAR, a
-- vertical track with the visor and the anomaly on it. Built only from the UI kit and the Theme. FishingController drives
-- it: showWaiting after a cast, showTension when the bite arrives, render every frame, hide at the end.
--
-- Placement: left, under the HUD's top row. The right of the top is the Roblox player list and the bottom third belongs to
-- the mobile thumbstick and jump button (Theme.hud.keepClearBottom), so this stays in the upper left. A screen module for
-- UIController: Open builds it hidden, Close removes it.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Theme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Theme"))
local Kit = require("./kit")

-- Player-visible text, in Spanish.
local TEXT = {
	title = "Extracción",
	waiting = "Esperando la picada…",
	hint = "Mantén pulsado (clic, toque o Espacio) para subir la barra y cubrir la anomalía.",
	cancel = "Soltar",
}

local PANEL_WIDTH = 200
local TRACK_WIDTH, TRACK_HEIGHT = 28, 160
local TARGET_SIZE = 20

local MinigameScreen = {}

local state: any = nil

function MinigameScreen.Open()
	if state ~= nil then
		return
	end
	local camera = workspace.CurrentCamera
	local kit = Kit.create({
		env = { Instance = Instance, UDim = UDim, UDim2 = UDim2, Vector2 = Vector2, Enum = Enum },
		theme = Theme,
	})
	local screen = kit.Screen({
		name = "Minigame",
		parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		displayOrder = 2,
		viewportHeight = camera.ViewportSize.Y,
	})
	local margin = Theme.hud.margin
	local top = margin + Theme.hud.rowHeight + Theme.spacing.sm

	local panel = kit.Panel({
		name = "Extraction",
		title = TEXT.title,
		size = UDim2.fromOffset(PANEL_WIDTH, 0),
		position = UDim2.fromOffset(margin, top),
		parent = screen.Gui,
	})
	panel.Visible = false
	local status =
		kit.Label({ text = "", size = "small", tone = "textMuted", wrap = true, name = "Status", parent = panel })
	local progress = kit.ProgressBar({ name = "Progress", parent = panel })
	local cancel = kit.Button({
		text = TEXT.cancel,
		kind = "secondary",
		width = PANEL_WIDTH - Theme.spacing.md * 2,
		name = "Cancel",
		onClick = function()
			if state and state.onCancel then
				state.onCancel()
			end
		end,
		parent = panel,
	})

	-- The tension bar: a track, the visor (a band the player raises) and the anomaly (a dot that wanders).
	local track = Instance.new("Frame")
	track.Name = "Track"
	track.Position = UDim2.fromOffset(margin + PANEL_WIDTH + Theme.spacing.sm, top)
	track.Size = UDim2.fromOffset(TRACK_WIDTH, TRACK_HEIGHT)
	track.BackgroundColor3 = Theme.color.surface
	track.BackgroundTransparency = Theme.panel.transparency
	track.BorderSizePixel = 0
	track.Visible = false
	track.Parent = screen.Gui
	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(0, Theme.radius.md)
	trackCorner.Parent = track
	local trackStroke = Instance.new("UIStroke")
	trackStroke.Color = Theme.color.outline
	trackStroke.Thickness = Theme.stroke.thickness
	trackStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	trackStroke.Parent = track

	local visor = Instance.new("Frame")
	visor.Name = "Visor"
	visor.AnchorPoint = Vector2.new(0, 0.5)
	visor.Size = UDim2.fromScale(1, 0.2)
	visor.Position = UDim2.fromScale(0, 0.7)
	visor.BackgroundColor3 = Theme.color.accent
	visor.BackgroundTransparency = 0.35
	visor.BorderSizePixel = 0
	visor.Parent = track
	local visorCorner = Instance.new("UICorner")
	visorCorner.CornerRadius = UDim.new(0, Theme.radius.md)
	visorCorner.Parent = visor

	local target = Instance.new("Frame")
	target.Name = "Target"
	target.AnchorPoint = Vector2.new(0.5, 0.5)
	target.Size = UDim2.fromOffset(TARGET_SIZE, TARGET_SIZE)
	target.Position = UDim2.fromScale(0.5, 0.5)
	target.BackgroundColor3 = Theme.color.warning
	target.BorderSizePixel = 0
	target.ZIndex = 2
	target.Parent = track
	local targetCorner = Instance.new("UICorner")
	targetCorner.CornerRadius = UDim.new(0.5, 0)
	targetCorner.Parent = target

	state = {
		kit = kit,
		screen = screen,
		panel = panel,
		status = status,
		progress = progress,
		cancel = cancel,
		track = track,
		visor = visor,
		target = target,
		onCancel = nil,
		connection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			kit.fit(screen, camera.ViewportSize.Y)
		end),
	}
end

function MinigameScreen.Close()
	if state == nil then
		return
	end
	local old = state
	state = nil
	old.connection:Disconnect()
	old.screen.Gui:Destroy()
end

-- After a cast: the panel with "waiting for the bite" and the Cancel button. No bar, no track yet.
function MinigameScreen.showWaiting(onCancel: () -> ())
	if state == nil then
		return
	end
	state.onCancel = onCancel
	state.status.Text = TEXT.waiting
	state.progress.Root.Visible = false
	state.track.Visible = false
	state.panel.Visible = true
end

-- When the bite arrives: the hint, the progress bar and the tension track.
function MinigameScreen.showTension(onCancel: () -> ())
	if state == nil then
		return
	end
	state.onCancel = onCancel
	state.status.Text = TEXT.hint
	state.progress.Root.Visible = true
	state.progress.set(0)
	state.track.Visible = true
	state.panel.Visible = true
end

-- Draws one frame of a Minigame state (src/shared/Minigame).
function MinigameScreen.render(game: any)
	if state == nil then
		return
	end
	state.visor.Size = UDim2.fromScale(1, game.barSize)
	state.visor.Position = UDim2.fromScale(0, 1 - game.bar)
	state.target.Position = UDim2.fromScale(0.5, 1 - game.target)
	state.progress.set(game.progress)
end

function MinigameScreen.hide()
	if state == nil then
		return
	end
	state.onCancel = nil
	state.panel.Visible = false
	state.track.Visible = false
end

return MinigameScreen
