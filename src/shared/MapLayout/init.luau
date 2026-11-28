--!strict
-- The map as data (GDD section 4 names, exact). Plain numbers only: no Vector3, CFrame or Color3, so Lune can test it
-- and MapService (src/server/Services/MapService.luau) builds Workspace/Map from it at server start. Studs.
--
--   Every item is { center = { x, y, z }, size = { x, y, z } }, an axis-aligned box.
--   The rig deck is a platform just above the water; a long dock runs out from it toward the deeper zones; the three
--   fishing zones are invisible belts in the water, each deeper than the last and one cast (65 studs) from the deck or
--   the dock. Zones are separated by a gap so a cast point is never in two of them.
export type Vec = { x: number, y: number, z: number }
export type Box = { center: Vec, size: Vec }
export type Zone = { name: string, tier: number, center: Vec, size: Vec }
export type Pedestal = { name: string, center: Vec, size: Vec }
export type Piece = { kind: string, label: string, center: Vec, size: Vec }

local function v(x: number, y: number, z: number): Vec
	return { x = x, y = y, z = z }
end

local function round2(n: number): number
	return math.floor(n * 100 + 0.5) / 100
end

local SEA_LEVEL = -2
local DECK_TOP = 2 -- the deck is 4 studs thick, centred on y = 0
local PEDESTAL_RING_RADIUS = 36
local PEDESTAL_SIZE = v(5, 3, 5)

-- Pedestal_1 .. Pedestal_12 on a ring around the middle of the deck, resting on its surface.
local pedestals: { Pedestal } = {}
for i = 1, 12 do
	local angle = (i - 1) * (2 * math.pi / 12)
	pedestals[i] = {
		name = "Pedestal_" .. i,
		center = v(
			round2(math.cos(angle) * PEDESTAL_RING_RADIUS),
			DECK_TOP + PEDESTAL_SIZE.y / 2,
			round2(math.sin(angle) * PEDESTAL_RING_RADIUS)
		),
		size = PEDESTAL_SIZE,
	}
end

local MapLayout = {
	seaLevel = SEA_LEVEL,
	deckTop = DECK_TOP,

	-- Terrain water: its top face is the sea level, and it reaches past the deck and under every zone.
	ocean = { center = v(0, -42, -200), size = v(1000, 80, 1000) } :: Box,

	rig = {
		deck = { center = v(0, 0, 0), size = v(100, 4, 100) } :: Box,
		spawn = { center = v(0, 2.5, 8), size = v(8, 1, 8) } :: Box,
		-- Names exactly as in GDD section 4. kind tells the builder what to make.
		pieces = {
			SellNPC = { kind = "npc", label = "Sell", center = v(-18, 5, -14), size = v(3, 6, 3) },
			UpgradeNPC = { kind = "npc", label = "Upgrade", center = v(18, 5, -14), size = v(3, 6, 3) },
			GhostMerchantSpawn = { kind = "marker", label = "", center = v(0, 2.1, -30), size = v(4, 0.2, 4) },
			GlobalTotem = { kind = "totem", label = "Activate", center = v(0, 8, 22), size = v(4, 12, 4) },
			ServerLeaderboard = { kind = "board", label = "", center = v(0, 10, 44), size = v(16, 9, 1) },
		} :: { [string]: Piece },
	},

	-- A pier from the deck toward the deep zones: players walk out to reach the Twilight and Abyss belts.
	docks = {
		{ name = "Dock_1", center = v(0, 0, -150), size = v(12, 2, 200) },
	} :: { { name: string, center: Vec, size: Vec } },

	pedestals = pedestals,

	-- Invisible, CanCollide off, CanQuery on, with the DepthTier attribute (1 Reef, 2 Twilight, 3 Abyss). Tops at y = 0
	-- so the water surface (y = -2) is inside them: that is where a cast lands.
	zones = {
		-- The Reef is the sea AROUND the platform: from the 4 stud strip before the Twilight belt (z = -160) to well behind
		-- the deck (z = 120), 300 wide. A cast reaches 65 studs, so this covers the water beside and behind the platform
		-- and both sides of the dock. It used to start 10 studs off the deck edge, which left the water that looks the most
		-- fishable in no zone at all (the server refuses a cast there without a word).
		{ name = "Arrecife", tier = 1, center = v(0, -31, -20), size = v(300, 62, 280) },
		{ name = "ZonaCrepuscular", tier = 2, center = v(0, -31, -214), size = v(300, 62, 100) },
		{ name = "Abismo", tier = 3, center = v(0, -31, -318), size = v(300, 62, 100) },
	} :: { Zone },
}

return MapLayout
