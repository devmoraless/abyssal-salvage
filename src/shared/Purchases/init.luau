--!strict
-- Purchases with Robux (spec.md, Economy and monetization; plan.md, Threat model: "I paid and got nothing").
-- Pure: no game:GetService, no Config require. MarketplaceService, the profile, the save, the waiting and the effects
-- are passed in, so Lune tests every decision with Fakes (tests/purchases.spec.luau) and MonetizationService is glue.
--
-- ── Developer Products: the receipt ledger ──────────────────────────────────────────────────────────────────────
--   local receipts = Purchases.newReceipts({
--       products   = MonetizationConfig.products,          -- name -> id; 0 (or anything not a positive integer) = not for sale
--       grants     = { [name] = (player, receipt) -> boolean },  -- true ONLY when the effect really happened
--       findPlayer = (userId) -> player?,                  -- the buyer, if they are in this server
--       getProfile = (player) -> profile?,                 -- the live profile, nil while it is not loaded
--       save       = (player) -> boolean,                  -- true ONLY when the profile is confirmed on disk
--       warn       = (message) -> (),
--   })
--   receipts:process(receipt) -> "PurchaseGranted" | "NotProcessedYet", reason
--
-- The ledger is `profile.purchases[PurchaseId]`, a boolean (Types.PlayerData: `{ [string]: boolean }`):
--   nil   = never seen            false = PENDING: recorded and saved, effect not confirmed       true = GRANTED
-- Only `true` closes a receipt. A pending one is retried, so the order "record, save, then grant" cannot turn a
-- failed grant into "paid and got nothing". No new field and no new version: both values already fit the stored shape.
--
-- One call, in order (the first that applies ends it):
--   1. Receipt is not a table with a PurchaseId (string), PlayerId and ProductId (numbers)   -> NotProcessedYet
--   2. The same PurchaseId is being processed right now (an earlier call is in its save)     -> NotProcessedYet, no grant
--   3. The buyer (receipt.PlayerId) is not in this server                                    -> NotProcessedYet
--   4. Their profile is not loaded (or has no usable ledger)                                 -> NotProcessedYet
--   5. purchases[PurchaseId] == true                                                         -> PurchaseGranted, no grant
--   6. ProductId is not exactly one product of the closed set with a positive integer id     -> NotProcessedYet + warning
--   7. That product has no grant function (AbyssalBaitPack today)                            -> NotProcessedYet + warning
--   8. purchases[PurchaseId] = false, then save. Not confirmed (false, nil, an error)        -> NotProcessedYet; the mark
--      this call made is removed again, so memory never says more than disk
--   9. After the save: the buyer left, or their profile is no longer the same table          -> NotProcessedYet, no grant
--      (pending on disk: the retry after they rejoin grants it)
--  10. The grant returns anything but true, or throws                                        -> NotProcessedYet; stays
--      pending, so the retry grants it. Never marked granted without the effect.
--  11. purchases[PurchaseId] = true                                                          -> PurchaseGranted
-- Anything unexpected anywhere (a dependency that throws, a profile that changes shape) is NotProcessedYet: process
-- never throws. NotProcessedYet is always the safe side: Roblox keeps the receipt and calls again.
--
-- What the player ends up with when it breaks in the middle:
--   * Save fails or throws: nothing granted, nothing recorded; the retry starts clean.
--   * Server dies between the save and the grant: disk says pending; the next server grants on the retry.
--   * Grant fails after the save: pending; granted on a later retry (if it keeps failing, never acknowledged, so
--     Roblox never settles the purchase as delivered).
--   * Server dies right after the grant, before `true` reaches the disk: the retry grants again. Both effects that
--     exist today (Tide, Totem) live in the server's memory and died with it, so the player gets what they paid for.
--   * Same receipt twice at once: the second call backs off (step 2); one grant.
-- Known limits, stated plainly:
--   * A grant function that applies its effect and THEN throws is retried, so that effect can happen twice. A grant
--     must report true once the effect is on.
--   * A product whose effect is stored in the profile (the bait pack, when it exists) needs one more confirmed save
--     after step 11 before PurchaseGranted, or a crash could lose the item of a settled purchase. No such product is
--     grantable today; whoever adds one must add that save and its test.
--   * The ledger only grows (one small entry per purchase, forever): removing entries would reopen old receipts.
--
-- ── Game Passes: the cache ──────────────────────────────────────────────────────────────────────────────────────
--   local passes = Purchases.newPasses({
--       passes = MonetizationConfig.gamePasses,            -- name -> id; 0 = not for sale: never owned, never asked
--       owns   = (userId, passId) -> boolean,              -- MarketplaceService:UserOwnsGamePassAsync; yields, may throw
--       wait   = (seconds) -> (),   warn = (message) -> (),
--       retries = 3, backoff = 2, recheckWaits = { 5, 15, 30, 60 },   -- optional
--   })
--   passes:has(userId, name) -> boolean        from the cache, never yields. false until the engine said "owned":
--                                              while the first check runs, after a failed check, for an unknown name
--   passes:load(userId) -> boolean             the join check (yields). true = every pass has an answer. Errors are
--                                              retried `retries` times with a growing wait; what is still unanswered
--                                              stays "not owned" and a later load() asks again, only for those
--   passes:confirmPurchase(userId, passId, wasPurchased) -> boolean   after PromptGamePassPurchaseFinished (yields)
--   passes:forget(userId)                      when the player leaves; a check still running writes nothing afterwards
--
-- PromptGamePassPurchaseFinished can be fired by the buyer's own client, so its flag is never the proof: it only
-- makes the server ask the engine again, a bounded number of times (the engine may keep answering its cached "no" for
-- a while after a real purchase), one re-check at a time per player and pass. Only the engine's "yes" sets the cache.
-- If it never says yes within those tries, the pass starts working on the next join.

