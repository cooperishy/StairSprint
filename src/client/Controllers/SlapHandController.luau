--[[
	SlapHandController

	Client half of the Slap Hands: purely feedback, zero authority.

	- Watches the local player's Backpack/Character for a Slap Hand tool
	  (SlapHandService grants one at race start / respawn and removes it at
	  race end) and shows/hides the SlapHandHud cooldown chip to match.
	- Listens to the SlapHandCooldown remote - fired only when the server
	  ACCEPTS a swing - and runs the chip's local countdown from the true
	  server cooldown value. Exploiting the UI changes nothing: the server
	  keeps its own clock and silently ignores early swings.
	- Hides the chip on any round status that isn't Racing (defense in
	  depth - the tool removal already covers the normal path).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local SlapHandConfig = require(Shared:WaitForChild("Config"):WaitForChild("SlapHandConfig"))

local ClientRoot = script.Parent.Parent
local SlapHandHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("SlapHandHud"))

local SlapHandController = {}

local toolNames: { [string]: boolean } = {}
for _, item in ipairs(SlapHandConfig.ITEMS) do
	toolNames[item.ToolName] = true
end

local function hasSlapHand(): boolean
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		for _, child in ipairs(backpack:GetChildren()) do
			if child:IsA("Tool") and toolNames[child.Name] then
				return true
			end
		end
	end
	local character = player.Character
	if character then
		for _, child in ipairs(character:GetChildren()) do
			if child:IsA("Tool") and toolNames[child.Name] then
				return true
			end
		end
	end
	return false
end

local function refreshVisibility()
	SlapHandHud.SetVisible(hasSlapHand())
end

-- The tool moves between Backpack and Character as it's equipped/unequipped
-- and is destroyed at race end - watching both containers' child events
-- covers every transition (including respawns, which replace both).
local function watchContainer(container: Instance)
	container.ChildAdded:Connect(refreshVisibility)
	container.ChildRemoved:Connect(refreshVisibility)
end

function SlapHandController.Init()
	SlapHandHud.Mount()

	Remotes.Get("SlapHandCooldown").OnClientEvent:Connect(function(_itemId: string, cooldownSeconds: number)
		SlapHandHud.StartCooldown(cooldownSeconds)
	end)

	Remotes.Get("RoundStatusChanged").OnClientEvent:Connect(function(status: string)
		if status ~= "Racing" then
			SlapHandHud.SetVisible(false)
		else
			refreshVisibility()
		end
	end)

	player.ChildAdded:Connect(function(child)
		if child:IsA("Backpack") then
			watchContainer(child)
			refreshVisibility()
		end
	end)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		watchContainer(backpack)
	end

	player.CharacterAdded:Connect(function(character)
		watchContainer(character)
		refreshVisibility()
	end)
	if player.Character then
		watchContainer(player.Character)
	end

	refreshVisibility()
end

function SlapHandController.Start() end

return SlapHandController
