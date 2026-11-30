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
	-- Ghost Merchant: appears 10 minutes every hour.
	merchant = {
		durationSeconds = 10 * 60,
		everySeconds = 60 * 60,
	},
}
