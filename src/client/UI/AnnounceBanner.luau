--[[
	AnnounceBanner

	Presentation-only: the big top-center banner for admin-sent GLOBAL
	announcements and global events (the ones that reach every active server
	over MessagingService). Deliberately louder than a Notifier toast - these
	are rare community moments ("DOUBLE COINS!", server-wide announcements) -
	but still self-dismissing and never interactive.

	AnnounceBanner.Show(text, kind) with kind "announce" (gold megaphone) or
	"event" (green sparkle). Lives on the Banner display tier (above the HUD,
	below menus); builds lazily on first Show like Notifier. A new Show
	replaces the current banner.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local player = Players.LocalPlayer

local Theme = require(script.Parent:WaitForChild("Theme"))
local Sfx = require(script.Parent:WaitForChild("Sfx"))

local AnnounceBanner = {}

local SHOW_SECONDS = 6

local KIND_STYLES: { [string]: { Icon: string, Accent: Color3 } } = {
	announce = { Icon = "📢", Accent = Theme.Colors.AccentFill }, -- was gold; yellow fills are banned
	event = { Icon = "✨", Accent = Theme.Colors.Success },
}

local screenGui: ScreenGui? = nil
local banner: Frame? = nil
local iconLabel: TextLabel
local textLabel: TextLabel
local accentStrip: Frame
local generation = 0

local function build()
	screenGui = Theme.CreateScreenGui("AnnounceBanner", Theme.DISPLAY_ORDER.Banner)

	local frame = Instance.new("Frame")
	frame.Name = "Banner"
	frame.AnchorPoint = Vector2.new(0.5, 0)
	-- Below the round status pill (ends ~50px) and the countdown/timer strip.
	frame.Position = UDim2.new(0.5, 0, 0, 104)
	frame.Size = UDim2.new(0, 520, 0, 64)
	frame.Visible = false
	frame.Parent = screenGui
	Theme.ApplyPanelStyle(frame)
	banner = frame

	accentStrip = Instance.new("Frame")
	accentStrip.Name = "AccentStrip"
	accentStrip.AnchorPoint = Vector2.new(0.5, 1)
	accentStrip.Position = UDim2.new(0.5, 0, 1, 0)
	accentStrip.Size = UDim2.new(0.6, 0, 0, 3)
	accentStrip.BorderSizePixel = 0
	accentStrip.Parent = frame

	local stripCorner = Instance.new("UICorner")
	stripCorner.CornerRadius = UDim.new(1, 0)
	stripCorner.Parent = accentStrip

	iconLabel = Instance.new("TextLabel")
	iconLabel.Position = UDim2.new(0, 14, 0, 0)
	iconLabel.Size = UDim2.new(0, 40, 1, 0)
	iconLabel.BackgroundTransparency = 1
	iconLabel.Font = Theme.Fonts.Body
	iconLabel.TextSize = 28
	iconLabel.Text = ""
	iconLabel.Parent = frame

	textLabel = Instance.new("TextLabel")
	textLabel.Position = UDim2.new(0, 60, 0, 0)
	textLabel.Size = UDim2.new(1, -74, 1, 0)
	textLabel.BackgroundTransparency = 1
	textLabel.Font = Theme.Fonts.Header
	textLabel.TextSize = 20
	textLabel.TextColor3 = Theme.Colors.Text
	textLabel.TextWrapped = true
	textLabel.TextXAlignment = Enum.TextXAlignment.Left
	textLabel.Text = ""
	textLabel.Parent = frame

	Theme.ApplyResponsiveScale(frame)
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

function AnnounceBanner.Show(text: string, kind: string?)
	if not banner then
		build()
	end
	local frame = banner :: Frame

	generation += 1
	local myGeneration = generation

	local style = KIND_STYLES[kind or ""] or KIND_STYLES.announce
	iconLabel.Text = style.Icon
	textLabel.Text = text
	accentStrip.BackgroundColor3 = style.Accent

	frame.Visible = true
	Theme.PopIn(frame)
	Sfx.Play("Notification")

	task.delay(SHOW_SECONDS, function()
		if generation == myGeneration and frame.Visible then
			Theme.PopOut(frame)
		end
	end)
end

return AnnounceBanner
