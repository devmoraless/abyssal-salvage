--!strict
-- Fishing on the client (AS-008): click or tap on the water to cast, wait for the bite, play the tension minigame, and
-- send the extraction. The SERVER decides everything that matters (distance, zone, the 2.0 s minimum, the catch); this only
-- asks, and it pre-checks what it can so an honest player is never flagged (a cast beyond 65 studs is a strike).
--
--   idle --click/tap on water--> waiting --BiteTriggered--> tension --progress 100 %--> submitted --CatchRevealed--> idle
--   waiting --CastRefused { reason }--> idle, with the reason shown (AS-035); the 14 s timeout stays as the fallback
--
-- Input: MouseButton1, a touch or Space hold the bar up during the tension. Space is bound with ContextActionService
-- above the default controls for the tension only (AS-037), because the jump binding marks it as processed. The pure
-- rules are src/shared/Minigame; the screen is src/client/ui/minigame; the catch card and the sounds are AS-009 (this
-- controller only goes back to idle when CatchRevealed arrives).
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Fishing = require(Shared:WaitForChild("Fishing"))
local Minigame = require(Shared:WaitForChild("Minigame"))
local Cast = require(Shared:WaitForChild("Minigame"):WaitForChild("Cast"))
local MapLayout = require(Shared:WaitForChild("MapLayout"))
local Theme = require(Shared:WaitForChild("Theme"))
local EquipmentConfig = require(Shared:WaitForChild("Config"):WaitForChild("EquipmentConfig"))
local ui = script.Parent.Parent:WaitForChild("ui")
local MinigameScreen = require(ui:WaitForChild("minigame"))
local HUD = require(ui:WaitForChild("hud"))
local HudStrings = require(ui:WaitForChild("hud"):WaitForChild("Strings"))

local WAIT_TIMEOUT_SECONDS = 14 -- the server's bite delay is at most 9 s, plus its retries
local SUBMIT_TIMEOUT_SECONDS = 8 -- how long to wait for CatchRevealed before giving up
-- Seconds between the end of a cast and the next RequestCast, derived from the server's budgets (4 casts per 10 s
-- gives 2.75 s): a refusal comes back in about 0.1 s, so this alone keeps an honest player who keeps clicking under the
-- rate limit, whose drop is silent. Every way back to idle waits at least this (AS-037).
local CAST_COOLDOWN_SECONDS = Cast.cooldownSeconds(Fishing.RATE_LIMITS)
local SPACE_ACTION = "FishingHoldSpace"
local SPACE_HOLD = "space" -- the key of the Space bar in `holds` (the pointer inputs use their InputObject)
local RAY_LENGTH = 600

-- Player-visible text, in Spanish.
local TEXT = {
	tooFar = "Demasiado lejos para lanzar. Acércate al agua.",
	noZone = "Ahí no hay zona de pesca. Camina por el muelle y lanza al agua de la zona.",
	noBite = "No hubo picada. Comprueba que estés cerca y que tu arpón abra esa zona.",
	-- %s: the zone, then the harpoon that opens it, then its level.
	locked = "No hubo picada. %s se abre con el %s (nivel %d).",
}

local FishingController = {}
FishingController.Priority = 20

local uiController: any
local soundController: any -- deps.SoundController (AS-009): the sonar beep while waiting for a bite
local events: any = nil
local phase = "idle" -- idle | waiting | tension | submitted
local game: any = nil -- the Minigame state during the tension
local deadline = 0
local cooldownUntil = 0
local harpoonLevel = 1
local holds: { [any]: boolean } = {}
local line: { Instance } = {}
local castTier: number? = nil -- the DepthTier of the zone of the last cast, to explain a refusal
local spaceBound = false

local function clearLine()
	for _, instance in line do
		instance:Destroy()
	end
	table.clear(line)
end

