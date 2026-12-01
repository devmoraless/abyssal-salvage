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

-- What a carried model may contain. A creature model needs parts, attachments, meshes, decals and a name tag; nothing
-- else belongs on a player. Anything a content mistake could add (a Script that would run in Workspace, a LocalScript
-- that would run on the carrier's client, a force that pushes the carrier, a Humanoid, a ClickDetector, a prompt) is
-- refused. Existing welds are refused too: the model is welded again, and a stray weld could pull it toward parts
-- outside it.
local ALLOWED_CLASSES = {
	"Model",
	"Folder",
	"BasePart",
	"Attachment",
	"DataModelMesh",
	"Decal",
	"Texture",
	"SurfaceAppearance",
	"BillboardGui",
	"GuiObject",
	"UIBase",
	"ParticleEmitter",
	"Light",
	"Highlight",
	"Beam",
	"Trail",
	"ValueBase",
}

-- These ARE BaseParts or Models, so the allow list alone would keep them. They carry behavior: a Seat seats whoever
-- touches it, a SpawnLocation becomes a place players spawn at, a TrussPart is climbable, a Tool or an Accessory is
-- something a character equips (both are Models), and an Actor runs scripts in parallel. An engine test on 2026-11-28
-- showed a Seat surviving the sanitizer for exactly this reason.
local DENIED_CLASSES = {
	"Seat",
	"VehicleSeat",
	"SpawnLocation",
	"TrussPart",
	"Terrain",
	"BackpackItem", -- Tool and HopperBin
	"Accoutrement", -- Accessory and Hat
	"Actor",
}

-- A ticket counter per key (a player) for work that can yield. Taking a ticket before the yield and asking `isCurrent`
-- after it tells the work whether it is still wanted: a newer `take` for the same key, a `cancel` (stop carrying) or a
-- `forget` (the player left) makes every older ticket stale, so a stale carry destroys its model instead of welding a second
-- one to the character. Tickets only grow, so an old one never becomes current again, even for a returning player.
function Showcase.newTickets()
	local latest: { [any]: number } = {}
	local issued = 0
	local self = {}

	-- A new ticket for `key`; every older one of that key is stale from now on.
	function self.take(key: any): number
		issued += 1
		latest[key] = issued
		return issued
	end

	function self.isCurrent(key: any, ticket: number): boolean
		return latest[key] == ticket
	end

	-- Whatever is in flight for `key` is no longer wanted.
	function self.cancel(key: any)
		issued += 1
		latest[key] = issued
	end

	-- The key is gone (the player left): nothing in flight is wanted and nothing is kept.
	function self.forget(key: any)
		latest[key] = nil
	end

	return self
end

-- True when `instance` may stay on a carried model. The denied classes win over the allowed ones.
function Showcase.keep(instance: any): boolean
	for _, className in DENIED_CLASSES do
		if instance:IsA(className) then
			return false
		end
	end
	for _, className in ALLOWED_CLASSES do
		if instance:IsA(className) then
			return true
		end
	end
	return false
end

return Showcase
