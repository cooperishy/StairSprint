--[[
	Notifier

	Presentation-only toast notifications - the lightweight feedback layer
	for moments that deserve more than a console print but less than a
	popup: purchase results, daily rewards, errors.

	Notifier.Show(message, kind) with kind "info" | "success" | "error".
	Toasts stack top-left just right of the sidebar, pop in, and dismiss
	themselves after a few seconds. Builds lazily on first Show, so callers
	never need to Mount anything.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local player = Players.LocalPlayer

local Theme = require(script.Parent:WaitForChild("Theme"))
local Sfx = require(script.Parent:WaitForChild("Sfx"))

local Notifier = {}

local TOAST_SECONDS = 3

local KIND_COLORS: { [string]: Color3 } = {
	info = Theme.Colors.AccentBlue,
	success = Theme.Colors.Success,
	error = Theme.Colors.Danger,
}

local KIND_ICONS: { [string]: string } = {
	info = "ℹ️",
	success = "✅",
	error = "⚠️",
}

local screenGui: ScreenGui? = nil
local container: Frame? = nil

local function build()
	-- Toast tier: feedback must stay readable above any open menu (purchase
	-- results appear while the shop modal is still up).
	screenGui = Theme.CreateScreenGui("Notifier", Theme.DISPLAY_ORDER.Toast)

	-- Clear of the sidebar at its maximum responsive scale: the sidebar is
	-- 172 wide at x=12 and scales up to 1.15 (~210 total) on big monitors.
	container = Instance.new("Frame")
	container.Name = "Toasts"
	container.Position = UDim2.new(0, 224, 0, 12)
	container.Size = UDim2.new(0, 260, 1, -24)
	container.BackgroundTransparency = 1
	container.Parent = screenGui

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = container

	Theme.ApplyResponsiveScale(container)
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

local toastCounter = 0

function Notifier.Show(message: string, kind: string?)
	if not container then
		build()
	end

	toastCounter += 1
	local kindKey = if KIND_COLORS[kind or ""] then kind :: string else "info"
	local accentColor = KIND_COLORS[kindKey]

	-- Auto-height: long messages wrap instead of clipping.
	local toast = Instance.new("Frame")
	toast.Name = "Toast"
	toast.LayoutOrder = toastCounter
	toast.Size = UDim2.new(1, 0, 0, 0)
	toast.AutomaticSize = Enum.AutomaticSize.Y
	toast.Parent = container
	Theme.ApplyPanelStyle(toast)

	local accent = Instance.new("Frame")
	accent.Name = "Accent"
	accent.Position = UDim2.new(0, 0, 0, 5)
	accent.Size = UDim2.new(0, 4, 1, -10)
	accent.BackgroundColor3 = accentColor
	accent.BorderSizePixel = 0
	accent.Parent = toast

	local accentCorner = Instance.new("UICorner")
	accentCorner.CornerRadius = UDim.new(1, 0)
	accentCorner.Parent = accent

	local icon = Instance.new("TextLabel")
	icon.Name = "Icon"
	icon.Position = UDim2.new(0, 10, 0, 0)
	icon.Size = UDim2.new(0, 22, 0, 40)
	icon.BackgroundTransparency = 1
	icon.TextSize = 15
	icon.Font = Theme.Fonts.Body
	icon.Text = KIND_ICONS[kindKey]
	icon.Parent = toast

	local label = Instance.new("TextLabel")
	label.Position = UDim2.new(0, 38, 0, 0)
	label.Size = UDim2.new(1, -46, 0, 0)
	label.AutomaticSize = Enum.AutomaticSize.Y
	label.BackgroundTransparency = 1
	label.Font = Theme.Fonts.Body
	label.TextSize = 14
	label.TextColor3 = Theme.Colors.Text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextYAlignment = Enum.TextYAlignment.Center
	label.TextWrapped = true
	label.Text = message
	label.Parent = toast

	-- Keep the toast at least one comfortable line tall.
	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 12)
	padding.PaddingBottom = UDim.new(0, 12)
	padding.Parent = label

	Theme.PopIn(toast)
	Sfx.Play("Notification")

	task.delay(TOAST_SECONDS, function()
		if not toast.Parent then
			return
		end
		local fadeInfo = TweenInfo.new(0.25)
		TweenService:Create(toast, fadeInfo, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(accent, fadeInfo, { BackgroundTransparency = 1 }):Play()
		TweenService:Create(icon, fadeInfo, { TextTransparency = 1 }):Play()
		local labelFade = TweenService:Create(label, fadeInfo, { TextTransparency = 1 })
		labelFade.Completed:Connect(function()
			toast:Destroy()
		end)
		labelFade:Play()
	end)
end

return Notifier
