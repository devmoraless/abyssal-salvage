--!strict
-- Thin glue over the pure src/shared/Rng: it owns the server's Random and turns "who is fishing and what is active"
-- into the modifiers Rng needs. The client never rolls: FishingService calls this when an extraction succeeds.
--
-- The caller decides the context, so this service needs no other service:
--   RNGService.roll(zone, { harpoonLevel = profile.harpoonLevel, totem = ..., doubleLuck = ..., crimsonTide = ... })
-- Crimson Tide and Totem state come from EventService and the pass from MonetizationService (their own tasks).
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rng = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Rng"))

export type Context = {
	harpoonLevel: number,
	totem: boolean?,
	doubleLuck: boolean?,
	crimsonTide: boolean?,
}

local RNGService = {}

-- One generator for the whole server, seeded by the engine: nothing a client sends can influence it.
local random = Random.new()

function RNGService.roll(zone: number, context: Context): Rng.Roll
	local luck = Rng.luck(context.harpoonLevel, context.totem == true, context.doubleLuck == true)
	return Rng.roll(zone, { luck = luck, crimsonTide = context.crimsonTide == true }, random)
end

return RNGService
