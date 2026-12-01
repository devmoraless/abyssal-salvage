--!strict
local roblox = require("@lune/roblox")
local Showcase = require("../src/shared/Showcase")
local CreaturesConfig = require("../src/shared/Config/CreaturesConfig")
local MutationsConfig = require("../src/shared/Config/MutationsConfig")
local Remotes = require("../src/shared/Remotes")

local function fish(id: string, speciesId: string, kg: number, mutationId: string): any
	return { id = id, speciesId = speciesId, kg = kg, mutationId = mutationId, value = 10, caughtAt = 1 }
end

local function near(a: number, b: number, tolerance: number?): boolean
	return math.abs(a - b) <= (tolerance or 1e-9)
end

return {
	scale_grows_logarithmically_with_weight = function()
		local previous = Showcase.scale(10, "Normal")
		for _, kg in { 20, 50, 100, 500, 1000, 2000 } do
			local current = Showcase.scale(kg, "Normal")
			assert(current > previous, "a heavier fish is bigger: " .. kg .. " kg")
			previous = current
		end
		-- Logarithmic: every doubling adds the same amount, wherever you start (a linear curve would not).
		local doubleLow = Showcase.scale(20, "Normal") - Showcase.scale(10, "Normal")
		local doubleHigh = Showcase.scale(400, "Normal") - Showcase.scale(200, "Normal")
		assert(near(doubleLow, doubleHigh), "doubling adds a constant: " .. doubleLow .. " vs " .. doubleHigh)
		-- And so does every tenfold step.
		local decadeLow = Showcase.scale(100, "Normal") - Showcase.scale(10, "Normal")
		local decadeHigh = Showcase.scale(1000, "Normal") - Showcase.scale(100, "Normal")
		assert(near(decadeLow, decadeHigh), "x10 adds a constant: " .. decadeLow .. " vs " .. decadeHigh)
		-- It must not blow up: 650 times heavier is nowhere near 650 times bigger.
		assert(
			Showcase.scale(6500, "Normal") < Showcase.scale(10, "Normal") * 4,
			"the heaviest Normal fish stays under 4x a 10 kg one"
		)
		assert(Showcase.scale(10, "Normal") > 0, "positive")
	end,

	colossal_scales_more_than_normal = function()
		for _, kg in { 5, 10, 25 } do
			local normal = Showcase.scale(kg, "Normal")
			local bio = Showcase.scale(kg, "Bioluminescent")
			local corrupt = Showcase.scale(kg, "Corrupt")
			local colossal = Showcase.scale(kg, "Colossal")
			assert(
				normal < bio and bio < corrupt and corrupt < colossal,
				"the rarer the mutation, the bigger, at " .. kg .. " kg"
			)
			-- Below the clamp the mutation multiplies the scale by exactly its size multiplier from MutationsConfig.
			assert(
				near(colossal / normal, MutationsConfig.byId.Colossal.sizeMultiplier, 1e-9),
				"Colossal is x2.10 at " .. kg .. " kg"
			)
			assert(near(corrupt / normal, MutationsConfig.byId.Corrupt.sizeMultiplier, 1e-9), "Corrupt is x1.35")
		end
		assert(
			Showcase.scale(10, "NotAMutation") == Showcase.scale(10, "Normal"),
			"an unknown mutation counts as Normal"
		)
	end,

	scale_is_clamped_for_the_heaviest_dragon = function()
		local dragon = CreaturesConfig.byId.VoidDragon
		local biggest = Showcase.scale(dragon.maxKg, "Colossal")
		assert(biggest <= Showcase.MAX_SCALE, "the largest dragon is clamped: " .. biggest)
		assert(biggest == Showcase.MAX_SCALE, "and a Colossal Void Dragon at its maximum weight reaches the clamp")
		assert(Showcase.scale(1e12, "Colossal") == Showcase.MAX_SCALE, "an absurd weight cannot go past the clamp")
		assert(Showcase.scale(0.001, "Normal") == Showcase.MIN_SCALE, "a tiny weight cannot vanish")
		for _, bad in { 0, -5, 0 / 0, math.huge, -math.huge } do
			local s = Showcase.scale(bad, "Normal")
			assert(
				s >= Showcase.MIN_SCALE and s <= Showcase.MAX_SCALE,
				"a hostile weight " .. tostring(bad) .. " still gives a safe scale"
			)
		end
		-- Every real catch lands inside the allowed band.
		for _, species in CreaturesConfig.list do
			for _, mutation in MutationsConfig.list do
				for _, kg in { species.minKg, species.maxKg } do
					local s = Showcase.scale(kg, mutation.id)
					assert(
						s >= Showcase.MIN_SCALE and s <= Showcase.MAX_SCALE,
						species.id .. " " .. mutation.id .. " out of band"
					)
				end
			end
		end
	end,

	cannot_carry_a_fish_not_in_inventory = function()
		local profile: any =
			{ inventory = { fish("a", "NeonRay", 20, "Normal"), fish("b", "LanternFish", 5, "Corrupt") } }
		local ok, found = Showcase.canCarry(profile, "b")
		assert(
			ok == true and found.id == "b" and found.speciesId == "LanternFish",
			"a fish in the inventory can be carried"
		)
		local no, reason = Showcase.canCarry(profile, "zzz")
		assert(no == false and reason == "not_in_inventory", "a fish that is not there cannot: " .. tostring(reason))
		for _, bad in { 5, true, {}, "" } do
			local refused, why = Showcase.canCarry(profile, bad :: any)
			assert(refused == false and why == "invalid_id", "an id of type " .. type(bad) .. " is refused")
		end
		local longId = string.rep("x", 200)
		local huge, hugeWhy = Showcase.canCarry(profile, longId)
		assert(huge == false and hugeWhy == "invalid_id", "an absurdly long id is refused before any lookup")
		local stop, nothing = Showcase.canCarry(profile, nil)
		assert(stop == true and nothing == nil, "nil means: stop carrying")
		local empty: any = { inventory = {} }
		assert(select(1, Showcase.canCarry(empty, "a")) == false, "an empty inventory carries nothing")
		-- Someone else's fish id is just an unknown id for this player.
		local other: any = { inventory = { fish("other-player-fish", "VoidDragon", 5000, "Colossal") } }
		assert(
			select(1, Showcase.canCarry(profile, "other-player-fish")) == false,
			"another player's fish is not yours"
		)
		assert(select(1, Showcase.canCarry(other, "other-player-fish")) == true)
	end,

	the_carry_remote_is_declared_and_rate_limited = function()
		assert(
			Remotes.events.CarryCatch == "CarryCatch" and Remotes.direction.CarryCatch == "C2S",
			"CarryCatch is a client-to-server remote"
		)
		local budget = Showcase.RATE_LIMITS.CarryCatch
		assert(budget ~= nil and budget.calls > 0 and budget.window > 0, "CarryCatch needs a budget")
	end,

	keep_refuses_seats_spawns_and_trusses = function()
		-- These are BaseParts, so a "BasePart is fine" rule keeps them. An engine test on 2026-11-28 showed a Seat
		-- surviving a carried model's sanitizer for exactly that reason.
		for _, className in { "Seat", "VehicleSeat", "SpawnLocation", "TrussPart" } do
			local instance = roblox.Instance.new(className)
			assert(instance:IsA("BasePart"), className .. " is a BasePart: that is why it needs its own rule")
			assert(Showcase.keep(instance) == false, className .. " must not be kept on a carried model")
		end
	end,

	keep_refuses_scripts_forces_humanoids_and_prompts = function()
		for _, className in
			{
				"Script",
				"LocalScript",
				"ModuleScript",
				"BodyVelocity",
				"BodyPosition",
				"VectorForce",
				"LinearVelocity",
				"AlignPosition",
				"Humanoid",
				"ClickDetector",
				"ProximityPrompt",
				"Weld",
				"WeldConstraint",
				"Tool",
				"Accessory",
				"Actor",
				"Sound",
			}
		do
			local instance = roblox.Instance.new(className)
			assert(Showcase.keep(instance) == false, className .. " must not be kept on a carried model")
		end
	end,

	keep_keeps_what_a_creature_needs = function()
		for _, className in
			{
				"Model",
				"Folder",
				"Part",
				"MeshPart",
				"WedgePart",
				"Attachment",
				"SpecialMesh",
				"Decal",
				"Texture",
				"BillboardGui",
				"TextLabel",
				"UICorner",
				"ParticleEmitter",
				"PointLight",
				"Highlight",
				"Beam",
				"Trail",
				"StringValue",
			}
		do
			local instance = roblox.Instance.new(className)
			assert(Showcase.keep(instance) == true, className .. " is part of a creature and must be kept")
		end
		-- The placeholder of src/shared/Assets: a Part with a HoldPoint and a name tag.
		local part = roblox.Instance.new("Part")
		local hold = roblox.Instance.new("Attachment")
		hold.Name = "HoldPoint"
		hold.Parent = part
		local gui = roblox.Instance.new("BillboardGui")
		gui.Parent = part
		local label = roblox.Instance.new("TextLabel")
		label.Parent = gui
		for _, descendant in part:GetDescendants() do
			assert(Showcase.keep(descendant) == true, descendant.ClassName .. " of the placeholder must be kept")
		end
	end,

	-- AS-025 plugged the generated meshes in, and the first load of a mesh yields inside Assets.creature: while one
	-- attach waits, another can start (two CarryCatch inside the rate limit, or a respawn and a CarryCatch). Each attach
	-- takes a ticket before it yields and keeps its model only if the ticket is still the latest afterwards; otherwise
	-- two models would be welded to one character and the first could never be removed.
	a_carry_that_waited_is_dropped_if_a_newer_one_started_or_it_was_cancelled = function()
		local tickets = Showcase.newTickets()
		local ana, beto = {}, {}

		local first = tickets.take(ana)
		assert(tickets.isCurrent(ana, first) == true, "the only attach in flight is the current one")
		local second = tickets.take(ana)
		assert(second ~= first, "every ticket is new")
		assert(tickets.isCurrent(ana, first) == false, "the older attach must discard its model when it wakes")
		assert(tickets.isCurrent(ana, second) == true, "the newer one keeps its model")

		-- Players do not affect each other.
		local other = tickets.take(beto)
		assert(tickets.isCurrent(ana, second) == true and tickets.isCurrent(beto, other) == true, "independent keys")

		-- Stopping (selling the fish, dropping it) cancels what is still in flight.
		tickets.cancel(ana)
		assert(tickets.isCurrent(ana, second) == false, "a cancelled attach is stale")
		assert(tickets.isCurrent(beto, other) == true, "and only for that player")

		-- A player who left is forgotten, and an old ticket of theirs is never current again, even for a new session.
		local leaving = tickets.take(ana)
		tickets.forget(ana)
		assert(tickets.isCurrent(ana, leaving) == false, "a forgotten player has no current ticket")
		local back = tickets.take(ana)
		assert(
			back ~= leaving and tickets.isCurrent(ana, leaving) == false,
			"the old ticket stays stale after a new one"
		)
		-- A key that was never seen has no current ticket.
		assert(tickets.isCurrent({}, 1) == false, "unknown key")
	end,
}
