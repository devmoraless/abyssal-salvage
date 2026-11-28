--!strict
-- Screen router. A screen is a module that returns { Open: (...any) -> (), Close: () -> () }.
-- Every ModuleScript folder in src/client/ui/ (except kit/, the shared widgets) registers itself by its folder name.
-- The router keeps no Roblox state, so Lune tests it; Init is the only glue (it reads the ui/ folder).
export type Screen = { Open: (...any) -> (), Close: () -> () }
export type Log = (message: string) -> ()

local UIController = {}
UIController.Priority = -1 -- before the other controllers, so screens exist when their Init runs

local screens: { [string]: Screen } = {}
local opened: { [string]: boolean } = {}

function UIController.register(name: string, screen: Screen)
	screens[name] = screen
	opened[name] = nil
end

-- Registers every ModuleScript child of `container` except kit. A screen that fails to load is logged and skipped.
function UIController.registerAll(container: any, requireFn: (any) -> any, log: Log)
	for _, child in container:GetChildren() do
		if child.ClassName == "ModuleScript" and child.Name ~= "kit" then
			local ok, result = pcall(requireFn, child)
			if ok and type(result) == "table" and result.Open and result.Close then
				UIController.register(child.Name, result)
			else
				log(string.format("[UIController] screen %s skipped: %s", child.Name, tostring(result)))
			end
		end
	end
end

function UIController.isOpen(name: string): boolean
	return opened[name] == true
end

-- Returns false for an unknown screen or when Open errors (logged by the caller's `warn`), true otherwise.
function UIController.open(name: string, ...: any): boolean
	local screen = screens[name]
	if not screen then
		return false
	end
	local ok = pcall(screen.Open, ...)
	opened[name] = ok or nil
	return ok
end

function UIController.close(name: string): boolean
	local screen = screens[name]
	if not screen or not opened[name] then
		return false
	end
	opened[name] = nil
	return (pcall(screen.Close))
end

function UIController.closeAll()
	for name in opened do
		UIController.close(name)
	end
end

function UIController.Init(_deps: any)
	local ui = script.Parent:FindFirstChild("ui")
	if ui then
		UIController.registerAll(ui, require, warn)
	end
end

return UIController
