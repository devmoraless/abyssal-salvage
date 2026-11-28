--!strict
-- The only code that reads ReplicatedStorage.Assets and Workspace.Map (plan.md, Placeholders). The game must stay
-- playable when any asset is missing: every lookup ends in a placeholder built from Parts.
--
-- Pure: nothing here calls game:GetService. The caller injects the engine constructors and roots, so Lune tests it
-- with real Instances from @lune/roblox:
--   local assets = Assets.new({
--       env = { Instance = Instance, Vector3 = Vector3, CFrame = CFrame, UDim2 = UDim2 },
--       theme = require(Shared.Theme),                    -- every placeholder color comes from here
--       creatures = ...,                                  -- optional, defaults to Config/CreaturesConfig
--       assetsRoot = ReplicatedStorage:FindFirstChild("Assets"),
--       workspace = workspace,
--       generated = MeshLoader,                           -- optional, AS-026
--       lowPoly = LowPolyBuilders,                        -- optional, AS-024 and AS-025
--   })
--
-- Lookup order for a creature or a harpoon: a hand-made model in ReplicatedStorage.Assets (cloned) -> the generated
-- mesh -> the low-poly builder -> a placeholder. Models returned have no Parent: the caller parents them.
local CreaturesConfig = require("./Config/CreaturesConfig") -- pure data: safe at require time, same path in Lune and Studio

export type Provider = {
	creature: ((speciesId: string) -> any?)?,
	harpoon: ((level: number) -> any?)?,
}
export type Deps = {
	env: any, -- { Instance, Vector3, CFrame, UDim2 }
	theme: any, -- Theme.luau: uses theme.color.bg / surface / text / accent
	creatures: any?, -- { byId = { [id] = { name, minKg, maxKg } } }; defaults to CreaturesConfig
	assetsRoot: any?, -- ReplicatedStorage.Assets, nil when the folder does not exist
	workspace: any, -- where Workspace.Map lives
	generated: Provider?,
	lowPoly: Provider?,
}

local PEDESTAL_COUNT = 12 -- GDD section 2.B
local PEDESTAL_RING_RADIUS = 20
-- Dev-map layout. The real one lives in src/shared/MapLayout (AS-023); this only has to be playable.
local ZONES = {
	{ name = "Arrecife", tier = 1, offsetZ = -160 },
	{ name = "ZonaCrepuscular", tier = 2, offsetZ = -400 },
	{ name = "Abismo", tier = 3, offsetZ = -720 },
}

local Assets = {}

local function sizeForSpecies(species: any?): number
	if species == nil then
		return 3
	end
	local averageKg = (species.minKg + species.maxKg) / 2
	return 2 + 1.5 * math.log10(averageKg) -- log scale, like the carried model: leviathans stay readable
end

