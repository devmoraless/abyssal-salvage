--!strict
-- The five low-poly harpoon builders (AS-025): the fallback when there is no hand-made or generated harpoon. Built with
-- the real Instances of @lune/roblox, so these tests look at what Studio would get: the Tool, its Handle and Tip, its
-- parts, welds, colors and size, and that each level is visibly a step up from the last.
local roblox = require("@lune/roblox")
local Harpoons = require("../src/shared/Models/Harpoons")
local Palette = require("../src/shared/Models/Palette")
local EquipmentConfig = require("../src/shared/Config/EquipmentConfig")

local Vector3, Enum = roblox.Vector3, roblox.Enum
local env = {
	Instance = roblox.Instance,
	Vector3 = roblox.Vector3,
	CFrame = roblox.CFrame,
	Color3 = roblox.Color3,
	Enum = roblox.Enum,
}

local MIN_THICKNESS = 0.15 -- docs/art/STYLE.md: nothing thinner at final scale
local LENGTH = 5 -- docs/art/STYLE.md: harpoons end near 5 studs long

local provider = Harpoons.new({ env = env })

local function build(level: number): any
	local tool = provider.harpoon(level)
	assert(tool ~= nil, "level " .. level .. " has no harpoon")
	return tool
end

local function partsOf(tool: any): { any }
	local list: { any } = {}
	for _, descendant in tool:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(list, descendant)
		end
	end
	return list
end

-- The box that holds every part, from the eight corners of each one.
local function bounds(tool: any): { lo: { number }, hi: { number } }
	local lo = { math.huge, math.huge, math.huge }
	local hi = { -math.huge, -math.huge, -math.huge }
	for _, part in partsOf(tool) do
		local half = part.Size / 2
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local corner = part.CFrame * Vector3.new(half.X * sx, half.Y * sy, half.Z * sz)
					local at = { corner.X, corner.Y, corner.Z }
					for axis = 1, 3 do
						lo[axis] = math.min(lo[axis], at[axis])
						hi[axis] = math.max(hi[axis], at[axis])
					end
				end
			end
		end
	end
	return { lo = lo, hi = hi }
end

local function paletteByHex(): { [string]: string }
	local map: { [string]: string } = {}
	for name in Palette.rgb do
		local color = Palette.color(env, name)
		assert(color ~= nil, name .. " is in the palette")
		map[color:ToHex()] = name
	end
	return map
end

-- The Neon parts of a tool and the palette names of the distinct glow colors they use.
local function glowOf(tool: any): (number, { string })
	local byHex = paletteByHex()
	local neon = 0
	local seen: { [string]: boolean } = {}
	local names: { string } = {}
	for _, part in partsOf(tool) do
		if part.Material == Enum.Material.Neon then
			neon += 1
			local name = byHex[part.Color:ToHex()]
			if name ~= nil and not seen[name] then
				seen[name] = true
				table.insert(names, name)
			end
		end
	end
	table.sort(names)
	return neon, names
end

local function namesOf(tool: any): string
	local names: { string } = {}
	for _, part in partsOf(tool) do
		table.insert(names, part.Name)
	end
	table.sort(names)
	return table.concat(names, ",")
end

