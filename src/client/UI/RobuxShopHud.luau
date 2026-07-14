--[[
	RobuxShopHud

	Presentation-only: the Robux shop - a large centered modal (dimmed
	backdrop, standard header bar) listing Gamepasses and Developer
	Products, green-accented so it's unmistakably "this one costs real
	Robux" next to the gold coin shop. Opened from the sidebar currency
	card's "+" button (coin packs are the headline product).
	RobuxShopController drives it and supplies click handlers; this module
	owns no purchase logic.
]]

local Players = game:GetService("Players")
local player = Players.LocalPlayer

local Theme = require(script.Parent:WaitForChild("Theme"))

local RobuxShopHud = {}

local screenGui: ScreenGui
local panel: Frame
local modal
local gamepassList: Frame
local productList: Frame
local priceButtons: { [string]: TextButton } = {}

local function buildRow(parent: Instance, order: number, item: { Id: string, Name: string, Description: string?, PriceText: string, OnAction: () -> () })
	-- Rows with a Description (gamepasses explain exactly what they include)
	-- are taller: name on top, wrapped description underneath.
	local hasDescription = item.Description ~= nil

	local row = Instance.new("Frame")
	row.LayoutOrder = order
	row.Size = UDim2.new(1, 0, 0, if hasDescription then 84 else 64)
	row.BackgroundColor3 = Theme.Colors.PanelBackgroundLight
	row.BackgroundTransparency = 0.1
	row.BorderSizePixel = 0
	row.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = row

	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(176, 178, 194))
	gradient.Parent = row

	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 14)
	padding.Parent = row

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, -150, if hasDescription then 0 else 1, if hasDescription then 24 else 0)
	label.Position = UDim2.new(0, 0, 0, if hasDescription then 8 else 0)
	label.BackgroundTransparency = 1
	label.Font = Theme.Fonts.Body
	label.TextSize = 17 -- row title standard (matches shop/inventory rows)
	label.TextColor3 = Theme.Colors.Text
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextWrapped = true
	label.Text = item.Name
	label.Parent = row

	if hasDescription then
		local description = Instance.new("TextLabel")
		description.Position = UDim2.new(0, 0, 0, 32)
		description.Size = UDim2.new(1, -150, 1, -38)
		description.BackgroundTransparency = 1
		description.Font = Theme.Fonts.Regular
		description.TextSize = 14 -- row sub-label standard
		description.TextColor3 = Theme.Colors.TextMuted
		description.TextXAlignment = Enum.TextXAlignment.Left
		description.TextYAlignment = Enum.TextYAlignment.Top
		description.TextWrapped = true
		description.Text = item.Description :: string
		description.Parent = row
	end

	local button = Instance.new("TextButton")
	button.AnchorPoint = Vector2.new(1, 0.5)
	button.Position = UDim2.new(1, -12, 0.5, 0)
	button.Size = UDim2.new(0, 110, 0, 44)
	button.TextSize = 16
	button.Text = item.PriceText
	button.Parent = row
	Theme.StyleActionButton(button, Theme.Colors.Success)

	button.MouseButton1Click:Connect(item.OnAction)
	-- Keyed by config Id, not display Name - two products may legitimately
	-- share a name (e.g. multiple coin packs), and names get reworded.
	priceButtons[item.Id] = button
end

local function buildSectionHeader(parent: Instance, order: number, text: string)
	local header = Instance.new("Frame")
	header.LayoutOrder = order
	header.Size = UDim2.new(1, 0, 0, 24)
	header.BackgroundTransparency = 1
	header.Parent = parent

	local dot = Instance.new("Frame")
	dot.AnchorPoint = Vector2.new(0, 0.5)
	dot.Position = UDim2.new(0, 2, 0.5, 0)
	dot.Size = UDim2.new(0, 8, 0, 8)
	dot.BackgroundColor3 = Theme.Colors.Success
	dot.BorderSizePixel = 0
	dot.Parent = header

	local dotCorner = Instance.new("UICorner")
	dotCorner.CornerRadius = UDim.new(1, 0)
	dotCorner.Parent = dot

	local label = Instance.new("TextLabel")
	label.Position = UDim2.new(0, 18, 0, 0)
	label.Size = UDim2.new(1, -18, 1, 0)
	label.BackgroundTransparency = 1
	label.Font = Theme.Fonts.Body
	label.TextSize = 15
	label.TextColor3 = Theme.Colors.TextMuted
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = text
	label.Parent = header
end

local function build()
	screenGui = Theme.CreateScreenGui("RobuxShopHud", Theme.DISPLAY_ORDER.Modal)

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.new(0.5, 0, 0.5, 0)
	panel.Size = UDim2.new(0, 560, 0, 500)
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
	padding.Parent = scrolling

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 10)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = scrolling

	buildSectionHeader(scrolling, 1, "GAMEPASSES")

	gamepassList = Instance.new("Frame")
	gamepassList.Name = "GamepassList"
	gamepassList.LayoutOrder = 2
	gamepassList.BackgroundTransparency = 1
	gamepassList.Size = UDim2.new(1, 0, 0, 0)
	gamepassList.AutomaticSize = Enum.AutomaticSize.Y
	gamepassList.Parent = scrolling

	local gamepassLayout = Instance.new("UIListLayout")
	gamepassLayout.Padding = UDim.new(0, 9) -- row-list padding standard (matches shop/inventory)
	gamepassLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gamepassLayout.Parent = gamepassList

	buildSectionHeader(scrolling, 3, "PRODUCTS")

	productList = Instance.new("Frame")
	productList.Name = "ProductList"
	productList.LayoutOrder = 4
	productList.BackgroundTransparency = 1
	productList.Size = UDim2.new(1, 0, 0, 0)
	productList.AutomaticSize = Enum.AutomaticSize.Y
	productList.Parent = scrolling

	local productLayout = Instance.new("UIListLayout")
	productLayout.Padding = UDim.new(0, 9) -- row-list padding standard (matches shop/inventory)
	productLayout.SortOrder = Enum.SortOrder.LayoutOrder
	productLayout.Parent = productList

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

function RobuxShopHud.SetGamepasses(items: { any })
	for _, child in ipairs(gamepassList:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	for i, item in ipairs(items) do
		buildRow(gamepassList, i, item)
	end
end

function RobuxShopHud.SetProducts(items: { any })
	for _, child in ipairs(productList:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	for i, item in ipairs(items) do
		buildRow(productList, i, item)
	end
end

-- Updates one row's price button in place, by config Id - prices arrive
-- asynchronously (RobuxShopController fetches them from MarketplaceService
-- in the background after the rows are built).
function RobuxShopHud.SetPriceText(itemId: string, priceText: string)
	local button = priceButtons[itemId]
	if button then
		button.Text = priceText
	end
end

return RobuxShopHud
