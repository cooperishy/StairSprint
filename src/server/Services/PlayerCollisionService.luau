--[[
	PlayerCollisionService

	Puts every character part in a "Players" collision group that does not
	collide with itself, so racers walk straight through each other instead
	of shoving on the narrow steps - while still colliding normally with the
	map (the default group <-> Players stays collidable).

	Covers every part a character ever gains: the parts present when
	CharacterAdded fires, plus a DescendantAdded watcher for everything
	Roblox attaches afterwards (appearance loading swaps body parts in,
	accessories arrive with their Handle parts, tools parent MeshParts on
	equip). The watcher lives on the character Model, so it dies with the
	character - no connection management needed across respawns.

	No dependencies; purely additive - nothing else in the codebase touches
	CollisionGroup.
]]

local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")

local PlayerCollisionService = {}

local GROUP_NAME = "Players"

local function assignPart(instance: Instance)
	if instance:IsA("BasePart") then
		instance.CollisionGroup = GROUP_NAME
	end
end

local function assignCharacter(character: Model)
	for _, descendant in ipairs(character:GetDescendants()) do
		assignPart(descendant)
	end
	character.DescendantAdded:Connect(assignPart)
end

function PlayerCollisionService.Init()
	-- Registering twice throws; pcall keeps a hot-reload/second-Init from
	-- taking the Service down (the group persists in the place once made).
	pcall(function()
		PhysicsService:RegisterCollisionGroup(GROUP_NAME)
	end)
	PhysicsService:CollisionGroupSetCollidable(GROUP_NAME, GROUP_NAME, false)

	local function watchCharacters(player: Player)
		player.CharacterAdded:Connect(assignCharacter)
		if player.Character then
			assignCharacter(player.Character)
		end
	end
	Players.PlayerAdded:Connect(watchCharacters)
	for _, player in ipairs(Players:GetPlayers()) do
		watchCharacters(player)
	end
end

function PlayerCollisionService.Start() end

return PlayerCollisionService
