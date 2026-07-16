--[[
	UnlockFx

	Presentation-only: the shared "UNLOCKED!" celebration card - the moment
	of delight every reward flows through so cosmetic purchases, coin packs,
	gamepasses, and daily rewards all land with the same premium feel instead
	of a bare toast:

	    - quick dim backdrop + card pop-in (Back ease)
	    - slowly rotating sunburst rays behind the item icon
	    - a screenful of falling UI confetti
	    - fanfare sound (per-call, from AudioConfig.SFX)
	    - optional action button (e.g. "EQUIP NOW" straight off a purchase)

	UnlockFx.Show(options) with:
	    Icon            emoji shown in the accent chip ("💫", "💰", "💎", ...)
	    Title           header line ("UNLOCKED!", "GAMEPASS UNLOCKED!", ...)
	    ItemName        the thing itself ("Violet Trail", "+120 Coins", ...)
	    Subtitle        optional smaller line (where it went / what it does)
	    Accent          optional Color3 (defaults to Theme gold)
	    Sound           optional Sfx name (defaults to "Unlock")
	    ActionLabel     optional button text; requires OnAction
	    OnAction        optional callback; the button dismisses then calls it
	    DurationSeconds optional auto-dismiss time (default 4)

	Deliberately short: the card dismisses itself, and clicking anywhere
	outside it dismisses immediately - a reward must feel special without
	ever getting in the way of the next round. One celebration at a time;
	a new Show replaces the current one. Builds lazily like Notifier.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local player = Players.LocalPlayer

local Theme = require(script.Parent:WaitForChild("Theme"))
local Sfx = require(script.Parent:WaitForChild("Sfx"))

local UnlockFx = {}

local DEFAULT_DURATION = 4
local CONFETTI_COUNT = 24
local CONFETTI_COLORS = {
	Color3.fromRGB(255, 202, 28),
	Color3.fromRGB(64, 176, 255),
	Color3.fromRGB(56, 218, 112),
	Color3.fromRGB(255, 120, 200),
	Color3.fromRGB(178, 122, 255),
}

local screenGui: ScreenGui? = nil
local currentOverlay: Frame? = nil
local currentRayTween: Tween? = nil
local generation = 0

local function ensureGui()
	if screenGui then
		return
	end
	screenGui = Theme.CreateScreenGui("UnlockFx", Theme.DISPLAY_ORDER.Celebration)
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

local function dismiss(overlay: Frame, card: Frame, backdrop: TextButton)
	if currentOverlay ~= overlay then
		return -- already replaced by a newer celebration
	end
	currentOverlay = nil
	if currentRayTween then
		currentRayTween:Cancel()
		currentRayTween = nil
	end
	TweenService:Create(backdrop, TweenInfo.new(0.2), { BackgroundTransparency = 1 }):Play()
	Theme.PopOut(card, function()
		overlay:Destroy()
	end)
end

-- Falling confetti across the middle of the screen; each piece tweens down
-- with its own speed/spin and the whole batch self-destructs with the overlay.
local function spawnConfetti(overlay: Frame)
	for i = 1, CONFETTI_COUNT do
		local piece = Instance.new("Frame")
		piece.AnchorPoint = Vector2.new(0.5, 0.5)
		piece.Position = UDim2.new(0.15 + math.random() * 0.7, 0, -0.05, 0)
		piece.Size = UDim2.new(0, math.random(6, 10), 0, math.random(10, 16))
		piece.Rotation = math.random(0, 360)
		piece.BackgroundColor3 = CONFETTI_COLORS[(i % #CONFETTI_COLORS) + 1]
		piece.BorderSizePixel = 0
		piece.ZIndex = 2
		piece.Parent = overlay

		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 2)
		corner.Parent = piece

		local fallSeconds = 1.2 + math.random() * 1.2
		TweenService:Create(piece, TweenInfo.new(fallSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
			Position = UDim2.new(piece.Position.X.Scale + (math.random() - 0.5) * 0.15, 0, 1.08, 0),
			Rotation = piece.Rotation + math.random(180, 540),
		}):Play()
	end
end

function UnlockFx.Show(options: {
	Icon: string,
	Title: string,
	ItemName: string,
	Subtitle: string?,
	Accent: Color3?,
	Sound: string?,
	ActionLabel: string?,
	OnAction: (() -> ())?,
	DurationSeconds: number?,
})
	ensureGui()
	generation += 1
	local myGeneration = generation

	-- One celebration at a time: a new Show replaces the current card.
	if currentOverlay then
		currentOverlay:Destroy()
		currentOverlay = nil
	end
	if currentRayTween then
		currentRayTween:Cancel()
		currentRayTween = nil
	end

	-- Default accent is the fill color, not gold: the accent paints the icon
	-- chip / action button / top strip (fills), and yellow fills are banned.
	-- Callers that pass rarity colors (roll reveals) still get those.
	local accent = options.Accent or Theme.Colors.AccentFill
	local hasAction = options.ActionLabel ~= nil and options.OnAction ~= nil
	local cardHeight = if hasAction then 332 else 272

	local overlay = Instance.new("Frame")
	overlay.Name = "UnlockOverlay"
	overlay.Size = UDim2.new(1, 0, 1, 0)
	overlay.BackgroundTransparency = 1
	overlay.ClipsDescendants = true -- confetti never leaks outside the screen
	overlay.Parent = screenGui
	currentOverlay = overlay

	local backdrop = Instance.new("TextButton")
	backdrop.Name = "Backdrop"
	backdrop.Text = ""
	backdrop.AutoButtonColor = false
	backdrop.BackgroundColor3 = Color3.new(0, 0, 0)
	backdrop.BackgroundTransparency = 1
	backdrop.BorderSizePixel = 0
	backdrop.Size = UDim2.new(1, 0, 1, 0)
	backdrop.Parent = overlay
	TweenService:Create(backdrop, TweenInfo.new(0.2), { BackgroundTransparency = 0.45 }):Play()

	local card = Instance.new("Frame")
	card.Name = "Card"
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.new(0.5, 0, 0.46, 0)
	card.Size = UDim2.new(0, 400, 0, cardHeight)
	card.ZIndex = 3
	card.Parent = overlay
	Theme.ApplyPanelStyle(card)
	card.Active = true -- clicks on the card must not fall through to the backdrop

	-- Accent identity strip along the card's top edge (the panel already has
	-- Theme's rim UIStroke; a second UIStroke on the same element won't render).
	local topStrip = Instance.new("Frame")
	topStrip.Name = "AccentStrip"
	topStrip.AnchorPoint = Vector2.new(0.5, 0)
	topStrip.Position = UDim2.new(0.5, 0, 0, 0)
	topStrip.Size = UDim2.new(0.5, 0, 0, 4)
	topStrip.BackgroundColor3 = accent
	topStrip.BorderSizePixel = 0
	topStrip.ZIndex = 4
	topStrip.Parent = card
	local stripCorner = Instance.new("UICorner")
	stripCorner.CornerRadius = UDim.new(1, 0)
	stripCorner.Parent = topStrip

	-- Sunburst: thin accent rays fanned around the icon, slowly rotating.
	-- Rotating the container rotates every ray with it - one tween total.
	local rays = Instance.new("Frame")
	rays.Name = "Rays"
	rays.AnchorPoint = Vector2.new(0.5, 0.5)
	rays.Position = UDim2.new(0.5, 0, 0, 66)
	rays.Size = UDim2.new(0, 150, 0, 150)
	rays.BackgroundTransparency = 1
	rays.ZIndex = 3
	rays.Parent = card
	for i = 1, 6 do
		local ray = Instance.new("Frame")
		ray.AnchorPoint = Vector2.new(0.5, 0.5)
		ray.Position = UDim2.new(0.5, 0, 0.5, 0)
		ray.Size = UDim2.new(0, 6, 1, 0)
		ray.Rotation = i * 30
		ray.BackgroundColor3 = accent
		ray.BackgroundTransparency = 0.75
		ray.BorderSizePixel = 0
		ray.ZIndex = 3
		ray.Parent = rays

		-- Fade the ray out toward both ends so the burst reads soft, not grid-like.
		local rayGradient = Instance.new("UIGradient")
		rayGradient.Rotation = 90
		rayGradient.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.4),
			NumberSequenceKeypoint.new(0.5, 1),
			NumberSequenceKeypoint.new(1, 0.4),
		})
		rayGradient.Parent = ray
	end
	currentRayTween = TweenService:Create(rays, TweenInfo.new(8, Enum.EasingStyle.Linear, Enum.EasingDirection.Out, -1), {
		Rotation = 360,
	})
	currentRayTween:Play()

	local chip = Instance.new("Frame")
	chip.Name = "IconChip"
	chip.AnchorPoint = Vector2.new(0.5, 0.5)
	chip.Position = UDim2.new(0.5, 0, 0, 66)
	chip.Size = UDim2.new(0, 84, 0, 84)
	chip.BackgroundColor3 = accent
	chip.BorderSizePixel = 0
	chip.ZIndex = 4
	chip.Parent = card

	local chipCorner = Instance.new("UICorner")
	chipCorner.CornerRadius = UDim.new(0, 20)
	chipCorner.Parent = chip

	local chipGradient = Instance.new("UIGradient")
	chipGradient.Rotation = 90
	chipGradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(180, 180, 195))
	chipGradient.Parent = chip

	local chipIcon = Instance.new("TextLabel")
	chipIcon.Size = UDim2.new(1, 0, 1, 0)
	chipIcon.BackgroundTransparency = 1
	chipIcon.TextSize = 42
	chipIcon.Font = Theme.Fonts.Body
	chipIcon.Text = options.Icon
	chipIcon.ZIndex = 5
	chipIcon.Parent = chip

	local title = Instance.new("TextLabel")
	title.Position = UDim2.new(0, 20, 0, 118)
	title.Size = UDim2.new(1, -40, 0, 34)
	title.BackgroundTransparency = 1
	title.Font = Theme.Fonts.Header
	title.TextSize = 28
	title.TextColor3 = accent
	title.Text = options.Title
	title.ZIndex = 4
	title.Parent = card

	local itemName = Instance.new("TextLabel")
	itemName.Position = UDim2.new(0, 20, 0, 154)
	itemName.Size = UDim2.new(1, -40, 0, 30)
	itemName.BackgroundTransparency = 1
	itemName.Font = Theme.Fonts.Header
	itemName.TextSize = 22
	itemName.TextColor3 = Theme.Colors.Text
	itemName.Text = options.ItemName
	itemName.ZIndex = 4
	itemName.Parent = card

	local subtitle = Instance.new("TextLabel")
	subtitle.Position = UDim2.new(0, 26, 0, 190)
	subtitle.Size = UDim2.new(1, -52, 0, 52)
	subtitle.BackgroundTransparency = 1
	subtitle.Font = Theme.Fonts.Regular
	subtitle.TextSize = 15
	subtitle.TextColor3 = Theme.Colors.TextMuted
	subtitle.TextWrapped = true
	subtitle.Text = options.Subtitle or ""
	subtitle.ZIndex = 4
	subtitle.Parent = card

	if hasAction then
		local actionButton = Instance.new("TextButton")
		actionButton.Name = "ActionButton"
		actionButton.AnchorPoint = Vector2.new(0.5, 1)
		actionButton.Position = UDim2.new(0.5, 0, 1, -18)
		actionButton.Size = UDim2.new(0, 200, 0, 48)
		actionButton.TextSize = 18
		actionButton.Text = options.ActionLabel :: string
		actionButton.ZIndex = 4
		actionButton.Parent = card
		Theme.StyleActionButton(actionButton, Theme.Colors.Success)
		actionButton.MouseButton1Click:Connect(function()
			dismiss(overlay, card, backdrop)
			local onAction = options.OnAction
			if onAction then
				onAction()
			end
		end)
	end

	backdrop.MouseButton1Click:Connect(function()
		dismiss(overlay, card, backdrop)
	end)

	-- No ApplyResponsiveScale here: it wires permanent viewport listeners, and
	-- this card is rebuilt every Show - the fixed 400px card fits any screen.
	Theme.PopIn(card)
	spawnConfetti(overlay)
	Sfx.Play(options.Sound or "Unlock")

	task.delay(options.DurationSeconds or DEFAULT_DURATION, function()
		if generation == myGeneration then
			dismiss(overlay, card, backdrop)
		end
	end)
end

return UnlockFx
