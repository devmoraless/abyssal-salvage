--!strict
-- Catch sounds (AS-009): the sonar beep while waiting for a bite (its interval shortens toward the longest possible
-- wait) and one sound for a rare, mutated or record catch. Ids come from Feedback.audioIds; an empty id is silence, so
-- the game works before a human sets them. Which sound a catch gets is decided by src/shared/Feedback (pure, tested).
--
-- FishingController starts and stops the sonar through deps (controllers reach each other only that way):
--   deps.SoundController.startSonar()   after a cast is sent
--   deps.SoundController.stopSonar()    on cancel; this controller also stops it itself on a bite, a catch or a refusal
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Feedback = require(Shared:WaitForChild("Feedback"))

local SoundController = {}
SoundController.Priority = 20

local sonarRun = 0 -- a new number for every start/stop, so an old loop notices it was replaced and ends

local function play(name: string)
	local id = Feedback.audioIds[name]
	if id == nil or id == "" then
		return
	end
	local sound = Instance.new("Sound")
	sound.SoundId = id
	sound.Parent = SoundService
	sound.Ended:Once(function()
		sound:Destroy()
	end)
	sound:Play()
end

function SoundController.stopSonar()
	sonarRun += 1
end

function SoundController.startSonar()
	sonarRun += 1
	local mine = sonarRun
	local startedAt = os.clock()
	task.spawn(function()
		while sonarRun == mine do
			play("sonarBeep")
			task.wait(Feedback.beepInterval(os.clock() - startedAt))
		end
	end)
end

local function onCatchRevealed(payload: any)
	SoundController.stopSonar()
	local effects = Feedback.effectsForCatch(payload)
	if effects.card.recordLabel then
		play("recordCatch")
	elseif effects.beam and effects.beam.palette == "mutation" then
		play("mutatedCatch")
	elseif effects.beam then
		play("rareCatch")
	end
end

function SoundController.Start()
	local remotes = ReplicatedStorage:WaitForChild("Remotes")
	local biteTriggered = remotes:WaitForChild("BiteTriggered") :: RemoteEvent
	local catchRevealed = remotes:WaitForChild("CatchRevealed") :: RemoteEvent
	local castRefused = remotes:WaitForChild("CastRefused") :: RemoteEvent
	biteTriggered.OnClientEvent:Connect(SoundController.stopSonar)
	castRefused.OnClientEvent:Connect(SoundController.stopSonar)
	catchRevealed.OnClientEvent:Connect(onCatchRevealed)
end

return SoundController
