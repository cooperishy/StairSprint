--[[
	RoundService

	Owns the round state machine for Stair Sprint RNG:
	Lobby -> Intermission -> Countdown -> Racing -> Ended -> (loop)

	Other Services plug in later without RoundService needing to know about
	them, by subscribing to these events:
	- RoundService.StatusChanged (newStatus, oldStatus)
	- RoundService.RaceStarted   ()               -- movement was just unlocked
	- RoundService.RaceEnded     (winner: Player?) -- round just finished

	e.g. StaircaseService will listen for StatusChanged -> "Intermission" to
	build the course, and StatusChanged -> "Ended" to clean it up.
	RNGEventService will listen for RaceStarted/RaceEnded to know when to run.
	PlayerDataService/LeaderboardService will listen for RaceEnded to award
	the winner their Win stat.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RoundConfig = require(Shared:WaitForChild("Config"):WaitForChild("RoundConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local MovementService = require(script.Parent:WaitForChild("MovementService"))

type RoundStatus = "Lobby" | "Intermission" | "Countdown" | "Racing" | "Ended"

local RoundService = {}

-- // Public state

RoundService.Status = "Lobby" :: RoundStatus

-- // Public events - BindableEvents so other server Services can subscribe
-- // without RoundService requiring them back. Keeps systems decoupled.

RoundService.StatusChanged = Instance.new("BindableEvent")
RoundService.RaceStarted = Instance.new("BindableEvent")
RoundService.RaceEnded = Instance.new("BindableEvent")

-- Internal: fired by EndRound() (or the safety timeout) to interrupt a race.
local endRequested = Instance.new("BindableEvent")

-- // Private state

local activePlayers: { [Player]: boolean } = {}

local roundStatusRemote = Remotes.Get("RoundStatusChanged")
local lobbyCountdownRemote = Remotes.Get("LobbyCountdownTick")
local raceCountdownRemote = Remotes.Get("RaceCountdownTick")

-- // Status

-- The last broadcast status payload + when it was set, so a client that
-- joins (or finishes loading) mid-round can be caught up on request instead
-- of staring at an empty Hud until the next transition.
local currentStatusData: { [string]: any }? = nil
local statusSetAtClock = os.clock()

local function setStatus(newStatus: RoundStatus, data: { [string]: any }?)
	local oldStatus = RoundService.Status
	RoundService.Status = newStatus
	currentStatusData = data
	statusSetAtClock = os.clock()
	print(("[RoundService] %s -> %s"):format(oldStatus, newStatus))
	roundStatusRemote:FireAllClients(newStatus, data)
	RoundService.StatusChanged:Fire(newStatus, oldStatus)
end

-- Sends the current status to one client. For the Racing phase the race
-- timer's durationSeconds is adjusted down by how long the race has already
-- been running, so a late loader's countdown matches everyone else's.
local function sendStatusSnapshot(player: Player)
	local data = currentStatusData
	if data and data.durationSeconds then
		data = table.clone(data)
		data.durationSeconds = math.max(0, data.durationSeconds - (os.clock() - statusSetAtClock))
	end
	roundStatusRemote:FireClient(player, RoundService.Status, data)
end

function RoundService.GetStatus(): RoundStatus
	return RoundService.Status
end

function RoundService.GetActivePlayers(): { Player }
	local list = {}
	for player in pairs(activePlayers) do
		table.insert(list, player)
	end
	return list
end

-- Ends the current race early. The finish line calls
-- RoundService.EndRound(winningPlayer); the safety timeout calls it with
-- nil. Safe for any Service to call once it requires RoundService.
--
-- raceEnding makes the call idempotent per race: the status stays "Racing"
-- until runEndRound flips it, so without this guard a finish touch and the
-- timeout landing on the same frame would both pass the status check and
-- Fire twice - and once one end request is accepted, later ones (including
-- late finish touches) must be ignored.
local raceEnding = false

function RoundService.EndRound(winner: Player?)
	if RoundService.Status ~= "Racing" then
		warn("[RoundService] EndRound() called while status is " .. RoundService.Status .. " (ignored)")
		return
	end
	if raceEnding then
		return
	end
	raceEnding = true
	endRequested:Fire(winner)
end

-- Admin hook: skips the remainder of the lobby countdown (the only long
-- wait in the round loop - Intermission itself is ~1s + the 3s race
-- countdown). Returns false outside the Lobby phase.
local skipLobbyCountdown = false

function RoundService.SkipLobbyCountdown(): boolean
	if RoundService.Status ~= "Lobby" then
		return false
	end
	skipLobbyCountdown = true
	return true
end

-- // Movement lock
--
-- Delegated to MovementService: the lock is one input into its composed
-- movement stats, so unlocking restores boosts/coils instead of a hard reset
-- that used to wipe every other system's modifiers.

local function setMovementLocked(player: Player, locked: boolean)
	MovementService.SetLocked(player, locked)
end

-- // Teleporting

local function getSpawnPart(name: string): BasePart?
	local part = Workspace:FindFirstChild(name)
	if part and part:IsA("BasePart") then
		return part
	end
	warn(("[RoundService] missing spawn part '%s' in Workspace"):format(name))
	return nil
end

-- THE lobby spawn: Workspace.Lobby.LobbySpawn (declared in
-- default.project.json), the single source of truth for every lobby
-- teleport and respawn - round-end returns, the admin panel's ReturnLobby,
-- and Player.RespawnLocation all resolve through here. Deliberately no
-- fallback part and no hardcoded coordinates: if the declared part is gone
-- the warning says exactly what to restore.
function RoundService.GetLobbySpawn(): BasePart?
	local lobby = Workspace:FindFirstChild(RoundConfig.LOBBY_FOLDER_NAME)
	local spawnPart = lobby and lobby:FindFirstChild(RoundConfig.LOBBY_SPAWN_NAME)
	if spawnPart and spawnPart:IsA("BasePart") then
		return spawnPart
	end
	warn(("[RoundService] missing lobby spawn 'Workspace.%s.%s' - restore it (declared in default.project.json); lobby teleports and respawns are broken until then"):format(
		RoundConfig.LOBBY_FOLDER_NAME,
		RoundConfig.LOBBY_SPAWN_NAME
	))
	return nil
end

local function teleportPlayer(player: Player, part: BasePart)
	local character = player.Character
	if not character then
		return
	end

	-- Scatter arrivals across the middle ~70% of the pad instead of stacking
	-- everyone on its exact center (player-player collisions are off, so a
	-- pile-up wouldn't push anyone, but it still reads as one merged blob).
	local offsetX = (math.random() - 0.5) * part.Size.X * 0.7
	local offsetZ = (math.random() - 0.5) * part.Size.Z * 0.7
	character:PivotTo(part.CFrame + Vector3.new(offsetX, 3, offsetZ))

	local rootPart = character:FindFirstChild("HumanoidRootPart")
	if rootPart and rootPart:IsA("BasePart") then
		rootPart.AssemblyLinearVelocity = Vector3.zero
	end
end

local function teleportActivePlayers(part: BasePart)
	for player in pairs(activePlayers) do
		teleportPlayer(player, part)
	end
end

-- // Phases

local function runLobbyPhase()
	setStatus("Lobby")

	for _, player in pairs(Players:GetPlayers()) do
		setMovementLocked(player, false)
	end

	if #Players:GetPlayers() < RoundConfig.MIN_PLAYERS_TO_START then
		print("[RoundService] Waiting for players...")
	end
	while #Players:GetPlayers() < RoundConfig.MIN_PLAYERS_TO_START do
		lobbyCountdownRemote:FireAllClients(-1) -- -1 = "waiting for players", for future UI
		task.wait(1)
	end

	for secondsLeft = RoundConfig.LOBBY_COUNTDOWN_SECONDS, 0, -1 do
		if skipLobbyCountdown then
			break
		end
		lobbyCountdownRemote:FireAllClients(secondsLeft)
		task.wait(1)
	end
	skipLobbyCountdown = false
end

local function runIntermission()
	setStatus("Intermission")

	table.clear(activePlayers)
	for _, player in pairs(Players:GetPlayers()) do
		activePlayers[player] = true
	end

	local selectedCount = 0
	for _ in pairs(activePlayers) do
		selectedCount += 1
	end
	print(("[RoundService] %d player(s) selected for this round"):format(selectedCount))

	local startPart = getSpawnPart(RoundConfig.RACE_START_NAME)
	if startPart then
		teleportActivePlayers(startPart)
	end

	for player in pairs(activePlayers) do
		setMovementLocked(player, true)
	end

	task.wait(1) -- let teleports settle before the race countdown begins
end

local function runRaceCountdown()
	setStatus("Countdown")

	for secondsLeft = RoundConfig.RACE_COUNTDOWN_SECONDS, 1, -1 do
		raceCountdownRemote:FireAllClients(tostring(secondsLeft))
		task.wait(1)
	end
	raceCountdownRemote:FireAllClients("GO!")
end

local function runActiveRace(): Player?
	raceEnding = false -- fresh race, EndRound may accept one request again

	-- durationSeconds lets clients render a live countdown that matches the
	-- timeout below without any further server->client ticking.
	setStatus("Racing", { durationSeconds = RoundConfig.MAX_RACE_DURATION_SECONDS })

	for player in pairs(activePlayers) do
		setMovementLocked(player, false)
	end

	RoundService.RaceStarted:Fire()

	-- The timeout goes through EndRound like every other end request, so the
	-- raceEnding guard is the single arbiter of "the round ends exactly once".
	local timeoutThread = task.delay(RoundConfig.MAX_RACE_DURATION_SECONDS, function()
		RoundService.EndRound(nil)
	end)

	-- Blocks here until RoundService.EndRound(...) is called (finish line,
	-- admin command, or the safety timeout above).
	local winner: Player? = endRequested.Event:Wait()

	-- Only cancel the timeout if it hasn't run. With Immediate signal
	-- behavior the timeout's Fire resumes this thread NESTED INSIDE the
	-- timeout thread itself, leaving it in the "normal" (not suspended)
	-- state - task.cancel on it then THROWS, killing the whole round loop
	-- and freezing the game in "Racing" forever. That was the "timer hits
	-- zero but the round never ends" bug.
	if coroutine.status(timeoutThread) == "suspended" then
		task.cancel(timeoutThread)
	end

	RoundService.RaceEnded:Fire(winner)
	return winner
end

-- Holds the winner completely still for the ceremony (every camera is
-- pointed at them): movement/jump lock through MovementService, tools
-- unequipped so they can't be swung, and the root anchored - anchoring is
-- what actually stops shift-lock/camera-driven rotation and any physics
-- nudge, which the WalkSpeed lock alone can't. Reversed just before the
-- lobby teleport.
local function setWinnerFrozen(winner: Player?, frozen: boolean)
	if not winner then
		return
	end
	setMovementLocked(winner, frozen)

	local character = winner.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and frozen then
		humanoid:UnequipTools()
	end

	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		root.Anchored = frozen
	end
end

local function runEndRound(winner: Player?)
	if winner then
		print(("[RoundService] Round ended - winner: %s"):format(winner.Name))
	else
		print("[RoundService] Round ended - no winner")
	end

	setWinnerFrozen(winner, true)
	setStatus("Ended", winner and { winnerName = winner.Name } or nil)

	task.wait(RoundConfig.END_ROUND_DELAY_SECONDS)

	setWinnerFrozen(winner, false)
	local lobbyPart = RoundService.GetLobbySpawn()

	-- Anyone whose character is well outside the lobby is out on the race
	-- side (there is no walkable path between the zones), whether or not
	-- they're still in activePlayers - e.g. someone who joined mid-round and
	-- got moved by an admin teleport. The lobby's far corner is ~130 studs
	-- from LobbySpawn; the race platform is ~700 away.
	local function isNearLobby(player: Player): boolean
		if not lobbyPart then
			return true
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not root or not root:IsA("BasePart") then
			-- Mid-respawn: the only SpawnLocation is in the lobby, and
			-- onCharacterAdded ignores non-race statuses, so they land there.
			return true
		end
		return (root.Position - lobbyPart.Position).Magnitude < 200
	end

	-- EVERY player goes back to the lobby before the next round, not just
	-- the active set - the round must never strand anyone on the race side.
	for _, player in ipairs(Players:GetPlayers()) do
		setMovementLocked(player, false)
		if lobbyPart and (activePlayers[player] or not isNearLobby(player)) then
			teleportPlayer(player, lobbyPart)
		end
	end

	table.clear(activePlayers)
end

-- // Main loop

local function roundLoop()
	while true do
		runLobbyPhase()
		runIntermission()
		runRaceCountdown()
		local winner = runActiveRace()
		runEndRound(winner)
	end
end

-- // Lifecycle

-- Dying mid-round is no longer a trip out of the race: the only
-- SpawnLocation is in the lobby, so a respawned racer must be teleported
-- back to the bottom of the staircase and kept in the round. They only
-- return to the lobby when someone wins or the round timer expires
-- (runEndRound handles both).
local function onCharacterAdded(player: Player, character: Model)
	if not activePlayers[player] then
		return
	end
	character:WaitForChild("HumanoidRootPart", 5)
	task.wait() -- let the default spawn placement finish before overriding it

	if not activePlayers[player] then
		return
	end
	local status = RoundService.Status
	if status ~= "Intermission" and status ~= "Countdown" and status ~= "Racing" then
		return
	end

	local startPart = getSpawnPart(RoundConfig.RACE_START_NAME)
	if startPart then
		teleportPlayer(player, startPart)
	end
	-- Match the phase's movement rules (dying during the countdown must not
	-- grant early movement).
	setMovementLocked(player, status ~= "Racing")
end

function RoundService.Init()
	-- Fast respawns: dying (or falling off the staircase - RagdollService
	-- ends falls in a death) should put the player back in the race almost
	-- immediately. Respawn placement is unchanged: the lobby SpawnLocation,
	-- then onCharacterAdded below teleports mid-round racers to RaceStart.
	Players.RespawnTime = RoundConfig.RESPAWN_SECONDS

	Players.PlayerRemoving:Connect(function(player)
		activePlayers[player] = nil
	end)

	-- Catch-up snapshot for clients that finish loading mid-round (see
	-- sendStatusSnapshot). Without this, a mid-race joiner's Hud showed
	-- nothing until the round's next transition.
	Remotes.Get("ClientReady").OnServerEvent:Connect(sendStatusSnapshot)

	local function watchRespawns(player: Player)
		-- Pin every spawn (first join and each respawn) to the official
		-- lobby spawn. This stays set during races too - that IS the race
		-- respawn rule: dead racers respawn at the lobby spawn, and
		-- onCharacterAdded below teleports the still-active ones to
		-- RaceStart. (LobbySpawn is also the only SpawnLocation, so this is
		-- belt and braces against any future spawn part additions.)
		local lobbySpawn = RoundService.GetLobbySpawn()
		if lobbySpawn and lobbySpawn:IsA("SpawnLocation") then
			player.RespawnLocation = lobbySpawn
		end

		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
	end
	Players.PlayerAdded:Connect(watchRespawns)
	for _, player in ipairs(Players:GetPlayers()) do
		watchRespawns(player)
	end
end

function RoundService.Start()
	task.spawn(roundLoop)
end

return RoundService
