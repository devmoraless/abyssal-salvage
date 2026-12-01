--!strict
-- The nine low-poly creature builders (AS-024, plan.md "Map and models"): the fallback when there is no hand-made model
-- in ReplicatedStorage.Assets and no approved generated mesh. Each species is a few Parts and simple shapes, colored from
-- Palette, so the game stays playable when an asset is missing. Pure: the engine constructors are injected, so Lune
-- builds them with the real Instances of @lune/roblox and the tests look at what Studio would get.
--
--   local lowPoly = Creatures.new({ env = { Instance, Vector3, CFrame, Color3, Enum } })
--   lowPoly.creature("LanternFish")   -- a parentless Model, or nil for an id that is not a species
--
-- It is the `creature` half of the `lowPoly` provider that Assets.new takes (AS-025 adds the harpoons).
--
-- A model is a Model named after the species: a PrimaryPart called Body at the origin, every other part welded to it,
-- nothing anchored (a carried model must move as one piece) and an Attachment `HoldPoint` on the Body at the middle of
-- the model, like the generated ones. Facing is -Z (the head), up is +Y, +X is the creature's right.
--
-- Each species lives in its own file in this folder as a function that describes its parts in relative units through the
-- builder (`add`, `glow`, `mirror`, `mirrorGlow`); this module then scales the whole creature so its longest side is
-- `Creatures.SIZE[id]` studs, which is what makes a rarer species bigger. That is the size BEFORE the weight scaling of
-- Showcase.scale (ShowcaseService and the pedestals scale a creature again by its weight, from x0.5 to x6): at the
-- species' average weight the creature in a player's arms is the size docs/art/STYLE.md asks for, about 3 studs for a
-- LanternFish up to about 14 for the VoidDragon. The designs keep every part at least 0.2 relative units thick so none
-- falls under the 0.15 stud limit once scaled to that carried size.
local Palette = require("./Palette")

export type Spec = {
	name: string,
	shape: string, -- "Block" | "Ball" | "Cylinder" (the axis of a Cylinder is X)
	size: { number },
	at: { number }, -- the part's center relative to the Body, in relative units
	rot: { number }?, -- degrees about X, Y, Z (every design uses one axis at a time)
	color: string, -- a name from Palette.rgb
	glow: boolean,
	transparency: number?,
}
export type Options = { rot: { number }?, transparency: number? }

local Creatures = {}

-- In the order of Config/CreaturesConfig.
Creatures.IDS = {
	"LanternFish",
	"NeonRay",
	"SunkenRelic",
	"AstralJelly",
	"SpectralSquid",
	"ReactorCore",
	"CrystalLeviathan",
	"ChronosAnomaly",
	"VoidDragon",
} :: { string }

-- The longest side of each model, in studs, BEFORE the weight scaling of Showcase.scale (AS-010). Strictly growing with
-- rarity. Each is the STYLE.md size divided by the scale of the species' average weight (x1.4 for a LanternFish, x3.75
-- for a VoidDragon), nudged so a rarer species is never smaller. The generated meshes use the same numbers
-- (Generated*.luau: raw size x baseScale), so whichever model the chain gives, a creature is the same size.
Creatures.SIZE = {
	LanternFish = 2.0,
	NeonRay = 2.15,
	AstralJelly = 2.15,
	SunkenRelic = 2.3,
	SpectralSquid = 2.5,
	ReactorCore = 2.6,
	CrystalLeviathan = 2.85,
	ChronosAnomaly = 3.05,
	VoidDragon = 3.75,
} :: { [string]: number }

-- How many parts a model may use, by rarity: a silhouette gets more complex as it gets rarer, and a Common one is
-- spawned often and many at once.
Creatures.PART_BUDGET = {
	Common = 12,
	Uncommon = 12,
	Rare = 20,
	Epic = 20,
	Mythic = 32,
	Singularity = 32,
} :: { [string]: number }

local BUILDERS: { [string]: (any) -> () } = {
	LanternFish = require("./Creatures/LanternFish"),
	NeonRay = require("./Creatures/NeonRay"),
	SunkenRelic = require("./Creatures/SunkenRelic"),
	AstralJelly = require("./Creatures/AstralJelly"),
	SpectralSquid = require("./Creatures/SpectralSquid"),
	ReactorCore = require("./Creatures/ReactorCore"),
	CrystalLeviathan = require("./Creatures/CrystalLeviathan"),
	ChronosAnomaly = require("./Creatures/ChronosAnomaly"),
	VoidDragon = require("./Creatures/VoidDragon"),
}

