--[[
	DailyRewardHud

	Presentation-only: the daily reward modal - seven streak-day cards, the
	current streak, and a big claim button that doubles as the countdown
	until the next reward. Opened from the sidebar's REWARDS button (whose
	pulsing "claimable" badge DailyRewardController drives via
	Sidebar.SetBadge). The controller drives this Hud via SetState; the Hud
	fires the claim callback and renders, nothing more.

	Before the first SetState arrives the claim button shows a disabled
	"LOADING..." so the menu never renders half-empty.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DailyRewardConfig = require(Shared:WaitForChild("Config"):WaitForChild("DailyRewardConfig"))

local Theme = require(script.Parent:WaitForChild("Theme"))

local DailyRewardHud = {}

local ACCENT = Color3.fromRGB(255, 136, 42) -- matches the sidebar's REWARDS button
local DISABLED_COLOR = Color3.fromRGB(88, 90, 104)
local HIGHLIGHT_COLOR = Color3.fromRGB(255, 202, 28)

local screenGui: ScreenGui
local panel: Frame
local modal
local streakLabel: TextLabel
local claimButton: TextButton
local dayCards: { { card: Frame, stroke: UIStroke, dayLabel: TextLabel, rewardLabel: TextLabel } } = {}
local onClaimCallback: (() -> ())? = nil
local currentClaimable = false

local function rewardForDay(day: number): number
	return DailyRewardConfig.BASE_COINS + (day - 1) * DailyRewardConfig.COINS_PER_STREAK_DAY
end

local function buildDayCard(parent: Instance, day: number)
	local card = Instance.new("Frame")
	card.Name = "Day" .. day
	card.LayoutOrder = day
	card.BackgroundColor3 = Theme.Colors.PanelBackgroundLight
	card.BackgroundTransparency = 0.1
	card.BorderSizePixel = 0
	card.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = card

	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(170, 172, 188))
	gradient.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Color = HIGHLIGHT_COLOR
	stroke.Thickness = 2.5
	stroke.Transparency = 1 -- shown only on the next-claim day
	stroke.Parent = card

	local dayLabel = Instance.new("TextLabel")
	dayLabel.Position = UDim2.new(0, 0, 0, 10)
	dayLabel.Size = UDim2.new(1, 0, 0, 18)
	dayLabel.BackgroundTransparency = 1
	dayLabel.Font = Theme.Fonts.Body
	dayLabel.TextSize = 13
	dayLabel.TextColor3 = Theme.Colors.TextMuted
	dayLabel.Text = "Day " .. day
	dayLabel.Parent = card

	local rewardLabel = Instance.new("TextLabel")
	rewardLabel.Position = UDim2.new(0, 0, 0, 36)
	rewardLabel.Size = UDim2.new(1, 0, 0, 26)
	rewardLabel.BackgroundTransparency = 1
	rewardLabel.Font = Theme.Fonts.Header
	rewardLabel.TextSize = 18
	rewardLabel.TextColor3 = Theme.Colors.Accent
	rewardLabel.Text = ("+%d 💰"):format(rewardForDay(day)) -- 💰 not 🪙: the coin emoji doesn't render on Roblox
	rewardLabel.Parent = card

	table.insert(dayCards, { card = card, stroke = stroke, dayLabel = dayLabel, rewardLabel = rewardLabel })
end

local function build()
	screenGui = Theme.CreateScreenGui("DailyRewardHud", Theme.DISPLAY_ORDER.Modal)

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.new(0.5, 0, 0.5, 0)
	panel.Size = UDim2.new(0, 500, 0, 452)
	panel.Visible = false
	panel.Parent = screenGui
	Theme.ApplyPanelStyle(panel)

	modal = Theme.MakeModal(panel)
	Theme.CreateHeader(panel, "🎁", "DAILY REWARDS", ACCENT, modal.Close)

	streakLabel = Instance.new("TextLabel")
	streakLabel.Position = UDim2.new(0, 18, 0, Theme.HEADER_HEIGHT + 10)
	streakLabel.Size = UDim2.new(1, -36, 0, 20)
	streakLabel.BackgroundTransparency = 1
	streakLabel.Font = Theme.Fonts.Body
	streakLabel.TextSize = 16
	streakLabel.TextColor3 = Theme.Colors.TextMuted
	streakLabel.TextXAlignment = Enum.TextXAlignment.Left
	streakLabel.Text = "Come back every day to grow your streak!"
	streakLabel.Parent = panel

	local grid = Instance.new("Frame")
	grid.Name = "Days"
	grid.Position = UDim2.new(0, 18, 0, Theme.HEADER_HEIGHT + 40)
	grid.Size = UDim2.new(1, -36, 0, 176)
	grid.BackgroundTransparency = 1
	grid.Parent = panel

	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.new(0, 108, 0, 82)
	layout.CellPadding = UDim2.new(0, 10, 0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid

	for day = 1, DailyRewardConfig.MAX_STREAK_DAYS do
		buildDayCard(grid, day)
	end

	claimButton = Instance.new("TextButton")
	claimButton.Name = "ClaimButton"
	claimButton.Position = UDim2.new(0, 18, 1, -76)
	claimButton.Size = UDim2.new(1, -36, 0, 58)
	claimButton.TextSize = 22
	claimButton.Text = "LOADING..."
	claimButton.Parent = panel
	Theme.StyleActionButton(claimButton, DISABLED_COLOR)
	claimButton.MouseButton1Click:Connect(function()
		if currentClaimable and onClaimCallback then
			onClaimCallback()
		end
	end)

	Theme.ApplyResponsiveScale(panel)
end

function DailyRewardHud.Mount(onClaim: () -> ())
	onClaimCallback = onClaim
	if not screenGui then
		build()
	end
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

function DailyRewardHud.Toggle()
	if modal then
		modal.Toggle()
	end
end

local function formatCountdown(seconds: number): string
	return ("%d:%02d:%02d"):format(seconds // 3600, (seconds % 3600) // 60, seconds % 60)
end

-- state: { Claimable, Streak, StreakActive, NextDay, NextReward, NextClaimIn }
function DailyRewardHud.SetState(state)
	currentClaimable = state.Claimable

	streakLabel.Text = ("Current streak: %d day%s"):format(state.Streak, if state.Streak == 1 then "" else "s")

	for day, entry in ipairs(dayCards) do
		local claimed = state.StreakActive and day <= state.Streak
		local isNext = day == state.NextDay

		entry.stroke.Transparency = if isNext then 0 else 1
		entry.dayLabel.Text = if claimed then ("✓ Day %d"):format(day) else ("Day %d"):format(day)
		entry.dayLabel.TextColor3 = if claimed then Theme.Colors.Success else Theme.Colors.TextMuted
		entry.dayLabel.TextTransparency = if claimed then 0.2 else 0
		entry.rewardLabel.TextTransparency = if claimed then 0.55 else 0
		entry.card.BackgroundTransparency = if claimed then 0.5 else 0.1
	end

	if state.Claimable then
		claimButton.Text = ("CLAIM +%d 💰"):format(state.NextReward) -- 💰 not 🪙: the coin emoji doesn't render on Roblox
		claimButton.BackgroundColor3 = Theme.Colors.Success
	else
		claimButton.Text = "NEXT IN " .. formatCountdown(state.NextClaimIn)
		claimButton.BackgroundColor3 = DISABLED_COLOR
	end
end

return DailyRewardHud
