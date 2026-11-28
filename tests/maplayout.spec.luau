--!strict
local roblox = require("@lune/roblox")
local Layout = require("../src/shared/MapLayout")
local Cast = require("../src/shared/Minigame/Cast")
local Fishing = require("../src/shared/Fishing")
local Build = require("../src/shared/MapLayout/Build")

local env = {
	Instance = roblox.Instance,
	Vector3 = roblox.Vector3,
	CFrame = roblox.CFrame,
	UDim2 = roblox.UDim2,
}
local theme = {
	color = {
		bg = roblox.Color3.fromRGB(1, 2, 3),
		surface = roblox.Color3.fromRGB(10, 20, 30),
		text = roblox.Color3.fromRGB(100, 110, 120),
		accent = roblox.Color3.fromRGB(200, 150, 50),
	},
}

local CAST_RANGE = 65 -- spec.md, Fishing: the server refuses casts farther than this from the player

-- Axis-aligned boxes from { center = {x,y,z}, size = {x,y,z} }.
local function box(item: any): any
	local c, s = item.center, item.size
	return {
		minX = c.x - s.x / 2,
		maxX = c.x + s.x / 2,
		minY = c.y - s.y / 2,
		maxY = c.y + s.y / 2,
		minZ = c.z - s.z / 2,
		maxZ = c.z + s.z / 2,
	}
end

local function overlaps(a: any, b: any): boolean
	return a.minX < b.maxX
		and a.maxX > b.minX
		and a.minY < b.maxY
		and a.maxY > b.minY
		and a.minZ < b.maxZ
		and a.maxZ > b.minZ
end

local function gap(a: any, b: any): number
	local dx = math.max(0, a.minX - b.maxX, b.minX - a.maxX)
	local dy = math.max(0, a.minY - b.maxY, b.minY - a.maxY)
	local dz = math.max(0, a.minZ - b.maxZ, b.minZ - a.maxZ)
	return math.sqrt(dx * dx + dy * dy + dz * dz)
end

local function build(): (any, any)
	local workspace = roblox.Instance.new("Folder")
	workspace.Name = "Workspace"
	local map = Build.build({ env = env, theme = theme, workspace = workspace }, Layout)
	return map, workspace
end

local PIECES = { "SellNPC", "UpgradeNPC", "GhostMerchantSpawn", "GlobalTotem", "ServerLeaderboard" }
local ZONES = { "Arrecife", "ZonaCrepuscular", "Abismo" }

