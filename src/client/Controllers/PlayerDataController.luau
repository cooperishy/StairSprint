-- Listens for PlayerDataUpdated and drives the sidebar's coin counter plus
-- the Stats modal (opened from the sidebar's STATS button). Also surfaces
-- the end-of-round checkpoint participation reward as a toast.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local ClientRoot = script.Parent.Parent
local PlayerDataHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("PlayerDataHud"))
local Sidebar = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sidebar"))
local Notifier = require(ClientRoot:WaitForChild("UI"):WaitForChild("Notifier"))

local PlayerDataController = {}

function PlayerDataController.Init()
	PlayerDataHud.Mount()
	Sidebar.RegisterButton("Stats", PlayerDataHud.Toggle)

	Remotes.Get("PlayerDataUpdated").OnClientEvent:Connect(function(data)
		Sidebar.SetCoins(data.Coins)
		PlayerDataHud.Update(data)
	end)

	-- Non-winners' checkpoint coins (server-awarded at round end). The coin
	-- counter itself updates through PlayerDataUpdated; this toast is the
	-- "why did my coins go up" explanation.
	Remotes.Get("ParticipationAwarded").OnClientEvent:Connect(function(info)
		if type(info) == "table" and type(info.Coins) == "number" and type(info.Checkpoints) == "number" then
			Notifier.Show(
				("Reached checkpoint %d - +%d 💰 participation reward!"):format(info.Checkpoints, info.Coins),
				"success"
			)
		end
	end)
end

function PlayerDataController.Start() end

return PlayerDataController
