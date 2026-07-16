-- Presentation-only: live race position/rank + elapsed timer + a progress
-- bar for the local player's own climb. RaceProgressController drives it.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local player = Players.LocalPlayer

local Theme = require(script.Parent:WaitForChild("Theme"))

local RaceProgressHud = {}

local screenGui: ScreenGui
local panel: Frame
local positionLabel: TextLabel
local timerLabel: TextLabel
local barBackground: Frame
local barFill: Frame

local function build()
	screenGui = Theme.CreateScreenGui("RaceProgressHud", Theme.DISPLAY_ORDER.Hud)

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 1)
	panel.Position = UDim2.new(0.5, 0, 1, -16)
	panel.Size = UDim2.new(0, 280, 0, 76)
	panel.Visible = false
	panel.Parent = screenGui
	Theme.ApplyPanelStyle(panel)

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 10)
	padding.PaddingLeft = UDim.new(0, 14)
	padding.PaddingRight = UDim.new(0, 14)
	padding.Parent = panel

	positionLabel = Instance.new("TextLabel")
	positionLabel.Name = "PositionLabel"
	positionLabel.Size = UDim2.new(0.6, 0, 0, 28)
	positionLabel.BackgroundTransparency = 1
	positionLabel.Font = Theme.Fonts.Header
	positionLabel.TextSize = 22
	positionLabel.TextXAlignment = Enum.TextXAlignment.Left
	positionLabel.TextColor3 = Theme.Colors.Text
	positionLabel.Text = ""
	positionLabel.Parent = panel

	timerLabel = Instance.new("TextLabel")
	timerLabel.Name = "TimerLabel"
	timerLabel.AnchorPoint = Vector2.new(1, 0)
	timerLabel.Position = UDim2.new(1, 0, 0, 0)
	timerLabel.Size = UDim2.new(0.35, 0, 0, 28)
	timerLabel.BackgroundTransparency = 1
	timerLabel.Font = Theme.Fonts.Body
	timerLabel.TextSize = 18
	timerLabel.TextXAlignment = Enum.TextXAlignment.Right
	timerLabel.TextColor3 = Theme.Colors.TextMuted
	timerLabel.Text = ""
	timerLabel.Parent = panel

	barBackground = Instance.new("Frame")
	barBackground.Name = "BarBackground"
	barBackground.Position = UDim2.new(0, 0, 0, 40)
	barBackground.Size = UDim2.new(1, 0, 0, 12)
	barBackground.BackgroundColor3 = Theme.Colors.PanelDeep
	barBackground.BorderSizePixel = 0
	barBackground.Parent = panel

	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(1, 0)
	barCorner.Parent = barBackground

	local barStroke = Instance.new("UIStroke")
	barStroke.Color = Color3.fromRGB(16, 16, 22)
	barStroke.Thickness = 1.5
	barStroke.Transparency = 0.5
	barStroke.Parent = barBackground

	barFill = Instance.new("Frame")
	barFill.Name = "BarFill"
	barFill.Size = UDim2.new(0, 0, 1, 0)
	barFill.BackgroundColor3 = Theme.Colors.AccentFill -- was gold: yellow GUI backgrounds are banned
	barFill.BorderSizePixel = 0
	barFill.Parent = barBackground

	local fillGradient = Instance.new("UIGradient")
	fillGradient.Color = ColorSequence.new(Color3.fromRGB(255, 235, 160), Color3.new(1, 1, 1))
	fillGradient.Rotation = 0
	fillGradient.Parent = barFill

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = barFill

	Theme.ApplyResponsiveScale(panel)
end

function RaceProgressHud.Mount()
	if not screenGui then
		build()
	end
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

local RANK_COLORS = {
	[1] = Theme.Colors.Gold,
	[2] = Theme.Colors.Silver,
	[3] = Theme.Colors.Bronze,
}

local function ordinal(n: number): string
	local suffix = "th"
	if n % 100 < 11 or n % 100 > 13 then
		if n % 10 == 1 then
			suffix = "st"
		elseif n % 10 == 2 then
			suffix = "nd"
		elseif n % 10 == 3 then
			suffix = "rd"
		end
	end
	return n .. suffix
end

function RaceProgressHud.Show()
	panel.Visible = true
	Theme.PopIn(panel)
end

function RaceProgressHud.Hide()
	panel.Visible = false
end

local RANK_MEDALS = { [1] = "🥇 ", [2] = "🥈 ", [3] = "🥉 " }

function RaceProgressHud.Update(rank: number, totalRacers: number, percent: number, elapsedSeconds: number)
	local medal = RANK_MEDALS[rank] or ""
	positionLabel.Text = if totalRacers > 0 then (medal .. ordinal(rank) .. " / " .. totalRacers) else "--"
	positionLabel.TextColor3 = RANK_COLORS[rank] or Theme.Colors.Text
	timerLabel.Text = string.format("%.1fs", elapsedSeconds)

	TweenService:Create(barFill, TweenInfo.new(0.3), {
		Size = UDim2.new(math.clamp(percent, 0, 1), 0, 1, 0),
	}):Play()
end

return RaceProgressHud