export type Decision = "PurchaseGranted" | "NotProcessedYet"
export type Grant = (player: any, receipt: any) -> boolean
export type ReceiptDeps = {
	products: { [string]: any },
	grants: { [string]: Grant },
	findPlayer: (userId: number) -> any,
	getProfile: (player: any) -> any,
	save: ((player: any) -> boolean)?,
	warn: ((message: string) -> ())?,
}
export type PassDeps = {
	passes: { [string]: any },
	owns: (userId: number, passId: number) -> boolean,
	wait: (seconds: number) -> (),
	warn: ((message: string) -> ())?,
	retries: number?,
	backoff: number?,
	recheckWaits: { number }?,
}

local Purchases = {}

-- The closed sets (GDD section 2.E). A name outside them is never a pass and never a product, whatever Config says.
Purchases.PASS_NAMES = { "DoubleLuck", "InfiniteStorage", "AnomalyRadar", "VIPBoat" }
Purchases.PRODUCT_NAMES = { "GlobalTotemBoost", "SummonCrimsonTide", "AbyssalBaitPack" }

Purchases.GRANTED = "PurchaseGranted" :: Decision
Purchases.NOT_PROCESSED_YET = "NotProcessedYet" :: Decision

local GRANTED: Decision = "PurchaseGranted"
local NOT_YET: Decision = "NotProcessedYet"

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- A real Roblox id: a positive whole number. 0 is "a human has not created it yet".
local function isId(value: any): boolean
	return isFiniteNumber(value) and value > 0 and value % 1 == 0
end

-- A log that cannot break a purchase.
local function say(warn: ((message: string) -> ())?, message: string)
	if warn ~= nil then
		pcall(warn, message)
	end
end

-- id -> name for the names of `closed` that have a usable id. An id shared by two names matches neither.
local function indexById(
	config: any,
	closed: { string },
	warn: ((message: string) -> ())?,
	what: string
): { [number]: string }
	local byId: { [number]: string } = {}
	local shared: { [number]: boolean } = {}
	if type(config) ~= "table" then
		return byId
	end
	for _, name in closed do
		local id = config[name]
		if isId(id) then
			if byId[id] ~= nil or shared[id] then
				shared[id] = true
				byId[id] = nil
				say(warn, string.format("[Purchases] %s id %d is configured for two names: it is ignored", what, id))
			else
				byId[id] = name
			end
		end
	end
	return byId
end

-- Did an activation really add time? `before` and `after` are the end times around the call (nil = not running, or a
-- refusal). The Totem returns nil when its buff is full and the Tide returns its old end time when it could not extend:
-- neither may count as a granted purchase.
function Purchases.extended(before: any, after: any): boolean
	if not isFiniteNumber(after) then
		return false
	end
	return not isFiniteNumber(before) or after > before
end

-- The products that are on sale (a real id in `products`) while nothing can confirm a save, in the order of
-- PRODUCT_NAMES. With a save that reports its result there is nothing to report; a name outside the closed set is never a
-- product. MonetizationService warns about each at Start, before a player pays, instead of at their first receipt.
function Purchases.unsellable(products: any, hasSave: boolean): { string }
	local names: { string } = {}
	if hasSave == true or type(products) ~= "table" then
		return names
	end
	for _, name in Purchases.PRODUCT_NAMES do
		if isId(products[name]) then
			table.insert(names, name)
		end
	end
	return names
end

-- ── Receipts ────────────────────────────────────────────────────────────────────────────────────────────────────

local Receipts = {}
Receipts.__index = Receipts

