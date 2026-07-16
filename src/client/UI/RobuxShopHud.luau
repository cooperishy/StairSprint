--[[
	RobuxShopHud

	Presentation-only: the Robux shop - a large centered modal (dimmed
	backdrop, standard header bar), green-accented so it's unmistakably
	"this one costs real Robux" next to the gold coin shop. Opened from the
	sidebar currency card's "+" button. RobuxShopController drives it and
	supplies click handlers; this module owns no purchase logic.

	Layout is a sectioned CARD GRID (2 columns):
	  POPULAR    - Featured gamepasses, gold breathing highlight
	  GAMEPASSES - the rest of the passes (badge: PERMANENT)
	  COIN PACKS - instant coin products (badge: INSTANT, vector coin icon)
	  BOOSTS     - temporary products (badge: TEMPORARY)
	Every card: product image (rbxassetid://ImageId - an IMAGE id, never a
	gamepass/product id) or an icon fallback, name, one-line blurb, and a
	big green price button. Cards grow slightly on hover (own UIScale - the
	buy button's press feel is Theme.AnimateButtonHover's separate UIScale);
	featured cards breathe a gold stroke. All loops are cancelled via the
	Destroying of what they animate, so rebuilds can't leak tweens.

	SetGamepasses/SetProducts rebuild the grids; SetPriceText updates one
	card's price button in place when the async GetProductInfo fetch lands.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local player = Players.LocalPlayer

local Theme = require(script.Parent:WaitForChild("Theme"))

local RobuxShopHud = {}

local CARD_WIDTH = 288
local CARD_HEIGHT = 230

local screenGui: ScreenGui
local panel: Frame
local modal
local priceButtons: { [string]: TextButton } = {}

-- Section registry: Id -> { Header = Frame, Grid = Frame }. Headers hide
-- when their grid is empty (e.g. nothing is Featured).
local sections: { [string]: { Header: Frame, Grid: Frame } } = {}

local BADGE_COLORS: { [string]: Color3 } = {
	PERMANENT = Theme.Colors.Success,
	INSTANT = Theme.Colors.AccentFill, -- was gold: yellow fills are banned + dark-on-gold was unreadable
	TEMPORARY = Theme.Colors.AccentBlue,
}

-- A looping tween that dies with its instance (same invariant as the
-- server's cosmetic tweens: an infinite tween on a destroyed target keeps
-- simulating forever, and Set* rebuilds destroy cards).
local function startLoopedTween(host: Instance, target: Instance, info: TweenInfo, props: { [string]: any })
	local tween = TweenService:Create(target, info, props)
	host.Destroying:Connect(function()
		tween:Cancel()
	end)
	tween:Play()
end

-- Subtle whole-card grow on hover. Uses the card's own UIScale - the buy
-- button inside has its own from AnimateButtonHover, so the two never fight.
local function addCardHover(card: Frame)
	local scale = Instance.new("UIScale")
	scale.Name = "HoverScale"
	scale.Parent = card

	card.MouseEnter:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1.02 }):Play()
	end)
	card.MouseLeave:Connect(function()
		TweenService:Create(scale, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 }):Play()
	end)
end

