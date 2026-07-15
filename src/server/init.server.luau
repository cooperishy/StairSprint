-- Server entry point.
-- As Services are added under ./Services, require each one and add it to
-- the list below. Every Service gets Init() called first, then Start().
--
-- Each phase call is isolated with xpcall: one Service throwing must degrade
-- ONLY its own system, loudly, in the output - not kill every Service after
-- it in the list. (This codebase has been burned by exactly that before: an
-- unguarded DataStore call once crashed the whole boot chain. Module-load
-- errors are still fatal by nature; Init/Start errors no longer are.)

local Services = script:WaitForChild("Services")

local services = {
	-- MovementService first: the single owner of movement stats, everything
	-- else layers onto it.
	{ Name = "MovementService", Module = require(Services:WaitForChild("MovementService")) },
	{ Name = "PlayerCollisionService", Module = require(Services:WaitForChild("PlayerCollisionService")) },
	{ Name = "RoundService", Module = require(Services:WaitForChild("RoundService")) },
	{ Name = "StaircaseService", Module = require(Services:WaitForChild("StaircaseService")) },
	{ Name = "RaceProgressService", Module = require(Services:WaitForChild("RaceProgressService")) },
	{ Name = "RagdollService", Module = require(Services:WaitForChild("RagdollService")) },
	{ Name = "PlayerDataService", Module = require(Services:WaitForChild("PlayerDataService")) },
	{ Name = "RNGEventService", Module = require(Services:WaitForChild("RNGEventService")) },
	{ Name = "LeaderboardService", Module = require(Services:WaitForChild("LeaderboardService")) },
	{ Name = "ShopService", Module = require(Services:WaitForChild("ShopService")) },
	-- LuckyRollService before RobuxShopService: the Robux shop's receipt
	-- handler fulfills Premium Rolls through it.
	{ Name = "LuckyRollService", Module = require(Services:WaitForChild("LuckyRollService")) },
	{ Name = "GamepassService", Module = require(Services:WaitForChild("GamepassService")) },
	-- SlapHandService after ShopService/PlayerDataService: it reads the same
	-- owned/equipped cosmetic data to hand out race-scoped slap tools.
	{ Name = "SlapHandService", Module = require(Services:WaitForChild("SlapHandService")) },
	{ Name = "RobuxShopService", Module = require(Services:WaitForChild("RobuxShopService")) },
	{ Name = "DailyRewardService", Module = require(Services:WaitForChild("DailyRewardService")) },
	{ Name = "AdminService", Module = require(Services:WaitForChild("AdminService")) },
}

local function runPhase(phase: string)
	for _, entry in services do
		local handler = entry.Module[phase]
		if handler then
			local ok, err = xpcall(handler, debug.traceback)
			if not ok then
				warn(("[Server] %s.%s() failed - that system is degraded until the error below is fixed:\n%s"):format(
					entry.Name,
					phase,
					tostring(err)
				))
			end
		end
	end
end

runPhase("Init")
runPhase("Start")
