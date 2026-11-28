--!strict
-- Pure rules of the display pedestals (spec.md, Status; GDD section 2.B): who holds which of the 12 pedestals, which
-- fish is a player's "best trophy", what the BillboardGui says, and who is owed a tip at a given time.
-- PedestalService does the engine part (remotes, prompts, models, the timer) and trusts only these answers.
-- No engine service and no Theme here (Theme builds Color3 at require time): the clock is injected, and the service
-- brings the colors.
--
-- Decisions (the spec leaves them open):
--   * Best trophy = the HEAVIEST fish the player still owns (profile.inventory). The game's status is weight: the
--     records, the leaderboard and the card all rank by kg. A record whose fish was sold cannot be shown.
--   * A player holds at most one pedestal and must release it before claiming another.
--   * Tips are paid for exhibiting a catch (GDD: "Exhibir una captura otorga propinas"): an empty pedestal earns
--     nothing. One tip per whole interval with a trophy up; a late timer pays one tip, never a burst; every claim
--     starts a new interval, so claiming and releasing can only earn less than holding.
local CreaturesConfig = require("./Config/CreaturesConfig")
local EconomyConfig = require("./Config/EconomyConfig")
local MutationsConfig = require("./Config/MutationsConfig")

export type Budget = { calls: number, window: number }
export type Result = { ok: boolean, index: number?, reason: string?, suspicious: boolean? }
export type Tip = { userId: number, index: number, coins: number }
export type Card = { name: string, mutation: string, weight: string, owner: string, mutationId: string }
-- What the board keeps for a player while they hold a pedestal. tipDueAt is nil while no trophy is up.
type Holder = { index: number, trophyId: string?, tipDueAt: number? }

local Pedestals = {}
Pedestals.__index = Pedestals

export type Board = typeof(setmetatable(
	{} :: {
		_clock: () -> number,
		_owners: { [number]: number }, -- pedestal index -> userId
		_holders: { [number]: Holder }, -- userId -> what they hold
	},
	Pedestals
))

