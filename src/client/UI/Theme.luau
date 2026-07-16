--[[
	Theme

	The game's entire visual language lives here: palette, typography, and
	the helpers every Hud composes its UI from. Change values here to reskin
	every menu at once instead of hunting through each file.

	Design language ("arcade premium"):
	- Layered indigo panels with a vertical top-lit gradient and a subtle
	  rim-light stroke (gradient UIStroke) instead of flat fills.
	- Chunky beveled action buttons: a hard two-stop gradient darkens the
	  bottom edge into a 3D "lip", plus hover-grow / press-squash animation
	  and hover/click sounds. Important buttons are solid saturated color.
	- Every centered menu is a true modal: the world blurs (shared
	  BlurEffect), a dimming backdrop fades in, panels pop in/out with a
	  Back-ease scale bounce, and opening one menu closes any other.
	- Standard header bar: accent icon chip + display-font title + wired ×
	  close + a thin accent underline strip.
	(Deliberately no fake drop-shadow frames: Roblox renders children above
	their parent, so shadows would need fragile sibling frames that desync
	from panels that move or hide - depth comes from the blur/dim backdrop,
	gradients, and rim strokes instead.)
]]

local TweenService = game:GetService("TweenService")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local Sfx = require(script.Parent:WaitForChild("Sfx"))

local Theme = {}

