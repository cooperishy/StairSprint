--[[
	MovementService

	The single owner of every racer's WalkSpeed / JumpPower / JumpHeight.

	Before this existed, four systems wrote Humanoid.WalkSpeed directly and
	stomped each other: RoundService's movement lock, RNGEventService's
	speed/jump events, GamepassService's coils, and RobuxShopService's paid
	speed boost. Any one of them "resetting to default" silently erased the
	others (an RNG event ending mid-race wiped a boost the player paid Robux
	for). Now each system declares its modifier under its own key and this
	Service composes them:

	    WalkSpeed  = locked and 0
	                 or (DEFAULT + sum(bonuses)) * product(multipliers)
	    JumpPower  = locked and 0
	                 or (DEFAULT + sum(jump bonuses)) * product(jump multipliers)
	    JumpHeight scales with JumpPower (both are set the same way
	                 RoundService's old lock did, so either jump mode works)

	Modifiers survive respawns automatically (reapplied on CharacterAdded) and
	are cleared when the player leaves. Callers never touch the Humanoid.

	Requires only RoundConfig - every other Service requires *this*, never the
	reverse, keeping the codebase's one-directional dependency rule.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RoundConfig = require(Shared:WaitForChild("Config"):WaitForChild("RoundConfig"))

local MovementService = {}

type PlayerState = {
	locked: boolean,
	speedBonuses: { [string]: number },
	speedMultipliers: { [string]: number },
	jumpBonuses: { [string]: number },
	jumpMultipliers: { [string]: number },
}

local states: { [Player]: PlayerState } = {}

local function getState(player: Player): PlayerState
	local state = states[player]
	if not state then
		state = {
			locked = false,
			speedBonuses = {},
			speedMultipliers = {},
			jumpBonuses = {},
			jumpMultipliers = {},
		}
		states[player] = state
	end
	return state
end

local function apply(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end

	local state = states[player]
	if not state then
		humanoid.WalkSpeed = RoundConfig.DEFAULT_WALK_SPEED
		humanoid.JumpPower = RoundConfig.DEFAULT_JUMP_POWER
		humanoid.JumpHeight = RoundConfig.DEFAULT_JUMP_HEIGHT
		return
	end

	if state.locked then
		humanoid.WalkSpeed = 0
		humanoid.JumpPower = 0
		humanoid.JumpHeight = 0
		return
	end

	local speed = RoundConfig.DEFAULT_WALK_SPEED
	for _, bonus in pairs(state.speedBonuses) do
		speed += bonus
	end
	for _, multiplier in pairs(state.speedMultipliers) do
		speed *= multiplier
	end

	local jumpPower = RoundConfig.DEFAULT_JUMP_POWER
	local jumpHeight = RoundConfig.DEFAULT_JUMP_HEIGHT
	for _, bonus in pairs(state.jumpBonuses) do
		jumpPower += bonus
		jumpHeight += bonus * (RoundConfig.DEFAULT_JUMP_HEIGHT / RoundConfig.DEFAULT_JUMP_POWER)
	end
	for _, multiplier in pairs(state.jumpMultipliers) do
		jumpPower *= multiplier
		jumpHeight *= multiplier
	end

	humanoid.WalkSpeed = math.max(0, speed)
	humanoid.JumpPower = math.max(0, jumpPower)
	humanoid.JumpHeight = math.max(0, jumpHeight)
end

-- // Public API - every setter recomputes and applies immediately.

function MovementService.SetLocked(player: Player, locked: boolean)
	getState(player).locked = locked
	apply(player)
end

-- `multiplier` of nil clears the key. One multiplier per key: setting the
-- same key twice replaces, so callers can't accidentally stack themselves.
function MovementService.SetSpeedMultiplier(player: Player, key: string, multiplier: number?)
	getState(player).speedMultipliers[key] = multiplier
	apply(player)
end

function MovementService.SetSpeedBonus(player: Player, key: string, bonus: number?)
	getState(player).speedBonuses[key] = bonus
	apply(player)
end

function MovementService.SetJumpMultiplier(player: Player, key: string, multiplier: number?)
	getState(player).jumpMultipliers[key] = multiplier
	apply(player)
end

function MovementService.SetJumpBonus(player: Player, key: string, bonus: number?)
	getState(player).jumpBonuses[key] = bonus
	apply(player)
end

-- Clears every modifier under `key` for all players - how an RNG event's
-- Stop() reverts itself without knowing who it originally affected (players
-- may have joined/left/respawned mid-event).
function MovementService.ClearKeyForAllPlayers(key: string)
	for player, state in pairs(states) do
		state.speedBonuses[key] = nil
		state.speedMultipliers[key] = nil
		state.jumpBonuses[key] = nil
		state.jumpMultipliers[key] = nil
		apply(player)
	end
end

-- // Lifecycle

function MovementService.Init()
	-- Reapply on respawn so locks and active boosts survive a mid-round death
	-- (a fresh Humanoid always spawns with Roblox's stock defaults).
	local function watchCharacters(player: Player)
		player.CharacterAdded:Connect(function(character)
			local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5)
			if humanoid then
				apply(player)
			end
		end)
	end
	Players.PlayerAdded:Connect(watchCharacters)
	for _, player in ipairs(Players:GetPlayers()) do
		watchCharacters(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		states[player] = nil
	end)
end

function MovementService.Start() end

return MovementService
