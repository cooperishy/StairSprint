--[[
	Sidebar

	Presentation-only: the single left-hand navigation panel that groups the
	player's currency and every menu together - one connected interface
	instead of buttons scattered around the screen:

	    [ ⓒ 1,250             + ]   <- coins (vector coin icon); "+" opens the Robux coin packs
	    [ 🎲 LUCKY ROLL          ]
	    [ 🛒 SHOP                ]   <- rainbow-cycling, like the "+" (both open the Robux shop)
	    [ 🎒 INVENTORY           ]
	    [ 🎁 REWARDS         (!) ]
	    [ 📊 STATS               ]
	    [ ⚙️ SETTINGS            ]

	The button list is FIXED here (order, icon, color); controllers own the
	behavior and wire themselves in with Sidebar.RegisterButton(id, callback)
	("BuyCoins" is the currency card's + button). SetBadge(id, visible) shows
	a pulsing "!" on a nav button (Daily Rewards uses it while a claim is
	ready); SetCoins(amount) updates the currency card with the standard
	green flash + chime on gains, plus a floating "+X Coins" that drifts up
	off the card (rapid gains stack instead of overlapping).

	Lives on the Nav display tier - ABOVE modal backdrops - so the player can
	always reach the sidebar and switch menus directly (Theme.MakeModal's
	exclusivity closes whichever menu was open). Builds lazily on first use,
	like Notifier, so no controller has to own mounting it.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local player = Players.LocalPlayer

local Theme = require(script.Parent:WaitForChild("Theme"))
local Sfx = require(script.Parent:WaitForChild("Sfx"))

local Sidebar = {}

local PANEL_WIDTH = 172
local BUTTON_HEIGHT = 46
local CURRENCY_HEIGHT = 52

local BUTTON_DEFS = {
	-- "Shop" is the historical slot id (LuckyRollController registers it);
	-- the player-facing identity is the Lucky Roll menu.
	{ Id = "Shop", Icon = "🎲", Label = "LUCKY ROLL", Color = Theme.Colors.AccentFill }, -- fuchsia + default white text (was gold + dark text: unreadable, and yellow fills are banned)
	-- The Robux shop (RobuxShopController registers it - same menu the
	-- currency card's "+" opens). Rainbow = the "+" button's premium
	-- treatment, marking the two monetization entry points identically.
	{ Id = "RobuxShop", Icon = "🛒", Label = "SHOP", Color = Theme.Colors.Success, Rainbow = true },
	{ Id = "Inventory", Icon = "🎒", Label = "INVENTORY", Color = Color3.fromRGB(178, 122, 255) },
	{ Id = "DailyRewards", Icon = "🎁", Label = "REWARDS", Color = Color3.fromRGB(255, 136, 42) },
	{ Id = "Stats", Icon = "📊", Label = "STATS", Color = Theme.Colors.AccentBlue },
	-- Settings stays deliberately muted: utility, not a reward - the
	-- brightness hierarchy is what makes the important buttons pop.
	{ Id = "Settings", Icon = "⚙️", Label = "SETTINGS", Color = Color3.fromRGB(126, 136, 165) },
}

local screenGui: ScreenGui? = nil
local coinsLabel: TextLabel
local currencyCard: Frame
local activeCoinFloats = 0 -- how many "+X Coins" floats are mid-flight (stacking offset)
local navButtons: { [string]: TextButton } = {}
local badges: { [string]: Frame } = {}
local badgePulses: { [string]: Tween } = {}
local callbacks: { [string]: () -> () } = {}
local lastCoins: number? = nil

local function invoke(id: string)
	local callback = callbacks[id]
	if callback then
		callback()
	end
end

-- The premium "rainbow face" treatment shared by the currency card's "+"
-- and the SHOP nav button: a child overlay Frame whose UIGradient sweeps
-- the spectrum by rotating one full turn (25 -> 385 ends at the same visual
-- angle, so the infinite repeat loops seamlessly; slow = smooth, never
-- strobing). An overlay CHILD, not the button's own face, is deliberate:
-- the button underneath stays a solid, always-visible color, so if any
-- effect ever fails what remains is a plain working button - and the text
-- must be its own TextLabel ABOVE the overlay (children draw over a
-- parent's text).
local function buildRainbowFace(button: GuiButton, cornerRadiusPx: number)
	local face = Instance.new("Frame")
	face.Name = "RainbowFace"
	face.Size = UDim2.new(1, 0, 1, 0)
	face.BackgroundColor3 = Color3.new(1, 1, 1) -- the gradient supplies the color
	face.BorderSizePixel = 0
	face.ZIndex = 2
	face.Parent = button

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, cornerRadiusPx)
	corner.Parent = face

	local gradient = Instance.new("UIGradient")
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 90, 90)),
		ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 180, 60)),
		ColorSequenceKeypoint.new(0.4, Color3.fromRGB(250, 235, 90)),
		ColorSequenceKeypoint.new(0.6, Color3.fromRGB(90, 225, 120)),
		ColorSequenceKeypoint.new(0.8, Color3.fromRGB(90, 170, 255)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(195, 110, 255)),
	})
	gradient.Rotation = 25
	gradient.Parent = face

	TweenService:Create(gradient, TweenInfo.new(6, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1), {
		Rotation = 385,
	}):Play()
