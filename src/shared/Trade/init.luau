--!strict
-- Safe trading between two players (spec.md, Trading; GDD "Intercambio Seguro"). Pure: the clock and the profiles are
-- injected, so Lune tests every case with plain tables and a clock it moves by hand; TradeService owns the remotes, the
-- players and the timer.
--
--   local trades = Trade.new(clock)
--   trades:request(fromId, toId)                      -> { ok, id } | { ok = false, reason }
--   trades:respond(userId, id, accept)                -> { ok, state = "open" | "declined" }   (only the one asked)
--   trades:setOffer(userId, id, fishIds, inventory)   -> { ok, revision }   up to MAX_OFFER fish the player owns
--   trades:confirm(userId, id, revision)              -> { ok, both }       the revision the player saw
--   trades:swap(id, profiles, opts)                   -> { ok, moved } | { ok = false, reason }
--   trades:cancel(userId, id) / trades:leave(userId)  -> { ok, id, other }
--   trades:expire()                                   -> { { id, users, reason } }  call it on a timer
--   trades:view(id, userId) / trades:activeOf(userId) -> what a client may see / the trade a player is in
--   Trade.carriedLost(profile, movedIds)              -> true when the profile's carried fish was one of them
--
-- The rules that make it safe:
--   * One trade at a time per player, and only the player who was asked can accept.
--   * Any `setOffer` clears BOTH confirmations and raises the revision. `confirm` must name the revision the player
--     saw, so a confirmation of an old offer is refused: nobody can swap an offer the other did not confirm.
--   * The swap needs both confirmations, then checks everything before it changes anything: both profiles are usable,
--     every offered fish is still in its owner's inventory and is the same fish, and the backpacks have room. It then
--     moves both sides or neither. A fish that is gone (sold, traded away) closes the trade.
--   * Leaving, or a request nobody answers, or a trade nobody touches, closes the trade.
-- TO VALIDATE (a human decides): MAX_OFFER, the times below, and that a received fish does not count for the receiver's
-- bestiary, records or stats (a trade only moves fish; it never makes a catch).
local EconomyConfig = require("./Config/EconomyConfig")
local Profile = require("./Profile")

export type Clock = () -> number
export type Config = { requestSeconds: number?, idleSeconds: number?, maxOffer: number?, settleSeconds: number? }
export type Fish = { id: string, speciesId: string, kg: number, mutationId: string, value: number, caughtAt: number }

local Trade = {}
Trade.__index = Trade

-- A request not answered in this many seconds expires.
Trade.REQUEST_SECONDS = 30
-- An open trade nobody touches for this many seconds is closed.
Trade.IDLE_SECONDS = 10 * 60
-- Fish per side. TO VALIDATE.
Trade.MAX_OFFER = 6
-- Seconds after any offer change before a confirmation counts: the other player needs time to read what changed. The
-- machine itself waits only when told to (Config.settleSeconds); TradeService passes this. TO VALIDATE.
Trade.SETTLE_SECONDS = 3

local MAX_ID_LENGTH = 64

type Session = {
	id: number,
	a: number, -- who asked
	b: number, -- who was asked
	state: string, -- "pending" | "open"
	offers: { [number]: { Fish } },
	confirmed: { [number]: boolean },
	revision: number,
	createdAt: number,
	lastActivity: number,
	changedAt: number, -- when an offer last changed (-inf: never)
}

export type Machine = typeof(setmetatable(
	{} :: {
		_clock: Clock,
		_requestSeconds: number,
		_idleSeconds: number,
		_maxOffer: number,
		_settleSeconds: number,
		_sessions: { [number]: Session },
		_byUser: { [number]: number },
		_next: number,
	},
	Trade
))

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function isWhole(value: any): boolean
	return isFiniteNumber(value) and value % 1 == 0
end

local function isUserId(value: any): boolean
	return isWhole(value) and value > 0
end

-- The clock's reading, or nil when it is not usable.
local function read(clock: Clock): number?
	local ok, value = pcall(clock)
	if not ok or not isFiniteNumber(value) then
		return nil
	end
	return value
end

local function isFish(value: any): boolean
	return type(value) == "table"
		and type(value.id) == "string"
		and value.id ~= ""
		and type(value.speciesId) == "string"
		and type(value.mutationId) == "string"
		and isFiniteNumber(value.kg)
		and isFiniteNumber(value.value)
end