-- Palette rule: backgrounds stay deep and dark; everything the player can
-- click or earn is bright and saturated against them. When tuning, brighten
-- the accents, never the backgrounds - contrast IS the energy.
Theme.Colors = {
	PanelBackground = Color3.fromRGB(24, 26, 38), -- deep indigo charcoal
	PanelBackgroundLight = Color3.fromRGB(42, 46, 70), -- rows, header bars, list items
	PanelDeep = Color3.fromRGB(17, 18, 27), -- inset wells (icon slots, bar tracks)
	Stroke = Color3.fromRGB(255, 255, 255),
	-- Gold is TEXT AND THIN STROKES ONLY - never a button/chip/pill FILL.
	-- Yellow GUI backgrounds were removed by explicit user request, and
	-- dark-text-on-gold was also the game's recurring readability complaint.
	-- Any element that used to be gold-filled uses AccentFill + white text.
	Accent = Color3.fromRGB(255, 202, 28), -- vivid gold: coin counts, header text, highlights
	-- The fill that replaced every gold background (Lucky Roll identity,
	-- equipped/NEW chips, gold admin buttons, INSTANT badges, progress bar):
	-- vivid fuchsia - distinct from every other identity color (green Robux
	-- shop, purple inventory, orange rewards, blue stats, red admin) and
	-- dark enough that standard white Body text reads cleanly on it.
	AccentFill = Color3.fromRGB(198, 54, 178),
	AccentBlue = Color3.fromRGB(64, 176, 255), -- wins, informational accents
	Text = Color3.fromRGB(248, 249, 255),
	TextMuted = Color3.fromRGB(184, 189, 212),
	-- LEGACY, currently unused: dark text for bright-yellow fills. Gold
	-- fills were removed game-wide (see Accent's comment), so nothing needs
	-- dark-on-bright text anymore - kept only so stale Hud modules in a
	-- partially-synced Studio session don't hit a nil color.
	TextOnAccent = Color3.fromRGB(24, 19, 3),
	Success = Color3.fromRGB(56, 218, 112),
	Danger = Color3.fromRGB(255, 84, 90),
	Gold = Color3.fromRGB(255, 215, 0),
	Silver = Color3.fromRGB(210, 210, 220),
	Bronze = Color3.fromRGB(205, 127, 50),
}

Theme.Fonts = {
	-- ONE font game-wide, NO exceptions: GothamBold - the same font as the
	-- sidebar's buttons (the "Stats button font"), applied to every custom
	-- GUI and to the server-built world text (leaderboards, END marker,
	-- nameplates). FredokaOne, Gotham-regular, GothamMedium and GothamBlack
	-- are all retired by explicit request ("everything uniform, same
	-- style"); hierarchy comes from SIZE and COLOR only.
	-- The role names survive so call sites keep declaring intent (title vs
	-- body vs caption vs dark-on-bright) and a future reskin can split them
	-- again - but every one of them resolves to the same font today.
	Header = Enum.Font.GothamBold, -- menu titles, big moment text, standalone numbers
	Body = Enum.Font.GothamBold, -- ALL buttons, row titles, chips, badges, body copy
	Regular = Enum.Font.GothamBold, -- captions and sub-labels (muted color + smaller size carry the hierarchy)
	BodyOnAccent = Enum.Font.GothamBold, -- dark text on bright fills (gold buttons, selected tab pills)
}

Theme.CornerRadius = UDim.new(0, 14)
Theme.PanelBackgroundTransparency = 0.04

-- // ScreenGuis
--
-- Every Hud's ScreenGui comes from this factory so layering is explicit and
-- deterministic, never inherited or assumed. DisplayOrder tiers keep whole
-- layers ordered: persistent HUD < in-race banners < modal menus (each menu's
-- backdrop must dim the HUD below it but never another menu's content) <
-- toasts (feedback stays readable over any open menu).
Theme.DISPLAY_ORDER = {
	Hud = 10, -- round status, race progress
	Banner = 20, -- event announcements
	Modal = 50, -- shop / inventory / robux shop / settings / daily rewards / stats
	Nav = 60, -- the sidebar: above modal backdrops so players can switch menus directly (MakeModal's exclusivity closes the old one)
	Celebration = 90, -- UnlockFx's "UNLOCKED!" card: above any open menu (purchases happen with the shop up), below toasts
	Toast = 100, -- notifications
}

function Theme.CreateScreenGui(name: string, displayOrder: number): ScreenGui
	local gui = Instance.new("ScreenGui")
	gui.Name = name
	gui.ResetOnSpawn = false
	gui.DisplayOrder = displayOrder
	-- Everything in this codebase assumes Sibling z-ordering: children draw
	-- above their parent, and ZIndex compares siblings only. Set it
	-- explicitly - under Global behavior the modal backdrop (ZIndex 2) draws
	-- OVER all default-ZIndex menu content and steals its clicks, which
	-- reads as "the menu is dimmed and every button is dead".
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	-- IgnoreGuiInset stays false (default) so guis render below Roblox's own
	-- topbar instead of underneath it.
	return gui
end

-- // Panels

-- The standard "card" look: top-lit gradient background, rounded corners,
-- and a rim-light stroke (bright at the top edge, fading out) that lifts
-- the panel off the world. Works on Frames and GuiButtons.
function Theme.ApplyPanelStyle(frame: GuiObject)
	frame.BackgroundColor3 = Theme.Colors.PanelBackground
	frame.BackgroundTransparency = Theme.PanelBackgroundTransparency
	frame.BorderSizePixel = 0

	local corner = Instance.new("UICorner")
	corner.CornerRadius = Theme.CornerRadius
	corner.Parent = frame

	local stroke = Instance.new("UIStroke")
	stroke.Color = Theme.Colors.Stroke
	stroke.Transparency = 0.62
	stroke.Thickness = 1.5
	stroke.Parent = frame

	-- Rim light: the stroke fades from visible at the top to invisible at
	-- the bottom, reading as soft top lighting on the card edge.
	local strokeGradient = Instance.new("UIGradient")
	strokeGradient.Rotation = 90
	strokeGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.5, 0.75),
		NumberSequenceKeypoint.new(1, 1),
	})
	strokeGradient.Parent = stroke

	-- Top-lit body: multiplies the background color, brighter at the top.
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(158, 160, 178)),
	})
	gradient.Parent = frame
end

-- // Buttons