export type Receipts = typeof(setmetatable(
	{} :: { _deps: ReceiptDeps, _byId: { [number]: string }, _inFlight: { [string]: boolean } },
	Receipts
))

function Purchases.newReceipts(deps: ReceiptDeps): Receipts
	return setmetatable({
		_deps = deps,
		_byId = indexById(deps.products, Purchases.PRODUCT_NAMES, deps.warn, "product"),
		_inFlight = {},
	}, Receipts)
end

-- Steps 3 to 11 of the header, for a PurchaseId nobody else is processing.
local function settle(self: Receipts, receipt: any, purchaseId: string): (Decision, string)
	local deps = self._deps
	local player = deps.findPlayer(receipt.PlayerId)
	if player == nil then
		return NOT_YET, "player_absent"
	end
	local profile = deps.getProfile(player)
	if type(profile) ~= "table" or type(profile.purchases) ~= "table" then
		return NOT_YET, "profile_not_loaded"
	end
	local ledger = profile.purchases
	local previous = ledger[purchaseId]
	if previous == true then
		return GRANTED, "duplicate"
	end

	local product = self._byId[receipt.ProductId]
	if product == nil then
		say(
			deps.warn,
			string.format(
				"[Purchases] receipt %s is for product id %s, which is not for sale in MonetizationConfig: not processed",
				purchaseId,
				tostring(receipt.ProductId)
			)
		)
		return NOT_YET, "unknown_product"
	end
	local grant = if type(deps.grants) == "table" then deps.grants[product] else nil
	if type(grant) ~= "function" then
		say(
			deps.warn,
			string.format("[Purchases] receipt %s: %s cannot be granted yet, not processed", purchaseId, product)
		)
		return NOT_YET, "not_grantable"
	end

	-- Record as pending and save. Only a confirmed save lets the effect happen.
	ledger[purchaseId] = false
	local save = deps.save
	local called, saved = false, nil :: any
	if type(save) == "function" then
		called, saved = pcall(save, player)
	end
	if not called or saved ~= true then
		-- Take back the mark this call made (a pending mark that was already there came from disk: it stays).
		if previous == nil and ledger[purchaseId] == false then
			ledger[purchaseId] = nil
		end
		say(
			deps.warn,
			string.format("[Purchases] receipt %s (%s): the save was not confirmed, not processed", purchaseId, product)
		)
		return NOT_YET, "save_failed"
	end

	-- The save yielded: the buyer may be gone, or this profile may no longer be theirs to change.
	if deps.findPlayer(receipt.PlayerId) ~= player or deps.getProfile(player) ~= profile then
		return NOT_YET, "player_left"
	end
	if profile.purchases ~= ledger or ledger[purchaseId] ~= false then
		-- Nothing else writes this entry (see _inFlight); if something did, do not guess.
		return if ledger[purchaseId] == true then GRANTED else NOT_YET, "ledger_changed"
	end

	local ran, granted = pcall(grant, player, receipt)
	if not ran or granted ~= true then
		say(
			deps.warn,
			string.format(
				"[Purchases] receipt %s (%s): the effect was not applied (%s), it stays pending and will be retried",
				purchaseId,
				product,
				if ran then "refused" else "error"
			)
		)
		return NOT_YET, "grant_failed"
	end
	ledger[purchaseId] = true
	return GRANTED, "granted"
end

local function decide(self: Receipts, receipt: any): (Decision, string)
	if
		type(receipt) ~= "table"
		or type(receipt.PurchaseId) ~= "string"
		or receipt.PurchaseId == ""
		or not isFiniteNumber(receipt.PlayerId)
		or not isFiniteNumber(receipt.ProductId)
	then
		return NOT_YET, "bad_receipt"
	end
	local purchaseId: string = receipt.PurchaseId
	-- Two calls for one PurchaseId (the first is yielding in its save) must not both reach the grant.
	if self._inFlight[purchaseId] then
		return NOT_YET, "in_flight"
	end
	self._inFlight[purchaseId] = true
	local ok, decision, reason = pcall(settle, self, receipt, purchaseId)
	self._inFlight[purchaseId] = nil
	if not ok then
		say(
			self._deps.warn,
			string.format("[Purchases] receipt %s failed, not processed: %s", purchaseId, tostring(decision))
		)
		return NOT_YET, "error"
	end
	return decision :: Decision, reason :: string
end

-- The whole of MarketplaceService.ProcessReceipt as a decision. Never throws; the second value says why (for tests
-- and logs).
function Receipts.process(self: Receipts, receipt: any): (Decision, string)
	local ok, decision, reason = pcall(decide, self, receipt)
	if not ok or (decision ~= GRANTED and decision ~= NOT_YET) then
		return NOT_YET, "error"
	end
	return decision, reason
