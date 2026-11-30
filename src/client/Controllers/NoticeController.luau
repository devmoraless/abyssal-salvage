--!strict
-- Short messages on the player's own screen (the Notice remote: { text, tone? }). The server sends one when something the
-- player tried did nothing and they should know why (for example the Totem is full or costs more than they have). Shown
-- as toasts from the UI kit, in the upper middle under the HUD, one stack for every sender.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared:WaitForChild("Theme"))
local Kit = require(script.Parent.Parent:WaitForChild("ui"):WaitForChild("kit"))

local NoticeController = {}
NoticeController.Priority = 20

local MAX_TEXT_LENGTH = 160
local SHOW_SECONDS = 4

local toasts: any = nil

local function ensureToasts()
	if toasts ~= nil then
		return toasts
	end
	local kit = Kit.create({
		env = { Instance = Instance, UDim = UDim, UDim2 = UDim2, Vector2 = Vector2, Enum = Enum },
		theme = Theme,
	})
	local screen = kit.Screen({
		name = "Notices",
		parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		displayOrder = 6, -- above the shop (5) and the catch card (3)
		viewportHeight = workspace.CurrentCamera.ViewportSize.Y,
	})
	toasts = kit.Toasts({ top = 190, max = 3, name = "NoticeToasts", parent = screen.Gui })
	return toasts
end

-- The server's text is shown as is, but only if it is a short string; a tone that is not a Theme color is ignored.
local function onNotice(payload: any)
	if type(payload) ~= "table" or type(payload.text) ~= "string" or payload.text == "" then
		return
	end
	local text = string.sub(payload.text, 1, MAX_TEXT_LENGTH)
	local tone = if type(payload.tone) == "string" and Theme.color[payload.tone] ~= nil then payload.tone else nil
	ensureToasts().show(text, tone, SHOW_SECONDS)
end

function NoticeController.Start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local notice = remotes:WaitForChild("Notice") :: RemoteEvent
	notice.OnClientEvent:Connect(onNotice)
end

return NoticeController
