-- Tunable values for Robux Developer Products. No logic here.
--
-- FIELD GUIDE - the two id fields are NOT interchangeable:
--   Id        = internal string key. Code identifies entries by it (receipt
--               warnings, UI row mapping). Never a number, never changes.
--   ProductId = the numeric id from Creator Hub -> Monetization ->
--               Developer Products. THIS is what gets prompted and matched
--               against receipts. Paste real ids HERE.
-- Edit this file in your code editor, not the script inside Studio - Rojo
-- syncs one way (filesystem -> Studio), so Studio-side edits don't persist.
-- A ProductId left at 0 shows a friendly "coming soon" notice instead of a
-- purchase prompt (and the server logs which entries are still placeholders).
--
-- Kind determines how RobuxShopService.grantProduct() fulfills a purchase:
--   "Coins"          -> AddCoins(player, CoinAmount), saved immediately
--   "TemporaryBoost" -> applies a timed WalkSpeed bonus
--   "PremiumRoll"    -> a Lucky Roll Premium Roll (LuckyRollService rolls in
--                       the category the buyer was viewing, or banks a
--                       Premium Credit). HideInRobuxShop keeps it out of the
--                       Robux shop's product list - it's bought from the
--                       Lucky Roll menu's PREMIUM button instead.

return {
	PRODUCTS = {
		{ Id = "coins_small", Name = "Small Coin Pack", ProductId = 3609032836, Kind = "Coins", CoinAmount = 250 },
		{ Id = "coins_medium", Name = "Medium Coin Pack", ProductId = 3609032877, Kind = "Coins", CoinAmount = 500 },
		{ Id = "coins_large", Name = "Large Coin Pack", ProductId = 3609032914, Kind = "Coins", CoinAmount = 1000 },
		-- Replaced the old Revive product (the game no longer needs one).
		{ Id = "coins_huge", Name = "Huge Coin Pack", ProductId = 3609033106, Kind = "Coins", CoinAmount = 2500 },
		-- Premium Roll: ProductId is 0 until the product is created in the
		-- Creator Dashboard (the Lucky Roll menu shows "coming soon" until then).
		{ Id = "premium_roll", Name = "Premium Roll", ProductId = 0, Kind = "PremiumRoll", HideInRobuxShop = true },
		{
			Id = "speed_boost_temp",
			Name = "5-Minute Speed Boost",
			ProductId = 3609032955,
			Kind = "TemporaryBoost",
			DurationSeconds = 300,
			WalkSpeedBonus = 8,
		},
	},
}
