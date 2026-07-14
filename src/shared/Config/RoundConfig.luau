-- Tunable values for the Round System. No logic here — see server/Services/RoundService.

return {
	LOBBY_COUNTDOWN_SECONDS = 30,
	RACE_COUNTDOWN_SECONDS = 3, -- "3, 2, 1, GO!"
	-- The visible round timer. A winner ends the round immediately, so this
	-- only caps winnerless rounds; sized for the ~2-3 minute staircase (20%
	-- shorter since the Phase 2 resize) plus headroom.
	MAX_RACE_DURATION_SECONDS = 360,
	END_ROUND_DELAY_SECONDS = 8, -- time players see the result before returning to the lobby; sized for the client winner ceremony (camera pan + cheer + card)
	MIN_PLAYERS_TO_START = 1, -- 1 so Play Solo testing works; raise once testing with multiple players

	DEFAULT_WALK_SPEED = 16,
	DEFAULT_JUMP_POWER = 50,
	DEFAULT_JUMP_HEIGHT = 7.2,

	-- Names of placeholder Workspace parts (see default.project.json).
	-- StaircaseService will later own/replace RACE_START_NAME each round.
	LOBBY_SPAWN_NAME = "LobbySpawn",
	RACE_START_NAME = "RaceStart",
}