-- Standard interaction feel for a button, applied game-wide so every button
-- behaves identically:
--   hover:  brightens (color tween) + grows slightly + soft tick sound
--   press:  squashes (via a UIScale child, so the button's real Size is
--           untouched and other Size tweens stay compatible)
--   release/click: springs back with a Back ease + click sound
-- Captures the resting color fresh on every MouseEnter (via attribute, since
-- BackgroundColor3 itself may be mid-tween from the hover effect) rather
-- than a fixed parameter, so it keeps working correctly for buttons whose
-- color changes over time (e.g. a shop button going Buy -> Owned ->
-- Equipped). MouseLeave also releases the press scale so a button can't get
-- stuck small if the cursor drags off it before release.
function Theme.AnimateButtonHover(button: GuiButton)
	local pressScale = Instance.new("UIScale")
	pressScale.Name = "PressScale"
	pressScale.Parent = button

	local hovering = false
	local pressed = false

	local function updateScale()
		local target = if pressed then 0.94 elseif hovering then 1.05 else 1
		TweenService:Create(pressScale, TweenInfo.new(0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Scale = target,
		}):Play()
	end

	button.MouseEnter:Connect(function()
		hovering = true
		local baseColor = button.BackgroundColor3
		button:SetAttribute("ThemeHoverBaseColor", baseColor)
		local hoverColor = Color3.new(
			math.min(baseColor.R * 1.15 + 0.05, 1),
			math.min(baseColor.G * 1.15 + 0.05, 1),
			math.min(baseColor.B * 1.15 + 0.05, 1)
		)
		TweenService:Create(button, TweenInfo.new(0.12), { BackgroundColor3 = hoverColor }):Play()
		Sfx.Play("Hover")
		updateScale()
	end)
	button.MouseLeave:Connect(function()
		hovering = false
		pressed = false
		local baseColor = button:GetAttribute("ThemeHoverBaseColor")
		if baseColor then
			TweenService:Create(button, TweenInfo.new(0.12), { BackgroundColor3 = baseColor }):Play()
		end
		updateScale()
	end)
	button.MouseButton1Down:Connect(function()
		pressed = true
		updateScale()
	end)
	button.MouseButton1Up:Connect(function()
		pressed = false
		updateScale()
	end)
	button.MouseButton1Click:Connect(function()
		Sfx.Play("Click")
	end)
end

-- Chunky, high-contrast "action button" for the buttons that must stand
-- out (menu toggles, buy/claim/close buttons): solid saturated fill with a
-- beveled bottom lip (hard gradient step), dark outline, and the standard
-- hover/press/sound feel. Callers set Size/Position/Text/TextSize
-- themselves. The bevel gradient multiplies the background color, so it
-- keeps working when button colors change (Buy -> Owned -> Equipped).
-- Text is Fonts.Body, NOT the display font: buttons run 12-22px, and
-- FredokaOne below ~18px reads as an illegible bold blob - the "some text
-- is so bold it's hard to read" problem. The chunky feel comes from the
-- bevel + colors, not the letterforms.
function Theme.StyleActionButton(button: GuiButton, backgroundColor: Color3, textColor: Color3?)
	button.AutoButtonColor = false
	button.BackgroundColor3 = backgroundColor
	button.BackgroundTransparency = 0
	button.BorderSizePixel = 0
	-- BodyOnAccent = Body today (one uniform font game-wide, by request);
	-- the role split survives in case dark-on-bright ever needs its own
	-- weight again (bold-on-gold was once a "text too bold to read"
	-- complaint - if that resurfaces, this is the knob).
	button.Font = if textColor == Theme.Colors.TextOnAccent then Theme.Fonts.BodyOnAccent else Theme.Fonts.Body
	button.TextColor3 = textColor or Color3.new(1, 1, 1)

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = button

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(16, 16, 22)
	stroke.Thickness = 2.5
	stroke.Transparency = 0.1
	stroke.Parent = button

	-- 3D bevel: full brightness down the face, then a hard step into a
	-- darker bottom lip - the classic chunky arcade-button read. The lip is
	-- a gentle darken only: too dark and small buttons (44px shop rows) read
	-- muddy instead of raised.
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
		ColorSequenceKeypoint.new(0.78, Color3.fromRGB(242, 242, 246)),
		ColorSequenceKeypoint.new(0.82, Color3.fromRGB(198, 198, 210)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(184, 184, 198)),
	})
	gradient.Parent = button

	Theme.AnimateButtonHover(button)
