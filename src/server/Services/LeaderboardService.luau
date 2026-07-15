--[[
	LeaderboardService

	Keeps the lobby's THREE permanent physical leaderboards up to date -
	Workspace.Lobby.LeaderboardWins (center), Workspace.Lobby.LeaderboardCoins,
	and Workspace.Lobby.LeaderboardBestTime - and mirrors each player's
	Wins/Coins/BestTime into OrderedDataStores (required for server-side
	sorted queries).

	The ENTIRE physical leaderboard - board Parts, backdrop wall, AND each
	board's complete SurfaceGui (background, title, five rank rows) - is
	declared in the Rojo project directly under the Workspace.Lobby Folder:
	the Parts in default.project.json, the SurfaceGuis in
	assets/leaderboards/*.model.json (regenerate those with
	assets/leaderboards/generate.ps1 after editing the template). Everything
	exists in Studio before pressing Play and can be moved/resized/edited
	freely. This service finds the Parts BY NAME anywhere under the Lobby
	folder (recursive, so re-organizing them into a subfolder in Studio
	doesn't break the lookup) and ONLY updates displayed information: player
	names, avatar headshots (fetched server-side and cached, rbxthumb://
	fallback), and stat values. All layout is relative + TextScaled, so
	resizing a board in Studio keeps it readable.

	This service deliberately does NOT create, clone, move, resize, or
	rebuild boards at runtime - the declared instances are the single
	physical source of truth (which is also what guarantees Play mode can't
	produce duplicates). A missing/mangled board Part or BoardGui gets ONE
	clear warning naming exactly what to restore, and that board is skipped
	until it's back; the other boards keep refreshing independently (each
	board's refresh is error-isolated, and one malformed store entry is
	skipped rather than crashing the loop).

	Stat mirroring is budget-aware: DataChanged marks a player's latest
	stats dirty, and a flush loop writes them every MIRROR_INTERVAL_SECONDS
	(plus immediately when the player leaves), skipping values that haven't
	changed since the last successful write. Mirroring on every mutation
	used to burn the DataStore write budget and get the server throttled.

	Structure contract with the model files (collectRows walks it):
	  BoardGui > Background > Rows > Row<N> > Rank / Avatar / PlayerName / Value

	Requires PlayerDataService only; PlayerDataService never requires this
	back (same one-directional pattern as the rest of the codebase).
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local LeaderboardConfig = require(Shared:WaitForChild("Config"):WaitForChild("LeaderboardConfig"))

local PlayerDataService = require(script.Parent:WaitForChild("PlayerDataService"))

local LeaderboardService = {}

-- The declared board Parts live under this Workspace folder
-- (default.project.json).
local LOBBY_FOLDER_NAME = "Lobby"

-- Sanity cap for Best Time store entries: anything at/over 24 hours is
-- garbage data (a legitimate race is minutes), and 0/negative means "never
-- finished" - none of those may reach an ascending board, where a bad low
-- value would squat on rank #1 forever.
local MAX_PLAUSIBLE_TIME_MS = 24 * 3600 * 1000

-- GetOrderedDataStore() throws synchronously when DataStores aren't
-- available (same failure mode as GetDataStore() in PlayerDataService) -
-- guard each one so an outage (or Studio with API access off) degrades to
-- "session-only leaderboard data" instead of crashing this module's
-- require() and every Service after it.
local function safeOrderedStore(name: string): OrderedDataStore?
	local ok, store = pcall(function()
		return DataStoreService:GetOrderedDataStore(name)
	end)
	if not ok then
		warn("[LeaderboardService] OrderedDataStore unavailable (" .. name .. "): " .. tostring(store)
			.. " - boards will show live session data only")
		return nil
	end
	return store
end

local winsStore = safeOrderedStore(LeaderboardConfig.WINS_STORE)
local coinsStore = safeOrderedStore(LeaderboardConfig.COINS_STORE)
local bestTimeStore = safeOrderedStore(LeaderboardConfig.BEST_TIME_STORE)

-- // Value formatting

-- Best times are STORED as whole milliseconds (OrderedDataStore values must
-- be integers; ms keeps ties precise) and DISPLAYED as one consistent
-- format with centisecond precision: "58.17s" under a minute, "1:24.53" at
-- a minute or more.
local function formatRaceTime(milliseconds: number): string
	local totalCentis = math.floor(milliseconds / 10 + 0.5)
	local minutes = totalCentis // 6000
	local seconds = (totalCentis % 6000) // 100
	local centis = totalCentis % 100
	if minutes > 0 then
		return ("%d:%02d.%02d"):format(minutes, seconds, centis)
	end
	return ("%d.%02ds"):format(seconds, centis)
end

-- Coin totals abbreviate once they'd crowd the value column (the rows are
-- TextScaled, so huge raw numbers just shrink into unreadability).
local function formatCoins(value: number): string
	if value >= 1000000 then
		return ("%.1fM"):format(value / 1000000)
	end
	if value >= 10000 then
		return ("%.1fK"):format(value / 1000)
	end
	return tostring(value)
end

-- // Board definitions
--
-- One definition per physical board. Placement, size, colors, and titles
-- all live on the declared instances (default.project.json + the model
-- files), NOT here - this table only maps each Part name to its data:
--   Fetch     -> the board's OrderedDataStore + sort direction
--   LiveValue -> the board's stat from a present player's cached data
--                (nil = no entry), for the live-session overlay
--   Valid     -> guards BOTH store entries and live values, so malformed/
--                placeholder data is skipped instead of displayed or sorted
--   Format    -> value -> display string
local BOARD_DEFS = {
	{
		PartName = "LeaderboardWins",
		Fetch = function()
			return winsStore, false
		end,
		LiveValue = function(data: { [string]: any }): number?
			return data.Wins
		end,
		Valid = function(value: number): boolean
			return value >= 0
		end,
		Format = function(value: number): string
			return tostring(math.floor(value))
		end,
	},
	{
		PartName = "LeaderboardCoins",
		Fetch = function()
			return coinsStore, false
		end,
		LiveValue = function(data: { [string]: any }): number?
			return data.Coins
		end,
		Valid = function(value: number): boolean
			return value >= 0
		end,
		Format = function(value: number): string
			return formatCoins(math.floor(value))
		end,
	},
	{
		PartName = "LeaderboardBestTime",
		Fetch = function()
			return bestTimeStore, true -- ascending: fastest (lowest ms) first
		end,
		LiveValue = function(data: { [string]: any }): number?
			-- Same whole-millisecond unit the store mirrors.
			if type(data.BestTimeSeconds) == "number" and data.BestTimeSeconds > 0 then
				return math.floor(data.BestTimeSeconds * 1000)
			end
			return nil
		end,
		Valid = function(value: number): boolean
			return value > 0 and value < MAX_PLAUSIBLE_TIME_MS
		end,
		Format = formatRaceTime,
	},
}

-- // Caches (usernames + thumbnails, so repeat refreshes don't re-request)

local nameCache: { [number]: string } = {}
local thumbCache: { [number]: string } = {}

local function resolveName(userId: number): string
	if nameCache[userId] then
		return nameCache[userId]
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	-- Fallback keeps the row rendering (one failed lookup must not blank the
	-- board); NOT cached, so a later refresh can retry the real name.
	if not (ok and name) then
		return "Player" .. userId
	end
	nameCache[userId] = name
	return name
end

local function resolveThumb(userId: number): string
	if thumbCache[userId] then
		return thumbCache[userId]
	end
	local ok, content = pcall(function()
		return Players:GetUserThumbnailAsync(userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
	end)
	if ok and content then
		thumbCache[userId] = content
		return content
	end
	-- Fallback: the rbxthumb content URI needs no server web call - the
	-- client resolves it - so avatars still render when the async fetch
	-- fails (Studio without API access, transient web errors). Not cached,
	-- so a later refresh can retry the primary path.
	return ("rbxthumb://type=AvatarHeadShot&id=%d&w=100&h=100"):format(userId)
end

-- // Stat mirroring (cache -> OrderedDataStores, budget-aware)
--
-- DataChanged snapshots the player's latest stats into dirtyStats; the
-- flush loop (Start) writes dirty players every MIRROR_INTERVAL_SECONDS,
-- and PlayerRemoving flushes immediately so a leaver's final stats land.
-- Snapshotting at mark time (not flush time) matters: by the time the
-- leave-flush runs, PlayerDataService may already have dropped the cache.

-- Keys: "Wins" | "Coins" | "BestTimeMs" (absent = nothing valid to mirror).
type StatSnapshot = { [string]: number }

local dirtyStats: { [Player]: StatSnapshot } = {}
local lastPushed: { [Player]: StatSnapshot } = {}

local function snapshotStats(data: { [string]: any }): StatSnapshot
	return {
		Wins = if type(data.Wins) == "number" and data.Wins >= 0 then math.floor(data.Wins) else nil,
		Coins = if type(data.Coins) == "number" and data.Coins >= 0 then math.floor(data.Coins) else nil,
		BestTimeMs = if type(data.BestTimeSeconds) == "number" and data.BestTimeSeconds > 0
			then math.floor(data.BestTimeSeconds * 1000)
			else nil,
	}
end

local function markDirty(player: Player, data: { [string]: any })
	dirtyStats[player] = snapshotStats(data)
end

-- Writes one player's snapshot to the three stores, skipping values that
-- haven't changed since the last successful write (SetAsync on identical
-- data is pure budget waste). Each write is pcall-isolated; a failure
-- leaves lastPushed unset so the next flush retries it.
local function pushPlayerStats(player: Player, stats: StatSnapshot)
	local key = tostring(player.UserId)
	local pushed = lastPushed[player] or {}
	lastPushed[player] = pushed

	local function write(store: OrderedDataStore?, field: string)
		local value = stats[field]
		if not store or value == nil or pushed[field] == value then
			return
		end
		task.spawn(function()
			local ok, err = pcall(function()
				store:SetAsync(key, value)
			end)
			if ok then
				pushed[field] = value
			else
				warn(("[LeaderboardService] %s mirror write failed for %s: %s - will retry on the next flush (every %ds)"):format(
					field,
					player.Name,
					tostring(err),
					LeaderboardConfig.MIRROR_INTERVAL_SECONDS
				))
			end
		end)
	end

	write(winsStore, "Wins")
	write(coinsStore, "Coins")
	write(bestTimeStore, "BestTimeMs")
end

local function flushDirtyStats()
	local batch: { [Player]: StatSnapshot } = {}
	for player, stats in pairs(dirtyStats) do
		batch[player] = stats
	end
	table.clear(dirtyStats)
	for player, stats in pairs(batch) do
		pushPlayerStats(player, stats)
	end
end

-- // Reading the top entries

-- One warning per board per failure streak (not one every refresh), with a
-- recovery note when the store comes back.
local fetchWarned: { [string]: boolean } = {}

local function fetchTop(def): { { UserId: number, Name: string, Value: number } }
	local store, ascending = def.Fetch()
	if not store then
		return {}
	end

	local ok, pages = pcall(function()
		return store:GetSortedAsync(ascending, LeaderboardConfig.TOP_COUNT)
	end)
	if not ok then
		if not fetchWarned[def.PartName] then
			fetchWarned[def.PartName] = true
			warn(("[LeaderboardService] %s: GetSortedAsync failed (%s) - showing live session data only; retrying every %ds"):format(
				def.PartName,
				tostring(pages),
				LeaderboardConfig.REFRESH_INTERVAL_SECONDS
			))
		end
		return {}
	end
	if fetchWarned[def.PartName] then
		fetchWarned[def.PartName] = nil
		print(("[LeaderboardService] %s: store fetch recovered"):format(def.PartName))
	end

	local entries = {}
	for _, entry in ipairs(pages:GetCurrentPage()) do
		-- Malformed entries (non-numeric key/value, implausible value) are
		-- skipped so one bad row can't poison sorting or crash the refresh.
		local userId = tonumber(entry.key)
		local value = tonumber(entry.value)
		if userId and value and def.Valid(value) then
			table.insert(entries, { UserId = userId, Name = resolveName(userId), Value = value })
		end
	end
	return entries
end

-- // Board GUI
--
-- The SurfaceGui and all of its rows are declared in the Rojo project
-- (assets/leaderboards/*.model.json), so they already exist on each board
-- Part in Studio. collectRows() gathers references into that declared
-- structure; nothing here constructs boards or GUIs at runtime. Rows are
-- PERMANENT and reused - "clearing" a row means blanking its text/image,
-- never destroying UI.

type Row = { rank: TextLabel, avatar: ImageLabel, name: TextLabel, value: TextLabel }
local boardStates: { [number]: { part: BasePart, rows: { Row } } } = {}

-- Walks BoardGui > Background > Rows > Row<N> and returns the row label
-- references, or nil if the structure doesn't match (deleted/mangled GUI).
local function collectRows(boardGui: Instance): { Row }?
	local background = boardGui:FindFirstChild("Background")
	local rowsContainer = background and background:FindFirstChild("Rows")
	if not rowsContainer then
		return nil
	end

	local rows: { Row } = {}
	for rank = 1, LeaderboardConfig.TOP_COUNT do
		local row = rowsContainer:FindFirstChild("Row" .. rank)
		local rankLabel = row and row:FindFirstChild("Rank")
		local avatar = row and row:FindFirstChild("Avatar")
		local nameLabel = row and row:FindFirstChild("PlayerName")
		local valueLabel = row and row:FindFirstChild("Value")
		if not (rankLabel and avatar and nameLabel and valueLabel) then
			return nil
		end
		table.insert(rows, {
			rank = rankLabel :: TextLabel,
			avatar = avatar :: ImageLabel,
			name = nameLabel :: TextLabel,
			value = valueLabel :: TextLabel,
		})
	end
	return rows
end

-- One warning per board per missing/mangled streak (reset when it's fixed).
local boardWarned: { [string]: boolean } = {}

-- Finds the declared board Part (Workspace.Lobby.<PartName>; recursive
-- search under the Lobby folder tolerates Studio re-organization) and
-- gathers its BoardGui row references. Idempotent per refresh; the cached
-- row references are reused while the declared structure is intact. A
-- missing Part or mangled BoardGui is warned about ONCE and SKIPPED - never
-- recreated, cloned, moved, or resized in code (the declared instances are
-- the only physical boards, which is also what guarantees Play mode can't
-- produce duplicates).
local function ensureBoard(index: number)
	local def = BOARD_DEFS[index]
	local state = boardStates[index]

	local lobby = Workspace:FindFirstChild(LOBBY_FOLDER_NAME)
	local part = lobby and lobby:FindFirstChild(def.PartName, true)
	if not part or not part:IsA("BasePart") then
		boardStates[index] = nil
		if not boardWarned[def.PartName] then
			boardWarned[def.PartName] = true
			warn(("[LeaderboardService] missing 'Workspace.%s.%s' - restore it (declared in default.project.json); this board won't display until then (rechecked every %ds)"):format(
				LOBBY_FOLDER_NAME,
				def.PartName,
				LeaderboardConfig.REFRESH_INTERVAL_SECONDS
			))
		end
		return
	end

	local boardGui = part:FindFirstChild("BoardGui")
	if state and state.part == part and boardGui then
		boardWarned[def.PartName] = nil
		return -- declared structure intact, cached rows still valid
	end

	local rows = boardGui and collectRows(boardGui)
	if not rows then
		boardStates[index] = nil
		if not boardWarned[def.PartName] then
			boardWarned[def.PartName] = true
			warn(("[LeaderboardService] '%s' BoardGui missing or structure unexpected (need BoardGui > Background > Rows > Row1..%d > Rank/Avatar/PlayerName/Value) - restore it (declared in assets/leaderboards/*.model.json); this board won't display until then"):format(
				def.PartName,
				LeaderboardConfig.TOP_COUNT
			))
		end
		return
	end
	boardWarned[def.PartName] = nil
	boardStates[index] = { part = part, rows = rows }
end

local function updateBoard(index: number)
	ensureBoard(index)
	local def = BOARD_DEFS[index]
	local state = boardStates[index]
	if not state then
		return
	end

	local _, ascending = def.Fetch()
	local entries = fetchTop(def)

	-- Live-session overlay: the store page only knows what's been mirrored
	-- AND fetched successfully - a fresh server, a Studio session without
	-- API access (stores nil), or a player whose stats changed seconds ago
	-- all left the boards showing "---" or stale values. Present players'
	-- cached stats are authoritative for them right now, so upsert those
	-- over the page (real Player.Name too - no web lookup needed), then
	-- re-sort and trim. Cross-server history still comes from the store.
	local byUserId: { [number]: any } = {}
	for _, entry in ipairs(entries) do
		byUserId[entry.UserId] = entry
	end
	for _, player in ipairs(Players:GetPlayers()) do
		local data = PlayerDataService.Get(player)
		local liveValue = data and def.LiveValue(data)
		if liveValue and def.Valid(liveValue) then
			local existing = byUserId[player.UserId]
			if existing then
				existing.Name = player.Name
				existing.Value = liveValue
			else
				local entry = { UserId = player.UserId, Name = player.Name, Value = liveValue }
				byUserId[player.UserId] = entry
				table.insert(entries, entry)
			end
		end
	end
	table.sort(entries, function(a, b)
		if ascending then
			return a.Value < b.Value
		end
		return a.Value > b.Value
	end)

	-- Rows beyond the entry count are blanked, never destroyed (the row
	-- frames and rank labels are permanent declared UI).
	for rank, row in ipairs(state.rows) do
		local entry = entries[rank]
		if entry then
			row.name.Text = entry.Name
			row.value.Text = def.Format(entry.Value)
			-- Avatar resolution can yield (web call), so it must not block
			-- the rest of the board; a failure falls back to rbxthumb.
			task.spawn(function()
				local thumb = resolveThumb(entry.UserId)
				if row.avatar.Parent then
					row.avatar.Image = thumb
				end
			end)
		else
			row.name.Text = "---"
			row.value.Text = ""
			row.avatar.Image = ""
		end
	end
end

-- Each board refreshes independently: Best Time throwing must not stop
-- Coins or Wins from updating (and must not kill the refresh loop - that
-- was possible before, where one malformed entry ended every future
-- refresh of every board).
local refreshWarned: { [number]: boolean } = {}

local function refreshAll()
	for index = 1, #BOARD_DEFS do
		local ok, err = pcall(updateBoard, index)
		if not ok then
			if not refreshWarned[index] then
				refreshWarned[index] = true
				warn(("[LeaderboardService] %s refresh failed: %s - other boards unaffected; retrying every %ds"):format(
					BOARD_DEFS[index].PartName,
					tostring(err),
					LeaderboardConfig.REFRESH_INTERVAL_SECONDS
				))
			end
		else
			refreshWarned[index] = nil
		end
	end
end

-- // Lifecycle

function LeaderboardService.Init()
	PlayerDataService.DataChanged.Event:Connect(markDirty)

	Players.PlayerRemoving:Connect(function(player)
		-- Final flush so a leaver's last stats reach the boards; snapshots
		-- were taken at mutation time, so this works even if
		-- PlayerDataService has already dropped its cache entry.
		local stats = dirtyStats[player]
		dirtyStats[player] = nil
		if stats then
			pushPlayerStats(player, stats)
		end
		lastPushed[player] = nil
	end)

	for index = 1, #BOARD_DEFS do
		ensureBoard(index)
	end
end

function LeaderboardService.Start()
	-- Display refresh (read side).
	task.spawn(function()
		while true do
			refreshAll()
			task.wait(LeaderboardConfig.REFRESH_INTERVAL_SECONDS)
		end
	end)

	-- Stat mirror flush (write side) - see the header for why this is
	-- interval-batched instead of per-mutation.
	task.spawn(function()
		while true do
			task.wait(LeaderboardConfig.MIRROR_INTERVAL_SECONDS)
			flushDirtyStats()
		end
	end)
end

return LeaderboardService
