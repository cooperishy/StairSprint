-- Owns Robux shop behavior: prompts gamepass/product purchases directly via
-- MarketplaceService (safe to call client-side - it only opens Roblox's own
-- purchase dialog; the security-sensitive granting happens server-side in
-- RobuxShopService.ProcessReceipt) and fetches price info for display.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GamepassConfig = require(Shared:WaitForChild("Config"):WaitForChild("GamepassConfig"))
local DeveloperProductConfig = require(Shared:WaitForChild("Config"):WaitForChild("DeveloperProductConfig"))
local ShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("ShopConfig"))

local ClientRoot = script.Parent.Parent
local RobuxShopHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("RobuxShopHud"))
local InventoryHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("InventoryHud"))
local Sidebar = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sidebar"))
local Notifier = require(ClientRoot:WaitForChild("UI"):WaitForChild("Notifier"))
local UnlockFx = require(ClientRoot:WaitForChild("UI"):WaitForChild("UnlockFx"))
local Fx = require(ClientRoot:WaitForChild("UI"):WaitForChild("Fx"))

local RobuxShopController = {}

-- Gamepasses/products don't exist until the game is published and they're
-- created in the Creator Dashboard (their config ids are 0 until then).
-- Prompting a purchase for id 0 pops Roblox's own error dialog - to a
-- playtester that reads as "the game is broken", so show a friendly notice
-- instead until real ids are pasted into the configs.
local function promptOrComingSoon(id: number, prompt: () -> ())
	if id > 0 then
		prompt()
	else
		Notifier.Show("This item isn't purchasable yet - coming soon!", "info")
	end
end

-- GetProductInfo is a web call (and throws for a placeholder id 0, since no
-- such gamepass/product exists yet). Prices are fetched in the background
-- AFTER the rows are built: fetching them inline used to run ~10 sequential
-- web calls inside Init(), stalling every controller queued behind this one.
local function fetchPriceText(id: number, infoType: Enum.InfoType): string
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfo(id, infoType)
	end)
	if ok and info and info.PriceInRobux then
		return tostring(info.PriceInRobux) .. " R$"
	end
	return "R$"
end