end

-- // Modals

-- All modal state is shared so only one menu is ever open: opening the shop
-- while settings is up closes settings first. The world-blur is refcounted
-- for safety, but with exclusivity the count is effectively 0 or 1.
local openModals: { [any]: boolean } = {}
local modalRegistry: { any } = {}
local worldBlur: BlurEffect? = nil

local function setWorldBlur(active: boolean)
	if active then
		if not worldBlur then
			worldBlur = Instance.new("BlurEffect")
			worldBlur.Name = "ThemeModalBlur"
			worldBlur.Size = 0
			worldBlur.Parent = Lighting
		end
		TweenService:Create(worldBlur, TweenInfo.new(0.25), { Size = 14 }):Play()
	elseif worldBlur then
		local blur = worldBlur
		TweenService:Create(blur, TweenInfo.new(0.25), { Size = 0 }):Play()
	end
end

local function anyModalOpen(): boolean
	for _, open in pairs(openModals) do
		if open then
			return true
		end
	end
	return false
end

-- Turns a centered panel into a full modal: the world blurs, a screen-
-- dimming backdrop fades in behind it, clicking the backdrop closes it, and
-- open/close run the standard PopIn/PopOut + sounds. Opening any modal
-- closes every other one. Returns { Open, Close, Toggle }.
-- Call AFTER the panel is parented to its ScreenGui.
function Theme.MakeModal(panel: GuiObject)
	panel.ZIndex = 3

	-- The panel must sink input itself: a plain Frame is NOT Active, so
	-- clicks on its padding/labels/rows fell straight through to the
	-- backdrop button behind it and closed the menu - the "clicking inside
	-- the menu closes it" bug. Active=true makes the panel absorb any click
	-- its interactive children didn't already take, so the backdrop is only
	-- reachable OUTSIDE the panel. (Buttons and ScrollingFrames are the
	-- panel's children - they render and hit-test above it, so this blocks
	-- nothing interactive.)
	panel.Active = true

	local backdrop = Instance.new("TextButton")
	backdrop.Name = panel.Name .. "Backdrop"
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.BackgroundColor3 = Color3.new(0, 0, 0)
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.Size = UDim2.new(1, 0, 1, 0)
	backdrop.Visible = false
	backdrop.ZIndex = 2
	backdrop.Parent = panel.Parent

	local modal = {}

	function modal.Open()
		if panel.Visible then
			return
		end
		-- One menu at a time: close whichever modal is currently open.
		for _, other in ipairs(modalRegistry) do
			if other ~= modal then
				other.Close()
			end
		end
		openModals[modal] = true
		setWorldBlur(true)
		backdrop.Visible = true
		TweenService:Create(backdrop, TweenInfo.new(0.2), { BackgroundTransparency = 0.4 }):Play()
		panel.Visible = true
		Theme.PopIn(panel)
		Sfx.Play("PanelOpen")
	end

	function modal.Close()
		if not panel.Visible then
			return
		end
		openModals[modal] = nil
		if not anyModalOpen() then
			setWorldBlur(false)
		end
		Sfx.Play("PanelClose")
		TweenService:Create(backdrop, TweenInfo.new(0.2), { BackgroundTransparency = 1 }):Play()
		Theme.PopOut(panel, function()
			backdrop.Visible = false
		end)
	end

	function modal.Toggle()
		if panel.Visible then
			modal.Close()
		else
			modal.Open()
		end
	end

	backdrop.MouseButton1Click:Connect(modal.Close)
	table.insert(modalRegistry, modal)
	return modal
