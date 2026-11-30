--!strict
-- The Ghost Merchant (spec.md, Events and retention; GDD section 2.D). Pure: the clock is passed in, so Lune tests it
-- with a clock it moves by hand and MerchantService passes the server's. Numbers come from Config/EventsConfig.merchant.
--
--   local merchant = Merchant.new(clock)
--   merchant:isOpen()              -> boolean     is he on the dock right now
--   merchant:state()               -> State       { merchant = { endsAt, stock } } while he is here, {} while he is away
--   merchant:step()                -> boolean     call it on a timer; true = he came or left, tell the clients
--   merchant:nextChangeAt()        -> number      when the next step can change something
--   merchant:stockOf(itemId)       -> number      what is left of an item (0 while he is away)
--   merchant:buy(profile, itemId)  -> BuyResult   checks first, charges once, takes one from the stock
--   Merchant.items(config?)        -> { Item }    the shop list, cheapest first
--
-- He is on the dock for `durationSeconds` at the start of every `everySeconds`, counted on the clock itself (the server
-- passes Workspace:GetServerTimeNow(), which is on the hour for everyone), so a server that opens at ten past the hour
-- misses this visit and one that opens at five past sees him for five more minutes. TO VALIDATE (a human decides): that
-- the visit is tied to the hour of the clock and not to when the server started. Every visit starts with the full stock
-- from the config, per server, and it is the server's: one player buying the last one sells it out for everybody.
-- What a bait does is an open question in spec.md; this module only sells it and counts it.
local EventsConfig = require("./Config/EventsConfig")

export type Clock = () -> number
export type ItemConfig = { price: number, stock: number }
export type MerchantConfig = { durationSeconds: number, everySeconds: number, items: { [string]: ItemConfig } }
export type Item = { id: string, price: number, stock: number }
export type State = { merchant: { endsAt: number, stock: { [string]: number } }? }
export type BuyResult = { ok: true, itemId: string, paid: number, left: number } | { ok: false, reason: string }

local Merchant = {}
Merchant.__index = Merchant

export type Machine = typeof(setmetatable(
	{} :: {
		_clock: Clock,
		_every: number,
		_lasts: number,
		_items: { [string]: ItemConfig },
		_window: number?, -- the visit whose stock `_stock` holds
		_stock: { [string]: number },
		_told: string?, -- what step() last reported: the visit that was open, or "closed"
	},
	Merchant
))

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function isWhole(value: any): boolean
	return isFiniteNumber(value) and value > 0 and value % 1 == 0
end

-- The clock's reading, or nil when it is not a usable number (NaN, infinite, not a number, or a clock that throws).
local function read(clock: Clock): number?
	local ok, value = pcall(clock)
	if not ok or not isFiniteNumber(value) then
		return nil
	end
	return value
end

-- `config` defaults to EventsConfig.merchant; tests may pass another one.
function Merchant.new(clock: Clock, config: MerchantConfig?): Machine
	local settings: MerchantConfig = config or (EventsConfig.merchant :: any)
	assert(
		settings.durationSeconds > 0 and settings.everySeconds >= settings.durationSeconds,
		"Merchant.new: the visit must be positive and fit inside the hour"
	)
	local items: { [string]: ItemConfig } = {}
	for id, item in settings.items do
		assert(
			type(id) == "string" and isWhole(item.price) and isWhole(item.stock),
			"Merchant.new: " .. tostring(id) .. " needs a whole positive price and stock"
		)
		items[id] = { price = item.price, stock = item.stock }
	end
	return setmetatable({
		_clock = clock,
		_every = settings.everySeconds,
		_lasts = settings.durationSeconds,
		_items = items,
		_window = nil :: number?,
		_stock = {},
		_told = nil :: string?,
	}, Merchant)
end

-- Brings the machine up to the clock. Returns whether he is here, and when this visit started. A visit that has not
-- been seen yet gets its full stock; a clock that is not a number leaves him away.
local function look(self: Machine): (boolean, number?)
	local now = read(self._clock)
	if now == nil then
		return false, nil
	end
	local window = math.floor(now / self._every)
	local startsAt = window * self._every
	if now - startsAt >= self._lasts then
		return false, startsAt
	end
	if self._window ~= window then
		self._window = window
		local stock: { [string]: number } = {}
		for id, item in self._items do
			stock[id] = item.stock
		end
		self._stock = stock
	end
	return true, startsAt
end

function Merchant.isOpen(self: Machine): boolean
	return (look(self))
end

-- A fresh table every time: the caller may send it or change it.
function Merchant.state(self: Machine): State
	local open, startsAt = look(self)
	if not open or startsAt == nil then
		return {}
	end
	local stock: { [string]: number } = {}
	for id in self._items do
		stock[id] = self._stock[id] or 0
	end
	return { merchant = { endsAt = startsAt + self._lasts, stock = stock } }