local function snapshot(owned: any): Fish
	return {
		id = owned.id,
		speciesId = owned.speciesId,
		kg = owned.kg,
		mutationId = owned.mutationId,
		value = owned.value,
		caughtAt = if isFiniteNumber(owned.caughtAt) then owned.caughtAt else 0,
	}
end

local function copyList(list: { Fish }): { Fish }
	local out: { Fish } = {}
	for _, owned in list do
		table.insert(out, snapshot(owned))
	end
	return out
end

-- Is this still the fish that was offered? Same id and same species, weight, mutation and price.
local function sameFish(owned: any, offered: Fish): boolean
	return isFish(owned)
		and owned.id == offered.id
		and owned.speciesId == offered.speciesId
		and owned.kg == offered.kg
		and owned.mutationId == offered.mutationId
		and owned.value == offered.value
end

function Trade.new(clock: Clock, config: Config?): Machine
	local settings = config or {}
	return setmetatable({
		_clock = clock,
		_requestSeconds = settings.requestSeconds or Trade.REQUEST_SECONDS,
		_idleSeconds = settings.idleSeconds or Trade.IDLE_SECONDS,
		_maxOffer = settings.maxOffer or Trade.MAX_OFFER,
		_settleSeconds = settings.settleSeconds or 0,
		_sessions = {},
		_byUser = {},
		_next = 0,
	}, Trade)
end

local function remove(self: Machine, session: Session)
	self._sessions[session.id] = nil
	if self._byUser[session.a] == session.id then
		self._byUser[session.a] = nil
	end
	if self._byUser[session.b] == session.id then
		self._byUser[session.b] = nil
	end
end

local function other(session: Session, userId: number): number
	return if userId == session.a then session.b else session.a
end

local function find(self: Machine, id: any): Session?
	if not isWhole(id) then
		return nil
	end
	return self._sessions[id]
end

local function participant(session: Session, userId: any): boolean
	return userId == session.a or userId == session.b
end

local function clearConfirmations(session: Session)
	session.confirmed = {}
	session.revision += 1
end

function Trade.activeOf(self: Machine, userId: any): number?
	if not isUserId(userId) then
		return nil
	end
	return self._byUser[userId]
end

function Trade.request(self: Machine, from: any, to: any): any
	if not isUserId(from) or not isUserId(to) then
		return { ok = false, reason = "bad_player" }
	end
	if from == to then
		return { ok = false, reason = "self" }
	end
	if self._byUser[from] ~= nil or self._byUser[to] ~= nil then
		return { ok = false, reason = "busy" }
	end
	local now = read(self._clock)
	if now == nil then
		return { ok = false, reason = "unavailable" }
	end
	self._next += 1
	local session: Session = {
		id = self._next,
		a = from,
		b = to,
		state = "pending",
		offers = { [from] = {}, [to] = {} },
		confirmed = {},
		revision = 0,
		createdAt = now,
		lastActivity = now,
		changedAt = -math.huge,
	}
	self._sessions[session.id] = session
	self._byUser[from] = session.id
	self._byUser[to] = session.id
	return { ok = true, id = session.id }
end

function Trade.respond(self: Machine, userId: any, id: any, accept: any): any
	local session = find(self, id)
	if session == nil then
		return { ok = false, reason = "unknown_trade" }
	end
	if userId ~= session.b then
		return { ok = false, reason = "not_asked" } -- only the player who was asked answers
	end
	if type(accept) ~= "boolean" then
		return { ok = false, reason = "bad_input" }
	end
	if session.state ~= "pending" then
		return { ok = false, reason = "wrong_state" }
	end
	local now = read(self._clock)
	if now == nil then
		return { ok = false, reason = "unavailable" }
	end
	if now - session.createdAt > self._requestSeconds then
		remove(self, session)
		return { ok = false, reason = "expired" }
	end
	if not accept then
		remove(self, session)
		return { ok = true, state = "declined" }
	end
	session.state = "open"
	session.lastActivity = now
	return { ok = true, state = "open" }
end

