--[[
	GamepassBillboardController

	Behavior for the lobby's interactive gamepass billboard (see
	UI/GamepassBillboardHud for the rendering; BillboardShopConfig for the
	catalog). Owns:

	- the per-player cycle position (client-side state, so one player's
	  browsing never affects another's board),
	- live Robux prices via MarketplaceService:GetProductInfo() - never
	  hardcoded, so Creator Hub price changes show up automatically; a
	  failed lookup shows "Price unavailable" and is retried on the next
	  visit to that item, and the board stays fully usable either way,
	- gamepass ownership (checked per pass, cached; OWNED passes are never
	  prompted; the 5-Minute Speed Boost is a repeatable developer product
	  and deliberately has NO owned state),
	- purchase prompts: PromptGamePassPurchase for passes,
	  PromptProductPurchase for developer products - one prompt at a time
	  (token-guarded debounce, released by the Prompt*Finished events with
	  a timeout failsafe), so click-spam can't stack prompts.

	Deliberately integrates with, and does not replace, the existing
	purchase plumbing: pass effects/grants stay with GamepassService,
	product fulfillment with RobuxShopService.ProcessReceipt, and the
	post-purchase celebration cards with RobuxShopController - all keyed on
	the same numeric ids this billboard prompts.
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local player = Players.LocalPlayer

local Shared = ReplicatedStorage:WaitForChild("Shared")
local BillboardShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("BillboardShopConfig"))

local ClientRoot = script.Parent.Parent
local GamepassBillboardHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("GamepassBillboardHud"))

local GamepassBillboardController = {}

local ITEMS = BillboardShopConfig.ITEMS

local PRICE_RETRY_SECONDS = 30 -- how long a failed price lookup is remembered before re-requesting
local PROMPT_FAILSAFE_SECONDS = 12 -- releases the prompt lock if no Finished event ever arrives

local index = 1
local mounted = false

-- Caches keyed by PurchaseId. Successes are permanent for the session;
-- failures are only remembered briefly (priceFailedAt) so a flaky lookup
-- retries instead of showing "Price unavailable" forever.
local priceCache: { [number]: string } = {}
local priceInFlight: { [number]: boolean } = {}
local priceFailedAt: { [number]: number } = {}
local ownedCache: { [number]: boolean } = {}
local ownershipInFlight: { [number]: boolean } = {}

-- One purchase prompt at a time. The token invalidates stale failsafe
-- timers: only the delay belonging to the CURRENT prompt may clear the lock.
local promptPending = false
local promptToken = 0

local function currentItem()
	return ITEMS[index]
end

local function currentView(): GamepassBillboardHud.View
	local item = currentItem()
	local isPass = item.PurchaseType == "GamePass"
	local priceText = priceCache[item.PurchaseId]
	if not priceText then
		priceText = if priceFailedAt[item.PurchaseId] then "Price unavailable" else "…"
	end
	return {
		Name = item.Name,
		ImageId = item.ImageId,
		KindText = if isPass then "GAME PASS • one-time purchase" else "BOOST • buy as often as you like",
		PriceText = priceText,
		Owned = isPass and ownedCache[item.PurchaseId] == true,
		Index = index,
	}
end

local function renderCurrent(direction: number?)
	GamepassBillboardHud.Render(currentView(), direction)
end

-- // Async item data (prices + ownership)
--
-- Each fetch re-renders IF the item is still the one on screen, so slow
-- web calls can never overwrite a different item's display.

local function fetchPrice(item)
	if priceCache[item.PurchaseId] or priceInFlight[item.PurchaseId] then
		return
	end
	local failedAt = priceFailedAt[item.PurchaseId]
	if failedAt and os.clock() - failedAt < PRICE_RETRY_SECONDS then
		return
	end
	priceInFlight[item.PurchaseId] = true

	task.spawn(function()
		local infoType = if item.PurchaseType == "GamePass" then Enum.InfoType.GamePass else Enum.InfoType.Product
		local ok, info = pcall(function()
			return MarketplaceService:GetProductInfo(item.PurchaseId, infoType)
		end)
		priceInFlight[item.PurchaseId] = nil

		if ok and info and info.PriceInRobux then
			priceCache[item.PurchaseId] = tostring(info.PriceInRobux) .. " R$" -- same format as the Robux shop menu
			priceFailedAt[item.PurchaseId] = nil
		else
			priceFailedAt[item.PurchaseId] = os.clock()
			warn(("[GamepassBillboard] GetProductInfo failed for %s (%d): %s - showing 'Price unavailable', retrying in %ds"):format(
				item.Name,
				item.PurchaseId,
				if ok then "no price in product info" else tostring(info),
				PRICE_RETRY_SECONDS
			))
		end
		if currentItem() == item then
			renderCurrent()
		end
	end)
