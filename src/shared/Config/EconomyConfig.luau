--!strict
-- TO VALIDATE: the GDD gives no numbers for these values (inventory cap, pedestal tips, streak rewards). They are
-- starting guesses so the systems can be built and tested; balance them in a playtest before launch.
-- pedestalCount is the exception: GDD section 2.B says 12.
local streakRewards: { number } = {
	-- Coins for day 1 to 7 (TO VALIDATE).
	50,
	75,
	100,
	150,
	200,
	300,
	500,
}

return {
	toValidate = true,
	inventoryCap = 30, -- TO VALIDATE: fish in the backpack without the InfiniteStorage pass
	pedestalCount = 12,
	pedestalTip = {
		coins = 5, -- TO VALIDATE: coins per tip
		everySeconds = 60, -- TO VALIDATE
	},
	streakRewards = streakRewards,
}
