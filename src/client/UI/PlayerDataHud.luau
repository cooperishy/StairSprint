--[[
	PlayerDataHud

	Presentation-only: the STATS modal - coins, wins, and best time as big
	icon-chip rows. Opened from the sidebar's STATS button; the always-visible
	coin counter lives on the sidebar's currency card (Sidebar.SetCoins), not
	here. PlayerDataController drives both via Update.
]]

local Players = game:GetService("Players")
local player = Players.LocalPlayer

local Theme = require(script.Parent:WaitForChild("Theme"))

local PlayerDataHud = {}

local ROW_HEIGHT = 54

local screenGui: ScreenGui
local panel: Frame
local modal

type StatRow = { value: TextLabel }
local statRows: { [string]: StatRow } = {}

-- icon: an emoji string, or nil for the vector coin icon (the 🪙 emoji
-- doesn't render on Roblox - see Theme.CreateCoinIcon).
local function makeStatRow(parent: Instance, order: number, icon: string?, label: string, accent: Color3): StatRow
	local row = Instance.new("Frame")
	row.Name = label
	row.LayoutOrder = order
	row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	row.BackgroundColor3 = Theme.Colors.PanelBackgroundLight
	row.BackgroundTransparency = 0.1
	row.BorderSizePixel = 0
	row.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = row

	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(176, 178, 194))
	gradient.Parent = row

	local chip = Instance.new("Frame")
	chip.Name = "Chip"
	chip.AnchorPoint = Vector2.new(0, 0.5)
	chip.Position = UDim2.new(0, 10, 0.5, 0)
	chip.Size = UDim2.new(0, 36, 0, 36)
	chip.BackgroundColor3 = accent
	chip.BorderSizePixel = 0
	chip.Parent = row

	local chipCorner = Instance.new("UICorner")
	chipCorner.CornerRadius = UDim.new(0, 10)
	chipCorner.Parent = chip

	local chipGradient = Instance.new("UIGradient")
	chipGradient.Rotation = 90
	chipGradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(180, 180, 195))
	chipGradient.Parent = chip

	if icon then
		local chipIcon = Instance.new("TextLabel")
		chipIcon.Size = UDim2.new(1, 0, 1, 0)
		chipIcon.BackgroundTransparency = 1
		chipIcon.TextSize = 19
		chipIcon.Font = Theme.Fonts.Body
		chipIcon.Text = icon
		chipIcon.Parent = chip
	else
		local coinIcon = Theme.CreateCoinIcon(22)
		coinIcon.AnchorPoint = Vector2.new(0.5, 0.5)
		coinIcon.Position = UDim2.new(0.5, 0, 0.5, 0)
		coinIcon.Parent = chip
	end

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Position = UDim2.new(0, 58, 0, 0)
	nameLabel.Size = UDim2.new(1, -170, 1, 0)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Theme.Fonts.Body
	nameLabel.TextSize = 16
	nameLabel.TextColor3 = Theme.Colors.TextMuted
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameLabel.Text = label
	nameLabel.Parent = row

	local value = Instance.new("TextLabel")
	value.AnchorPoint = Vector2.new(1, 0)
	value.Position = UDim2.new(1, -14, 0, 0)
	value.Size = UDim2.new(0, 110, 1, 0)
	value.BackgroundTransparency = 1
	value.Font = Theme.Fonts.Header
	value.TextSize = 22
	value.TextColor3 = Theme.Colors.Text
	value.TextXAlignment = Enum.TextXAlignment.Right
	value.Text = "-"
	value.Parent = row

	return { value = value }
end

local function build()
	screenGui = Theme.CreateScreenGui("PlayerDataHud", Theme.DISPLAY_ORDER.Modal)

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.new(0.5, 0, 0.5, 0)
	panel.Size = UDim2.new(0, 400, 0, 292)
	panel.Visible = false
	panel.Parent = screenGui
	Theme.ApplyPanelStyle(panel)

	modal = Theme.MakeModal(panel)
	Theme.CreateHeader(panel, "📊", "YOUR STATS", Theme.Colors.AccentBlue, modal.Close)

	local listFrame = Instance.new("Frame")
	listFrame.Name = "List"
	listFrame.BackgroundTransparency = 1
	listFrame.Position = UDim2.new(0, 16, 0, Theme.HEADER_HEIGHT + 14)
	listFrame.Size = UDim2.new(1, -32, 0, 0)
	listFrame.AutomaticSize = Enum.AutomaticSize.Y
	listFrame.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = listFrame

	statRows.Coins = makeStatRow(listFrame, 1, nil, "Coins", Theme.Colors.Accent)
	statRows.Wins = makeStatRow(listFrame, 2, "🏆", "Wins", Theme.Colors.AccentBlue)
	statRows.Best = makeStatRow(listFrame, 3, "⏱", "Best Time", Theme.Colors.Success)

	Theme.ApplyResponsiveScale(panel)
end

function PlayerDataHud.Mount()
	if not screenGui then
		build()
	end
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

function PlayerDataHud.Toggle()
	if modal then
		modal.Toggle()
	end
end

local function formatTime(seconds: number): string
	if seconds < 0 then
		return "--"
	end
	return string.format("%.1fs", seconds)
end

function PlayerDataHud.Update(data: { [string]: any })
	statRows.Coins.value.Text = tostring(data.Coins)
	statRows.Wins.value.Text = tostring(data.Wins)
	statRows.Best.value.Text = formatTime(data.BestTimeSeconds)
end

return PlayerDataHud
