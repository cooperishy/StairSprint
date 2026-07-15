--[[
	InventoryHud

	Presentation-only: the player's inventory - a centered modal (same shell
	as the shop: header, category tabs, scrolling list) showing only OWNED
	cosmetics, where equipping and unequipping happens. One item per category
	can be equipped; the equipped row is highlighted with a green stroke and
	an "EQUIPPED ✓" button (clicking it unequips - the server toggles).

	Rows exist for every shop item but only owned ones are visible, so a
	fresh purchase appears here the moment the data syncs. A friendly empty
	state points new players at the shop. Opened from the sidebar;
	InventoryController drives it; no remotes or game logic in here.

	Exception: the TROLL tab (Slap Hands) doubles as their shop. Unowned
	troll items stay VISIBLE in the "Buy" state - a gold price button for
	the coin-priced Basic hand, a green R$ button for the gamepass ones -
	and the controller decides what a click means. Items may also carry a
	SubText (stat line) that replaces the category in the sub-label.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

local RarityConfig = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Config"):WaitForChild("RarityConfig"))

local Theme = require(script.Parent:WaitForChild("Theme"))
local CosmeticCategories = require(script.Parent:WaitForChild("CosmeticCategories"))

local InventoryHud = {}

local ACCENT = Color3.fromRGB(178, 122, 255) -- matches the sidebar's Inventory button

type RowState = "Hidden" | "Owned" | "Equipped" | "Buy"

local screenGui: ScreenGui
local panel: Frame
local modal
local list: ScrollingFrame
local emptyLabel: TextLabel
local itemRows: { [string]: Frame } = {}
local rowCategories: { [string]: string } = {}
local rowStates: { [string]: RowState } = {}
local newPulses: { [string]: Tween } = {} -- active "NEW!" chip pulse per item id
local currentTab = "All"

local function refreshVisibility()
	local anyVisible = false
	for itemId, row in pairs(itemRows) do
		local state = rowStates[itemId]
		local visible
		if state == "Buy" then
			-- Purchasable-but-unowned rows show only on their own tab (the
			-- TROLL tab doubles as the Slap Hand shop); the "All" tab and
			-- its empty state stay owned-items-only.
			visible = rowCategories[itemId] == currentTab
		else
			local owned = state ~= nil and state ~= "Hidden"
			local inTab = currentTab == "All" or rowCategories[itemId] == currentTab
			visible = owned and inTab
		end
		row.Visible = visible
		if visible then
			anyVisible = true
		end
	end
	emptyLabel.Visible = not anyVisible
end

local function build()
	screenGui = Theme.CreateScreenGui("InventoryHud", Theme.DISPLAY_ORDER.Modal)

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.new(0.5, 0, 0.5, 0)
	panel.Size = UDim2.new(0, 640, 0, 530)
	panel.Visible = false
	panel.Parent = screenGui
	Theme.ApplyPanelStyle(panel)

	modal = Theme.MakeModal(panel)
	Theme.CreateHeader(panel, "🎒", "INVENTORY", ACCENT, modal.Close)

	local tabBar = Theme.CreateTabBar(panel, CosmeticCategories.TABS, ACCENT, function(tabId)
		currentTab = tabId
		refreshVisibility()
	end)
	tabBar.Bar.Position = UDim2.new(0, 14, 0, Theme.HEADER_HEIGHT + 10)
	tabBar.Bar.Size = UDim2.new(1, -28, 0, 34)

	list = Instance.new("ScrollingFrame")
	list.Name = "List"
	list.Position = UDim2.new(0, 14, 0, Theme.HEADER_HEIGHT + 54)
	list.Size = UDim2.new(1, -28, 1, -(Theme.HEADER_HEIGHT + 68))
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.ScrollBarImageColor3 = ACCENT
	list.CanvasSize = UDim2.new(0, 0, 0, 0)
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.Parent = panel

	local padding = Instance.new("UIPadding")
	padding.PaddingRight = UDim.new(0, 8)
	padding.Parent = list

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 9)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	emptyLabel = Instance.new("TextLabel")
	emptyLabel.Name = "EmptyState"
	emptyLabel.AnchorPoint = Vector2.new(0.5, 0.5)
	emptyLabel.Position = UDim2.new(0.5, 0, 0.55, 0)
	emptyLabel.Size = UDim2.new(0.8, 0, 0, 60)
	emptyLabel.BackgroundTransparency = 1
	emptyLabel.Font = Theme.Fonts.Body
	emptyLabel.TextSize = 17
	emptyLabel.TextColor3 = Theme.Colors.TextMuted
	emptyLabel.TextWrapped = true
	emptyLabel.Text = "Nothing here yet!\nOpen a 🎲 Lucky Roll and your drops will show up here."
	emptyLabel.Parent = panel

	Theme.ApplyResponsiveScale(panel)
end

function InventoryHud.Mount()
	if not screenGui then
		build()
	end
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

