--[[
	AdminHud

	Presentation-only: the developer Admin Panel - a tabbed dashboard modal
	(ROUND / EVENTS / PLAYERS / COSMETICS / TESTING / GLOBAL) in the game's
	standard visual language. AdminController mounts it ONLY after the server
	confirms the local player is an approved admin, and supplies the single
	`invoke` callback every button routes through; this module renders and
	collects input, nothing more.

	COSMETICS manages the cosmetic library permanently (saved data): grant/
	remove individual items, search the catalog, filter by rarity/category,
	bulk-grant by filter, grant Exclusives (the ONLY way Exclusive-rarity
	cosmetics enter the game), and the full-catalog grant. It shares the
	PLAYERS tab's target selection - both pages render a player column
	driven by the same state.

	SECURITY NOTE: none of this is a security boundary. The server
	(AdminService.onAdminCommand) re-verifies the caller's UserId on every
	action - a non-admin who somehow forced this UI open could still do
	nothing with it.

	Dangerous/irreversible actions (data reset, cosmetic reset, every global
	send) go through an in-panel confirmation dialog. EVENTS and PLAYERS have
	search filters. Also owns the small 🛠 dev button (bottom-right, admins
	only) so the panel is reachable on touch devices without the hotkey.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RNGEventConfig = require(Shared:WaitForChild("Config"):WaitForChild("RNGEventConfig"))
local ShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("ShopConfig"))
local RarityConfig = require(Shared:WaitForChild("Config"):WaitForChild("RarityConfig"))

local Theme = require(script.Parent:WaitForChild("Theme"))
local CosmeticCategories = require(script.Parent:WaitForChild("CosmeticCategories"))

local AdminHud = {}

local ACCENT = Color3.fromRGB(255, 84, 90) -- danger red: unmistakably "developer tool"
local PAGE_TOP = Theme.HEADER_HEIGHT + 52 -- below header + tab bar

type InvokeFn = (action: string, payload: { [string]: any }?, onResult: ((boolean, any) -> ())?) -> ()
local invoke: InvokeFn = function() end

local screenGui: ScreenGui
local panel: Frame
local modal
local pages: { [string]: Frame } = {}
local currentTab = "Round"

-- Events page state
local eventRows: { [string]: { Row: Frame, Toggle: TextButton, Queue: TextButton, Enabled: boolean } } = {}
local eventSearchText = ""

-- Shared target selection (PLAYERS and COSMETICS both render a selectable
-- player column driven by this state - picking a player anywhere updates
-- every view).
local selectedUserId: number? = nil
local selectedDisplayName: string? = nil
local amountBox: TextBox

type PlayerListView = { List: ScrollingFrame, GetQuery: () -> string, Label: TextLabel }
local playerListViews: { PlayerListView } = {}

-- Cosmetics page state
local cosmeticRarityFilter: string? = nil -- nil = all rarities
local cosmeticCategoryFilter: string? = nil -- nil = all categories
local cosmeticSearchText = ""
local cosmeticList: ScrollingFrame

-- Confirmation dialog state
local confirmOverlay: Frame
local confirmLabel: TextLabel
local pendingConfirm: (() -> ())? = nil

-- // Small builders

local function styleTextBox(box: TextBox)
	box.BackgroundColor3 = Theme.Colors.PanelDeep
	box.BackgroundTransparency = 0.15
	box.BorderSizePixel = 0
	box.Font = Theme.Fonts.Body
	box.TextSize = 15
	box.TextColor3 = Theme.Colors.Text
	box.PlaceholderColor3 = Theme.Colors.TextMuted
	box.ClearTextOnFocus = false

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 9)
	corner.Parent = box

	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(16, 16, 22)
	stroke.Thickness = 1.5
	stroke.Transparency = 0.4
	stroke.Parent = box
end

local function actionButton(parent: Instance, label: string, color: Color3, onClick: () -> ()): TextButton
	local button = Instance.new("TextButton")
	button.Size = UDim2.new(0, 150, 0, 40)
	button.TextSize = 14
	button.Text = label
	button.Parent = parent
	Theme.StyleActionButton(button, color, if color == Theme.Colors.Accent then Theme.Colors.TextOnAccent else nil)
	button.MouseButton1Click:Connect(onClick)
	return button
end

local function sectionLabel(parent: Instance, text: string, order: number?): TextLabel
	local label = Instance.new("TextLabel")
	label.LayoutOrder = order or 0
	label.Size = UDim2.new(1, 0, 0, 20)
	label.BackgroundTransparency = 1
	label.Font = Theme.Fonts.Body
	label.TextSize = 13
	label.TextColor3 = Theme.Colors.TextMuted
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = text
	label.Parent = parent
	return label
end

-- // Confirmation dialog (covers the panel; dangerous actions only)

