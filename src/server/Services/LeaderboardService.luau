--!strict
-- Server podium and titles on the server: thin glue over the pure src/shared/Leaderboard (who is on the board, which
-- title a player has, when an update may go out), tested in Lune. This file only owns the Instances (the rows on the
-- ServerLeaderboard SurfaceGui, a BillboardGui over each avatar), the timer and the remote.
--
-- For other services, through `deps.LeaderboardService` (never required directly):
--   report(player, fish) -> boolean   call it after a catch was stored (Profile.addCatch said ok). True when it is the
--                                     player's new heaviest catch. Only speciesId, kg and mutationId are kept.
--   getTop()             -> { Row }   the rows now on the board
--   getTitle(player)     -> string?   the title over that player; nil while their profile has not loaded
--
-- How the board is fed: a player's row starts from their profile (the heaviest of profile.records) when DataService
-- loads it, and grows with every report(). Nothing can be observed from outside when a catch happens, so the fishing
-- flow has to call report(); until it does, a catch made in this session reaches the board only on the next join.
--
-- Clients get LeaderboardUpdated with { top = { { name, speciesId, kg, mutationId? } } }: to everyone when the top
-- five changes, at most once per Leaderboard.MIN_INTERVAL_SECONDS, and once to a player when they join. `name` is
-- the DisplayName, which every player already sees; `mutationId` is nil when it is not known.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Assets = require(Shared:WaitForChild("Assets"))
local Leaderboard = require(Shared:WaitForChild("Leaderboard"))
local Remotes = require(Shared:WaitForChild("Remotes"))
local Theme = require(Shared:WaitForChild("Theme"))
local Config = Shared:WaitForChild("Config")
local CreaturesConfig = require(Config:WaitForChild("CreaturesConfig"))
local MutationsConfig = require(Config:WaitForChild("MutationsConfig"))

local LeaderboardService = {}
LeaderboardService.Priority = 20

local TITLE_TAG_NAME = "TitleTag"
local TITLE_TAG_STUDS = Vector3.new(0, 2.6, 0) -- above the head, over the name Roblox draws
local TITLE_TAG_MAX_DISTANCE = 80
local HEAD_WAIT_SECONDS = 5
local MIN_DELAY_SECONDS = 0.05 -- never schedule a zero-length timer
local HEADER_HEIGHT = 0.2 -- of the board; the five rows share the rest

local dataService: any
local board: Leaderboard.Board
local updated: RemoteEvent
local rowLabels: { TextLabel } = {}
local titleTags: { [Player]: BillboardGui } = {}
local characterConnections: { [Player]: RBXScriptConnection } = {}
local timerRunning = false
local ready = false -- true once Init built the board

-- Remotes are created idempotently under ReplicatedStorage.Remotes (the same way FishingService does it).
local function getEvent(name: string): RemoteEvent
	assert(Remotes.events[name] == name, "undeclared remote " .. name)
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	if folder == nil then
		folder = Instance.new("Folder")
		folder.Name = "Remotes"
		folder.Parent = ReplicatedStorage
	end
	local existing = folder:FindFirstChild(name)
	if existing then
		return existing :: RemoteEvent
	end
	local event = Instance.new("RemoteEvent")
	event.Name = name
	event.Parent = folder
	return event
end

-- A label for text that may hold a display name: RichText stays off, so markup in a name is shown as typed.
local function newLabel(name: string, parent: Instance, font: Enum.Font, color: Color3): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.RichText = Leaderboard.RICH_TEXT
	label.BackgroundTransparency = 1
	label.Font = font
	label.TextColor3 = color
	label.TextScaled = true
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.Text = ""
	label.Parent = parent
	return label
end

-- Fills the SurfaceGui of Workspace.Map.CentralRig.ServerLeaderboard (built by MapService, or by Assets.map() as a
-- placeholder) with a header and one label per row. Without the board the game goes on: the remote still fires.
local function buildBoard()
	local map = Assets.map()
	local rig = map:FindFirstChild("CentralRig")
	local part = if rig then rig:FindFirstChild("ServerLeaderboard") else nil
	local gui = if part then part:FindFirstChildWhichIsA("SurfaceGui") else nil
	if gui == nil then
		warn("[LeaderboardService] Map.CentralRig.ServerLeaderboard has no SurfaceGui: the board is not shown")
		return
	end
	local old = gui:FindFirstChild("Rows")
	if old then
		old:Destroy()
	end
	local frame = Instance.new("Frame")
	frame.Name = "Rows"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Theme.color.surface
	frame.BorderSizePixel = 0
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0.04, 0)
	padding.PaddingRight = UDim.new(0.04, 0)
	padding.PaddingTop = UDim.new(0.04, 0)
	padding.PaddingBottom = UDim.new(0.04, 0)
	padding.Parent = frame
	local header = newLabel("Header", frame, Theme.font.title, Theme.color.accent)
	header.Size = UDim2.fromScale(1, HEADER_HEIGHT)
	header.Text = Leaderboard.TEXT.header
	local rowHeight = (1 - HEADER_HEIGHT) / Leaderboard.TOP_SIZE
	for i = 1, Leaderboard.TOP_SIZE do
		local label = newLabel("Row" .. i, frame, Theme.font.body, Theme.color.text)
		label.Size = UDim2.fromScale(1, rowHeight * 0.8)
		label.Position = UDim2.fromScale(0, HEADER_HEIGHT + (i - 1) * rowHeight + rowHeight * 0.1)
		label.TextXAlignment = Enum.TextXAlignment.Left
		rowLabels[i] = label
	end
	frame.Parent = gui
