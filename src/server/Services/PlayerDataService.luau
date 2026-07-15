--[[
	PlayerDataService

	Loads, caches, and saves each player's persistent data (wins, coins,
	best time, purchases, cosmetics) via DataStoreService. Other Services
	should read/write through the public functions below - nothing else
	should touch the DataStore directly.

	Listens to RoundService.RaceStarted/RaceEnded to award the winner a Win,
	a coin reward, and (if it's their fastest run) a new best time. Same
	one-directional dependency pattern as StaircaseService: PlayerDataService
	requires RoundService, never the reverse.

	Simplification: saves assume a player is only ever connected to one
	server at a time (true for a game this size), so UpdateAsync just
	overwrites with the cached table rather than merging against concurrent
	sessions. A game that needs real cross-server session locking would want
	a dedicated library for that.
]]

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local PlayerDataConfig = require(Shared:WaitForChild("Config"):WaitForChild("PlayerDataConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local RoundService = require(script.Parent:WaitForChild("RoundService"))
-- For end-of-round checkpoint participation rewards (GetMilestonesReached).
-- One-directional: StaircaseService never requires this back.
local StaircaseService = require(script.Parent:WaitForChild("StaircaseService"))

local PlayerDataService = {}

-- Fired (player, data) once a player's data has finished loading - other
-- server Services can wait on this before reading PlayerDataService.Get().
PlayerDataService.DataLoaded = Instance.new("BindableEvent")

-- Fired (player, data) whenever cached data mutates - LeaderboardService
-- and similar Services subscribe to this instead of polling.
PlayerDataService.DataChanged = Instance.new("BindableEvent")

-- GetDataStore() throws synchronously (not just the async Get/SetAsync
-- calls) when DataStores aren't available - Studio Access to API Services
-- is off, or the place has never been published. That would otherwise crash
-- this whole module's require() and, with it, every Service after it in
-- init.server.luau's list. Guard it so the game still runs; data just won't
-- persist until DataStores are actually available.
local dataStoreOk, dataStore = pcall(function()
	return DataStoreService:GetDataStore(PlayerDataConfig.DATASTORE_NAME)
end)
if not dataStoreOk then
	warn("[PlayerDataService] DataStores unavailable (" .. tostring(dataStore) .. ") - data will not persist this session.")
	dataStore = nil
end

local playerDataUpdatedRemote = Remotes.Get("PlayerDataUpdated")

local cache: { [Player]: { [string]: any } } = {}
local raceStartClock: number? = nil

-- The only keys the UpdateSetting remote may write (all boolean). Add new
-- client-configurable settings here AND to DEFAULT_DATA.Settings.
local ALLOWED_SETTINGS: { [string]: boolean } = {
	MusicEnabled = true,
	SfxEnabled = true,
}

-- // Helpers

local function deepCopy(source: { [string]: any }): { [string]: any }
	local copy = {}
	for key, value in pairs(source) do
		copy[key] = if type(value) == "table" then deepCopy(value) else value
	end
	return copy
end

-- Fills in any keys saved data is missing (e.g. after DEFAULT_DATA gains a
-- new field) without overwriting anything the player already has saved.
local function applyDefaults(data: { [string]: any }, defaults: { [string]: any })
	for key, defaultValue in pairs(defaults) do
		if data[key] == nil then
			data[key] = if type(defaultValue) == "table" then deepCopy(defaultValue) else defaultValue
		elseif type(defaultValue) == "table" and type(data[key]) == "table" then
			applyDefaults(data[key], defaultValue)
		end
	end
end

local function fireDataChanged(player: Player)
	local data = cache[player]
	if data then
		playerDataUpdatedRemote:FireClient(player, data)
		PlayerDataService.DataChanged:Fire(player, data)
	end
end

-- // Load / Save

local function loadData(player: Player): { [string]: any }
	local data

	if dataStore then
		for attempt = 1, PlayerDataConfig.SAVE_RETRY_ATTEMPTS do
			local ok, result = pcall(function()
				return dataStore:GetAsync("Player_" .. player.UserId)
			end)
			if ok then
				data = result
				break
			end
			warn(("[PlayerDataService] GetAsync failed for %s (attempt %d): %s"):format(player.Name, attempt, tostring(result)))
			task.wait(PlayerDataConfig.SAVE_RETRY_BACKOFF_SECONDS)
		end
	end

	data = data or {}
	applyDefaults(data, PlayerDataConfig.DEFAULT_DATA)
	return data
end

local function saveData(player: Player)
	local data = cache[player]
	if not data or not dataStore then
		return
	end

	for attempt = 1, PlayerDataConfig.SAVE_RETRY_ATTEMPTS do
		local ok, err = pcall(function()
			dataStore:UpdateAsync("Player_" .. player.UserId, function()
				return data
			end)
		end)
		if ok then
			return
		end
		warn(("[PlayerDataService] UpdateAsync failed for %s (attempt %d): %s"):format(player.Name, attempt, tostring(err)))
		task.wait(PlayerDataConfig.SAVE_RETRY_BACKOFF_SECONDS)
	end

	warn(("[PlayerDataService] Giving up saving data for %s after %d attempts"):format(player.Name, PlayerDataConfig.SAVE_RETRY_ATTEMPTS))
end

-- // Public API

function PlayerDataService.Get(player: Player): { [string]: any }?
	return cache[player]
end

-- Re-pushes a player's current data without changing it - for Services that
-- mutate the cached table directly (e.g. ShopService equipping a cosmetic)
-- and need clients/subscribers to see the update.
function PlayerDataService.Sync(player: Player)
	fireDataChanged(player)
end

-- Persists a player's data immediately (yields through the DataStore write).
-- For mutations that must not wait for the autosave: daily-reward claims and
-- Robux purchases - RobuxShopService in particular must know the coins are
-- durably saved BEFORE it marks the receipt processed, or a crash in between
-- means the player paid and got nothing.
function PlayerDataService.SaveNow(player: Player)
	saveData(player)
end

function PlayerDataService.AddWin(player: Player)
	local data = cache[player]
	if not data then
		return
	end
	data.Wins += 1
	fireDataChanged(player)
end

function PlayerDataService.AddCoins(player: Player, amount: number)
	local data = cache[player]
	if not data then
		return
	end
	data.Coins = math.max(0, data.Coins + amount)
	fireDataChanged(player)
end

function PlayerDataService.SetBestTime(player: Player, seconds: number)
	local data = cache[player]
	if not data then
		return
	end
	if data.BestTimeSeconds < 0 or seconds < data.BestTimeSeconds then
		data.BestTimeSeconds = seconds
		fireDataChanged(player)
	end
end

-- // Admin hooks (AdminService) - same cache-mutation + fireDataChanged
-- // pattern as the setters above, so changes sync and save normally.

function PlayerDataService.SetCoins(player: Player, amount: number)
	local data = cache[player]
	if not data then
		return
	end
	data.Coins = math.max(0, math.floor(amount))
	fireDataChanged(player)
end

function PlayerDataService.SetWins(player: Player, amount: number)
	local data = cache[player]
	if not data then
		return
	end
	data.Wins = math.max(0, math.floor(amount))
	fireDataChanged(player)
end

function PlayerDataService.AddWins(player: Player, amount: number)
	local data = cache[player]
	if not data then
		return
	end
	data.Wins = math.max(0, data.Wins + math.floor(amount))
	fireDataChanged(player)
end

-- Re-fetches the player's data from the DataStore and replaces the cache
-- with it (admin/testing hook: see what's actually persisted without a
-- rejoin). Unsaved in-session changes are discarded by design.
function PlayerDataService.ReloadData(player: Player)
	local data = loadData(player)
	cache[player] = data
	PlayerDataService.DataLoaded:Fire(player, data)
	fireDataChanged(player)
end

-- Replaces the player's cached data with a fresh copy of DEFAULT_DATA and
-- saves immediately, so the reset survives even a server crash right after.
function PlayerDataService.ResetData(player: Player)
	local fresh = {}
	applyDefaults(fresh, PlayerDataConfig.DEFAULT_DATA)
	cache[player] = fresh
	fireDataChanged(player)
	task.spawn(saveData, player)
end

-- // Round integration

-- Global round-reward coin multiplier (the admin panel's cross-server
-- "DOUBLE COINS" event sets it on every server via MessagingService).
-- Applies to BOTH the winner's reward and checkpoint participation coins,
-- so "double coins" means what it says for everyone in the round.
-- Auto-reverts after its duration; setting a new one replaces the timer.
local winCoinMultiplier = 1
local multiplierThread: thread? = nil

function PlayerDataService.SetWinCoinMultiplier(multiplier: number, durationSeconds: number)
	if multiplierThread then
		task.cancel(multiplierThread)
		multiplierThread = nil
	end
	winCoinMultiplier = math.max(1, multiplier)
	print(("[PlayerDataService] Win coin multiplier x%g for %ds"):format(winCoinMultiplier, durationSeconds))
	multiplierThread = task.delay(durationSeconds, function()
		winCoinMultiplier = 1
		multiplierThread = nil
		print("[PlayerDataService] Win coin multiplier back to x1")
	end)
end

local function onRaceStarted()
	raceStartClock = os.clock()
end

local function onRaceEnded(winner: Player?)
	-- Checkpoint participation: every active NON-winner earns coins for the
	-- distinct milestone checkpoints (25/50/75%) they touched this round -
	-- awarded exactly once, here at round end. Farming is impossible by
	-- construction: StaircaseService tracks milestones as a per-course SET
	-- (re-touching adds nothing, death/respawn doesn't clear it, and the set
	-- resets only when the next round's course generates). Winnerless
	-- timeouts still pay participation - nobody won, so everyone qualifies.
	for _, player in ipairs(RoundService.GetActivePlayers()) do
		if player ~= winner and cache[player] then
			local checkpoints = StaircaseService.GetMilestonesReached(player)
			if checkpoints > 0 then
				local coins = math.floor(PlayerDataConfig.CHECKPOINT_COIN_REWARD * checkpoints * winCoinMultiplier)
				PlayerDataService.AddCoins(player, coins)
				Remotes.Get("ParticipationAwarded"):FireClient(player, {
					Checkpoints = checkpoints,
					Coins = coins,
				})
			end
		end
	end

	if not winner or not cache[winner] then
		raceStartClock = nil
		return
	end

	local coinReward = math.floor(PlayerDataConfig.WIN_COIN_REWARD * winCoinMultiplier)
	PlayerDataService.AddWin(winner)
	PlayerDataService.AddCoins(winner, coinReward)

	-- Winner ceremony payload: the clients' end-of-round card shows the
	-- winning time, coins earned, and whether it's a new personal best.
	-- isNewBest must be computed BEFORE SetBestTime overwrites the record.
	-- coinsEarned is the base win reward; gamepass bonuses (VIP/DoubleCoins)
	-- are granted separately by GamepassService and still flash the winner's
	-- own coin counter.
	local elapsed = raceStartClock and (os.clock() - raceStartClock)
	local data = cache[winner]
	local isNewBest = elapsed ~= nil and (data.BestTimeSeconds < 0 or elapsed < data.BestTimeSeconds)

	if elapsed then
		PlayerDataService.SetBestTime(winner, elapsed)
	end

	Remotes.Get("WinnerCelebration"):FireAllClients({
		winnerName = winner.Name,
		timeSeconds = elapsed,
		coinsEarned = coinReward,
		isNewBest = isNewBest,
	})

	raceStartClock = nil
end

-- // Lifecycle

local function onPlayerAdded(player: Player)
	local data = loadData(player)
	cache[player] = data
	print(("[PlayerDataService] Loaded data for %s"):format(player.Name))
	PlayerDataService.DataLoaded:Fire(player, data)
	fireDataChanged(player)
end

function PlayerDataService.Init()
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		saveData(player)
		cache[player] = nil
	end)

	RoundService.RaceStarted.Event:Connect(onRaceStarted)
	RoundService.RaceEnded.Event:Connect(onRaceEnded)

	-- Initial-state handshake: the one FireClient in onPlayerAdded raced the
	-- client's own loading (data often finishes loading before the client's
	-- controllers have connected to PlayerDataUpdated, so the snapshot was
	-- lost and every data-driven Hud sat empty until the next mutation).
	-- The client fires ClientReady once its listeners exist; if the data is
	-- already loaded we re-send it, and if it isn't, onPlayerAdded's own
	-- fireDataChanged will reach the now-listening client when it finishes.
	Remotes.Get("ClientReady").OnServerEvent:Connect(function(player)
		if cache[player] then
			fireDataChanged(player)
		end
	end)

	-- Client settings toggles. Strictly whitelisted: only known keys, only
	-- booleans - a client can never write arbitrary fields into its data.
	Remotes.GetFunction("UpdateSetting").OnServerInvoke = function(player, key, value)
		local data = cache[player]
		if not data or type(key) ~= "string" or not ALLOWED_SETTINGS[key] or typeof(value) ~= "boolean" then
			return false
		end
		data.Settings[key] = value
		fireDataChanged(player)
		return true
	end

	game:BindToClose(function()
		for _, player in Players:GetPlayers() do
			saveData(player)
		end
	end)
end

function PlayerDataService.Start()
	task.spawn(function()
		while true do
			task.wait(PlayerDataConfig.AUTOSAVE_INTERVAL_SECONDS)
			for _, player in Players:GetPlayers() do
				saveData(player)
			end
		end
	end)
end

return PlayerDataService
