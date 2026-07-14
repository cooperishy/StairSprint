--[[
	SettingsHud

	Presentation-only: the settings modal of toggle rows, opened from the
	sidebar's SETTINGS button. SettingsController drives it: AddToggle(id, label,
	onChanged) builds a row (call it once per setting - the panel is a
	list, so future settings are one AddToggle call each), SetToggle(id,
	value) updates a row's visuals without firing its callback (used when
	the server syncs saved settings down). No remotes or persistence logic
	in here.

	Toggles are sliding switches (animated knob on a colored track) rather
	than ON/OFF text buttons - state reads at a glance.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local player = Players.LocalPlayer

local Theme = require(script.Parent:WaitForChild("Theme"))
local Sfx = require(script.Parent:WaitForChild("Sfx"))

local SettingsHud = {}

local ROW_HEIGHT = 52
local TRACK_OFF_COLOR = Color3.fromRGB(74, 76, 92)

local screenGui: ScreenGui
local panel: Frame
local modal
local list: Frame
local rows: { [string]: { value: boolean, track: Frame, knob: Frame, onChanged: (boolean) -> () } } = {}

local function applyToggleVisual(row, animate: boolean)
	local trackColor = if row.value then Theme.Colors.Success else TRACK_OFF_COLOR
	local knobPosition = if row.value then UDim2.new(1, -24, 0.5, 0) else UDim2.new(0, 4, 0.5, 0)
	if animate then
		TweenService:Create(row.track, TweenInfo.new(0.15), { BackgroundColor3 = trackColor }):Play()
		TweenService:Create(row.knob, TweenInfo.new(0.15, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Position = knobPosition,
		}):Play()
	else
		row.track.BackgroundColor3 = trackColor
		row.knob.Position = knobPosition
	end
end

local function build()
	screenGui = Theme.CreateScreenGui("SettingsHud", Theme.DISPLAY_ORDER.Modal)

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.new(0.5, 0, 0.5, 0)
	panel.Size = UDim2.new(0, 400, 0, 212)
	panel.Visible = false
	panel.Parent = screenGui
	Theme.ApplyPanelStyle(panel)

	modal = Theme.MakeModal(panel)
	Theme.CreateHeader(panel, "⚙", "SETTINGS", Theme.Colors.AccentBlue, modal.Close)

	list = Instance.new("Frame")
	list.Name = "List"
	list.BackgroundTransparency = 1
	list.Position = UDim2.new(0, 16, 0, Theme.HEADER_HEIGHT + 14)
	list.Size = UDim2.new(1, -32, 0, 0)
	list.AutomaticSize = Enum.AutomaticSize.Y
	list.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	Theme.ApplyResponsiveScale(panel)
end

function SettingsHud.Mount()
	if not screenGui then
		build()
	end
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

function SettingsHud.Toggle()
	if modal then
		modal.Toggle()
	end
end

function SettingsHud.AddToggle(id: string, labelText: string, onChanged: (boolean) -> ())
	local row = Instance.new("Frame")
	row.Name = id
	row.LayoutOrder = #list:GetChildren()
	row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	row.BackgroundColor3 = Theme.Colors.PanelBackgroundLight
	row.BackgroundTransparency = 0.1
	row.BorderSizePixel = 0
	row.Parent = list

	local rowCorner = Instance.new("UICorner")
	rowCorner.CornerRadius = UDim.new(0, 12)
	rowCorner.Parent = row

	local rowGradient = Instance.new("UIGradient")
	rowGradient.Rotation = 90
	rowGradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(176, 178, 194))
	rowGradient.Parent = row

	local label = Instance.new("TextLabel")
	label.Position = UDim2.new(0, 14, 0, 0)
	label.Size = UDim2.new(1, -90, 1, 0)
	label.BackgroundTransparency = 1
	label.Font = Theme.Fonts.Body
	label.TextSize = 16
	label.TextColor3 = Theme.Colors.Text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = labelText
	label.Parent = row

	-- Sliding switch: a full-row invisible button so the whole row is the
	-- hit target, with the track + knob as its visual.
	local hitArea = Instance.new("TextButton")
	hitArea.Name = "HitArea"
	hitArea.Size = UDim2.new(1, 0, 1, 0)
	hitArea.BackgroundTransparency = 1
	hitArea.Text = ""
	hitArea.Parent = row

	local track = Instance.new("Frame")
	track.Name = "Track"
	track.AnchorPoint = Vector2.new(1, 0.5)
	track.Position = UDim2.new(1, -14, 0.5, 0)
	track.Size = UDim2.new(0, 48, 0, 26)
	track.BackgroundColor3 = TRACK_OFF_COLOR
	track.BorderSizePixel = 0
	track.Parent = row

	local trackCorner = Instance.new("UICorner")
	trackCorner.CornerRadius = UDim.new(1, 0)
	trackCorner.Parent = track

	local trackStroke = Instance.new("UIStroke")
	trackStroke.Color = Color3.fromRGB(16, 16, 22)
	trackStroke.Thickness = 1.5
	trackStroke.Transparency = 0.4
	trackStroke.Parent = track

	local knob = Instance.new("Frame")
	knob.Name = "Knob"
	knob.AnchorPoint = Vector2.new(0, 0.5)
	knob.Position = UDim2.new(0, 4, 0.5, 0)
	knob.Size = UDim2.new(0, 20, 0, 20)
	knob.BackgroundColor3 = Color3.new(1, 1, 1)
	knob.BorderSizePixel = 0
	knob.Parent = track

	local knobCorner = Instance.new("UICorner")
	knobCorner.CornerRadius = UDim.new(1, 0)
	knobCorner.Parent = knob

	local entry = { value = true, track = track, knob = knob, onChanged = onChanged }
	rows[id] = entry
	applyToggleVisual(entry, false)

	hitArea.MouseButton1Click:Connect(function()
		entry.value = not entry.value
		applyToggleVisual(entry, true)
		Sfx.Play("Click")
		entry.onChanged(entry.value)
	end)
end

-- Updates a row's state/visuals WITHOUT firing onChanged - for syncing
-- saved settings down from the server.
function SettingsHud.SetToggle(id: string, value: boolean)
	local entry = rows[id]
	if entry and entry.value ~= value then
		entry.value = value
		applyToggleVisual(entry, true)
	end
end

return SettingsHud
