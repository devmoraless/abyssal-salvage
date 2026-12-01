--!strict
-- Owner: the contracts task. Declare every remote here; the server creates them, the client waits for them.
-- A new or changed remote is a contract change: uak msg impact:ID --kind contract "what changed · what to do".
-- Source: plan.md section Contracts. Payloads are validated on the server (types, ranges, RateLimit, ownership).
--   C2S      client asks, the server validates.
--   S2C      server tells one client.
--   S2C_ALL  server tells every client.
-- Trade (AS-020): the client names a player, a trade id, fish ids and a revision, never a fish, a weight or a price.
local Remotes = {
	events = {
		RequestCast = "RequestCast", -- C2S point: Vector3
		BiteTriggered = "BiteTriggered", -- S2C { difficulty: number, speciesId: string? }
		SubmitExtraction = "SubmitExtraction", -- C2S none: the server already knows the catch
		CancelFishing = "CancelFishing", -- C2S none
		CastRefused = "CastRefused", -- S2C { reason: string } (never sent for a flagged cast)
		CatchRevealed = "CatchRevealed", -- S2C { fish: FishInstance, isRecord: boolean }
		GlobalAnnouncement = "GlobalAnnouncement", -- S2C_ALL { text: string, mutationId: string? }
		SellCatch = "SellCatch", -- C2S fishId: string
		SellAll = "SellAll", -- C2S none
		UpgradeHarpoon = "UpgradeHarpoon", -- C2S none
		CarryCatch = "CarryCatch", -- C2S fishId: string? (nil = stop carrying)
		ClaimPedestal = "ClaimPedestal", -- C2S pedestalIndex: number
		ReleasePedestal = "ReleasePedestal", -- C2S pedestalIndex: number
		ActivateTotem = "ActivateTotem", -- C2S none
		EventStateChanged = "EventStateChanged", -- S2C_ALL ServerEventState
		LeaderboardUpdated = "LeaderboardUpdated", -- S2C_ALL { top: { { name, speciesId, kg, mutationId } } }
		ProfileUpdated = "ProfileUpdated", -- S2C the profile fields the UI shows
		ShopUpdated = "ShopUpdated", -- S2C { coins, harpoonLevel, inventory, total, nextUpgrade? } the shop's own view
		ClaimDailyStreak = "ClaimDailyStreak", -- C2S none
		StreakUpdated = "StreakUpdated", -- S2C { canClaim, nextDay, reward, rows: { { day, reward, state } } } the streak screen's view
		BuyMerchantItem = "BuyMerchantItem", -- C2S itemId: string
		TradeRequest = "TradeRequest", -- C2S targetUserId: number
		TradeRespond = "TradeRespond", -- C2S tradeId: number, accept: boolean (only the player who was asked)
		TradeSetOffer = "TradeSetOffer", -- C2S tradeId: number, fishIds: { string } (up to 6 of the sender's own fish; clears both confirmations)
		TradeConfirm = "TradeConfirm", -- C2S tradeId: number, revision: number (the offer the player was looking at)
		TradeCancel = "TradeCancel", -- C2S tradeId: number
		TradeStateChanged = "TradeStateChanged", -- S2C { trade: { id, state, partner, partnerName, incoming, mine, theirs, myConfirmed, theirConfirmed, revision, settle (whole seconds before a confirmation counts), backpack } } or { closed = true, reason: string }
		Notice = "Notice", -- S2C { text: string, tone: string? } a short message on that player's screen (a toast)
	},
	-- RemoteFunctions: the client asks for a snapshot, the server answers (never trust what the client sends back).
	functions = {
		GetProfile = "GetProfile", -- none -> profile snapshot
		GetBestiary = "GetBestiary", -- none -> bestiary snapshot
	},
	direction = {
		RequestCast = "C2S",
		BiteTriggered = "S2C",
		SubmitExtraction = "C2S",
		CancelFishing = "C2S",
		CastRefused = "S2C",
		CatchRevealed = "S2C",
		GlobalAnnouncement = "S2C_ALL",
		SellCatch = "C2S",
		SellAll = "C2S",
		UpgradeHarpoon = "C2S",
		CarryCatch = "C2S",
		ClaimPedestal = "C2S",
		ReleasePedestal = "C2S",
		ActivateTotem = "C2S",
		EventStateChanged = "S2C_ALL",
		LeaderboardUpdated = "S2C_ALL",
		ProfileUpdated = "S2C",
		ShopUpdated = "S2C",
		ClaimDailyStreak = "C2S",
		StreakUpdated = "S2C",
		BuyMerchantItem = "C2S",
		TradeRequest = "C2S",
		TradeRespond = "C2S",
		TradeSetOffer = "C2S",
		TradeConfirm = "C2S",
		TradeCancel = "C2S",
		TradeStateChanged = "S2C",
		Notice = "S2C",
	},
}

return Remotes
