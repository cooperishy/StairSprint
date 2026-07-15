--[[
	LuckyRollService

	The cosmetic acquisition system: players never buy cosmetics directly -
	they open Lucky Rolls (LuckyRollConfig.ROLL_TYPES) inside a category, and
	the server draws a rarity from the roll type's weight table, then an item
	uniformly within that rarity's pool.

	Pools deliberately EXCLUDE ExclusiveToPass items (VIP set, Rainbow
	Cosmetic Pack - those belong to their gamepass) and Exclusive-rarity
	items (Admin Panel grants only). Mythic items DO roll, extremely rarely.

	Duplicates are never granted twice: rolling an owned item auto-converts
	into coins scaled by rarity (RarityConfig.INFO[rarity].DuplicateCoins),
	so every roll pays out something.

	Payment paths:
	- Basic/Lucky: coins, checked and deducted here.
	- Premium: a Robux Developer Product ("premium_roll"). The client asks
	  this service first; with a banked credit (data.RollCredits) the roll
	  happens immediately, otherwise the invoke returns NeedsPurchase and
	  records which category the player wanted. RobuxShopService's
	  ProcessReceipt then calls FulfillPremiumPurchase: if the pending
	  category is still known the roll runs NOW and the result reaches the
	  client over the LuckyRollResult remote; if not (rejoin, cross-server
	  receipt retry) the purchase banks a Premium Credit instead - a paid
	  roll is never lost. Everything a receipt grants is persisted via
	  SaveNow BEFORE ProcessReceipt marks the receipt processed.

	Mutates the same cached data table PlayerDataService owns (Purchases /
	Coins / RollCredits), so autosave/leave/close saves pick everything up.
	Requires only PlayerDataService; nothing requires this back except
	RobuxShopService's receipt hook.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("ShopConfig"))
local RarityConfig = require(Shared:WaitForChild("Config"):WaitForChild("RarityConfig"))
local LuckyRollConfig = require(Shared:WaitForChild("Config"):WaitForChild("LuckyRollConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local PlayerDataService = require(script.Parent:WaitForChild("PlayerDataService"))

local LuckyRollService = {}

local random = Random.new()

-- Premium purchases remember which category to roll in (session-only).
local pendingPremium: { [Player]: { Category: string, At: number } } = {}
local lastRollAt: { [Player]: number } = {}

-- // Config lookups

local function findRollType(rollTypeId: string)
	for _, rollType in ipairs(LuckyRollConfig.ROLL_TYPES) do
		if rollType.Id == rollTypeId then
			return rollType
		end
	end
	return nil
end

-- Valid categories are derived from the item library itself, so adding a
-- category never needs a change here.
local function isValidCategory(category: string): boolean
	for _, item in ipairs(ShopConfig.ITEMS) do
		if item.Category == category then
			return true
		end
	end
	return false
end

-- Rollable = false covers items sold outside the roll system entirely (the
-- Slap Hands: coin-priced or gamepass troll items) - without it a forged
-- LuckyRoll("Basic", "Troll") invoke could roll a 2000-coin item for 100.
local function isRollable(item): boolean
	return item.ExclusiveToPass == nil and item.Rarity ~= "Exclusive" and item.Rollable ~= false
end

-- Rollable items of one category, bucketed by rarity.
local function buildPool(category: string): { [string]: { any } }
	local pool = {}
	for _, item in ipairs(ShopConfig.ITEMS) do
		if item.Category == category and isRollable(item) then
			local bucket = pool[item.Rarity or "Common"]
			if not bucket then
				bucket = {}
				pool[item.Rarity or "Common"] = bucket
			end
			table.insert(bucket, item)
		end
	end
	return pool
end

-- // The roll itself

-- Weighted rarity draw over the buckets that actually contain items; a
-- rarity with an empty bucket donates its weight DOWNWARD (Mythic -> ...)
-- so odds published in the config are never silently better than reality.
local function drawRarity(weights: { [string]: number }, pool: { [string]: { any } }): string?
	local total = 0
	local available: { { Rarity: string, Weight: number } } = {}
	local carried = 0

	-- Walk high -> low so an empty high tier's weight rolls down into the
	-- next populated tier below it.
	for i = #RarityConfig.ORDER, 1, -1 do
		local rarity = RarityConfig.ORDER[i]
		local weight = weights[rarity]
		if weight and weight > 0 then
			if pool[rarity] and #pool[rarity] > 0 then
				local effective = weight + carried
				carried = 0
				table.insert(available, { Rarity = rarity, Weight = effective })
				total += effective
			else
				carried += weight
			end
		end
	end
	-- Any weight still carried (every LOWER tier empty too) lands on the
	-- lowest populated tier, if there is one.
	if carried > 0 and #available > 0 then
		available[#available].Weight += carried
		total += carried
	end

	if total <= 0 then
		return nil
	end
	local pick = random:NextNumber() * total
	for _, entry in ipairs(available) do
		pick -= entry.Weight
		if pick <= 0 then
			return entry.Rarity
		end
	end
	return available[#available].Rarity
end

-- Runs one paid-for roll and applies its outcome to the player's data.
-- Payment must already be settled by the caller. Returns the result table
-- shared by the LuckyRoll RemoteFunction return and the LuckyRollResult
-- remote (Premium receipt path).
local function executeRoll(player: Player, rollType, category: string): { [string]: any }
	local data = PlayerDataService.Get(player)
	if not data then
		return { Ok = false, Error = "Data not loaded yet" }
	end

	local pool = buildPool(category)
	local rarity = drawRarity(rollType.Weights, pool)
	local bucket = rarity and pool[rarity]
	if not rarity or not bucket or #bucket == 0 then
		return { Ok = false, Error = "Nothing to roll in that category" }
	end

	local item = bucket[random:NextInteger(1, #bucket)]
	local isDuplicate = table.find(data.Purchases, item.Id) ~= nil
	local coinsRefunded = 0

	if isDuplicate then
		local info = RarityConfig.INFO[rarity]
		coinsRefunded = (info and info.DuplicateCoins) or 0
		if coinsRefunded > 0 then
			PlayerDataService.AddCoins(player, coinsRefunded)
		end
	else
		table.insert(data.Purchases, item.Id)
		PlayerDataService.Sync(player)
	end

	print(("[LuckyRollService] %s rolled %s (%s %s, %s)%s"):format(
		player.Name,
		item.Id,
		rarity,
		category,
		rollType.Id,
		if isDuplicate then (" - duplicate, +%d coins"):format(coinsRefunded) else ""
	))

	return {
		Ok = true,
		RollType = rollType.Id,
		Category = category,
		ItemId = item.Id,
		Rarity = rarity,
		IsDuplicate = isDuplicate,
		CoinsRefunded = coinsRefunded,
	}
end

-- // Remote handler (Basic/Lucky coins + Premium credit/purchase kickoff)

local function onLuckyRoll(player: Player, rollTypeId: any, category: any): { [string]: any }
	if type(rollTypeId) ~= "string" or type(category) ~= "string" then
		return { Ok = false, Error = "Bad request" }
	end
	local rollType = findRollType(rollTypeId)
	if not rollType or not isValidCategory(category) then
		return { Ok = false, Error = "Unknown roll or category" }
	end

	local data = PlayerDataService.Get(player)
	if not data then
		return { Ok = false, Error = "Data not loaded yet" }
	end

	-- Spam guard; the client also locks its UI for the full reveal.
	local now = os.clock()
	local last = lastRollAt[player]
	if last and now - last < LuckyRollConfig.MIN_SECONDS_BETWEEN_ROLLS then
		return { Ok = false, Error = "Rolling too fast!" }
	end
	lastRollAt[player] = now

	if rollType.CostCoins then
		if data.Coins < rollType.CostCoins then
			return { Ok = false, Error = ("Not enough coins - a %s costs %d coins"):format(rollType.Name, rollType.CostCoins) }
		end
		PlayerDataService.AddCoins(player, -rollType.CostCoins)
		return executeRoll(player, rollType, category)
	end

	-- Premium: spend a banked credit if there is one, otherwise tell the
	-- client to prompt the Robux purchase and remember the category so the
	-- receipt can roll in it.
	if (data.RollCredits or 0) > 0 then
		data.RollCredits -= 1
		PlayerDataService.Sync(player)
		return executeRoll(player, rollType, category)
	end

	pendingPremium[player] = { Category = category, At = now }
	return { Ok = false, NeedsPurchase = true }
end

-- // Premium receipt fulfillment (called by RobuxShopService.ProcessReceipt)

-- Must return true only once the outcome is durably saved - the caller
-- marks the receipt processed right after, and a crash in between must not
-- eat a paid roll.
function LuckyRollService.FulfillPremiumPurchase(player: Player): boolean
	local data = PlayerDataService.Get(player)
	if not data then
		return false -- data not loaded; Roblox retries the receipt
	end

	local premiumType = findRollType("Premium")
	local pending = pendingPremium[player]
	pendingPremium[player] = nil

	local result = nil
	if
		premiumType
		and pending
		and os.clock() - pending.At <= LuckyRollConfig.PREMIUM_PENDING_TIMEOUT_SECONDS
		and isValidCategory(pending.Category)
	then
		result = executeRoll(player, premiumType, pending.Category)
	end

	if not result or not result.Ok then
		-- No usable pending roll (stale prompt, rejoin, receipt retried on
		-- another server): bank the purchase as a Premium Credit instead.
		data.RollCredits = (data.RollCredits or 0) + 1
		PlayerDataService.Sync(player)
		result = { Ok = true, CreditGranted = true, RollCredits = data.RollCredits }
		print(("[LuckyRollService] %s banked a Premium Credit (now %d)"):format(player.Name, data.RollCredits))
	end

	PlayerDataService.SaveNow(player)
	Remotes.Get("LuckyRollResult"):FireClient(player, result)
	return true
end

-- // Lifecycle

function LuckyRollService.Init()
	Remotes.GetFunction("LuckyRoll").OnServerInvoke = onLuckyRoll

	Players.PlayerRemoving:Connect(function(player)
		pendingPremium[player] = nil
		lastRollAt[player] = nil
	end)
end

function LuckyRollService.Start() end

return LuckyRollService
