--!strict
-- The catch card (AS-009): species, weight and the mutation multiplier, plus the personal-record line. A screen module for
-- UIController: Open(effects) builds the card for one Feedback.effectsForCatch result and removes it after a few
-- seconds, Close removes it now. Built only from the UI kit and the Theme; the border takes the beam color.
--
-- Placement: upper middle. The bottom third belongs to the mobile thumbstick and jump button (Theme.hud.keepClearBottom)
-- and the top row to the HUD, so the card sits between them.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Theme = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Theme"))
local Kit = require("./kit")

-- Player-visible text, in Spanish.
local TEXT = {
	unknownSpecies = "Captura",
	weight = "Peso: %.1f kg",
	multiplier = "Multiplicador: x%.1f",
}

local PANEL_WIDTH = 240
local SHOW_SECONDS = 4

local CatchRevealScreen = {}

local state: any = nil

-- The border tone: the mutation or rarity color the beam uses, or the normal outline for a plain catch.
local function borderColor(beam: any): any
	if beam ~= nil then
		local palette = if beam.palette == "mutation" then Theme.mutation else Theme.rarity
		return palette[beam.key]
	end
	return Theme.color.outline
end

function CatchRevealScreen.Close()
	if state ~= nil then
		state.screen.Gui:Destroy()
		state = nil
	end
end

function CatchRevealScreen.Open(effects: any)
	CatchRevealScreen.Close()
	if type(effects) ~= "table" or type(effects.card) ~= "table" then
		return
	end
	local card = effects.card
	local camera = workspace.CurrentCamera
	local kit = Kit.create({
		env = { Instance = Instance, UDim = UDim, UDim2 = UDim2, Vector2 = Vector2, Enum = Enum },
		theme = Theme,
	})
	local screen = kit.Screen({
		name = "CatchReveal",
		parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		displayOrder = 3,
		viewportHeight = camera.ViewportSize.Y,
	})
	local panel = kit.Panel({
		title = card.name or TEXT.unknownSpecies,
		size = UDim2.fromOffset(PANEL_WIDTH, 0),
		position = UDim2.fromScale(0.5, 0.18),
		center = true,
		name = "Card",
		parent = screen.Gui,
	})
	panel.AnchorPoint = Vector2.new(0.5, 0)
	local title = panel:FindFirstChild("Title") -- the kit left-aligns it; every other line here is centered
	if title and title:IsA("TextLabel") then
		title.TextXAlignment = Enum.TextXAlignment.Center
	end
	local stroke = panel:FindFirstChildOfClass("UIStroke")
	local tint = borderColor(effects.beam)
	if stroke and tint then
		stroke.Color = tint
		stroke.Thickness = if effects.beam then Theme.stroke.thickness * 2 else Theme.stroke.thickness
	end
	kit.Label({ text = string.format(TEXT.weight, card.weightKg), align = "Center", name = "Weight", parent = panel })
	if type(card.multiplier) == "number" and card.multiplier > 1 then
		kit.Label({
			text = string.format(TEXT.multiplier, card.multiplier),
			align = "Center",
			name = "Multiplier",
			parent = panel,
		})
	end
	if card.recordLabel then
		kit.Label({
			text = card.recordLabel,
			tone = "warning",
			font = "title",
			align = "Center",
			fit = true,
			name = "Record",
			parent = panel,
		})
	end
	state = { screen = screen }
	local mine = state
	task.delay(SHOW_SECONDS, function()
		if state == mine then
			CatchRevealScreen.Close()
		end
	end)
end

return CatchRevealScreen
