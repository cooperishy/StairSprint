--[[
	InventoryController

	Owns inventory behavior: populates InventoryHud with the item catalog
	(rows stay hidden until owned), tracks the player's own data (via
	PlayerDataUpdated) to know what's owned/equipped, and calls the
	ShopEquip RemoteFunction on clicks. ShopEquip is a server-side toggle -
	clicking the equipped item unequips it - and enforces one item per
	category, so this controller never computes anything authoritative.
	Registered on the sidebar's INVENTORY button. InventoryHud only renders.

	The TROLL tab (Slap Hands) doubles as their shop: unowned troll items
	show a price button instead of hiding. A CoinPrice item buys over the
	PurchaseWithCoins RemoteFunction (server-validated; success gets the
	UnlockFx celebration with an EQUIP NOW shortcut); an ExclusiveToPass
	item prompts its gamepass purchase (MarketplaceService client prompt -
	safe, the grant is server-side in GamepassService), with the standard
	"coming soon" notice while its GamepassId is still the 0 placeholder.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local ShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("ShopConfig"))
local GamepassConfig = require(Shared:WaitForChild("Config"):WaitForChild("GamepassConfig"))
local RarityConfig = require(Shared:WaitForChild("Config"):WaitForChild("RarityConfig"))

local ClientRoot = script.Parent.Parent
local InventoryHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("InventoryHud"))
local Sidebar = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sidebar"))
local Sfx = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sfx"))
local Notifier = require(ClientRoot:WaitForChild("UI"):WaitForChild("Notifier"))
local UnlockFx = require(ClientRoot:WaitForChild("UI"):WaitForChild("UnlockFx"))
local CosmeticCategories = require(ClientRoot:WaitForChild("UI"):WaitForChild("CosmeticCategories"))

local InventoryController = {}

local currentData: { [string]: any }? = nil

local function findPass(passId: string)
	for _, pass in ipairs(GamepassConfig.PASSES) do
		if pass.Id == passId then
			return pass
		end
	end
	return nil
end

local function formatCoinPrice(price: number): string
	-- 2000 -> "2,000". 💰 not 🪙: the coin emoji is newer Unicode than the
	-- engine's emoji set and renders as a box (see Theme.CreateCoinIcon).
	local formatted = tostring(price):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
	return "💰 " .. formatted
end

local function refreshStates()
	if not currentData then
		return
	end
	for _, item in ipairs(ShopConfig.ITEMS) do
		local owned = table.find(currentData.Purchases, item.Id) ~= nil
		local equipped = currentData.Cosmetics.Equipped[item.Category] == item.Id
		if equipped then
			InventoryHud.UpdateItemState(item.Id, "Equipped")
		elseif owned then
			InventoryHud.UpdateItemState(item.Id, "Owned")
		elseif item.CoinPrice then
			InventoryHud.UpdateItemState(item.Id, "Buy", formatCoinPrice(item.CoinPrice))
		elseif item.ExclusiveToPass and item.Category == "Troll" then
			-- Gamepass troll items are advertised on their tab; the other
			-- pass exclusives (VIP set, Rainbow pack) keep their classic
			-- hidden-until-granted behavior.
			InventoryHud.UpdateItemState(item.Id, "Buy", "R$  BUY")
		else
			InventoryHud.UpdateItemState(item.Id, "Hidden")
		end
	end
end

local function equipItem(item)
	-- pcall: a server-side error in the handler would otherwise throw here
	-- and surface as a silent broken button instead of feedback.
	local ok, success, message = pcall(function()
		return Remotes.GetFunction("ShopEquip"):InvokeServer(item.Id)
	end)
	if not ok then
		success, message = false, "Something went wrong - try again"
	end

	if not success then
		Sfx.Play("Error")
		Notifier.Show(message, "error")
	else
		-- The server's message starts with "Equipped" or "Unequipped",
		-- which tells us which sound fits.
		Sfx.Play(if message:match("^Unequipped") then "Unequip" else "Equip")
		Notifier.Show(message, "info")
	end
end

local function buyWithCoins(item)
	local ok, success, message = pcall(function()
		return Remotes.GetFunction("PurchaseWithCoins"):InvokeServer(item.Id)
	end)
	if not ok then
		success, message = false, "Something went wrong - try again"
	end

	if not success then
		Sfx.Play("Error")
		Notifier.Show(message, "error")
		return
	end

	-- The data sync flips the row to Owned; celebrate with the standard
	-- unlock card, with an equip shortcut so the purchase is one click from
	-- being active next race.
	local rarityInfo = RarityConfig.INFO[item.Rarity or "Common"]
	UnlockFx.Show({
		Icon = CosmeticCategories.ICONS[item.Category] or "🛍️",
		Title = "UNLOCKED!",
		ItemName = item.Name,
		Subtitle = item.Description or message,
		Accent = rarityInfo and rarityInfo.Color or nil,
		ActionLabel = "EQUIP NOW",
		OnAction = function()
			equipItem(item)
		end,
	})
end

local function promptGamepass(item)
	local pass = findPass(item.ExclusiveToPass)
	if not pass or not pass.GamepassId or pass.GamepassId <= 0 then
		-- Placeholder id: prompting Roblox's dialog for id 0 pops a scary
		-- engine error - show the friendly notice instead (same rule as the
		-- Robux shop).
		Notifier.Show("This item isn't purchasable yet - coming soon!", "info")
		return
	end
	-- Safe client-side: this only opens Roblox's purchase dialog. The grant
	-- itself happens server-side (GamepassService ownership check), and the
	-- post-purchase celebration comes from RobuxShopController's existing
	-- PromptGamePassPurchaseFinished listener.
	MarketplaceService:PromptGamePassPurchase(player, pass.GamepassId)
end

local function onAction(item)
	local owned = currentData and table.find(currentData.Purchases, item.Id) ~= nil
	if owned then
		equipItem(item)
	elseif item.CoinPrice then
		buyWithCoins(item)
	elseif item.ExclusiveToPass then
		promptGamepass(item)
	else
		equipItem(item) -- server answers "Not owned" with proper feedback
	end
end

function InventoryController.Init()
	InventoryHud.Mount()
	InventoryHud.SetItems(ShopConfig.ITEMS, onAction)
	Sidebar.RegisterButton("Inventory", function()
		InventoryHud.Toggle()
		-- Opening the menu acknowledges the sidebar's "new items" badge; the
		-- NEW! chips on the rows themselves stay until each item is equipped.
		Sidebar.SetBadge("Inventory", false)
	end)

	Remotes.Get("PlayerDataUpdated").OnClientEvent:Connect(function(data)
		currentData = data
		refreshStates()
	end)
end

function InventoryController.Start() end

return InventoryController
