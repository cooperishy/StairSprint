-- Tunable values for the Leaderboards System. No logic here.

return {
	-- Must match the number of Row<N> frames declared in
	-- assets/leaderboards/*.model.json (regenerate via generate.ps1 there if
	-- you change this).
	TOP_COUNT = 5,
	REFRESH_INTERVAL_SECONDS = 30,

	WINS_STORE = "Leaderboard_Wins_v1",
	COINS_STORE = "Leaderboard_Coins_v1",
	BEST_TIME_STORE = "Leaderboard_BestTimeMs_v1", -- stores whole milliseconds; ascending = best (lowest) first
}
