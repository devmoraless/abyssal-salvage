--!strict
-- The Global Sonar Totem (spec.md, Events; GDD sections 2.C and 4). Pure: the clock is passed in, so Lune tests it with a
-- clock it moves by hand and TotemService passes the server's. Numbers come from Config/EventsConfig.totem.
--
--   local totem = Totem.new(clock)
--   totem:activate("Ana")            -> endsAt?     starts the buff, or adds one duration to the running one (a product)
--   totem:buy(profile, "Ana")        -> result      the same, paid with coins: checks first, charges once, then activates
--   totem:isActive() / :bonuses()    -> what FishingService asks before a roll: { luck, biteSpeed }, fractions
--   totem:state()                    -> ServerEventState with only the totem field ({} while it is off)
--
-- One activation lasts `durationSeconds`; a second one adds another full duration on top and the latest benefactor is the
-- one announced. `endsAt` is on the clock that was passed in (the server passes Workspace:GetServerTimeNow(), which the
-- clients share).
local EventsConfig = require("./Config/EventsConfig")

export type Clock = () -> number
export type BuyResult = { ok: true, paid: number, endsAt: number } | { ok: false, reason: string }
export type Bonuses = { luck: number, biteSpeed: number }
export type State = { totem: { endsAt: number, by: string }? }

local Totem = {}
Totem.__index = Totem

export type Machine = typeof(setmetatable({} :: { _clock: Clock, _endsAt: number?, _by: string? }, Totem))

-- TO VALIDATE (spec.md, open questions: "the Totem's coin price", a human decides). EventsConfig.totem.coinPrice wins as
-- soon as someone adds it there; until then this keeps the totem buyable and testable.
-- How 300 was chosen, from the game's own numbers (expected coins per catch from the real spawn weights, about 2 catches
-- a minute): zone 1 pays about 75 per catch, zone 2 about 320, zone 3 about 1,840. The totem lifts a player's income by
-- about 20 % for 15 minutes (luck +15 % in zone 1 and +11 % in zone 2, plus faster bites), so 300 coins is paid back in
-- about 10 minutes by a lone zone 1 player, sooner with more players or in the deeper zones. It costs two and a half
-- Titanium Harpoons (120) and a little less than the Bioluminescent one (350). Because the price is a small fraction of a
-- deep-zone catch, MAX_BUFF_SECONDS keeps anyone from holding the buff on all the time.
Totem.DEFAULT_COIN_PRICE = 300

-- The most buff time the server can hold ahead of now: one hour, four activations. A human asked for this limit.
Totem.MAX_BUFF_SECONDS = 60 * 60

Totem.MAX_NAME_LENGTH = 32

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- The clock's reading, or nil when it is not a usable number (NaN, infinite, not a number, or a clock that throws).
local function read(clock: Clock): number?
	local ok, value = pcall(clock)
	if not ok or not isFiniteNumber(value) then
		return nil
	end
	return value
end

-- What it costs in coins: `EventsConfig.totem.coinPrice` when it is a positive finite number, else the default.
function Totem.coinPrice(): number
	local configured: any = (EventsConfig.totem :: any).coinPrice
	if isFiniteNumber(configured) and configured > 0 then
		return configured
	end
	return Totem.DEFAULT_COIN_PRICE
end

-- The benefactor's name as the chat shows it: plain text, trimmed, at most MAX_NAME_LENGTH characters, never empty.
function Totem.cleanName(name: any): string?
	if type(name) ~= "string" then
		return nil
	end
	-- Control characters (newlines, escapes) and the characters rich text uses (< > &) never reach the chat.
	local plain = string.gsub(name, "[%c<>&]", "")
	local trimmed = string.match(plain, "^%s*(.-)%s*$") :: string
	if trimmed == "" then
		return nil
	end
	local length = utf8.len(trimmed)
	if length == nil then
		return string.sub(trimmed, 1, Totem.MAX_NAME_LENGTH) -- invalid UTF-8: cut by bytes
	end
	if length <= Totem.MAX_NAME_LENGTH then
		return trimmed
	end
	return string.sub(trimmed, 1, utf8.offset(trimmed, Totem.MAX_NAME_LENGTH + 1) - 1)
end

-- The short message (Spanish, shown as a toast through the Notice remote) for a refused coin activation, or nil for the
-- reasons the player did nothing to cause and cannot act on (a bad profile, an unusable clock).
function Totem.refusalNotice(reason: any): { text: string, tone: string }?
	if reason == "not_enough_coins" then
		return {
			text = string.format("No te alcanzan las monedas para el Tótem de Sonar (cuesta $%d).", Totem.coinPrice()),
			tone = "warning",
		}
	elseif reason == "buff_full" then
		local minutes = (Totem.MAX_BUFF_SECONDS - EventsConfig.totem.durationSeconds) // 60
		return {
			text = string.format(
				"El Tótem ya tiene una hora de energía: vuelve cuando queden %d minutos o menos.",
				minutes
			),
			tone = "warning",
		}
	end
	return nil
