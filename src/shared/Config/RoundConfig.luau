-- Tunable values for the Round System. No logic here — see server/Services/RoundService.

return {
	LOBBY_COUNTDOWN_SECONDS = 30,
	RACE_COUNTDOWN_SECONDS = 3, -- "3, 2, 1, GO!"
	-- The visible round timer. A winner ends the round immediately, so this
	-- only caps winnerless rounds; exactly 5 minutes - the ~2-3 minute
	-- staircase (20% shorter since the Phase 2 resize) plus generous
	-- headroom. This is the ONLY round timer: RoundService runs it and
	-- broadcasts it as `durationSeconds` in the Racing status, which is what
	-- the client HUD counts down and MusicController schedules from.
	MAX_RACE_DURATION_SECONDS = 300,
	END_ROUND_DELAY_SECONDS = 8, -- time players see the result before returning to the lobby; sized for the client winner ceremony (camera pan + cheer + card)
	MIN_PLAYERS_TO_START = 1, -- 1 so Play Solo testing works; raise once testing with multiple players

	-- Players.RespawnTime (set in RoundService.Init). Race deaths and falls
	-- should get you back on the stairs almost immediately - Roblox's 5s
	-- default felt like a punishment on top of losing your progress. Applies
	-- to lobby deaths too (harmless there).
	RESPAWN_SECONDS = 1,

	DEFAULT_WALK_SPEED = 16,
	DEFAULT_JUMP_POWER = 50,
	DEFAULT_JUMP_HEIGHT = 7.2,

	-- Names of declared Workspace instances (see default.project.json).
	-- The lobby spawn lives at Workspace.<LOBBY_FOLDER_NAME>.<LOBBY_SPAWN_NAME>
	-- and is the single source of truth for every lobby teleport/respawn -
	-- resolve it through RoundService.GetLobbySpawn(), never by position.
	LOBBY_FOLDER_NAME = "Lobby",
	LOBBY_SPAWN_NAME = "LobbySpawn",
	RACE_START_NAME = "RaceStart",
}
