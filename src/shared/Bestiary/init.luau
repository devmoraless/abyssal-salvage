--!strict
-- The bestiary's rules (GDD section 7, phase 4): which species the player has seen, with what count, record and
-- mutations, grouped by zone. Pure: it takes plain data in and gives plain tables out, so Lune tests it and the server and
-- the client share it.
--
--   Bestiary.snapshot(profile)            -> { [speciesId] = { count, record?, mutations } }  what the server sends
--   Bestiary.view(snapshot, selectedId?)  -> { zones, selected, hero, seenCount, total }      what the screen draws
--
-- The snapshot has only the species the player has caught (count above zero) and only what the screen needs: no coins,
-- no inventory. An unseen species is a silhouette: it shows "???", no rarity, no count, no record and no mutations, so
-- the screen cannot leak what the player has not found. Anything malformed in the data (NaN, a negative count, a bad
-- entry) counts as unseen or is left out; nothing here throws.
local CreaturesConfig = require("./Config/CreaturesConfig")
local MutationsConfig = require("./Config/MutationsConfig")

export type Mutation = { id: string, name: string, found: boolean }
export type Row = {
	id: string,
	seen: boolean,
	silhouette: boolean,
	name: string,
	rarity: string?,
	count: number,
	recordKg: number?,
	mutations: { Mutation },
	foundMutations: { string }, -- the names of the mutations found, in MutationsConfig order
}
export type Zone = { zone: number, name: string, rows: { Row } }
export type Hero = { speciesId: string, name: string, recordKg: number?, count: number, rarity: string }
export type View = { zones: { Zone }, selected: Row?, hero: Hero?, seenCount: number, total: number }

local Bestiary = {}

Bestiary.UNKNOWN_NAME = "???"
-- The names the screen shows for GDD zones 1 to 3 (the map calls them Arrecife, ZonaCrepuscular and Abismo).
Bestiary.ZONE_NAMES = { "Arrecife", "Zona Crepuscular", "Abismo" }

local function isPositiveNumber(value: any): boolean
	return type(value) == "number" and value == value and value > 0 and value < math.huge
end

-- The mutations marked true in `mutations`, only the ones MutationsConfig knows.
local function knownMutations(mutations: any): { [string]: boolean }
	local found: { [string]: boolean } = {}
	if type(mutations) == "table" then
		for _, mutation in MutationsConfig.list do
			if mutations[mutation.id] == true then
				found[mutation.id] = true
			end
		end
	end
	return found
end

-- What the server sends the client: only caught species, only count, record and found mutations.
function Bestiary.snapshot(profile: any): { [string]: any }
	local snapshot: { [string]: any } = {}
	if type(profile) ~= "table" or type(profile.bestiary) ~= "table" then
		return snapshot
	end
	local records: any = if type(profile.records) == "table" then profile.records else {}
	for _, species in CreaturesConfig.list do
		local entry = profile.bestiary[species.id]
		if type(entry) == "table" and isPositiveNumber(entry.count) then
			snapshot[species.id] = {
				count = math.floor(entry.count),
				record = if isPositiveNumber(records[species.id]) then records[species.id] else nil,
				mutations = knownMutations(entry.mutations),
			}
		end
	end
	return snapshot
end

local function rowFor(species: CreaturesConfig.Species, entry: any): Row
	local isSeen = type(entry) == "table" and isPositiveNumber(entry.count)
	if not isSeen then
		local none: { Mutation } = {}
		for _, mutation in MutationsConfig.list do
			table.insert(none, { id = mutation.id, name = Bestiary.UNKNOWN_NAME, found = false })
		end
		return {
			id = species.id,
			seen = false,
			silhouette = true,
			name = Bestiary.UNKNOWN_NAME,
			rarity = nil,
			count = 0,
			recordKg = nil,
			mutations = none,
			foundMutations = {},
		}
	end
	local found = knownMutations(entry.mutations)
	local mutations: { Mutation } = {}
	local names: { string } = {}
	for _, mutation in MutationsConfig.list do
		local isFound = found[mutation.id] == true
		table.insert(mutations, { id = mutation.id, name = mutation.name, found = isFound })
		if isFound then
			table.insert(names, mutation.name)
		end
	end
	return {
		id = species.id,
		seen = true,
		silhouette = false,
		name = species.name,
		rarity = species.rarity,
		count = math.floor(entry.count),
		recordKg = if isPositiveNumber(entry.record) then entry.record else nil,
		mutations = mutations,
		foundMutations = names,
	}
end

function Bestiary.view(snapshot: any, selectedId: any?): View
	local data: any = if type(snapshot) == "table" then snapshot else {}
	local zones: { Zone } = {}
	local firstSeen: Row? = nil
	local chosen: Row? = nil
	local seenCount = 0
	for zoneNumber, zoneName in Bestiary.ZONE_NAMES do
		local rows: { Row } = {}
		for _, species in CreaturesConfig.list do
			if species.zone == zoneNumber then
				local row = rowFor(species, data[species.id])
				table.insert(rows, row)
				if row.seen then
					seenCount += 1
					if firstSeen == nil then
						firstSeen = row
					end
					if row.id == selectedId then
						chosen = row
					end
				end
			end
		end
		table.insert(zones, { zone = zoneNumber, name = zoneName, rows = rows })
	end
	local selected = chosen or firstSeen -- an unseen or unknown choice falls back: it never reveals a species
	local hero: Hero? = nil
	if selected then
		hero = {
			speciesId = selected.id,
			name = selected.name,
			recordKg = selected.recordKg,
			count = selected.count,
			rarity = selected.rarity :: string,
		}
	end
	return { zones = zones, selected = selected, hero = hero, seenCount = seenCount, total = #CreaturesConfig.list }
end

return Bestiary
