# Leaderboard board GUIs

The three physical leaderboards' SurfaceGuis, declared as Rojo JSON models so
the complete boards (background, title, five rank rows) exist in Studio
without pressing Play and can be moved/resized/edited freely.

- `LeaderboardWinsGui.model.json` / `LeaderboardCoinsGui.model.json` /
  `LeaderboardBestTimeGui.model.json` — one per board Part; wired up as
  `BoardGui` children in `default.project.json`.
- `BoardGui.template.json` — the shared layout the three files are generated
  from (`__TITLE__` / `__ACCENT__` / `__ROWS__` tokens).
- `generate.ps1` — regenerates the three model files from the template. Run it
  after any layout change: `powershell -ExecutionPolicy Bypass -File assets/leaderboards/generate.ps1`

`LeaderboardService` only fills in displayed information at runtime (player
names, avatar headshots, values) via the structure contract
`BoardGui > Background > Rows > Row<N> > Rank / Avatar / PlayerName / Value`.
The board Parts live directly under `Workspace.Lobby` (declared in
`default.project.json`; the service searches the Lobby folder recursively by
name, so re-organizing them into a subfolder in Studio still works). The
service never creates or rebuilds boards at runtime — a missing/mangled
board gets one warning naming what to restore and is skipped; the other
boards keep refreshing.

Note for hand-edits: Rojo's JSON model format needs UDim/UDim2 values in
tagged form (`{ "UDim2": [[0, 0], [1, 0]] }`) — the bare array form fails to
parse.