local function buildConfirm()
	confirmOverlay = Instance.new("Frame")
	confirmOverlay.Name = "ConfirmOverlay"
	confirmOverlay.Size = UDim2.new(1, 0, 1, 0)
	confirmOverlay.BackgroundColor3 = Color3.new(0, 0, 0)
	confirmOverlay.BackgroundTransparency = 0.45
	confirmOverlay.Visible = false
	confirmOverlay.ZIndex = 10
	confirmOverlay.Active = true -- swallow clicks meant for the page below
	confirmOverlay.Parent = panel

	local overlayCorner = Instance.new("UICorner")
	overlayCorner.CornerRadius = Theme.CornerRadius
	overlayCorner.Parent = confirmOverlay

	local card = Instance.new("Frame")
	card.AnchorPoint = Vector2.new(0.5, 0.5)
	card.Position = UDim2.new(0.5, 0, 0.5, 0)
	card.Size = UDim2.new(0, 380, 0, 170)
	card.ZIndex = 11
	card.Parent = confirmOverlay
	Theme.ApplyPanelStyle(card)

	local title = Instance.new("TextLabel")
	title.Position = UDim2.new(0, 0, 0, 12)
	title.Size = UDim2.new(1, 0, 0, 24)
	title.BackgroundTransparency = 1
	title.Font = Theme.Fonts.Header
	title.TextSize = 20
	title.TextColor3 = ACCENT
	title.Text = "⚠️ ARE YOU SURE?"
	title.ZIndex = 12
	title.Parent = card

	confirmLabel = Instance.new("TextLabel")
	confirmLabel.Position = UDim2.new(0, 20, 0, 42)
	confirmLabel.Size = UDim2.new(1, -40, 0, 56)
	confirmLabel.BackgroundTransparency = 1
	confirmLabel.Font = Theme.Fonts.Body
	confirmLabel.TextSize = 14
	confirmLabel.TextColor3 = Theme.Colors.Text
	confirmLabel.TextWrapped = true
	confirmLabel.Text = ""
	confirmLabel.ZIndex = 12
	confirmLabel.Parent = card

	local confirmButton = Instance.new("TextButton")
	confirmButton.AnchorPoint = Vector2.new(1, 1)
	confirmButton.Position = UDim2.new(0.5, -6, 1, -14)
	confirmButton.Size = UDim2.new(0, 140, 0, 40)
	confirmButton.TextSize = 15
	confirmButton.Text = "CONFIRM"
	confirmButton.ZIndex = 12
	confirmButton.Parent = card
	Theme.StyleActionButton(confirmButton, ACCENT)
	confirmButton.MouseButton1Click:Connect(function()
		confirmOverlay.Visible = false
		local callback = pendingConfirm
		pendingConfirm = nil
		if callback then
			callback()
		end
	end)

	local cancelButton = Instance.new("TextButton")
	cancelButton.AnchorPoint = Vector2.new(0, 1)
	cancelButton.Position = UDim2.new(0.5, 6, 1, -14)
	cancelButton.Size = UDim2.new(0, 140, 0, 40)
	cancelButton.TextSize = 15
	cancelButton.Text = "CANCEL"
	cancelButton.ZIndex = 12
	cancelButton.Parent = card
	Theme.StyleActionButton(cancelButton, Color3.fromRGB(126, 136, 165))
	cancelButton.MouseButton1Click:Connect(function()
		confirmOverlay.Visible = false
		pendingConfirm = nil
	end)
end

local function confirm(text: string, onYes: () -> ())
	confirmLabel.Text = text
	pendingConfirm = onYes
	confirmOverlay.Visible = true
end

-- // ROUND page

local function buildRoundPage(page: Frame)
	local grid = Instance.new("Frame")
	grid.Position = UDim2.new(0, 0, 0, 28)
	grid.Size = UDim2.new(1, 0, 1, -28)
	grid.BackgroundTransparency = 1
	grid.Parent = page

	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.new(0.5, -8, 0, 52)
	layout.CellPadding = UDim2.new(0, 12, 0, 12)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid

	sectionLabel(page, "Drive the round state machine. Everything acts on THIS server only.")

	local buttons = {
		{ "▶  START ROUND", "StartRound", Theme.Colors.Success },
		{ "⏭  SKIP COUNTDOWN", "SkipCountdown", Theme.Colors.AccentBlue },
		{ "⏹  END ROUND", "EndRound", ACCENT },
		{ "🔄  RESTART ROUND", "RestartRound", Theme.Colors.AccentBlue },
		{ "🏆  FORCE MY WIN", "ForceWinner", Theme.Colors.Accent },
		{ "🏠  RETURN ALL TO LOBBY", "ReturnLobby", Color3.fromRGB(126, 136, 165) },
	}
	for i, def in ipairs(buttons) do
		local button = actionButton(grid, def[1], def[3], function()
			invoke(def[2])
		end)
		button.LayoutOrder = i
	end
end

-- // EVENTS page

local function refreshEventVisibility()
	local query = eventSearchText:lower()
	for _, entry in pairs(eventRows) do
		entry.Row.Visible = query == "" or entry.Row.Name:lower():find(query, 1, true) ~= nil
	end
end

local function setEventRowState(id: string, enabled: boolean, queued: boolean)
	local entry = eventRows[id]
	if not entry then
		return
	end
	entry.Enabled = enabled
	entry.Toggle.Text = if enabled then "ON" else "OFF"
	entry.Toggle.BackgroundColor3 = if enabled then Theme.Colors.Success else Color3.fromRGB(126, 136, 165)
	entry.Toggle:SetAttribute("ThemeHoverBaseColor", entry.Toggle.BackgroundColor3)
	entry.Queue.Text = if queued then "QUEUED ✓" else "QUEUE"
	entry.Queue.BackgroundColor3 = if queued then Theme.Colors.Accent else Theme.Colors.PanelBackgroundLight
	entry.Queue:SetAttribute("ThemeHoverBaseColor", entry.Queue.BackgroundColor3)
	entry.Queue.TextColor3 = if queued then Theme.Colors.TextOnAccent else Theme.Colors.Text
end

local function refreshEventStates()
	invoke("GetEventStates", nil, function(success, states)
		if not success or type(states) ~= "table" then
			return
		end
		for _, state in ipairs(states) do
			setEventRowState(state.Id, state.Enabled, state.Queued)
		end
	end)
end

