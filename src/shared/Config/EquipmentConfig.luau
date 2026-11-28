--!strict
-- GDD section 3.A. luckBonus and viewerBonus are fractions (0.25 = +25 %). cost in coins.
-- unlocksZone: the zone number (1 Reef, 2 Twilight, 3 Abyss) a harpoon opens; nil when it opens none.
export type Harpoon = {
	level: number,
	id: string,
	name: string,
	luckBonus: number,
	viewerBonus: number,
	cost: number,
	unlocksZone: number?,
}

local harpoons: { Harpoon } = {
	{
		level = 1,
		id = "RustyHarpoon",
		name = "Rusty Harpoon",
		luckBonus = 0,
		viewerBonus = 0,
		cost = 0,
		unlocksZone = 1,
	},
	{
		level = 2,
		id = "TitaniumHarpoon",
		name = "Titanium Harpoon",
		luckBonus = 0.25,
		viewerBonus = 0.04,
		cost = 120,
		unlocksZone = 2,
	},
	{
		level = 3,
		id = "BioluminescentHarpoon",
		name = "Bioluminescent Harpoon",
		luckBonus = 0.55,
		viewerBonus = 0.08,
		cost = 350,
		unlocksZone = nil,
	},
	{
		level = 4,
		id = "QuantumHarpoon",
		name = "Quantum Harpoon",
		luckBonus = 1.0,
		viewerBonus = 0.12,
		cost = 900,
		unlocksZone = 3,
	},
	{
		level = 5,
		id = "VoidHarpoon",
		name = "Void Harpoon",
		luckBonus = 1.75,
		viewerBonus = 0.16,
		cost = 2400,
		unlocksZone = nil,
	},
}

return { harpoons = harpoons }
