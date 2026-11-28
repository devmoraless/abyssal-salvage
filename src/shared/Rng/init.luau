--!strict
-- Server-side roll of a catch: species, weight and mutation (spec.md, RNG). Pure: the random source is passed in, so
-- Lune tests it with a seeded generator and the server passes Random.new(). The client never rolls anything.
--
--   Species:   from the zone's table, weighted by rarity; luck pushes the weight toward rarer ones.
--   Weight:    uniform inside the species range, to 0.01 kg; luck never changes it.
--   Mutation:  weights 64/22/10/4 from MutationsConfig; Crimson Tide multiplies every non-Normal one by 2.5;
--              luck nudges the rarer mutations up.
local CreaturesConfig = require("./Config/CreaturesConfig")
local MutationsConfig = require("./Config/MutationsConfig")
local EquipmentConfig = require("./Config/EquipmentConfig")
local EventsConfig = require("./Config/EventsConfig")

export type Modifiers = { luck: number?, crimsonTide: boolean? }
export type Roll = { speciesId: string, kg: number, mutationId: string }
-- Anything with NextNumber() returning a number in [0, 1): Roblox's Random, or a seeded fake in tests.
export type RandomLike = { NextNumber: (self: any) -> number }
export type Weight = { id: string, weight: number }
export type Data = { species: { any }, mutations: { any } }

local Rng = {}

-- TO VALIDATE: the GDD gives rarities but not how often each one spawns. Relative weights inside a zone.
Rng.RARITY_WEIGHT = {
	Common = 50,
	Uncommon = 28,
	Rare = 14,
	Epic = 6,
	Mythic = 1.8,
	Singularity = 0.2,
} :: { [string]: number }

-- Order of the rarity ladder: the position is how strongly luck favors it.
local RARITY_RANK =
	{ Common = 0, Uncommon = 1, Rare = 2, Epic = 3, Mythic = 4, Singularity = 5 } :: { [string]: number }

-- TO VALIDATE: how much luck helps. A species of rank r gets weight * (1 + luck * r). A mutation of rank r (Normal 0,
-- Bioluminescent 1, Corrupt 2, Colossal 3) gets weight * (1 + luck * MUTATION_LUCK_SCALE * r).
local MUTATION_LUCK_SCALE = 0.25
-- Luck is clamped so a bad caller cannot turn every roll into the rarest species.
Rng.MAX_LUCK = 20

local function sanitizeLuck(luck: number?): number
	if type(luck) ~= "number" or luck ~= luck or luck < 0 then
		return 0 -- NaN and negative luck count as none
	end
	return math.min(luck, Rng.MAX_LUCK)
end

local function speciesWeightsFrom(species: { any }, zone: number, modifiers: Modifiers?): { Weight }
	local luck = sanitizeLuck(modifiers and modifiers.luck)
	local tide = modifiers ~= nil and modifiers.crimsonTide == true
	local weights: { Weight } = {}
	for _, s in species do
		-- eventOnly is an optional flag on a species (none in the GDD yet): it can roll only during Crimson Tide.
		if s.zone == zone and (tide or s.eventOnly ~= true) then
			local base = Rng.RARITY_WEIGHT[s.rarity] or 1
			local rank = RARITY_RANK[s.rarity] or 0
			table.insert(weights, { id = s.id, weight = base * (1 + luck * rank) })
		end
	end
	return weights
end

local function mutationWeightsFrom(mutations: { any }, modifiers: Modifiers?): { Weight }
	local luck = sanitizeLuck(modifiers and modifiers.luck)
	local tide = modifiers ~= nil and modifiers.crimsonTide == true
	local weights: { Weight } = {}
	for index, m in mutations do
		local weight = m.weight
		if m.id ~= "Normal" then
			if tide then
				weight *= EventsConfig.crimsonTide.mutationChanceMultiplier
			end
			weight *= 1 + luck * MUTATION_LUCK_SCALE * (index - 1)
		end
		table.insert(weights, { id = m.id, weight = weight })
	end
	return weights
end

function Rng.speciesWeights(zone: number, modifiers: Modifiers?): { Weight }
	return speciesWeightsFrom(CreaturesConfig.list, zone, modifiers)
end

function Rng.mutationWeights(modifiers: Modifiers?): { Weight }
	return mutationWeightsFrom(MutationsConfig.list, modifiers)
end

-- Total luck from its sources, as a fraction (0.25 = +25 %): the harpoon and the Global Totem add up, and the
-- Double Luck pass doubles the whole multiplier.
function Rng.luck(harpoonLevel: number, totemActive: boolean, doubleLuck: boolean): number
	local harpoons = EquipmentConfig.harpoons
	local level = if type(harpoonLevel) == "number" and harpoonLevel == harpoonLevel then harpoonLevel else 1
	local harpoon = harpoons[math.clamp(math.floor(level), 1, #harpoons)]
	local base = harpoon.luckBonus + (if totemActive then EventsConfig.totem.luckBonus else 0)
	if doubleLuck then
		return (1 + base) * 2 - 1
	end
	return base
end

local function pick(weights: { Weight }, random: RandomLike): string
	local total = 0
	for _, entry in weights do
		total += entry.weight
	end
	local target = random:NextNumber() * total
	local running = 0
	for _, entry in weights do
		running += entry.weight
		if target < running then
			return entry.id
		end
	end
	return weights[#weights].id -- float rounding at the very top of the range
end

-- Roll from explicit data (the configs in production; a fake list in tests).
function Rng.rollFrom(data: Data, zone: number, modifiers: Modifiers?, random: RandomLike): Roll
	local weights = speciesWeightsFrom(data.species, zone, modifiers)
	if #weights == 0 then
		error(string.format("Rng.roll: no species for zone %s", tostring(zone)))
	end
	local speciesId = pick(weights, random)
	local species
	for _, s in data.species do
		if s.id == speciesId then
			species = s
			break
		end
	end
	local raw = species.minKg + random:NextNumber() * (species.maxKg - species.minKg)
	local kg = math.clamp(math.floor(raw * 100 + 0.5) / 100, species.minKg, species.maxKg)
	local mutationId = pick(mutationWeightsFrom(data.mutations, modifiers), random)
	return { speciesId = speciesId, kg = kg, mutationId = mutationId }
end

function Rng.roll(zone: number, modifiers: Modifiers?, random: RandomLike): Roll
	return Rng.rollFrom({ species = CreaturesConfig.list, mutations = MutationsConfig.list }, zone, modifiers, random)
end

return Rng
