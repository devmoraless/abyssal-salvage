--!strict
-- GDD section 3.C. weight: relative chance, they sum to 100. valueMultiplier scales the price; sizeMultiplier scales
-- weight and model. The Highlight colors live in Theme.mutation.<Id> (the design lint allows colors only there).
export type Mutation = {
	id: string,
	name: string,
	weight: number,
	valueMultiplier: number,
	sizeMultiplier: number,
}

local list: { Mutation } = {
	{ id = "Normal", name = "Normal", weight = 64, valueMultiplier = 1.0, sizeMultiplier = 1.00 },
	{ id = "Bioluminescent", name = "Bioluminescent", weight = 22, valueMultiplier = 1.8, sizeMultiplier = 1.15 },
	{ id = "Corrupt", name = "Corrupt", weight = 10, valueMultiplier = 3.0, sizeMultiplier = 1.35 },
	{ id = "Colossal", name = "Colossal", weight = 4, valueMultiplier = 5.0, sizeMultiplier = 2.10 },
}

local byId: { [string]: Mutation } = {}
for _, mutation in list do
	byId[mutation.id] = mutation
end

return { list = list, byId = byId }
