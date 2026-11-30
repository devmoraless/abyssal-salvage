--!strict
-- The client's copy of the profile fields the UI shows (AS-039): coins and harpoon level, the ProfileUpdated payload.
-- ONE script connects to that remote (HudController) and hands every payload to `apply`; everything else reads here.
-- The server fires ProfileUpdated once when the profile loads, and a RemoteEvent delivers what it queued to the first
-- connection only. With two listeners the second one missed the load: a returning player's HUD was right and the
-- visor had no bonus. Here a late reader loses nothing: `subscribe` replays the current value and `get` reads it.
--
-- Pure: no Roblox service, so Lune tests it. The module is the store every client script shares (ClientState.get,
-- .apply, .subscribe); ClientState.new() gives a separate one for the tests.
--
-- The payload is data from the network. Each field is checked on its own with the rules the server uses when it
-- builds the payload (Profile.uiFields): a field that is missing or not valid keeps its previous value, and a valid
-- field next to it is still applied. Nothing else in the payload is kept.
local EquipmentConfig = require("./Config/EquipmentConfig")

export type Value = { coins: number, harpoonLevel: number }
export type Log = (message: string) -> ()
export type Store = {
	get: () -> Value,
	apply: (payload: any) -> boolean,
	subscribe: (callback: (value: Value) -> ()) -> () -> (),
}
type Subscription = { callback: (value: Value) -> (), active: boolean }

-- What a new profile starts with, and what the HUD draws before the server has said anything.
local DEFAULT_COINS = 0
local DEFAULT_HARPOON_LEVEL = 1

local function isWholeNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge and value % 1 == 0
end

local function isCoins(value: any): boolean
	return isWholeNumber(value) and value >= 0
end

local function isHarpoonLevel(value: any): boolean
	return isWholeNumber(value) and value >= 1 and value <= #EquipmentConfig.harpoons
end

-- A store. `log` receives one line when a subscriber errors (default: warn).
local function new(log: Log?): Store
	local report: Log = log or warn
	-- Frozen, and replaced (never edited) on a change: a reader cannot alter it, and "the value changed" is one comparison.
	local current: Value = table.freeze({ coins = DEFAULT_COINS, harpoonLevel = DEFAULT_HARPOON_LEVEL })
	local subscriptions: { Subscription } = {}

	local function call(subscription: Subscription, value: Value)
		local ok, err = pcall(subscription.callback :: any, value)
		if not ok then
			report("[ClientState] a subscriber failed: " .. tostring(err))
		end
	end

	local store = {}

	-- The current value: the defaults (0 coins, level 1) until a valid payload arrives. The table is read-only.
	function store.get(): Value
		return current
	end

	-- Takes a ProfileUpdated payload. Returns true when the value changed (subscribers were told), false when the
	-- payload was not a table, had no valid field, or only repeated what was already stored. It never throws.
	function store.apply(payload: any): boolean
		if type(payload) ~= "table" then
			return false
		end
		-- rawget: the payload is plain data, and reading it must not run code if it is ever handed something else.
		local coins: any = rawget(payload, "coins")
		local level: any = rawget(payload, "harpoonLevel")
		local nextCoins: number = if isCoins(coins) then coins else current.coins
		local nextLevel: number = if isHarpoonLevel(level) then level else current.harpoonLevel
		if nextCoins == current.coins and nextLevel == current.harpoonLevel then
			return false
		end
		local value: Value = table.freeze({ coins = nextCoins, harpoonLevel = nextLevel })
		current = value
		-- Walk a copy: a subscriber may subscribe or unsubscribe while it is being told. One that left is skipped; one
		-- that joined already got this value as its replay.
		for _, subscription in table.clone(subscriptions) do
			if current ~= value then
				break -- a subscriber applied a newer value, and that call already told everyone
			end
			if subscription.active then
				call(subscription, value)
			end
		end
		return true
	end

	-- Calls `callback` at once with the current value (the replay: a script that subscribes late has missed nothing),
	-- then after every change. A callback that errors is logged and stays subscribed; the others still hear.
	-- Returns the function that ends the subscription (calling it again does nothing).
	function store.subscribe(callback: (value: Value) -> ()): () -> ()
		if type(callback) ~= "function" then
			error("ClientState.subscribe expects a function, got " .. typeof(callback), 2)
		end
		local subscription: Subscription = { callback = callback, active = true }
		table.insert(subscriptions, subscription)
		call(subscription, current)
		return function()
			if not subscription.active then
				return
			end
			subscription.active = false
			local index = table.find(subscriptions, subscription)
			if index then
				table.remove(subscriptions, index)
			end
		end
	end

	return store
end

-- The module is the shared store, plus `new`.
local shared = new()

return {
	get = shared.get,
	apply = shared.apply,
	subscribe = shared.subscribe,
	new = new,
}