end

-- // Headers

-- Standard modal header: an icon chip in the menu's accent color, a big
-- display-font title, a wired × close button, and a thin accent underline
-- strip along the bottom edge. Panel content should start below
-- Theme.HEADER_HEIGHT. Keeps every menu's top edge identical.
Theme.HEADER_HEIGHT = 62

function Theme.CreateHeader(panel: GuiObject, icon: string, titleText: any, accentColor: any, onClose: any)
	-- Backward compatibility: the pre-redesign signature was
	-- (panel, titleText, accentColor, onClose) with the emoji embedded in the
	-- title string. If the 3rd argument is a Color3, a caller is using that
	-- old form - shift the arguments and split the leading emoji out of the
	-- title. This keeps a stale Hud module (out-of-sync Studio session,
	-- partial Rojo sync) rendering a correct header instead of throwing and
	-- killing its whole menu build.
	if typeof(titleText) == "Color3" then
		local fullTitle = icon
		accentColor, onClose = titleText, accentColor
		local leadingIcon, rest = fullTitle:match("^(%S+)%s+(.+)$")
		icon = leadingIcon or "•"
		titleText = rest or fullTitle
	end

	local bar = Instance.new("Frame")
	bar.Name = "HeaderBar"
	bar.Size = UDim2.new(1, 0, 0, Theme.HEADER_HEIGHT)
	bar.BackgroundColor3 = Theme.Colors.PanelBackgroundLight
	bar.BackgroundTransparency = 0.12
	bar.BorderSizePixel = 0
	bar.ZIndex = panel.ZIndex
	bar.Parent = panel

	local barCorner = Instance.new("UICorner")
	barCorner.CornerRadius = Theme.CornerRadius
	barCorner.Parent = bar

	-- Square off the bar's bottom edge (UICorner rounds all four).
	local squareOff = Instance.new("Frame")
	squareOff.AnchorPoint = Vector2.new(0, 1)
	squareOff.Position = UDim2.new(0, 0, 1, 0)
	squareOff.Size = UDim2.new(1, 0, 0, 14)
	squareOff.BackgroundColor3 = bar.BackgroundColor3
	squareOff.BackgroundTransparency = bar.BackgroundTransparency
	squareOff.BorderSizePixel = 0
	squareOff.ZIndex = panel.ZIndex
	squareOff.Parent = bar

	-- Accent underline strip: separates the header from the content and
	-- carries the menu's identity color.
	local underline = Instance.new("Frame")
	underline.Name = "AccentUnderline"
	underline.AnchorPoint = Vector2.new(0, 1)
	underline.Position = UDim2.new(0, 0, 1, 0)
	underline.Size = UDim2.new(1, 0, 0, 3)
	underline.BackgroundColor3 = accentColor
	underline.BorderSizePixel = 0
	underline.ZIndex = panel.ZIndex + 1
	underline.Parent = bar

	local underlineGradient = Instance.new("UIGradient")
	underlineGradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(1, 0.85),
	})
	underlineGradient.Parent = underline

	-- Icon chip: rounded accent square carrying the menu's emoji.
	local chip = Instance.new("Frame")
	chip.Name = "IconChip"
	chip.AnchorPoint = Vector2.new(0, 0.5)
	chip.Position = UDim2.new(0, 14, 0.5, -1)
	chip.Size = UDim2.new(0, 38, 0, 38)
	chip.BackgroundColor3 = accentColor
	chip.BorderSizePixel = 0
	chip.ZIndex = panel.ZIndex + 1
	chip.Parent = bar

	local chipCorner = Instance.new("UICorner")
	chipCorner.CornerRadius = UDim.new(0, 11)
	chipCorner.Parent = chip

	local chipGradient = Instance.new("UIGradient")
	chipGradient.Rotation = 90
	chipGradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(180, 180, 195))
	chipGradient.Parent = chip

	local chipIcon = Instance.new("TextLabel")
	chipIcon.Size = UDim2.new(1, 0, 1, 0)
	chipIcon.BackgroundTransparency = 1
	chipIcon.TextSize = 22
	chipIcon.Font = Theme.Fonts.Body
	chipIcon.Text = icon
	chipIcon.ZIndex = panel.ZIndex + 2
	chipIcon.Parent = chip

	local title = Instance.new("TextLabel")
	title.Position = UDim2.new(0, 62, 0, 0)
	title.Size = UDim2.new(1, -130, 1, -3)
	title.BackgroundTransparency = 1
	title.Font = Theme.Fonts.Header
	title.TextSize = 26
	title.TextColor3 = Theme.Colors.Text
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = titleText
	title.ZIndex = panel.ZIndex + 1
	title.Parent = bar

	local closeButton = Instance.new("TextButton")
	closeButton.Name = "CloseButton"
	closeButton.AnchorPoint = Vector2.new(1, 0.5)
	closeButton.Position = UDim2.new(1, -12, 0.5, -1)
	closeButton.Size = UDim2.new(0, 38, 0, 38)
	-- "×" (U+00D7, Latin-1) - guaranteed in every Roblox font. The old "✕"
	-- (U+2715, a dingbat) is missing from the engine's fonts and rendered as
	-- a box on some clients.
	closeButton.TextSize = 24
	closeButton.Text = "×"
	closeButton.ZIndex = panel.ZIndex + 1
	closeButton.Parent = bar
	Theme.StyleActionButton(closeButton, Theme.Colors.Danger)
	closeButton.MouseButton1Click:Connect(onClose)

	return bar