-- The player's offer, as copies of the fish in `inventory` (the player's own, from the server's profile). Every id must be
-- a distinct fish they own. A refused offer changes nothing; an accepted one clears both confirmations.
function Trade.setOffer(self: Machine, userId: any, id: any, fishIds: any, inventory: any): any
	local session = find(self, id)
	if session == nil then
		return { ok = false, reason = "unknown_trade" }
	end
	if not participant(session, userId) then
		return { ok = false, reason = "not_participant" }
	end
	if session.state ~= "open" then
		return { ok = false, reason = "wrong_state" }
	end
	if type(fishIds) ~= "table" or type(inventory) ~= "table" then
		return { ok = false, reason = "bad_offer" }
	end
	if #fishIds > self._maxOffer then
		return { ok = false, reason = "too_many_fish" }
	end
	local seen: { [string]: boolean } = {}
	local offered: { Fish } = {}
	for index = 1, #fishIds do
		local fishId = fishIds[index]
		if type(fishId) ~= "string" or fishId == "" or #fishId > MAX_ID_LENGTH then
			return { ok = false, reason = "bad_offer" }
		end
		if seen[fishId] then
			return { ok = false, reason = "duplicate_fish_in_offer" }
		end
		seen[fishId] = true
		local found: any = nil
		for _, owned in inventory do
			if type(owned) == "table" and owned.id == fishId then
				found = owned
				break
			end
		end
		if not isFish(found) then
			return { ok = false, reason = "fish_not_owned" }
		end
		table.insert(offered, snapshot(found))
	end
	local now = read(self._clock)
	if now == nil then
		return { ok = false, reason = "unavailable" }
	end
	session.offers[userId] = offered
	session.changedAt = now
	clearConfirmations(session)
	session.lastActivity = now
	return { ok = true, revision = session.revision }
end

function Trade.confirm(self: Machine, userId: any, id: any, revision: any): any
	local session = find(self, id)
	if session == nil then
		return { ok = false, reason = "unknown_trade" }
	end
	if not participant(session, userId) then
		return { ok = false, reason = "not_participant" }
	end
	if session.state ~= "open" then
		return { ok = false, reason = "wrong_state" }
	end
	if not isWhole(revision) then
		return { ok = false, reason = "bad_input" }
	end
	if revision ~= session.revision then
		return { ok = false, reason = "stale_revision" } -- the offer changed since this player looked at it
	end
	if #session.offers[session.a] + #session.offers[session.b] == 0 then
		return { ok = false, reason = "empty_trade" }
	end
	local now = read(self._clock)
	if now == nil then
		return { ok = false, reason = "unavailable" }
	end
	-- Not in the instants after an offer changed: the other player has to be able to read what it is now. The
	-- confirmation of whoever changed it waits too, so nobody can swap the offer and confirm in one move.
	if now - session.changedAt < self._settleSeconds then
		return { ok = false, reason = "too_soon" }
	end
	session.confirmed[userId] = true
	session.lastActivity = now
	return { ok = true, both = session.confirmed[session.a] == true and session.confirmed[session.b] == true }
end

function Trade.cancel(self: Machine, userId: any, id: any): any
	local session = find(self, id)
	if session == nil then
		return { ok = false, reason = "unknown_trade" }
	end
	if not participant(session, userId) then
		return { ok = false, reason = "not_participant" }
	end
	remove(self, session)
	return { ok = true, id = session.id, other = other(session, userId :: number) }
end

-- The player left the server: whatever they were in ends. Says who to tell.
function Trade.leave(self: Machine, userId: any): any
	local id = if isUserId(userId) then self._byUser[userId] else nil
	local session = if id ~= nil then self._sessions[id] else nil
	if session == nil then
		return { ok = false, reason = "no_trade" }
	end
	remove(self, session)
	return { ok = true, id = session.id, other = other(session, userId :: number) }
end

-- Closes the requests nobody answered and the trades nobody touched. Returns what it closed, so the service can tell both.
function Trade.expire(self: Machine): { any }
	local closed: { any } = {}
	local now = read(self._clock)
	if now == nil then
		return closed
	end
	for _, session in self._sessions do
		local reason: string? = nil
		if session.state == "pending" and now - session.createdAt > self._requestSeconds then
			reason = "expired"
		elseif session.state == "open" and now - session.lastActivity > self._idleSeconds then
			reason = "idle"
		end
		if reason ~= nil then
			table.insert(closed, { id = session.id, users = { session.a, session.b }, reason = reason })
		end
	end
	for _, entry in closed do
		local session = self._sessions[entry.id]
		if session ~= nil then
			remove(self, session)
		end
	end
	return closed
end