return {
	layout_has_every_gdd_name = function()
		-- The data first.
		for _, name in PIECES do
			assert(Layout.rig.pieces[name] ~= nil, "layout is missing CentralRig." .. name)
		end
		assert(#Layout.pedestals == 12, "12 pedestals, got " .. #Layout.pedestals)
		for i = 1, 12 do
			assert(
				Layout.pedestals[i].name == "Pedestal_" .. i,
				"pedestal " .. i .. " is named " .. tostring(Layout.pedestals[i].name)
			)
		end
		assert(#Layout.zones == 3, "3 fishing zones")
		for i, name in ZONES do
			assert(Layout.zones[i].name == name, "zone " .. i .. " must be " .. name)
		end
		-- Then the tree it builds, with the exact GDD section 4 names.
		local map, workspace = build()
		assert(map.Name == "Map" and map.Parent == workspace, "Workspace.Map")
		local rig = map:FindFirstChild("CentralRig")
		assert(rig ~= nil, "Map.CentralRig")
		for _, name in PIECES do
			assert(rig:FindFirstChild(name) ~= nil, "built CentralRig." .. name)
		end
		assert(rig:FindFirstChild("SellNPC"):FindFirstChildOfClass("ProximityPrompt") ~= nil, "SellNPC has a prompt")
		assert(
			rig:FindFirstChild("UpgradeNPC"):FindFirstChildOfClass("ProximityPrompt") ~= nil,
			"UpgradeNPC has a prompt"
		)
		assert(
			rig:FindFirstChild("GlobalTotem"):FindFirstChildOfClass("ProximityPrompt") ~= nil,
			"GlobalTotem has a prompt"
		)
		assert(
			rig:FindFirstChild("GlobalTotem"):FindFirstChildOfClass("BillboardGui", true) ~= nil,
			"GlobalTotem has a BillboardGui"
		)
		assert(
			rig:FindFirstChild("ServerLeaderboard"):FindFirstChildOfClass("SurfaceGui") ~= nil,
			"the leaderboard Part has a SurfaceGui face"
		)
		local pedestals = map:FindFirstChild("DisplayPedestals")
		assert(pedestals ~= nil and #pedestals:GetChildren() == 12, "DisplayPedestals holds 12 children")
		for i = 1, 12 do
			assert(pedestals:FindFirstChild("Pedestal_" .. i) ~= nil, "built Pedestal_" .. i)
		end
		local zones = map:FindFirstChild("FishingZones")
		assert(zones ~= nil, "Map.FishingZones")
		for _, name in ZONES do
			assert(zones:FindFirstChild(name) ~= nil, "built FishingZones." .. name)
		end
	end,

	has_twelve_pedestals_that_do_not_overlap = function()
		assert(#Layout.pedestals == 12, "there must be 12 pedestals to compare, got " .. #Layout.pedestals)
		local items = {}
		for _, p in Layout.pedestals do
			table.insert(items, { name = p.name, box = box(p) })
		end
		for name, piece in Layout.rig.pieces do
			table.insert(items, { name = name, box = box(piece) })
		end
		table.insert(items, { name = "Spawn", box = box(Layout.rig.spawn) })
		for i = 1, #items do
			for j = i + 1, #items do
				assert(not overlaps(items[i].box, items[j].box), items[i].name .. " overlaps " .. items[j].name)
			end
		end
		local deck = box(Layout.rig.deck)
		for _, p in Layout.pedestals do
			local b = box(p)
			assert(
				b.minX >= deck.minX and b.maxX <= deck.maxX and b.minZ >= deck.minZ and b.maxZ <= deck.maxZ,
				p.name .. " stands on the deck"
			)
			assert(math.abs(b.minY - deck.maxY) < 0.01, p.name .. " rests on the deck surface")
		end
	end,

	zones_have_depth_tiers_one_to_three = function()
		local tiers = {}
		for _, z in Layout.zones do
			tiers[z.tier] = z.name
		end
		assert(
			tiers[1] == "Arrecife" and tiers[2] == "ZonaCrepuscular" and tiers[3] == "Abismo",
			"tiers 1, 2 and 3 map to the GDD zones"
		)
		local map = build()
		local zones = map:FindFirstChild("FishingZones")
		for tier, name in tiers do
			local part = zones:FindFirstChild(name)
			assert(part:GetAttribute("DepthTier") == tier, name .. " DepthTier attribute")
			assert(part.CanCollide == false and part.CanQuery == true, name .. ": CanCollide off, CanQuery on")
			assert(part.Transparency == 1 and part.Anchored == true, name .. " is invisible and fixed")
		end
		for i = 1, #Layout.zones do
			for j = i + 1, #Layout.zones do
				assert(
					not overlaps(box(Layout.zones[i]), box(Layout.zones[j])),
					"zones must not overlap: a point in two of them would pick the deeper one"
				)
				assert(gap(box(Layout.zones[i]), box(Layout.zones[j])) > 0, "and must not touch")
			end
		end
	end,

	every_zone_is_reachable_from_the_deck = function()
		local standing = { box(Layout.rig.deck) }
		for _, dock in Layout.docks do
			table.insert(standing, box(dock))
		end
		local nearest: { [number]: number } = {}
		for _, z in Layout.zones do
			local best = math.huge
			for _, s in standing do
				best = math.min(best, gap(s, box(z)))
			end
			assert(
				best <= CAST_RANGE,
				string.format(
					"%s is %.1f studs from the deck or the docks: out of a %d stud cast",
					z.name,
					best,
					CAST_RANGE
				)
			)
			nearest[z.tier] = gap(box(Layout.rig.deck), box(z))
			-- A cast lands on the water surface: that point must be inside the zone, or the cast would be refused.
			local surface = box(z)
			assert(
				Layout.seaLevel >= surface.minY and Layout.seaLevel <= surface.maxY,
				z.name .. " contains the water surface"
			)
		end
		assert(nearest[1] < nearest[2] and nearest[2] < nearest[3], "the zones get deeper farther from the rig")
		for _, dock in Layout.docks do
			local d, deck = box(dock), box(Layout.rig.deck)
			assert(gap(d, deck) == 0, dock.name .. " is attached to the deck")
		end
	end,

	spawn_is_on_the_rig = function()
		local deck = box(Layout.rig.deck)
		local spawn = box(Layout.rig.spawn)
		assert(
			spawn.minX >= deck.minX and spawn.maxX <= deck.maxX and spawn.minZ >= deck.minZ and spawn.maxZ <= deck.maxZ,
			"the spawn is inside the deck footprint"
		)
		assert(spawn.minY >= deck.maxY - 0.01, "the spawn rests on or above the deck surface, not buried in it")
		assert(spawn.minY - deck.maxY < 1, "and not floating above it")
		local map = build()
		local spawnPart = map:FindFirstChild("CentralRig"):FindFirstChildOfClass("SpawnLocation")
		assert(spawnPart ~= nil, "the built rig has a SpawnLocation")
	end,

	the_built_map_uses_only_theme_colors_and_is_built_once = function()
		local workspace = roblox.Instance.new("Folder")
		local first = Build.build({ env = env, theme = theme, workspace = workspace }, Layout)
		local second = Build.build({ env = env, theme = theme, workspace = workspace }, Layout)
		assert(first == second, "building twice reuses the same Map")
		assert(#workspace:GetChildren() == 1, "one Map in the workspace")
		local allowed = {}
		for _, c in theme.color do
			allowed[tostring(c)] = true
		end
		local bad = 0
		for _, d in first:GetDescendants() do
			if d:IsA("BasePart") and not allowed[tostring(d.Color)] and d.Transparency < 1 then
				bad += 1
			end
		end
		assert(bad == 0, bad .. " visible parts use a color that is not in the Theme")
		assert(#first:FindFirstChild("DisplayPedestals"):GetChildren() == 12, "still 12 pedestals after two builds")
	end,

	the_ocean_surrounds_the_rig_and_its_surface_is_the_sea_level = function()
		local o = box(Layout.ocean)
		assert(math.abs(o.maxY - Layout.seaLevel) < 0.01, "the top of the water is the sea level")
		local deck = box(Layout.rig.deck)
		assert(
			o.minX < deck.minX and o.maxX > deck.maxX and o.minZ < deck.minZ and o.maxZ > deck.maxZ,
			"the water extends past the deck on every side"
		)
		for _, z in Layout.zones do
			local b = box(z)
			assert(
				b.minX >= o.minX and b.maxX <= o.maxX and b.minZ >= o.minZ and b.maxZ <= o.maxZ,
				z.name .. " is over water"
			)
		end
		assert(deck.maxY > Layout.seaLevel, "the deck surface is above the water")
	end,

	every_water_point_within_a_cast_of_the_deck_or_the_dock_is_in_a_zone = function()
		-- A player casts from the HumanoidRootPart, about 2.2 studs above the surface they stand on, at a point of the water
		-- (y = the sea level), at most Fishing.MAX_CAST_DISTANCE away. Every such point must lie in a fishing zone, or the
		-- server refuses the cast without a word. The one exception is the 4 stud strip between two belts: zones never touch
		-- on purpose, so a point is never in two of them.
		local ROOT_HEIGHT = 2.2
		local standing = { { b = box(Layout.rig.deck), top = Layout.deckTop } }
		for _, dock in Layout.docks do
			table.insert(standing, { b = box(dock), top = dock.center.y + dock.size.y / 2 })
		end
		local zoneBoxes = {}
		for _, z in Layout.zones do
			table.insert(zoneBoxes, box(z))
		end
		local function inStripBetweenZones(x: number, z: number): boolean
			for _, a in zoneBoxes do
				for _, b in zoneBoxes do
					if
						x >= math.max(a.minX, b.minX)
						and x <= math.min(a.maxX, b.maxX)
						and z > b.maxZ
						and z < a.minZ
					then
						return true
					end
				end
			end
			return false
		end
		local reachable, covered, failures = 0, 0, {}
		for x = -240, 240, 4 do
			for z = -400, 240, 4 do
				local near = false
				for _, s in standing do
					local dx = math.max(s.b.minX - x, 0, x - s.b.maxX)
					local dz = math.max(s.b.minZ - z, 0, z - s.b.maxZ)
					local up = s.top + ROOT_HEIGHT - Layout.seaLevel
					if math.sqrt(dx * dx + dz * dz + up * up) <= Fishing.MAX_CAST_DISTANCE then
						near = true
						break
					end
				end
				if near then
					reachable += 1
					if Cast.zoneTier(Layout, { X = x, Y = Layout.seaLevel, Z = z }) ~= nil then
						covered += 1
					elseif not inStripBetweenZones(x, z) and #failures < 6 then
						table.insert(failures, string.format("(%d, %d)", x, z))
					end
				end
			end
		end
		assert(reachable > 2000, "the sample must be big enough to mean something, got " .. reachable)
		assert(covered > 0, "and some of it must be covered")
		assert(
			#failures == 0,
			"water within a cast of the deck or the dock that is in no zone, for example "
				.. table.concat(failures, " ")
		)
	end,

	the_reef_surrounds_the_platform = function()
		local deck = box(Layout.rig.deck)
		local at = function(x: number, z: number): number?
			return Cast.zoneTier(Layout, { X = x, Y = Layout.seaLevel, Z = z })
		end
		assert(at(deck.maxX + 5, 0) == 1, "the water east of the platform is the Reef")
		assert(at(deck.minX - 5, 0) == 1, "the water west of it")
		assert(at(0, deck.maxZ + 5) == 1, "the water behind it")
		assert(at(0, deck.minZ - 5) == 1, "the water right in front of it, beside the start of the dock")
		for _, corner in { { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } } do
			assert(
				at(corner[1] * (deck.maxX + 5), corner[2] * (deck.maxZ + 5)) == 1,
				"the water off each corner of the platform"
			)
		end
		for _, side in { -1, 1 } do
			assert(at(side * 20, -100) == 1, "both sides of the dock over the Reef")
		end
	end,

	zones_still_never_overlap_or_touch_and_the_reef_is_still_the_nearest = function()
		for i = 1, #Layout.zones do
			for j = i + 1, #Layout.zones do
				local a, b = box(Layout.zones[i]), box(Layout.zones[j])
				assert(not overlaps(a, b), Layout.zones[i].name .. " overlaps " .. Layout.zones[j].name)
				assert(gap(a, b) > 0, Layout.zones[i].name .. " touches " .. Layout.zones[j].name)
			end
		end
		-- The deeper belts are unchanged.
		local byName = {}
		for _, z in Layout.zones do
			byName[z.name] = z
		end
		assert(
			byName.ZonaCrepuscular.center.z == -214 and byName.ZonaCrepuscular.size.z == 100,
			"the Twilight belt did not move"
		)
		assert(byName.Abismo.center.z == -318 and byName.Abismo.size.z == 100, "nor the Abyss")
		local deck = box(Layout.rig.deck)
		local reef, twilight, abyss =
			gap(deck, box(byName.Arrecife)), gap(deck, box(byName.ZonaCrepuscular)), gap(deck, box(byName.Abismo))
		assert(
			reef < twilight and twilight < abyss,
			"the Reef is the zone nearest the rig, then the Twilight belt, then the Abyss"
		)
	end,
}
