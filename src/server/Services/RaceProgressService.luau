--[[
	RaceProgressService

	Tracks each active player's furthest step reached during a race (via
	StaircaseService.StepTouched) and broadcasts live rank/progress/elapsed
	time to all clients once per second while Racing. StaircaseService fires
	a generic "a player touched step N of M" signal without knowing
	anything about ranking or UI - this Service is what turns that into
	standings, keeping the two decoupled.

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

local progress: { [Player]: { stepIndex: number, totalSteps: number } } = {}
local raceStartClock: number? = nil
local broadcastThread: thread? = nil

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
	end
end

local function buildStandings(): { { name: string, percent: number } }
	local standings = {}
	for player, entry in pairs(progress) do
		table.insert(standings, {
			name = player.Name,
			percent = entry.totalSteps > 0 and (entry.stepIndex / entry.totalSteps) or 0,
		})
	end
	table.sort(standings, function(a, b)
		return a.percent > b.percent
	end)
	return standings
end

local function broadcastLoop()
	while RoundService.GetStatus() == "Racing" do
		local elapsed = raceStartClock and (os.clock() - raceStartClock) or 0
		progressRemote:FireAllClients(buildStandings(), elapsed)
		task.wait(1)
	end
end

local function onRaceStarted()
	progress = {}
	for _, player in ipairs(RoundService.GetActivePlayers()) do
		progress[player] = { stepIndex = 0, totalSteps = 0 }
	end
	raceStartClock = os.clock()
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
end

function RaceProgressService.Start() end

return RaceProgressService