end

-- // Tab bars

-- Standard category tab bar (Shop and Inventory share it): equal-width pill
-- buttons that fill the bar, selected tab filled with the menu's accent.
-- Returns { Bar, Select(tabId) }. The first tab starts visually selected,
-- but `onChanged` deliberately does NOT fire during construction - the
-- caller's initial state must already match tabs[1]. (Firing it here once
-- ran a caller's refresh against UI it hadn't finished building, which
-- crashed the whole menu's build - a constructor must never call back into
-- a half-initialized caller.) It fires on user clicks and explicit Select().
function Theme.CreateTabBar(parent: Instance, tabs: { { Id: string, Label: string } }, accentColor: Color3, onChanged: (string) -> ())
	local bar = Instance.new("Frame")
	bar.Name = "Tabs"
	bar.BackgroundTransparency = 1
	bar.Parent = parent

	local layout = Instance.new("UIListLayout")
	layout.FillDirection = Enum.FillDirection.Horizontal
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = bar

	local buttons: { [string]: TextButton } = {}
	local api = { Bar = bar }

	local function applyVisuals(tabId: string)
		for id, button in pairs(buttons) do
			local selected = id == tabId
			button.BackgroundColor3 = if selected then accentColor else Theme.Colors.PanelBackgroundLight
			button:SetAttribute("ThemeHoverBaseColor", button.BackgroundColor3)
			-- White on the selected pill: no menu passes a bright-yellow
			-- accent anymore (gold fills are banned), so the dark
			-- TextOnAccent treatment is no longer needed here.
			button.TextColor3 = if selected then Theme.Colors.Text else Theme.Colors.TextMuted
			-- BodyOnAccent = Body today (uniform font); the role is kept so
			-- the bright selected pill can get its own weight again if the
			-- old bold-on-gold readability complaint ever resurfaces.
			button.Font = if selected then Theme.Fonts.BodyOnAccent else Theme.Fonts.Body
		end
	end

	function api.Select(tabId: string)
		applyVisuals(tabId)
		onChanged(tabId)
	end

	for i, tab in ipairs(tabs) do
		local button = Instance.new("TextButton")
		button.Name = tab.Id
		button.LayoutOrder = i
		-- Equal shares of the bar (minus the gaps), so any tab count fits.
		button.Size = UDim2.new(1 / #tabs, -6, 1, 0)
		button.AutoButtonColor = false
		button.BackgroundColor3 = Theme.Colors.PanelBackgroundLight
		button.BorderSizePixel = 0
		button.Font = Theme.Fonts.Body
		button.TextSize = 12
		button.TextColor3 = Theme.Colors.TextMuted
		button.Text = tab.Label
		button.Parent = bar

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 9)
		corner.Parent = button

		Theme.AnimateButtonHover(button)
		button.MouseButton1Click:Connect(function()
			api.Select(tab.Id)
		end)

		buttons[tab.Id] = button
	end

	applyVisuals(tabs[1].Id)
	return api