function InventoryHud.Toggle()
	if modal then
		modal.Toggle()
	end
end

function InventoryHud.SetItems(items: { any }, onAction: (any) -> ())
	for _, row in pairs(itemRows) do
		row:Destroy()
	end
	for _, pulse in pairs(newPulses) do
		pulse:Cancel()
	end
	itemRows = {}
	rowCategories = {}
	rowStates = {}
	newPulses = {}

	for i, item in ipairs(items) do
		local row = Instance.new("Frame")
		row.Name = item.Id
		row.LayoutOrder = i
		row.Size = UDim2.new(1, 0, 0, 64)
		row.BackgroundColor3 = Theme.Colors.PanelBackgroundLight
		row.BackgroundTransparency = 0.1
		row.BorderSizePixel = 0
		row.Visible = false -- shown once UpdateItemState marks it owned
		row.Parent = list

		local rowCorner = Instance.new("UICorner")
		rowCorner.CornerRadius = UDim.new(0, 12)
		rowCorner.Parent = row

		local rowGradient = Instance.new("UIGradient")
		rowGradient.Rotation = 90
		rowGradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(176, 178, 194))
		rowGradient.Parent = row

		-- Green stroke = currently equipped; toggled by UpdateItemState.
		local equippedStroke = Instance.new("UIStroke")
		equippedStroke.Name = "EquippedStroke"
		equippedStroke.Color = Theme.Colors.Success
		equippedStroke.Thickness = 2
		equippedStroke.Transparency = 1
		equippedStroke.Parent = row

		-- Rarity identity: a colored edge strip down the row's left side, so
		-- a Mythic drop is unmistakable even in a long list.
		local rarityInfo = RarityConfig.INFO[item.Rarity or "Common"] or RarityConfig.INFO.Common
		local rarityStrip = Instance.new("Frame")
		rarityStrip.Name = "RarityStrip"
		rarityStrip.Size = UDim2.new(0, 4, 1, 0)
		rarityStrip.BackgroundColor3 = rarityInfo.Color
		rarityStrip.BorderSizePixel = 0
		rarityStrip.Parent = row
		local stripCorner = Instance.new("UICorner")
		stripCorner.CornerRadius = UDim.new(1, 0)
		stripCorner.Parent = rarityStrip

		local iconWell = Instance.new("Frame")
		iconWell.AnchorPoint = Vector2.new(0, 0.5)
		iconWell.Position = UDim2.new(0, 10, 0.5, 0)
		iconWell.Size = UDim2.new(0, 44, 0, 44)
		iconWell.BackgroundColor3 = Theme.Colors.PanelDeep
		iconWell.BackgroundTransparency = 0.2
		iconWell.BorderSizePixel = 0
		iconWell.Parent = row

		local wellCorner = Instance.new("UICorner")
		wellCorner.CornerRadius = UDim.new(0, 10)
		wellCorner.Parent = iconWell

		local icon = Instance.new("TextLabel")
		icon.Size = UDim2.new(1, 0, 1, 0)
		icon.BackgroundTransparency = 1
		icon.TextSize = 24
		icon.Font = Theme.Fonts.Body
		icon.Text = CosmeticCategories.ICONS[item.Category] or "🛍️"
		icon.Parent = iconWell

		if item.Color or item.Rainbow then
			local swatch = Instance.new("Frame")
			swatch.AnchorPoint = Vector2.new(0.5, 1)
			swatch.Position = UDim2.new(0.5, 0, 1, -9)
			swatch.Size = UDim2.new(0, 30, 0, 4)
			swatch.BackgroundColor3 = item.Color or Color3.new(1, 1, 1)
			swatch.BorderSizePixel = 0
			swatch.Parent = icon
			local swatchCorner = Instance.new("UICorner")
			swatchCorner.CornerRadius = UDim.new(1, 0)
			swatchCorner.Parent = swatch
			if item.Rainbow then
				local rainbow = Instance.new("UIGradient")
				rainbow.Color = CosmeticCategories.RAINBOW
				rainbow.Parent = swatch
			end
		end

		local nameLabel = Instance.new("TextLabel")
		nameLabel.Position = UDim2.new(0, 62, 0, 10)
		nameLabel.Size = UDim2.new(1, -190, 0, 22)
		nameLabel.BackgroundTransparency = 1
		nameLabel.Font = Theme.Fonts.Body
		nameLabel.TextSize = 17
		nameLabel.TextColor3 = Theme.Colors.Text
		nameLabel.TextXAlignment = Enum.TextXAlignment.Left
		nameLabel.Text = item.Name
		nameLabel.Parent = row

		-- Sub-label: rarity (in its color) + category, via RichText so the
		-- rarity pops without another label.
		local categoryLabel = Instance.new("TextLabel")
		categoryLabel.Position = UDim2.new(0, 62, 0, 33)
		categoryLabel.Size = UDim2.new(1, -190, 0, 19)
		categoryLabel.BackgroundTransparency = 1
		categoryLabel.Font = Theme.Fonts.Regular
		categoryLabel.TextSize = 14 -- row sub-label standard
		categoryLabel.RichText = true
		categoryLabel.TextColor3 = Theme.Colors.TextMuted
		categoryLabel.TextXAlignment = Enum.TextXAlignment.Left
		categoryLabel.Text = ('<font color="#%s"><b>%s</b></font>  ·  %s'):format(
			rarityInfo.Color:ToHex(),
			rarityInfo.Label,
			item.SubText or item.Category
		)
		categoryLabel.Parent = row

		local button = Instance.new("TextButton")
		button.Name = "ActionButton"
		button.AnchorPoint = Vector2.new(1, 0.5)
		button.Position = UDim2.new(1, -12, 0.5, 0)
		button.Size = UDim2.new(0, 110, 0, 44)
		button.TextSize = 16
		button.Text = "EQUIP"
		button.Parent = row
		Theme.StyleActionButton(button, Theme.Colors.AccentBlue)

		button.MouseButton1Click:Connect(function()
			onAction(item)
		end)

		itemRows[item.Id] = row
		rowCategories[item.Id] = item.Category
		rowStates[item.Id] = "Hidden"
	end

	refreshVisibility()
