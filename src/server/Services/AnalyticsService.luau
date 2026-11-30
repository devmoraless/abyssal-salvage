--!strict
-- Observability on the server (plan.md, Observability): thin glue over the pure src/shared/Analytics, tested in Lune.
-- This file owns only the engine calls: Roblox's own AnalyticsService (the onboarding funnel), ScriptContext.Error,
-- the Players events and one timer. The module has the same name as the engine service because services are named
-- <Name>Service; here `engine` is always Roblox's and `AnalyticsService` is this module.
--
-- For other services, through `deps.AnalyticsService` (never required directly):
--   step(player, stepName) -> boolean   "first_cast" | "first_catch" | "first_sale" happened for that player. True
--                                       when it was logged now. Safe to call every time (every cast, every sale):
--                                       the pure funnel logs each step once. It never throws and never yields.
--
-- The funnel (Analytics.STEPS), and how each step is learnt:
--   join            when the profile loads and shows no earlier session (Analytics.evidence)
--   second_session  when the profile loads and does show one
--   first_cast      step(player, "first_cast") from the fishing flow; until someone calls it, it is logged together
--                   with the first catch (a catch implies a cast)
--   first_catch     seen in the live profile (stats.totalCatches), read every OBSERVE_SECONDS, or step()
--   first_sale      seen in the live profile (more catches than fish kept), same timer, or step()
-- and both once more when the player leaves, from the profile this service was handed when it loaded: DataService
-- forgets its own reference in its PlayerRemoving handler before it yields, and which handler runs first is the
-- engine's business, so DataService.get cannot be relied on at that point.
-- Each goes to engine:LogOnboardingFunnelStepEvent(player, stepNumber, stepName) with no custom fields: the Player
-- is the engine's own identifier, and nothing from the profile is sent.
--
-- Errors: ScriptContext.Error -> Analytics reporter -> warn(). One scrubbed, capped line per distinct error, at a
-- bounded rate (see Analytics.newReporter). No HTTP, no remote, no DataStore.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Analytics = require(Shared:WaitForChild("Analytics"))

local AnalyticsService = {}
-- Right after DataService (0): its profile-loaded callback is registered before the services that change a profile
-- when it loads. Analytics.evidence does not depend on that order; this only keeps the first read the earliest.
AnalyticsService.Priority = 1

local OBSERVE_SECONDS = 2 -- how often the live profiles are re-read for a first catch or a first sale

local dataService: any
local engine: any -- Roblox's AnalyticsService, or nil when it could not be had: then steps are decided, not sent
local funnel: any
local roster: any
local reporter: any
local ready = false -- true once Init built the pure parts
local warnedEngine = false
local warnedObserve = false
-- Players whose profile loaded and who are still here (the ones the timer reads), each with that profile: the live
-- table DataService changes in place. Kept only for the last look on leave, and dropped there.
local loaded: { [Player]: any } = {}
-- Players who left. Weak keys: an entry lives only as long as something else still holds the Player.
local gone: { [Player]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- One funnel step to the engine. Its own thread and a pcall: a call that fails, yields or does not exist can
-- neither break nor delay the caller. The warning has no detail on purpose (an engine message may name the player).
local function logStep(player: any, index: number, name: string)
	if engine == nil then
		return
	end
	task.spawn(function()
		local ok = pcall(function()
			engine:LogOnboardingFunnelStepEvent(player, index, name)
		end)
		if not ok and not warnedEngine then
			warnedEngine = true
			warn("[AnalyticsService] LogOnboardingFunnelStepEvent failed: funnel steps are not being recorded")
		end
	end)
end

local function onLoaded(player: Player, profile: any)
	-- A load that ends in the same instant the player leaves: no state for someone who is gone.
	if not ready or player.Parent == nil or gone[player] then
		return
	end
	loaded[player] = profile
	funnel:load(player, profile)
end

local function onAdded(player: Player)
	roster:join(player.UserId, player.Name, player.DisplayName)
end

-- Safe to run twice, and for a player whose profile never loaded (then there is no profile and nothing is logged).
-- The last look: a first catch or a first sale since the last tick is logged now, from the profile kept at load
-- (nil the second time). The funnel logs each step once, so a step FishingService already reported is not repeated.
-- Protected: whatever happens in it, the player is still forgotten and still leaves the roster.
local function onRemoving(player: Player)
	local profile = loaded[player]
	gone[player] = true
	loaded[player] = nil
	local ok = pcall(function()
		funnel:leave(player, profile)
	end)
	if not ok then
		pcall(function()
			funnel:leave(player)
		end)
	end
	roster:leave(player.UserId) -- kept a while longer by the roster, so errors about a leaver are still scrubbed
end

-- One tick: what each live profile now proves. The profile is asked from DataService every time: it answers nil
-- once the session is lost or the player is leaving. Each player is read in a pcall of their own, so one bad profile
-- cannot stop the others; the warning is said once and has no detail (an error message may name the player).
local function observeAll()
	if dataService == nil or dataService.get == nil then
		return
	end
	for player in loaded do
		local ok = pcall(function()
			if player.Parent == nil then
				return
			end
			local profile = dataService.get(player)
			if profile ~= nil then
				funnel:observe(player, profile)
			end
		end)
		if not ok and not warnedObserve then
			warnedObserve = true
			warn("[AnalyticsService] reading a profile for the funnel failed: that player's steps may be missed")
		end
	end
end

-- ScriptContext.Error: (message, stack trace, script). Everything is inside a pcall and the reporter itself never
-- throws, so an error in here cannot raise a new ScriptContext.Error and report itself.
local function onError(message: any, trace: any, source: any)
	pcall(function()
		local path = ""
		if typeof(source) == "Instance" then
			path = source:GetFullName() -- may be under a character or a player: the reporter scrubs it too
		end
		reporter:report(message, trace, path)
	end)
end

function AnalyticsService.step(player: Player, stepName: string): boolean
	if not ready or typeof(player) ~= "Instance" or gone[player] then
		return false
	end
	local ok, logged = pcall(function()
		return funnel:step(player, stepName)
	end)
	return ok and logged == true
end

function AnalyticsService.Init(deps: any)
	dataService = deps.DataService
	local ok, service = pcall(function()
		return game:GetService("AnalyticsService")
	end)
	engine = if ok then service else nil
	funnel = Analytics.newFunnel({ log = logStep })
	roster = Analytics.newRoster({ clock = os.clock })
	reporter = Analytics.newReporter({
		clock = os.clock,
		sink = function(line: string)
			warn(line)
		end,
		identities = function()
			return roster:identities()
		end,
		-- Lets the reporter count a repeated error without scrubbing it again while the same people are known.
		version = function()
			return roster:version()
		end,
	})
	ready = true
end

function AnalyticsService.Start()
	Players.PlayerAdded:Connect(onAdded)
	Players.PlayerRemoving:Connect(onRemoving)
	for _, player in Players:GetPlayers() do
		onAdded(player)
	end
	game:GetService("ScriptContext").Error:Connect(onError)
	if dataService and dataService.onLoaded then
		dataService.onLoaded(onLoaded)
	else
		-- Without profiles nobody can be told from a returning player: no step is logged rather than a wrong one.
		warn("[AnalyticsService] no DataService: the funnel is off, error reports still work")
	end
	task.spawn(function()
		while true do
			task.wait(OBSERVE_SECONDS)
			-- Protected: an error in one tick must not end the loop for the life of the server.
			if not pcall(observeAll) and not warnedObserve then
				warnedObserve = true
				warn("[AnalyticsService] the funnel tick failed: it goes on with the next one")
			end
		end
	end)
end

return AnalyticsService
