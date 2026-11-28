--!strict
local Rng = require("../src/shared/Rng")
local CreaturesConfig = require("../src/shared/Config/CreaturesConfig")

-- Lune has no Random: a seeded Park-Miller generator with the one method Rng needs (NextNumber() in [0, 1)).
local function seeded(seed: number)
	local state = seed
	return {
		NextNumber = function(_self: any): number
			state = (state * 16807) % 2147483647
			return (state - 1) / 2147483646
		end,
	}
end

local ROLLS = 20000

local function tally(
	zone: number,
	modifiers: any,
	seed: number,
	n: number?
): ({ [string]: number }, { [string]: number }, { any })
	local random = seeded(seed)
	local species: { [string]: number } = {}
	local mutations: { [string]: number } = {}
	local rolls = {}
	for _ = 1, n or ROLLS do
		local r = Rng.roll(zone, modifiers, random)
		species[r.speciesId] = (species[r.speciesId] or 0) + 1
		mutations[r.mutationId] = (mutations[r.mutationId] or 0) + 1
		table.insert(rolls, r)
	end
	return species, mutations, rolls
end

local function weightsById(list: { { id: string, weight: number } }): { [string]: number }
	local out = {}
	for _, entry in list do
		out[entry.id] = entry.weight
	end
	return out
end

local function share(counts: { [string]: number }, id: string, total: number): number
	return (counts[id] or 0) / total
end

