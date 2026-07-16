-- Client entry point.
-- As Controllers are added under ./Controllers, require each one and add it
-- to the list below. Every Controller gets Init() called first, then Start().
--
-- Each phase call is isolated with xpcall: one controller throwing must
-- degrade ONLY its own feature, loudly, in the output. Before this, a single
-- error early in the chain silently killed every controller after it (empty
-- menus, unpopulated shops, dead buttons) AND the ClientReady handshake -
-- the exact "everything is mysteriously blank" failure mode.

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Controllers = script:WaitForChild("Controllers")
local Remotes = require(ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Net"):WaitForChild("Remotes"))

local controllers = {
	{ Name = "RoundController", Module = require(Controllers:WaitForChild("RoundController")) },
	{ Name = "PlayerDataController", Module = require(Controllers:WaitForChild("PlayerDataController")) },
	{ Name = "EventController", Module = require(Controllers:WaitForChild("EventController")) },
	{ Name = "LuckyRollController", Module = require(Controllers:WaitForChild("LuckyRollController")) },
	{ Name = "InventoryController", Module = require(Controllers:WaitForChild("InventoryController")) },
	{ Name = "RaceProgressController", Module = require(Controllers:WaitForChild("RaceProgressController")) },
	{ Name = "SlapHandController", Module = require(Controllers:WaitForChild("SlapHandController")) },
	{ Name = "RobuxShopController", Module = require(Controllers:WaitForChild("RobuxShopController")) },
	{ Name = "GamepassBillboardController", Module = require(Controllers:WaitForChild("GamepassBillboardController")) },
	-- MusicController before SettingsController: settings push into it on Init.
	{ Name = "MusicController", Module = require(Controllers:WaitForChild("MusicController")) },
	{ Name = "SettingsController", Module = require(Controllers:WaitForChild("SettingsController")) },
	{ Name = "DailyRewardController", Module = require(Controllers:WaitForChild("DailyRewardController")) },
	-- Does nothing for non-admins (the server-side AdminCheck gates it).
	{ Name = "AdminController", Module = require(Controllers:WaitForChild("AdminController")) },
}

local function runPhase(phase: string)
	for _, entry in controllers do
		local handler = entry.Module[phase]
		if handler then
			local ok, err = xpcall(handler, debug.traceback)
			if not ok then
				warn(("[Client] %s.%s() failed - that feature is degraded until the error below is fixed:\n%s"):format(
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

-- Every controller's remote listeners now exist - tell the server, so it
-- re-sends the snapshots (player data, current round status) that may have
-- been broadcast before this script finished loading. Without this, joining
-- mid-round or loading slowly left the data-driven Huds empty until the next
-- server-side change.
Remotes.Get("ClientReady"):FireServer()
