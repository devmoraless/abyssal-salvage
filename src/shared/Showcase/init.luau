--!strict
-- Pure rules of carrying a catch (spec.md, Status; GDD section 2.B): how big the carried model is, and which fish a
-- player may carry. ShowcaseService does the engine part (clone, scale, weld) and trusts only these two answers.
local MutationsConfig = require("./Config/MutationsConfig")

export type Fish = { id: string, speciesId: string, kg: number, mutationId: string, value: number, caughtAt: number }

local Showcase = {}

-- TO VALIDATE: the GDD asks for a logarithmic scale that keeps giants impressive without breaking physics, and gives
-- no numbers. scale = (BASE + PER_DECADE * log10(kg)) * the mutation's size multiplier, clamped to [MIN, MAX].
-- A 10 kg fish is 1.4x its model, a 1000 kg one 3.2x, and a Colossal Void Dragon hits the clamp.
Showcase.BASE_SCALE = 0.5
Showcase.SCALE_PER_DECADE = 0.9
Showcase.MIN_SCALE = 0.5
Showcase.MAX_SCALE = 6

-- A catch id is a GUID; anything much longer is not one, and is refused before any lookup.
local MAX_ID_LENGTH = 64

Showcase.RATE_LIMITS = {
	CarryCatch = { calls = 6, window = 10 },
} :: { [string]: { calls: number, window: number } }

-- The scale of the carried model for a catch of `kg` with `mutationId`. A weight that is not a positive finite number
-- gets the smallest scale, so a hostile value can neither crash the server nor inflate a model.
function Showcase.scale(kg: number, mutationId: string): number
	if type(kg) ~= "number" or kg ~= kg or kg <= 0 or kg == math.huge then
		return Showcase.MIN_SCALE
	end
	local mutation = MutationsConfig.byId[mutationId]
	local sizeMultiplier = if mutation then mutation.sizeMultiplier else 1
	local scale = (Showcase.BASE_SCALE + Showcase.SCALE_PER_DECADE * math.log10(kg)) * sizeMultiplier
	return math.clamp(scale, Showcase.MIN_SCALE, Showcase.MAX_SCALE)
end

-- Can this player carry `fishId`? Only a fish in their own inventory. nil means "stop carrying" and is always fine.
-- Returns (true, fish) to carry it, (true, nil) to stop, or (false, reason): "invalid_id" or "not_in_inventory".
function Showcase.canCarry(profile: { inventory: { Fish } }, fishId: any): (boolean, any)
	if fishId == nil then
		return true, nil
	end
	if type(fishId) ~= "string" or fishId == "" or #fishId > MAX_ID_LENGTH then
		return false, "invalid_id"
	end
	for _, fish in profile.inventory do
		if fish.id == fishId then
			return true, fish
		end
	end
	return false, "not_in_inventory"
end

return Showcase
