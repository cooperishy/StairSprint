--[[
	RobuxShopService

	Grants Developer Product purchases via MarketplaceService.ProcessReceipt
	- the one piece that was completely missing from the codebase before
	this: without it, Roblox has no way to confirm a Developer Product
	purchase, so it can never actually be fulfilled no matter what UI exists
	to prompt it.

	Gamepass purchase *prompts* are triggered directly from the client
	(RobuxShopController calls MarketplaceService:PromptGamePassPurchase) -
	that's standard/safe to do client-side since it only opens Roblox's own
	purchase dialog. GamepassService (unchanged) remains the sole owner of
	"what happens because you own a gamepass"; this Service never checks
	gamepass ownership itself.

	ProcessReceipt must be idempotent: Roblox retries a receipt until this
	returns PurchaseGranted, so a purchase could be delivered to this
	callback more than once. Processed PurchaseIds are recorded in a
	dedicated DataStore (guarded the same way PlayerDataService/
	LeaderboardService guard theirs - an outage degrades to "purchases may
	be re-granted on retry" instead of crashing).

	Requires MovementService and PlayerDataService one-directionally;
	neither requires this back.
]]

local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DeveloperProductConfig = require(Shared:WaitForChild("Config"):WaitForChild("DeveloperProductConfig"))

local MovementService = require(script.Parent:WaitForChild("MovementService"))
local PlayerDataService = require(script.Parent:WaitForChild("PlayerDataService"))
local LuckyRollService = require(script.Parent:WaitForChild("LuckyRollService"))

local RobuxShopService = {}

-- See PlayerDataService/LeaderboardService for the same pattern: DataStore
-- construction can throw synchronously if DataStores aren't available, so
-- it's guarded here too rather than left to crash this module's require().
local dataStoreOk, receiptStore = pcall(function()
	return DataStoreService:GetDataStore("ProcessedReceipts_v1")
end)
if not dataStoreOk then
	warn("[RobuxShopService] Receipt DataStore unavailable (" .. tostring(receiptStore) .. ") - purchases may be re-granted on retry.")
	receiptStore = nil
end

local activeBoosts: { [Player]: thread } = {}

-- // Helpers

local function findProduct(productId: number)
	for _, product in ipairs(DeveloperProductConfig.PRODUCTS) do
		if product.ProductId == productId then
			return product
		end
	end
	return nil
end

local function hasProcessedReceipt(purchaseId: string): boolean
	if not receiptStore then
		return false
	end
	local ok, result = pcall(function()
		return receiptStore:GetAsync(purchaseId)
	end)
	return ok and result == true
end

local function markReceiptProcessed(purchaseId: string)
	if not receiptStore then
		return
	end
	pcall(function()
		receiptStore:SetAsync(purchaseId, true)
	end)
end

-- // Fulfillment per product Kind

local function grantCoins(player: Player, product): boolean
	if not PlayerDataService.Get(player) then
		return false -- data not loaded yet; Roblox will retry
	end
	PlayerDataService.AddCoins(player, product.CoinAmount)
	-- Persist before the caller marks the receipt processed: if the server
	-- died between granting and the next autosave, the receipt would already
	-- read "processed" and the player would have paid Robux for nothing.
	PlayerDataService.SaveNow(player)
	return true
end

-- Applied through MovementService so the paid boost stacks with everything
-- else and survives respawns and round transitions for its full duration -
-- it used to write WalkSpeed directly, and any RNG speed event or the round's
-- movement lock silently erased what the player had just paid Robux for.
local function grantTemporaryBoost(player: Player, product): boolean
	local existingThread = activeBoosts[player]
	if existingThread then
		task.cancel(existingThread)
	end

	MovementService.SetSpeedBonus(player, "RobuxBoost", product.WalkSpeedBonus)

	activeBoosts[player] = task.delay(product.DurationSeconds, function()
		MovementService.SetSpeedBonus(player, "RobuxBoost", nil)
		activeBoosts[player] = nil
	end)

	return true
end

local function grantProduct(player: Player, product): boolean
	if product.Kind == "Coins" then
		return grantCoins(player, product)
	elseif product.Kind == "TemporaryBoost" then
		return grantTemporaryBoost(player, product)
	elseif product.Kind == "PremiumRoll" then
		-- LuckyRollService rolls in the category the buyer was viewing (or
		-- banks a Premium Credit) and persists via SaveNow before returning
		-- true - same crash-safety ordering as the coin packs.
		return LuckyRollService.FulfillPremiumPurchase(player)
	end
	warn("[RobuxShopService] product '" .. tostring(product.Id) .. "' has unknown Kind '" .. tostring(product.Kind) .. "'")
	return false
end

-- // Lifecycle

function RobuxShopService.Init()
	-- Config sanity check: surface placeholder ids in the server output
	-- instead of leaving buttons silently in "coming soon" mode - and call
	-- out the classic paste-into-the-wrong-field mistake by name (a numeric
	-- string in Id alongside a ProductId of 0 means the real id landed in
	-- the wrong column).
	local placeholders = {}
	for _, product in ipairs(DeveloperProductConfig.PRODUCTS) do
		if not product.ProductId or product.ProductId <= 0 then
			if tonumber(product.Id) then
				warn(("[RobuxShopService] '%s' has a numeric Id but ProductId = 0 - the real id was pasted into the Id field; it belongs in ProductId (DeveloperProductConfig)."):format(tostring(product.Id)))
			else
				table.insert(placeholders, tostring(product.Id))
			end
		end
	end
	if #placeholders > 0 then
		warn("[RobuxShopService] ProductId still 0 (buttons show 'coming soon') for: " .. table.concat(placeholders, ", "))
	end

	MarketplaceService.ProcessReceipt = function(receiptInfo)
		local player = Players:GetPlayerByUserId(receiptInfo.PlayerId)
		if not player then
			-- Player isn't in the server (left mid-purchase, cross-server
			-- purchase, etc.) - Roblox will represent the receipt later.
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		if hasProcessedReceipt(receiptInfo.PurchaseId) then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end

		local product = findProduct(receiptInfo.ProductId)
		if not product then
			warn("[RobuxShopService] receipt for unknown ProductId " .. tostring(receiptInfo.ProductId))
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		local granted = grantProduct(player, product)
		if not granted then
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end

		markReceiptProcessed(receiptInfo.PurchaseId)
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	Players.PlayerRemoving:Connect(function(player)
		local thread = activeBoosts[player]
		if thread then
			task.cancel(thread)
			activeBoosts[player] = nil
		end
	end)
end

function RobuxShopService.Start() end

return RobuxShopService
