-- Listens for PlayerDataUpdated and drives the sidebar's coin counter plus
-- the Stats modal (opened from the sidebar's STATS button).

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local ClientRoot = script.Parent.Parent
local PlayerDataHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("PlayerDataHud"))
local Sidebar = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sidebar"))

local PlayerDataController = {}

function PlayerDataController.Init()
	PlayerDataHud.Mount()
	Sidebar.RegisterButton("Stats", PlayerDataHud.Toggle)

	Remotes.Get("PlayerDataUpdated").OnClientEvent:Connect(function(data)
		Sidebar.SetCoins(data.Coins)
		PlayerDataHud.Update(data)
	end)
end

function PlayerDataController.Start() end

return PlayerDataController
