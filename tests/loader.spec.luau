--!strict
local Loader = require("../src/shared/Loader")
local UIController = require("../src/client/UIController")

local function recorder()
	local events: { string } = {}
	return events,
		function(name: string, priority: number?, failOn: string?)
			return {
				Priority = priority,
				Init = function(_deps: any)
					table.insert(events, "init:" .. name)
					if failOn == "init" then
						error("boom " .. name)
					end
				end,
				Start = function()
					table.insert(events, "start:" .. name)
					if failOn == "start" then
						error("boom " .. name)
					end
				end,
			}
		end
end

local function indexOf(list: { string }, value: string): number
	return table.find(list, value) or -1
end

return {
	inits_services_in_priority_order = function()
		local events, make = recorder()
		Loader.run({
			Late = make("Late", 10),
			Data = make("Data", 0),
			Map = make("Map", -1),
		}, function() end)
		local inits = {}
		for _, e in events do
			if string.sub(e, 1, 5) == "init:" then
				table.insert(inits, e)
			end
		end
		assert(table.concat(inits, ",") == "init:Map,init:Data,init:Late", table.concat(inits, ","))
	end,

	starts_only_after_every_init = function()
		local events, make = recorder()
		Loader.run({ A = make("A", 5), B = make("B", 1), C = make("C") }, function() end)
		local lastInit, firstStart = 0, math.huge
		for i, e in events do
			if string.sub(e, 1, 5) == "init:" then
				lastInit = math.max(lastInit, i)
			else
				firstStart = math.min(firstStart, i)
			end
		end
		assert(#events == 6, "every service inits and starts once, got " .. #events)
		assert(lastInit < firstStart, "a Start ran before the last Init: " .. table.concat(events, ","))
		assert(indexOf(events, "start:B") < indexOf(events, "start:A"), "Start follows Priority too")
	end,

	keeps_loading_when_one_module_errors = function()
		local events, make = recorder()
		local logged: { string } = {}
		Loader.run({
			Bad = make("Bad", 0, "init"),
			Worse = make("Worse", 1, "start"),
			Good = make("Good", 2),
		}, function(message: string)
			table.insert(logged, message)
		end)
		assert(indexOf(events, "init:Good") > 0 and indexOf(events, "start:Good") > 0, "Good must still load")
		assert(indexOf(events, "start:Bad") == -1, "a service whose Init errored must not Start")
		assert(indexOf(events, "start:Worse") > 0, "Worse's own Start ran (it threw)")
		assert(#logged == 2, "one log line per failure, got " .. #logged)
		assert(string.find(logged[1], "Bad", 1, true) ~= nil, "the log names the failing module: " .. logged[1])
	end,

	passes_every_service_in_deps = function()
		local seen: { [string]: any } = {}
		local a = {
			Priority = 0,
			Init = function(deps: any)
				seen.A = deps
			end,
		}
		local b = {
			Priority = 1,
			Init = function(deps: any)
				seen.B = deps
			end,
		}
		Loader.run({ A = a, B = b }, function() end)
		assert(seen.A.A == a and seen.A.B == b, "A sees every service by name")
		assert(seen.B.A == a and seen.B.B == b, "B sees every service by name")
	end,

	skips_modules_that_fail_to_require_and_logs_them = function()
		local folder = {
			GetChildren = function()
				return {
					{ ClassName = "ModuleScript", Name = "OkService" },
					{ ClassName = "ModuleScript", Name = "BrokenService" },
					{ ClassName = "Folder", Name = "Ignored" },
				}
			end,
		}
		local logged: { string } = {}
		local services = Loader.collect(folder, function(child: any)
			if child.Name == "BrokenService" then
				error("syntax")
			end
			return { Priority = 0 }
		end, function(message: string)
			table.insert(logged, message)
		end)
		assert(services.OkService ~= nil and services.BrokenService == nil and services.Ignored == nil, "collect")
		assert(#logged == 1 and string.find(logged[1], "BrokenService", 1, true) ~= nil, "logs the failed require")
	end,

	collect_tolerates_a_missing_folder_and_non_table_modules = function()
		local logged: { string } = {}
		local log = function(message: string)
			table.insert(logged, message)
		end
		assert(next(Loader.collect(nil, require, log)) == nil, "nil container is an empty set")
		local folder = {
			GetChildren = function()
				return { { ClassName = "ModuleScript", Name = "ReturnsNil" } }
			end,
		}
		assert(next(Loader.collect(folder, function()
			return nil
		end, log)) == nil, "a module that returns nil is skipped")
		assert(#logged == 1 and string.find(logged[1], "ReturnsNil", 1, true) ~= nil, "and logged")
	end,

	ui_controller_opens_and_closes_screens_by_name = function()
		local calls: { string } = {}
		UIController.register("hud", {
			Open = function(arg: any)
				table.insert(calls, "open:" .. tostring(arg))
			end,
			Close = function()
				table.insert(calls, "close")
			end,
		})
		assert(UIController.open("hud", "x") and UIController.isOpen("hud"), "open marks the screen open")
		assert(UIController.close("hud") and not UIController.isOpen("hud"), "close marks it closed")
		assert(table.concat(calls, ",") == "open:x,close", table.concat(calls, ","))
		assert(not UIController.open("nope") and not UIController.close("nope"), "unknown screens are a no-op")
		assert(not UIController.close("hud"), "closing a closed screen is a no-op")
	end,

	ui_controller_registers_every_screen_folder_except_kit = function()
		local screen = { Open = function() end, Close = function() end }
		local folder = {
			GetChildren = function()
				return {
					{ ClassName = "ModuleScript", Name = "kit" },
					{ ClassName = "ModuleScript", Name = "shop" },
					{ ClassName = "ModuleScript", Name = "broken" },
					{ ClassName = "Folder", Name = "empty" },
				}
			end,
		}
		local logged: { string } = {}
		UIController.registerAll(folder, function(child: any)
			if child.Name == "broken" then
				error("syntax")
			end
			return screen
		end, function(message: string)
			table.insert(logged, message)
		end)
		assert(UIController.open("shop"), "shop registered itself")
		assert(not UIController.open("kit") and not UIController.open("empty"), "kit and plain folders are not screens")
		assert(not UIController.open("broken") and #logged == 1, "a broken screen is logged and skipped")
		UIController.closeAll()
		assert(not UIController.isOpen("shop"), "closeAll closes everything")
	end,
}