end

-- ── Passes ──────────────────────────────────────────────────────────────────────────────────────────────────────

type Entry = {
	owned: { [string]: boolean }, -- pass name -> the engine's answer; absent = no answer yet
	loading: boolean,
	confirming: { [string]: boolean },
}

local Passes = {}
Passes.__index = Passes

export type Passes = typeof(setmetatable(
	{} :: {
		_deps: PassDeps,
		_ids: { [string]: number },
		_byId: { [number]: string },
		_names: { [string]: boolean },
		_users: { [number]: Entry },
		_warned: { [string]: boolean },
	},
	Passes
))

local DEFAULT_RETRIES = 3
local DEFAULT_BACKOFF_SECONDS = 2
-- After a purchase event: ask at once, then after each of these waits, until the engine says "owned".
local DEFAULT_RECHECK_WAITS = { 5, 15, 30, 60 }

function Purchases.newPasses(deps: PassDeps): Passes
	local byId = indexById(deps.passes, Purchases.PASS_NAMES, deps.warn, "game pass")
	local ids: { [string]: number } = {}
	for id, name in byId do
		ids[name] = id
	end
	local names: { [string]: boolean } = {}
	for _, name in Purchases.PASS_NAMES do
		names[name] = true
	end
	return setmetatable({ _deps = deps, _ids = ids, _byId = byId, _names = names, _users = {}, _warned = {} }, Passes)
end

function Passes.has(self: Passes, userId: any, name: any): boolean
	if type(name) ~= "string" then
		return false
	end
	if not self._names[name] then
		if not self._warned[name] then
			self._warned[name] = true
			say(self._deps.warn, string.format("[Purchases] %q is not a game pass of this game: answered false", name))
		end
		return false
	end
	local entry = if type(userId) == "number" then self._users[userId] else nil
	return entry ~= nil and entry.owned[name] == true
end

-- One round of questions for the passes that have no answer yet. Returns how many are still unanswered, or nil when
-- the player left meanwhile (their entry is gone or replaced).
local function askRound(self: Passes, userId: number, entry: Entry): number?
	local unanswered = 0
	for _, name in Purchases.PASS_NAMES do
		local id = self._ids[name]
		if id ~= nil and entry.owned[name] == nil then
			local ok, owned = pcall(self._deps.owns, userId, id)
			if self._users[userId] ~= entry then
				return nil
			end
			if ok then
				entry.owned[name] = owned == true
			else
				unanswered += 1
			end
		end
	end
	return unanswered
end

function Passes.load(self: Passes, userId: number): boolean
	if not isFiniteNumber(userId) then
		return false
	end
	local entry = self._users[userId]
	if entry == nil then
		entry = { owned = {}, loading = false, confirming = {} }
		self._users[userId] = entry
	end
	if entry.loading then
		return false
	end
	entry.loading = true
	local ok, complete = pcall(function(): boolean
		local retries = self._deps.retries or DEFAULT_RETRIES
		local backoff = self._deps.backoff or DEFAULT_BACKOFF_SECONDS
		for attempt = 0, retries do
			local unanswered = askRound(self, userId, entry)
			if unanswered == nil then
				return false
			elseif unanswered == 0 then
				return true
			end
			if attempt < retries then
				self._deps.wait(backoff * 2 ^ attempt)
				if self._users[userId] ~= entry then
					return false
				end
			end
		end
		return false
	end)
	entry.loading = false
	return ok and complete == true
end

function Passes.confirmPurchase(self: Passes, userId: any, passId: any, wasPurchased: any): boolean
	if wasPurchased ~= true or type(userId) ~= "number" or not isId(passId) then
		return false
	end
	local name = self._byId[passId]
	local entry = self._users[userId]
	if name == nil or entry == nil then
		return false
	end
	if entry.owned[name] == true then
		return true
	end
	if entry.confirming[name] then
		return false
	end
	entry.confirming[name] = true
	local ok, confirmed = pcall(function(): boolean
		local waits = self._deps.recheckWaits or DEFAULT_RECHECK_WAITS
		for attempt = 1, #waits + 1 do
			local answered, owned = pcall(self._deps.owns, userId, passId)
			if self._users[userId] ~= entry then
				return false
			end
			if answered and owned == true then
				entry.owned[name] = true
				return true
			end
			if attempt <= #waits then
				self._deps.wait(waits[attempt])
				if self._users[userId] ~= entry then
					return false
				end
			end
		end
		return false
	end)
	entry.confirming[name] = nil
	return ok and confirmed == true
end

function Passes.forget(self: Passes, userId: any)
	if type(userId) == "number" then
		self._users[userId] = nil
	end
end

return Purchases
