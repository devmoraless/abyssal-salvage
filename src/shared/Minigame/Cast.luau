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

-- The cast cooldown (AS-037) ----------------------------------------------------------------------------------------
-- The remotes FishingController sends at most ONCE per cast: the cast itself, one extraction when the minigame fills,
-- and one cancel when it leaves the cast without a catch (the player, a refusal or a timeout). The cooldown starts when
-- the cast ENDS, so none of them can come faster than the casts do, and one cooldown covers the three budgets.
Cast.PER_CAST_REMOTES = { "RequestCast", "SubmitExtraction", "CancelFishing" }
-- The network may delay one cast more than another, which squeezes them together on the server: this many seconds of
-- that are absorbed over one full budget (0.25 s per cast with the 4 casts per 10 s of today).
Cast.RATE_LIMIT_JITTER_SECONDS = 1

-- The least seconds between two calls that a budget of the server's limiter ({ calls, window }) can never drop.
-- RateLimit is a sliding window that counts the accepted calls and forgets one when it is `window` old or more: with
-- `calls` hits inside, the next call passes when the OLDEST of them is out, and at a spacing of d that one is
-- calls * d old. So d >= window / calls is exact, with no fixed-window edge to fall on, and `jitter` is spread over
-- those `calls` gaps. A budget that is missing or broken gives math.huge: the limiter refuses that remote (it fails
-- closed), so the client must not send it.
function Cast.minSpacing(budget: any, jitter: number): number
	if type(budget) ~= "table" or not isFinite(budget.calls) or not isFinite(budget.window) then
		return math.huge
	end
	if budget.calls < 1 or budget.window <= 0 then
		return math.huge
	end
	local margin = if isFinite(jitter) and jitter > 0 then jitter else 0
	return (budget.window + margin) / budget.calls
end

-- Seconds the client waits after a cast ends before it sends the next one, from the server's own table
-- (Fishing.RATE_LIMITS, passed in so this module requires nothing): the largest spacing among the per-cast remotes.
function Cast.cooldownSeconds(limits: any): number
	if type(limits) ~= "table" then
		return math.huge
	end
	local cooldown = 0
	for _, remote in Cast.PER_CAST_REMOTES do
		cooldown = math.max(cooldown, Cast.minSpacing(rawget(limits, remote), Cast.RATE_LIMIT_JITTER_SECONDS))
	end
	return cooldown
end

return Cast