local function buildEventsPage(page: Frame)
	local search = Instance.new("TextBox")
	search.Size = UDim2.new(1, 0, 0, 34)
	search.PlaceholderText = "🔍 Search events..."
	search.Text = ""
	search.Parent = page
	styleTextBox(search)
	search:GetPropertyChangedSignal("Text"):Connect(function()
		eventSearchText = search.Text
		refreshEventVisibility()
	end)

	local list = Instance.new("ScrollingFrame")
	list.Position = UDim2.new(0, 0, 0, 44)
	list.Size = UDim2.new(1, 0, 1, -44)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.ScrollBarImageColor3 = ACCENT
	list.CanvasSize = UDim2.new(0, 0, 0, 0)
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.Parent = page

	local padding = Instance.new("UIPadding")
	padding.PaddingRight = UDim.new(0, 8)
	padding.Parent = list

	local layout = Instance.new("UIListLayout")
	layout.Padding = UDim.new(0, 6)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = list

	for i, event in ipairs(RNGEventConfig.EVENTS) do
		local row = Instance.new("Frame")
		row.Name = event.Name
		row.LayoutOrder = i
		row.Size = UDim2.new(1, 0, 0, 44)
		row.BackgroundColor3 = Theme.Colors.PanelBackgroundLight
		row.BackgroundTransparency = 0.1
		row.BorderSizePixel = 0
		row.Parent = list

		local rowCorner = Instance.new("UICorner")
		rowCorner.CornerRadius = UDim.new(0, 9)
		rowCorner.Parent = row

		local rarity = RNGEventConfig.RARITIES[event.Rarity or "Common"]
		local dot = Instance.new("Frame")
		dot.AnchorPoint = Vector2.new(0, 0.5)
		dot.Position = UDim2.new(0, 10, 0.5, 0)
		dot.Size = UDim2.new(0, 10, 0, 10)
		dot.BackgroundColor3 = if rarity then rarity.Color else Theme.Colors.TextMuted
		dot.BorderSizePixel = 0
		dot.Parent = row
		local dotCorner = Instance.new("UICorner")
		dotCorner.CornerRadius = UDim.new(1, 0)
		dotCorner.Parent = dot

		local nameLabel = Instance.new("TextLabel")
		nameLabel.Position = UDim2.new(0, 28, 0, 0)
		nameLabel.Size = UDim2.new(1, -268, 1, 0)
		nameLabel.BackgroundTransparency = 1
		nameLabel.Font = Theme.Fonts.Body
		nameLabel.TextSize = 14
		nameLabel.TextColor3 = Theme.Colors.Text
		nameLabel.TextXAlignment = Enum.TextXAlignment.Left
		nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
		nameLabel.Text = event.Name
		nameLabel.Parent = row

		local fireButton = Instance.new("TextButton")
		fireButton.AnchorPoint = Vector2.new(1, 0.5)
		fireButton.Position = UDim2.new(1, -160, 0.5, 0)
		fireButton.Size = UDim2.new(0, 60, 0, 32)
		fireButton.TextSize = 12
		fireButton.Text = "FIRE"
		fireButton.Parent = row
		Theme.StyleActionButton(fireButton, ACCENT)
		fireButton.MouseButton1Click:Connect(function()
			invoke("ForceEvent", { event = event.Id })
		end)

		local queueButton = Instance.new("TextButton")
		queueButton.AnchorPoint = Vector2.new(1, 0.5)
		queueButton.Position = UDim2.new(1, -70, 0.5, 0)
		queueButton.Size = UDim2.new(0, 84, 0, 32)
		queueButton.TextSize = 12
		queueButton.Text = "QUEUE"
		queueButton.Parent = row
		Theme.StyleActionButton(queueButton, Theme.Colors.PanelBackgroundLight)
		queueButton.MouseButton1Click:Connect(function()
			invoke("QueueEvent", { event = event.Id }, function(success)
				if success then
					refreshEventStates()
				end
			end)
		end)

		local toggleButton = Instance.new("TextButton")
		toggleButton.AnchorPoint = Vector2.new(1, 0.5)
		toggleButton.Position = UDim2.new(1, -10, 0.5, 0)
		toggleButton.Size = UDim2.new(0, 54, 0, 32)
		toggleButton.TextSize = 12
		toggleButton.Text = "ON"
		toggleButton.Parent = row
		Theme.StyleActionButton(toggleButton, Theme.Colors.Success)
		toggleButton.MouseButton1Click:Connect(function()
			local entry = eventRows[event.Id]
			local targetEnabled = not (entry and entry.Enabled)
			invoke("SetEventEnabled", { event = event.Id, enabled = targetEnabled }, function(success)
				if success then
					refreshEventStates()
				end
			end)
		end)

		eventRows[event.Id] = { Row = row, Toggle = toggleButton, Queue = queueButton, Enabled = true }
	end
end

-- // Player selection (shared by PLAYERS and COSMETICS)

local function refreshTargetLabels(hint: string?)
	local text = hint
		or (if selectedDisplayName then "Target: " .. selectedDisplayName else "Target: (select a player)")
	for _, view in ipairs(playerListViews) do
		view.Label.Text = text
	end
end

local function rebuildPlayerLists()
	for _, view in ipairs(playerListViews) do
		for _, child in ipairs(view.List:GetChildren()) do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end

		local query = view.GetQuery():lower()
		for i, target in ipairs(Players:GetPlayers()) do
			if query == "" or target.Name:lower():find(query, 1, true) or target.DisplayName:lower():find(query, 1, true) then
				local row = Instance.new("TextButton")
				row.Name = target.Name
				row.LayoutOrder = i
				row.Size = UDim2.new(1, 0, 0, 34)
				row.AutoButtonColor = false
				row.BackgroundColor3 = if selectedUserId == target.UserId then ACCENT else Theme.Colors.PanelBackgroundLight
				row.BackgroundTransparency = 0.1
				row.BorderSizePixel = 0
				row.Font = Theme.Fonts.Body
				row.TextSize = 13
				row.TextColor3 = Theme.Colors.Text
				row.TextXAlignment = Enum.TextXAlignment.Left
				row.TextTruncate = Enum.TextTruncate.AtEnd
				row.Text = "  " .. target.DisplayName .. " (@" .. target.Name .. ")"
				row.Parent = view.List

				local rowCorner = Instance.new("UICorner")
				rowCorner.CornerRadius = UDim.new(0, 8)
				rowCorner.Parent = row

				row.MouseButton1Click:Connect(function()
					selectedUserId = target.UserId
					selectedDisplayName = target.DisplayName
					refreshTargetLabels(nil)
					rebuildPlayerLists()
				end)
			end
		end
	end
end