-- The object a species file draws with: it only records specs; nothing touches the engine until the scale is known.
local function newBuilder(): (any, { Spec })
	local specs: { Spec } = {}
	local builder = {}

	local function push(
		name: string,
		shape: string,
		size: { number },
		at: { number },
		color: string,
		glow: boolean,
		opts: Options?
	)
		table.insert(specs, {
			name = name,
			shape = shape,
			size = size,
			at = at,
			rot = if opts then opts.rot else nil,
			color = color,
			glow = glow,
			transparency = if opts then opts.transparency else nil,
		})
	end

	-- Adds `<name>Right` at +X and `<name>Left` at -X: the same part on both sides, its tilt about Y and Z mirrored.
	local function pair(
		name: string,
		shape: string,
		size: { number },
		at: { number },
		color: string,
		glow: boolean,
		opts: Options?
	)
		for _, side in { { "Right", 1 }, { "Left", -1 } } do
			local sign = side[2] :: number
			local rot = if opts and opts.rot then { opts.rot[1], opts.rot[2] * sign, opts.rot[3] * sign } else nil
			push(
				name .. (side[1] :: string),
				shape,
				size,
				{ at[1] * sign, at[2], at[3] },
				color,
				glow,
				{ rot = rot, transparency = if opts then opts.transparency else nil }
			)
		end
	end

	function builder.add(name: string, shape: string, size: { number }, at: { number }, color: string, opts: Options?)
		push(name, shape, size, at, color, false, opts)
	end
	function builder.glow(name: string, shape: string, size: { number }, at: { number }, color: string, opts: Options?)
		push(name, shape, size, at, color, true, opts)
	end
	function builder.mirror(
		name: string,
		shape: string,
		size: { number },
		at: { number },
		color: string,
		opts: Options?
	)
		pair(name, shape, size, at, color, false, opts)
	end
	function builder.mirrorGlow(
		name: string,
		shape: string,
		size: { number },
		at: { number },
		color: string,
		opts: Options?
	)
		pair(name, shape, size, at, color, true, opts)
	end
	return builder, specs
end

-- The CFrame of a spec relative to the Body, at scale `k`.
local function frameOf(env: any, spec: Spec, k: number): any
	local rot = spec.rot or { 0, 0, 0 }
	return env.CFrame.new(spec.at[1] * k, spec.at[2] * k, spec.at[3] * k)
		* env.CFrame.Angles(math.rad(rot[1]), math.rad(rot[2]), math.rad(rot[3]))
end

-- The box that holds every spec at scale 1 (a Ball counts as the box around it): { lo, hi } per axis.
local function boundsOf(env: any, specs: { Spec }): ({ number }, { number })
	local lo = { math.huge, math.huge, math.huge }
	local hi = { -math.huge, -math.huge, -math.huge }
	for _, spec in specs do
		local frame = frameOf(env, spec, 1)
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local corner = frame
						* env.Vector3.new(spec.size[1] / 2 * sx, spec.size[2] / 2 * sy, spec.size[3] / 2 * sz)
					local at = { corner.X, corner.Y, corner.Z }
					for axis = 1, 3 do
						lo[axis] = math.min(lo[axis], at[axis])
						hi[axis] = math.max(hi[axis], at[axis])
					end
				end
			end
		end
	end
	return lo, hi
end

local function build(env: any, id: string, draw: (any) -> ()): any
	local builder, specs = newBuilder()
	draw(builder)
	assert(#specs > 0 and specs[1].name == "Body", id .. ": the first part is the Body")

	local lo, hi = boundsOf(env, specs)
	local longest = math.max(hi[1] - lo[1], hi[2] - lo[2], hi[3] - lo[3])
	local k = Creatures.SIZE[id] / longest

	local model = env.Instance.new("Model")
	model.Name = id
	local body: any = nil
	for _, spec in specs do
		local part = env.Instance.new("Part")
		part.Name = spec.name
		part.Shape = env.Enum.PartType[spec.shape]
		part.Size = env.Vector3.new(spec.size[1] * k, spec.size[2] * k, spec.size[3] * k)
		part.Color = Palette.color(env, spec.color)
		part.Material = if spec.glow then env.Enum.Material.Neon else env.Enum.Material.SmoothPlastic
		part.Transparency = spec.transparency or 0
		part.Anchored = false
		part.CanCollide = false
		part.CFrame = frameOf(env, spec, k)
		part.Parent = model
		if body == nil then
			body = part
			model.PrimaryPart = part
		else
			local weld = env.Instance.new("WeldConstraint")
			weld.Name = "Weld"
			weld.Part0 = body
			weld.Part1 = part
			weld.Parent = part
		end
	end

	-- Held by the middle of the model (the generated models do the same). ShowcaseService puts the HoldPoint in front of the
	-- chest: at the top (the first guess) a big creature hung below the hand and sank through the deck, seen in Studio.
	local hold = env.Instance.new("Attachment")
	hold.Name = "HoldPoint"
	hold.Position = env.Vector3.new(0, (lo[2] + hi[2]) / 2 * k, 0)
	hold.Parent = body
	return model
end

function Creatures.new(deps: { env: any })
	local env = deps.env
	local self = {}

	-- A parentless Model for a species id, or nil for anything else (Assets then falls through to its placeholder).
	function self.creature(speciesId: any): any?
		local draw = if type(speciesId) == "string" then BUILDERS[speciesId] else nil
		if draw == nil then
			return nil
		end
		return build(env, speciesId :: string, draw)
	end

	return self
end

return Creatures
