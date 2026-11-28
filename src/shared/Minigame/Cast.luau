--!strict
-- What the client can know about a cast before it sends it (the server still decides; this only saves the player a wait).
-- Pure: it reads MapLayout, the same data MapService builds the FishingZones from, so it agrees with the server's zone
-- rule (FishingService.zoneTierAt: the highest DepthTier among the zones whose box contains the point).
local Cast = {}

-- The cast raycast must skip this folder under Workspace.Map. The zones are invisible Parts with CanQuery on (GDD
-- section 4) and their top face sits above the sea, so a ray reaches them before the water and never sees the water
-- inside a zone.
Cast.IGNORE_FOLDER = "FishingZones"

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- The DepthTier of the fishing zone that contains `point` (a Vector3, or anything with X, Y and Z), or nil when it is in none.
function Cast.zoneTier(layout: any, point: any): number?
	local kind = type(point)
	if kind ~= "table" and kind ~= "userdata" and kind ~= "vector" then
		return nil
	end
	local ok, x, y, z = pcall(function()
		return point.X, point.Y, point.Z
	end)
	if not ok or not isFinite(x) or not isFinite(y) or not isFinite(z) then
		return nil
	end
	local best: number? = nil
	for _, zone in layout.zones do
		local c, s = zone.center, zone.size
		if math.abs(x - c.x) <= s.x / 2 and math.abs(y - c.y) <= s.y / 2 and math.abs(z - c.z) <= s.z / 2 then
			if best == nil or zone.tier > best then
				best = zone.tier
			end
		end
	end
	return best
end

-- The lowest harpoon level that opens a fishing zone of `tier` (EquipmentConfig.unlocksZone), or nil when none does.
-- The server refuses a cast into a locked zone without a word; this lets the client say which harpoon the player needs.
function Cast.unlockLevel(equipment: any, tier: number): number?
	for _, harpoon in equipment.harpoons do
		if harpoon.unlocksZone == tier then
			return harpoon.level
		end
	end
	return nil
end

-- The layout's name for the zone of `tier` ("ZonaCrepuscular"), or nil.
function Cast.zoneName(layout: any, tier: number): string?
	for _, zone in layout.zones do
		if zone.tier == tier then
			return zone.name
		end
	end
	return nil
end

return Cast