return {
	only_rolls_species_of_the_zone = function()
		for zone = 1, 3 do
			local species = tally(zone, {}, 100 + zone, 4000)
			local seen = 0
			for id in species do
				local def = CreaturesConfig.byId[id]
				assert(def ~= nil, "rolled an unknown species " .. id)
				assert(def.zone == zone, id .. " belongs to zone " .. def.zone .. ", not " .. zone)
				seen += 1
			end
			local inZone = 0
			for _, s in CreaturesConfig.list do
				if s.zone == zone then
					inZone += 1
				end
			end
			assert(seen == inZone, "every species of zone " .. zone .. " can roll: saw " .. seen .. " of " .. inZone)
		end
	end,

	weight_stays_inside_the_species_range = function()
		for zone = 1, 3 do
			local _, _, rolls = tally(zone, { luck = 5, crimsonTide = true }, 7 + zone, 6000)
			for _, r in rolls do
				local def = CreaturesConfig.byId[r.speciesId]
				assert(
					r.kg >= def.minKg and r.kg <= def.maxKg,
					r.speciesId .. " rolled " .. r.kg .. " kg outside its range"
				)
				assert(r.kg == r.kg, "NaN weight")
			end
		end
	end,

	mutation_rates_match_64_22_10_4_over_many_rolls = function()
		local _, mutations = tally(1, {}, 42)
		local expected = { Normal = 0.64, Bioluminescent = 0.22, Corrupt = 0.10, Colossal = 0.04 }
		for id, p in expected do
			local rate = share(mutations, id, ROLLS)
			local tolerance = 4 * math.sqrt(p * (1 - p) / ROLLS) -- 4 standard deviations: the seed is fixed, so it is stable
			assert(
				math.abs(rate - p) < tolerance,
				string.format("%s rate %.4f, expected %.2f +/- %.4f", id, rate, p, tolerance)
			)
		end
	end,

	crimson_tide_multiplies_mutation_odds_by_2_5 = function()
		local base = weightsById(Rng.mutationWeights({}))
		local tide = weightsById(Rng.mutationWeights({ crimsonTide = true }))
		assert(
			base.Normal == 64 and base.Bioluminescent == 22 and base.Corrupt == 10 and base.Colossal == 4,
			"base weights"
		)
		assert(tide.Normal == 64, "Normal is not multiplied")
		assert(tide.Bioluminescent == 55 and tide.Corrupt == 25 and tide.Colossal == 10, "every other mutation is x2.5")
		local _, withTide = tally(1, { crimsonTide = true }, 42)
		local _, without = tally(1, {}, 42)
		local ratioTide = (withTide.Bioluminescent or 0) / (withTide.Normal or 1)
		local ratioBase = (without.Bioluminescent or 0) / (without.Normal or 1)
		local factor = ratioTide / ratioBase
		assert(
			factor > 2.5 * 0.92 and factor < 2.5 * 1.08,
			"sampled odds ratio grew by " .. factor .. ", expected about 2.5"
		)
		local nonNormalTide = 1 - share(withTide, "Normal", ROLLS)
		local nonNormalBase = 1 - share(without, "Normal", ROLLS)
		assert(nonNormalTide > nonNormalBase + 0.15, "mutations are clearly more common during the tide")
	end,

	luck_raises_rare_odds_without_changing_weight = function()
		local rare = { SunkenRelic = true } -- the zone 1 species with the highest rarity
		local noLuck, noLuckMut, noLuckRolls = tally(1, {}, 11)
		local lucky, luckyMut, luckyRolls = tally(1, { luck = 1.75 }, 11)
		local rareShare0 = share(noLuck, "SunkenRelic", ROLLS)
		local rareShare1 = share(lucky, "SunkenRelic", ROLLS)
		assert(
			rare.SunkenRelic and rareShare1 > rareShare0 + 0.08,
			string.format("rare share %.3f -> %.3f", rareShare0, rareShare1)
		)
		assert(
			share(lucky, "LanternFish", ROLLS) < share(noLuck, "LanternFish", ROLLS),
			"the common species gets rarer"
		)
		assert(share(luckyMut, "Colossal", ROLLS) > share(noLuckMut, "Colossal", ROLLS), "luck also helps mutations")
		assert(share(luckyMut, "Normal", ROLLS) < share(noLuckMut, "Normal", ROLLS), "and Normal shrinks")

		-- Weight is uniform inside the range and luck never moves it: the mean stays at the middle.
		local function meanKg(rolls: { any }, id: string): number
			local sum, n = 0, 0
			for _, r in rolls do
				if r.speciesId == id then
					sum += r.kg
					n += 1
				end
			end
			return sum / n
		end
		local def = CreaturesConfig.byId.LanternFish
		local middle = (def.minKg + def.maxKg) / 2
		assert(math.abs(meanKg(noLuckRolls, "LanternFish") - middle) < middle * 0.04, "mean weight without luck")
		assert(math.abs(meanKg(luckyRolls, "LanternFish") - middle) < middle * 0.04, "mean weight with luck")
		local w0 = weightsById(Rng.speciesWeights(1, {}))
		local w1 = weightsById(Rng.speciesWeights(1, { luck = 1.75 }))
		assert(
			w1.SunkenRelic / w1.LanternFish > w0.SunkenRelic / w0.LanternFish,
			"the odds ratio rare/common grows with luck"
		)
	end,

	event_only_species_roll_only_during_the_tide = function()
		local species = {
			{ id = "Plain", zone = 1, rarity = "Common", minKg = 1, maxKg = 2, baseValue = 1, difficulty = 1 },
			{
				id = "TideOnly",
				zone = 1,
				rarity = "Common",
				minKg = 3,
				maxKg = 4,
				baseValue = 1,
				difficulty = 1,
				eventOnly = true,
			},
		}
		local data = { species = species, mutations = require("../src/shared/Config/MutationsConfig").list }
		local random = seeded(5)
		for _ = 1, 500 do
			assert(
				Rng.rollFrom(data, 1, {}, random).speciesId == "Plain",
				"an event-only species never rolls without the tide"
			)
		end
		local seen = {}
		for _ = 1, 500 do
			seen[Rng.rollFrom(data, 1, { crimsonTide = true }, random).speciesId] = true
		end
		assert(seen.TideOnly and seen.Plain, "during the tide both can roll")
	end,

	luck_from_the_harpoon_the_totem_and_the_pass_stacks = function()
		assert(Rng.luck(1, false, false) == 0, "rusty harpoon, no bonus")
		assert(Rng.luck(2, false, false) == 0.25, "titanium harpoon +25 %")
		assert(Rng.luck(1, true, false) == 0.25, "totem +25 %")
		assert(Rng.luck(3, true, false) == 0.8, "harpoon and totem add: 0.55 + 0.25")
		assert(Rng.luck(1, false, true) == 1, "Luck x2 doubles the whole multiplier")
		assert(math.abs(Rng.luck(5, true, true) - 5) < 1e-9, "(1 + 1.75 + 0.25) * 2 - 1")
	end,

	bad_modifiers_are_clamped_and_a_bad_zone_is_refused = function()
		local random = seeded(9)
		for _, luck in { -5, 0 / 0, math.huge, -math.huge } do
			local r = Rng.roll(1, { luck = luck }, random)
			assert(CreaturesConfig.byId[r.speciesId] ~= nil, "a hostile luck value still gives a valid roll")
		end
		local w = weightsById(Rng.speciesWeights(1, { luck = -5 }))
		local base = weightsById(Rng.speciesWeights(1, {}))
		assert(w.SunkenRelic == base.SunkenRelic, "negative luck is treated as none")
		for _, zone in { 0, 4, 1.5, 0 / 0 } do
			assert(not pcall(Rng.roll, zone, {}, random), "zone " .. tostring(zone) .. " must be refused")
		end
	end,

	the_same_seed_rolls_the_same_fish = function()
		local _, _, a = tally(2, { luck = 0.5 }, 77, 200)
		local _, _, b = tally(2, { luck = 0.5 }, 77, 200)
		for i = 1, 200 do
			assert(
				a[i].speciesId == b[i].speciesId and a[i].kg == b[i].kg and a[i].mutationId == b[i].mutationId,
				"roll " .. i
			)
		end
	end,
}
