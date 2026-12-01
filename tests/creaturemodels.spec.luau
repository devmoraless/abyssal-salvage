--!strict
-- The nine low-poly creature builders (AS-024): the fallback when no hand-made or generated model exists. They are built
-- with the real Instances of @lune/roblox, so these tests look at what Studio would get: the Model, its parts, welds,
-- colors and size.
local fs = require("@lune/fs")
local roblox = require("@lune/roblox")
local Creatures = require("../src/shared/Models/Creatures")
local Palette = require("../src/shared/Models/Palette")
local CreaturesConfig = require("../src/shared/Config/CreaturesConfig")
local Showcase = require("../src/shared/Showcase")

local Vector3, Enum = roblox.Vector3, roblox.Enum
local env = {
	Instance = roblox.Instance,
	Vector3 = roblox.Vector3,
	CFrame = roblox.CFrame,
	Color3 = roblox.Color3,
	Enum = roblox.Enum,
}

local RANK = { Common = 1, Uncommon = 2, Rare = 3, Epic = 4, Mythic = 5, Singularity = 6 }
local MIN_THICKNESS = 0.15 -- docs/art/STYLE.md: nothing thinner at final scale (it vanishes and shimmers on mobile)

local provider = Creatures.new({ env = env })

local function build(id: string): any
	local model = provider.creature(id)
	assert(model ~= nil, id .. " has no model")
	return model
end

local function partsOf(model: any): { any }
	local list: { any } = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			table.insert(list, descendant)
		end
	end
	return list
end

-- The box that holds every part: { lo = {x, y, z}, hi = {x, y, z} }, from the eight corners of each part.
local function bounds(model: any): { lo: { number }, hi: { number } }
	local lo = { math.huge, math.huge, math.huge }
	local hi = { -math.huge, -math.huge, -math.huge }
	for _, part in partsOf(model) do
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

-- The longest side of that box: the model's size.
local function sizeOf(model: any): number
	local box = bounds(model)
	return math.max(box.hi[1] - box.lo[1], box.hi[2] - box.lo[2], box.hi[3] - box.lo[3])
end

local function hexOfPalette(name: string): string
	local color = Palette.color(env, name)
	assert(color ~= nil, name .. " is not in the palette")
	return color:ToHex()
end

-- hex -> palette name, so a part's color can be traced back to the palette.
local function paletteByHex(): { [string]: string }
	local map: { [string]: string } = {}
	for name in Palette.rgb do
		map[hexOfPalette(name)] = name
	end
	return map
end

local function namesOf(model: any): { string }
	local names: { string } = {}
	for _, part in partsOf(model) do
		table.insert(names, part.Name)
	end
	table.sort(names)
	return names
end