end

local function buildCurrencyCard(parent: Instance)
	local card = Instance.new("Frame")
	currencyCard = card
	card.Name = "Currency"
	card.LayoutOrder = 1
	card.Size = UDim2.new(1, 0, 0, CURRENCY_HEIGHT)
	card.BackgroundColor3 = Theme.Colors.PanelDeep
	card.BackgroundTransparency = 0.15
	card.BorderSizePixel = 0
	card.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(16, 16, 22)
	stroke.Thickness = 1.5
	stroke.Transparency = 0.4
	stroke.Parent = card

	-- Vector coin (the 🪙 emoji doesn't render on Roblox - see
	-- Theme.CreateCoinIcon).
	local icon = Theme.CreateCoinIcon(24)
	icon.AnchorPoint = Vector2.new(0, 0.5)
	icon.Position = UDim2.new(0, 11, 0.5, 0)
	icon.Parent = card

	coinsLabel = Instance.new("TextLabel")
	coinsLabel.Name = "Amount"
	coinsLabel.Position = UDim2.new(0, 40, 0, 0)
	coinsLabel.Size = UDim2.new(1, -84, 1, 0)
	coinsLabel.BackgroundTransparency = 1
	coinsLabel.Font = Theme.Fonts.Header
	coinsLabel.TextSize = 20
	coinsLabel.TextColor3 = Theme.Colors.Accent
	coinsLabel.TextXAlignment = Enum.TextXAlignment.Left
	coinsLabel.Text = "-"
	coinsLabel.Parent = card

	-- "+": buy coin packs with Robux - the primary monetization entry point,
	-- so it's the ONE button with a premium treatment: a slowly cycling
	-- rainbow face, a soft glow rim, and a gentle pulse every few seconds.
	-- LAYERED DEFENSIVELY after the face once rendered invisible: the button
	-- itself is a solid, always-visible green; the rainbow is a child overlay
	-- Frame; the "+" is its own TextLabel ABOVE the overlay (children draw
	-- over a parent's text, so the glyph must not live on the button). If any
	-- effect ever fails, what remains is a plain visible green "+" button.
	local plusButton = Instance.new("TextButton")
	plusButton.Name = "BuyCoins"
	plusButton.AnchorPoint = Vector2.new(1, 0.5)
	plusButton.Position = UDim2.new(1, -10, 0.5, 0)
	plusButton.Size = UDim2.new(0, 32, 0, 32)
	plusButton.AutoButtonColor = false
	plusButton.BackgroundColor3 = Theme.Colors.Success -- visible fallback under the overlay
	plusButton.BackgroundTransparency = 0
	plusButton.BorderSizePixel = 0
	plusButton.Text = ""
	plusButton.Visible = true
	plusButton.Parent = card

	local plusCorner = Instance.new("UICorner")
	plusCorner.CornerRadius = UDim.new(0, 10)
	plusCorner.Parent = plusButton

	local plusGlow = Instance.new("UIStroke")
	plusGlow.Color = Color3.new(1, 1, 1)
	plusGlow.Thickness = 1.5
	plusGlow.Transparency = 0.55
	plusGlow.Parent = plusButton

	buildRainbowFace(plusButton, 10)

	local plusLabel = Instance.new("TextLabel")
	plusLabel.Name = "Plus"
	plusLabel.Size = UDim2.new(1, 0, 1, 0)
	plusLabel.BackgroundTransparency = 1
	plusLabel.Font = Theme.Fonts.Header
	plusLabel.TextSize = 22
	plusLabel.TextColor3 = Color3.new(1, 1, 1)
	plusLabel.TextStrokeColor3 = Color3.fromRGB(16, 16, 22)
	plusLabel.TextStrokeTransparency = 0.15 -- readable on every hue
	plusLabel.Text = "+"
	plusLabel.ZIndex = 3
	plusLabel.Parent = plusButton

	-- Gentle pulse every ~3.7s: Size tween (NOT a second UIScale -
	-- AnimateButtonHover already owns one, and Size tweens are its documented
	-- compatible channel) + the glow breathing in sync.
	local pulseInfo = TweenInfo.new(0.55, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true, 2.6)
	TweenService:Create(plusButton, pulseInfo, { Size = UDim2.new(0, 35, 0, 35) }):Play()
	TweenService:Create(plusGlow, pulseInfo, { Transparency = 0.3 }):Play()

	Theme.AnimateButtonHover(plusButton) -- hover/tap grow, press squash, hover + click sounds
	plusButton.MouseButton1Click:Connect(function()
		invoke("BuyCoins")
	end)
end

local function buildNavButton(parent: Instance, order: number, def)
	local button = Instance.new("TextButton")
	button.Name = def.Id
	button.LayoutOrder = order
	button.Size = UDim2.new(1, 0, 0, BUTTON_HEIGHT)
	button.TextSize = 17
	button.Text = def.Icon .. "  " .. def.Label
	button.Parent = parent
	Theme.StyleActionButton(button, def.Color, def.TextColor)

	-- Rainbow buttons get the "+" treatment (see buildRainbowFace): text
	-- moves to its own label above the overlay, white with a dark stroke so
	-- it stays readable on every hue. No size pulse here, unlike the "+" -
	-- these buttons live in the panel's UIListLayout, where a Size tween
	-- would reflow every sibling. (StyleActionButton's press/hover scale
	-- uses a UIScale, which doesn't reflow, so that still works.)
	if def.Rainbow then
		button.Text = ""
		buildRainbowFace(button, 12) -- StyleActionButton's corner radius

		local label = Instance.new("TextLabel")
		label.Name = "Label"
		label.Size = UDim2.new(1, 0, 1, 0)
		label.BackgroundTransparency = 1
		label.Font = Theme.Fonts.Body
		label.TextSize = 17
		label.TextColor3 = Color3.new(1, 1, 1)
		label.TextStrokeColor3 = Color3.fromRGB(16, 16, 22)
		label.TextStrokeTransparency = 0.15
		label.Text = def.Icon .. "  " .. def.Label
		label.ZIndex = 3
		label.Parent = button
	end

	button.MouseButton1Click:Connect(function()
		invoke(def.Id)
	end)
	navButtons[def.Id] = button
end

local function build()
	screenGui = Theme.CreateScreenGui("Sidebar", Theme.DISPLAY_ORDER.Nav)

	-- Vertically centered on the left edge: the anchor is (0, 0.5) with a
	-- scale-based Y position, so the panel stays balanced on any screen
	-- height, and AutomaticSize growth distributes evenly around the center.
	-- The responsive UIScale (below) also scales around this anchor, so the
	-- panel hugs the left edge and stays centered at every scale.
	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0, 0.5)
	panel.Position = UDim2.new(0, 12, 0.5, 0)
	panel.Size = UDim2.new(0, PANEL_WIDTH, 0, 0)
	panel.AutomaticSize = Enum.AutomaticSize.Y
	panel.Parent = screenGui
	Theme.ApplyPanelStyle(panel)

	-- The default panel color read as flat black on the sidebar (it sits
	-- against the 3D world all session, unlike modals that float on a
	-- dimmed backdrop). Lift it to a lighter indigo with a stronger top-lit
	-- gradient so it reads as a polished card, not a void - buttons and the
	-- currency well still contrast cleanly against it.
	panel.BackgroundColor3 = Color3.fromRGB(44, 48, 74)
	panel.BackgroundTransparency = 0.06
	local panelGradient = panel:FindFirstChildOfClass("UIGradient")
	if panelGradient then
		panelGradient.Color = ColorSequence.new({
			ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
			ColorSequenceKeypoint.new(0.55, Color3.fromRGB(205, 209, 236)),
			ColorSequenceKeypoint.new(1, Color3.fromRGB(148, 152, 186)),
		})
	end

	local padding = Instance.new("UIPadding")
	padding.PaddingTop = UDim.new(0, 10)
	padding.PaddingBottom = UDim.new(0, 10)
	padding.PaddingLeft = UDim.new(0, 10)
	padding.PaddingRight = UDim.new(0, 10)
	padding.Parent = panel

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 8)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = panel

	buildCurrencyCard(panel)
	for i, def in ipairs(BUTTON_DEFS) do
		buildNavButton(panel, i + 1, def)
	end

	Theme.ApplyResponsiveScale(panel)
	screenGui.Parent = player:WaitForChild("PlayerGui")
	Theme.PopIn(panel)
