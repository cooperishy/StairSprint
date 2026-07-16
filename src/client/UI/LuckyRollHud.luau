--[[
	LuckyRollHud

	Presentation-only: the Lucky Roll menu - THE way players get cosmetics.
	A centered modal in the standard shell (header, category tabs) where each
	category page shows:

	  - three roll cards (Basic / Lucky / Premium) with price, tagline, and
	    the full odds sheet per rarity (colored by RarityConfig)
	  - the category's collection list (every rollable item, rarity-colored,
	    with owned checkmarks and an X/Y counter) so progression is visible

	and the roll ANIMATION: a case-opening reel that sweeps a strip of item
	cards under a center marker with a long easing decelerate, per-card tick
	sounds that naturally slow with it, a settle bounce, a rarity-colored
	glow flood on the winning card (plus a white flash for Mythic), then
	hands off to the controller's reveal (UnlockFx). The reel is genuinely
	suspenseful BUT the outcome is already decided by the server - this whole
	module only renders it.

	LuckyRollController drives everything: it supplies the onRoll callback
	(Mount), pushes owned/credit state (SetOwned/SetRollCredits), and calls
	PlayRollAnimation(result, onRevealed) once the server answers. No remotes
	or game logic in here.
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("ShopConfig"))
local RarityConfig = require(Shared:WaitForChild("Config"):WaitForChild("RarityConfig"))
local LuckyRollConfig = require(Shared:WaitForChild("Config"):WaitForChild("LuckyRollConfig"))

local Theme = require(script.Parent:WaitForChild("Theme"))
local Sfx = require(script.Parent:WaitForChild("Sfx"))
local CosmeticCategories = require(script.Parent:WaitForChild("CosmeticCategories"))

local LuckyRollHud = {}

local ACCENT = Theme.Colors.AccentFill -- fuchsia: gold FILLS are banned (unreadable dark-on-gold + "no yellow backgrounds" request); gold survives only as text highlights

-- Reel geometry
local CARD_WIDTH = 106
local CARD_GAP = 10
local CARD_STRIDE = CARD_WIDTH + CARD_GAP
local REEL_LENGTH = 36 -- cards on the strip
local RESULT_INDEX = 30 -- where the winning card sits (room to decelerate into it)
local SPIN_SECONDS = 3.3
local SETTLE_SECONDS = 0.45

-- Alignment verification hook (temporary): logs the awarded item vs the card
-- the needle actually stopped over after the settle. Flip on while testing
-- reel alignment in Studio; keep off in production.
local DEBUG_REEL_ALIGNMENT = false