local function countPrefix(model: any, prefix: string): number
	local count = 0
	for _, part in partsOf(model) do
		if string.sub(part.Name, 1, #prefix) == prefix then
			count += 1
		end
	end
	return count
end

-- What makes each species read as itself at a glance: parts it must have (by exact name) and families of parts with a
-- minimum count. The silhouettes themselves are judged in Studio (docs/screens/AS-024).
local READS_AS: { [string]: { exact: { string }, prefix: { [string]: number }? } } = {
	LanternFish = { exact = { "Lantern", "LureStalk", "Tail", "DorsalFin" } },
	NeonRay = { exact = { "WingLeft", "WingRight", "Tail" } },
	SunkenRelic = { exact = { "Collar", "Visor", "VisorCrack" } },
	AstralJelly = { exact = { "Bell", "StarGlow" }, prefix = { Tentacle = 6 } },
	SpectralSquid = {
		exact = { "Head", "FinLeft", "FinRight", "EyeLeft", "EyeRight" },
		prefix = { Arm = 8, Feeder = 2 },
	},
	ReactorCore = { exact = { "Core", "Ring1", "Ring6" }, prefix = { RingGlow = 3, Fin = 4, Pipe = 2 } },
	CrystalLeviathan = { exact = { "Jaw", "Neck1", "Neck2" }, prefix = { Crystal = 5 } },
	ChronosAnomaly = { exact = { "Gear1", "Gear2" }, prefix = { RingA = 6, RingB = 6, RingC = 4 } },
	VoidDragon = {
		exact = { "WingLeft", "WingRight", "Head", "Jaw", "Tail1", "Tail2", "Tail3", "TailTip" },
		prefix = { Horn = 4 },
	},
}

return {
	every_species_has_a_model = function()
		assert(#CreaturesConfig.list == 9, "the game has nine species")
		assert(#Creatures.IDS == 9, "and nine builders, got " .. tostring(#Creatures.IDS))
		for index, species in CreaturesConfig.list do
			assert(Creatures.IDS[index] == species.id, "the builders follow the config order: " .. species.id)
			local model = provider.creature(species.id)
			assert(model ~= nil, species.id .. " has no builder")
			assert(
				model.ClassName == "Model" and model.Name == species.id,
				species.id .. " builds a Model named after it"
			)
			assert(model.Parent == nil, "the caller parents the model, not the builder")
		end
		-- Not a species: nil, so Assets falls through to its placeholder instead of getting a broken model.
		for _, bad in { "NotAFish", "", "lanternfish", 7, true, {}, 0 / 0 } do
			local ok, result = pcall(provider.creature, bad :: any)
			assert(ok and result == nil, tostring(bad) .. " is not a species: nil and no error")
		end
	end,

	every_model_has_primarypart_and_holdpoint = function()
		for _, id in Creatures.IDS do
			local model = build(id)
			local body = model.PrimaryPart
			assert(
				body ~= nil and body.Name == "Body" and body.ClassName == "Part",
				id .. " has a PrimaryPart named Body"
			)
			local hold = body:FindFirstChild("HoldPoint")
			assert(hold ~= nil and hold.ClassName == "Attachment", id .. " has a HoldPoint attachment on its Body")
			-- The HoldPoint is the middle of the model, where ShowcaseService holds it in front of the chest. At the top
			-- (the first guess) a big creature hangs below the hand and sinks through the deck: seen in Studio.
			local box = bounds(model)
			assert(
				math.abs(hold.Position.Y - (box.lo[2] + box.hi[2]) / 2) < 0.01
					and hold.Position.X == 0
					and hold.Position.Z == 0,
				id .. " HoldPoint is at the middle of the model, got y=" .. tostring(hold.Position.Y)
			)
			-- It stays in one piece when it is carried: every other part is welded to the Body and nothing is anchored.
			for _, part in partsOf(model) do
				assert(part.Anchored == false, id .. "/" .. part.Name .. " must not be anchored")
				assert(
					part.CanCollide == false,
					id .. "/" .. part.Name .. " must not collide (it is carried and shown)"
				)
				if part ~= body then
					local weld = part:FindFirstChildOfClass("WeldConstraint")
					assert(
						weld ~= nil and weld.Part0 == body and weld.Part1 == part,
						id .. "/" .. part.Name .. " is welded to the Body"
					)
				end
			end
		end
	end,

	model_size_grows_with_rarity = function()
		local sizes: { [string]: number } = {}
		for _, species in CreaturesConfig.list do
			sizes[species.id] = sizeOf(build(species.id))
			assert(
				math.abs(sizes[species.id] - Creatures.SIZE[species.id]) < 0.05,
				species.id
					.. " is "
					.. tostring(sizes[species.id])
					.. " studs, its declared size is "
					.. tostring(Creatures.SIZE[species.id])
			)
		end
		-- A rarer species is never smaller than a commoner one: the weight scaling of AS-010 starts from this base.
		for _, a in CreaturesConfig.list do
			for _, b in CreaturesConfig.list do
				if RANK[a.rarity] < RANK[b.rarity] then
					assert(
						sizes[a.id] < sizes[b.id],
						a.id
							.. " ("
							.. a.rarity
							.. ", "
							.. tostring(sizes[a.id])
							.. ") must be smaller than "
							.. b.id
							.. " ("
							.. b.rarity
							.. ", "
							.. tostring(sizes[b.id])
							.. ")"
					)
				end
			end
		end
		-- ShowcaseService (and the pedestals) scale a creature again by its weight (Showcase.scale), so a model's size here
		-- is the base before that. At the species' average weight the creature in the player's arms must be the size
		-- docs/art/STYLE.md asks for, about 3 studs for a LanternFish up to about 14 for the VoidDragon (within 15 %).
		-- Seen in Studio: sizes that already were the final ones came out 4 times too big once carried.
		local STYLE_SIZE = {
			LanternFish = 3,
			NeonRay = 4.2,
			AstralJelly = 4.5,
			SunkenRelic = 5,
			SpectralSquid = 6.5,
			ReactorCore = 7,
			CrystalLeviathan = 9,
			ChronosAnomaly = 10.5,
			VoidDragon = 14,
		}
		for _, species in CreaturesConfig.list do
			local averageKg = (species.minKg + species.maxKg) / 2
			local carried = sizes[species.id] * Showcase.scale(averageKg, "Normal")
			local wanted = STYLE_SIZE[species.id]
			assert(
				math.abs(carried - wanted) / wanted <= 0.15,
				species.id
					.. " carried at its average weight is "
					.. string.format("%.1f", carried)
					.. " studs, STYLE.md asks about "
					.. wanted
			)
			-- The biggest catch (the heaviest weight, a Colossal mutation hits the clamp) must stay a size a player can see past.
			assert(
				sizes[species.id] * Showcase.MAX_SCALE <= 30,
				species.id .. " would be over 30 studs at the largest carry scale"
			)
		end
	end,

	parts_stay_under_the_budget = function()
		local signatures: { [string]: string } = {}
		for _, species in CreaturesConfig.list do
			local model = build(species.id)
			local count = #partsOf(model)
			local budget = Creatures.PART_BUDGET[species.rarity]
			assert(budget ~= nil, species.rarity .. " has a part budget")
			assert(
				count <= budget,
				species.id .. " has " .. count .. " parts, the budget of " .. species.rarity .. " is " .. budget
			)
			assert(count >= 6, species.id .. " has only " .. count .. " parts: too few to read as a creature")
			-- No two species share a silhouette recipe.
			local signature = table.concat(namesOf(model), ",")
			assert(signatures[signature] == nil, species.id .. " is built like " .. tostring(signatures[signature]))
			signatures[signature] = species.id
		end
		assert(
			Creatures.PART_BUDGET.Common <= Creatures.PART_BUDGET.Rare
				and Creatures.PART_BUDGET.Rare <= Creatures.PART_BUDGET.Singularity,
			"a rarer species may use more parts"
		)
	end,

	models_read_as_their_creature = function()
		for _, id in Creatures.IDS do
			local model = build(id)
			local recipe = READS_AS[id]
			assert(recipe ~= nil, id .. " has a recipe in this test")
			for _, name in recipe.exact do
				assert(model:FindFirstChild(name, true) ~= nil, id .. " needs its " .. name)
			end
			for prefix, minimum in recipe.prefix or {} do
				assert(
					countPrefix(model, prefix) >= minimum,
					id .. " needs at least " .. minimum .. " parts called " .. prefix .. "*"
				)
			end
		end
		-- The anglerfish's lure is a light, not a decoration.
		local lantern = build("LanternFish"):FindFirstChild("Lantern", true)
		assert(lantern ~= nil and lantern.Material == Enum.Material.Neon, "the LanternFish's lantern glows")
		local core = build("ReactorCore"):FindFirstChild("Core", true)
		assert(core ~= nil and core.Material == Enum.Material.Neon, "the reactor's core glows")
	end,

	colors_come_from_the_palette_and_the_glow_follows_the_style = function()
		local byHex = paletteByHex()
		for _, species in CreaturesConfig.list do
			local model = build(species.id)
			local glows: { [string]: boolean } = {}
			local glowCount = 0
			for _, part in partsOf(model) do
				local name = byHex[part.Color:ToHex()]
				assert(name ~= nil, species.id .. "/" .. part.Name .. " has a color that is not in the palette")
				if part.Material == Enum.Material.Neon then
					assert(
						Palette.glow[name] == true,
						species.id .. "/" .. part.Name .. " is Neon but " .. name .. " is not a glow color"
					)
					if not glows[name] then
						glows[name] = true
						glowCount += 1
					end
				else
					assert(
						Palette.glow[name] ~= true,
						species.id .. "/" .. part.Name .. " uses the glow color " .. name .. " without glowing"
					)
				end
			end
			assert(glowCount >= 1, species.id .. " has no glow at all")
			-- STYLE.md: one glow, and a second accent only on the rarer ones.
			local allowed = if RANK[species.rarity] >= RANK.Epic then 2 else 1
			assert(
				glowCount <= allowed,
				species.id .. " has " .. glowCount .. " glow colors, " .. species.rarity .. " allows " .. allowed
			)
		end
		local dragonGlows: { [string]: boolean } = {}
		local dragonCount = 0
		for _, part in partsOf(build("VoidDragon")) do
			if part.Material == Enum.Material.Neon and not dragonGlows[part.Color:ToHex()] then
				dragonGlows[part.Color:ToHex()] = true
				dragonCount += 1
			end
		end
		assert(dragonCount == 2, "the VoidDragon is the showpiece: two glow colors, got " .. dragonCount)
	end,

	no_part_is_thinner_than_0_15_studs = function()
		-- At the scale a player sees it: the model is scaled by its weight when carried, so the rule is checked at the
		-- species' average weight (a model on its own is smaller than that, and it is never shown without the scale).
		local byId: { [string]: any } = {}
		for _, species in CreaturesConfig.list do
			byId[species.id] = species
		end
		for _, id in Creatures.IDS do
			local species = byId[id]
			local scale = Showcase.scale((species.minKg + species.maxKg) / 2, "Normal")
			for _, part in partsOf(build(id)) do
				local thinnest = math.min(part.Size.X, part.Size.Y, part.Size.Z) * scale
				assert(
					thinnest >= MIN_THICKNESS,
					id
						.. "/"
						.. part.Name
						.. " is "
						.. tostring(thinnest)
						.. " studs thick when carried: it would vanish on a phone"
				)
			end
		end
	end,

	every_build_is_a_new_model_with_the_same_parts = function()
		for _, id in Creatures.IDS do
			local first, second = build(id), build(id)
			assert(first ~= second, id .. " is a new Model every time")
			assert(
				table.concat(namesOf(first), ",") == table.concat(namesOf(second), ","),
				id .. " builds the same parts every time"
			)
			assert(first.PrimaryPart ~= second.PrimaryPart, id .. " never shares a part between two models")
			first.PrimaryPart.Size = Vector3.new(99, 99, 99)
			assert(
				second.PrimaryPart.Size ~= Vector3.new(99, 99, 99),
				id .. " changing one model leaves the other alone"
			)
		end
	end,

	every_palette_color_line_is_marked_for_the_design_lint = function()
		local source = fs.readFile("src/shared/Models/Palette.luau")
		local colorLines = 0
		for line in string.gmatch(source, "[^\n]+") do
			if string.find(line, "^%s*%a+ = { %d+, %d+, %d+ },") ~= nil then
				colorLines += 1
				assert(
					string.find(line, "design-lint: ok (art palette, not UI)", 1, true) ~= nil,
					"unmarked color line: " .. line
				)
			end
		end
		local declared = 0
		for _ in Palette.rgb do
			declared += 1
		end
		assert(
			colorLines == declared,
			"every palette color is on its own marked line: " .. colorLines .. " of " .. declared
		)
		for name, rgb in Palette.rgb do
			for _, channel in rgb do
				assert(channel >= 0 and channel <= 255 and channel % 1 == 0, name .. " has a channel outside 0 to 255")
			end
		end
		assert(Palette.color(env, "nope") == nil and Palette.color(env, 5) == nil, "an unknown color name is nil")
	end,
}
