--[[
	RaceProgressService

	Tracks each active player's furthest step reached during a race (via
	StaircaseService.StepTouched) and broadcasts live rank/progress/elapsed
	time to all clients once per second while Racing. StaircaseService fires
	a generic "a player touched step N of M" signal without knowing
	anything about ranking or UI - this Service is what turns that into
	standings, keeping the two decoupled.

	Death = back to the bottom (RoundService respawn-teleports racers to
	RaceStart), so a racer's tracked progress resets to 0 the moment they
	die - the same rule RNGEventService applies to its own step tracking.
	Without that reset, a leader who died kept 1st place on stale progress
	until they re-climbed past it. Resets re-broadcast immediately so every
	client's placement reorders right away instead of on the next 1s tick.

	Requires RoundService and StaircaseService one-directionally; neither
	requires this back.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local RoundService = require(script.Parent:WaitForChild("RoundService"))
local StaircaseService = require(script.Parent:WaitForChild("StaircaseService"))

local RaceProgressService = {}

local progressRemote = Remotes.Get("RaceProgressUpdated")

-- reachedAt (os.clock of the last forward step) is the tie-break: at equal
-- progress, whoever got there first ranks higher, and the ordering stays
-- stable between broadcasts instead of flickering on sort order.
local progress: { [Player]: { stepIndex: number, totalSteps: number, reachedAt: number } } = {}
local raceStartClock: number? = nil
local broadcastThread: thread? = nil

local function buildStandings(): { { name: string, percent: number } }
	local entries = {}
	for player, entry in pairs(progress) do
		table.insert(entries, {
			name = player.Name,
			percent = entry.totalSteps > 0 and (entry.stepIndex / entry.totalSteps) or 0,
			reachedAt = entry.reachedAt,
		})
	end
	table.sort(entries, function(a, b)
		if a.percent ~= b.percent then
			return a.percent > b.percent
		end
		if a.reachedAt ~= b.reachedAt then
			return a.reachedAt < b.reachedAt
		end
		return a.name < b.name
	end)

	local standings = {}
	for _, entry in ipairs(entries) do
		table.insert(standings, { name = entry.name, percent = entry.percent })
	end
	return standings
end

local function broadcastStandings()
	local elapsed = raceStartClock and (os.clock() - raceStartClock) or 0
	progressRemote:FireAllClients(buildStandings(), elapsed)
end

local function onStepTouched(player: Player, stepIndex: number, totalSteps: number)
	-- Entries are created only in onRaceStarted, for that race's active
	-- players - anyone else touching a step (a spectator who joined
	-- mid-round, an admin flying around) must not appear in the standings.
	local entry = progress[player]
	if not entry then
		return
	end
	entry.totalSteps = totalSteps
	if stepIndex > entry.stepIndex then
		entry.stepIndex = stepIndex
		entry.reachedAt = os.clock()
	end
end

-- Death/respawn: back to step 0 (see module header). Broadcast right away
-- so the former leader's slot reorders immediately for everyone.
local function resetProgress(player: Player)
	local entry = progress[player]
	if not entry or entry.stepIndex == 0 then
		return
	end
	entry.stepIndex = 0
	entry.reachedAt = os.clock()
	if RoundService.GetStatus() == "Racing" then
		broadcastStandings()
	end
end

local function broadcastLoop()
	while RoundService.GetStatus() == "Racing" do
		broadcastStandings()
		task.wait(1)
	end
end

local function onRaceStarted()
	progress = {}
	local now = os.clock()
	for _, player in ipairs(RoundService.GetActivePlayers()) do
		progress[player] = { stepIndex = 0, totalSteps = 0, reachedAt = now }
	end
	raceStartClock = now
	broadcastThread = task.spawn(broadcastLoop)
end

local function onPlayerRemoving(player: Player)
	-- Drop leavers from the live standings (their ghost rank confused the
	-- "1st / N" display) and release the Player key.
	progress[player] = nil
end

local function onRaceEnded()
	if broadcastThread then
		task.cancel(broadcastThread)
		broadcastThread = nil
	end
	raceStartClock = nil
end

-- // Lifecycle

function RaceProgressService.Init()
	StaircaseService.StepTouched.Event:Connect(onStepTouched)
	RoundService.RaceStarted.Event:Connect(onRaceStarted)
	RoundService.RaceEnded.Event:Connect(onRaceEnded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)

	-- Reset on Died (the instant the leader drops, not seconds later at
	-- respawn) AND on CharacterAdded (covers respawn paths that skip Died,
	-- e.g. an admin LoadCharacter). resetProgress is idempotent.
	local function watchCharacters(player: Player)
		player.CharacterAdded:Connect(function(character)
			resetProgress(player)
			local humanoid = character:WaitForChild("Humanoid", 10)
			if humanoid and humanoid:IsA("Humanoid") then
				humanoid.Died:Connect(function()
					resetProgress(player)
				end)
			end
		end)
	end
	Players.PlayerAdded:Connect(watchCharacters)
	for _, player in ipairs(Players:GetPlayers()) do
		watchCharacters(player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.Died:Connect(function()
				resetProgress(player)
			end)
		end
	end
end

function RaceProgressService.Start() end

return RaceProgressService
