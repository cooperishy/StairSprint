--[[
	LeaderboardService

	Mirrors each player's Wins/Coins/BestTime into OrderedDataStores
	(required for server-side sorted queries) whenever
	PlayerDataService.DataChanged fires, and keeps the lobby's THREE physical
	leaderboards up to date: Top Wins (center), Most Coins, and Best Times.

	The ENTIRE physical leaderboard - board Parts, backdrop wall, AND each
	board's complete SurfaceGui (background, title, five rank rows) - is
	declared in the Rojo project: the Parts in default.project.json, the
	SurfaceGuis in assets/leaderboards/*.model.json (regenerate those with
	assets/leaderboards/generate.ps1 after editing the template). Everything
	exists in Studio before pressing Play and can be moved/resized/edited
	freely. This service finds the Parts BY NAME (LeaderboardWins /
	LeaderboardCoins / LeaderboardBestTime) and ONLY updates displayed
	information: player names, avatar headshots (fetched server-side and
	cached), and stat values. All layout is relative + TextScaled, so
	resizing a board in Studio keeps it readable.

	Fallback only: if a board Part or its BoardGui has been deleted at
	runtime, an identical replacement is built in code so the lobby never
	shows a blank wall.

	Structure contract with the model files (buildBoardGui mirrors it):
	  BoardGui > Background > Rows > Row<N> > Rank / Avatar / PlayerName / Value

	Requires PlayerDataService only; PlayerDataService never requires this
	back (same one-directional pattern as the rest of the codebase).
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local LeaderboardConfig = require(Shared:WaitForChild("Config"):WaitForChild("LeaderboardConfig"))

local PlayerDataService = require(script.Parent:WaitForChild("PlayerDataService"))

local LeaderboardService = {}

local RANK_COLORS = {
	[1] = Color3.fromRGB(255, 215, 0), -- gold
	[2] = Color3.fromRGB(210, 210, 220), -- silver
	[3] = Color3.fromRGB(205, 127, 50), -- bronze
}
local ROW_TEXT_COLOR = Color3.fromRGB(225, 225, 232)

-- GetOrderedDataStore() throws synchronously when DataStores aren't
-- available (same failure mode as GetDataStore() in PlayerDataService) -
-- guard each one so an outage degrades to "no leaderboard data" instead of
-- crashing this module's require() and every Service after it.
local function safeOrderedStore(name: string): OrderedDataStore?
	local ok, store = pcall(function()
		return DataStoreService:GetOrderedDataStore(name)
	end)
	if not ok then
		warn("[LeaderboardService] OrderedDataStore unavailable (" .. name .. "): " .. tostring(store))
		return nil
	end
	return store
end

local winsStore = safeOrderedStore(LeaderboardConfig.WINS_STORE)
local coinsStore = safeOrderedStore(LeaderboardConfig.COINS_STORE)
local bestTimeStore = safeOrderedStore(LeaderboardConfig.BEST_TIME_STORE)

-- One definition per physical board. Fallback CFrame/Size are only used to
-- recreate a board someone deleted; the real placement lives on the Part
-- itself (declared in default.project.json, editable in Studio).
local BOARD_DEFS = {
	{
		PartName = "LeaderboardWins",
		Title = "🏆 TOP WINS",
		Accent = Color3.fromRGB(255, 200, 40),
		FallbackCFrame = CFrame.new(0, 7.5, -6.2),
		FallbackSize = Vector3.new(16, 9, 0.6),
		Fetch = function()
			return winsStore, false
		end,
		Format = function(value: number): string
			return tostring(value)
		end,
	},
	{
		PartName = "LeaderboardCoins",
		Title = "🪙 MOST COINS",
		Accent = Color3.fromRGB(255, 170, 60),
		FallbackCFrame = CFrame.new(-15, 7, -6.2),
		FallbackSize = Vector3.new(12, 8, 0.6),
		Fetch = function()
			return coinsStore, false
		end,
		Format = function(value: number): string
			return tostring(value)
		end,
	},
	{
		PartName = "LeaderboardBestTime",
		Title = "⏱ BEST TIMES",
		Accent = Color3.fromRGB(100, 180, 255),
		FallbackCFrame = CFrame.new(15, 7, -6.2),
		FallbackSize = Vector3.new(12, 8, 0.6),
		Fetch = function()
			return bestTimeStore, true -- ascending: lowest time first
		end,
		Format = function(value: number): string
			return string.format("%.1fs", value / 1000) -- stored as whole milliseconds
		end,
	},
}

-- // Caches

local nameCache: { [number]: string } = {}
local thumbCache: { [number]: string } = {}

local function resolveName(userId: number): string
	if nameCache[userId] then
		return nameCache[userId]
	end
	local ok, name = pcall(function()
		return Players:GetNameFromUserIdAsync(userId)
	end)
	local resolved = (ok and name) or ("Player" .. userId)
	nameCache[userId] = resolved
	return resolved
end

local function resolveThumb(userId: number): string?
	if thumbCache[userId] then
		return thumbCache[userId]
	end
	local ok, content = pcall(function()
		return Players:GetUserThumbnailAsync(userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
	end)
	if ok and content then
		thumbCache[userId] = content
		return content
	end
	return nil
end

-- // Stat mirroring

local function pushPlayerStats(player: Player, data: { [string]: any })
	local key = tostring(player.UserId)

	if winsStore then
		task.spawn(function()
			pcall(function()
				winsStore:SetAsync(key, data.Wins)
			end)
		end)
	end
	if coinsStore then
		task.spawn(function()
			pcall(function()
				coinsStore:SetAsync(key, data.Coins)
			end)
		end)
	end
	if bestTimeStore and data.BestTimeSeconds >= 0 then
		task.spawn(function()
			pcall(function()
				bestTimeStore:SetAsync(key, math.floor(data.BestTimeSeconds * 1000))
			end)
		end)
	end
end

local function fetchTop(store: OrderedDataStore?, ascending: boolean)
	if not store then
		return {}
	end

	local ok, pages = pcall(function()
		return store:GetSortedAsync(ascending, LeaderboardConfig.TOP_COUNT)
	end)
	if not ok then
		warn("[LeaderboardService] GetSortedAsync failed: " .. tostring(pages))
		return {}
	end

	local entries = {}
	for _, entry in ipairs(pages:GetCurrentPage()) do
		local userId = tonumber(entry.key)
		if userId then
			table.insert(entries, { UserId = userId, Name = resolveName(userId), Value = entry.value })
		end
	end
	return entries
end

-- // Board GUI
--
-- The SurfaceGui and all of its rows are declared in the Rojo project
-- (assets/leaderboards/*.model.json), so they already exist on each board
-- Part in Studio. collectRows() gathers references into that declared
-- structure; buildBoardGui() constructs an identical one purely as a
-- fallback for a board someone deleted at runtime.

type Row = { rank: TextLabel, avatar: ImageLabel, name: TextLabel, value: TextLabel }
local boardStates: { { part: BasePart, rows: { Row } } } = {}

-- Walks BoardGui > Background > Rows > Row<N> and returns the row label
-- references, or nil if the structure doesn't match (deleted/mangled GUI).
local function collectRows(boardGui: Instance): { Row }?
	local background = boardGui:FindFirstChild("Background")
	local rowsContainer = background and background:FindFirstChild("Rows")
	if not rowsContainer then
		return nil
	end

	local rows: { Row } = {}
	for rank = 1, LeaderboardConfig.TOP_COUNT do
		local row = rowsContainer:FindFirstChild("Row" .. rank)
		local rankLabel = row and row:FindFirstChild("Rank")
		local avatar = row and row:FindFirstChild("Avatar")
		local nameLabel = row and row:FindFirstChild("PlayerName")
		local valueLabel = row and row:FindFirstChild("Value")
		if not (rankLabel and avatar and nameLabel and valueLabel) then
			return nil
		end
		table.insert(rows, {
			rank = rankLabel :: TextLabel,
			avatar = avatar :: ImageLabel,
			name = nameLabel :: TextLabel,
			value = valueLabel :: TextLabel,
		})
	end
	return rows
end

-- Fallback construction only - mirrors the declared model files exactly
-- (same names, same layout), so collectRows() works on either origin.
local function buildBoardGui(part: BasePart, def): Instance
	local existing = part:FindFirstChild("BoardGui")
	if existing then
		existing:Destroy()
	end

	local surface = Instance.new("SurfaceGui")
	surface.Name = "BoardGui"
	surface.Face = Enum.NormalId.Front
	surface.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	surface.PixelsPerStud = 45
	surface.LightInfluence = 0 -- readable regardless of lighting

	local background = Instance.new("Frame")
	background.Name = "Background"
	background.Size = UDim2.new(1, 0, 1, 0)
	background.BackgroundColor3 = Color3.fromRGB(20, 21, 30)
	background.BackgroundTransparency = 0.02
	background.BorderSizePixel = 0
	background.Parent = surface

	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Position = UDim2.new(0, 0, 0.015, 0)
	title.Size = UDim2.new(1, 0, 0.15, 0)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.FredokaOne
	title.TextScaled = true
	title.TextColor3 = def.Accent
	title.Text = def.Title
	title.Parent = background

	local underline = Instance.new("Frame")
	underline.Name = "Underline"
	underline.AnchorPoint = Vector2.new(0.5, 0)
	underline.Position = UDim2.new(0.5, 0, 0.175, 0)
	underline.Size = UDim2.new(0.55, 0, 0.012, 0)
	underline.BackgroundColor3 = def.Accent
	underline.BorderSizePixel = 0
	underline.Parent = background

	local rowsContainer = Instance.new("Frame")
	rowsContainer.Name = "Rows"
	rowsContainer.Position = UDim2.new(0.04, 0, 0.22, 0)
	rowsContainer.Size = UDim2.new(0.92, 0, 0.75, 0)
	rowsContainer.BackgroundTransparency = 1
	rowsContainer.Parent = background

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0.014, 0)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = rowsContainer

	for rank = 1, LeaderboardConfig.TOP_COUNT do
		local row = Instance.new("Frame")
		row.Name = "Row" .. rank
		row.LayoutOrder = rank
		row.Size = UDim2.new(1, 0, 0.185, 0)
		row.BackgroundColor3 = Color3.fromRGB(32, 34, 46)
		row.BackgroundTransparency = 0.25
		row.BorderSizePixel = 0
		row.Parent = rowsContainer

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.2, 0)
		corner.Parent = row

		local rankLabel = Instance.new("TextLabel")
		rankLabel.Name = "Rank"
		rankLabel.Position = UDim2.new(0.01, 0, 0.1, 0)
		rankLabel.Size = UDim2.new(0.09, 0, 0.8, 0)
		rankLabel.BackgroundTransparency = 1
		rankLabel.Font = Enum.Font.FredokaOne
		rankLabel.TextScaled = true
		rankLabel.TextColor3 = RANK_COLORS[rank] or ROW_TEXT_COLOR
		rankLabel.Text = tostring(rank)
		rankLabel.Parent = row

		local avatar = Instance.new("ImageLabel")
		avatar.Name = "Avatar"
		avatar.AnchorPoint = Vector2.new(0, 0.5)
		avatar.Position = UDim2.new(0.115, 0, 0.5, 0)
		avatar.Size = UDim2.new(0, 0, 0.82, 0)
		avatar.BackgroundColor3 = Color3.fromRGB(45, 47, 60)
		avatar.BackgroundTransparency = 0.3
		avatar.BorderSizePixel = 0
		avatar.Image = ""
		avatar.Parent = row

		local avatarRatio = Instance.new("UIAspectRatioConstraint")
		avatarRatio.AspectRatio = 1
		avatarRatio.DominantAxis = Enum.DominantAxis.Height
		avatarRatio.Parent = avatar

		local avatarCorner = Instance.new("UICorner")
		avatarCorner.CornerRadius = UDim.new(0.25, 0)
		avatarCorner.Parent = avatar

		local nameLabel = Instance.new("TextLabel")
		nameLabel.Name = "PlayerName"
		nameLabel.Position = UDim2.new(0.26, 0, 0.12, 0)
		nameLabel.Size = UDim2.new(0.46, 0, 0.76, 0)
		nameLabel.BackgroundTransparency = 1
		nameLabel.Font = Enum.Font.GothamBold
		nameLabel.TextScaled = true
		nameLabel.TextXAlignment = Enum.TextXAlignment.Left
		nameLabel.TextColor3 = ROW_TEXT_COLOR
		nameLabel.Text = "---"
		nameLabel.Parent = row

		local valueLabel = Instance.new("TextLabel")
		valueLabel.Name = "Value"
		valueLabel.AnchorPoint = Vector2.new(1, 0)
		valueLabel.Position = UDim2.new(0.98, 0, 0.12, 0)
		valueLabel.Size = UDim2.new(0.24, 0, 0.76, 0)
		valueLabel.BackgroundTransparency = 1
		valueLabel.Font = Enum.Font.FredokaOne
		valueLabel.TextScaled = true
		valueLabel.TextXAlignment = Enum.TextXAlignment.Right
		valueLabel.TextColor3 = def.Accent
		valueLabel.Text = ""
		valueLabel.Parent = row
	end

	surface.Parent = part
	return surface
end

-- Finds the board Part and its declared BoardGui, rebuilding either at its
-- default only if it's been deleted/mangled at runtime. Idempotent per
-- refresh; the cached row references are reused while the GUI is intact.
local function ensureBoard(index: number)
	local def = BOARD_DEFS[index]
	local state = boardStates[index]

	local part = Workspace:FindFirstChild(def.PartName)
	if not part or not part:IsA("BasePart") then
		warn(("[LeaderboardService] '%s' missing from Workspace - recreating at its default position"):format(def.PartName))
		part = Instance.new("Part")
		part.Name = def.PartName
		part.Anchored = true
		part.Color = Color3.fromRGB(23, 23, 31)
		part.Size = def.FallbackSize
		part.CFrame = def.FallbackCFrame
		part.Parent = Workspace
	end

	local boardGui = part:FindFirstChild("BoardGui")
	if state and state.part == part and boardGui then
		return -- declared structure intact, cached rows still valid
	end

	local rows = boardGui and collectRows(boardGui)
	if not rows then
		if boardGui then
			warn(("[LeaderboardService] '%s' BoardGui structure unexpected - rebuilding fallback"):format(def.PartName))
		end
		rows = collectRows(buildBoardGui(part, def))
	end
	if rows then
		boardStates[index] = { part = part, rows = rows }
	end
end

local function updateBoard(index: number)
	ensureBoard(index)
	local def = BOARD_DEFS[index]
	local state = boardStates[index]
	if not state then
		return
	end

	local store, ascending = def.Fetch()
	local entries = fetchTop(store, ascending)

	for rank, row in ipairs(state.rows) do
		local entry = entries[rank]
		if entry then
			row.name.Text = entry.Name
			row.value.Text = def.Format(entry.Value)
			task.spawn(function()
				local thumb = resolveThumb(entry.UserId)
				if thumb and row.avatar.Parent then
					row.avatar.Image = thumb
				end
			end)
		else
			row.name.Text = "---"
			row.value.Text = ""
			row.avatar.Image = ""
		end
	end
end

local function refreshAll()
	for index = 1, #BOARD_DEFS do
		updateBoard(index)
	end
end

-- // Lifecycle

function LeaderboardService.Init()
	PlayerDataService.DataChanged.Event:Connect(pushPlayerStats)
	for index = 1, #BOARD_DEFS do
		ensureBoard(index)
	end
end

function LeaderboardService.Start()
	task.spawn(function()
		while true do
			refreshAll()
			task.wait(LeaderboardConfig.REFRESH_INTERVAL_SECONDS)
		end
	end)
end

return LeaderboardService