-- What `userId` may see of the trade: their side, the other side, who has confirmed and the revision to confirm. Copies,
-- so nothing a client does with it reaches the trade. nil for a stranger or an unknown trade.
function Trade.view(self: Machine, id: any, userId: any): any?
	local session = find(self, id)
	if session == nil or not participant(session, userId) then
		return nil
	end
	local them = other(session, userId :: number)
	-- Whole seconds before a confirmation counts (0 when it can be pressed now): a part of a second counts as one.
	local settle = 0
	local now = read(self._clock)
	if session.state == "open" and now ~= nil then
		settle = math.max(0, math.ceil(self._settleSeconds - (now - session.changedAt))) -- changedAt is -inf until an offer
	end
	return {
		id = session.id,
		settle = settle,
		state = session.state,
		partner = them,
		incoming = session.state == "pending" and userId == session.b,
		mine = copyList(session.offers[userId :: number]),
		theirs = copyList(session.offers[them]),
		myConfirmed = session.confirmed[userId :: number] == true,
		theirConfirmed = session.confirmed[them] == true,
		revision = session.revision,
	}
end

-- Where each offered fish is in `inventory` (by position), or nil when one is not there any more (or is not the same).
local function locate(inventory: { any }, offered: { Fish }): { number }?
	local positions: { number } = {}
	for _, fish in offered do
		local found: number? = nil
		for position, owned in inventory do
			if sameFish(owned, fish) then
				found = position
				break
			end
		end
		if found == nil then
			return nil
		end
		table.insert(positions, found)
	end
	return positions
end

local function usable(profile: any): boolean
	if type(profile) ~= "table" or type(profile.inventory) ~= "table" then
		return false
	end
	for _, owned in profile.inventory do
		if not isFish(owned) then
			return false
		end
	end
	return true
end