-- The line of the cast: a beam from the player to a glowing bobber on the water. Only this client sees it.
local function drawLine(root: BasePart, position: Vector3)
	clearLine()
	local folder = Instance.new("Folder")
	folder.Name = "CastLine"
	folder.Parent = workspace
	local bobber = Instance.new("Part")
	bobber.Anchored = true
	bobber.CanCollide = false
	bobber.CanQuery = false
	bobber.CanTouch = false
	bobber.Shape = Enum.PartType.Ball
	bobber.Material = Enum.Material.Neon
	bobber.Color = Theme.color.accent
	bobber.Size = Vector3.new(0.7, 0.7, 0.7)
	bobber.Position = position + Vector3.new(0, 0.2, 0)
	bobber.Parent = folder
	local tip = Instance.new("Attachment")
	tip.Parent = bobber
	local hand = Instance.new("Attachment")
	hand.Position = Vector3.new(1, 0.5, -1)
	hand.Parent = root
	local beam = Instance.new("Beam")
	beam.Attachment0 = hand
	beam.Attachment1 = tip
	beam.Width0 = 0.08
	beam.Width1 = 0.08
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.Color = ColorSequence.new(Theme.color.accent)
	beam.Parent = folder
	table.insert(line, folder)
	table.insert(line, hand)
end

-- The Space bar during the tension. The default controls bind Space to the jump with ContextActionService, which sinks
-- it: UserInputService then reports it as processed and the handler below never saw it. Bound here at a higher
-- priority, the minigame gets it first and sinks it, so the character does not jump while reeling.
local function onSpace(_action: string, state: Enum.UserInputState, _input: InputObject): Enum.ContextActionResult
	if phase ~= "tension" then
		return Enum.ContextActionResult.Pass -- not ours: let the jump have it
	end
	holds[SPACE_HOLD] = if state == Enum.UserInputState.Begin then true else nil
	return Enum.ContextActionResult.Sink
end

local function bindSpace()
	if spaceBound then
		return
	end
	spaceBound = true
	ContextActionService:BindActionAtPriority(
		SPACE_ACTION,
		onSpace,
		false, -- no touch button: on a phone the bar is held with a touch
		Enum.ContextActionPriority.High.Value,
		Enum.KeyCode.Space
	)
end

local function unbindSpace()
	if not spaceBound then
		return
	end
	spaceBound = false
	ContextActionService:UnbindAction(SPACE_ACTION)
end

-- Back to idle: hide the screen, remove the line, forget the held inputs, give Space back to the jump. Every way out of
-- a cast ends here (catch, cancel, timeout, death, refusal). `recastIn` is the seconds before the next cast: the cast
-- cooldown, or the server's cooldown after giving up a bite.
local function reset(recastIn: number)
	if soundController then
		soundController.stopSonar() -- every way out of a cast ends the beep (the SoundController also stops it on a bite)
	end
	phase = "idle"
	game = nil
	unbindSpace()
	table.clear(holds)
	clearLine()
	MinigameScreen.hide()
	cooldownUntil = os.clock() + recastIn
end

-- Leaves the current cast without a catch. It always tells the server (CancelFishing), so whenever this client is idle
-- the server holds no session for it: a session left behind would refuse every later cast as "busy".
local function stop(recastIn: number)
	if phase == "idle" then
		return
	end
	if events then
		events.CancelFishing:FireServer()
	end
	reset(recastIn)
end

-- The player gave up, died, or a timeout ended the cast. After the bite (the tension, or an extraction that was sent and
-- never answered) the server session is in `bite` and cancelling it starts the server's recast cooldown: the shared
-- Fishing module says how long to wait so the next cast is not refused.
local function cancel()
	stop(Fishing.recastCooldownAfter(phase, CAST_COOLDOWN_SECONDS))
end