return {
	every_level_has_a_tool = function()
		assert(#EquipmentConfig.harpoons == 5, "the game has five harpoon levels")
		assert(#Harpoons.LEVELS == 5, "and five builders, got " .. tostring(#Harpoons.LEVELS))
		for index, harpoon in EquipmentConfig.harpoons do
			assert(Harpoons.LEVELS[index] == harpoon.level, "the builders follow the config levels")
			local tool = provider.harpoon(harpoon.level)
			assert(tool ~= nil, "level " .. harpoon.level .. " has no builder")
			assert(
				tool.ClassName == "Tool" and tool.Name == "Harpoon_" .. harpoon.level,
				"level " .. harpoon.level .. " builds a Tool named Harpoon_" .. harpoon.level
			)
			assert(tool.Parent == nil, "the caller parents the tool, not the builder")
		end
		-- Not a level: nil, so Assets falls through to its placeholder instead of getting a broken tool.
		for _, bad in { 0, 6, -1, 2.5, "3", true, {}, 0 / 0, math.huge } do
			local ok, result = pcall(provider.harpoon, bad :: any)
			assert(ok and result == nil, tostring(bad) .. " is not a harpoon level: nil and no error")
		end
	end,

	every_tool_has_handle_and_tip = function()
		for _, level in Harpoons.LEVELS do
			local tool = build(level)
			local handle = tool:FindFirstChild("Handle")
			assert(handle ~= nil and handle.ClassName == "Part", "level " .. level .. " has a Handle part")
			local tip = handle:FindFirstChild("Tip")
			assert(
				tip ~= nil and tip.ClassName == "Attachment",
				"level " .. level .. " has a Tip attachment on its Handle"
			)

			-- An Attachment is measured in the space of the part it sits on, and a Tool is held by the orientation of its
			-- Handle: so the Handle must not be rotated (a rotated Handle would hold the harpoon sideways and point
			-- its Tip off the shaft), and the Tip, in the world, is at the -Z end of the whole harpoon (STYLE.md: tip
			-- toward -Z), centered on its axis.
			local rx, ry, rz = handle.CFrame:ToEulerAnglesXYZ()
			assert(
				math.abs(rx) < 1e-4 and math.abs(ry) < 1e-4 and math.abs(rz) < 1e-4,
				"level " .. level .. " Handle is not rotated"
			)
			local box = bounds(tool)
			local worldTip = handle.CFrame * tip.Position
			assert(
				math.abs(worldTip.Z - box.lo[3]) < 0.01 and math.abs(worldTip.X) < 0.01 and math.abs(worldTip.Y) < 0.01,
				"level "
					.. level
					.. " Tip is at the -Z end, got z="
					.. tostring(worldTip.Z)
					.. " vs "
					.. tostring(box.lo[3])
			)
			-- Five studs long on Z, and Z is its longest side.
			local length = box.hi[3] - box.lo[3]
			assert(math.abs(length - LENGTH) < 0.05, "level " .. level .. " is " .. tostring(length) .. " studs long")
			assert(
				box.hi[1] - box.lo[1] < length and box.hi[2] - box.lo[2] < length,
				"level " .. level .. " is longest along Z"
			)

			-- Held as one piece: every other part is welded to the Handle and nothing is anchored.
			for _, part in partsOf(tool) do
				assert(part.Anchored == false, "level " .. level .. "/" .. part.Name .. " must not be anchored")
				assert(part.CanCollide == false, "level " .. level .. "/" .. part.Name .. " must not collide")
				if part ~= handle then
					local weld = part:FindFirstChildOfClass("WeldConstraint")
					assert(
						weld ~= nil and weld.Part0 == handle and weld.Part1 == part,
						"level " .. level .. "/" .. part.Name .. " is welded to the Handle"
					)
				end
			end
			assert(tool.RequiresHandle == true, "the tool needs its Handle to be equipped")
		end
	end,

	each_level_looks_better_than_the_last = function()
		local previousParts, previousNeon = 0, -1
		local signatures: { [string]: number } = {}
		for _, level in Harpoons.LEVELS do
			local tool = build(level)
			local count = #partsOf(tool)
			local neon = glowOf(tool)
			assert(
				count <= Harpoons.PART_BUDGET,
				"level " .. level .. " has " .. count .. " parts, the budget is " .. Harpoons.PART_BUDGET
			)
			-- More to look at at every step, and more of it glowing from the second one on.
			assert(
				count > previousParts,
				"level "
					.. level
					.. " has "
					.. count
					.. " parts, not more than the level before ("
					.. previousParts
					.. ")"
			)
			assert(
				neon > previousNeon,
				"level "
					.. level
					.. " has "
					.. neon
					.. " glowing parts, not more than the level before ("
					.. previousNeon
					.. ")"
			)
			assert(
				signatures[namesOf(tool)] == nil,
				"level " .. level .. " is built like level " .. tostring(signatures[namesOf(tool)])
			)
			signatures[namesOf(tool)] = level
			previousParts, previousNeon = count, neon
		end
		-- rust -> titanium -> bioluminescent -> quantum -> void: nothing glows at level 1 (old rusted iron), the last
		-- one is the only one led by violet.
		local first = glowOf(build(1))
		assert(first == 0, "level 1 is old rusted iron with no glow")
		local _, names5 = glowOf(build(5))
		assert(
			table.find(names5, "violet") ~= nil and table.find(names5, "cyan") ~= nil,
			"the void harpoon glows violet and cyan"
		)
		local _, names2 = glowOf(build(2))
		assert(#names2 == 1 and names2[1] == "cyan", "titanium has one cyan line")
	end,

	colors_come_from_the_palette_and_the_glow_follows_the_style = function()
		local byHex = paletteByHex()
		for _, level in Harpoons.LEVELS do
			local tool = build(level)
			for _, part in partsOf(tool) do
				local name = byHex[part.Color:ToHex()]
				assert(name ~= nil, "level " .. level .. "/" .. part.Name .. " has a color that is not in the palette")
				if part.Material == Enum.Material.Neon then
					assert(
						Palette.glow[name] == true,
						"level " .. level .. "/" .. part.Name .. " is Neon but " .. name .. " is not a glow color"
					)
				else
					assert(
						Palette.glow[name] ~= true,
						"level " .. level .. "/" .. part.Name .. " uses the glow color " .. name .. " without glowing"
					)
				end
			end
			local _, names = glowOf(tool)
			assert(#names <= 2, "level " .. level .. " has " .. #names .. " glow colors; STYLE.md allows two")
		end
	end,

	no_part_is_thinner_than_0_15_studs = function()
		for _, level in Harpoons.LEVELS do
			for _, part in partsOf(build(level)) do
				local thinnest = math.min(part.Size.X, part.Size.Y, part.Size.Z)
				assert(
					thinnest >= MIN_THICKNESS,
					"level " .. level .. "/" .. part.Name .. " is " .. tostring(thinnest) .. " studs thick"
				)
			end
		end
	end,

	every_build_is_a_new_tool_with_the_same_parts = function()
		for _, level in Harpoons.LEVELS do
			local first, second = build(level), build(level)
			assert(first ~= second, "level " .. level .. " is a new Tool every time")
			assert(namesOf(first) == namesOf(second), "level " .. level .. " builds the same parts every time")
			local handleA, handleB = first:FindFirstChild("Handle"), second:FindFirstChild("Handle")
			assert(handleA ~= handleB, "level " .. level .. " never shares a part between two tools")
			handleA.Size = Vector3.new(99, 99, 99)
			assert(handleB.Size ~= Vector3.new(99, 99, 99), "changing one tool leaves the other alone")
		end
	end,
}
