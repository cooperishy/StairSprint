--[[
	RoundHud

	Presentation-only: builds the round status / countdown / winner UI and
	exposes simple setters. Owns no game logic and listens to no remotes -
	RoundController drives it.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local player = Players.LocalPlayer

local Theme = require(script.Parent:WaitForChild("Theme"))

local RoundHud = {}

local screenGui: ScreenGui
local statusPill: Frame
local statusDot: Frame
local statusLabel: TextLabel
local countdownLabel: TextLabel
local timerPill: Frame
local timerLabel: TextLabel
local winnerFrame: Frame
local winnerCrownLabel: TextLabel
local winnerNameLabel: TextLabel
local winnerStatsLabel: TextLabel
local winnerBestLabel: TextLabel
local winnerBestPulse: Tween? = nil

-- Status dot color per round phase - a glanceable "what's happening"
-- signal next to the status text.
local STATUS_DOT_COLORS: { [string]: Color3 } = {
	Lobby = Theme.Colors.Success,
	Intermission = Theme.Colors.Accent,
	Countdown = Theme.Colors.Accent,
	Racing = Theme.Colors.Danger,
	Ended = Theme.Colors.AccentBlue,
}

local function build()
	screenGui = Theme.CreateScreenGui("RoundHud", Theme.DISPLAY_ORDER.Hud)

	statusPill = Instance.new("Frame")
	statusPill.Name = "StatusPill"
	statusPill.AnchorPoint = Vector2.new(0.5, 0)
	statusPill.Position = UDim2.new(0.5, 0, 0, 12)
	statusPill.Size = UDim2.new(0, 250, 0, 38)
	statusPill.Parent = screenGui
	Theme.ApplyPanelStyle(statusPill)

	statusDot = Instance.new("Frame")
	statusDot.Name = "StatusDot"
	statusDot.AnchorPoint = Vector2.new(0, 0.5)
	statusDot.Position = UDim2.new(0, 14, 0.5, 0)
	statusDot.Size = UDim2.new(0, 10, 0, 10)
	statusDot.BackgroundColor3 = Theme.Colors.Success
	statusDot.BorderSizePixel = 0
	statusDot.Parent = statusPill

	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(1, 0)
	dotCorner.Parent = statusDot

	statusLabel = Instance.new("TextLabel")
	statusLabel.Name = "StatusLabel"
	statusLabel.Position = UDim2.new(0, 32, 0, 0)
	statusLabel.Size = UDim2.new(1, -44, 1, 0)
	statusLabel.BackgroundTransparency = 1
	statusLabel.Font = Theme.Fonts.Body
	statusLabel.TextSize = 17
	statusLabel.TextColor3 = Theme.Colors.Text
	statusLabel.TextXAlignment = Enum.TextXAlignment.Left
	statusLabel.Text = ""
	statusLabel.Parent = statusPill

	-- Race countdown timer. Occupies the same spot as countdownLabel, but the
	-- two are never visible at once: the big countdown text is only used
	-- during Lobby/Countdown, the timer pill only during Racing.
	timerPill = Instance.new("Frame")
	timerPill.Name = "TimerPill"
	timerPill.AnchorPoint = Vector2.new(0.5, 0)
	timerPill.Position = UDim2.new(0.5, 0, 0, 56)
	timerPill.Size = UDim2.new(0, 120, 0, 32)
	timerPill.Visible = false
	timerPill.Parent = screenGui
	Theme.ApplyPanelStyle(timerPill)

	timerLabel = Instance.new("TextLabel")
	timerLabel.Name = "TimerLabel"
	timerLabel.Size = UDim2.new(1, 0, 1, 0)
	timerLabel.BackgroundTransparency = 1
	timerLabel.Font = Theme.Fonts.Header
	timerLabel.TextSize = 19
	timerLabel.TextColor3 = Theme.Colors.Text
	timerLabel.Text = ""
	timerLabel.Parent = timerPill

	countdownLabel = Instance.new("TextLabel")
	countdownLabel.Name = "CountdownLabel"
	countdownLabel.AnchorPoint = Vector2.new(0.5, 0)
	countdownLabel.Position = UDim2.new(0.5, 0, 0, 56)
	countdownLabel.Size = UDim2.new(0, 300, 0, 90)
	countdownLabel.BackgroundTransparency = 1
	countdownLabel.Font = Theme.Fonts.Header
	countdownLabel.TextSize = 64
	countdownLabel.TextColor3 = Theme.Colors.Text
	countdownLabel.TextStrokeColor3 = Color3.fromRGB(16, 16, 22)
	countdownLabel.TextStrokeTransparency = 0.3
	countdownLabel.Text = ""
	countdownLabel.Parent = screenGui

	-- The end-of-round ceremony card, bottom-center so the camera cinematic
	-- (WinnerFx orbiting the winner) stays unobstructed above it.
	winnerFrame = Instance.new("Frame")
	winnerFrame.Name = "WinnerFrame"
	winnerFrame.AnchorPoint = Vector2.new(0.5, 1)
	winnerFrame.Position = UDim2.new(0.5, 0, 1, -36)
	winnerFrame.Size = UDim2.new(0, 480, 0, 168)
	winnerFrame.Visible = false
	winnerFrame.Parent = screenGui
	Theme.ApplyPanelStyle(winnerFrame)

	winnerCrownLabel = Instance.new("TextLabel")
	winnerCrownLabel.Name = "Crown"
	winnerCrownLabel.Position = UDim2.new(0, 0, 0, 14)
	winnerCrownLabel.Size = UDim2.new(1, 0, 0, 26)
	winnerCrownLabel.BackgroundTransparency = 1
	winnerCrownLabel.Font = Theme.Fonts.Header
	winnerCrownLabel.TextSize = 22
	winnerCrownLabel.TextColor3 = Theme.Colors.Accent
	winnerCrownLabel.Text = "🏆 WINNER"
	winnerCrownLabel.Parent = winnerFrame

	winnerNameLabel = Instance.new("TextLabel")
	winnerNameLabel.Name = "WinnerName"
	winnerNameLabel.Position = UDim2.new(0, 0, 0, 42)
	winnerNameLabel.Size = UDim2.new(1, 0, 0, 42)
	winnerNameLabel.BackgroundTransparency = 1
	winnerNameLabel.Font = Theme.Fonts.Header
	winnerNameLabel.TextSize = 34
	winnerNameLabel.TextColor3 = Theme.Colors.Text
	winnerNameLabel.Text = ""
	winnerNameLabel.Parent = winnerFrame

	winnerStatsLabel = Instance.new("TextLabel")
	winnerStatsLabel.Name = "WinnerStats"
	winnerStatsLabel.Position = UDim2.new(0, 0, 0, 90)
	winnerStatsLabel.Size = UDim2.new(1, 0, 0, 26)
	winnerStatsLabel.BackgroundTransparency = 1
	winnerStatsLabel.Font = Theme.Fonts.Body
	winnerStatsLabel.TextSize = 18
	winnerStatsLabel.RichText = true
	winnerStatsLabel.TextColor3 = Theme.Colors.TextMuted
	winnerStatsLabel.Text = ""
	winnerStatsLabel.Parent = winnerFrame

	winnerBestLabel = Instance.new("TextLabel")
	winnerBestLabel.Name = "NewBest"
	winnerBestLabel.Position = UDim2.new(0, 0, 0, 122)
	winnerBestLabel.Size = UDim2.new(1, 0, 0, 30)
	winnerBestLabel.BackgroundTransparency = 1
	winnerBestLabel.Font = Theme.Fonts.Header
	winnerBestLabel.TextSize = 20
	winnerBestLabel.TextColor3 = Theme.Colors.Accent
	winnerBestLabel.Text = "🌟 NEW PERSONAL BEST! 🌟"
	winnerBestLabel.Visible = false
	winnerBestLabel.Parent = winnerFrame

	Theme.ApplyResponsiveScale(statusPill)
	Theme.ApplyResponsiveScale(timerPill)
	Theme.ApplyResponsiveScale(countdownLabel)
	Theme.ApplyResponsiveScale(winnerFrame)
end

function RoundHud.Mount()
	if not screenGui then
		build()
	end
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

-- `status` is the raw round status ("Lobby"/"Racing"/...), used only to
-- color the status dot; `text` is the display string.
function RoundHud.SetStatusText(text: string, status: string?)
	statusLabel.Text = text
	statusDot.BackgroundColor3 = (status and STATUS_DOT_COLORS[status]) or Theme.Colors.TextMuted
end

function RoundHud.SetCountdownText(text: string)
	if text == "" or countdownLabel.Text == text then
		countdownLabel.Text = text
		return
	end
	countdownLabel.Text = text
	-- The "GO!" beat lands in victory green; everything else stays neutral.
	countdownLabel.TextColor3 = if text == "GO!" then Theme.Colors.Success else Theme.Colors.Text
	-- Small pulse on every change so the "3, 2, 1, GO!" beats actually land.
	countdownLabel.Size = UDim2.new(0, 330, 0, 99)
	TweenService:Create(countdownLabel, TweenInfo.new(0.18, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Size = UDim2.new(0, 300, 0, 90),
	}):Play()
end

-- Hides the pill when text is nil. `urgent` swaps the text to the danger
-- color for the final stretch.
function RoundHud.SetRaceTimer(text: string?, urgent: boolean?)
	if not text then
		timerPill.Visible = false
		return
	end
	if not timerPill.Visible then
		timerPill.Visible = true
		Theme.PopIn(timerPill)
	end
	timerLabel.Text = text
	timerLabel.TextColor3 = if urgent then Theme.Colors.Danger else Theme.Colors.Text
end

local function formatRaceTime(seconds: number): string
	return ("%d:%04.1f"):format(seconds // 60, seconds % 60)
end

-- The ceremony card. Idempotent: called once with just the winner's name
-- (from the status broadcast) and again when the WinnerCelebration payload
-- lands with time/coins/PB - the second call enriches the visible card
-- without re-popping it.
function RoundHud.ShowWinnerCard(info: { winnerName: string, timeSeconds: number?, coinsEarned: number?, isNewBest: boolean? })
	winnerCrownLabel.Text = "🏆 WINNER"
	winnerNameLabel.Text = info.winnerName

	local statParts = {}
	if info.timeSeconds then
		table.insert(statParts, ("⏱️ %s"):format(formatRaceTime(info.timeSeconds)))
	end
	if info.coinsEarned then
		-- 💰 not 🪙: the coin emoji doesn't render on Roblox (newer Unicode
		-- than the engine's emoji font - it showed as a box).
		table.insert(statParts, ('<font color="#ffc828"><b>+%d 💰</b></font>'):format(info.coinsEarned))
	end
	winnerStatsLabel.Text = table.concat(statParts, "   •   ")

	local isNewBest = info.isNewBest == true
	winnerBestLabel.Visible = isNewBest
	if isNewBest and not winnerBestPulse then
		winnerBestPulse = Theme.PulseForever(winnerBestLabel)
	end

	if not winnerFrame.Visible then
		winnerFrame.Visible = true
		Theme.PopIn(winnerFrame)
	end
end

-- Winnerless timeout: same card, resigned tone, no stats.
function RoundHud.ShowNoWinnerCard()
	winnerCrownLabel.Text = "⏱️ TIME'S UP"
	winnerNameLabel.Text = "Nobody reached the top!"
	winnerStatsLabel.Text = ""
	winnerBestLabel.Visible = false
	if not winnerFrame.Visible then
		winnerFrame.Visible = true
		Theme.PopIn(winnerFrame)
	end
end

function RoundHud.HideWinnerCard()
	if winnerBestPulse then
		winnerBestPulse:Cancel()
		winnerBestPulse = nil
		-- Cancel freezes the tween mid-pulse; reset the reused label's scale.
		local pulseScale = winnerBestLabel:FindFirstChild("PulseScale") :: UIScale?
		if pulseScale then
			pulseScale.Scale = 1
		end
	end
	if not winnerFrame.Visible then
		return
	end
	Theme.PopOut(winnerFrame)
end

return RoundHud
