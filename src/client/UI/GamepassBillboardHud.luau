--[[
	GamepassBillboardHud

	Presentation-only: the lobby's interactive gamepass billboard - an
	in-world shop showing ONE product at a time with big ◀ ▶ arrows to
	cycle through the catalog. The SurfaceGui is built in PlayerGui and
	ADORNED to the physical Workspace.Lobby.GamepassBillboard part: that's
	what makes every player's view independent (a SurfaceGui parented to
	the part itself is shared world state - one player's browsing would
	flip the board for everyone) while clicks still work.

	GamepassBillboardController owns all behavior (the item catalog, live
	prices, ownership, purchase prompts, debounce); this module only
	renders the view table it's handed and reports clicks through the
	Mount handlers. Everything is built exactly ONCE - Render only writes
	Text/Image/Visible into the existing elements, so cycling can never
	stack duplicate UI or connections.

	The cycle transition is a CanvasGroup fade+slide; IsTransitioning()
	lets the controller ignore arrow mashing mid-animation.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local player = Players.LocalPlayer

local Theme = require(script.Parent:WaitForChild("Theme"))

local GamepassBillboardHud = {}

local PIXELS_PER_STUD = 45
local HEADER_HEIGHT = 64
local SLIDE_STUDS_PX = 40 -- how far the content slides during a cycle
local FADE_SECONDS = 0.12

local built = false
local surfaceGui: SurfaceGui
local canvas: CanvasGroup
local canvasBasePosition: UDim2
local itemImage: ImageButton
local nameLabel: TextLabel
local kindLabel: TextLabel
local priceLabel: TextLabel
local buyButton: TextButton
local pips: { Frame } = {}
local transitioning = false

-- Arrow glyphs are plain "<" / ">": guaranteed in every Roblox font. The
-- prettier ◀/▶ triangles are dingbats missing from the engine's fonts on
-- some clients - the same box-glyph trap Theme's header × already documents.
local function buildArrow(parent: Instance, glyph: string, anchorX: number, offsetX: number): TextButton
	local arrow = Instance.new("TextButton")
	arrow.Name = glyph == "<" and "ArrowLeft" or "ArrowRight"
	arrow.AnchorPoint = Vector2.new(anchorX, 0.5)
	arrow.Position = UDim2.new(anchorX, offsetX, 0.5, HEADER_HEIGHT / 2 - 14)
	arrow.Size = UDim2.new(0, 76, 0, 170)
	arrow.Text = glyph
	arrow.TextSize = 40
	arrow.Parent = parent
	Theme.StyleActionButton(arrow, Theme.Colors.PanelBackgroundLight)
	return arrow
end

local function build(part: BasePart, handlers: { OnCycle: (number) -> (), OnBuy: () -> () })
	surfaceGui = Instance.new("SurfaceGui")
	surfaceGui.Name = "GamepassBillboardGui"
	surfaceGui.Adornee = part
	surfaceGui.Face = Enum.NormalId.Front
	surfaceGui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	surfaceGui.PixelsPerStud = PIXELS_PER_STUD
	surfaceGui.LightInfluence = 0 -- readable regardless of lighting/events
	surfaceGui.ResetOnSpawn = false

	local panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.Size = UDim2.new(1, 0, 1, 0)
	panel.Parent = surfaceGui
	Theme.ApplyPanelStyle(panel)

	-- Header: title + accent underline, same identity language as the menus.
	local title = Instance.new("TextLabel")
	title.Name = "Title"
	title.Size = UDim2.new(1, 0, 0, HEADER_HEIGHT - 10)
	title.Position = UDim2.new(0, 0, 0, 8)
	title.BackgroundTransparency = 1
	title.Font = Theme.Fonts.Header
	title.TextSize = 36
	title.TextColor3 = Theme.Colors.Accent
	title.Text = "🛒 GAMEPASS SHOP"
	title.Parent = panel

	local underline = Instance.new("Frame")
	underline.Name = "Underline"
	underline.AnchorPoint = Vector2.new(0.5, 0)
	underline.Position = UDim2.new(0.5, 0, 0, HEADER_HEIGHT)
	underline.Size = UDim2.new(0.55, 0, 0, 3)
	underline.BackgroundColor3 = Theme.Colors.AccentFill -- was gold: yellow fills are banned (gold survives as text only)
	underline.BorderSizePixel = 0
	underline.Parent = panel

	local arrowLeft = buildArrow(panel, "<", 0, 14)
	local arrowRight = buildArrow(panel, ">", 1, -14)

	-- Everything that changes per item lives in one CanvasGroup so the
	-- cycle transition is a single fade+slide.
	canvas = Instance.new("CanvasGroup")
	canvas.Name = "ItemDisplay"
	canvas.AnchorPoint = Vector2.new(0.5, 0)
	canvasBasePosition = UDim2.new(0.5, 0, 0, HEADER_HEIGHT + 10)
	canvas.Position = canvasBasePosition
	canvas.Size = UDim2.new(1, -200, 1, -(HEADER_HEIGHT + 48))
	canvas.BackgroundTransparency = 1
	canvas.Parent = panel

	-- The product display itself is clickable (same action as BUY).
	itemImage = Instance.new("ImageButton")
	itemImage.Name = "ItemImage"
	itemImage.AnchorPoint = Vector2.new(0.5, 0)
	itemImage.Position = UDim2.new(0.5, 0, 0, 4)
	itemImage.Size = UDim2.new(0, 180, 0, 180)
	itemImage.BackgroundColor3 = Theme.Colors.PanelDeep
	itemImage.BackgroundTransparency = 0.15
	itemImage.BorderSizePixel = 0
	itemImage.AutoButtonColor = false
	itemImage.ScaleType = Enum.ScaleType.Fit
	itemImage.Parent = canvas

	local imageCorner = Instance.new("UICorner")
	imageCorner.CornerRadius = UDim.new(0, 16)
	imageCorner.Parent = itemImage

	local imageStroke = Instance.new("UIStroke")
	imageStroke.Color = Theme.Colors.Accent
	imageStroke.Thickness = 2
	imageStroke.Transparency = 0.45
	imageStroke.Parent = itemImage

	Theme.AnimateButtonHover(itemImage)

	nameLabel = Instance.new("TextLabel")
	nameLabel.Name = "ItemName"
	nameLabel.Position = UDim2.new(0, 0, 0, 192)
	nameLabel.Size = UDim2.new(1, 0, 0, 34)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Theme.Fonts.Header
	nameLabel.TextSize = 30
	nameLabel.TextColor3 = Theme.Colors.Text
	nameLabel.Text = ""
	nameLabel.Parent = canvas

	kindLabel = Instance.new("TextLabel")
	kindLabel.Name = "ItemKind"
	kindLabel.Position = UDim2.new(0, 0, 0, 226)
	kindLabel.Size = UDim2.new(1, 0, 0, 18)
	kindLabel.BackgroundTransparency = 1
	kindLabel.Font = Theme.Fonts.Regular
	kindLabel.TextSize = 14
	kindLabel.TextColor3 = Theme.Colors.TextMuted
	kindLabel.Text = ""
	kindLabel.Parent = canvas

	priceLabel = Instance.new("TextLabel")
	priceLabel.Name = "Price"
	priceLabel.Position = UDim2.new(0, 0, 0, 250)
	priceLabel.Size = UDim2.new(1, 0, 0, 30)
	priceLabel.BackgroundTransparency = 1
	priceLabel.Font = Theme.Fonts.Header
	priceLabel.TextSize = 26
	priceLabel.TextColor3 = Theme.Colors.Accent
	priceLabel.Text = ""
	priceLabel.Parent = canvas

	buyButton = Instance.new("TextButton")
	buyButton.Name = "BuyButton"
	buyButton.AnchorPoint = Vector2.new(0.5, 0)
	buyButton.Position = UDim2.new(0.5, 0, 0, 290)
	buyButton.Size = UDim2.new(0, 230, 0, 56)
	buyButton.Text = "BUY"
	buyButton.TextSize = 24
	buyButton.Parent = canvas
	Theme.StyleActionButton(buyButton, Theme.Colors.Success)

	-- Catalog position pips along the bottom edge.
	local pipsRow = Instance.new("Frame")
	pipsRow.Name = "Pips"
	pipsRow.AnchorPoint = Vector2.new(0.5, 1)
	pipsRow.Position = UDim2.new(0.5, 0, 1, -10)
	pipsRow.Size = UDim2.new(0, 0, 0, 12)
	pipsRow.AutomaticSize = Enum.AutomaticSize.X
	pipsRow.BackgroundTransparency = 1
	pipsRow.Parent = panel

	local pipsLayout = Instance.new("UIListLayout")
	pipsLayout.FillDirection = Enum.FillDirection.Horizontal
	pipsLayout.VerticalAlignment = Enum.VerticalAlignment.Center
	pipsLayout.Padding = UDim.new(0, 8)
	pipsLayout.Parent = pipsRow

	-- One connection per button, made exactly once here - cycling never
	-- reconnects anything.
	arrowLeft.MouseButton1Click:Connect(function()
		handlers.OnCycle(-1)
	end)
	arrowRight.MouseButton1Click:Connect(function()
		handlers.OnCycle(1)
	end)
	buyButton.MouseButton1Click:Connect(handlers.OnBuy)
	itemImage.MouseButton1Click:Connect(handlers.OnBuy)

	surfaceGui.Parent = player:WaitForChild("PlayerGui")

	return pipsRow
end

-- One-time build. itemCount sizes the pip row; duplicate Mount calls are
-- ignored (duplicate-UI guard).
function GamepassBillboardHud.Mount(part: BasePart, itemCount: number, handlers: { OnCycle: (number) -> (), OnBuy: () -> () })
	if built then
		return
	end
	built = true

	local pipsRow = build(part, handlers)
	for _ = 1, itemCount do
		local pip = Instance.new("Frame")
		pip.Size = UDim2.new(0, 10, 0, 10)
		pip.BackgroundColor3 = Theme.Colors.TextMuted
		pip.BackgroundTransparency = 0.5
		pip.BorderSizePixel = 0
		pip.Parent = pipsRow
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(1, 0)
		corner.Parent = pip
		table.insert(pips, pip)
	end
end

function GamepassBillboardHud.IsTransitioning(): boolean
	return transitioning
end

export type View = {
	Name: string,
	ImageId: number,
	KindText: string,
	PriceText: string,
	Owned: boolean,
	Index: number,
}

local function applyView(view: View)
	itemImage.Image = ("rbxassetid://%d"):format(view.ImageId)
	nameLabel.Text = view.Name
	kindLabel.Text = view.KindText
	if view.Owned then
		priceLabel.Text = "✓ OWNED"
		priceLabel.TextColor3 = Theme.Colors.Success
		buyButton.Visible = false
	else
		priceLabel.Text = view.PriceText
		priceLabel.TextColor3 = Theme.Colors.Accent
		buyButton.Visible = true
	end
	for i, pip in ipairs(pips) do
		local selected = i == view.Index
		pip.BackgroundColor3 = if selected then Theme.Colors.AccentFill else Theme.Colors.TextMuted
		pip.BackgroundTransparency = if selected then 0 else 0.5
	end
end

-- Renders a view. With a direction (+1 = right arrow, -1 = left) the swap
-- runs as a short fade+slide; without one (price/ownership arriving async)
-- the content updates in place.
function GamepassBillboardHud.Render(view: View, direction: number?)
	if not built then
		return
	end
	if not direction then
		applyView(view)
		return
	end
	if transitioning then
		return
	end
	transitioning = true

	local slide = UDim2.new(0, SLIDE_STUDS_PX * direction, 0, 0)
	local fadeOut = TweenService:Create(canvas, TweenInfo.new(FADE_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
		GroupTransparency = 1,
		Position = canvasBasePosition - slide,
	})
	fadeOut.Completed:Once(function()
		applyView(view)
		canvas.Position = canvasBasePosition + slide
		local fadeIn = TweenService:Create(canvas, TweenInfo.new(FADE_SECONDS * 1.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			GroupTransparency = 0,
			Position = canvasBasePosition,
		})
		fadeIn.Completed:Once(function()
			transitioning = false
		end)
		fadeIn:Play()
	end)
	fadeOut:Play()
end

return GamepassBillboardHud