-- Category tabs = the shared cosmetic tabs minus "All" (each category is
-- its own roll menu with its own pool) and minus non-rollable categories
-- (the Troll tab's Slap Hands are bought, never rolled).
local ROLL_TABS = {}
for _, tab in ipairs(CosmeticCategories.TABS) do
	if tab.Id ~= "All" and tab.Rollable ~= false then
		table.insert(ROLL_TABS, tab)
	end
end

local screenGui: ScreenGui
local panel: Frame
local modal
local currentCategory = ROLL_TABS[1].Id
local rolling = false

local onRoll: (rollTypeId: string, category: string) -> () = function() end
local ownedSet: { [string]: boolean } = {}
local rollCredits = 0

local rollButtons: { [string]: TextButton } = {}
local collectionLabel: TextLabel
local collectionList: ScrollingFrame

-- // Small helpers

local function rarityInfo(rarity: string?)
	return RarityConfig.INFO[rarity or "Common"] or RarityConfig.INFO.Common
end

local function rollableItems(category: string): { any }
	local items = {}
	for _, item in ipairs(ShopConfig.ITEMS) do
		if item.Category == category and not item.ExclusiveToPass and item.Rarity ~= "Exclusive" then
			table.insert(items, item)
		end
	end
	-- Rarity-ordered (low -> high) so the collection reads as a ladder.
	local rank = {}
	for i, rarity in ipairs(RarityConfig.ORDER) do
		rank[rarity] = i
	end
	table.sort(items, function(a, b)
		local ra, rb = rank[a.Rarity or "Common"] or 1, rank[b.Rarity or "Common"] or 1
		if ra ~= rb then
			return ra < rb
		end
		return a.Name < b.Name
	end)
	return items
end

local function findItem(itemId: string)
	for _, item in ipairs(ShopConfig.ITEMS) do
		if item.Id == itemId then
			return item
		end
	end
	return nil
end

-- "62%", "9.5%", "0.5%" - the config's weights are written to sum to 100.
local function percentText(weight: number): string
	return ("%g%%"):format(weight)
end

local function updateRollButtons()
	for _, rollType in ipairs(LuckyRollConfig.ROLL_TYPES) do
		local button = rollButtons[rollType.Id]
		if button then
			if rollType.CostCoins then
				button.Text = ("ROLL  💰 %d"):format(rollType.CostCoins) -- 💰 not 🪙: the coin emoji doesn't render on Roblox
			elseif rollCredits > 0 then
				button.Text = ("USE CREDIT (%d)"):format(rollCredits)
			else
				button.Text = "ROLL  R$"
			end
		end
	end
end

-- // Roll cards (one per roll type, shared across categories - the odds
-- // don't change per category, only the pool does)

local ROLL_CARD_COLORS: { [string]: Color3 } = {
	Basic = Theme.Colors.AccentBlue,
	Lucky = Theme.Colors.AccentFill,
	Premium = Theme.Colors.Success,
}

local function buildRollCard(parent: Instance, order: number, rollType): Frame
	local accent = ROLL_CARD_COLORS[rollType.Id] or ACCENT

	local card = Instance.new("Frame")
	card.Name = rollType.Id
	card.LayoutOrder = order
	card.Size = UDim2.new(1 / 3, -8, 1, 0)
	card.BackgroundColor3 = Theme.Colors.PanelBackgroundLight
	card.BackgroundTransparency = 0.1
	card.BorderSizePixel = 0
	card.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = card

	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(176, 178, 194))
	gradient.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Color = accent
	stroke.Thickness = 1.5
	stroke.Transparency = 0.55
	stroke.Parent = card

	local title = Instance.new("TextLabel")
	title.Position = UDim2.new(0, 10, 0, 8)
	title.Size = UDim2.new(1, -20, 0, 22)
	title.BackgroundTransparency = 1
	title.Font = Theme.Fonts.Header
	title.TextSize = 18
	title.TextColor3 = accent
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.Text = rollType.Name
	title.Parent = card

	local tagline = Instance.new("TextLabel")
	tagline.Position = UDim2.new(0, 10, 0, 30)
	tagline.Size = UDim2.new(1, -20, 0, 28)
	tagline.BackgroundTransparency = 1
	tagline.Font = Theme.Fonts.Regular
	tagline.TextSize = 11
	tagline.TextColor3 = Theme.Colors.TextMuted
	tagline.TextWrapped = true
	tagline.TextXAlignment = Enum.TextXAlignment.Left
	tagline.TextYAlignment = Enum.TextYAlignment.Top
	tagline.Text = rollType.Tagline or ""
	tagline.Parent = card

	-- The odds sheet: one row per rollable rarity, colored by RarityConfig.
	local oddsY = 62
	for _, rarity in ipairs(RarityConfig.ORDER) do
		local weight = rollType.Weights[rarity]
		if weight and weight > 0 then
			local info = rarityInfo(rarity)

			local rarityLabel = Instance.new("TextLabel")
			rarityLabel.Position = UDim2.new(0, 10, 0, oddsY)
			rarityLabel.Size = UDim2.new(0.62, 0, 0, 15)
			rarityLabel.BackgroundTransparency = 1
			rarityLabel.Font = Theme.Fonts.Body
			rarityLabel.TextSize = 11
			rarityLabel.TextColor3 = info.Color
			rarityLabel.TextXAlignment = Enum.TextXAlignment.Left
			rarityLabel.Text = info.Label
			rarityLabel.Parent = card

			local percentLabel = Instance.new("TextLabel")
			percentLabel.Position = UDim2.new(0.62, 0, 0, oddsY)
			percentLabel.Size = UDim2.new(0.38, -12, 0, 15)
			percentLabel.BackgroundTransparency = 1
			percentLabel.Font = Theme.Fonts.Body
			percentLabel.TextSize = 11
			percentLabel.TextColor3 = Theme.Colors.Text
			percentLabel.TextXAlignment = Enum.TextXAlignment.Right
			percentLabel.Text = percentText(weight)
			percentLabel.Parent = card

			oddsY += 16
		end
	end

	local button = Instance.new("TextButton")
	button.Name = "RollButton"
	button.AnchorPoint = Vector2.new(0.5, 1)
	button.Position = UDim2.new(0.5, 0, 1, -8)
	button.Size = UDim2.new(1, -20, 0, 34)
	button.TextSize = 14
	button.Text = "ROLL"
	button.Parent = card
	Theme.StyleActionButton(button, accent) -- white text on every roll button (no bright fills left that need the dark treatment)
	button.MouseButton1Click:Connect(function()
		if not rolling then
			onRoll(rollType.Id, currentCategory)
		end
	end)

	rollButtons[rollType.Id] = button
	return card