end

function Totem.new(clock: Clock): Machine
	return setmetatable({ _clock = clock, _endsAt = nil, _by = nil }, Totem)
end

function Totem.isActive(self: Machine): boolean
	local now = read(self._clock)
	return now ~= nil and self._endsAt ~= nil and now < self._endsAt
end

function Totem.bonuses(self: Machine): Bonuses
	if not self:isActive() then
		return { luck = 0, biteSpeed = 0 }
	end
	return { luck = EventsConfig.totem.luckBonus, biteSpeed = EventsConfig.totem.biteSpeedBonus }
end

function Totem.state(self: Machine): State
	if not self:isActive() or self._endsAt == nil or self._by == nil then
		return {}
	end
	return { totem = { endsAt = self._endsAt, by = self._by } }
end

-- Would one more activation add a full duration without going past MAX_BUFF_SECONDS ahead of now? Nothing running always
-- can. There are no partial extensions: nobody pays a full price for a few seconds of buff.
function Totem.canExtend(self: Machine): boolean
	local now = read(self._clock)
	if now == nil then
		return false
	end
	local endsAt = self._endsAt
	if endsAt == nil or now >= endsAt then
		return true
	end
	return (endsAt - now) + EventsConfig.totem.durationSeconds <= Totem.MAX_BUFF_SECONDS
end

-- Starts the buff now, or adds one duration to the running one. Returns when it ends, or nil when nothing was applied:
-- an unusable name or clock, or a buff already too full to take another full duration (nothing changes then). The caller
-- has already decided this activation is paid for, so it must not report a purchase granted when this returns nil.
function Totem.activate(self: Machine, by: any): number?
	local name = Totem.cleanName(by)
	local now = read(self._clock)
	if name == nil or now == nil or not self:canExtend() then
		return nil
	end
	local lasts = EventsConfig.totem.durationSeconds
	local running = self._endsAt ~= nil and now < self._endsAt
	local endsAt = if running then (self._endsAt :: number) + lasts else now + lasts
	self._endsAt = endsAt
	self._by = name
	return endsAt
end

-- Pays for an activation with coins. Every check comes before the first change, so a refusal leaves the profile and the
-- buff untouched; the profile is charged exactly once.
function Totem.buy(self: Machine, profile: any, by: any): BuyResult
	if Totem.cleanName(by) == nil then
		return { ok = false, reason = "bad_name" }
	end
	if type(profile) ~= "table" or not isFiniteNumber(profile.coins) then
		return { ok = false, reason = "corrupt_profile" }
	end
	if read(self._clock) == nil then
		return { ok = false, reason = "unavailable" }
	end
	local price = Totem.coinPrice()
	if not self:canExtend() then
		return { ok = false, reason = "buff_full" } -- before the coins are even looked at: a full buff takes no payment
	end
	if profile.coins < price then
		return { ok = false, reason = "not_enough_coins" }
	end
	local endsAt = self:activate(by)
	if endsAt == nil then
		return { ok = false, reason = "unavailable" }
	end
	profile.coins -= price
	return { ok = true, paid = price, endsAt = endsAt }
end

-- Tells everyone an activation happened, protected: `tell(name)` is glue (a remote, a chat message, a visual) and may
-- throw. The activation is already applied and paid for by then, so a throw is warned and swallowed, never raised: a
-- raise would make the caller answer "not processed" and the retry would grant the same payment twice.
function Totem.announce(tell: (name: string) -> (), name: string, warn: ((message: string) -> ())?)
	local ok, problem = pcall(tell, name)
	if not ok and warn ~= nil then
		pcall(warn, string.format("[Totem] the announcement for %s failed: %s", name, tostring(problem)))
	end
end

-- The Developer Product path in the order that matters: apply first, then tell. Returns what `activate` returns (nil
-- when nothing was applied; then nothing is announced). `tell` receives the cleaned benefactor name and cannot make
-- this throw or undo what was applied.
function Totem.activateThenTell(
	self: Machine,
	by: any,
	tell: (name: string) -> (),
	warn: ((message: string) -> ())?
): number?
	local endsAt = self:activate(by)
	local name = Totem.cleanName(by)
	if endsAt ~= nil and name ~= nil then
		Totem.announce(tell, name, warn)
	end
	return endsAt
end

return Totem