local function buildCard(parent: Instance, order: number, item: { [string]: any })
	local card = Instance.new("Frame")
	card.Name = item.Id
	card.LayoutOrder = order
	card.Size = UDim2.new(0, CARD_WIDTH, 0, CARD_HEIGHT)
	card.BackgroundColor3 = Theme.Colors.PanelBackgroundLight
	card.BackgroundTransparency = 0.08
	card.BorderSizePixel = 0
	card.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 14)
	corner.Parent = card

	local bodyGradient = Instance.new("UIGradient")
	bodyGradient.Rotation = 90
	bodyGradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(172, 174, 192))
	bodyGradient.Parent = card

	-- Featured cards: gold breathing rim. Everyone else: quiet rim light.
	local stroke = Instance.new("UIStroke")
	if item.Featured then
		stroke.Color = Theme.Colors.Gold
		stroke.Thickness = 2.5
		stroke.Transparency = 0.2
		startLoopedTween(card, stroke, TweenInfo.new(1.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
			Transparency = 0.6,
		})
	else
		stroke.Color = Theme.Colors.Stroke
		stroke.Thickness = 1.5
		stroke.Transparency = 0.72
	end
	stroke.Parent = card

	-- Image well: deep inset square holding the product art.
	local well = Instance.new("Frame")
	well.Name = "ImageWell"
	well.AnchorPoint = Vector2.new(0.5, 0)
	well.Position = UDim2.new(0.5, 0, 0, 14)
	well.Size = UDim2.new(0, 92, 0, 92)
	well.BackgroundColor3 = Theme.Colors.PanelDeep
	well.BackgroundTransparency = 0.15
	well.BorderSizePixel = 0
	well.Parent = card

	local wellCorner = Instance.new("UICorner")
	wellCorner.CornerRadius = UDim.new(0, 14)
	wellCorner.Parent = well

	if item.ImageId then
		-- ImageId is an IMAGE asset id - the purchase ids never come near
		-- this code path (OnAction owns those).
		local image = Instance.new("ImageLabel")
		image.Size = UDim2.new(1, -8, 1, -8)
		image.AnchorPoint = Vector2.new(0.5, 0.5)
		image.Position = UDim2.new(0.5, 0, 0.5, 0)
		image.BackgroundTransparency = 1
		image.ScaleType = Enum.ScaleType.Fit
		image.Image = ("rbxassetid://%d"):format(item.ImageId)
		image.Parent = well
	elseif item.Icon == "Coin" then
		local coin = Theme.CreateCoinIcon(60)
		coin.AnchorPoint = Vector2.new(0.5, 0.5)
		coin.Position = UDim2.new(0.5, 0, 0.5, 0)
		coin.Parent = well
	else
		local icon = Instance.new("TextLabel")
		icon.Size = UDim2.new(1, 0, 1, 0)
		icon.BackgroundTransparency = 1
		icon.Font = Theme.Fonts.Body
		icon.TextSize = 44
		icon.Text = item.Icon or "💎"
		icon.Parent = well
	end

	-- Permanent vs consumable must be readable at a glance: the badge chip.
	if item.Badge then
		local badgeColor = BADGE_COLORS[item.Badge] or Theme.Colors.AccentBlue
		local badge = Instance.new("TextLabel")
		badge.Name = "Badge"
		badge.Position = UDim2.new(0, 8, 0, 8)
		badge.Size = UDim2.new(0, 0, 0, 18)
		badge.AutomaticSize = Enum.AutomaticSize.X
		badge.BackgroundColor3 = badgeColor
		badge.BorderSizePixel = 0
		badge.Font = Theme.Fonts.Body
		badge.TextSize = 10
		badge.TextColor3 = Color3.new(1, 1, 1)
		badge.Text = item.Badge
		badge.Parent = card

		local badgePadding = Instance.new("UIPadding")
		badgePadding.PaddingLeft = UDim.new(0, 7)
		badgePadding.PaddingRight = UDim.new(0, 7)
		badgePadding.Parent = badge

		local badgeCorner = Instance.new("UICorner")
		badgeCorner.CornerRadius = UDim.new(1, 0)
		badgeCorner.Parent = badge
	end

	local name = Instance.new("TextLabel")
	name.Name = "ItemName"
	name.Position = UDim2.new(0, 10, 0, 110)
	name.Size = UDim2.new(1, -20, 0, 20)
	name.BackgroundTransparency = 1
	name.Font = Theme.Fonts.Body
	name.TextSize = 16
	name.TextColor3 = Theme.Colors.Text
	name.TextTruncate = Enum.TextTruncate.AtEnd
	name.Text = item.Name
	name.Parent = card

	local description = Instance.new("TextLabel")
	description.Name = "Description"
	description.Position = UDim2.new(0, 12, 0, 132)
	description.Size = UDim2.new(1, -24, 0, 40)
	description.BackgroundTransparency = 1
	description.Font = Theme.Fonts.Regular
	description.TextSize = 12
	description.TextColor3 = Theme.Colors.TextMuted
	description.TextWrapped = true
	description.TextTruncate = Enum.TextTruncate.AtEnd
	description.TextYAlignment = Enum.TextYAlignment.Top
	description.Text = item.Description or ""
	description.Parent = card

	local button = Instance.new("TextButton")
	button.Name = "BuyButton"
	button.AnchorPoint = Vector2.new(0.5, 1)
	button.Position = UDim2.new(0.5, 0, 1, -10)
	button.Size = UDim2.new(1, -24, 0, 38)
	button.TextSize = 16
	button.Text = item.PriceText
	button.Parent = card
	Theme.StyleActionButton(button, Theme.Colors.Success)

	button.MouseButton1Click:Connect(item.OnAction)
	-- Keyed by config Id, not display Name - two products may legitimately
	-- share a name, and names get reworded.
	priceButtons[item.Id] = button

	addCardHover(card)
