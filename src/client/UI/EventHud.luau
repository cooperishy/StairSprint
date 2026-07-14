-- Presentation-only: the animated event announcement banner. Shows the
-- event's rarity (tag text, accent strip, and timer bar all take the
-- rarity's color from RNGEventConfig.RARITIES), the event name, and a
-- timer bar that drains over the event's duration. Slides in with a
-- Back-eased drop. EventController drives it.

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RNGEventConfig = require(Shared:WaitForChild("Config"):WaitForChild("RNGEventConfig"))

local Theme = require(script.Parent:WaitForChild("Theme"))

local EventHud = {}

local RARITY_ICONS = {
	Common = "🟢",
	Rare = "🔵",
	Epic = "🟣",
	Legendary = "🟡",
}

local SHOWN_POSITION = UDim2.new(0.5, 0, 0, 156)
local HIDDEN_POSITION = UDim2.new(0.5, 0, 0, 116) -- slides down from here

local screenGui: ScreenGui
local frame: Frame
local accent: Frame
local rarityPill: Frame
local rarityLabel: TextLabel
local nameLabel: TextLabel
local barBackground: Frame
local barFill: Frame
local drainTween: Tween? = nil

local function build()
	screenGui = Theme.CreateScreenGui("EventHud", Theme.DISPLAY_ORDER.Banner)

	frame = Instance.new("Frame")
	frame.Name = "EventFrame"
	frame.AnchorPoint = Vector2.new(0.5, 0)
	frame.Position = SHOWN_POSITION
	frame.Size = UDim2.new(0, 420, 0, 82)
	frame.BackgroundTransparency = 1
	frame.Visible = false
	frame.Parent = screenGui
	Theme.ApplyPanelStyle(frame)
	frame.BackgroundTransparency = 1

	accent = Instance.new("Frame")
	accent.Name = "Accent"
	accent.Position = UDim2.new(0, 0, 0, 6)
	accent.Size = UDim2.new(0, 5, 1, -12)
	accent.BackgroundTransparency = 1
	accent.BorderSizePixel = 0
	accent.Parent = frame

	local accentCorner = Instance.new("UICorner")
	accentCorner.CornerRadius = UDim.new(1, 0)
	accentCorner.Parent = accent

	-- Rarity pill: colored capsule so COMMON/RARE/EPIC/LEGENDARY reads
	-- instantly, not just as tinted text.
	rarityPill = Instance.new("Frame")
	rarityPill.Name = "RarityPill"
	rarityPill.AnchorPoint = Vector2.new(0.5, 0)
	rarityPill.Position = UDim2.new(0.5, 0, 0, 8)
	rarityPill.Size = UDim2.new(0, 132, 0, 18)
	rarityPill.BackgroundTransparency = 1
	rarityPill.BorderSizePixel = 0
	rarityPill.Parent = frame

	local pillCorner = Instance.new("UICorner")
	pillCorner.CornerRadius = UDim.new(1, 0)
	pillCorner.Parent = rarityPill

	rarityLabel = Instance.new("TextLabel")
	rarityLabel.Name = "RarityLabel"
	rarityLabel.Size = UDim2.new(1, 0, 1, 0)
	rarityLabel.BackgroundTransparency = 1
	rarityLabel.Font = Theme.Fonts.Body
	rarityLabel.TextSize = 12
	rarityLabel.TextColor3 = Color3.fromRGB(20, 18, 12)
	rarityLabel.TextTransparency = 1
	rarityLabel.Text = ""
	rarityLabel.Parent = rarityPill

	nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "NameLabel"
	nameLabel.Position = UDim2.new(0, 0, 0, 30)
	nameLabel.Size = UDim2.new(1, 0, 0, 32)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Theme.Fonts.Header
	nameLabel.TextSize = 27
	nameLabel.TextColor3 = Theme.Colors.Text
	nameLabel.TextStrokeTransparency = 1
	nameLabel.TextTransparency = 1
	nameLabel.Text = ""
	nameLabel.Parent = frame

	barBackground = Instance.new("Frame")
	barBackground.Name = "BarBackground"
	barBackground.Position = UDim2.new(0, 14, 0, 70)
	barBackground.Size = UDim2.new(1, -28, 0, 6)
	barBackground.BackgroundColor3 = Theme.Colors.PanelDeep
	barBackground.BackgroundTransparency = 1
	barBackground.BorderSizePixel = 0
	barBackground.Parent = frame

	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = UDim.new(1, 0)
	barCorner.Parent = barBackground

	barFill = Instance.new("Frame")
	barFill.Name = "BarFill"
	barFill.Size = UDim2.new(1, 0, 1, 0)
	barFill.BackgroundTransparency = 1
	barFill.BorderSizePixel = 0
	barFill.Parent = barBackground

	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = UDim.new(1, 0)
	fillCorner.Parent = barFill

	Theme.ApplyResponsiveScale(frame)
end

function EventHud.Mount()
	if not screenGui then
		build()
	end
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

local function tweenTransparency(shown: boolean)
	local info = TweenInfo.new(0.2)
	TweenService:Create(frame, info, { BackgroundTransparency = if shown then 0.06 else 1 }):Play()
	TweenService:Create(accent, info, { BackgroundTransparency = if shown then 0 else 1 }):Play()
	TweenService:Create(rarityPill, info, { BackgroundTransparency = if shown then 0 else 1 }):Play()
	TweenService:Create(rarityLabel, info, { TextTransparency = if shown then 0 else 1 }):Play()
	TweenService:Create(nameLabel, info, { TextTransparency = if shown then 0 else 1 }):Play()
	TweenService:Create(barBackground, info, { BackgroundTransparency = if shown then 0.3 else 1 }):Play()
	TweenService:Create(barFill, info, { BackgroundTransparency = if shown then 0 else 1 }):Play()
end

function EventHud.Show(name: string, duration: number?, rarity: string?)
	local def = RNGEventConfig.RARITIES[rarity or "Common"] or RNGEventConfig.RARITIES.Common
	local icon = RARITY_ICONS[rarity or "Common"] or RARITY_ICONS.Common

	rarityLabel.Text = ("%s %s EVENT"):format(icon, def.Name)
	rarityPill.BackgroundColor3 = def.Color
	accent.BackgroundColor3 = def.Color
	barFill.BackgroundColor3 = def.Color
	nameLabel.Text = string.upper(name)

	frame.Visible = true
	frame.Position = HIDDEN_POSITION
	TweenService:Create(frame, TweenInfo.new(0.35, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = SHOWN_POSITION,
	}):Play()
	tweenTransparency(true)

	if drainTween then
		drainTween:Cancel()
		drainTween = nil
	end
	barFill.Size = UDim2.new(1, 0, 1, 0)
	if duration and duration > 0 then
		drainTween = TweenService:Create(barFill, TweenInfo.new(duration, Enum.EasingStyle.Linear), {
			Size = UDim2.new(0, 0, 1, 0),
		})
		drainTween:Play()
	end
end

function EventHud.Hide()
	if not frame.Visible then
		return
	end
	if drainTween then
		drainTween:Cancel()
		drainTween = nil
	end
	tweenTransparency(false)
	local slideUp = TweenService:Create(frame, TweenInfo.new(0.2), { Position = HIDDEN_POSITION })
	slideUp.Completed:Connect(function()
		frame.Visible = false
	end)
	slideUp:Play()
end

return EventHud