end

-- state: "Hidden" (not owned - row invisible), "Owned" (EQUIP), "Equipped"
-- (EQUIPPED ✓; clicking unequips - the server toggles), or "Buy" (unowned
-- but PURCHASABLE - the row stays visible with a price button; buttonText
-- is the price label, e.g. "💰 2,000" or "R$  BUY").
function InventoryHud.UpdateItemState(itemId: string, state: RowState, buttonText: string?)
	local row = itemRows[itemId]
	if not row then
		return
	end
	rowStates[itemId] = state

	local button = row:FindFirstChild("ActionButton") :: TextButton?
	local stroke = row:FindFirstChild("EquippedStroke") :: UIStroke?
	if button then
		if state == "Equipped" then
			button.Text = "EQUIPPED ✓"
			button.BackgroundColor3 = Theme.Colors.Success
			button.TextColor3 = Color3.new(1, 1, 1)
			button.Font = Theme.Fonts.Body
		elseif state == "Buy" then
			button.Text = buttonText or "BUY"
			-- Gold price chip, dark-on-gold text (the game-wide accent rule).
			button.BackgroundColor3 = Theme.Colors.Accent
			button.TextColor3 = Theme.Colors.TextOnAccent
			button.Font = Theme.Fonts.BodyOnAccent
		else
			button.Text = "EQUIP"
			button.BackgroundColor3 = Theme.Colors.AccentBlue
			button.TextColor3 = Color3.new(1, 1, 1)
			button.Font = Theme.Fonts.Body
		end
	end
	if stroke then
		stroke.Transparency = if state == "Equipped" then 0 else 1
	end

	-- A freshly-unlocked item stops being "new" the moment it's equipped.
	if state == "Equipped" then
		InventoryHud.ClearNew(itemId)
	end

	refreshVisibility()
end

-- Pulsing gold "NEW!" chip on a just-unlocked item's row, so a fresh
-- purchase (or gamepass grant) is unmissable the next time the inventory
-- opens. Cleared by equipping the item (UpdateItemState) or ClearNew.
function InventoryHud.MarkNew(itemId: string)
	local row = itemRows[itemId]
	if not row or row:FindFirstChild("NewChip") then
		return
	end

	local chip = Instance.new("Frame")
	chip.Name = "NewChip"
	chip.AnchorPoint = Vector2.new(1, 0.5)
	chip.Position = UDim2.new(1, -132, 0.5, 0) -- just left of the action button
	chip.Size = UDim2.new(0, 52, 0, 22)
	chip.BackgroundColor3 = Theme.Colors.Accent
	chip.BorderSizePixel = 0
	chip.Parent = row

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(1, 0)
	corner.Parent = chip

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 1
	label.Font = Theme.Fonts.Body -- display font is titles/numbers >=18px only
	label.TextSize = 13
	label.TextColor3 = Theme.Colors.TextOnAccent
	label.Text = "NEW!"
	label.Parent = chip

	newPulses[itemId] = Theme.PulseForever(chip)
end

function InventoryHud.ClearNew(itemId: string)
	local row = itemRows[itemId]
	local chip = row and row:FindFirstChild("NewChip")
	if newPulses[itemId] then
		newPulses[itemId]:Cancel()
		newPulses[itemId] = nil
	end
	if chip then
		chip:Destroy()
	end
end

-- Whether any row still carries a NEW! chip (drives the sidebar badge).
function InventoryHud.HasNewItems(): boolean
	for _, row in pairs(itemRows) do
		if row:FindFirstChild("NewChip") then
			return true
		end
	end
	return false
end

return InventoryHud
