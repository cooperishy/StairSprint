-- Tunable values for Robux Developer Products. No logic here.
--
-- FIELD GUIDE - the id fields are NOT interchangeable:
--   Id        = internal string key. Code identifies entries by it (receipt
--               warnings, UI row mapping). Never a number, never changes.
--   ProductId = the numeric id from Creator Hub -> Monetization ->
--               Developer Products. THIS is what gets prompted and matched
--               against receipts. Paste real ids HERE.
--   ImageId   = the numeric IMAGE asset id shown on the Robux shop card
--               (rendered as rbxassetid://<ImageId>). A different id
--               namespace from ProductId - never swap the two. Omitted =
--               the card falls back to an icon (coin packs draw the vector
--               coin).
--   Description = one-line "why you want this" card line. Developer
--               products are consumables - the shop badges them INSTANT /
--               TEMPORARY so they never read as permanent gamepasses.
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
		{ Id = "coins_small", Name = "Small Coin Pack", ProductId = 3609032836, Kind = "Coins", CoinAmount = 250,
			Description = "250 coins added to your balance instantly." },
		{ Id = "coins_medium", Name = "Medium Coin Pack", ProductId = 3609032877, Kind = "Coins", CoinAmount = 500,
			Description = "500 coins added to your balance instantly." },
		{ Id = "coins_large", Name = "Large Coin Pack", ProductId = 3609032914, Kind = "Coins", CoinAmount = 1000,
			Description = "1,000 coins added to your balance instantly." },
		-- Replaced the old Revive product (the game no longer needs one).
		{ Id = "coins_huge", Name = "Huge Coin Pack", ProductId = 3609033106, Kind = "Coins", CoinAmount = 2500,
			Description = "2,500 coins - the biggest pile, the best value." },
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
			ImageId = 136021740427762,
			Description = "Move much faster for 5 whole minutes - buy it again any time!",
		},
	},
}