-- Builds one player column (search box + selectable list + target label
-- placed by the caller) and registers it as a view. Returns the label so
-- pages can position it.
local function buildPlayerColumn(page: Frame, width: number, labelParent: Instance): TextLabel
	local searchText = ""

	local search = Instance.new("TextBox")
	search.Size = UDim2.new(0, width, 0, 34)
	search.PlaceholderText = "🔍 Search players..."
	search.Text = ""
	search.Parent = page
	styleTextBox(search)
	search:GetPropertyChangedSignal("Text"):Connect(function()
		searchText = search.Text
		rebuildPlayerLists()
	end)

	local list = Instance.new("ScrollingFrame")
	list.Position = UDim2.new(0, 0, 0, 44)
	list.Size = UDim2.new(0, width, 1, -44)
	list.BackgroundTransparency = 1
	list.BorderSizePixel = 0
	list.ScrollBarThickness = 6
	list.ScrollBarImageColor3 = ACCENT
	list.CanvasSize = UDim2.new(0, 0, 0, 0)
	list.AutomaticCanvasSize = Enum.AutomaticSize.Y
	list.Parent = page

	local listLayout = Instance.new("UIListLayout")
	listLayout.Padding = UDim.new(0, 5)
	listLayout.SortOrder = Enum.SortOrder.LayoutOrder
	listLayout.Parent = list

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 0, 22)
	label.BackgroundTransparency = 1
	label.Font = Theme.Fonts.Body
	label.TextSize = 15
	label.TextColor3 = Theme.Colors.Accent
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Text = "Target: (select a player)"
	label.Parent = labelParent

	table.insert(playerListViews, {
		List = list,
		GetQuery = function()
			return searchText
		end,
		Label = label,
	})
	return label
end

-- Every player action goes through here so "no target selected" has one
-- consistent path (the server also validates, this just makes the UI kind).
local function invokeOnTarget(action: string, extra: { [string]: any }?)
	if not selectedUserId then
		refreshTargetLabels("Target: ⚠️ select a player first")
		return
	end
	local payload: { [string]: any } = { targetUserId = selectedUserId }
	for key, value in pairs(extra or {}) do
		payload[key] = value
	end
	invoke(action, payload)
end

-- // PLAYERS page

