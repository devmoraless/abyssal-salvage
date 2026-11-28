--!strict
-- GDD section 3.B. Owner: the contracts task. Numbers are exact; a change here is a balance change (own PR).
-- zone: 1 Reef, 2 Twilight, 3 Abyss. Weights in kg. baseValue in coins. difficulty scales the minigame.
export type Rarity = "Common" | "Uncommon" | "Rare" | "Epic" | "Mythic" | "Singularity"
export type Species = {
	id: string,
	name: string,
	zone: number,
	rarity: Rarity,
	minKg: number,
	maxKg: number,
	baseValue: number,
	difficulty: number,
}

local list: { Species } = {
	{
		id = "LanternFish",
		name = "Abyssal Lanternfish",
		zone = 1,
		rarity = "Common",
		minKg = 2.5,
		maxKg = 18.0,
		baseValue = 22,
		difficulty = 0.85,
	},
	{
		id = "NeonRay",
		name = "Neon Manta Ray",
		zone = 1,
		rarity = "Uncommon",
		minKg = 16.0,
		maxKg = 68.0,
		baseValue = 55,
		difficulty = 1.05,
	},
	{
		id = "SunkenRelic",
		name = "Sunken Relic",
		zone = 1,
		rarity = "Rare",
		minKg = 45.0,
		maxKg = 160.0,
		baseValue = 130,
		difficulty = 1.25,
	},
	{
		id = "AstralJelly",
		name = "Astral Jellyfish",
		zone = 2,
		rarity = "Uncommon",
		minKg = 35.0,
		maxKg = 140.0,
		baseValue = 115,
		difficulty = 1.20,
	},
	{
		id = "SpectralSquid",
		name = "Spectral Squid",
		zone = 2,
		rarity = "Rare",
		minKg = 90.0,
		maxKg = 360.0,
		baseValue = 260,
		difficulty = 1.45,
	},
	{
		id = "ReactorCore",
		name = "Ancient Reactor Core",
		zone = 2,
		rarity = "Epic",
		minKg = 180.0,
		maxKg = 580.0,
		baseValue = 520,
		difficulty = 1.65,
	},
	{
		id = "CrystalLeviathan",
		name = "Crystal Leviathan",
		zone = 3,
		rarity = "Epic",
		minKg = 450.0,
		maxKg = 1450.0,
		baseValue = 900,
		difficulty = 1.75,
	},
	{
		id = "ChronosAnomaly",
		name = "Chronos Anomaly",
		zone = 3,
		rarity = "Mythic",
		minKg = 900.0,
		maxKg = 2900.0,
		baseValue = 1850,
		difficulty = 2.00,
	},
	{
		id = "VoidDragon",
		name = "Void Dragon",
		zone = 3,
		rarity = "Singularity",
		minKg = 1600.0,
		maxKg = 6500.0,
		baseValue = 4200,
		difficulty = 2.25,
	},
}

local byId: { [string]: Species } = {}
for _, species in list do
	byId[species.id] = species
end

return { list = list, byId = byId }
