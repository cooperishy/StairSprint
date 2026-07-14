--[[
	DailyRewardController

	Owns daily-reward client behavior: reads the DailyReward fields that
	arrive with the player's data (PlayerDataUpdated), computes the display
	state (claimable / streak / countdown), ticks it once a second into
	DailyRewardHud, and invokes ClaimDailyReward on claim. The server
	re-validates everything; a stale local countdown can never grant twice.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local DailyRewardConfig = require(Shared:WaitForChild("Config"):WaitForChild("DailyRewardConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local ClientRoot = script.Parent.Parent
local DailyRewardHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("DailyRewardHud"))
local Sidebar = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sidebar"))
local Sfx = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sfx"))
local Notifier = require(ClientRoot:WaitForChild("UI"):WaitForChild("Notifier"))
local UnlockFx = require(ClientRoot:WaitForChild("UI"):WaitForChild("UnlockFx"))

local DailyRewardController = {}

local latestDaily: { LastClaimAt: number, Streak: number }? = nil
local claiming = false

local function computeState()
	local daily = latestDaily
	if not daily then
		return nil
	end

	local now = os.time()
	local last = daily.LastClaimAt or 0
	local sinceLast = now - last

	local claimable = last == 0 or sinceLast >= DailyRewardConfig.CLAIM_COOLDOWN_SECONDS
	local streakActive = last > 0 and sinceLast <= DailyRewardConfig.STREAK_GRACE_SECONDS
	local nextDay = if streakActive then math.min(daily.Streak + 1, DailyRewardConfig.MAX_STREAK_DAYS) else 1

	return {
		Claimable = claimable,
		Streak = if streakActive then daily.Streak else 0,
		StreakActive = streakActive,
		NextDay = nextDay,
		NextReward = DailyRewardConfig.BASE_COINS + (nextDay - 1) * DailyRewardConfig.COINS_PER_STREAK_DAY,
		NextClaimIn = math.max(0, DailyRewardConfig.CLAIM_COOLDOWN_SECONDS - sinceLast),
	}
end

local function refreshHud()
	local state = computeState()
	if state then
		DailyRewardHud.SetState(state)
		-- The "claim ready!" attention badge lives on the sidebar's REWARDS
		-- button now that the menu is opened from there.
		Sidebar.SetBadge("DailyRewards", state.Claimable)
	end
end

local function onClaimClicked()
	if claiming then
		return
	end
	claiming = true

	task.spawn(function()
		-- pcall: if the server handler ever errors, InvokeServer throws on the
		-- client - without this the `claiming` flag stayed true forever and
		-- the claim button was permanently dead for the session.
		local ok, success, result = pcall(function()
			return Remotes.GetFunction("ClaimDailyReward"):InvokeServer()
		end)
		claiming = false
		if not ok then
			success, result = false, "Something went wrong - try again"
		end

		if success and type(result) == "table" then
			-- Full celebration card instead of a bare toast - claiming the
			-- daily reward is one of the game's core feel-good beats.
			UnlockFx.Show({
				Icon = "🎁",
				Title = "DAILY REWARD!",
				ItemName = ("+%d Coins"):format(result.Coins),
				Subtitle = ("Day %d streak - come back tomorrow to keep it going!"):format(result.Streak),
				Accent = Color3.fromRGB(255, 136, 42), -- the REWARDS button's orange
				Sound = "DailyReward",
			})
			-- The claim's data sync updates latestDaily via PlayerDataUpdated.
		else
			Sfx.Play("Error")
			Notifier.Show(if type(result) == "string" then result else "Could not claim reward", "error")
		end
	end)
end

function DailyRewardController.Init()
	DailyRewardHud.Mount(onClaimClicked)
	Sidebar.RegisterButton("DailyRewards", DailyRewardHud.Toggle)

	Remotes.Get("PlayerDataUpdated").OnClientEvent:Connect(function(data)
		if type(data.DailyReward) == "table" then
			latestDaily = data.DailyReward
			refreshHud()
		end
	end)
end

function DailyRewardController.Start()
	-- Once-a-second countdown tick. Cheap, and keeps the "NEXT IN h:mm:ss"
	-- button live without any server traffic.
	task.spawn(function()
		while true do
			task.wait(1)
			refreshHud()
		end
	end)
end

return DailyRewardController
