--[[
	GlobalEventHud

	Presentation-only: the small bottom-right info panel shown while an
	admin-sent GLOBAL event with ongoing state (e.g. DOUBLE COINS) is
	active - the event's name, a one-line description of what it does, and
	a live remaining-time countdown. Driven by EventController from the
	GlobalEventState remote (state table = show, nil = hide immediately).

	Deliberately distinct from the two other event surfaces: EventHud is the
	top-center DISASTER banner (round-scoped, seconds-long), AnnounceBanner
	is the one-shot announcement splash. This panel is the persistent "what
	is currently boosted and for how long" reference, tucked in the corner
	(above the admin panel's bottom-right touch chip) so it never covers the
	race progress bar, sidebar, or disaster banner.
]]

local Players = game:GetService("Players")
local player = Players.LocalPlayer

local Theme = require(script.Parent:WaitForChild("Theme"))

local GlobalEventHud = {}

local ACCENT = Theme.Colors.AccentFill -- reward identity (was gold; yellow fills are banned)

local screenGui: ScreenGui
local panel: Frame
local nameLabel: TextLabel
local descriptionLabel: TextLabel
local timeLabel: TextLabel
local countdownThread: thread? = nil
local visible = false

local function build()
	screenGui = Theme.CreateScreenGui("GlobalEventHud", Theme.DISPLAY_ORDER.Banner)

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(1, 1)
	-- Clears the admin panel's bottom-right touch chip (bottom offset -10,
	-- ~54px tall) so the two never overlap for admins.
	panel.Position = UDim2.new(1, -16, 1, -84)
	panel.Size = UDim2.new(0, 252, 0, 92)
	panel.Visible = false
	panel.Parent = screenGui
	Theme.ApplyPanelStyle(panel)

	-- Thin gold strip along the top edge: marks it as a "global boost"
	-- surface without adding a second UIStroke (only one renders).
	local strip = Instance.new("Frame")
	strip.Name = "AccentStrip"
	strip.Size = UDim2.new(1, 0, 0, 3)
	strip.BackgroundColor3 = ACCENT
	strip.BorderSizePixel = 0
	strip.Parent = panel

	local stripCorner = Instance.new("UICorner")
	stripCorner.CornerRadius = UDim.new(1, 0)
	stripCorner.Parent = strip

	nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "EventName"
	nameLabel.Position = UDim2.new(0, 12, 0, 10)
	nameLabel.Size = UDim2.new(1, -24, 0, 20)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Theme.Fonts.Header
	nameLabel.TextSize = 18
	nameLabel.TextColor3 = ACCENT
	nameLabel.TextXAlignment = Enum.TextXAlignment.Left
	nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
	nameLabel.Text = ""
	nameLabel.Parent = panel

	descriptionLabel = Instance.new("TextLabel")
	descriptionLabel.Name = "Description"
	descriptionLabel.Position = UDim2.new(0, 12, 0, 32)
	descriptionLabel.Size = UDim2.new(1, -24, 0, 34)
	descriptionLabel.BackgroundTransparency = 1
	descriptionLabel.Font = Theme.Fonts.Regular
	descriptionLabel.TextSize = 13
	descriptionLabel.TextColor3 = Theme.Colors.Text
	descriptionLabel.TextWrapped = true
	descriptionLabel.TextXAlignment = Enum.TextXAlignment.Left
	descriptionLabel.TextYAlignment = Enum.TextYAlignment.Top
	descriptionLabel.Text = ""
	descriptionLabel.Parent = panel

	timeLabel = Instance.new("TextLabel")
	timeLabel.Name = "TimeLeft"
	timeLabel.AnchorPoint = Vector2.new(1, 1)
	timeLabel.Position = UDim2.new(1, -12, 1, -8)
	timeLabel.Size = UDim2.new(1, -24, 0, 16)
	timeLabel.BackgroundTransparency = 1
	timeLabel.Font = Theme.Fonts.Body
	timeLabel.TextSize = 13
	timeLabel.TextColor3 = Theme.Colors.TextMuted
	timeLabel.TextXAlignment = Enum.TextXAlignment.Right
	timeLabel.Text = ""
	timeLabel.Parent = panel

	Theme.ApplyResponsiveScale(panel)
end

local function stopCountdown()
	if countdownThread then
		task.cancel(countdownThread)
		countdownThread = nil
	end
end

local function formatRemaining(seconds: number): string
	seconds = math.max(0, math.floor(seconds))
	if seconds >= 3600 then
		return ("%d:%02d:%02d left"):format(seconds // 3600, (seconds % 3600) // 60, seconds % 60)
	end
	return ("%d:%02d left"):format(seconds // 60, seconds % 60)
end

-- durationSeconds is optional: without it the panel just shows name +
-- description (an event with no fixed end). Calling Show while already
-- visible swaps the content in place (a new global event replaces the old).
function GlobalEventHud.Show(name: string, description: string, durationSeconds: number?)
	if not screenGui then
		build()
		screenGui.Parent = player:WaitForChild("PlayerGui")
	end

	nameLabel.Text = name
	descriptionLabel.Text = description

	stopCountdown()
	if durationSeconds and durationSeconds > 0 then
		local endsAt = os.clock() + durationSeconds
		timeLabel.Text = formatRemaining(durationSeconds)
		countdownThread = task.spawn(function()
			while true do
				local remaining = endsAt - os.clock()
				if remaining <= 0 then
					break
				end
				timeLabel.Text = formatRemaining(remaining)
				task.wait(0.5)
			end
			-- Local expiry: hide without waiting on the server's ended
			-- broadcast (which still arrives and makes Hide a no-op).
			countdownThread = nil
			GlobalEventHud.Hide()
		end)
	else
		timeLabel.Text = ""
	end

	if not visible then
		visible = true
		panel.Visible = true
		Theme.PopIn(panel)
	end
end

function GlobalEventHud.Hide()
	stopCountdown()
	if not visible then
		return
	end
	visible = false
	Theme.PopOut(panel)
end

return GlobalEventHud
