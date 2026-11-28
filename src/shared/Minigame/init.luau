--!strict
-- The extraction minigame (spec.md, Minigame; GDD section 1, step 3): hold to raise a visor along a track and keep it over
-- a moving target until the progress fills. Pure: `step` takes the elapsed time and whether the player is holding, and
-- the random source is injected, so Lune tests it. The client (FishingController) calls it every frame and sends
-- SubmitExtraction when `done` turns true; the server does not trust that, it only accepts it 2.0 s or more after the bite.
--
-- The track runs from 0 (bottom) to 1 (top). `bar` is the CENTER of the visor, `barSize` its length, `target` the
-- anomaly's position. The visor overlaps the target when they are less than half a visor apart.
local Minigame = {}

export type Random = { NextNumber: (self: any) -> number }
export type State = {
	difficulty: number,
	barSize: number,
	bar: number,
	target: number,
	targetVelocity: number, -- signed, track lengths per second
	turnIn: number, -- seconds until the target picks a new direction and speed
	progress: number, -- 0..1
	done: boolean,
	random: Random,
}

-- TO VALIDATE: the spec fixes the behavior, not the numbers. All of them are per second, in track lengths.
Minigame.BAR_SIZE = 0.2 -- visor length with no bonus
Minigame.MAX_BAR_SIZE = 0.9
Minigame.RISE_SPEED = 0.9 -- while the player holds
Minigame.FALL_SPEED = 0.7 -- while they do not
Minigame.TARGET_SPEED = 0.35 -- at difficulty 1; the target moves at TARGET_SPEED * difficulty (times a random 0.6 to 1.4)
Minigame.FILL_RATE = 0.22 -- progress gained per second while the visor overlaps the target
Minigame.DRAIN_RATE = 0.12 -- progress lost per second while it does not
Minigame.MAX_STEP = 0.1 -- a longer frame is capped, so a hitch cannot teleport anything
-- The fastest anyone can finish, with a perfect overlap from the first moment. It must stay well above the 2.0 s the
-- server demands after the bite (Fishing.MIN_EXTRACT_SECONDS), or an honest extraction would be refused and flagged.
Minigame.MIN_SECONDS_TO_FILL = 1 / Minigame.FILL_RATE
local TURN_MIN, TURN_MAX = 0.6, 1.8 -- seconds between changes of the target's course

local function isFinite(value: any): boolean
	return type(value) == "number" and value == value and value > -math.huge and value < math.huge
end

-- The visor length for a harpoon's visor bonus (EquipmentConfig viewerBonus, a fraction: 0.16 is +16 %). A bonus that is
-- not a number, or is negative, counts as none; the result is capped so a hostile value cannot make the game trivial.
function Minigame.barSizeFor(visorBonus: number): number
	local bonus = if isFinite(visorBonus) and visorBonus > 0 then visorBonus else 0
	return math.min(Minigame.BAR_SIZE * (1 + bonus), Minigame.MAX_BAR_SIZE)
end

-- A new game. opts: difficulty (the species' number, 0.85 to 2.25), visorBonus, random. The rest are for tests, which
-- need a target that stands still: bar, target, progress, targetVelocity, turnIn.
function Minigame.new(opts: {
	difficulty: number,
	visorBonus: number?,
	random: Random,
	bar: number?,
	target: number?,
	progress: number?,
	targetVelocity: number?,
	turnIn: number?,
}): State
	local barSize = Minigame.barSizeFor(opts.visorBonus or 0)
	local half = barSize / 2
	return {
		difficulty = if isFinite(opts.difficulty) and opts.difficulty > 0 then opts.difficulty else 1,
		barSize = barSize,
		bar = math.clamp(opts.bar or 0.3, half, 1 - half),
		target = math.clamp(opts.target or 0.5, 0, 1),
		targetVelocity = opts.targetVelocity or 0,
		turnIn = opts.turnIn or 0, -- 0: the first step picks the first course
		progress = math.clamp(opts.progress or 0, 0, 1),
		done = false,
		random = opts.random,
	}
end

-- Advances the game by `dt` seconds. `holding` is mouse button 1, a touch or the Space bar. Returns the same state.
function Minigame.step(state: State, dt: number, holding: boolean): State
	if not isFinite(dt) or dt <= 0 or state.done then
		return state
	end
	dt = math.min(dt, Minigame.MAX_STEP)
	local half = state.barSize / 2

	-- The visor: up while held, down while not, always fully on the track.
	local velocity = if holding then Minigame.RISE_SPEED else -Minigame.FALL_SPEED
	state.bar = math.clamp(state.bar + velocity * dt, half, 1 - half)

	-- The target: it keeps a course for a while, then picks a new direction and speed; it bounces off the ends.
	state.turnIn -= dt
	if state.turnIn <= 0 then
		local direction = if state.random:NextNumber() < 0.5 then -1 else 1
		local speed = Minigame.TARGET_SPEED * state.difficulty * (0.6 + 0.8 * state.random:NextNumber())
		state.targetVelocity = direction * speed
		state.turnIn = TURN_MIN + (TURN_MAX - TURN_MIN) * state.random:NextNumber()
	end
	state.target += state.targetVelocity * dt
	if state.target < 0 then
		state.target = -state.target
		state.targetVelocity = math.abs(state.targetVelocity)
	elseif state.target > 1 then
		state.target = 2 - state.target
		state.targetVelocity = -math.abs(state.targetVelocity)
	end
	state.target = math.clamp(state.target, 0, 1)

	-- The progress: up while the visor covers the target, down (never below 0) while it does not.
	if math.abs(state.target - state.bar) <= half then
		state.progress = math.min(1, state.progress + Minigame.FILL_RATE * dt)
	else
		state.progress = math.max(0, state.progress - Minigame.DRAIN_RATE * dt)
	end
	if state.progress >= 1 then
		state.done = true
	end
	return state
end

return Minigame
