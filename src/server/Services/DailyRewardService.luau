--[[
	DailyRewardService

	One coin reward per 24 hours with a login streak, over the
	ClaimDailyReward RemoteFunction. All state lives inside the player's
	existing data table (DailyReward = { LastClaimAt, Streak }), so it
	saves/loads/autosaves through PlayerDataService like everything else -
	no separate DataStore.

	Rules (tunables in DailyRewardConfig):
	- A claim is allowed once CLAIM_COOLDOWN_SECONDS have passed since the
	  last one. The timestamp check IS the duplicate-claim guard: the first
	  claim writes LastClaimAt, so a second request (double-click, repeat
	  fire) fails the cooldown check.
	- Claiming within STREAK_GRACE_SECONDS of the previous claim continues
	  the streak (capped at MAX_STREAK_DAYS); any longer and it resets to 1.
	- Reward = BASE_COINS + (streak - 1) * COINS_PER_STREAK_DAY.

	The client never computes anything authoritative - it renders countdown
	and streak from the same data fields and the server re-validates every
	claim.

	Requires PlayerDataService only; nothing requires this back.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DailyRewardConfig = require(Shared:WaitForChild("Config"):WaitForChild("DailyRewardConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local PlayerDataService = require(script.Parent:WaitForChild("PlayerDataService"))

local DailyRewardService = {}

local function onClaim(player: Player): (boolean, any)
	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Data not loaded yet"
	end

	local daily = data.DailyReward
	local now = os.time()
	local sinceLast = now - daily.LastClaimAt

	if daily.LastClaimAt > 0 and sinceLast < DailyRewardConfig.CLAIM_COOLDOWN_SECONDS then
		return false, "Reward not ready yet"
	end

	local streak = 1
	if daily.LastClaimAt > 0 and sinceLast <= DailyRewardConfig.STREAK_GRACE_SECONDS then
		streak = math.min(daily.Streak + 1, DailyRewardConfig.MAX_STREAK_DAYS)
	end

	daily.LastClaimAt = now
	daily.Streak = streak

	local reward = DailyRewardConfig.BASE_COINS + (streak - 1) * DailyRewardConfig.COINS_PER_STREAK_DAY
	-- AddCoins also fires DataChanged/PlayerDataUpdated, pushing the new
	-- DailyReward fields (mutated above on the same cached table) to the
	-- client in the same sync.
	PlayerDataService.AddCoins(player, reward)
	-- Persist immediately (in the background): a server crash before the next
	-- autosave must not roll LastClaimAt back and hand out a second claim.
	task.spawn(PlayerDataService.SaveNow, player)

	print(("[DailyRewardService] %s claimed day %d (+%d coins)"):format(player.Name, streak, reward))
	return true, { Coins = reward, Streak = streak }
end

function DailyRewardService.Init()
	Remotes.GetFunction("ClaimDailyReward").OnServerInvoke = onClaim
end

function DailyRewardService.Start() end

return DailyRewardService
