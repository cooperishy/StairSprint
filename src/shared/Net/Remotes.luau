--[[
	Central definition + accessor for every RemoteEvent/RemoteFunction.

	The server creates the actual Instances; the client waits for them.
	Both sides call Remotes.Get(name) / Remotes.GetFunction(name) to reach
	the same remote instead of poking string paths into ReplicatedStorage.

	To add a new remote: add its name to the relevant list below.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Remotes = {}

local EVENTS_FOLDER_NAME = "RemoteEvents"
local FUNCTIONS_FOLDER_NAME = "RemoteFunctions"

local REMOTE_EVENT_NAMES = {
	-- Handshake: the client fires this once after all its Controllers have
	-- connected their listeners. Server systems that broadcast state on
	-- transitions (PlayerDataService, RoundService) reply with a snapshot of
	-- the current state - without this, anything fired before the client
	-- finished loading (e.g. the initial PlayerDataUpdated) was simply lost.
	"ClientReady", -- client -> server: ()

	-- Round System
	"RoundStatusChanged", -- server -> client: (status: string, data: table?)
	"LobbyCountdownTick", -- server -> client: (secondsLeft: number) -- -1 means "waiting for players"
	"RaceCountdownTick", -- server -> client: (label: string) -- "3", "2", "1", "GO!"

	-- Player Data System
	"PlayerDataUpdated", -- server -> client: (data: table) -- the receiving player's own data
	"WinnerCelebration", -- server -> client (all): ({ winnerName, timeSeconds, coinsEarned, isNewBest }) -- fired by PlayerDataService right after awarding the winner; enriches the client's end-of-round ceremony card
	"ParticipationAwarded", -- server -> client (one): ({ Checkpoints: number, Coins: number }) -- end-of-round checkpoint participation coins for a NON-winner

	-- RNG Event System
	"RNGEventTriggered", -- server -> client: (name: string, durationSeconds: number, rarity: string)
	"RNGEventEnded", -- server -> client: ()

	-- Race Progress
	"RaceProgressUpdated", -- server -> client: (standings: { {name, percent} }, elapsedSeconds: number)

	-- Global announcements (admin-sent, cross-server via MessagingService)
	"GlobalAnnouncement", -- server -> client: (text: string, kind: string) -- kind "announce" | "event"
	"GlobalEventState", -- server -> client: (state: { name, description, durationSeconds? }?) -- nil = no global event active; drives the bottom-right info panel (also answers ClientReady)

	-- Lucky Rolls: the Premium (Robux) path resolves asynchronously through
	-- ProcessReceipt, so its roll result arrives over this event instead of
	-- the LuckyRoll RemoteFunction's return value.
	"LuckyRollResult", -- server -> client: (result: table) -- same shape as the LuckyRoll return

	-- Slap Hands: fired to the swinging player when the server ACCEPTS a
	-- swing, so the cooldown chip counts down from the true server value.
	-- Purely visual - the cooldown itself is enforced server-side.
	"SlapHandCooldown", -- server -> client: (itemId: string, cooldownSeconds: number)
}

local REMOTE_FUNCTION_NAMES = {
	-- Cosmetics (equipping lives in the Inventory; acquisition is Lucky Rolls)
	"ShopEquip", -- client -> server -> client: (itemId: string) -> (success: boolean, message: string)
	-- Direct coin purchase, ONLY for items with a CoinPrice in ShopConfig
	-- (currently just the Basic Slap Hand) - everything else stays
	-- roll/gamepass/admin-only. Server-validated in ShopService.
	"PurchaseWithCoins", -- client -> server -> client: (itemId: string) -> (success: boolean, message: string)
	"LuckyRoll", -- client -> server -> client: (rollTypeId: string, category: string) -> (result: table) -- { Ok, ItemId?, Rarity?, IsDuplicate?, CoinsRefunded?, NeedsPurchase?, Error? }

	-- Settings
	"UpdateSetting", -- client -> server -> client: (key: string, value: boolean) -> (success: boolean)

	-- Daily Rewards
	"ClaimDailyReward", -- client -> server -> client: () -> (success: boolean, result: { Coins: number, Streak: number } | string)

	-- Admin panel (server-authoritative: AdminService re-verifies the
	-- caller's UserId on every single invoke - the client UI is convenience,
	-- never security)
	"AdminCheck", -- client -> server -> client: () -> (isAdmin: boolean)
	"AdminCommand", -- client -> server -> client: (action: string, payload: table?) -> (success: boolean, result: string | table)
}

local eventsFolder: Folder = nil
local functionsFolder: Folder = nil

local function getEventsFolder(): Folder
	if eventsFolder then
		return eventsFolder
	end

	if RunService:IsServer() then
		eventsFolder = Instance.new("Folder")
		eventsFolder.Name = EVENTS_FOLDER_NAME
		eventsFolder.Parent = script.Parent

		for _, name in ipairs(REMOTE_EVENT_NAMES) do
			local remote = Instance.new("RemoteEvent")
			remote.Name = name
			remote.Parent = eventsFolder
		end
	else
		eventsFolder = script.Parent:WaitForChild(EVENTS_FOLDER_NAME) :: Folder
	end

	return eventsFolder
end

local function getFunctionsFolder(): Folder
	if functionsFolder then
		return functionsFolder
	end

	if RunService:IsServer() then
		functionsFolder = Instance.new("Folder")
		functionsFolder.Name = FUNCTIONS_FOLDER_NAME
		functionsFolder.Parent = script.Parent

		for _, name in ipairs(REMOTE_FUNCTION_NAMES) do
			local remote = Instance.new("RemoteFunction")
			remote.Name = name
			remote.Parent = functionsFolder
		end
	else
		functionsFolder = script.Parent:WaitForChild(FUNCTIONS_FOLDER_NAME) :: Folder
	end

	return functionsFolder
end

function Remotes.Get(name: string): RemoteEvent
	local remote = getEventsFolder():WaitForChild(name)
	assert(remote:IsA("RemoteEvent"), name .. " is not a RemoteEvent")
	return remote
end

function Remotes.GetFunction(name: string): RemoteFunction
	local remote = getFunctionsFolder():WaitForChild(name)
	assert(remote:IsA("RemoteFunction"), name .. " is not a RemoteFunction")
	return remote
end

return Remotes