-- The swap. `profiles` is { [userId] = profile } for both players; `opts` may hold `infinite = { [userId] = boolean }`
-- (the InfiniteStorage pass), `inventoryCap` and `hardCap`. Everything is checked before anything changes; then both
-- inventories change, or neither does. On success the trade is over and `moved` says which fish ids each player gave.
function Trade.swap(self: Machine, id: any, profiles: any, opts: any): any
	local session = find(self, id)
	if session == nil then
		return { ok = false, reason = "unknown_trade" }
	end
	if session.state ~= "open" then
		return { ok = false, reason = "wrong_state" }
	end
	if session.confirmed[session.a] ~= true or session.confirmed[session.b] ~= true then
		return { ok = false, reason = "not_both_confirmed" }
	end
	local options = if type(opts) == "table" then opts else {}
	if type(profiles) ~= "table" then
		return { ok = false, reason = "corrupt_profile" }
	end
	local profileA, profileB = profiles[session.a], profiles[session.b]
	if not usable(profileA) or not usable(profileB) then
		return { ok = false, reason = "corrupt_profile" }
	end
	local inventoryA: { any }, inventoryB: { any } = profileA.inventory, profileB.inventory

	-- Every offered fish is still where it was, and is the same fish. If not, the trade is over.
	local positionsA = locate(inventoryA, session.offers[session.a])
	local positionsB = locate(inventoryB, session.offers[session.b])
	if positionsA == nil or positionsB == nil then
		remove(self, session)
		return { ok = false, reason = "offer_changed" }
	end

	-- Room for what each side gets. A trade may not make a backpack that is over the cap any fuller.
	local cap = if isFiniteNumber(options.inventoryCap) then options.inventoryCap else EconomyConfig.inventoryCap
	local hardCap = if isFiniteNumber(options.hardCap) then options.hardCap else Profile.HARD_INVENTORY_CAP
	local infinite: any = if type(options.infinite) == "table" then options.infinite else {}
	for _, side in
		{
			{ session.a, #inventoryA, #positionsA, #positionsB },
			{ session.b, #inventoryB, #positionsB, #positionsA },
		}
	do
		local userId, before, gives, gets = side[1], side[2], side[3], side[4]
		local after = before - gives + gets
		if after > hardCap or (after > before and infinite[userId] ~= true and after > cap) then
			clearConfirmations(session) -- they must look again and confirm again
			return { ok = false, reason = "inventory_full" }
		end
	end

	-- Nobody may end up with two fish under one id.
	local function clashes(inventory: { any }, giving: { number }, incoming: { Fish }): boolean
		local leaving: { [number]: boolean } = {}
		for _, position in giving do
			leaving[position] = true
		end
		for _, fish in incoming do
			for position, owned in inventory do
				if not leaving[position] and owned.id == fish.id then
					return true
				end
			end
		end
		return false
	end
	if
		clashes(inventoryA, positionsA, session.offers[session.b])
		or clashes(inventoryB, positionsB, session.offers[session.a])
	then
		remove(self, session)
		return { ok = false, reason = "duplicate_fish" }
	end

	-- Build both results first, then replace the contents of both inventories (no yield in between).
	local function rebuilt(inventory: { any }, giving: { number }, receiving: { any }): { any }
		local leaving: { [number]: boolean } = {}
		for _, position in giving do
			leaving[position] = true
		end
		local result: { any } = {}
		for position, owned in inventory do
			if not leaving[position] then
				table.insert(result, owned)
			end
		end
		for _, owned in receiving do
			table.insert(result, owned)
		end
		return result
	end
	local fromA: { any } = {}
	for _, position in positionsA do
		table.insert(fromA, inventoryA[position])
	end
	local fromB: { any } = {}
	for _, position in positionsB do
		table.insert(fromB, inventoryB[position])
	end
	local newA = rebuilt(inventoryA, positionsA, fromB)
	local newB = rebuilt(inventoryB, positionsB, fromA)
	table.clear(inventoryA)
	for _, owned in newA do
		table.insert(inventoryA, owned)
	end
	table.clear(inventoryB)
	for _, owned in newB do
		table.insert(inventoryB, owned)
	end

	local moved: { [number]: { string } } = { [session.a] = {}, [session.b] = {} }
	for _, owned in fromA do
		table.insert(moved[session.a], owned.id)
	end
	for _, owned in fromB do
		table.insert(moved[session.b], owned.id)
	end
	remove(self, session)
	return { ok = true, moved = moved }
end

-- The short message (Spanish, shown as a toast through the Notice remote) for a refusal or an ending the player can act on,
-- or nil for what they did not cause and cannot fix (a bad id, a bad profile, a reason nobody knows).
local NOTICES: { [string]: { string } } = {
	self = { "No puedes intercambiar contigo mismo.", "warning" },
	busy = { "Ese jugador, o tú, ya está en un intercambio.", "warning" },
	expired = { "La solicitud de intercambio expiró.", "warning" },
	fish_not_owned = { "Alguno de esos peces ya no está en tu mochila.", "warning" },
	inventory_full = { "A alguien no le caben los peces: revisen y confirmen otra vez.", "warning" },
	offer_changed = { "Se canceló el intercambio: un pez ya no estaba disponible.", "warning" },
	empty_trade = { "Ofrece al menos un pez para poder confirmar.", "warning" },
	stale_revision = { "La oferta cambió: revísala y confirma otra vez.", "warning" },
	declined = { "Rechazaron tu solicitud de intercambio.", "warning" },
	cancelled = { "El intercambio se canceló.", "warning" },
	partner_left = { "Tu compañero salió del servidor: se canceló el intercambio.", "warning" },
	idle = { "El intercambio se cerró por inactividad.", "warning" },
	offline = { "Ese jugador ya no está en el servidor.", "warning" },
	done = { "Intercambio completado.", "success" },
}

function Trade.notice(reason: any): { text: string, tone: string }?
	if reason == "too_soon" then
		return { text = "La oferta acaba de cambiar: léela antes de confirmar.", tone = "warning" }
	end
	if reason == "too_many_fish" then
		return {
			text = string.format("Una oferta admite como máximo %d peces.", Trade.MAX_OFFER),
			tone = "warning",
		}
	end
	local entry = if type(reason) == "string" then NOTICES[reason] else nil
	if entry == nil then
		return nil
	end
	return { text = entry[1], tone = entry[2] }
end

-- How many fish a list holds and what they are worth together: the two totals the trade screen shows next to Confirm so a
-- player sees what they give against what they receive. Rows that are not fish are skipped.
function Trade.totals(list: any): { count: number, value: number }
	local count, value = 0, 0
	if type(list) == "table" then
		for _, entry in list do
			if isFish(entry) then
				count += 1
				value += entry.value
			end
		end
	end
	return { count = count, value = value }
end

-- Who to save first after a swap: the player who gave the most value (the asker on a tie). The two profiles are two
-- DataStore keys written one after the other, so a crash between them must lose a trade rather than copy a fish: saving
-- the giver first means the worst case is that the receiver's gift is not saved yet. Returns { first, second }.
function Trade.saveOrder(aId: number, bId: number, offerA: any, offerB: any): { number }
	if Trade.totals(offerB).value > Trade.totals(offerA).value then
		return { bId, aId }
	end
	return { aId, bId }
end

-- True when the profile's carried fish is one of the fish that just left it: its owner must stop carrying it.
function Trade.carriedLost(profile: any, moved: any): boolean
	if type(profile) ~= "table" or type(profile.carried) ~= "string" or type(moved) ~= "table" then
		return false
	end
	return table.find(moved, profile.carried) ~= nil
end

return Trade