end

-- True when he came or left since the last call, so the clients must be told. A purchase changes the stock, not the
-- visit: whoever buys publishes the new state itself.
function Merchant.step(self: Machine): boolean
	local open, startsAt = look(self)
	local token = if open and startsAt ~= nil then tostring(startsAt) else "closed"
	if token == self._told then
		return false
	end
	self._told = token
	return true
end

-- When he next arrives or leaves. math.huge for a clock that is not a number (the timer's own clamp keeps it awake).
function Merchant.nextChangeAt(self: Machine): number
	local now = read(self._clock)
	if now == nil then
		return math.huge
	end
	local startsAt = math.floor(now / self._every) * self._every
	if now - startsAt < self._lasts then
		return startsAt + self._lasts
	end
	return startsAt + self._every
end

function Merchant.stockOf(self: Machine, itemId: any): number
	if not look(self) or type(itemId) ~= "string" then
		return 0
	end
	return self._stock[itemId] or 0
end

-- Every check comes before the first change, so a refusal leaves the profile and the stock untouched; a purchase is
-- charged once and takes exactly one from the stock. The order of the refusals is the order a player can fix them in.
function Merchant.buy(self: Machine, profile: any, itemId: any): BuyResult
	if read(self._clock) == nil then
		return { ok = false, reason = "unavailable" }
	end
	if not look(self) then
		return { ok = false, reason = "closed" }
	end
	local item = if type(itemId) == "string" then self._items[itemId] else nil
	if item == nil or type(itemId) ~= "string" then
		return { ok = false, reason = "unknown_item" }
	end
	if type(profile) ~= "table" or not isFiniteNumber(profile.coins) then
		return { ok = false, reason = "corrupt_profile" }
	end
	local left = self._stock[itemId] or 0
	if left <= 0 then
		return { ok = false, reason = "sold_out" } -- before the coins are looked at: sold out is not "you are poor"
	end
	if profile.coins < item.price then
		return { ok = false, reason = "not_enough_coins" }
	end
	profile.coins -= item.price
	self._stock[itemId] = left - 1
	return { ok = true, itemId = itemId, paid = item.price, left = left - 1 }
end

-- The shop list, cheapest first (then by name, so the order never depends on the table).
function Merchant.items(config: MerchantConfig?): { Item }
	local settings: MerchantConfig = config or (EventsConfig.merchant :: any)
	local list: { Item } = {}
	for id, item in settings.items do
		table.insert(list, { id = id, price = item.price, stock = item.stock })
	end
	table.sort(list, function(a: Item, b: Item): boolean
		if a.price ~= b.price then
			return a.price < b.price
		end
		return a.id < b.id
	end)
	return list
end

-- What the player reads: Spanish names for the items of the config. An item added to the config without a name here is
-- shown by its id (a test fails first, so it is not forgotten).
local NAMES: { [string]: string } = {
	AbyssalLure = "Cebo Abisal",
	SpectralLure = "Cebo Espectral",
	VoidLure = "Cebo del Vacío",
}

function Merchant.displayName(itemId: any): string
	if type(itemId) ~= "string" then
		return "?"
	end
	return NAMES[itemId] or itemId
end

-- The short message (a toast through the Notice remote) for a refused purchase, or nil for the reasons the player did
-- nothing to cause and cannot act on (a bad item id, a bad profile, an unusable clock).
function Merchant.refusalNotice(reason: any, itemId: any): { text: string, tone: string }?
	local name = Merchant.displayName(itemId)
	if reason == "closed" then
		return { text = "El Mercader Fantasma ya se fue del muelle. Vuelve en la próxima hora.", tone = "warning" }
	elseif reason == "sold_out" then
		return { text = string.format("%s: se agotó en este servidor.", name), tone = "warning" }
	elseif reason == "not_enough_coins" then
		local item = if type(itemId) == "string" then (EventsConfig.merchant :: any).items[itemId] else nil
		local text = if item ~= nil
			then string.format("No te alcanzan las monedas para el %s (cuesta $%d).", name, item.price)
			else "No te alcanzan las monedas."
		return { text = text, tone = "warning" }
	end
	return nil
end

function Merchant.purchaseNotice(itemId: any, paid: number): { text: string, tone: string }
	return { text = string.format("Compraste %s por $%d.", Merchant.displayName(itemId), paid), tone = "success" }
end

-- The time he has left as m:ss, rounded up so it never reads 0:00 while he is still on the dock.
function Merchant.formatRemaining(seconds: any): string
	if not isFiniteNumber(seconds) or seconds <= 0 then
		return "0:00"
	end
	local whole = math.ceil(seconds)
	return string.format("%d:%02d", whole // 60, whole % 60)
end

return Merchant
