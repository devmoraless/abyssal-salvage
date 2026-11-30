--!strict
local CreaturesConfig = require("../src/shared/Config/CreaturesConfig")
local MutationsConfig = require("../src/shared/Config/MutationsConfig")
local EquipmentConfig = require("../src/shared/Config/EquipmentConfig")
local MonetizationConfig = require("../src/shared/Config/MonetizationConfig")
local EventsConfig = require("../src/shared/Config/EventsConfig")
local EconomyConfig = require("../src/shared/Config/EconomyConfig")
local Remotes = require("../src/shared/Remotes")

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

-- GDD section 3.B, copied here on purpose: a typo in the config must fail a test, not ship.
local EXPECTED_SPECIES = {
	LanternFish = { zone = 1, min = 2.5, max = 18.0, value = 22, difficulty = 0.85 },
	NeonRay = { zone = 1, min = 16.0, max = 68.0, value = 55, difficulty = 1.05 },
	SunkenRelic = { zone = 1, min = 45.0, max = 160.0, value = 130, difficulty = 1.25 },
	AstralJelly = { zone = 2, min = 35.0, max = 140.0, value = 115, difficulty = 1.20 },
	SpectralSquid = { zone = 2, min = 90.0, max = 360.0, value = 260, difficulty = 1.45 },
	ReactorCore = { zone = 2, min = 180.0, max = 580.0, value = 520, difficulty = 1.65 },
	CrystalLeviathan = { zone = 3, min = 450.0, max = 1450.0, value = 900, difficulty = 1.75 },
	ChronosAnomaly = { zone = 3, min = 900.0, max = 2900.0, value = 1850, difficulty = 2.00 },
	VoidDragon = { zone = 3, min = 1600.0, max = 6500.0, value = 4200, difficulty = 2.25 },
}

