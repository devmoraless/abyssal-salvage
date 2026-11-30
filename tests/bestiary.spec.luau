--!strict
local Bestiary = require("../src/shared/Bestiary")
local CreaturesConfig = require("../src/shared/Config/CreaturesConfig")
local MutationsConfig = require("../src/shared/Config/MutationsConfig")

local function seen(count: number, record: number?, mutations: { [string]: boolean }?): any
	return { count = count, record = record, mutations = mutations or { Normal = true } }
end

local function rowOf(view: any, speciesId: string): any
	for _, zone in view.zones do
		for _, row in zone.rows do
			if row.id == speciesId then
				return row
			end
		end
	end
	error("no row for " .. speciesId)
end

return {
	unseen_species_show_as_unknown = function()
		local view = Bestiary.view({})
		assert(view.total == #CreaturesConfig.list and view.total == 9, "all 9 species are listed")
		assert(view.seenCount == 0, "none is seen yet")
		for _, species in CreaturesConfig.list do
			local row = rowOf(view, species.id)
			assert(row.seen == false and row.silhouette == true, species.id .. " is a silhouette")
			assert(row.name == "???" and row.name ~= species.name, species.id .. " does not reveal its name")
			assert(row.count == 0 and row.recordKg == nil, species.id .. " shows no count and no record")
			assert(#row.foundMutations == 0, species.id .. " shows no mutations")
			assert(row.rarity == nil, species.id .. " does not reveal its rarity")
		end
		assert(view.selected == nil and view.hero == nil, "with nothing seen there is nothing to select")
	end,

	seen_species_show_count_and_record = function()
		local view = Bestiary.view({ LanternFish = seen(4, 12.3) })
		local row = rowOf(view, "LanternFish")
		assert(row.seen == true and row.silhouette == false, "a caught species is shown")
		assert(row.name == CreaturesConfig.byId.LanternFish.name, "with its real name")
		assert(row.count == 4 and row.recordKg == 12.3, "its count and its record")
		assert(row.rarity == CreaturesConfig.byId.LanternFish.rarity, "and its rarity")
		assert(rowOf(view, "NeonRay").seen == false, "the others stay unknown")
		assert(view.seenCount == 1 and view.total == 9, "1 of 9")
		-- The hero is the record of the selected species; with no choice it is the first seen.
		assert(view.selected ~= nil and view.selected.id == "LanternFish", "the first seen species is selected")
		assert(view.hero ~= nil and view.hero.recordKg == 12.3 and view.hero.count == 4, "the hero is its record")
		local other = Bestiary.view({ LanternFish = seen(4, 12.3), NeonRay = seen(1, 60.5) }, "NeonRay")
		assert(
			other.hero ~= nil and other.hero.speciesId == "NeonRay" and other.hero.recordKg == 60.5,
			"a chosen species is the hero"
		)
		-- Choosing an unseen or unknown species never reveals it.
		local unseenChoice = Bestiary.view({ LanternFish = seen(4, 12.3) }, "VoidDragon")
		assert(
			unseenChoice.hero == nil or unseenChoice.hero.speciesId ~= "VoidDragon",
			"an unseen species is never the hero"
		)
		local unknownChoice = Bestiary.view({ LanternFish = seen(4, 12.3) }, "Nessie")
		assert(
			unknownChoice.selected ~= nil and unknownChoice.selected.id == "LanternFish",
			"an unknown id falls back to the default"
		)
	end,

	lists_found_mutations = function()
		local view = Bestiary.view({
			SunkenRelic = seen(3, 90, { Corrupt = true, Normal = true, Plaid = true }),
		})
		local row = rowOf(view, "SunkenRelic")
		assert(
			#row.foundMutations == 2,
			"two known mutations found, the unknown one ignored, got " .. #row.foundMutations
		)
		assert(
			row.foundMutations[1] == "Normal" and row.foundMutations[2] == "Corrupt",
			"in the order of MutationsConfig"
		)
		assert(
			#row.mutations == #MutationsConfig.list,
			"every mutation is listed so the screen can show what is missing"
		)
		for _, entry in row.mutations do
			local expected = entry.id == "Normal" or entry.id == "Corrupt"
			assert(entry.found == expected, entry.id .. " found flag")
			assert(entry.name == MutationsConfig.byId[entry.id].name, entry.id .. " has its name")
		end
		-- A species with only Normal catches shows just that one.
		local plain = Bestiary.view({ LanternFish = seen(2, 5) })
		assert(#rowOf(plain, "LanternFish").foundMutations == 1, "Normal only")
	end,

	species_are_grouped_by_zone_in_config_order = function()
		local view = Bestiary.view({})
		assert(#view.zones == 3, "three zones")
		local names = { "Arrecife", "Zona Crepuscular", "Abismo" }
		for index, zone in view.zones do
			assert(zone.zone == index and zone.name == names[index], "zone " .. index .. " is " .. names[index])
			assert(#zone.rows == 3, "three species per zone, got " .. #zone.rows)
			for _, row in zone.rows do
				assert(CreaturesConfig.byId[row.id].zone == index, row.id .. " is in zone " .. index)
			end
		end
		assert(
			view.zones[1].rows[1].id == "LanternFish" and view.zones[3].rows[3].id == "VoidDragon",
			"config order inside a zone"
		)
	end,

	garbage_never_throws_and_never_shows_a_species = function()
		for _, bad in { 5 :: any, "x" :: any, true :: any } do
			local view = Bestiary.view(bad)
			assert(view.seenCount == 0 and view.total == 9, "a non-table snapshot shows nothing")
		end
		local view = Bestiary.view({
			LanternFish = seen(0 / 0, 5),
			NeonRay = seen(-3, 5),
			SunkenRelic = seen(2, 0 / 0),
			AstralJelly = seen(math.huge, 5),
			Nessie = seen(9, 9),
			SpectralSquid = 7 :: any,
			ReactorCore = { count = 2, record = 5, mutations = "x" } :: any,
		})
		assert(rowOf(view, "LanternFish").seen == false, "a NaN count is not a catch")
		assert(rowOf(view, "NeonRay").seen == false, "a negative count is not a catch")
		assert(rowOf(view, "AstralJelly").seen == false, "an infinite count is not a catch")
		local relic = rowOf(view, "SunkenRelic")
		assert(relic.seen == true and relic.recordKg == nil, "a NaN record is hidden but the catch counts")
		assert(rowOf(view, "SpectralSquid").seen == false, "a non-table entry is ignored")
		local core = rowOf(view, "ReactorCore")
		assert(core.seen == true and #core.foundMutations == 0, "bad mutations are ignored, the catch stays")
		assert(view.seenCount == 2, "only SunkenRelic and ReactorCore count, got " .. view.seenCount)
	end,

	the_snapshot_carries_only_what_the_screen_needs = function()
		local profile = {
			coins = 999,
			inventory = {
				{ id = "secret", speciesId = "LanternFish", kg = 5, mutationId = "Normal", value = 1, caughtAt = 1 },
			},
			records = { LanternFish = 12.3, NeonRay = 60.5, Nessie = 3 },
			bestiary = {
				LanternFish = { count = 4, mutations = { Normal = true, Corrupt = true } },
				Nessie = { count = 1, mutations = { Normal = true } },
			},
		}
		local snap = Bestiary.snapshot(profile)
		assert(
			snap.LanternFish ~= nil and snap.LanternFish.count == 4 and snap.LanternFish.record == 12.3,
			"count and record"
		)
		assert(
			snap.LanternFish.mutations.Corrupt == true and snap.LanternFish.mutations.Normal == true,
			"mutations found"
		)
		assert(snap.NeonRay == nil, "a record without a bestiary entry is not a catch")
		assert(snap.Nessie == nil, "an unknown species is dropped")
		assert((snap :: any).coins == nil and (snap :: any).inventory == nil, "nothing else of the profile travels")
		assert(
			next(Bestiary.snapshot(5 :: any)) == nil and next(Bestiary.snapshot({} :: any)) == nil,
			"garbage gives an empty snapshot"
		)
		-- The screen built from the snapshot equals the one built from the same data directly.
		local view = Bestiary.view(snap)
		assert(
			rowOf(view, "LanternFish").count == 4 and rowOf(view, "LanternFish").recordKg == 12.3,
			"the round trip keeps the numbers"
		)
	end,
}
