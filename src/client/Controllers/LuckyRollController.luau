--[[
	LuckyRollController

	Owns Lucky Roll behavior (the cosmetic acquisition flow - there is no
	direct cosmetic purchasing anymore): populates LuckyRollHud, tracks the
	player's own data (via PlayerDataUpdated) for owned-collection marks and
	Premium Credits, and runs the roll round trips:

	- Basic/Lucky: invoke the LuckyRoll RemoteFunction (coins are checked and
	  deducted server-side), then hand the result to the Hud's reel animation
	  and reveal it with UnlockFx at the animation's peak.
	- Premium: same invoke; with a banked credit the server rolls right away,
	  otherwise it answers NeedsPurchase and this controller prompts the
	  premium_roll Developer Product. The eventual result arrives over the
	  LuckyRollResult remote (fired from the server's receipt handler) and
	  plays exactly the same way - or banks a credit if the roll couldn't
	  resolve, which gets its own little celebration.

	New (non-duplicate) drops are flagged NEW in the Inventory with the
	sidebar badge, same as gamepass grants. Registered on the sidebar's
	"Shop" slot (now the 🎲 LUCKY ROLL button). LuckyRollHud only renders.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local ShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("ShopConfig"))
local RarityConfig = require(Shared:WaitForChild("Config"):WaitForChild("RarityConfig"))
local DeveloperProductConfig = require(Shared:WaitForChild("Config"):WaitForChild("DeveloperProductConfig"))

local ClientRoot = script.Parent.Parent
local LuckyRollHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("LuckyRollHud"))
local InventoryHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("InventoryHud"))
local Sidebar = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sidebar"))
local Sfx = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sfx"))
local Notifier = require(ClientRoot:WaitForChild("UI"):WaitForChild("Notifier"))
local UnlockFx = require(ClientRoot:WaitForChild("UI"):WaitForChild("UnlockFx"))
local CosmeticCategories = require(ClientRoot:WaitForChild("UI"):WaitForChild("CosmeticCategories"))

local LuckyRollController = {}

local busy = false -- one roll round trip at a time (the Hud also locks during its animation)

-- Reveal fanfare per rarity - the sound IS the rarity's identity, so a
-- Mythic hit feels categorically different from a Common one.
local REVEAL_SOUND: { [string]: string } = {
	Common = "Unlock",
	Rare = "Unlock",
	Epic = "RollEpic",
	Legendary = "RollLegendary",
	Mythic = "RollMythic",
}

local function findItem(itemId: string)
	for _, item in ipairs(ShopConfig.ITEMS) do
		if item.Id == itemId then
			return item
		end
	end
	return nil
end

local function premiumProduct()
	for _, product in ipairs(DeveloperProductConfig.PRODUCTS) do
		if product.Id == "premium_roll" then
			return product
		end
	end
	return nil
end

-- "EQUIP NOW" on the unlock card: equips the fresh drop in one click
-- instead of routing the player through the Inventory menu.
local function equipNow(item)
	local ok, success, message = pcall(function()
		return Remotes.GetFunction("ShopEquip"):InvokeServer(item.Id)
	end)
	if ok and success then
		Sfx.Play("Equip")
		Notifier.Show(("Equipped %s!"):format(item.Name), "success")
	else
		Sfx.Play("Error")
		Notifier.Show(if ok and type(message) == "string" then message else "Could not equip - try your 🎒 Inventory", "error")
	end
end

-- The reveal at the reel animation's peak: the full UnlockFx moment, tiered
-- by rarity. Duplicates celebrate the coin conversion instead - every roll
-- pays out something.
local function reveal(result: { [string]: any })
	local item = findItem(result.ItemId)
	if not item then
		return
	end
	local info = RarityConfig.INFO[result.Rarity] or RarityConfig.INFO.Common

	if result.IsDuplicate then
		UnlockFx.Show({
			Icon = "💰", -- 🪙 doesn't render on Roblox
			Title = info.Label .. " DUPLICATE",
			ItemName = ("+%d Coins"):format(result.CoinsRefunded or 0),
			Subtitle = ("You already own %s - automatically converted to coins!"):format(item.Name),
			Accent = info.Color,
			Sound = "CoinGain",
		})
		return
	end

	UnlockFx.Show({
		Icon = CosmeticCategories.ICONS[item.Category] or "🎁",
		Title = info.Label .. "!",
		ItemName = item.Name,
		Subtitle = "Added to your 🎒 Inventory",
		Accent = info.Color,
		Sound = REVEAL_SOUND[result.Rarity] or "Unlock",
		ActionLabel = "EQUIP NOW",
		OnAction = function()
			equipNow(item)
		end,
		DurationSeconds = if result.Rarity == "Mythic" or result.Rarity == "Legendary" then 6 else 4,
	})
	InventoryHud.MarkNew(item.Id)
	Sidebar.SetBadge("Inventory", true)