local function tryCast(screenPosition: Vector2)
	if phase ~= "idle" or events == nil or os.clock() < cooldownUntil then
		return
	end
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local camera = workspace.CurrentCamera
	if root == nil or not root:IsA("BasePart") or camera == nil then
		return
	end
	local ray = camera:ScreenPointToRay(screenPosition.X, screenPosition.Y)
	-- The ray must go through what is not the water: the player, their own cast line and the invisible FishingZones parts
	-- (their top face is above the sea, so without this the ray stops on a zone and never sees the water inside it).
	-- The list is built without gaps: a nil in the middle of a table would cut it short.
	local ignore: { Instance } = { character }
	local castLine = workspace:FindFirstChild("CastLine")
	if castLine then
		table.insert(ignore, castLine)
	end
	local map = workspace:FindFirstChild("Map")
	local zones = if map then map:FindFirstChild(Cast.IGNORE_FOLDER) else nil
	if zones then
		table.insert(ignore, zones)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.IgnoreWater = false
	local result = workspace:Raycast(ray.Origin, ray.Direction * RAY_LENGTH, params)
	if result == nil or result.Material ~= Enum.Material.Water then
		return -- not water: nothing to say, the player clicked the world
	end
	-- The server refuses (and flags) a cast farther than this, so the client does not send one.
	if (result.Position - root.Position).Magnitude > Fishing.MAX_CAST_DISTANCE - 0.5 then
		HUD.toast(TEXT.tooFar, "warning")
		cooldownUntil = os.clock() + CAST_COOLDOWN_SECONDS
		return
	end
	-- Water, but in no fishing zone: the server would stay silent and the player would wait for a bite that never comes.
	if Cast.zoneTier(MapLayout, result.Position) == nil then
		HUD.toast(TEXT.noZone, "warning", 4)
		cooldownUntil = os.clock() + CAST_COOLDOWN_SECONDS
		return
	end
	castTier = Cast.zoneTier(MapLayout, result.Position)
	events.RequestCast:FireServer(result.Position)
	if soundController then
		soundController.startSonar() -- the beep speeds up toward the longest possible wait (Feedback.beepInterval)
	end
	phase = "waiting"
	deadline = os.clock() + WAIT_TIMEOUT_SECONDS
	drawLine(root, result.Position)
	MinigameScreen.showWaiting(cancel)
end

