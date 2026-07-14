-- Tunable values for the Player Data System. No logic here.

return {
	DATASTORE_NAME = "PlayerData_v1", -- bump the suffix if DEFAULT_DATA's shape changes incompatibly
	SAVE_RETRY_ATTEMPTS = 3,
	SAVE_RETRY_BACKOFF_SECONDS = 2,
	AUTOSAVE_INTERVAL_SECONDS = 120,

	WIN_COIN_REWARD = 50, -- coins awarded to the winner alongside their Win stat

	DEFAULT_DATA = {
		Wins = 0,
		Coins = 0,
		BestTimeSeconds = -1, -- -1 = no completed run yet (DataStores can't store nil)
		Purchases = {}, -- owned cosmetic item ids (Lucky Roll drops, gamepass grants, admin grants)
		Cosmetics = { Equipped = {} }, -- populated once Shop/Gamepass systems exist
		RollCredits = 0, -- banked Premium Rolls (a Robux purchase that couldn't roll immediately - see LuckyRollService)
		Settings = { MusicEnabled = true, SfxEnabled = true }, -- written via the UpdateSetting remote (whitelisted in PlayerDataService)
		DailyReward = { LastClaimAt = 0, Streak = 0 }, -- os.time() of last claim + current streak; owned by DailyRewardService
	},
}