end

-- // Collection list (per category, rebuilt on tab switch / ownership change)

local function refreshCollection()
	if not collectionList then
		return
	end
	for _, child in ipairs(collectionList:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local items = rollableItems(currentCategory)
	local owned = 0

	for i, item in ipairs(items) do
		local isOwned = ownedSet[item.Id] == true
		if isOwned then
			owned += 1
		end
		local info = rarityInfo(item.Rarity)

		local row = Instance.new("Frame")
		row.Name = item.Id
		row.LayoutOrder = i
		row.Size = UDim2.new(1, 0, 0, 28)
		row.BackgroundColor3 = Theme.Colors.PanelDeep
		row.BackgroundTransparency = if isOwned then 0.35 else 0.6
		row.BorderSizePixel = 0
		row.Parent = collectionList

		local rowCorner = Instance.new("UICorner")
		rowCorner.CornerRadius = UDim.new(0, 8)
		rowCorner.Parent = row

		local dot = Instance.new("Frame")
		dot.AnchorPoint = Vector2.new(0, 0.5)
		dot.Position = UDim2.new(0, 9, 0.5, 0)
		dot.Size = UDim2.new(0, 8, 0, 8)
		dot.BackgroundColor3 = info.Color
		dot.BorderSizePixel = 0
		dot.Parent = row
		local dotCorner = Instance.new("UICorner")
		dotCorner.CornerRadius = UDim.new(1, 0)
		dotCorner.Parent = dot

		local nameLabel = Instance.new("TextLabel")
		nameLabel.Position = UDim2.new(0, 24, 0, 0)
		nameLabel.Size = UDim2.new(1, -170, 1, 0)
		nameLabel.BackgroundTransparency = 1
		nameLabel.Font = Theme.Fonts.Body
		nameLabel.TextSize = 13
		nameLabel.TextColor3 = if isOwned then Theme.Colors.Text else Theme.Colors.TextMuted
		nameLabel.TextXAlignment = Enum.TextXAlignment.Left
		nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
		nameLabel.Text = item.Name
		nameLabel.Parent = row

		local rarityLabel = Instance.new("TextLabel")
		rarityLabel.AnchorPoint = Vector2.new(1, 0)
		rarityLabel.Position = UDim2.new(1, -66, 0, 0)
		rarityLabel.Size = UDim2.new(0, 80, 1, 0)
		rarityLabel.BackgroundTransparency = 1
		rarityLabel.Font = Theme.Fonts.Body
		rarityLabel.TextSize = 11
		rarityLabel.TextColor3 = info.Color
		rarityLabel.TextXAlignment = Enum.TextXAlignment.Right
		rarityLabel.Text = info.Label
		rarityLabel.Parent = row

		local ownedLabel = Instance.new("TextLabel")
		ownedLabel.AnchorPoint = Vector2.new(1, 0)
		ownedLabel.Position = UDim2.new(1, -10, 0, 0)
		ownedLabel.Size = UDim2.new(0, 50, 1, 0)
		ownedLabel.BackgroundTransparency = 1
		ownedLabel.Font = Theme.Fonts.Body
		ownedLabel.TextSize = 11
		ownedLabel.TextColor3 = if isOwned then Theme.Colors.Success else Theme.Colors.TextMuted
		ownedLabel.TextXAlignment = Enum.TextXAlignment.Right
		ownedLabel.Text = if isOwned then "OWNED ✓" else "—"
		ownedLabel.Parent = row
	end

	collectionLabel.Text = ("COLLECTION  —  %d/%d OWNED"):format(owned, #items)
end

-- // Panel assembly

local function build()
	screenGui = Theme.CreateScreenGui("LuckyRollHud", Theme.DISPLAY_ORDER.Modal)

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.new(0.5, 0, 0.5, 0)
	panel.Size = UDim2.new(0, 660, 0, 560)
	panel.Visible = false
	panel.Parent = screenGui
	Theme.ApplyPanelStyle(panel)

	modal = Theme.MakeModal(panel)
	Theme.CreateHeader(panel, "🎲", "LUCKY ROLLS", ACCENT, modal.Close)

	local tabBar = Theme.CreateTabBar(panel, ROLL_TABS, ACCENT, function(tabId)
		currentCategory = tabId
		refreshCollection()
	end)
	tabBar.Bar.Position = UDim2.new(0, 14, 0, Theme.HEADER_HEIGHT + 10)
	tabBar.Bar.Size = UDim2.new(1, -28, 0, 34)

	-- Roll cards row
	local cardsRow = Instance.new("Frame")
	cardsRow.Name = "RollCards"
	cardsRow.Position = UDim2.new(0, 14, 0, Theme.HEADER_HEIGHT + 54)
	cardsRow.Size = UDim2.new(1, -28, 0, 188)
	cardsRow.BackgroundTransparency = 1
	cardsRow.Parent = panel

	local cardsLayout = Instance.new("UIListLayout")
	cardsLayout.FillDirection = Enum.FillDirection.Horizontal
	cardsLayout.Padding = UDim.new(0, 12)
	cardsLayout.SortOrder = Enum.SortOrder.LayoutOrder
	cardsLayout.Parent = cardsRow

	for i, rollType in ipairs(LuckyRollConfig.ROLL_TYPES) do
		buildRollCard(cardsRow, i, rollType)
	end

	-- Collection
	collectionLabel = Instance.new("TextLabel")
	collectionLabel.Position = UDim2.new(0, 16, 0, Theme.HEADER_HEIGHT + 250)
	collectionLabel.Size = UDim2.new(1, -32, 0, 18)
	collectionLabel.BackgroundTransparency = 1
	collectionLabel.Font = Theme.Fonts.Body
	collectionLabel.TextSize = 13
	collectionLabel.TextColor3 = Theme.Colors.TextMuted
	collectionLabel.TextXAlignment = Enum.TextXAlignment.Left
	collectionLabel.Text = "COLLECTION"
	collectionLabel.Parent = panel

	collectionList = Instance.new("ScrollingFrame")
	collectionList.Name = "Collection"
	collectionList.Position = UDim2.new(0, 14, 0, Theme.HEADER_HEIGHT + 272)
	collectionList.Size = UDim2.new(1, -28, 1, -(Theme.HEADER_HEIGHT + 286))
	collectionList.BackgroundTransparency = 1
	collectionList.BorderSizePixel = 0
	collectionList.ScrollBarThickness = 6
	collectionList.ScrollBarImageColor3 = ACCENT
	collectionList.CanvasSize = UDim2.new(0, 0, 0, 0)
	collectionList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	collectionList.Parent = panel

	local listPadding = Instance.new("UIPadding")
	listPadding.PaddingRight = UDim.new(0, 8)
	listPadding.Parent = collectionList

	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 5)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = collectionList

	Theme.ApplyResponsiveScale(panel)
	refreshCollection()
	updateRollButtons()
end

-- // The roll animation

local function buildReelCard(parent: Instance, item, index: number): Frame
	local info = rarityInfo(item.Rarity)

	local card = Instance.new("Frame")
	card.Name = "Card" .. index
	card.Position = UDim2.new(0, (index - 1) * CARD_STRIDE, 0.5, 0)
	card.AnchorPoint = Vector2.new(0, 0.5)
	card.Size = UDim2.new(0, CARD_WIDTH, 0, 116)
	card.BackgroundColor3 = Theme.Colors.PanelBackgroundLight
	card.BorderSizePixel = 0
	card.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 10)
	corner.Parent = card

	local stroke = Instance.new("UIStroke")
	stroke.Name = "RarityStroke"
	stroke.Color = info.Color
	stroke.Thickness = 2
	stroke.Transparency = 0.35
	stroke.Parent = card

	local icon = Instance.new("TextLabel")
	icon.Position = UDim2.new(0, 0, 0, 10)
	icon.Size = UDim2.new(1, 0, 0, 40)
	icon.BackgroundTransparency = 1
	icon.TextSize = 30
	icon.Font = Theme.Fonts.Body
	icon.Text = CosmeticCategories.ICONS[item.Category] or "🎁"
	icon.Parent = card

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Position = UDim2.new(0, 6, 0, 52)
	nameLabel.Size = UDim2.new(1, -12, 0, 30)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Theme.Fonts.Body
	nameLabel.TextSize = 11
	nameLabel.TextColor3 = Theme.Colors.Text
	nameLabel.TextWrapped = true
	nameLabel.Text = item.Name
	nameLabel.Parent = card

	local rarityLabel = Instance.new("TextLabel")
	rarityLabel.AnchorPoint = Vector2.new(0.5, 1)
	rarityLabel.Position = UDim2.new(0.5, 0, 1, -8)
	rarityLabel.Size = UDim2.new(1, -12, 0, 12)
	rarityLabel.BackgroundTransparency = 1
	rarityLabel.Font = Theme.Fonts.Body
	rarityLabel.TextSize = 10
	rarityLabel.TextColor3 = info.Color
	rarityLabel.Text = info.Label
	rarityLabel.Parent = card

	return card
