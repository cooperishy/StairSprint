-- Tunable values for the Leaderboards System. No logic here.

return {
	-- Must match the number of Row<N> frames declared in
	-- assets/leaderboards/*.model.json (regenerate via generate.ps1 there if
	-- you change this).
	TOP_COUNT = 5,
	REFRESH_INTERVAL_SECONDS = 30,
	-- How often players' changed stats are mirrored into the
	-- OrderedDataStores (plus an immediate flush when a player leaves).
	-- Mirroring used to run on EVERY data mutation - up to 3 SetAsyncs per
	-- coin tick/equip/sync - which burned through the DataStore write budget
	-- and got the server throttled (stale boards, failed writes).
	MIRROR_INTERVAL_SECONDS = 60,

	WINS_STORE = "Leaderboard_Wins_v1",
	COINS_STORE = "Leaderboard_Coins_v1",
	BEST_TIME_STORE = "Leaderboard_BestTimeMs_v1", -- stores whole milliseconds; ascending = best (lowest) first
}
