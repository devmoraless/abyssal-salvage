--!strict
-- Opens the HUD when the client starts. UIController owns opening and closing screens by name; this controller only
-- asks it for "hud" once everything is registered (the Loader runs every Init before any Start).
--
-- It is also the ONE client script that connects to ProfileUpdated (AS-039). The server fires that remote when the
-- profile loads, often before any client script is listening; the engine queues it and hands the queue to the first
-- connection only. So a single connection always gets the load, and it puts every payload in the shared ClientState
-- store, where the HUD, the fishing controller and anything later read it (a late reader gets the current value).
-- Never add a second connection to that remote: subscribe to ClientState instead.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local ClientState = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("ClientState"))

local REMOTE_WAIT_SECONDS = 30

local HudController = {}
HudController.Priority = 10

local uiController: any
local listening = false

-- DataService creates ProfileUpdated when the server starts: wait for it without holding up the other controllers.
-- If it never appears the store keeps its defaults, and the HUD shows them as it always did.
local function listen()
	local remotes = ReplicatedStorage:WaitForChild("Remotes", REMOTE_WAIT_SECONDS)
	local event = if remotes then remotes:WaitForChild("ProfileUpdated", REMOTE_WAIT_SECONDS) else nil
	if event == nil or not event:IsA("RemoteEvent") then
		warn("[HudController] ProfileUpdated did not appear: the HUD and the visor keep their defaults")
		return
	end
	event.OnClientEvent:Connect(ClientState.apply)
end

function HudController.Init(deps: any)
	uiController = deps.UIController
end

function HudController.Start()
	-- Before the HUD opens (opening waits for PlayerGui), and once: this connection lasts as long as the client.
	if not listening then
		listening = true
		task.spawn(listen)
	end
	uiController.open("hud")
end

return HudController