end

local function buildSection(parent: Instance, order: number, id: string, label: string, accent: Color3)
	local header = Instance.new("Frame")
	header.Name = id .. "Header"
	header.LayoutOrder = order
	header.Size = UDim2.new(1, 0, 0, 26)
	header.BackgroundTransparency = 1
	header.Parent = parent

	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0, 0.5)
	dot.Position = UDim2.new(0, 2, 0.5, 0)
	dot.Size = UDim2.new(0, 8, 0, 8)
	dot.BackgroundColor3 = accent
	dot.BorderSizePixel = 0
	dot.Parent = header

	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(1, 0)
	dotCorner.Parent = dot

	local text = Instance.new("TextLabel")
	text.Position = UDim2.new(0, 18, 0, 0)
	text.Size = UDim2.new(0, 0, 1, 0)
	text.AutomaticSize = Enum.AutomaticSize.X
	text.BackgroundTransparency = 1
	text.Font = Theme.Fonts.Body
	text.TextSize = 15
	text.TextColor3 = accent
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.Text = label
	text.Parent = header

	-- Thin accent rule filling the rest of the header line.
	local rule = Instance.new("Frame")
	rule.AnchorPoint = Vector2.new(1, 0.5)
	rule.Position = UDim2.new(1, -2, 0.5, 0)
	rule.Size = UDim2.new(1, -140, 0, 1)
	rule.BackgroundColor3 = accent
	rule.BackgroundTransparency = 0.75
	rule.BorderSizePixel = 0
	rule.Parent = header

	local grid = Instance.new("Frame")
	grid.Name = id .. "Grid"
	grid.LayoutOrder = order + 1
	grid.BackgroundTransparency = 1
	grid.Size = UDim2.new(1, 0, 0, 0)
	grid.AutomaticSize = Enum.AutomaticSize.Y
	grid.Parent = parent

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.new(0, CARD_WIDTH, 0, CARD_HEIGHT)
	gridLayout.CellPadding = UDim2.new(0, 10, 0, 10)
	gridLayout.HorizontalAlignment = Enum.HorizontalAlignment.Center
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = grid

	sections[id] = { Header = header, Grid = grid }
end

