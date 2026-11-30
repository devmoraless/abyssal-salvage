--!strict
-- Catch visuals (AS-009): a light shake when the fish bites, and on a rare or mutated catch the hit-stop, the vertical
-- beam in the Theme color, a camera shake and the card (ui/catchreveal). Also puts GlobalAnnouncement in the chat as a
-- system message. Which effects a catch gets is decided by src/shared/Feedback (pure, tested); this only plays them.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Theme = require(Shared:WaitForChild("Theme"))
local Feedback = require(Shared:WaitForChild("Feedback"))

local VFXController = {}
VFXController.Priority = 20

local BITE_SHAKE = { magnitude = 0.12, seconds = 0.25 } -- the light shake when a bite arrives
local CATCH_SHAKE_SECONDS = 0.45
local SHAKE_UNIT_STUDS = 0.6 -- Feedback.cameraShake is 0..1; this is the offset it maps to
local BEAM_HEIGHT, BEAM_WIDTH = 80, 1.6
local BEAM_SECONDS = 1.6

local uiController: any
local shakeUntil = 0
local shakeMagnitude = 0
local shakeBound = false

-- Shakes the camera by moving it a random amount every frame. The default camera script resets it each frame, so
-- there is nothing to undo.
local function shake(magnitude: number, seconds: number)
	if magnitude <= 0 then
		return
	end
	shakeMagnitude = math.max(shakeMagnitude, magnitude)
	shakeUntil = math.max(shakeUntil, os.clock() + seconds)
	if shakeBound then
		return
	end
	shakeBound = true
	RunService:BindToRenderStep("AS009CameraShake", Enum.RenderPriority.Camera.Value + 1, function()
		local camera = workspace.CurrentCamera
		if os.clock() >= shakeUntil or camera == nil then
			RunService:UnbindFromRenderStep("AS009CameraShake")
			shakeBound = false
			shakeMagnitude = 0
			return
		end
		local m = shakeMagnitude * SHAKE_UNIT_STUDS
		camera.CFrame = camera.CFrame * CFrame.new((math.random() - 0.5) * m, (math.random() - 0.5) * m, 0)
	end)
end

-- Freezes the local character's animations for `seconds`, then lets them go on (a client-only hit-stop).
local function hitStop(seconds: number)
	if seconds <= 0 then
		return
	end
	local character = Players.LocalPlayer.Character
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	local animator = if humanoid then humanoid:FindFirstChildOfClass("Animator") else nil
	if animator == nil then
		return
	end
	local frozen = animator:GetPlayingAnimationTracks()
	for _, track in frozen do
		track:AdjustSpeed(0)
	end
	task.delay(seconds, function()
		for _, track in frozen do
			track:AdjustSpeed(1)
		end
	end)
end

-- A tall neon column over the player in the beam color, fading out. Colors come from Theme only.
local function beam(spec: any)
	local palette = if spec.palette == "mutation" then Theme.mutation else Theme.rarity
	local tint = palette[spec.key]
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	if tint == nil or root == nil then
		return
	end
	local part = Instance.new("Part")
	part.Name = "CatchBeam"
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Material = Enum.Material.Neon
	part.Color = tint
	part.Size = Vector3.new(BEAM_WIDTH, BEAM_HEIGHT, BEAM_WIDTH)
	part.CFrame = CFrame.new(root.Position + Vector3.new(0, BEAM_HEIGHT / 2 - 3, 0))
	part.Parent = workspace
	local tween = TweenService:Create(part, TweenInfo.new(BEAM_SECONDS), { Transparency = 1 })
	tween:Play()
	task.delay(BEAM_SECONDS + 0.1, function()
		part:Destroy()
	end)
end

local function onCatchRevealed(payload: any)
	local effects = Feedback.effectsForCatch(payload)
	hitStop(effects.hitStopSeconds)
	if effects.beam then
		beam(effects.beam)
	end
	shake(effects.cameraShake, CATCH_SHAKE_SECONDS)
	uiController.open("catchreveal", effects)
end

-- A system message in the chat: the new TextChatService when the experience uses it, the legacy chat otherwise.
local function onAnnouncement(payload: any)
	local text = Feedback.announcement(payload)
	if text == nil then
		return
	end
	local mutationId = if type(payload) == "table" then payload.mutationId else nil
	local tint = if type(mutationId) == "string" then Theme.mutation[mutationId] else nil
	tint = tint or Theme.color.accent
	if TextChatService.ChatVersion == Enum.ChatVersion.TextChatService then
		local channels = TextChatService:FindFirstChild("TextChannels")
		local system = if channels then channels:FindFirstChild("RBXSystem") else nil
		if system then
			(system :: TextChannel):DisplaySystemMessage(text)
		end
	else
		pcall(function()
			StarterGui:SetCore("ChatMakeSystemMessage", { Text = text, Color = tint })
		end)
	end
end

function VFXController.Init(deps: any)
	uiController = deps.UIController
end

function VFXController.Start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local biteTriggered = remotes:WaitForChild("BiteTriggered") :: RemoteEvent
	local catchRevealed = remotes:WaitForChild("CatchRevealed") :: RemoteEvent
	local announcement = remotes:WaitForChild("GlobalAnnouncement") :: RemoteEvent
	biteTriggered.OnClientEvent:Connect(function()
		shake(BITE_SHAKE.magnitude, BITE_SHAKE.seconds)
	end)
	catchRevealed.OnClientEvent:Connect(onCatchRevealed)
	announcement.OnClientEvent:Connect(onAnnouncement)
end

return VFXController