end

-- result: the LuckyRoll payload ({ ItemId, Rarity, ... }); onRevealed fires
-- at the emotional peak (winning card flooded in rarity color) - the
-- controller shows the UnlockFx card there.
function LuckyRollHud.PlayRollAnimation(result: { [string]: any }, onRevealed: () -> ())
	if rolling or not panel then
		return
	end
	local resultItem = findItem(result.ItemId)
	if not resultItem then
		return
	end
	rolling = true

	local info = rarityInfo(result.Rarity)
	local pool = rollableItems(currentCategory)
	if result.Category and result.Category ~= currentCategory then
		pool = rollableItems(result.Category)
	end
	if #pool == 0 then
		pool = { resultItem }
	end

	-- Overlay covering the whole panel (above every page element).
	local overlay = Instance.new("Frame")
	overlay.Name = "RollOverlay"
	overlay.Size = UDim2.new(1, 0, 1, 0)
	overlay.BackgroundColor3 = Theme.Colors.PanelBackground
	overlay.BackgroundTransparency = 0.03
	overlay.BorderSizePixel = 0
	overlay.ZIndex = 20
	overlay.ClipsDescendants = true
	overlay.Active = true -- swallow clicks on the page below
	overlay.Parent = panel

	local overlayCorner = Instance.new("UICorner")
	overlayCorner.CornerRadius = Theme.CornerRadius
	overlayCorner.Parent = overlay

	local heading = Instance.new("TextLabel")
	heading.Position = UDim2.new(0, 0, 0, 56)
	heading.Size = UDim2.new(1, 0, 0, 40)
	heading.BackgroundTransparency = 1
	heading.Font = Theme.Fonts.Header
	heading.TextSize = 30
	heading.TextColor3 = Theme.Colors.Text
	heading.Text = "ROLLING..."
	heading.ZIndex = 21
	heading.Parent = overlay

	-- Reel viewport
	local reel = Instance.new("Frame")
	reel.Name = "Reel"
	reel.AnchorPoint = Vector2.new(0.5, 0.5)
	reel.Position = UDim2.new(0.5, 0, 0.5, 0)
	reel.Size = UDim2.new(1, -40, 0, 140)
	reel.BackgroundColor3 = Theme.Colors.PanelDeep
	reel.BackgroundTransparency = 0.2
	reel.BorderSizePixel = 0
	reel.ZIndex = 21
	reel.ClipsDescendants = true
	reel.Parent = overlay

	local reelCorner = Instance.new("UICorner")
	reelCorner.CornerRadius = UDim.new(0, 12)
	reelCorner.Parent = reel

	-- The strip of cards. Filler cards are random pool items; the winner
	-- sits at RESULT_INDEX.
	local strip = Instance.new("Frame")
	strip.Name = "Strip"
	strip.Size = UDim2.new(0, REEL_LENGTH * CARD_STRIDE, 1, 0)
	strip.BackgroundTransparency = 1
	strip.ZIndex = 21
	strip.Parent = reel

	local winningCard: Frame? = nil
	for i = 1, REEL_LENGTH do
		local item = if i == RESULT_INDEX then resultItem else pool[math.random(1, #pool)]
		local card = buildReelCard(strip, item, i)
		if i == RESULT_INDEX then
			winningCard = card
		end
	end

	-- Center marker: a thin gold needle over the strip.
	local marker = Instance.new("Frame")
	marker.AnchorPoint = Vector2.new(0.5, 0.5)
	marker.Position = UDim2.new(0.5, 0, 0.5, 0)
	marker.Size = UDim2.new(0, 4, 1, -8)
	marker.BackgroundColor3 = ACCENT
	marker.BorderSizePixel = 0
	marker.ZIndex = 23
	marker.Parent = reel
	local markerCorner = Instance.new("UICorner")
	markerCorner.CornerRadius = UDim.new(1, 0)
	markerCorner.Parent = marker

	-- Rarity glow: floods the reel in the winning rarity's color on landing.
	local glow = Instance.new("Frame")
	glow.Name = "Glow"
	glow.Size = UDim2.new(1, 0, 1, 0)
	glow.BackgroundColor3 = info.Color
	glow.BackgroundTransparency = 1
	glow.BorderSizePixel = 0
	glow.ZIndex = 22
	glow.Parent = reel
	local glowCorner = Instance.new("UICorner")
	glowCorner.CornerRadius = UDim.new(0, 12)
	glowCorner.Parent = glow

	task.spawn(function()
		-- One frame so the freshly-parented overlay renders before the sweep
		-- starts moving.
		task.wait()
		Sfx.Play("RollStart")

		-- Strip travel: start with card 2-ish under the marker, land with the
		-- winning card under it - offset by a random slice of a card so the
		-- deceleration doesn't look machine-perfect, then settle to center.
		--
		-- The strip is anchored to the reel's CENTER (Position X scale 0.5,
		-- where the needle also sits) and the offset is pure strip-local
		-- pixels: put card N's center on the needle by shifting the strip
		-- left by that card's local center. Both the scale component and the
		-- offset pass through the same ancestor UIScale, so the alignment is
		-- exact at every responsive scale / screen size. (The old math mixed
		-- reel.AbsoluteSize - POST-UIScale screen pixels - into these
		-- PRE-UIScale offsets, which slid the landing off by half a card on
		-- scaled screens and showed the wrong item under the needle.)
		local function offsetForIndex(index: number): number
			return -((index - 1) * CARD_STRIDE + CARD_WIDTH / 2)
		end

		strip.Position = UDim2.new(0.5, offsetForIndex(2), 0, 0)
		local jitter = (math.random() - 0.5) * CARD_STRIDE * 0.55
		local mainTarget = offsetForIndex(RESULT_INDEX) + jitter

		-- Per-card tick: watch which card is under the marker each frame; the
		-- tween's easing makes the ticks slow down naturally. The needle sits
		-- at strip-local -offset, so this stays in one coordinate space too.
		local lastIndex = 2
		local ticker = RunService.Heartbeat:Connect(function()
			local needleLocal = -strip.Position.X.Offset
			local index = math.clamp(math.floor(needleLocal / CARD_STRIDE) + 1, 1, REEL_LENGTH)
			if index ~= lastIndex then
				lastIndex = index
				Sfx.Play("RollTick")
			end
		end)

		local spin = TweenService:Create(
			strip,
			TweenInfo.new(SPIN_SECONDS, Enum.EasingStyle.Quint, Enum.EasingDirection.Out),
			{ Position = UDim2.new(0.5, mainTarget, 0, 0) }
		)
		spin:Play()
		spin.Completed:Wait()

		local settle = TweenService:Create(
			strip,
			TweenInfo.new(SETTLE_SECONDS, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
			{ Position = UDim2.new(0.5, offsetForIndex(RESULT_INDEX), 0, 0) }
		)
		settle:Play()
		settle.Completed:Wait()
		ticker:Disconnect()

		if DEBUG_REEL_ALIGNMENT then
			local needleLocal = -strip.Position.X.Offset
			local centerIndex = math.floor(needleLocal / CARD_STRIDE) + 1
			print(("[LuckyRollHud] awarded=%s centerCardIndex=%d (winner at %d) finalOffset=%.1f"):format(
				tostring(result.ItemId),
				centerIndex,
				RESULT_INDEX,
				strip.Position.X.Offset
			))
		end

		-- Landed. Punch the winning card, flood the rarity color.
		Sfx.Play("RollLand")
		heading.Text = info.Label .. "!"
		heading.TextColor3 = info.Color

		if winningCard then
			local stroke = winningCard:FindFirstChild("RarityStroke") :: UIStroke?
			if stroke then
				stroke.Transparency = 0
				TweenService:Create(stroke, TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, 4, true), {
					Thickness = 5,
				}):Play()
			end
			local punch = Instance.new("UIScale")
			punch.Parent = winningCard
			TweenService:Create(punch, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1.12 }):Play()
		end

		-- Mythic gets a heartbeat of pure white before the color floods in -
		-- the "wait... WHAT" moment.
		if result.Rarity == "Mythic" then
			glow.BackgroundColor3 = Color3.new(1, 1, 1)
			TweenService:Create(glow, TweenInfo.new(0.12), { BackgroundTransparency = 0.1 }):Play()
			task.wait(0.35)
			glow.BackgroundColor3 = info.Color
		end

		TweenService:Create(glow, TweenInfo.new(0.4), { BackgroundTransparency = 0.55 }):Play()
		task.wait(if result.Rarity == "Mythic" then 1 else 0.7)

		-- Hand off to the reveal (UnlockFx sits on the Celebration tier,
		-- above this whole modal), then clean up underneath it.
		onRevealed()
		task.wait(0.35)
		TweenService:Create(overlay, TweenInfo.new(0.3), { BackgroundTransparency = 1 }):Play()
		for _, descendant in ipairs(overlay:GetDescendants()) do
			if descendant:IsA("TextLabel") then
				TweenService:Create(descendant, TweenInfo.new(0.3), { BackgroundTransparency = 1, TextTransparency = 1 }):Play()
			elseif descendant:IsA("Frame") then
				TweenService:Create(descendant, TweenInfo.new(0.3), { BackgroundTransparency = 1 }):Play()
			elseif descendant:IsA("UIStroke") then
				TweenService:Create(descendant, TweenInfo.new(0.3), { Transparency = 1 }):Play()
			end
		end
		task.wait(0.32)
		overlay:Destroy()
		rolling = false
		refreshCollection()
	end)
end

-- // Public API

function LuckyRollHud.Mount(onRollFn: (rollTypeId: string, category: string) -> ())
	onRoll = onRollFn
	if not screenGui then
		build()
	end
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

function LuckyRollHud.Toggle()
	if modal then
		modal.Toggle()
	end
end

function LuckyRollHud.Open()
	if modal then
		modal.Open()
	end
end

function LuckyRollHud.IsRolling(): boolean
	return rolling
end

-- ownedIds: array of owned item ids (data.Purchases).
function LuckyRollHud.SetOwned(ownedIds: { string })
	ownedSet = {}
	for _, id in ipairs(ownedIds) do
		ownedSet[id] = true
	end
	if collectionList then
		refreshCollection()
	end
end

function LuckyRollHud.SetRollCredits(credits: number)
	rollCredits = credits or 0
	updateRollButtons()
end

return LuckyRollHud
