--[[
	LobbyService

	Builds the lobby's static decoration once at server start: corner lamp
	posts. Deliberately minimal - the physical shop kiosks were removed
	(shops live entirely in the UI buttons), the start pad's floating
	"START PAD" billboard was removed too (the pad itself is the LobbySpawn
	part declared in default.project.json), and the leaderboard wall is
	declared in default.project.json + managed by LeaderboardService, so the
	lobby stays clean with the leaderboards as its centerpiece.

	No round/game-state dependency - built once and never regenerated.
]]

local Workspace = game:GetService("Workspace")

-- The lobby's declared instances live under Workspace.Lobby (see
-- default.project.json); the spawn check below is only a sanity gate for
-- the decorations - teleport/respawn flows resolve the spawn through
-- RoundService.GetLobbySpawn().
local LOBBY_FOLDER_NAME = "Lobby"
local LOBBY_SPAWN_NAME = "LobbySpawn"

-- World-fixed lamp post positions: the lobby floor is a 140x140 square
-- centered at the origin (see default.project.json).
local LAMP_POSITIONS = {
	Vector3.new(-45, 0, -45),
	Vector3.new(45, 0, -45),
	Vector3.new(-45, 0, 45),
	Vector3.new(45, 0, 45),
}

local LobbyService = {}

-- Classic lamp post: dark pole, bright yellow lamp cube, warm PointLight.
local function buildLampPost(position: Vector3)
	local post = Instance.new("Part")
	post.Name = "LampPost"
	post.Anchored = true
	post.Material = Enum.Material.Plastic
	post.Color = Color3.fromRGB(99, 95, 98) -- Dark stone grey
	post.Size = Vector3.new(1, 10, 1)
	post.CFrame = CFrame.new(position.X, 5, position.Z)
	post.Parent = Workspace

	local lamp = Instance.new("Part")
	lamp.Name = "LampHead"
	lamp.Anchored = true
	lamp.Material = Enum.Material.Plastic
	lamp.Color = Color3.fromRGB(245, 205, 48) -- Bright yellow
	lamp.Size = Vector3.new(1.6, 1.6, 1.6)
	lamp.CFrame = CFrame.new(position.X, 10.8, position.Z)
	lamp.Parent = Workspace

	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 225, 160)
	light.Brightness = 1.2
	light.Range = 24
	light.Parent = lamp
end

function LobbyService.Init()
	local lobby = Workspace:FindFirstChild(LOBBY_FOLDER_NAME)
	local lobbySpawn = lobby and lobby:FindFirstChild(LOBBY_SPAWN_NAME)
	if not lobbySpawn or not lobbySpawn:IsA("BasePart") then
		warn(("[LobbyService] missing 'Workspace.%s.%s' - skipping lobby decorations"):format(LOBBY_FOLDER_NAME, LOBBY_SPAWN_NAME))
		return
	end

	for _, position in ipairs(LAMP_POSITIONS) do
		buildLampPost(position)
	end
end

function LobbyService.Start() end

return LobbyService