end

-- // Responsive scale

-- Makes a top-level GuiObject scale with the screen: inserts a UIScale
-- driven by the viewport size - 1.0 at 1080p, proportionally smaller down
-- to a 0.6 floor (phones/tablets: everything stays visible, nothing hangs
-- off-screen), and modestly LARGER up to a 1.15 ceiling on big desktop
-- monitors (buttons/icons/spacing all grow together, so the layout feels
-- designed for the screen rather than marooned in a corner). Layouts are
-- authored in offsets for a ~1080p screen; the UIScale scales rendering
-- around each element's AnchorPoint, so centered elements stay centered and
-- edge-anchored elements hug their edge at every size.
function Theme.ApplyResponsiveScale(gui: GuiObject)
	local uiScale = Instance.new("UIScale")
	uiScale.Name = "ResponsiveScale"
	uiScale.Parent = gui

	local viewportConnection: RBXScriptConnection? = nil

	local function update()
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local viewport = camera.ViewportSize
		-- The 1.22 boost is deliberate: layouts are authored compact (~1080p
		-- offsets), and at 1.0 the whole interface read too small on desktop.
		-- Boosting the scale (rather than re-authoring every layout) grows
		-- everything together; the floor/ceiling keep phones fully on-screen
		-- and large monitors from turning into a kiosk.
		uiScale.Scale = math.clamp(math.min(viewport.X / 1920, viewport.Y / 1080) * 1.22, 0.65, 1.4)
	end

	local function watchCamera()
		-- Disconnect the previous camera's listener so respawn-driven camera
		-- swaps don't accumulate connections over a long session.
		if viewportConnection then
			viewportConnection:Disconnect()
			viewportConnection = nil
		end
		local camera = Workspace.CurrentCamera
		if camera then
			viewportConnection = camera:GetPropertyChangedSignal("ViewportSize"):Connect(update)
		end
	end

	Workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(function()
		watchCamera()
		update()
	end)
	watchCamera()
	update()
end

-- // Open/close animation

-- Counterpart to PopIn: shrinks the frame slightly while it closes, then
-- hides it and restores its real Size. Use for every panel close so menus
-- animate out instead of vanishing.
function Theme.PopOut(frame: GuiObject, onHidden: (() -> ())?)
	local targetSize = frame.Size
	local tween = TweenService:Create(frame, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		Size = UDim2.new(
			targetSize.X.Scale * 0.85,
			targetSize.X.Offset * 0.85,
			targetSize.Y.Scale * 0.85,
			targetSize.Y.Offset * 0.85
		),
	})
	tween.Completed:Connect(function()
		frame.Visible = false
		frame.Size = targetSize
		if onHidden then
			onHidden()
		end
	end)
	tween:Play()
end