end

local function ensureBuilt()
	if not screenGui then
		build()
	end
end

-- // Public API (all lazy-build, so call order between controllers never matters)

-- Wires a nav button (or "BuyCoins", the currency card's +) to its behavior.
-- The controller that owns the feature calls this once in its Init.
function Sidebar.RegisterButton(id: string, callback: () -> ())
	ensureBuilt()
	callbacks[id] = callback
end

-- Floating "+X Coins" that drifts up off the currency card while fading.
-- Rapid gains stack: each new float starts one slot above the one before it
-- (the card doesn't clip children, so they render above the panel freely).
local function showCoinGain(amount: number)
	local float = Instance.new("TextLabel")
	float.Name = "CoinGainFloat"
	float.AnchorPoint = Vector2.new(0.5, 1)
	float.Position = UDim2.new(0.5, 0, 0, -4 - activeCoinFloats * 17)
	float.Size = UDim2.new(1, 0, 0, 18)
	float.BackgroundTransparency = 1
	float.Font = Theme.Fonts.Header -- standalone number; never below 18px
	float.TextSize = 18
	float.TextColor3 = Theme.Colors.Success
	float.TextStrokeColor3 = Color3.fromRGB(16, 16, 22)
	float.TextStrokeTransparency = 0.3
	float.Text = ("+%d Coins"):format(amount)
	float.ZIndex = 5
	float.Parent = currencyCard

	activeCoinFloats += 1

	-- Drift the whole flight; fade only over the back half, so the number is
	-- solidly readable before it dissolves.
	TweenService:Create(float, TweenInfo.new(1.1, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = float.Position + UDim2.new(0, 0, 0, -34),
	}):Play()
	local fade = TweenService:Create(
		float,
		TweenInfo.new(0.5, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, 0, false, 0.6),
		{ TextTransparency = 1, TextStrokeTransparency = 1 }
	)
	fade.Completed:Connect(function()
		activeCoinFloats = math.max(0, activeCoinFloats - 1)
		float:Destroy()
	end)
	fade:Play()
end

function Sidebar.SetCoins(amount: number)
	ensureBuilt()
	coinsLabel.Text = tostring(amount)
	if lastCoins and amount > lastCoins then
		coinsLabel.TextColor3 = Theme.Colors.Success
		TweenService:Create(coinsLabel, TweenInfo.new(0.6), { TextColor3 = Theme.Colors.Accent }):Play()
		Sfx.Play("CoinGain")
		showCoinGain(amount - lastCoins)
	end
	lastCoins = amount
end

-- Pulsing "!" attention badge on a nav button (e.g. a claimable daily reward).
function Sidebar.SetBadge(id: string, visible: boolean)
	ensureBuilt()
	local button = navButtons[id]
	if not button then
		return
	end

	local badge = badges[id]
	if visible and not badge then
		badge = Instance.new("Frame")
		badge.Name = "Badge"
		badge.AnchorPoint = Vector2.new(1, 0)
		badge.Position = UDim2.new(1, 6, 0, -6)
		badge.Size = UDim2.new(0, 20, 0, 20)
		badge.BackgroundColor3 = Theme.Colors.Danger
		badge.BorderSizePixel = 0
		badge.Visible = false -- the show/pulse block below flips it on
		badge.ZIndex = 2
		badge.Parent = button

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = badge

		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(16, 16, 22)
		stroke.Thickness = 2
		stroke.Parent = badge

		local label = Instance.new("TextLabel")
		label.Size = UDim2.new(1, 0, 1, 0)
		label.BackgroundTransparency = 1
		label.Font = Theme.Fonts.Body -- display font is titles/numbers >=18px only
		label.TextSize = 14
		label.TextColor3 = Color3.new(1, 1, 1)
		label.Text = "!"
		label.ZIndex = 2
		label.Parent = badge

		badges[id] = badge
	end

	if badge then
		if badge.Visible == visible then
			return
		end
		badge.Visible = visible
		if visible then
			badgePulses[id] = Theme.PulseForever(badge)
		elseif badgePulses[id] then
			badgePulses[id]:Cancel()
			badgePulses[id] = nil
		end
	end
end

return Sidebar