function RobuxShopController.Init()
	RobuxShopHud.Mount()
	-- Two sidebar entry points, one menu: the currency card's "+" button
	-- ("get more coins") and the rainbow SHOP nav button both open the
	-- Robux shop, whose coin packs are the headline products.
	Sidebar.RegisterButton("BuyCoins", RobuxShopHud.Toggle)
	Sidebar.RegisterButton("RobuxShop", RobuxShopHud.Toggle)

	local gamepassItems = {}
	for _, pass in ipairs(GamepassConfig.PASSES) do
		table.insert(gamepassItems, {
			Id = pass.Id,
			Name = pass.Name,
			-- Blurb is the short card line; Benefits (the long version) still
			-- backs it up so players always see WHY they're buying BEFORE
			-- Roblox's purchase dialog opens.
			Description = pass.Blurb or pass.Benefits,
			ImageId = pass.ImageId, -- image asset id, NEVER the gamepass id
			Icon = pass.Icon,
			Featured = pass.Featured == true, -- POPULAR section, gold highlight
			Badge = "PERMANENT",
			PriceText = "R$",
			OnAction = function()
				promptOrComingSoon(pass.GamepassId, function()
					MarketplaceService:PromptGamePassPurchase(player, pass.GamepassId)
				end)
			end,
		})
	end
	RobuxShopHud.SetGamepasses(gamepassItems)

	local productItems = {}
	for _, product in ipairs(DeveloperProductConfig.PRODUCTS) do
		-- HideInRobuxShop: products sold from their own UI (the Premium Roll
		-- lives behind the Lucky Roll menu's PREMIUM button) stay out of this
		-- list so the same thing isn't purchasable from two places.
		if not product.HideInRobuxShop then
			local isBoost = product.Kind == "TemporaryBoost"
			table.insert(productItems, {
				Id = product.Id,
				Name = product.Name,
				Description = product.Description,
				ImageId = product.ImageId, -- image asset id, NEVER the product id
				Icon = if product.Kind == "Coins" then "Coin" else "⚡", -- "Coin" = the vector coin icon
				-- Consumables must never read as permanent: badge + section
				-- keep them visually apart from the gamepass cards.
				Badge = if isBoost then "TEMPORARY" else "INSTANT",
				Section = if isBoost then "Boosts" else "Coins",
				PriceText = "R$",
				OnAction = function()
					promptOrComingSoon(product.ProductId, function()
						MarketplaceService:PromptProductPurchase(player, product.ProductId)
					end)
				end,
			})
		end
	end
	RobuxShopHud.SetProducts(productItems)

	-- Background price fill-in; rows update in place as each fetch resolves.
	task.spawn(function()
		for _, pass in ipairs(GamepassConfig.PASSES) do
			RobuxShopHud.SetPriceText(pass.Id, fetchPriceText(pass.GamepassId, Enum.InfoType.GamePass))
		end
		for _, product in ipairs(DeveloperProductConfig.PRODUCTS) do
			RobuxShopHud.SetPriceText(product.Id, fetchPriceText(product.ProductId, Enum.InfoType.Product))
		end
	end)

	-- Developer product celebration: Roblox confirms the purchase client-side
	-- the moment the dialog closes; the server grants in parallel through
	-- ProcessReceipt (coin packs also flash the sidebar counter when the
	-- granted data syncs down).
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, productId: number, isPurchased: boolean)
		if userId ~= player.UserId or not isPurchased then
			return
		end
		for _, product in ipairs(DeveloperProductConfig.PRODUCTS) do
			if product.ProductId == productId then
				if product.Kind == "PremiumRoll" then
					-- The Lucky Roll flow owns this celebration: the roll
					-- reel (or the Premium Credit card) plays when the
					-- server's receipt result arrives over LuckyRollResult.
					return
				end
				local isBoost = product.Kind == "TemporaryBoost"
				UnlockFx.Show({
					Icon = if isBoost then "⚡" else "💰", -- 🪙 doesn't render on Roblox
					Title = "PURCHASED!",
					ItemName = if product.CoinAmount then ("+%d Coins"):format(product.CoinAmount) else product.Name,
					Subtitle = if isBoost
						then "Speed boost active - go go go! Thanks for the support! 💚"
						else "Added to your coin balance. Thanks for the support! 💚",
					Accent = if isBoost then Color3.fromRGB(64, 176, 255) else nil, -- coins keep the gold default
				})
				return
			end
		end
	end)

	-- Gamepass celebration: the premium moment. The server (GamepassService)
	-- has already refreshed ownership and applied every effect by the time
	-- this fires - this is purely the presentation layer: fanfare, card
	-- explaining what the pass does, a world burst on the character, and for
	-- VIP the granted exclusive cosmetics flagged NEW in the Inventory.
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(purchasingPlayer: Player, gamepassId: number, wasPurchased: boolean)
		if purchasingPlayer ~= player or not wasPurchased then
			return
		end

		local pass = nil
		for _, candidate in ipairs(GamepassConfig.PASSES) do
			if candidate.GamepassId == gamepassId then
				pass = candidate
				break
			end
		end

		UnlockFx.Show({
			Icon = "💎",
			Title = "GAMEPASS UNLOCKED!",
			ItemName = if pass then pass.Name else "Gamepass",
			Subtitle = (pass and pass.Benefits) or "Thanks for the support! 💎",
			Accent = Color3.fromRGB(56, 218, 112), -- the Robux shop's green identity
			Sound = "GamepassUnlock",
			DurationSeconds = 6, -- a paid premium moment earns a little more screen time
		})
		Fx.BurstAt(player.Character, Color3.fromRGB(255, 215, 0))

		if pass then
			-- GamepassService grants any pass-exclusive cosmetics server-side
			-- (VIP gold set, Rainbow Cosmetic Pack); surface them so the
			-- buyer actually discovers them.
			local grantedAny = false
			for _, item in ipairs(ShopConfig.ITEMS) do
				if item.ExclusiveToPass == pass.Id then
					InventoryHud.MarkNew(item.Id)
					grantedAny = true
				end
			end
			if grantedAny then
				Sidebar.SetBadge("Inventory", true)
			end
		end
	end)
end

function RobuxShopController.Start() end

return RobuxShopController
