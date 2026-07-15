-- Tunable values for the lobby's interactive Gamepass Billboard. No logic here.
--
-- One entry per product shown on the billboard, in display/cycle order:
--   Name         = player-facing display name
--   PurchaseType = "GamePass" | "DeveloperProduct" - selects the prompt API
--                  (PromptGamePassPurchase vs PromptProductPurchase). Dev
--                  products are repeatable consumables: they are NEVER shown
--                  as owned and can always be bought again. Gamepasses are
--                  ownership-checked and show OWNED instead of a price.
--   PurchaseId   = the numeric gamepass / developer-product id (Creator Hub
--                  -> Monetization). THIS is what gets prompted.
--   ImageId      = numeric image asset id, displayed as rbxassetid://<id>.
--
-- Robux prices are deliberately NOT stored here - the billboard fetches
-- them live via MarketplaceService:GetProductInfo(), so price changes on
-- the Creator Hub show up without touching code.
--
-- Where an entry overlaps GamepassConfig / DeveloperProductConfig the
-- numeric ids MUST match those files (cross-referenced per line below):
-- the billboard only PROMPTS purchases - pass effects stay with
-- GamepassService and product fulfillment with RobuxShopService's
-- ProcessReceipt, both keyed on these same ids.

return {
	-- The physical board: Workspace.Lobby.<this name> (default.project.json).
	BILLBOARD_PART_NAME = "GamepassBillboard",

	ITEMS = {
		{ Name = "Double Coins", PurchaseType = "GamePass", PurchaseId = 1906950816, ImageId = 74193824881976 }, -- = GamepassConfig "DoubleCoins"
		{ Name = "VIP", PurchaseType = "GamePass", PurchaseId = 1906272842, ImageId = 120245797613893 }, -- = GamepassConfig "VIP"
		{ Name = "Jump Stick", PurchaseType = "GamePass", PurchaseId = 1907940819, ImageId = 124289229328625 }, -- = GamepassConfig "JumpCoil"
		{ Name = "Speed Stick", PurchaseType = "GamePass", PurchaseId = 1906116824, ImageId = 79796607205467 }, -- = GamepassConfig "SpeedCoil"
		{ Name = "Rainbow Slap Stick", PurchaseType = "GamePass", PurchaseId = 1910470792, ImageId = 73044232382401 }, -- billboard-only (no GamepassConfig entry yet - no in-game effect wired)
		{ Name = "Gold Slap Stick", PurchaseType = "GamePass", PurchaseId = 1912228682, ImageId = 70916531919716 }, -- billboard-only (no GamepassConfig entry yet - no in-game effect wired)
		{ Name = "5-Minute Speed Boost", PurchaseType = "DeveloperProduct", PurchaseId = 3609032955, ImageId = 136021740427762 }, -- = DeveloperProductConfig "speed_boost_temp"
	},
}