-- Clears a grid and refills it; the section header hides when it ends up
-- empty. Cards are destroyed and rebuilt, never duplicated.
local function fillSection(id: string, items: { any })
	local section = sections[id]
	for _, child in ipairs(section.Grid:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	for i, item in ipairs(items) do
		buildCard(section.Grid, i, item)
	end
	local hasItems = #items > 0
	section.Header.Visible = hasItems
	section.Grid.Visible = hasItems
end

local function build()
	screenGui = Theme.CreateScreenGui("RobuxShopHud", Theme.DISPLAY_ORDER.Modal)

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.new(0.5, 0, 0.5, 0)
	panel.Size = UDim2.new(0, 640, 0, 540)
	panel.Visible = false
	panel.Parent = screenGui
	Theme.ApplyPanelStyle(panel)

	modal = Theme.MakeModal(panel)
	Theme.CreateHeader(panel, "💎", "ROBUX SHOP", Theme.Colors.Success, modal.Close)

	local subHeader = Instance.new("TextLabel")
	subHeader.Position = UDim2.new(0, 14, 0, Theme.HEADER_HEIGHT + 6)
	subHeader.Size = UDim2.new(1, -28, 0, 18)
	subHeader.BackgroundTransparency = 1
	subHeader.Font = Theme.Fonts.Regular
	subHeader.TextSize = 13
	subHeader.TextColor3 = Theme.Colors.TextMuted
	subHeader.TextXAlignment = Enum.TextXAlignment.Left
	subHeader.Text = "Everything below costs real Robux"
	subHeader.Parent = panel

	local scrolling = Instance.new("ScrollingFrame")
	scrolling.Name = "Scrolling"
	scrolling.Position = UDim2.new(0, 14, 0, Theme.HEADER_HEIGHT + 30)
	scrolling.Size = UDim2.new(1, -28, 1, -(Theme.HEADER_HEIGHT + 44))
	scrolling.BackgroundTransparency = 1
	scrolling.BorderSizePixel = 0
	scrolling.ScrollBarThickness = 6
	scrolling.ScrollBarImageColor3 = Theme.Colors.Success
	scrolling.CanvasSize = UDim2.new(0, 0, 0, 0)
	scrolling.AutomaticCanvasSize = Enum.AutomaticSize.Y
	scrolling.Parent = panel

	local padding = Instance.new("UIPadding")
	padding.PaddingRight = UDim.new(0, 8)
	padding.PaddingBottom = UDim.new(0, 10)
	padding.Parent = scrolling

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scrolling

	-- Section order = merchandising order: the showcase first, then the
	-- catalog, then currency, then consumables.
	buildSection(scrolling, 1, "Popular", "🔥 POPULAR", Theme.Colors.Gold)
	buildSection(scrolling, 3, "Gamepasses", "GAMEPASSES", Theme.Colors.Success)
	buildSection(scrolling, 5, "Coins", "COIN PACKS", Theme.Colors.Accent)
	buildSection(scrolling, 7, "Boosts", "BOOSTS", Theme.Colors.AccentBlue)

	Theme.ApplyResponsiveScale(panel)
end

function RobuxShopHud.Mount()
	if not screenGui then
		build()
	end
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

function RobuxShopHud.Toggle()
	if modal then
		modal.Toggle()
	end
end

-- Featured passes go to the POPULAR showcase; the rest to GAMEPASSES.
function RobuxShopHud.SetGamepasses(items: { any })
	local featured = {}
	local rest = {}
	for _, item in ipairs(items) do
		table.insert(if item.Featured then featured else rest, item)
	end
	fillSection("Popular", featured)
	fillSection("Gamepasses", rest)
end

-- Products split by the Section tag the controller derives from Kind.
function RobuxShopHud.SetProducts(items: { any })
	local coins = {}
	local boosts = {}
	for _, item in ipairs(items) do
		table.insert(if item.Section == "Boosts" then boosts else coins, item)
	end
	fillSection("Coins", coins)
	fillSection("Boosts", boosts)
end

-- Updates one card's price button in place, by config Id - prices arrive
-- asynchronously (RobuxShopController fetches them from MarketplaceService
-- in the background after the cards are built).
function RobuxShopHud.SetPriceText(itemId: string, priceText: string)
	local button = priceButtons[itemId]
	if button then
		button.Text = priceText
	end
end

return RobuxShopHud
