--!strict
-- Opens the HUD when the client starts. UIController owns opening and closing screens by name; this controller only
-- asks it for "hud" once everything is registered (the Loader runs every Init before any Start).
local HudController = {}
HudController.Priority = 10

local uiController: any

function HudController.Init(deps: any)
	uiController = deps.UIController
end

function HudController.Start()
	uiController.open("hud")
end

return HudController
