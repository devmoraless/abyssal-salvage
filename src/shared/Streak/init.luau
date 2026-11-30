--!strict
-- The 7-day daily streak (spec.md, Events and retention; GDD section 2.D). Pure: the time is passed in, so Lune tests it
-- with fixed moments and StreakService passes os.time() (UTC seconds). Nothing here reads a clock or a Roblox service.
--
--   Streak.status(streak, now)  -> { canClaim, nextDay, reason? }     what a claim would do right now
--   Streak.claim(profile, now)  -> { ok, day, reward } | { ok = false, reason }
--   Streak.view(streak, now)    -> { canClaim, nextDay, reward, rows }  what the screen draws
--
-- The profile keeps `streak = { day: 0..7, lastUtcDay }`: `day` is the last day claimed (0 = never) and `lastUtcDay` is the
-- UTC day number (days since 1970-01-01) of that claim. The rules, by how many UTC days have passed since the last claim:
--   0 days  already claimed today: nothing to claim (the same day claims once)
--   1 day   consecutive: the next day of the week, and after day 7 it wraps to day 1
--   2+ days a missed day: the streak restarts at day 1
-- The UTC day number is what counts, not 24 hours: 23:59 UTC and 00:01 UTC are different days.
-- The rewards are EconomyConfig.streakRewards, seven positive numbers that grow (TO VALIDATE: the GDD gives none).
local EconomyConfig = require("./Config/EconomyConfig")

export type Status = { canClaim: boolean, nextDay: number, reason: string? }
export type ClaimResult = { ok: true, day: number, reward: number } | { ok: false, reason: string }
export type Row = { day: number, reward: number, state: string } -- state: claimed | today | upcoming
export type View = { canClaim: boolean, nextDay: number, reward: number, rows: { Row } }

local Streak = {}

Streak.DAY_SECONDS = 86400
Streak.DAYS = 7

local function isFiniteNumber(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

local function isWholeNumber(value: any): boolean
	return isFiniteNumber(value) and value % 1 == 0
end

-- The UTC day number of a time in seconds, or nil when it is not a usable time.
function Streak.utcDay(now: any): number?
	if not isFiniteNumber(now) or now < 0 then
		return nil
	end
	return math.floor(now / Streak.DAY_SECONDS)
end

local function reward(day: number): number
	return EconomyConfig.streakRewards[day] or 0
end

-- Is this a streak the rules can work with? A day 0..7 and a last UTC day that is a whole number of days, not negative.
local function isValid(streak: any): boolean
	return type(streak) == "table"
		and isWholeNumber(streak.day)
		and streak.day >= 0
		and streak.day <= Streak.DAYS
		and isWholeNumber(streak.lastUtcDay)
		and streak.lastUtcDay >= 0
end

function Streak.status(streak: any, now: any): Status
	local today = Streak.utcDay(now)
	if today == nil then
		return { canClaim = false, nextDay = 1, reason = "bad_clock" }
	end
	if not isValid(streak) then
		return { canClaim = false, nextDay = 1, reason = "corrupt_streak" }
	end
	local day: number = streak.day
	local gap = today - streak.lastUtcDay
	if gap < 0 then
		-- The last claim is dated after today: a clock that went backwards. Pay nothing rather than pay twice.
		return { canClaim = false, nextDay = day % Streak.DAYS + 1, reason = "future" }
	elseif gap == 0 and day > 0 then
		return { canClaim = false, nextDay = day % Streak.DAYS + 1, reason = "already_claimed" }
	elseif gap == 1 and day > 0 then
		return { canClaim = true, nextDay = day % Streak.DAYS + 1 }
	end
	return { canClaim = true, nextDay = 1 } -- never claimed, or a missed day
end

-- Pays today's reward once and moves the streak. Every check comes before the first change, so a refusal leaves the
-- profile untouched.
function Streak.claim(profile: any, now: any): ClaimResult
	if type(profile) ~= "table" or not isFiniteNumber(profile.coins) or type(profile.streak) ~= "table" then
		return { ok = false, reason = "corrupt_profile" }
	end
	local status = Streak.status(profile.streak, now)
	if not status.canClaim then
		return { ok = false, reason = status.reason or "already_claimed" }
	end
	local today = Streak.utcDay(now) :: number
	local paid = reward(status.nextDay)
	profile.coins += paid
	profile.streak.day = status.nextDay
	profile.streak.lastUtcDay = today
	return { ok = true, day = status.nextDay, reward = paid }
end

-- The short message (Spanish, shown as a toast through the Notice remote) for a refused claim, or nil when there is nothing
-- to tell the player. A successful claim has its own message, built from the result.
function Streak.refusalNotice(reason: any): { text: string, tone: string }?
	if reason == "already_claimed" then
		return { text = "Ya reclamaste tu recompensa de hoy. Vuelve mañana.", tone = "warning" }
	end
	return nil
end

function Streak.claimedNotice(result: any): { text: string, tone: string }?
	if type(result) ~= "table" or result.ok ~= true then
		return nil
	end
	return { text = string.format("Racha diaria, día %d: +$%d.", result.day, result.reward), tone = "success" }
end

-- What the screen draws: seven rows (claimed, today, upcoming), whether the button works, and the hero reward (today's
-- when it can be claimed, tomorrow's once it was). A corrupt streak draws seven upcoming rows and cannot claim.
function Streak.view(streak: any, now: any): View
	local status = Streak.status(streak, now)
	local claimedUpTo = 0
	if isValid(streak) then
		claimedUpTo = if status.canClaim then status.nextDay - 1 else streak.day :: number
		if status.canClaim and status.nextDay == 1 then
			claimedUpTo = 0 -- a fresh week (after day 7, a missed day or the first ever claim)
		end
	end
	local rows: { Row } = {}
	for day = 1, Streak.DAYS do
		local state = "upcoming"
		if day <= claimedUpTo then
			state = "claimed"
		elseif status.canClaim and day == status.nextDay then
			state = "today"
		end
		table.insert(rows, { day = day, reward = reward(day), state = state })
	end
	return { canClaim = status.canClaim, nextDay = status.nextDay, reward = reward(status.nextDay), rows = rows }
end

return Streak
