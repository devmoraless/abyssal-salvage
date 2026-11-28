--!strict
-- Builds Workspace/Map from the layout data. Pure like src/shared/Assets: the engine constructors, the Theme and the
-- Workspace are injected, so Lune tests it with real Instances from @lune/roblox. Anything that already exists in the
-- tree (hand-made or from an earlier call) is kept, so building twice changes nothing. Terrain water is not here: it is
-- an engine call that MapService makes.
--
--   Build.build({ env = { Instance, Vector3, CFrame, UDim2 }, theme = Theme, workspace = workspace }, MapLayout) -> Map
local Build = {}

function Build.build(deps: any, layout: any): any
	local env = deps.env
	local color = deps.theme.color
	local V3, CF = env.Vector3.new, env.CFrame.new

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

	-- Puts a box from the layout on a Part: fixed in place, at its center, with its size.
	local function shape(part: any, item: any, tint: any)
		part.Anchored = true
		part.Size = V3(item.size.x, item.size.y, item.size.z)
		part.CFrame = CF(item.center.x, item.center.y, item.center.z)
		part.Color = tint
	end

	local function label(parent: any, text: string, height: number)
		local gui = make("BillboardGui", "NameTag", parent)
		gui.Size = env.UDim2.new(0, 160, 0, 40)
		gui.StudsOffset = V3(0, height, 0)
		gui.AlwaysOnTop = true
		local textLabel = make("TextLabel", "Text", gui)
		textLabel.Size = env.UDim2.new(1, 0, 1, 0)
		textLabel.BackgroundTransparency = 1
		textLabel.Text = text
		textLabel.TextColor3 = color.text
	end

	local map = findOrMake(deps.workspace, "Folder", "Map")

	-- CentralRig: the deck, the spawn and the five pieces of GDD section 4.
	local rig, rigIsNew = findOrMake(map, "Model", "CentralRig")
	local deck, deckIsNew = findOrMake(rig, "Part", "Deck")
	if deckIsNew then
		shape(deck, layout.rig.deck, color.surface)
	end
	if rigIsNew then
		rig.PrimaryPart = deck
	end
	local spawn, spawnIsNew = findOrMake(rig, "SpawnLocation", "Spawn")
	if spawnIsNew then
		shape(spawn, layout.rig.spawn, color.accent)
		spawn.Neutral = true
	end
	for name, piece in layout.rig.pieces do
		local instance, isNew =
			findOrMake(rig, if piece.kind == "npc" or piece.kind == "totem" then "Model" else "Part", name)
		if isNew then
			local c, s = piece.center, piece.size
			if piece.kind == "npc" then
				-- A simple low-poly figure: a torso and a head, with the prompt on the Model.
				local torsoBox = {
					center = { x = c.x, y = c.y - s.y / 6, z = c.z },
					size = { x = s.x, y = s.y * 2 / 3, z = s.z },
				}
				local headBox = {
					center = { x = c.x, y = c.y + s.y / 3, z = c.z },
					size = { x = s.x * 0.66, y = s.y / 3, z = s.z * 0.66 },
				}
				local torso = make("Part", "Torso", instance)
				shape(torso, torsoBox, color.accent)
				local head = make("Part", "Head", instance)
				shape(head, headBox, color.text)
				instance.PrimaryPart = torso
				label(torso, name, s.y / 2 + 1)
				local prompt = make("ProximityPrompt", "Prompt", instance)
				prompt.ActionText = piece.label
			elseif piece.kind == "totem" then
				local body = make("Part", "Body", instance)
				shape(body, piece, color.accent)
				instance.PrimaryPart = body
				label(body, "Sonar Totem", s.y / 2 + 2)
				local prompt = make("ProximityPrompt", "Prompt", instance)
				prompt.ActionText = piece.label
			elseif piece.kind == "board" then
				shape(instance, piece, color.bg)
				make("SurfaceGui", "Board", instance)
			else
				shape(instance, piece, color.bg)
				instance.CanCollide = false
			end
		end
	end

	-- Docks, pedestals and the fishing zones.
	local docks = findOrMake(map, "Folder", "Docks")
	for _, dock in layout.docks do
		local part, isNew = findOrMake(docks, "Part", dock.name)
		if isNew then
			shape(part, dock, color.surface)
		end
	end

	local pedestals = findOrMake(map, "Folder", "DisplayPedestals")
	for _, pedestal in layout.pedestals do
		local part, isNew = findOrMake(pedestals, "Part", pedestal.name)
		if isNew then
			shape(part, pedestal, color.surface)
		end
	end

	local zones = findOrMake(map, "Folder", "FishingZones")
	for _, zone in layout.zones do
		local part, isNew = findOrMake(zones, "Part", zone.name)
		if isNew then
			shape(part, zone, color.bg)
			part.Transparency = 1
			part.CanCollide = false
			part.CanQuery = true
			part:SetAttribute("DepthTier", zone.tier)
		end
	end

	return map
end

return Build