local function buildPlayersPage(page: Frame)
	-- Right: target + actions (the label rides the right column's top)
	local right = Instance.new("Frame")
	right.Position = UDim2.new(0, 216, 0, 0)
	right.Size = UDim2.new(1, -216, 1, 0)
	right.BackgroundTransparency = 1
	right.Parent = page

	-- Left: shared player column (search + list); its target label sits at
	-- the top of the right column.
	buildPlayerColumn(page, 200, right)

	amountBox = Instance.new("TextBox")
	amountBox.Position = UDim2.new(0, 0, 0, 30)
	amountBox.Size = UDim2.new(0, 120, 0, 36)
	amountBox.PlaceholderText = "Amount"
	amountBox.Text = "100"
	amountBox.Parent = right
	styleTextBox(amountBox)

	local giveCoins = Instance.new("TextButton")
	giveCoins.Position = UDim2.new(0, 130, 0, 30)
	giveCoins.Size = UDim2.new(0, 110, 0, 36)
	giveCoins.TextSize = 13
	giveCoins.Text = "💰 GIVE"
	giveCoins.Parent = right
	Theme.StyleActionButton(giveCoins, Theme.Colors.Accent, Theme.Colors.TextOnAccent)
	giveCoins.MouseButton1Click:Connect(function()
		invokeOnTarget("GiveCoins", { amount = tonumber(amountBox.Text) })
	end)

	local setCoins = Instance.new("TextButton")
	setCoins.Position = UDim2.new(0, 250, 0, 30)
	setCoins.Size = UDim2.new(0, 110, 0, 36)
	setCoins.TextSize = 13
	setCoins.Text = "💰 SET"
	setCoins.Parent = right
	Theme.StyleActionButton(setCoins, Theme.Colors.Accent, Theme.Colors.TextOnAccent)
	setCoins.MouseButton1Click:Connect(function()
		invokeOnTarget("SetCoins", { amount = tonumber(amountBox.Text) })
	end)

	local grid = Instance.new("Frame")
	grid.Position = UDim2.new(0, 0, 0, 80)
	grid.Size = UDim2.new(1, 0, 1, -80)
	grid.BackgroundTransparency = 1
	grid.Parent = right

	local gridLayout = Instance.new("UIGridLayout")
	gridLayout.CellSize = UDim2.new(0.5, -6, 0, 38)
	gridLayout.CellPadding = UDim2.new(0, 10, 0, 8)
	gridLayout.SortOrder = Enum.SortOrder.LayoutOrder
	gridLayout.Parent = grid

	local actions = {
		{ "🎁 GIVE ALL COSMETICS", function()
			invokeOnTarget("GiveAllCosmetics")
		end },
		{ "🧹 RESET COSMETICS", function()
			if selectedUserId then
				confirm("Clear this player's owned AND equipped cosmetics? This changes their saved data.", function()
					invokeOnTarget("ResetCosmetics")
				end)
			else
				invokeOnTarget("ResetCosmetics") -- shows the select-a-player hint
			end
		end },
		{ "💎 GAMEPASS FX ON", function()
			invokeOnTarget("GiveGamepassEffects", { enabled = true })
		end },
		{ "💎 GAMEPASS FX OFF", function()
			invokeOnTarget("GiveGamepassEffects", { enabled = false })
		end },
		{ "❤️ HEAL", function()
			invokeOnTarget("Heal")
		end },
		{ "🚀 TELEPORT TO", function()
			invokeOnTarget("Teleport")
		end },
		{ "🧲 BRING", function()
			invokeOnTarget("Bring")
		end },
		{ "🧊 FREEZE", function()
			invokeOnTarget("Freeze")
		end },
		{ "🔥 UNFREEZE", function()
			invokeOnTarget("Unfreeze")
		end },
	}
	for i, def in ipairs(actions) do
		local button = actionButton(grid, def[1], Theme.Colors.AccentBlue, def[2])
		button.LayoutOrder = i
		button.TextSize = 13
	end
end

-- // COSMETICS page (permanent cosmetic management on the selected player)

local rarityChips: { [string]: TextButton } = {} -- keyed by rarity id or "All"
local categoryChips: { [string]: TextButton } = {}

local function refreshCosmeticChips()
	for key, chip in pairs(rarityChips) do
		local selected = (cosmeticRarityFilter or "All") == key
		local info = RarityConfig.INFO[key]
		local color = if selected
			then (if info then info.Color else ACCENT)
			else Theme.Colors.PanelBackgroundLight
		chip.BackgroundColor3 = color
		chip:SetAttribute("ThemeHoverBaseColor", color)
		chip.TextColor3 = if selected then Color3.fromRGB(22, 22, 30) else Theme.Colors.TextMuted
	end
	for key, chip in pairs(categoryChips) do
		local selected = (cosmeticCategoryFilter or "All") == key
		local color = if selected then ACCENT else Theme.Colors.PanelBackgroundLight
		chip.BackgroundColor3 = color
		chip:SetAttribute("ThemeHoverBaseColor", color)
		chip.TextColor3 = if selected then Color3.fromRGB(22, 22, 30) else Theme.Colors.TextMuted
	end
end

local function refreshCosmeticRows()
	if not cosmeticList then
		return
	end
	for _, child in ipairs(cosmeticList:GetChildren()) do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end

	local query = cosmeticSearchText:lower()
	for i, item in ipairs(ShopConfig.ITEMS) do
		local rarity = item.Rarity or "Common"
		local matchesFilters = (cosmeticRarityFilter == nil or rarity == cosmeticRarityFilter)
			and (cosmeticCategoryFilter == nil or item.Category == cosmeticCategoryFilter)
		local matchesQuery = query == ""
			or item.Name:lower():find(query, 1, true) ~= nil
			or item.Id:lower():find(query, 1, true) ~= nil
			or item.Category:lower():find(query, 1, true) ~= nil
			or rarity:lower():find(query, 1, true) ~= nil
		if matchesFilters and matchesQuery then
			local info = RarityConfig.INFO[rarity] or RarityConfig.INFO.Common

			local row = Instance.new("Frame")
			row.Name = item.Id
			row.LayoutOrder = i
			row.Size = UDim2.new(1, 0, 0, 32)
			row.BackgroundColor3 = Theme.Colors.PanelBackgroundLight
			row.BackgroundTransparency = 0.1
			row.BorderSizePixel = 0
			row.Parent = cosmeticList

			local rowCorner = Instance.new("UICorner")
			rowCorner.CornerRadius = UDim.new(0, 8)
			rowCorner.Parent = row

			local dot = Instance.new("Frame")
			dot.AnchorPoint = Vector2.new(0, 0.5)
			dot.Position = UDim2.new(0, 8, 0.5, 0)
			dot.Size = UDim2.new(0, 8, 0, 8)
			dot.BackgroundColor3 = info.Color
			dot.BorderSizePixel = 0
			dot.Parent = row
			local dotCorner = Instance.new("UICorner")
			dotCorner.CornerRadius = UDim.new(1, 0)
			dotCorner.Parent = dot

			local icon = Instance.new("TextLabel")
			icon.AnchorPoint = Vector2.new(0, 0.5)
			icon.Position = UDim2.new(0, 20, 0.5, 0)
			icon.Size = UDim2.new(0, 20, 0, 20)
			icon.BackgroundTransparency = 1
			icon.Font = Theme.Fonts.Body
			icon.TextSize = 13
			icon.Text = CosmeticCategories.ICONS[item.Category] or "🎁"
			icon.Parent = row

			local nameLabel = Instance.new("TextLabel")
			nameLabel.Position = UDim2.new(0, 44, 0, 0)
			nameLabel.Size = UDim2.new(1, -240, 1, 0)
			nameLabel.BackgroundTransparency = 1
			nameLabel.Font = Theme.Fonts.Body
			nameLabel.TextSize = 12
			nameLabel.TextColor3 = Theme.Colors.Text
			nameLabel.TextXAlignment = Enum.TextXAlignment.Left
			nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
			nameLabel.Text = item.Name
			nameLabel.Parent = row

			local rarityLabel = Instance.new("TextLabel")
			rarityLabel.AnchorPoint = Vector2.new(1, 0)
			rarityLabel.Position = UDim2.new(1, -126, 0, 0)
			rarityLabel.Size = UDim2.new(0, 70, 1, 0)
			rarityLabel.BackgroundTransparency = 1
			rarityLabel.Font = Theme.Fonts.Body
			rarityLabel.TextSize = 10
			rarityLabel.TextColor3 = info.Color
			rarityLabel.TextXAlignment = Enum.TextXAlignment.Right
			rarityLabel.Text = info.Label
			rarityLabel.Parent = row

			local grantButton = Instance.new("TextButton")
			grantButton.AnchorPoint = Vector2.new(1, 0.5)
			grantButton.Position = UDim2.new(1, -66, 0.5, 0)
			grantButton.Size = UDim2.new(0, 52, 0, 24)
			grantButton.TextSize = 10
			grantButton.Text = "GRANT"
			grantButton.Parent = row
			Theme.StyleActionButton(grantButton, Theme.Colors.AccentBlue)
			grantButton.MouseButton1Click:Connect(function()
				invokeOnTarget("GrantCosmetic", { itemId = item.Id })
			end)

			local removeButton = Instance.new("TextButton")
			removeButton.AnchorPoint = Vector2.new(1, 0.5)
			removeButton.Position = UDim2.new(1, -6, 0.5, 0)
			removeButton.Size = UDim2.new(0, 56, 0, 24)
			removeButton.TextSize = 10
			removeButton.Text = "REMOVE"
			removeButton.Parent = row
			Theme.StyleActionButton(removeButton, ACCENT)
			removeButton.MouseButton1Click:Connect(function()
				if selectedUserId then
					confirm(("Permanently remove '%s' from this player's saved data?"):format(item.Name), function()
						invokeOnTarget("RemoveCosmetic", { itemId = item.Id })
					end)
				else
					invokeOnTarget("RemoveCosmetic", { itemId = item.Id }) -- shows the select-a-player hint
				end
			end)
		end
	end
end

-- One equal-width chip in a horizontal filter row.
local function buildFilterChip(parent: Instance, order: number, share: number, label: string, onClick: () -> ()): TextButton
	local chip = Instance.new("TextButton")
	chip.LayoutOrder = order
	chip.Size = UDim2.new(share, -4, 1, 0)
	chip.AutoButtonColor = false
	chip.BackgroundColor3 = Theme.Colors.PanelBackgroundLight
	chip.BorderSizePixel = 0
	chip.Font = Theme.Fonts.Body
	chip.TextSize = 10
	chip.TextColor3 = Theme.Colors.TextMuted
	chip.Text = label
	chip.Parent = parent

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 7)
	corner.Parent = chip

	Theme.AnimateButtonHover(chip)
	chip.MouseButton1Click:Connect(onClick)
	return chip
