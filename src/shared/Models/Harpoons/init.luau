--!strict
-- The five low-poly harpoon builders (AS-025, plan.md "Map and models"): the fallback when there is no hand-made model in
-- ReplicatedStorage.Assets and no approved generated mesh. Made of Parts and colored from Models/Palette, so the game stays
-- playable when an asset is missing. Pure: the engine constructors are injected, so Lune builds them with the real
-- Instances of @lune/roblox and the tests look at what Studio would get.
--
--   local lowPoly = Harpoons.new({ env = { Instance, Vector3, CFrame, Color3, Enum } })
--   lowPoly.harpoon(3)   -- a parentless Tool, or nil for anything that is not a level 1 to 5
--
-- It is the `harpoon` half of the `lowPoly` provider that Assets.new takes (AS-024 has the `creature` half).
--
-- A Tool named Harpoon_<level> with a Part called Handle (the shaft) at the origin, every other part welded to it, nothing
-- anchored, and an Attachment `Tip` on the Handle at the -Z end of the whole harpoon (docs/art/STYLE.md: tip toward -Z),
-- five studs long on Z. Each level is a visible step up from the last: rust, titanium, bioluminescent, quantum, void.
--
-- Each level lives in its own file in this folder as a function that describes its parts in relative units through the
-- builder (`add`, `glow`, `mirror`, `mirrorGlow`); this module scales the whole harpoon so its longest side is 5 studs.
-- The part-recording builder is the same idea as in Models/Creatures (AS-024), repeated here on purpose: that folder is
-- another task's, and sharing it would mean editing it. A follow-up can move it to one `Models/PartBuilder`.
local Palette = require("./Palette")

export type Spec = {
	name: string,
	shape: string, -- "Block" | "Ball" | "Cylinder" | "Wedge" (the axis of a Cylinder is X)
	size: { number },
	at: { number }, -- the part's center relative to the Handle, in relative units
	rot: { number }?, -- degrees about X, Y, Z (every design uses one axis at a time)
	color: string, -- a name from Palette.rgb
	glow: boolean,
}
export type Options = { rot: { number }? }

local Harpoons = {}

Harpoons.LEVELS = { 1, 2, 3, 4, 5 } :: { number }

-- The length of every harpoon in studs (STYLE.md: harpoons end near 5 studs long).
Harpoons.LENGTH = 5

-- How many parts a harpoon may use: every player holds one, so it stays small. Each level has more than the last.
Harpoons.PART_BUDGET = 16

local BUILDERS: { [number]: (any) -> () } = {
	[1] = require("./Harpoons/Level1"),
	[2] = require("./Harpoons/Level2"),
	[3] = require("./Harpoons/Level3"),
	[4] = require("./Harpoons/Level4"),
	[5] = require("./Harpoons/Level5"),
}

-- The object a level file draws with: it only records specs; nothing touches the engine until the scale is known.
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
			push(name .. (side[1] :: string), shape, size, { at[1] * sign, at[2], at[3] }, color, glow, { rot = rot })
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

-- The CFrame of a spec relative to the Handle, at scale `k`.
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

local function build(env: any, level: number, draw: (any) -> ()): any
	local builder, specs = newBuilder()
	draw(builder)
	assert(#specs > 0 and specs[1].name == "Handle", "Harpoon_" .. level .. ": the first part is the Handle")

	local lo, hi = boundsOf(env, specs)
	local longest = math.max(hi[1] - lo[1], hi[2] - lo[2], hi[3] - lo[3])
	local k = Harpoons.LENGTH / longest

	local tool = env.Instance.new("Tool")
	tool.Name = "Harpoon_" .. level
	local handle: any = nil
	for _, spec in specs do
		local part = env.Instance.new("Part")
		part.Name = spec.name
		part.Shape = env.Enum.PartType[spec.shape]
		part.Size = env.Vector3.new(spec.size[1] * k, spec.size[2] * k, spec.size[3] * k)
		part.Color = Palette.color(env, spec.color)
		part.Material = if spec.glow then env.Enum.Material.Neon else env.Enum.Material.SmoothPlastic
		part.Anchored = false
		part.CanCollide = false
		part.CFrame = frameOf(env, spec, k)
		part.Parent = tool
		if handle == nil then
			handle = part
		else
			local weld = env.Instance.new("WeldConstraint")
			weld.Name = "Weld"
			weld.Part0 = handle
			weld.Part1 = part
			weld.Parent = part
		end
	end

	-- Where the harpoon points: the front (-Z end) of the whole thing, centered on its axis. An Attachment is in the space of
	-- its part and a Tool is held by the orientation of its Handle, so every level draws its Handle unrotated, along Z.
	local tip = env.Instance.new("Attachment")
	tip.Name = "Tip"
	tip.Position = handle.CFrame:PointToObjectSpace(env.Vector3.new(0, 0, lo[3] * k))
	tip.Parent = handle
	return tool
end

function Harpoons.new(deps: { env: any })
	local env = deps.env
	local self = {}

	-- A parentless Tool for a harpoon level, or nil for anything else (Assets then falls through to its placeholder).
	function self.harpoon(level: any): any?
		local draw = if type(level) == "number" and level % 1 == 0 then BUILDERS[level] else nil
		if draw == nil then
			return nil
		end
		return build(env, level :: number, draw)
	end

	return self
end

return Harpoons
