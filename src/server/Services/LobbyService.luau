--[[
	LobbyService

	Builds the lobby's static decoration once at server start: corner lamp
	posts and the start-pad marker. Deliberately minimal - the physical shop
	kiosks were removed (shops live entirely in the UI buttons), and the
	leaderboard wall is declared in default.project.json + managed by
	LeaderboardService, so the lobby stays clean with the leaderboards as
	its centerpiece.

	No round/game-state dependency - built once and never regenerated.
]]

local Workspace = game:GetService("Workspace")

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

local function buildStartMarker()
	local part = Workspace:FindFirstChild(LOBBY_SPAWN_NAME)
	if not part then
		return
	end

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Label"
	billboard.Size = UDim2.new(0, 140, 0, 32)
	billboard.StudsOffset = Vector3.new(0, 4, 0)
	billboard.AlwaysOnTop = true
	billboard.Parent = part

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 1
	-- FredokaOne is the game's world-signage font (leaderboard titles, the
	-- END marker) - this was the one GothamBlack in the codebase.
	label.Font = Enum.Font.FredokaOne
	label.TextSize = 18
	label.TextColor3 = Color3.fromRGB(150, 255, 150)
	label.TextStrokeColor3 = Color3.fromRGB(16, 16, 22)
	label.TextStrokeTransparency = 0.3
	label.Text = "START PAD"
	label.Parent = billboard
end

function LobbyService.Init()
	local lobbySpawn = Workspace:FindFirstChild(LOBBY_SPAWN_NAME)
	if not lobbySpawn or not lobbySpawn:IsA("BasePart") then
		warn("[LobbyService] missing '" .. LOBBY_SPAWN_NAME .. "' part in Workspace - skipping lobby decorations")
		return
	end

	for _, position in ipairs(LAMP_POSITIONS) do
		buildLampPost(position)
	end
	buildStartMarker()
end

function LobbyService.Start() end

return LobbyService
