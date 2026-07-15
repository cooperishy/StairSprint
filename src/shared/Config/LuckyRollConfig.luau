-- Tunable values for the Lucky Roll System (cosmetic acquisition). No logic.
--
-- Cosmetics are never bought directly: players roll within a category and
-- the rarity is drawn from the selected roll type's weight table.
-- Progression: Robux -> Coins -> Lucky Rolls -> Cosmetics -> Inventory.
--
-- Weights are RELATIVE (they don't need to sum to 100 - the server
-- normalizes) but they're written to sum to 100 anyway so the table doubles
-- as the player-facing odds sheet. Rarities absent from a category's pool
-- fall through to the next rarity DOWN, so listed odds are the worst case
-- for low tiers and exact for high ones.
--
-- Premium rolls are paid with Robux via the "premium_roll" Developer Product
-- (DeveloperProductConfig). A purchase normally resolves into an immediate
-- roll in the category the player was looking at; if the category is ever
-- unknown (player rejoined mid-purchase, receipt retried on another server)
-- the purchase banks a Premium Credit (data.RollCredits) instead, redeemable
-- from any category's Premium button - a paid roll is never lost.

return {
	ROLL_TYPES = {
		{
			Id = "Basic",
			Name = "BASIC ROLL",
			Tagline = "Everyday odds. Every roll still has a shot at the top.",
			CostCoins = 100,
			Weights = { Common = 62, Rare = 25, Epic = 9.5, Legendary = 3, Mythic = 0.5 },
		},
		{
			Id = "Lucky",
			Name = "LUCKY ROLL",
			Tagline = "Better odds across every rarity.",
			CostCoins = 400,
			Weights = { Common = 34, Rare = 33, Epic = 21, Legendary = 9, Mythic = 3 },
		},
		{
			Id = "Premium",
			Name = "PREMIUM ROLL",
			Tagline = "Epic or better - guaranteed. The best odds in the game.",
			ProductId = "premium_roll", -- DeveloperProductConfig entry (Robux)
			-- Deliberately NO Common/Rare weights: a paid roll never lands
			-- below Epic. (Safe with drawRarity's downward carry: every
			-- category's pool has rollable Epic+Legendary+Mythic items, and
			-- rarities with no weight entry can never enter the draw.)
			Weights = { Epic = 68, Legendary = 25, Mythic = 7 },
		},
	},

	-- Server-side spam guard on the LuckyRoll remote (the client also locks
	-- its UI for the whole reveal animation, which is much longer).
	MIN_SECONDS_BETWEEN_ROLLS = 0.5,

	-- A Premium purchase remembers "roll in this category" for this long; if
	-- the receipt resolves later than that (or on another server), the
	-- purchase banks a Premium Credit instead of rolling blind.
	PREMIUM_PENDING_TIMEOUT_SECONDS = 300,
}