end

local function buildCosmeticsPage(page: Frame)
	local right = Instance.new("Frame")
	right.Position = UDim2.new(0, 216, 0, 0)
	right.Size = UDim2.new(1, -216, 1, 0)
	right.BackgroundTransparency = 1
	right.Parent = page

	buildPlayerColumn(page, 200, right)

	local search = Instance.new("TextBox")
	search.Position = UDim2.new(0, 0, 0, 26)
	search.Size = UDim2.new(1, 0, 0, 30)
	search.PlaceholderText = "🔍 Search cosmetics (name, id, category, rarity)..."
	search.Text = ""
	search.Parent = right
	styleTextBox(search)
	search:GetPropertyChangedSignal("Text"):Connect(function()
		cosmeticSearchText = search.Text
		refreshCosmeticRows()
	end)

	-- Rarity filter chips
	local rarityRow = Instance.new("Frame")
	rarityRow.Position = UDim2.new(0, 0, 0, 62)
	rarityRow.Size = UDim2.new(1, 0, 0, 22)
	rarityRow.BackgroundTransparency = 1
	rarityRow.Parent = right
	local rarityLayout = Instance.new("UIListLayout")
	rarityLayout.FillDirection = Enum.FillDirection.Horizontal
	rarityLayout.Padding = UDim.new(0, 4)
	rarityLayout.SortOrder = Enum.SortOrder.LayoutOrder
	rarityLayout.Parent = rarityRow

	local RARITY_CHIP_LABELS: { [string]: string } = {
		Common = "COM",
		Rare = "RARE",
		Epic = "EPIC",
		Legendary = "LEG",
		Mythic = "MYTH",
		Exclusive = "EXCL",
	}
	local rarityShare = 1 / (#RarityConfig.ORDER + 1)
	rarityChips.All = buildFilterChip(rarityRow, 1, rarityShare, "ALL", function()
		cosmeticRarityFilter = nil
		refreshCosmeticChips()
		refreshCosmeticRows()
	end)
	for i, rarity in ipairs(RarityConfig.ORDER) do
		rarityChips[rarity] = buildFilterChip(rarityRow, i + 1, rarityShare, RARITY_CHIP_LABELS[rarity] or rarity, function()
			cosmeticRarityFilter = rarity
			refreshCosmeticChips()
			refreshCosmeticRows()
		end)
	end

	-- Category filter chips (icons - compact and legible)
	local categoryRow = Instance.new("Frame")
	categoryRow.Position = UDim2.new(0, 0, 0, 88)
	categoryRow.Size = UDim2.new(1, 0, 0, 22)
	categoryRow.BackgroundTransparency = 1
	categoryRow.Parent = right
	local categoryLayout = Instance.new("UIListLayout")
	categoryLayout.FillDirection = Enum.FillDirection.Horizontal
	categoryLayout.Padding = UDim.new(0, 4)
	categoryLayout.SortOrder = Enum.SortOrder.LayoutOrder
	categoryLayout.Parent = categoryRow

	local categoryIds = {}
	for _, tab in ipairs(CosmeticCategories.TABS) do
		if tab.Id ~= "All" then
			table.insert(categoryIds, tab.Id)
		end
	end
	local categoryShare = 1 / (#categoryIds + 1)
	categoryChips.All = buildFilterChip(categoryRow, 1, categoryShare, "ALL", function()
		cosmeticCategoryFilter = nil
		refreshCosmeticChips()
		refreshCosmeticRows()
	end)
	for i, categoryId in ipairs(categoryIds) do
		categoryChips[categoryId] = buildFilterChip(categoryRow, i + 1, categoryShare, CosmeticCategories.ICONS[categoryId] or categoryId, function()
			cosmeticCategoryFilter = categoryId
			refreshCosmeticChips()
			refreshCosmeticRows()
		end)
	end

	-- Bulk actions (all permanent; all confirmed)
	local bulkRow = Instance.new("Frame")
	bulkRow.Position = UDim2.new(0, 0, 0, 116)
	bulkRow.Size = UDim2.new(1, 0, 0, 30)
	bulkRow.BackgroundTransparency = 1
	bulkRow.Parent = right
	local bulkLayout = Instance.new("UIListLayout")
	bulkLayout.FillDirection = Enum.FillDirection.Horizontal
	bulkLayout.Padding = UDim.new(0, 6)
	bulkLayout.SortOrder = Enum.SortOrder.LayoutOrder
	bulkLayout.Parent = bulkRow

	local function bulkButton(order: number, label: string, color: Color3, onClick: () -> ())
		local button = Instance.new("TextButton")
		button.LayoutOrder = order
		button.Size = UDim2.new(1 / 3, -6, 1, 0)
		button.TextSize = 11
		button.Text = label
		button.Parent = bulkRow
		Theme.StyleActionButton(button, color, if color == ACCENT or color == Theme.Colors.Accent then Theme.Colors.TextOnAccent else nil)
		button.MouseButton1Click:Connect(onClick)
		return button
	end

	bulkButton(1, "⬇ GRANT FILTERED", Theme.Colors.AccentBlue, function()
		if not selectedUserId then
			invokeOnTarget("GrantCosmeticSet") -- shows the select-a-player hint
			return
		end
		local filterText = (cosmeticCategoryFilter or "any category")
			.. (if cosmeticRarityFilter then " / " .. cosmeticRarityFilter else "")
		confirm(("Grant EVERY [%s] cosmetic to this player's saved data? (Gamepass items are skipped.)"):format(filterText), function()
			invokeOnTarget("GrantCosmeticSet", { category = cosmeticCategoryFilter, rarity = cosmeticRarityFilter })
		end)
	end)

	bulkButton(2, "💠 GRANT EXCLUSIVES", Color3.fromRGB(64, 190, 150), function()
		if not selectedUserId then
			invokeOnTarget("GrantCosmeticSet")
			return
		end
		confirm("Grant ALL Exclusive-rarity cosmetics (owner/dev/creator rewards) to this player? This is permanent.", function()
			invokeOnTarget("GrantCosmeticSet", { rarity = "Exclusive" })
		end)
	end)

	bulkButton(3, "🎁 GRANT ALL", Theme.Colors.Accent, function()
		if not selectedUserId then
			invokeOnTarget("GiveAllCosmetics")
			return
		end
		confirm("Grant the ENTIRE cosmetic catalog (including gamepass items and Exclusives) to this player?", function()
			invokeOnTarget("GiveAllCosmetics")
		end)
	end)

	cosmeticList = Instance.new("ScrollingFrame")
	cosmeticList.Position = UDim2.new(0, 0, 0, 154)
	cosmeticList.Size = UDim2.new(1, 0, 1, -154)
	cosmeticList.BackgroundTransparency = 1
	cosmeticList.BorderSizePixel = 0
	cosmeticList.ScrollBarThickness = 6
	cosmeticList.ScrollBarImageColor3 = ACCENT
	cosmeticList.CanvasSize = UDim2.new(0, 0, 0, 0)
	cosmeticList.AutomaticCanvasSize = Enum.AutomaticSize.Y
	cosmeticList.Parent = right

	local cosmeticPadding = Instance.new("UIPadding")
	cosmeticPadding.PaddingRight = UDim.new(0, 8)
	cosmeticPadding.Parent = cosmeticList

	local cosmeticLayout = Instance.new("UIListLayout")
	cosmeticLayout.Padding = UDim.new(0, 4)
	cosmeticLayout.SortOrder = Enum.SortOrder.LayoutOrder
	cosmeticLayout.Parent = cosmeticList

	refreshCosmeticChips()
	refreshCosmeticRows()
end

-- // TESTING page

local godModeOn = false

local function buildTestingPage(page: Frame)
	sectionLabel(page, "Everything here acts on YOU. Coin/data changes hit your real saved data.")

	local grid = Instance.new("Frame")
	grid.Position = UDim2.new(0, 0, 0, 28)
	grid.Size = UDim2.new(1, 0, 1, -28)
	grid.BackgroundTransparency = 1
	grid.Parent = page

	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.new(0.5, -8, 0, 48)
	layout.CellPadding = UDim2.new(0, 12, 0, 12)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid

	local godButton: TextButton
	godButton = actionButton(grid, "🛡 GOD MODE: OFF", Color3.fromRGB(126, 136, 165), function()
		godModeOn = not godModeOn
		godButton.Text = if godModeOn then "🛡 GOD MODE: ON" else "🛡 GOD MODE: OFF"
		local color = if godModeOn then Theme.Colors.Success else Color3.fromRGB(126, 136, 165)
		godButton.BackgroundColor3 = color
		godButton:SetAttribute("ThemeHoverBaseColor", color)
		invoke("GodMode", { enabled = godModeOn })
	end)
	godButton.LayoutOrder = 1

	actionButton(grid, "💰 INFINITE COINS", Theme.Colors.Accent, function()
		invoke("InfiniteCoins")
	end).LayoutOrder = 2

	actionButton(grid, "🗑 RESET MY DATA", ACCENT, function()
		confirm("Wipe YOUR saved data (coins, wins, cosmetics, streak) and respawn? This cannot be undone.", function()
			invoke("ResetMyData")
		end)
	end).LayoutOrder = 3

	actionButton(grid, "📥 RELOAD MY DATA", Theme.Colors.AccentBlue, function()
		confirm("Re-fetch your data from the DataStore? Unsaved session changes are discarded.", function()
			invoke("ReloadMyData")
		end)
	end).LayoutOrder = 4

	actionButton(grid, "🔄 REFRESH INVENTORY", Theme.Colors.AccentBlue, function()
		invoke("RefreshInventory")
	end).LayoutOrder = 5

	actionButton(grid, "🎁 RESET DAILY REWARD", Theme.Colors.AccentBlue, function()
		invoke("ResetDailyReward")
	end).LayoutOrder = 6
end

-- // GLOBAL page

local function buildGlobalPage(page: Frame)
	sectionLabel(page, "⚠️ Reaches EVERY active server (MessagingService). 10s cooldown between sends.")

	local announceBox = Instance.new("TextBox")
	announceBox.Position = UDim2.new(0, 0, 0, 30)
	announceBox.Size = UDim2.new(1, 0, 0, 64)
	announceBox.PlaceholderText = "Type a global announcement..."
	announceBox.Text = ""
	announceBox.TextWrapped = true
	announceBox.TextXAlignment = Enum.TextXAlignment.Left
	announceBox.TextYAlignment = Enum.TextYAlignment.Top
	announceBox.Parent = page
	styleTextBox(announceBox)

	local boxPadding = Instance.new("UIPadding")
	boxPadding.PaddingLeft = UDim.new(0, 10)
	boxPadding.PaddingTop = UDim.new(0, 8)
	boxPadding.Parent = announceBox

	local sendButton = Instance.new("TextButton")
	sendButton.Position = UDim2.new(0, 0, 0, 104)
	sendButton.Size = UDim2.new(1, 0, 0, 44)
	sendButton.TextSize = 16
	sendButton.Text = "📢 SEND TO ALL SERVERS"
	sendButton.Parent = page
	Theme.StyleActionButton(sendButton, Theme.Colors.Accent, Theme.Colors.TextOnAccent)
	sendButton.MouseButton1Click:Connect(function()
		local text = announceBox.Text:gsub("^%s+", ""):gsub("%s+$", "")
		if #text == 0 then
			return
		end
		confirm(('Send to EVERY active server?\n\n"%s"'):format(text), function()
			-- The controller toasts the server's reply; this just clears the
			-- box once the send goes through.
			invoke("GlobalAnnounce", { text = text }, function(success)
				if success then
					announceBox.Text = ""
				end
			end)
		end)
	end)

	sectionLabel(page, "GLOBAL EVENTS").Position = UDim2.new(0, 0, 0, 162)

	local grid = Instance.new("Frame")
	grid.Position = UDim2.new(0, 0, 0, 188)
	grid.Size = UDim2.new(1, 0, 1, -188)
	grid.BackgroundTransparency = 1
	grid.Parent = page

	local layout = Instance.new("UIGridLayout")
	layout.CellSize = UDim2.new(0.5, -8, 0, 46)
	layout.CellPadding = UDim2.new(0, 12, 0, 12)
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Parent = grid

	local events = {
		{ "💰 DOUBLE COINS (15 MIN)", "DoubleCoins", Theme.Colors.Accent },
		{ "🌈 RAINBOW ROUND", "RainbowRound", Color3.fromRGB(178, 122, 255) },
		{ "🎉 BONUS EVENT", "BonusEvent", Theme.Colors.Success },
		{ "⭐ ADMIN EVENT", "AdminEvent", Theme.Colors.AccentBlue },
	}
	for i, def in ipairs(events) do
		local button = actionButton(grid, def[1], def[3], function()
			confirm(("Trigger '%s' on EVERY active server?"):format(def[1]), function()
				invoke("GlobalEvent", { kind = def[2] })
			end)
		end)
		button.LayoutOrder = i
	end
end

-- // Panel assembly

local TABS = {
	{ Id = "Round", Label = "ROUND" },
	{ Id = "Events", Label = "EVENTS" },
	{ Id = "Players", Label = "PLAYERS" },
	{ Id = "Cosmetics", Label = "COSMETICS" },
	{ Id = "Testing", Label = "TESTING" },
	{ Id = "Global", Label = "GLOBAL" },
}

local function selectPage(tabId: string)
	currentTab = tabId
	for id, page in pairs(pages) do
		page.Visible = id == tabId
	end
	if tabId == "Events" then
		refreshEventStates()
	elseif tabId == "Players" or tabId == "Cosmetics" then
		rebuildPlayerLists()
	end
end

local function build()
	screenGui = Theme.CreateScreenGui("AdminHud", Theme.DISPLAY_ORDER.Modal)

	panel = Instance.new("Frame")
	panel.Name = "Panel"
	panel.AnchorPoint = Vector2.new(0.5, 0.5)
	panel.Position = UDim2.new(0.5, 0, 0.5, 0)
	panel.Size = UDim2.new(0, 720, 0, 560)
	panel.Visible = false
	panel.Parent = screenGui
	Theme.ApplyPanelStyle(panel)

	modal = Theme.MakeModal(panel)
	Theme.CreateHeader(panel, "🛠️", "ADMIN PANEL", ACCENT, modal.Close)

	local tabBar = Theme.CreateTabBar(panel, TABS, ACCENT, selectPage)
	tabBar.Bar.Position = UDim2.new(0, 14, 0, Theme.HEADER_HEIGHT + 10)
	tabBar.Bar.Size = UDim2.new(1, -28, 0, 34)

	for _, tab in ipairs(TABS) do
		local page = Instance.new("Frame")
		page.Name = tab.Id .. "Page"
		page.Position = UDim2.new(0, 16, 0, PAGE_TOP + 8)
		page.Size = UDim2.new(1, -32, 1, -(PAGE_TOP + 24))
		page.BackgroundTransparency = 1
		page.Visible = tab.Id == "Round" -- must match CreateTabBar's initial selection
		page.Parent = panel
		pages[tab.Id] = page
	end

	buildRoundPage(pages.Round)
	buildEventsPage(pages.Events)
	buildPlayersPage(pages.Players)
	buildCosmeticsPage(pages.Cosmetics)
	buildTestingPage(pages.Testing)
	buildGlobalPage(pages.Global)
	buildConfirm()

	-- Keep the player lists live while the panel is up.
	Players.PlayerAdded:Connect(rebuildPlayerLists)
	Players.PlayerRemoving:Connect(function(leaving)
		if selectedUserId == leaving.UserId then
			selectedUserId = nil
			selectedDisplayName = nil
			refreshTargetLabels(nil)
		end
		rebuildPlayerLists()
	end)

	Theme.ApplyResponsiveScale(panel)
end

-- The small always-available entry point for admins on touch devices (the
-- hotkey covers desktop): a muted wrench chip in the bottom-right corner.
-- Only ever mounted for verified admins - but like the panel, it's
-- convenience, not security.
local function buildDevButton()
	local gui = Theme.CreateScreenGui("AdminDevButton", Theme.DISPLAY_ORDER.Nav)

	local button = Instance.new("TextButton")
	button.Name = "DevButton"
	button.AnchorPoint = Vector2.new(1, 1)
	button.Position = UDim2.new(1, -10, 1, -10)
	button.Size = UDim2.new(0, 34, 0, 34)
	button.TextSize = 16
	button.Text = "🛠"
	button.BackgroundTransparency = 0.35 -- deliberately low-key
	button.Parent = gui
	Theme.StyleActionButton(button, Color3.fromRGB(60, 64, 84))
	button.MouseButton1Click:Connect(AdminHud.Toggle)

	gui.Parent = player:WaitForChild("PlayerGui")
end

-- // Public API

-- invokeFn(action, payload?, onResult?) - supplied by AdminController.
function AdminHud.Mount(invokeFn: InvokeFn)
	invoke = invokeFn
	if not screenGui then
		build()
		buildDevButton()
	end
	screenGui.Parent = player:WaitForChild("PlayerGui")
end

function AdminHud.Toggle()
	if not modal then
		return
	end
	modal.Toggle()
	if panel.Visible then
		refreshEventStates()
		rebuildPlayerLists()
	end
end

return AdminHud
