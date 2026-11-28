--!strict
-- GDD section 2.E. Every ID is 0 on purpose: only a human creates and prices Game Passes and Developer Products on
-- the Creator Hub and pastes the real IDs here (see the Human-only actions in CLAUDE.md). A 0 means "not for sale yet":
-- code must treat it as unavailable and never call MarketplaceService with it.
local gamePasses: { [string]: number } = {
	DoubleLuck = 0, -- Luck x2, permanent
	InfiniteStorage = 0, -- unlimited backpack
	AnomalyRadar = 0, -- shows rarity in the water before the hook
	VIPBoat = 0, -- high-speed VIP boat
}

local products: { [string]: number } = {
	GlobalTotemBoost = 0, -- activate the Global Sonar Totem
	SummonCrimsonTide = 0, -- summon the Crimson Tide
	AbyssalBaitPack = 0, -- abyssal bait pack
}

return { gamePasses = gamePasses, products = products }
