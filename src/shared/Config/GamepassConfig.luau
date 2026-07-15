-- Tunable values for the Gamepass System. No logic here.
--
-- FIELD GUIDE - the two id fields are NOT interchangeable:
--   Id         = internal string key. Code identifies passes by it
--                (GamepassService.Owns(player, "SpeedCoil"), effect lookups,
--                UI row mapping). Never a number, never changes.
--   GamepassId = the numeric id from Creator Hub -> Monetization -> Passes.
--                THIS is what gets prompted and ownership-checked. Paste
--                real ids HERE.
-- Edit this file in your code editor, not the script inside Studio - Rojo
-- syncs one way (filesystem -> Studio), so Studio-side edits don't persist.
-- A GamepassId left at 0 shows a friendly "coming soon" notice instead of a
-- purchase prompt (and the server logs which entries are still placeholders).

return {
	PASSES = {
		-- Benefits is the player-facing line shown on the post-purchase
		-- celebration card (UnlockFx) - keep it to one sentence of what the
		-- pass actually does.
		-- Sticks (formerly "Coils" - the Ids stay "SpeedCoil"/"JumpCoil"
		-- because ids are load-bearing lookup keys) are race-scoped TOOLS
		-- (granted each race, removed after); the bonus applies only while
		-- the stick is held, classic-gear style.
		{ Id = "SpeedCoil", Name = "Speed Stick", GamepassId = 1906116824, WalkSpeedBonus = 6,
			Benefits = "You get a Speed Stick at the start of every race - hold it to run faster!" },
		{ Id = "JumpCoil", Name = "Jump Stick", GamepassId = 1907940819, JumpPowerBonus = 25,
			Benefits = "You get a Jump Stick at the start of every race - hold it to jump higher!" },
		-- VIP also permanently grants the ExclusiveToPass = "VIP" cosmetics
		-- in ShopConfig (gold trail/aura/title/name) + a lobby join sparkle.
		{ Id = "VIP", Name = "VIP", GamepassId = 1906272842, ExtraWinCoins = 25,
			Benefits = "+25 bonus coins on every win, plus exclusive gold cosmetics - check your 🎒 Inventory!" },
		{ Id = "DoubleCoins", Name = "Double Coins", GamepassId = 1906950816, CoinMultiplierBonus = 1.0, -- +100% = double
			Benefits = "Every race win now pays DOUBLE coins!" },
		-- "SpecialEffects" is now the Rainbow Cosmetic Pack: it grants the
		-- ExclusiveToPass = "SpecialEffects" cosmetics in ShopConfig (nothing
		-- is force-equipped - they're normal Inventory cosmetics). The Id
		-- stays "SpecialEffects" because ids are load-bearing lookup keys.
		{ Id = "SpecialEffects", Name = "Rainbow Cosmetic Pack", GamepassId = 1906590853,
			Benefits = "Permanently unlocks 6 exclusive Rainbow cosmetics: Trail, Aura, Name Color, Jump, Respawn & Victory effects - equip them from your 🎒 Inventory!" },
		-- Slap Hand passes: each permanently grants its ExclusiveToPass item
		-- in ShopConfig (slap_gold / slap_rainbow). GamepassId = 0 is a
		-- PLACEHOLDER - create the passes in Creator Hub -> Monetization ->
		-- Passes and paste the real numeric ids here; until then the buttons
		-- show a friendly "coming soon".
		{ Id = "GoldSlapHand", Name = "Gold Slap Hand", GamepassId = 0, -- TODO: paste real gamepass id
			Benefits = "Permanently unlocks the Gold Slap Hand troll item: stronger knockback than Basic on a faster 12.5-second cooldown, handed to you every race. Equip it from your 🎒 Inventory!" },
		{ Id = "RainbowSlapHand", Name = "Rainbow Slap Hand", GamepassId = 0, -- TODO: paste real gamepass id
			Benefits = "Permanently unlocks the Rainbow Slap Hand: the strongest slap in the game on a blazing 5-second cooldown, handed to you every race. Equip it from your 🎒 Inventory!" },
	},

	OWNERSHIP_CACHE_SECONDS = 300, -- how long a per-player ownership check is cached before re-checking
}