end

local function playResult(result: { [string]: any })
	task.spawn(function()
		-- If a reel is already running (e.g. two Premium receipts resolving
		-- back to back), wait our turn instead of dropping the show - the
		-- item itself was already granted server-side either way.
		local deadline = os.clock() + 15
		while LuckyRollHud.IsRolling() and os.clock() < deadline do
			task.wait(0.25)
		end
		-- The Premium receipt path can resolve with the menu closed (or a
		-- while after the prompt) - bring the menu up so the reel has a stage.
		LuckyRollHud.Open()
		LuckyRollHud.PlayRollAnimation(result, function()
			reveal(result)
		end)
	end)
end

local function promptPremiumPurchase()
	local product = premiumProduct()
	-- ProductId 0 = not created in the Creator Dashboard yet; Roblox's own
	-- dialog for id 0 reads as "the game is broken", so show a friendly
	-- notice instead (same pattern as the Robux shop).
	if not product or not product.ProductId or product.ProductId <= 0 then
		Notifier.Show("Premium Rolls aren't purchasable yet - coming soon!", "info")
		return
	end
	MarketplaceService:PromptProductPurchase(player, product.ProductId)
end

local function onRoll(rollTypeId: string, category: string)
	if busy or LuckyRollHud.IsRolling() then
		return
	end
	busy = true
	task.spawn(function()
		-- pcall: a server-side error would otherwise throw here and surface
		-- as a silent broken button instead of feedback.
		local ok, result = pcall(function()
			return Remotes.GetFunction("LuckyRoll"):InvokeServer(rollTypeId, category)
		end)
		busy = false

		if not ok or type(result) ~= "table" then
			Sfx.Play("Error")
			Notifier.Show("Something went wrong - try again", "error")
			return
		end
		if result.NeedsPurchase then
			promptPremiumPurchase()
			return
		end
		if not result.Ok then
			Sfx.Play("Error")
			Notifier.Show(if type(result.Error) == "string" then result.Error else "Roll failed - try again", "error")
			return
		end
		playResult(result)
	end)
end

function LuckyRollController.Init()
	LuckyRollHud.Mount(onRoll)
	Sidebar.RegisterButton("Shop", LuckyRollHud.Toggle)

	Remotes.Get("PlayerDataUpdated").OnClientEvent:Connect(function(data)
		LuckyRollHud.SetOwned(data.Purchases or {})
		LuckyRollHud.SetRollCredits(data.RollCredits or 0)
	end)

	-- Premium results (fresh Robux purchases) resolve through ProcessReceipt
	-- server-side and arrive here instead of a RemoteFunction return.
	Remotes.Get("LuckyRollResult").OnClientEvent:Connect(function(result)
		if type(result) ~= "table" then
			return
		end
		if result.CreditGranted then
			-- The roll couldn't resolve right now (stale prompt / rejoin):
			-- the purchase banked a Premium Credit instead - celebrate it so
			-- the buyer knows nothing was lost.
			UnlockFx.Show({
				Icon = "🎟️",
				Title = "PREMIUM CREDIT!",
				ItemName = ("Premium Rolls: %d"):format(result.RollCredits or 1),
				Subtitle = "Redeem it from any category's PREMIUM button in 🎲 Lucky Rolls. Thanks for the support! 💚",
				Accent = Color3.fromRGB(56, 218, 112),
			})
		elseif result.Ok and result.ItemId then
			playResult(result)
		end
	end)
end

function LuckyRollController.Start() end

return LuckyRollController
