--!strict
-- GDD section 2.C and 2.D. Times in seconds. Bonuses are fractions (0.25 = +25 %).
return {
	-- Crimson Tide: starts every 30 minutes (or by Developer Product), lasts 10, multiplies mutation odds by 2.5.
	crimsonTide = {
		everySeconds = 30 * 60,
		durationSeconds = 10 * 60,
		mutationChanceMultiplier = 2.5,
	},
	-- Global Sonar Totem: +25 % luck and +15 % bite speed for the whole server during 15 minutes.
	totem = {
		luckBonus = 0.25,
		biteSpeedBonus = 0.15,
		durationSeconds = 15 * 60,
		-- TO VALIDATE (a human chose 300): the coin price of one activation. The reasoning is in src/shared/Totem.
		coinPrice = 300,
	},
	-- Ghost Merchant: appears 10 minutes every hour, on the hour of the server clock, with a stock per server that is
	-- restocked at every visit. TO VALIDATE (a human decides, spec.md open question "what baits do"): the items, their
	-- prices and their stock. Prices follow the game's own numbers (expected coins per catch: about 75 in zone 1, 320 in
	-- zone 2, 1,840 in zone 3): the cheapest lure costs less than half a deep-zone catch, the rarest about four, and the
	-- stock is the limit: 8, 4 and 1 per server per hour. What a bait DOES is not decided: it is only bought and counted.
	merchant = {
		durationSeconds = 10 * 60,
		everySeconds = 60 * 60,
		items = {
			AbyssalLure = { price = 800, stock = 8 },
			SpectralLure = { price = 2500, stock = 4 },
			VoidLure = { price = 8000, stock = 1 },
		},
	},
}
