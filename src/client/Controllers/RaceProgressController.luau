-- Listens for RaceProgressUpdated and drives RaceProgressHud. Shows/hides
-- based on round status (only relevant while Racing).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local ClientRoot = script.Parent.Parent
local RaceProgressHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("RaceProgressHud"))

local RaceProgressController = {}

local function onProgressUpdated(standings: { any }, elapsedSeconds: number)
	for rank, entry in ipairs(standings) do
		if entry.name == player.Name then
			RaceProgressHud.Update(rank, #standings, entry.percent, elapsedSeconds)
			return
		end
	end
end

local function onRoundStatusChanged(status: string)
	if status == "Racing" then
		RaceProgressHud.Show()
	else
		RaceProgressHud.Hide()
	end
end

function RaceProgressController.Init()
	RaceProgressHud.Mount()
	Remotes.Get("RaceProgressUpdated").OnClientEvent:Connect(onProgressUpdated)
	Remotes.Get("RoundStatusChanged").OnClientEvent:Connect(onRoundStatusChanged)
end

function RaceProgressController.Start() end

return RaceProgressController