end

local function render(top: { Leaderboard.Row })
	for i, label in rowLabels do
		local row = top[i]
		if row then
			local species = CreaturesConfig.byId[row.speciesId]
			local mutation = if row.mutationId then MutationsConfig.byId[row.mutationId] else nil
			label.Text = Leaderboard.rowText(i, row, {
				species = if species then species.name else nil,
				mutation = if mutation then mutation.name else nil,
			})
			label.TextColor3 = Theme.color.text
		else
			label.Text = if i == 1 then Leaderboard.TEXT.empty else ""
			label.TextColor3 = Theme.color.textMuted
		end
	end
end

-- Sends what is pending if the pure board allows it now; otherwise sleeps exactly until it does. One timer at most.
local function pump()
	local payload = board:flush()
	if payload then
		render(payload.top)
		updated:FireAllClients(payload)
	end
	local wait = board:waitSeconds()
	if wait == nil or timerRunning then
		return
	end
	timerRunning = true
	task.delay(math.max(wait, MIN_DELAY_SECONDS), function()
		timerRunning = false
		pump()
	end)
end

local function clearTitleTag(player: Player)
	local tag = titleTags[player]
	titleTags[player] = nil
	if tag then
		tag:Destroy()
	end
end

-- Puts (or updates) the title over the player's head. The tag lives in the character, so it dies with it on respawn.
local function showTitle(player: Player)
	local title = board:titleOf(player.UserId)
	local character = player.Character
	if title == nil or character == nil then
		return
	end
	local current = titleTags[player]
	if current and current:IsDescendantOf(character) then
		local label = current:FindFirstChildWhichIsA("TextLabel")
		if label then
			label.Text = title
		end
		return
	end
	clearTitleTag(player)
	local head = character:WaitForChild("Head", HEAD_WAIT_SECONDS)
	-- WaitForChild yields: the player may have left, respawned or got a tag from another call meanwhile.
	if
		head == nil
		or not head:IsA("BasePart")
		or player.Parent == nil
		or player.Character ~= character
		or titleTags[player] ~= nil
	then
		return
	end
	title = board:titleOf(player.UserId)
	if title == nil then
		return
	end
	local tag = Instance.new("BillboardGui")
	tag.Name = TITLE_TAG_NAME
	tag.Size = UDim2.fromScale(6, 0.7) -- in studs: it shrinks with distance like the avatar does
	tag.StudsOffset = TITLE_TAG_STUDS
	tag.MaxDistance = TITLE_TAG_MAX_DISTANCE
	local label = newLabel("Title", tag, Theme.font.title, Theme.color.accent)
	label.Size = UDim2.fromScale(1, 1)
	label.Text = title
	tag.Adornee = head
	tag.Parent = head
	titleTags[player] = tag
end

local function onLoaded(player: Player, profile: any)
	if player.Parent == nil then
		return -- they left while the profile loaded: do not create any state for them
	end
	board:join(player.UserId, player.DisplayName)
	board:report(player.UserId, Leaderboard.bestFromProfile(profile))
	if characterConnections[player] == nil then
		characterConnections[player] = player.CharacterAdded:Connect(function()
			task.defer(showTitle, player)
		end)
	end
	-- Someone who joins sees the board at once, not at the next change.
	updated:FireClient(player, board:snapshot())
	pump()
	showTitle(player)
end

local function onRemoving(player: Player)
	board:leave(player.UserId)
	clearTitleTag(player)
	local connection = characterConnections[player]
	characterConnections[player] = nil
	if connection then
		connection:Disconnect()
	end
	pump()
end

-- A catch of `player` that was already stored in their profile. Server-side only: no client can reach this.
function LeaderboardService.report(player: Player, fish: any): boolean
	if not ready or player.Parent == nil then
		return false
	end
	if not board:report(player.UserId, fish) then
		return false
	end
	pump()
	task.spawn(showTitle, player)
	return true
end

function LeaderboardService.getTop(): { Leaderboard.Row }
	return if ready then board:top() else {}
end

function LeaderboardService.getTitle(player: Player): string?
	return if ready then board:titleOf(player.UserId) else nil
end

function LeaderboardService.Init(deps: any)
	dataService = deps.DataService
	board = Leaderboard.new({ clock = os.clock })
	updated = getEvent("LeaderboardUpdated")
	ready = true
end

function LeaderboardService.Start()
	buildBoard()
	render(board:top())
	Players.PlayerRemoving:Connect(onRemoving)
	if dataService and dataService.onLoaded then
		dataService.onLoaded(onLoaded)
	else
		-- No DataService (it is replaced or missing): players still get a title, without a row from their records.
		warn("[LeaderboardService] no DataService: rows start empty")
		Players.PlayerAdded:Connect(function(player: Player)
			onLoaded(player, nil)
		end)
		for _, player in Players:GetPlayers() do
			task.spawn(onLoaded, player, nil)
		end
	end
end

return LeaderboardService