local function visorBonus(): number
	local harpoons = EquipmentConfig.harpoons
	local harpoon = harpoons[math.clamp(math.floor(harpoonLevel), 1, #harpoons)]
	return harpoon.viewerBonus
end

local function onBite(payload: any)
	if phase ~= "waiting" or type(payload) ~= "table" or type(payload.difficulty) ~= "number" then
		return
	end
	game = Minigame.new({ difficulty = payload.difficulty, visorBonus = visorBonus(), random = Random.new() })
	table.clear(holds) -- what was held before the bite (the cast click) does not count
	phase = "tension"
	bindSpace()
	MinigameScreen.showTension(cancel)
	MinigameScreen.render(game)
end

-- The server refused the cast and said why (CastRefused, only for refusals that are not flags). The payload is untrusted
-- text from the network: the reason is only looked up in the closed table of the shared Fishing module, which answers
-- the generic message for anything it does not know; the raw value is never shown.
-- Leaving goes through `stop`, like the timeout: it removes the line and the wait screen and sends CancelFishing. This
-- client has one cast in flight at most (it only casts from idle) and it is leaving it here, so the cancel never ends a
-- session the player is still in; it clears one the server kept by mistake ("busy") and is a no-op otherwise. Nothing
-- recasts on its own, so it cannot loop. With the phase back to idle the "no bite" timeout no longer fires for this cast.
local function onCastRefused(payload: any)
	if phase ~= "waiting" then
		return
	end
	local reason: any = if type(payload) == "table" then payload.reason else nil
	HUD.toast(Fishing.castRefusalMessage(reason), "warning", 5)
	stop(Fishing.recastCooldownAfterRefusal(reason, CAST_COOLDOWN_SECONDS))
end

-- Why there was no bite, for the fallback timeout. The server says nothing for a flagged or rate-limited cast, so name
-- the most likely reason: a zone that needs a better harpoon (GDD section 3.A). Anything else gets the general hint.
local function noBiteMessage(): string
	local tier = castTier
	if tier ~= nil and tier > 1 then
		local level = Cast.unlockLevel(EquipmentConfig, tier)
		local name = Cast.zoneName(MapLayout, tier)
		if level ~= nil and name ~= nil then
			return string.format(TEXT.locked, HudStrings.zoneNames[name] or name, HudStrings.harpoonName(level), level)
		end
	end
	return TEXT.noBite
end

local function onFrame(dt: number)
	if phase == "waiting" then
		if os.clock() > deadline then
			HUD.toast(noBiteMessage(), "warning", 6)
			cancel()
		end
	elseif phase == "tension" and game then
		Minigame.step(game, dt, next(holds) ~= nil)
		MinigameScreen.render(game)
		if game.done then
			phase = "submitted"
			unbindSpace() -- the tension is over: Space jumps again
			deadline = os.clock() + SUBMIT_TIMEOUT_SECONDS
			MinigameScreen.hide()
			events.SubmitExtraction:FireServer() -- the server accepts it only 2.0 s or more after the bite
		end
	elseif phase == "submitted" then
		if os.clock() > deadline then
			cancel() -- no CatchRevealed: tell the server too, or its session stays in `bite` and every later cast is "busy"
		end
	end
end

-- The pointer inputs: they cast from idle and hold the bar during the tension. Space is not here: see onSpace.
local function isHoldInput(input: InputObject): boolean
	local kind = input.UserInputType
	return kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch
end

local function setup()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	events = {
		RequestCast = remotes:WaitForChild("RequestCast"),
		SubmitExtraction = remotes:WaitForChild("SubmitExtraction"),
		CancelFishing = remotes:WaitForChild("CancelFishing"),
	}
	-- Locals on purpose: a statement that starts with "(" right after a call is read as a CALL on that call's result, and
	-- the formatter then merges the lines into one chained expression.
	local biteTriggered = remotes:WaitForChild("BiteTriggered") :: RemoteEvent
	local catchRevealed = remotes:WaitForChild("CatchRevealed") :: RemoteEvent
	local castRefused = remotes:WaitForChild("CastRefused") :: RemoteEvent
	uiController.open("minigame") -- builds the screen, hidden
	biteTriggered.OnClientEvent:Connect(onBite)
	castRefused.OnClientEvent:Connect(onCastRefused)
	catchRevealed.OnClientEvent:Connect(function()
		if phase == "submitted" then
			reset(CAST_COOLDOWN_SECONDS) -- AS-009 shows the catch; this only goes back to idle
		end
	end)

	UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
		if processed or not isHoldInput(input) then
			return
		end
		if phase == "idle" then
			local kind = input.UserInputType
			if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
				tryCast(Vector2.new(input.Position.X, input.Position.Y))
			end
		elseif phase == "tension" then
			holds[input] = true
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		holds[input] = nil
	end)

	RunService.Heartbeat:Connect(onFrame)

	-- Dying or leaving ends the session on the server too.
	Players.LocalPlayer.CharacterRemoving:Connect(cancel)

	-- The harpoon level sets the visor size. The server's ProfileUpdated carries it (nothing fires it yet: level 1 until then).
	local profileUpdated = remotes:WaitForChild("ProfileUpdated", 30) :: RemoteEvent?
	if profileUpdated then
		profileUpdated.OnClientEvent:Connect(function(payload: any)
			if type(payload) == "table" and type(payload.harpoonLevel) == "number" then
				harpoonLevel = payload.harpoonLevel
			end
		end)
	end
end

function FishingController.Init(deps: any)
	uiController = deps.UIController
	soundController = deps.SoundController
end

function FishingController.Start()
	-- The remotes are created by the server's services: wait for them without holding up the other controllers.
	task.spawn(setup)
end

return FishingController
