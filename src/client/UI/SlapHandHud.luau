--[[
	SlapHandHud

	Presentation-only: the Slap Hand cooldown chip - a small pill sitting
	just right of the bottom-center race progress panel, visible only while
	the player actually has a Slap Hand tool (i.e. during a race).

	Idle it reads "✋ READY"; after a swing SlapHandController starts a local
	countdown (progress fill draining + seconds ticking down, one decimal so
	the Gold hand's 12.5s reads correctly) and it flips back to a green
	READY flash when the timer ends. The display is cosmetic - the real
	cooldown is enforced server-side; SlapHandController drives everything.
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local player = Players.LocalPlayer

local Theme = require(script.Parent:WaitForChild("Theme"))

local SlapHandHud = {}

local ACCENT = Color3.fromRGB(255, 140, 80) -- warm slap orange

local screenGui: ScreenGui
local chip: Frame
local fill: Frame
local icon: TextLabel
local label: TextLabel
local heartbeat: RBXScriptConnection? = nil
local cooldownEndsAt: number? = nil
local cooldownLength = 0

local function build()
	screenGui = Theme.CreateScreenGui("SlapHandHud", Theme.DISPLAY_ORDER.Hud)

	chip = Instance.new("Frame")
	chip.Name = "CooldownChip"
	-- Right of the 280px-wide race progress panel (bottom center).
	chip.AnchorPoint = Vector2.new(0, 1)
	chip.Position = UDim2.new(0.5, 156, 1, -16)
	chip.Size = UDim2.new(0, 132, 0, 44)
	chip.Visible = false
	chip.Parent = screenGui
	Theme.ApplyPanelStyle(chip)

	-- Draining progress fill behind the content (full = cooling down).
	fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.new(0, 0, 1, 0)
	fill.BackgroundColor3 = ACCENT
	fill.BackgroundTransparency = 0.72
	fill.BorderSizePixel = 0
	fill.Parent = chip
	local fillCorner = Instance.new("UICorner")
	fillCorner.CornerRadius = Theme.CornerRadius
	fillCorner.Parent = fill

	icon = Instance.new("TextLabel")
	icon.Size = UDim2.new(0, 40, 1, 0)
	icon.BackgroundTransparency = 1
	icon.TextSize = 22
	icon.Font = Theme.Fonts.Body
	icon.Text = "✋"
	icon.ZIndex = 2
	icon.Parent = chip

	label = Instance.new("TextLabel")
	label.Position = UDim2.new(0, 40, 0, 0)
	label.Size = UDim2.new(1, -48, 1, 0)
	label.BackgroundTransparency = 1
	label.Font = Theme.Fonts.Body
	label.TextSize = 16
	label.TextColor3 = Theme.Colors.Success
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = "READY"
	label.ZIndex = 2
	label.Parent = chip
end

function SlapHandHud.Mount()
	if not screenGui then
		build()
	end
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

local function showReady(flash: boolean)
	fill.Size = UDim2.new(0, 0, 1, 0)
	label.Text = "READY"
	label.TextColor3 = Theme.Colors.Success
	if flash and chip.Visible then
		Theme.PopIn(chip)
	end
end

local function stopTicking()
	if heartbeat then
		heartbeat:Disconnect()
		heartbeat = nil
	end
	cooldownEndsAt = nil
end

-- Seconds formatting: whole numbers stay clean ("20s"), fractional
-- cooldowns keep one decimal ("12.5s") - and the live remainder always
-- shows one decimal so the countdown visibly moves.
local function formatSeconds(seconds: number): string
	return ("%.1fs"):format(math.max(0, seconds))
end

function SlapHandHud.StartCooldown(seconds: number)
	if not screenGui then
		return
	end
	stopTicking()
	cooldownLength = seconds
	cooldownEndsAt = os.clock() + seconds

	heartbeat = RunService.Heartbeat:Connect(function()
		local remaining = (cooldownEndsAt or 0) - os.clock()
		if remaining <= 0 then
			stopTicking()
			showReady(true)
			return
		end
		fill.Size = UDim2.new(math.clamp(remaining / cooldownLength, 0, 1), 0, 1, 0)
		label.Text = formatSeconds(remaining)
		label.TextColor3 = Theme.Colors.Text
	end)
end

-- Visible whenever the player possesses a Slap Hand (backpack or hand).
function SlapHandHud.SetVisible(visible: boolean)
	if not screenGui then
		return
	end
	if visible and not chip.Visible then
		chip.Visible = true
		showReady(false)
		Theme.PopIn(chip)
	elseif not visible and chip.Visible then
		chip.Visible = false
		stopTicking()
	end
end

return SlapHandHud