return {
	every_species_has_a_valid_zone_and_ordered_weight_range = function()
		assert(#CreaturesConfig.list == 9, "GDD 3.B lists 9 species, got " .. #CreaturesConfig.list)
		for _, s in CreaturesConfig.list do
			assert(s.zone == 1 or s.zone == 2 or s.zone == 3, s.id .. " zone must be 1, 2 or 3")
			assert(s.minKg > 0 and s.minKg < s.maxKg, s.id .. " needs 0 < minKg < maxKg")
			assert(s.baseValue > 0 and s.difficulty > 0, s.id .. " needs a positive value and difficulty")
			assert(CreaturesConfig.byId[s.id] == s, s.id .. " must be indexed in byId")
		end
		assert(count(CreaturesConfig.byId) == 9, "byId has no duplicates")
	end,

	species_match_the_gdd_numbers_exactly = function()
		for id, want in EXPECTED_SPECIES do
			local s = CreaturesConfig.byId[id]
			assert(s ~= nil, "missing species " .. id)
			assert(s.zone == want.zone, id .. " zone")
			assert(s.minKg == want.min and s.maxKg == want.max, id .. " weight range")
			assert(s.baseValue == want.value, id .. " base value")
			assert(s.difficulty == want.difficulty, id .. " difficulty")
		end
	end,

	mutation_weights_sum_to_100 = function()
		local total = 0
		for _, m in MutationsConfig.list do
			assert(m.weight > 0, m.id .. " weight must be positive")
			total += m.weight
		end
		assert(total == 100, "mutation weights must sum to 100, got " .. total)
		local byId = MutationsConfig.byId
		assert(byId.Normal.weight == 64 and byId.Normal.valueMultiplier == 1.0, "Normal")
		assert(byId.Bioluminescent.weight == 22, "Bioluminescent weight")
		assert(byId.Bioluminescent.valueMultiplier == 1.8, "Bioluminescent value")
		assert(byId.Bioluminescent.sizeMultiplier == 1.15, "Bioluminescent size")
		assert(byId.Corrupt.weight == 10, "Corrupt weight")
		assert(byId.Corrupt.valueMultiplier == 3.0, "Corrupt value")
		assert(byId.Corrupt.sizeMultiplier == 1.35, "Corrupt size")
		assert(byId.Colossal.weight == 4, "Colossal weight")
		assert(byId.Colossal.valueMultiplier == 5.0, "Colossal value")
		assert(byId.Colossal.sizeMultiplier == 2.10, "Colossal size")
	end,

	harpoon_costs_rise_with_level = function()
		local levels = EquipmentConfig.harpoons
		assert(#levels == 5, "GDD 3.A lists 5 harpoon levels")
		assert(levels[1].cost == 0, "level 1 is free")
		for i = 2, #levels do
			assert(levels[i].cost > levels[i - 1].cost, "cost must rise at level " .. i)
			assert(levels[i].luckBonus > levels[i - 1].luckBonus, "luck must rise at level " .. i)
			assert(levels[i].viewerBonus > levels[i - 1].viewerBonus, "viewer bonus must rise at level " .. i)
		end
		local costs, luck, viewer = {}, {}, {}
		for i, h in levels do
			costs[i], luck[i], viewer[i] = h.cost, h.luckBonus, h.viewerBonus
		end
		assert(table.concat(costs, ",") == "0,120,350,900,2400", table.concat(costs, ","))
		assert(table.concat(luck, ",") == "0,0.25,0.55,1,1.75", table.concat(luck, ","))
		assert(table.concat(viewer, ",") == "0,0.04,0.08,0.12,0.16", table.concat(viewer, ","))
		assert(levels[1].unlocksZone == 1 and levels[2].unlocksZone == 2 and levels[4].unlocksZone == 3, "zones")
		assert(levels[3].unlocksZone == nil and levels[5].unlocksZone == nil, "levels 3 and 5 unlock no zone")
	end,

	monetization_ids_are_zero_until_a_human_fills_them = function()
		assert(count(MonetizationConfig.gamePasses) == 4, "4 game passes in GDD 2.E")
		assert(count(MonetizationConfig.products) == 3, "3 developer products in GDD 2.E")
		for _, key in { "DoubleLuck", "InfiniteStorage", "AnomalyRadar", "VIPBoat" } do
			assert(MonetizationConfig.gamePasses[key] == 0, key .. " id must exist and stay 0")
		end
		for _, key in { "GlobalTotemBoost", "SummonCrimsonTide", "AbyssalBaitPack" } do
			assert(MonetizationConfig.products[key] == 0, key .. " id must exist and stay 0")
		end
	end,

	events_match_the_gdd = function()
		assert(EventsConfig.crimsonTide.everySeconds == 30 * 60, "tide every 30 min")
		assert(EventsConfig.crimsonTide.durationSeconds == 10 * 60, "tide lasts 10 min")
		assert(EventsConfig.crimsonTide.mutationChanceMultiplier == 2.5, "tide multiplies mutation odds by 2.5")
		assert(EventsConfig.totem.luckBonus == 0.25 and EventsConfig.totem.biteSpeedBonus == 0.15, "totem bonuses")
		assert(EventsConfig.totem.durationSeconds == 15 * 60, "totem lasts 15 minutes")
		assert(EventsConfig.merchant.durationSeconds == 10 * 60, "merchant stays 10 min")
		assert(EventsConfig.merchant.everySeconds == 60 * 60, "merchant every hour")
	end,

	economy_values_are_flagged_as_to_validate = function()
		assert(EconomyConfig.toValidate == true, "EconomyConfig numbers are not in the GDD: they must say so")
		assert(EconomyConfig.inventoryCap > 0 and EconomyConfig.pedestalTip.coins > 0, "positive economy numbers")
		assert(EconomyConfig.pedestalTip.everySeconds > 0, "tip interval")
		assert(EconomyConfig.pedestalCount == 12, "GDD 2.B: 12 pedestals")
		assert(#EconomyConfig.streakRewards == 7, "7-day streak")
		for i = 2, 7 do
			assert(EconomyConfig.streakRewards[i] >= EconomyConfig.streakRewards[i - 1], "rewards never shrink")
		end
	end,

	remotes_match_the_plan_table = function()
		local events = {
			"RequestCast",
			"BiteTriggered",
			"SubmitExtraction",
			"CancelFishing",
			"CatchRevealed",
			"GlobalAnnouncement",
			"SellCatch",
			"SellAll",
			"UpgradeHarpoon",
			"CarryCatch",
			"ClaimPedestal",
			"ReleasePedestal",
			"ActivateTotem",
			"EventStateChanged",
			"LeaderboardUpdated",
			"ProfileUpdated",
			"ShopUpdated",
			"ClaimDailyStreak",
			"StreakUpdated",
			"BuyMerchantItem",
			"TradeRequest",
			"TradeRespond",
			"TradeSetOffer",
			"TradeConfirm",
			"TradeCancel",
			"TradeStateChanged",
			"CastRefused",
			"Notice",
		}
		for _, name in events do
			assert(Remotes.events[name] == name, "missing RemoteEvent " .. name)
			local d = Remotes.direction[name]
			assert(d == "C2S" or d == "S2C" or d == "S2C_ALL", name .. " needs a direction")
		end
		assert(count(Remotes.events) == #events, "no undeclared RemoteEvent: " .. count(Remotes.events))
		assert(Remotes.functions.GetProfile == "GetProfile" and Remotes.functions.GetBestiary == "GetBestiary")
		assert(count(Remotes.functions) == 2, "only GetProfile and GetBestiary are RemoteFunctions")
		assert(Remotes.direction.RequestCast == "C2S" and Remotes.direction.CatchRevealed == "S2C", "directions")
		assert(Remotes.direction.GlobalAnnouncement == "S2C_ALL", "announcements go to everyone")
	end,

	-- AS-035: the server tells the one player who cast why the cast was refused. Payload { reason: string }.
	cast_refused_is_declared_server_to_client = function()
		assert(Remotes.events.CastRefused == "CastRefused", "CastRefused must be declared as a RemoteEvent")
		assert(Remotes.direction.CastRefused == "S2C", "CastRefused goes from the server to one client only")
		assert(Remotes.functions.CastRefused == nil, "CastRefused is an event, not a RemoteFunction")
		assert(count(Remotes.direction) == count(Remotes.events), "every RemoteEvent has exactly one direction")
	end,
}
