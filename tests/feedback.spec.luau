--!strict
local Feedback = require("../src/shared/Feedback")
local MutationsConfig = require("../src/shared/Config/MutationsConfig")

local function catch(speciesId: string, mutationId: string, kg: number, isRecord: boolean): any
	return {
		fish = { id = "f1", speciesId = speciesId, kg = kg, mutationId = mutationId, value = 100, caughtAt = 1 },
		isRecord = isRecord,
	}
end

return {
	beep_interval_shortens_toward_the_bite = function()
		local previous = Feedback.beepInterval(0)
		assert(previous == Feedback.BEEP_SLOWEST_SECONDS, "the first beep is the slowest: " .. previous)
		for _, elapsed in { 1.5, 3, 4.5, 6, 7.5, 9 } do
			local current = Feedback.beepInterval(elapsed)
			assert(
				current < previous,
				"the beep speeds up: " .. elapsed .. "s gave " .. current .. " after " .. previous
			)
			previous = current
		end
		assert(previous >= Feedback.BEEP_FASTEST_SECONDS and previous > 0, "never faster than the floor: " .. previous)
		assert(
			Feedback.beepInterval(60) == Feedback.beepInterval(9),
			"past the longest possible wait it stays at the floor"
		)
		assert(Feedback.beepInterval(-5) == Feedback.beepInterval(0), "a negative time is the start")
	end,

	common_normal_catch_gets_no_beam = function()
		local effects = Feedback.effectsForCatch(catch("LanternFish", "Normal", 5, false))
		assert(effects.beam == nil, "a Common Normal catch has no beam")
		assert(effects.hitStopSeconds == 0, "and no hit-stop")
		assert(effects.cameraShake == 0, "and no shake")
		assert(effects.card.weightKg == 5, "the card still shows the weight")
		assert(effects.card.recordLabel == nil, "and no record label")
	end,

	mutated_catch_gets_a_beam_in_its_color = function()
		for _, mutation in MutationsConfig.list do
			if mutation.id ~= "Normal" then
				local effects = Feedback.effectsForCatch(catch("LanternFish", mutation.id, 8, false))
				assert(effects.beam ~= nil, mutation.id .. " gets a beam")
				assert(
					effects.beam.palette == "mutation" and effects.beam.key == mutation.id,
					mutation.id .. " beam color"
				)
				assert(effects.hitStopSeconds == Feedback.HIT_STOP_SECONDS, mutation.id .. " hit-stop")
				assert(Feedback.HIT_STOP_SECONDS == 0.12, "the hit-stop is 0.12 s")
				assert(effects.cameraShake > 0, mutation.id .. " shakes the camera")
				assert(effects.card.multiplier == mutation.valueMultiplier, mutation.id .. " card shows its multiplier")
				assert(effects.card.weightKg == 8, mutation.id .. " card shows the weight")
			end
		end
		-- A rare species earns the effects without a mutation, in its rarity color.
		local rare = Feedback.effectsForCatch(catch("SunkenRelic", "Normal", 90, false))
		assert(
			rare.beam ~= nil and rare.beam.palette == "rarity" and rare.beam.key == "Rare",
			"Rare Normal: rarity beam"
		)
		assert(rare.hitStopSeconds == Feedback.HIT_STOP_SECONDS, "Rare Normal hit-stop")
		-- A mutation wins over the rarity for the beam color.
		local both = Feedback.effectsForCatch(catch("SunkenRelic", "Colossal", 90, false))
		assert(
			both.beam ~= nil and both.beam.palette == "mutation" and both.beam.key == "Colossal",
			"mutation color wins"
		)
		-- Uncommon Normal is not rare enough.
		local uncommon = Feedback.effectsForCatch(catch("NeonRay", "Normal", 30, false))
		assert(uncommon.beam == nil and uncommon.hitStopSeconds == 0, "Uncommon Normal has no beam")
	end,

	record_catch_shows_the_record_label = function()
		local record = Feedback.effectsForCatch(catch("LanternFish", "Normal", 17, true))
		assert(
			record.card.recordLabel == "¡NUEVO RÉCORD PERSONAL!",
			"the record label, got " .. tostring(record.card.recordLabel)
		)
		local notRecord = Feedback.effectsForCatch(catch("LanternFish", "Normal", 17, false))
		assert(notRecord.card.recordLabel == nil, "no label when it is not a record")
		-- A record does not turn a plain catch into a flashy one.
		assert(record.beam == nil and record.hitStopSeconds == 0, "a record alone adds the label, not the beam")
	end,

	an_unknown_species_or_mutation_gets_no_effects_and_does_not_throw = function()
		local unknown = Feedback.effectsForCatch(catch("Nessie", "Normal", 5, false))
		assert(unknown.beam == nil and unknown.hitStopSeconds == 0, "unknown species: no beam")
		local badMutation = Feedback.effectsForCatch(catch("LanternFish", "Plaid", 5, false))
		assert(badMutation.beam == nil, "unknown mutation: no beam")
		assert(Feedback.effectsForCatch({}) ~= nil, "garbage payload still returns a table")
		assert(Feedback.effectsForCatch({ fish = 5 }) ~= nil, "a non-table fish still returns a table")
	end,

	announcements_are_plain_capped_text = function()
		assert(
			Feedback.announcement({ text = "Ana caught a Void Dragon" }) == "Ana caught a Void Dragon",
			"plain text passes"
		)
		assert(Feedback.announcement({ text = "" }) == nil, "empty text is dropped")
		assert(Feedback.announcement({}) == nil and Feedback.announcement(5) == nil, "garbage is dropped")
		local long = Feedback.announcement({ text = string.rep("x", 1000) })
		assert(long ~= nil and #long <= Feedback.MAX_ANNOUNCEMENT_LENGTH, "long text is capped")
	end,

	audio_ids_are_placeholders_a_human_sets = function()
		for name, id in Feedback.audioIds do
			assert(type(id) == "string", name .. " is a string id")
			assert(id == "" or string.match(id, "^rbxassetid://%d+$") ~= nil, name .. " is empty or a real asset id")
		end
		assert(
			Feedback.audioIds.sonarBeep ~= nil and Feedback.audioIds.rareCatch ~= nil,
			"the sounds the controllers need are listed"
		)
	end,
}
