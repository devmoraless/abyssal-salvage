--!strict
-- GDD section 2.A (immediate sensory feedback): which effects a catch gets, how fast the sonar beeps while waiting for
-- a bite, and what a global announcement shows. Pure data in, plain tables out: the controllers (VFXController,
-- SoundController, ui/catchreveal) play them, so Lune tests the decisions without Studio. Colors are named, never
-- built here: a beam is { palette = "mutation" | "rarity", key } and the client looks the color up in Theme.
local CreaturesConfig = require("./Config/CreaturesConfig")
local MutationsConfig = require("./Config/MutationsConfig")
local Fishing = require("./Fishing")

export type Beam = { palette: "mutation" | "rarity", key: string }
export type Card = {
	speciesId: string?,
	name: string?,
	weightKg: number,
	multiplier: number, -- the mutation's value multiplier, 1 for Normal
	mutationId: string,
	rarity: string?,
	recordLabel: string?,
}
export type Effects = {
	beam: Beam?,
	hitStopSeconds: number, -- 0 for a plain catch
	cameraShake: number, -- 0..1, scaled by the client
	card: Card,
}

local Feedback = {}

Feedback.BEEP_SLOWEST_SECONDS = 1.2 -- the first beep after the cast
Feedback.BEEP_FASTEST_SECONDS = 0.25 -- right when the longest possible wait ends
Feedback.HIT_STOP_SECONDS = 0.12
Feedback.RECORD_LABEL = "¡NUEVO RÉCORD PERSONAL!"
Feedback.MAX_ANNOUNCEMENT_LENGTH = 200

-- Placeholders until a human sets them (an empty id is silence: SoundController skips it).
Feedback.audioIds = {
	sonarBeep = "",
	rareCatch = "",
	mutatedCatch = "",
	recordCatch = "",
} :: { [string]: string }

-- Rarity tiers that earn the hit-stop and the beam even without a mutation (GDD 3.B: Rare and above).
local RARE_SHAKE: { [string]: number } = { Rare = 0.3, Epic = 0.45, Mythic = 0.6, Singularity = 0.8 }
local MUTATION_SHAKE: { [string]: number } = { Bioluminescent = 0.3, Corrupt = 0.5, Colossal = 0.9 }

-- Seconds until the next sonar beep, `elapsedSeconds` after the cast. The client does not know when the bite comes,
-- only the longest it can take (Fishing.BITE_DELAY_SECONDS.max), so the beep speeds up linearly toward that point.
function Feedback.beepInterval(elapsedSeconds: number): number
	local longest = Fishing.BITE_DELAY_SECONDS.max
	local t = math.clamp(elapsedSeconds / longest, 0, 1)
	return Feedback.BEEP_SLOWEST_SECONDS - (Feedback.BEEP_SLOWEST_SECONDS - Feedback.BEEP_FASTEST_SECONDS) * t
end

-- The effects for a CatchRevealed payload { fish: FishInstance, isRecord: boolean }. Anything malformed or unknown gets
-- the plain effects: a bad payload must never throw in the reveal path.
function Feedback.effectsForCatch(payload: any): Effects
	local fish: any = if type(payload) == "table" then payload.fish else nil
	if type(fish) ~= "table" then
		fish = {}
	end
	local species = if type(fish.speciesId) == "string" then CreaturesConfig.byId[fish.speciesId] else nil
	local mutation = if type(fish.mutationId) == "string" then MutationsConfig.byId[fish.mutationId] else nil
	local mutated = mutation ~= nil and mutation.id ~= "Normal"
	local rarity = if species then species.rarity else nil
	local rare = rarity ~= nil and RARE_SHAKE[rarity] ~= nil

	local beam: Beam? = nil
	local shake = 0
	if mutated and mutation then
		beam = { palette = "mutation", key = mutation.id }
		shake = MUTATION_SHAKE[mutation.id] or 0.4
	end
	if rare and rarity then
		if beam == nil then
			beam = { palette = "rarity", key = rarity }
		end
		shake = math.max(shake, RARE_SHAKE[rarity])
	end

	local isRecord = type(payload) == "table" and payload.isRecord == true
	return {
		beam = beam,
		hitStopSeconds = if beam then Feedback.HIT_STOP_SECONDS else 0,
		cameraShake = shake,
		card = {
			speciesId = if species then species.id else nil,
			name = if species then species.name else nil,
			weightKg = if type(fish.kg) == "number" then fish.kg else 0,
			multiplier = if mutation then mutation.valueMultiplier else 1,
			mutationId = if mutation then mutation.id else "Normal",
			rarity = rarity,
			recordLabel = if isRecord then Feedback.RECORD_LABEL else nil,
		},
	}
end

-- The text of a GlobalAnnouncement { text, mutationId? } as the chat shows it, or nil when there is nothing to show.
-- The server writes the text, but a malformed or oversized one must not reach the chat.
function Feedback.announcement(payload: any): string?
	if type(payload) ~= "table" or type(payload.text) ~= "string" or payload.text == "" then
		return nil
	end
	local text: string = payload.text
	if utf8.len(text) == nil then
		return string.sub(text, 1, Feedback.MAX_ANNOUNCEMENT_LENGTH) -- invalid UTF-8: cut by bytes
	end
	local length = utf8.len(text) :: number
	if length <= Feedback.MAX_ANNOUNCEMENT_LENGTH then
		return text
	end
	return string.sub(text, 1, utf8.offset(text, Feedback.MAX_ANNOUNCEMENT_LENGTH + 1) - 1)
end

return Feedback
