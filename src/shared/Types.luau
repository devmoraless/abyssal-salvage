--!strict
-- Owner: the contracts task. Shared types. Profile v1 comes from plan.md section Data; every later change to
-- PlayerData bumps `version` and ships a migration plus a Lune test that loads every older version.

-- One caught fish. `value` is the sale price already multiplied by mutation and weight, decided on the server.
export type FishInstance = {
	id: string,
	speciesId: string,
	kg: number,
	mutationId: string,
	value: number,
	caughtAt: number, -- os.time(), UTC seconds
}

export type BestiaryEntry = {
	count: number,
	mutations: { [string]: boolean }, -- mutationId -> true once caught
}

export type PlayerData = {
	version: number, -- 1
	coins: number,
	harpoonLevel: number, -- 1..5
	inventory: { FishInstance }, -- capped by EconomyConfig.inventoryCap unless InfiniteStorage
	carried: string?, -- FishInstance id
	records: { [string]: number }, -- speciesId -> heaviest kg
	bestiary: { [string]: BestiaryEntry },
	streak: { day: number, lastUtcDay: number }, -- day 0..7
	purchases: { [string]: boolean }, -- purchaseId -> true (ProcessReceipt idempotency)
	stats: { totalCatches: number, heaviestKg: number },
}

-- What EventStateChanged sends: a field is nil while that event is not running.
export type ServerEventState = {
	crimsonTide: { endsAt: number }?,
	totem: { endsAt: number, by: string }?,
	merchant: { endsAt: number, stock: { [string]: number } }?,
}

-- A service or controller module returns this. The Loader (src/shared/Loader) calls every Init(deps) by Priority
-- (lower first), then every Start(). `deps` holds every other service by name: never require another service.
export type Service = {
	Priority: number?,
	Init: ((deps: { [string]: Service }) -> ())?,
	Start: (() -> ())?,
}

return {}