-- Pops a GUI element in with a quick scale bounce - e.g. when a panel first
-- becomes visible. Assumes `frame.Size` is already set to its target size.
function Theme.PopIn(frame: GuiObject)
	local targetSize = frame.Size
	frame.Size = UDim2.new(
		targetSize.X.Scale * 0.85,
		targetSize.X.Offset * 0.85,
		targetSize.Y.Scale * 0.85,
		targetSize.Y.Offset * 0.85
	)
	TweenService:Create(frame, TweenInfo.new(0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Size = targetSize }):Play()
end

-- // Coin icon

-- A coin built from plain UI instances (gold disc + darker rim + inner ring
-- + gloss dot). The 🪙 emoji doesn't render on Roblox (newer Unicode than
-- the engine's emoji set - it showed as a box), and there's no uploaded
-- image asset to lean on, so the icon is drawn in vectors: crisp at any
-- size, works everywhere, needs no assets. Callers set Position/AnchorPoint
-- on the returned Frame. Inline TEXT contexts use the 💰 emoji instead
-- (old Unicode, renders reliably) - this builder is for icon slots.
function Theme.CreateCoinIcon(sizePx: number): Frame
	local coin = Instance.new("Frame")
	coin.Name = "CoinIcon"
	coin.Size = UDim2.new(0, sizePx, 0, sizePx)
	coin.BackgroundColor3 = Color3.fromRGB(255, 201, 44)
	coin.BorderSizePixel = 0

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = coin

	-- Darker gold rim reads as the coin's edge.
	local rim = Instance.new("UIStroke")
	rim.Color = Color3.fromRGB(172, 118, 12)
	rim.Thickness = math.max(1.5, sizePx * 0.09)
	rim.Parent = coin

	-- Top-lit face, like every other gold element in the game.
	local faceGradient = Instance.new("UIGradient")
	faceGradient.Rotation = 90
	faceGradient.Color = ColorSequence.new(Color3.fromRGB(255, 255, 255), Color3.fromRGB(196, 158, 60))
	faceGradient.Parent = coin

	-- Inner ring: the classic embossed-coin silhouette.
	local ring = Instance.new("Frame")
	ring.Name = "InnerRing"
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.new(0.5, 0, 0.5, 0)
	ring.Size = UDim2.new(0.62, 0, 0.62, 0)
	ring.BackgroundTransparency = 1
	ring.Parent = coin
	local ringCorner = Instance.new("UICorner")
	ringCorner.CornerRadius = UDim.new(1, 0)
	ringCorner.Parent = ring
	local ringStroke = Instance.new("UIStroke")
	ringStroke.Color = Color3.fromRGB(186, 132, 20)
	ringStroke.Thickness = math.max(1, sizePx * 0.06)
	ringStroke.Transparency = 0.25
	ringStroke.Parent = ring

	-- Gloss dot: a soft highlight in the upper-left, selling the shine.
	local gloss = Instance.new("Frame")
	gloss.Name = "Gloss"
	gloss.Position = UDim2.new(0.16, 0, 0.12, 0)
	gloss.Size = UDim2.new(0.24, 0, 0.18, 0)
	gloss.BackgroundColor3 = Color3.new(1, 1, 1)
	gloss.BackgroundTransparency = 0.35
	gloss.BorderSizePixel = 0
	gloss.Rotation = -25
	gloss.Parent = coin
	local glossCorner = Instance.new("UICorner")
	glossCorner.CornerRadius = UDim.new(1, 0)
	glossCorner.Parent = gloss

	return coin
end

-- Gentle infinite attention pulse for badges/highlights (returns the Tween
-- so callers can Cancel it). Scales via a UIScale child so the target's
-- real Size stays untouched.
function Theme.PulseForever(gui: GuiObject): Tween
	local scale = gui:FindFirstChild("PulseScale") :: UIScale?
	if not scale then
		scale = Instance.new("UIScale")
		scale.Name = "PulseScale"
		scale.Parent = gui
	end
	local tween = TweenService:Create(
		scale,
		TweenInfo.new(0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ Scale = 1.18 }
	)
	tween:Play()
	return tween
end

return Theme