Pedestals.COUNT = EconomyConfig.pedestalCount -- GDD section 2.B: 12
Pedestals.TIP_COINS = EconomyConfig.pedestalTip.coins -- TO VALIDATE (EconomyConfig)
Pedestals.TIP_SECONDS = EconomyConfig.pedestalTip.everySeconds -- TO VALIDATE (EconomyConfig)
-- TO VALIDATE: how far (studs, character root to the pedestal's centre) a player may be to claim. A pedestal is 5
-- studs wide and its prompt opens at PROMPT_DISTANCE; the margin covers lag between the client and the server.
Pedestals.CLAIM_DISTANCE = 16
Pedestals.PROMPT_DISTANCE = 10
-- TO VALIDATE: how often the service looks for a new best fish and for tips that are due.
Pedestals.TICK_SECONDS = 2
-- Budgets per player and remote (RateLimit). Over budget the call is dropped. The prompt shares them.
Pedestals.RATE_LIMITS = {
	ClaimPedestal = { calls = 4, window = 10 },
	ReleasePedestal = { calls = 4, window = 10 },
} :: { [string]: Budget }

-- Player-visible text is Spanish (the GDD's language). Mutation names are GDD section 3.C.
Pedestals.CLAIM_TEXT = "Reclamar"
Pedestals.RELEASE_TEXT = "Liberar"
Pedestals.PROMPT_OBJECT_TEXT = "Pedestal"
Pedestals.EMPTY_TEXT = "Sin trofeo"
local MUTATION_LABEL = "Mutación: "
local OWNER_LABEL = "Dueño: "
local UNKNOWN_OWNER = "Jugador"
local MUTATION_NAMES: { [string]: string } = {
	Normal = "Normal",
	Bioluminescent = "Bioluminiscente",
	Corrupt = "Corrupto",
	Colossal = "Colosal",
}
-- A Roblox display name has at most 20 characters; anything much longer is not one.
local MAX_NAME_CHARACTERS = 40

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- True only for an integer from 1 to COUNT. Everything a client can send instead (nil, a string, a fraction, NaN,
-- infinity, a table) is false.
function Pedestals.validIndex(value: any): boolean
	return isFiniteNumber(value) and value % 1 == 0 and value >= 1 and value <= Pedestals.COUNT
end

local function withinReach(distance: any): boolean
	return isFiniteNumber(distance) and distance >= 0 and distance <= Pedestals.CLAIM_DISTANCE
end

local function isShowable(fish: any): boolean
	return type(fish) == "table"
		and type(fish.id) == "string"
		and fish.id ~= ""
		and type(fish.speciesId) == "string"
		and type(fish.mutationId) == "string"
		and isFiniteNumber(fish.kg)
		and fish.kg > 0
end

-- The fish a pedestal shows: the heaviest one in the inventory; on a tie the more valuable, then the lower id, so
-- the answer never depends on the order of the inventory. nil when there is nothing to show. Read from the server's
-- profile only: the client never says which fish is its trophy.
function Pedestals.bestTrophy(profile: any): any
	if type(profile) ~= "table" or type(profile.inventory) ~= "table" then
		return nil
	end
	local best: any = nil
	local bestValue = 0
	for _, fish in profile.inventory do
		if isShowable(fish) then
			local value = if isFiniteNumber(fish.value) then fish.value else 0
			if
				best == nil
				or fish.kg > best.kg
				or (fish.kg == best.kg and (value > bestValue or (value == bestValue and fish.id < best.id)))
			then
				best, bestValue = fish, value
			end
		end
	end
	return best
end

-- The four lines of the BillboardGui (fish nil: an empty pedestal that still names its owner). `ownerName` is the player's own text: it is returned as it is, and the service
-- shows it on labels with RichText off. mutationId is a key of Theme.mutation.
function Pedestals.display(fish: any, ownerName: any): Card
	local owner = UNKNOWN_OWNER
	if type(ownerName) == "string" and ownerName ~= "" then
		local characters = utf8.len(ownerName)
		if characters ~= nil and characters <= MAX_NAME_CHARACTERS then
			owner = ownerName
		end
	end
	if type(fish) ~= "table" then
		-- A claimed pedestal with nothing to show yet: the sign still says whose it is.
		return {
			name = Pedestals.EMPTY_TEXT,
			mutation = "",
			weight = "",
			owner = OWNER_LABEL .. owner,
			mutationId = "Normal",
		}
	end
	local species = CreaturesConfig.byId[fish.speciesId]
	local speciesName = if species then species.name else (string.gsub(tostring(fish.speciesId), "(%l)(%u)", "%1 %2"))
	local mutationId = if MutationsConfig.byId[fish.mutationId] then fish.mutationId else "Normal"
	local kg = if isFiniteNumber(fish.kg) then fish.kg else 0
	return {
		name = speciesName,
		mutation = MUTATION_LABEL .. (MUTATION_NAMES[mutationId] or MutationsConfig.byId[mutationId].name),
		weight = (string.gsub(string.format("%.1f", kg), "%.", ",")) .. " kg",
		owner = OWNER_LABEL .. owner,
		mutationId = mutationId,
	}
end

-- Adds `coins` to the live profile (the table DataService.get returns: services change it in place and the
-- auto-save persists it). Only a positive whole amount, only onto usable coins; false means nothing changed.
function Pedestals.credit(profile: any, coins: any): boolean
	if type(profile) ~= "table" or not isFiniteNumber(profile.coins) or profile.coins < 0 then
		return false
	end
	if not isFiniteNumber(coins) or coins <= 0 or coins % 1 ~= 0 then
		return false
	end
	profile.coins += coins
	return true
end

function Pedestals.new(clock: () -> number): Board
	return setmetatable({ _clock = clock, _owners = {}, _holders = {} }, Pedestals)
end

function Pedestals.ownerOf(self: Board, index: number): number?
	return self._owners[index]
end

function Pedestals.pedestalOf(self: Board, userId: number): number?
	local holder = self._holders[userId]
	return if holder then holder.index else nil
end

function Pedestals.trophyOf(self: Board, userId: number): string?
	local holder = self._holders[userId]
	return if holder then holder.trophyId else nil
end

-- How many players the board keeps state for (the ones holding a pedestal, nobody else).
function Pedestals.tracked(self: Board): number
	local n = 0
	for _ in self._holders do
		n += 1
	end
	return n
end

-- `userId` asks for pedestal `index`, standing `distance` studs from it as the SERVER measured it. Refusals:
-- "invalid_index" (suspicious: no honest client sends it), "too_far" (also when the distance is unknown),
-- "already_yours", "has_pedestal" (release the other one first) and "taken".
function Pedestals.claim(self: Board, userId: number, index: any, distance: any): Result
	if not Pedestals.validIndex(index) then
		return { ok = false, reason = "invalid_index", suspicious = true }
	end
	if not withinReach(distance) then
		return { ok = false, reason = "too_far" }
	end
	local holder = self._holders[userId]
	if holder ~= nil then
		return { ok = false, reason = if holder.index == index then "already_yours" else "has_pedestal" }
	end
	if self._owners[index] ~= nil then
		return { ok = false, reason = "taken" }
	end
	self._owners[index] = userId
	self._holders[userId] = { index = index, trophyId = nil, tipDueAt = nil }
	return { ok = true, index = index }
end

local function free(self: Board, userId: number): number?
	local holder = self._holders[userId]
	if holder == nil then
		return nil
	end
	self._holders[userId] = nil
	if self._owners[holder.index] == userId then
		self._owners[holder.index] = nil
	end
	return holder.index
end

-- Only the owner releases a pedestal, and only the one they hold: the board decides who owns what, never the caller.
function Pedestals.release(self: Board, userId: number, index: any): Result
	if not Pedestals.validIndex(index) then
		return { ok = false, reason = "invalid_index", suspicious = true }
	end
	if self._owners[index] ~= userId then
		return { ok = false, reason = "not_owner" }
	end
	free(self, userId)
	return { ok = true, index = index }
end

-- The player left: frees their pedestal and forgets everything about them. Returns the pedestal freed, if any.
function Pedestals.leave(self: Board, userId: number): number?
	return free(self, userId)
end

-- Records which fish is up on the player's pedestal (nil: none). True when it changed, so the service rebuilds the
-- model only then. The tip interval starts when a trophy goes up on an empty pedestal; swapping one fish for
-- another keeps it. A player with no pedestal shows nothing and gets no state.
function Pedestals.setTrophy(self: Board, userId: number, fishId: string?): boolean
	local holder = self._holders[userId]
	if holder == nil or holder.trophyId == fishId then
		return false
	end
	if fishId == nil then
		holder.tipDueAt = nil
	elseif holder.trophyId == nil then
		holder.tipDueAt = self._clock() + Pedestals.TIP_SECONDS
	end
	holder.trophyId = fishId
	return true
end

-- The tips due now, each at most once: the schedule moves on BEFORE the caller pays, so a failed payment loses one
-- tip instead of ever paying one twice. An owner whose tip is several intervals late gets a single tip and waits a
-- whole interval for the next.
function Pedestals.collectTips(self: Board): { Tip }
	local now = self._clock()
	local tips: { Tip } = {}
	for index = 1, Pedestals.COUNT do
		local userId = self._owners[index]
		local holder = if userId then self._holders[userId] else nil
		local dueAt = if holder then holder.tipDueAt else nil
		if userId and holder and dueAt and dueAt <= now then
			local nextDue = dueAt + Pedestals.TIP_SECONDS
			holder.tipDueAt = if nextDue <= now then now + Pedestals.TIP_SECONDS else nextDue
			table.insert(tips, { userId = userId, index = index, coins = Pedestals.TIP_COINS })
		end
	end
	return tips
end

return Pedestals
