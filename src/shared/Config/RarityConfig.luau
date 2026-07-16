-- Cosmetic rarity definitions - the single source of truth for rarity
-- identity across the WHOLE game (Lucky Roll odds display, roll reveal
-- colors, Inventory chips, Admin Panel filters, nameplate defaults).
-- No logic here.
--
-- Every ShopConfig item carries one of these Rarity ids. Ladder:
--   Common < Rare < Epic < Legendary < Mythic < Exclusive
--
-- Mythic items CAN drop from Lucky Rolls (extremely rarely) - EXCEPT items
-- also flagged ExclusiveToPass (the Rainbow set stays gamepass-only).
-- Exclusive items can NEVER be rolled: they exist only through the Admin
-- Panel (owner/dev/playtester/creator rewards, future events).
--
-- DuplicateCoins is the automatic coin refund when a Lucky Roll lands on a
-- cosmetic the player already owns - every roll always pays out SOMETHING.
-- Keep each refund comfortably below the cheapest roll price so duplicates
-- soften the loss without becoming a coin printer.

return {
	-- Low -> high. UI lists and sort orders follow this array.
	ORDER = { "Common", "Rare", "Epic", "Legendary", "Mythic", "Exclusive" },

	-- Tier MUST equal the rarity's position in ORDER (1-6). ShopService's
	-- in-world treatment ladder reads it: Legendary+ nameplate text shimmers,
	-- Mythic+ gets animated gradients / plate dust / taller trails, Exclusive
	-- gets the handcrafted badge look. It also maps a tier back to a rarity
	-- via ORDER[tier].
	INFO = {
		Common = {
			Label = "COMMON",
			Tier = 1,
			Color = Color3.fromRGB(176, 184, 204), -- cool silver
			DuplicateCoins = 15,
		},
		Rare = {
			Label = "RARE",
			Tier = 2,
			Color = Color3.fromRGB(64, 176, 255), -- vivid blue
			DuplicateCoins = 45,
		},
		Epic = {
			Label = "EPIC",
			Tier = 3,
			Color = Color3.fromRGB(178, 122, 255), -- royal purple
			DuplicateCoins = 120,
		},
		Legendary = {
			Label = "LEGENDARY",
			Tier = 4,
			Color = Color3.fromRGB(255, 202, 28), -- vivid gold
			DuplicateCoins = 350,
		},
		Mythic = {
			Label = "MYTHIC",
			Tier = 5,
			Color = Color3.fromRGB(255, 64, 112), -- burning magenta-red
			DuplicateCoins = 1200,
		},
		Exclusive = {
			Label = "EXCLUSIVE",
			Tier = 6,
			Color = Color3.fromRGB(94, 255, 205), -- radiant mint - unmistakably "not obtainable"
			DuplicateCoins = 0, -- never rolled, so never refunded
		},
	},
}