end

local function fetchOwnership(item)
	if item.PurchaseType ~= "GamePass" then
		return -- repeatable developer product: never owned by design
	end
	if ownedCache[item.PurchaseId] ~= nil or ownershipInFlight[item.PurchaseId] then
		return
	end
	ownershipInFlight[item.PurchaseId] = true

	task.spawn(function()
		local ok, owns = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(player.UserId, item.PurchaseId)
		end)
		ownershipInFlight[item.PurchaseId] = nil

		if ok then
			ownedCache[item.PurchaseId] = owns == true
		else
			-- Unknown ownership degrades to "buyable": PromptGamePassPurchase
			-- itself refuses to sell an owned pass, so the worst case is a
			-- harmless prompt, never a double charge.
			warn(("[GamepassBillboard] UserOwnsGamePassAsync failed for %s (%d): %s"):format(
				item.Name,
				item.PurchaseId,
				tostring(owns)
			))
		end
		if currentItem() == item then
			renderCurrent()
		end
	end)
end

-- // Interaction

local function onCycle(direction: number)
	if GamepassBillboardHud.IsTransitioning() then
		return -- arrow mashing waits for the current transition
	end
	-- Wrapping cycle: right on the last item loops to the first, left on
	-- the first loops to the last.
	index = (index - 1 + direction) % #ITEMS + 1
	renderCurrent(direction)
	fetchPrice(currentItem())
	fetchOwnership(currentItem())
end

local function onBuy()
	local item = currentItem()
	if promptPending then
		return -- one prompt at a time; released by Prompt*Finished below
	end
	if item.PurchaseType == "GamePass" and ownedCache[item.PurchaseId] then
		return -- never prompt a pass the player already owns
	end

	promptPending = true
	promptToken += 1
	local token = promptToken

	local ok, err = pcall(function()
		if item.PurchaseType == "GamePass" then
			MarketplaceService:PromptGamePassPurchase(player, item.PurchaseId)
		else
			MarketplaceService:PromptProductPurchase(player, item.PurchaseId)
		end
	end)
	if not ok then
		warn(("[GamepassBillboard] purchase prompt failed for %s (%d): %s"):format(item.Name, item.PurchaseId, tostring(err)))
		promptPending = false
		return
	end

	-- Failsafe: if the Finished event never fires (prompt dismissed in an
	-- edge case the events miss), don't leave the board locked forever.
	-- The token check means an OLD prompt's timer can't unlock a NEW one.
	task.delay(PROMPT_FAILSAFE_SECONDS, function()
		if promptToken == token then
			promptPending = false
		end
	end)
end

-- // Lifecycle

function GamepassBillboardController.Init()
	-- The physical board is declared in default.project.json; if someone
	-- deletes it the billboard quietly doesn't exist for this session
	-- (with a warning) instead of erroring the controller chain. The wait
	-- runs off-thread so a missing part can't stall other controllers or
	-- the ClientReady handshake.
	task.spawn(function()
		local lobby = Workspace:WaitForChild("Lobby", 15)
		local part = lobby and lobby:WaitForChild(BillboardShopConfig.BILLBOARD_PART_NAME, 15)
		if not part or not part:IsA("BasePart") then
			warn(("[GamepassBillboard] missing 'Workspace.Lobby.%s' (declared in default.project.json) - billboard disabled this session"):format(
				BillboardShopConfig.BILLBOARD_PART_NAME
			))
			return
		end

		mounted = true
		GamepassBillboardHud.Mount(part, #ITEMS, {
			OnCycle = onCycle,
			OnBuy = onBuy,
		})
		renderCurrent()

		-- Warm every item's price + ownership in the background, gently
		-- staggered (each fetch re-renders the board if its item is the
		-- one on screen).
		for _, item in ipairs(ITEMS) do
			fetchPrice(item)
			fetchOwnership(item)
			task.wait(0.15)
		end
	end)

	-- Prompt lifecycle: release the debounce, and flip a freshly bought
	-- pass to OWNED immediately (also re-rendered if it's on screen).
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(purchaser: Player, gamePassId: number, wasPurchased: boolean)
		if purchaser ~= player then
			return
		end
		promptToken += 1
		promptPending = false
		if wasPurchased then
			ownedCache[gamePassId] = true
		end
		if mounted and currentItem().PurchaseId == gamePassId then
			renderCurrent()
		end
	end)
	MarketplaceService.PromptProductPurchaseFinished:Connect(function(userId: number, _productId: number, _wasPurchased: boolean)
		if userId ~= player.UserId then
			return
		end
		-- Repeatable product: no owned state to update, just unlock buying.
		promptToken += 1
		promptPending = false
	end)
end

function GamepassBillboardController.Start() end

return GamepassBillboardController