function Assets.new(deps: Deps)
	local env = deps.env
	local color = deps.theme.color

	local function make(className: string, name: string, parent: any?): any
		local inst = env.Instance.new(className)
		inst.Name = name
		inst.Parent = parent
		return inst
	end

	local function findOrMake(parent: any, className: string, name: string): (any, boolean)
		local existing = parent:FindFirstChild(name)
		if existing then
			return existing, false
		end
		return make(className, name, parent), true
	end

	local function block(parent: any, name: string, size: any, cframe: any, tint: any): any
		local part = make("Part", name, parent)
		part.Anchored = true
		part.Size = size
		part.CFrame = cframe
		part.Color = tint
		return part
	end

	local function label(parent: any, text: string, height: number)
		local gui = make("BillboardGui", "NameTag", parent)
		gui.Size = env.UDim2.new(0, 160, 0, 40)
		gui.StudsOffset = env.Vector3.new(0, height, 0)
		gui.AlwaysOnTop = true
		local textLabel = make("TextLabel", "Text", gui)
		textLabel.Size = env.UDim2.new(1, 0, 1, 0)
		textLabel.BackgroundTransparency = 1
		textLabel.Text = text
		textLabel.TextColor3 = color.text
	end

	local function prompt(parent: any, actionText: string)
		local p = make("ProximityPrompt", "Prompt", parent)
		p.ActionText = actionText
		return p
	end

	local function placeholderCreature(speciesId: string): any
		local species = (deps.creatures or CreaturesConfig).byId[speciesId]
		local s = sizeForSpecies(species)
		local model = make("Model", speciesId)
		local body = make("Part", "Body", model)
		body.Size = env.Vector3.new(s, s * 0.5, s * 1.5)
		body.Color = color.accent
		body.Anchored = false
		model.PrimaryPart = body
		local hold = make("Attachment", "HoldPoint", body)
		hold.Position = env.Vector3.new(0, s * 0.25, 0)
		-- Without the species config, "VoidDragon" is still shown as "Void Dragon".
		label(body, if species then species.name else (string.gsub(speciesId, "(%l)(%u)", "%1 %2")), s)
		return model
	end

	local function placeholderHarpoon(level: number): any
		local tool = make("Tool", "Harpoon_" .. level)
		local handle = make("Part", "Handle", tool)
		handle.Size = env.Vector3.new(0.4, 0.4, 5)
		handle.Color = color.surface
		local tip = make("Attachment", "Tip", handle)
		tip.Position = env.Vector3.new(0, 0, -2.5)
		return tool
	end

	local self = {}

	-- Hand-made model, else generated mesh, else low-poly, else placeholder.
	function self.creature(speciesId: string): any
		local creatures = if deps.assetsRoot then deps.assetsRoot:FindFirstChild("Creatures") else nil
		local real = if creatures then creatures:FindFirstChild(speciesId) else nil
		if real then
			return real:Clone()
		end
		for _, provider in { deps.generated, deps.lowPoly } do
			local build = if provider then provider.creature else nil
			local built = if build then build(speciesId) else nil
			if built then
				return built
			end
		end
		return placeholderCreature(speciesId)
	end

	function self.harpoon(level: number): any
		local harpoons = if deps.assetsRoot then deps.assetsRoot:FindFirstChild("Harpoons") else nil
		local real = if harpoons then harpoons:FindFirstChild("Harpoon_" .. level) else nil
		if real then
			return real:Clone()
		end
		for _, provider in { deps.generated, deps.lowPoly } do
			local build = if provider then provider.harpoon else nil
			local built = if build then build(level) else nil
			if built then
				return built
			end
		end
		return placeholderHarpoon(level)
	end

	-- Workspace.Map with whatever is missing built as simple placeholders. A piece that already exists (hand-made,
	-- or built by an earlier call) is never replaced or duplicated, so calling this twice changes nothing.
	function self.map(): any
		local V3, CF = env.Vector3.new, env.CFrame.new
		local map = findOrMake(deps.workspace, "Folder", "Map")

		local rig, rigIsNew = findOrMake(map, "Model", "CentralRig")
		if rigIsNew then
			local platform = block(rig, "Platform", V3(80, 2, 80), CF(0, 0, 0), color.surface)
			rig.PrimaryPart = platform
		end
		local function rigPiece(name: string, className: string, build: (any) -> ())
			local piece, isNew = findOrMake(rig, className, name)
			if isNew then
				build(piece)
			end
		end
		local function npc(name: string, actionText: string, x: number)
			rigPiece(name, "Model", function(model)
				local body = block(model, "Body", V3(3, 6, 3), CF(x, 4, -10), color.accent)
				model.PrimaryPart = body
				label(body, name, 4.5)
				prompt(model, actionText) -- GDD section 4: the Model carries the ProximityPrompt
			end)
		end
		npc("SellNPC", "Sell", -12)
		npc("UpgradeNPC", "Upgrade", 12)
		rigPiece("GhostMerchantSpawn", "Part", function(part)
			part.Anchored = true
			part.CanCollide = false
			part.Size = V3(2, 0.2, 2)
			part.CFrame = CF(0, 1.1, -25)
			part.Color = color.bg
		end)
		rigPiece("GlobalTotem", "Model", function(model)
			local body = block(model, "Body", V3(4, 12, 4), CF(0, 7, 12), color.accent)
			model.PrimaryPart = body
			label(body, "Sonar Totem", 8)
			prompt(model, "Activate")
		end)
		rigPiece("ServerLeaderboard", "Part", function(part)
			part.Anchored = true
			part.Size = V3(16, 9, 1)
			part.CFrame = CF(0, 8, 30)
			part.Color = color.bg
			make("SurfaceGui", "Board", part)
		end)

		local pedestals = findOrMake(map, "Folder", "DisplayPedestals")
		for i = 1, PEDESTAL_COUNT do
			local name = "Pedestal_" .. i
			if not pedestals:FindFirstChild(name) then
				local angle = (i - 1) * (2 * math.pi / PEDESTAL_COUNT)
				local x, z = math.cos(angle) * PEDESTAL_RING_RADIUS, math.sin(angle) * PEDESTAL_RING_RADIUS
				block(pedestals, name, V3(4, 3, 4), CF(x, 2.5, z), color.surface)
			end
		end

		local zones = findOrMake(map, "Folder", "FishingZones")
		for _, zone in ZONES do
			local part, isNew = findOrMake(zones, "Part", zone.name)
			if isNew then
				part.Anchored = true
				part.Transparency = 1
				part.CanCollide = false
				part.CanQuery = true
				part.Size = V3(300, 60, 200)
				part.CFrame = CF(0, -30, zone.offsetZ)
				part:SetAttribute("DepthTier", zone.tier)
			end
		end

		return map
	end

	return self
end

-- Module-level API, backed by one default instance built on the first call. The engine services are fetched then,
-- never at require time, so requiring this module in Lune (no `game`) still works.
local providers: { generated: Provider?, lowPoly: Provider? } = {}
local default: any = nil

-- Plug in the generated-mesh loader (AS-026) and the low-poly builders (AS-024, AS-025). Both must expose
-- `creature(speciesId) -> Model?` and/or `harpoon(level) -> Tool?` and return nil when they cannot build it.
function Assets.setProviders(generated: Provider?, lowPoly: Provider?)
	providers = { generated = generated, lowPoly = lowPoly }
	default = nil
end

local function getDefault(): any
	if default == nil then
		default = Assets.new({
			env = { Instance = Instance, Vector3 = Vector3, CFrame = CFrame, UDim2 = UDim2 },
			theme = require("./Theme"), -- creates Color3 values: only safe inside the engine, hence lazy
			assetsRoot = game:GetService("ReplicatedStorage"):FindFirstChild("Assets"),
			workspace = game:GetService("Workspace"),
			generated = providers.generated,
			lowPoly = providers.lowPoly,
		})
	end
	return default
end

function Assets.creature(speciesId: string): any
	return getDefault().creature(speciesId)
end

function Assets.harpoon(level: number): any
	return getDefault().harpoon(level)
end

function Assets.map(): any
	return getDefault().map()
end

return Assets
