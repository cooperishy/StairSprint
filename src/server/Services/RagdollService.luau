--[[
	RagdollService

	The "fell off the staircase" moment: when an active racer drops well
	below the last step they touched (and is moving fast downward), their
	character ragdolls - Motor6Ds swapped for BallSocketConstraints - and
	dies, so the corpse flops physically through the fall and the fast
	respawn (Players.RespawnTime, ~1s) puts them back at RaceStart. The
	respawn destroys the old character, which destroys every constraint,
	attachment, and disabled motor with it - ragdoll state cannot outlive
	the fall by construction, and the fresh character spawns with default
	joints and a default Humanoid.

	Why kill instead of ragdoll-and-recover: falling off the course already
	means restarting from the bottom (death = back to RaceStart is the
	game's rule, and every tracker - race progress, event targeting, the
	finish gate - resets on death). Killing routes the fall through that one
	existing path instead of inventing a second "returned to start alive"
	state, and death is also what cleanly disables character control while
	ragdolled - no PlatformStand/state-machine juggling on a client-owned
	humanoid.

	Detection is deliberately strict so normal play never triggers it:
	- only while Racing, only for active racers,
	- only after they've touched a step this life (fresh spawns at the
	  start pad can't trigger),
	- root must be BOTH far below that step (FALL_DROP_STUDS - more than
	  any legitimate hop down to a lower flight) AND falling fast
	  (FALL_MIN_DOWN_SPEED - faster than any jump's descent),
	- never for anchored roots (winner-ceremony freeze and the admin
	  panel's freeze anchor the HumanoidRootPart; both are also outside
	  Racing or velocity-zero anyway - belt and braces).
	Disaster knockbacks (Tornado flings, boulder hits) that genuinely throw
	someone off the course DO ragdoll - that's the fall reading as physical.

	Requires RoundService + StaircaseService one-directionally.
]]

local Players = game:GetService("Players")

local RoundService = require(script.Parent:WaitForChild("RoundService"))
local StaircaseService = require(script.Parent:WaitForChild("StaircaseService"))

local RagdollService = {}

-- How far below the most recently touched step counts as "off the course".
-- Adjacent flights sit ~10-20 studs apart vertically, so 24 clears any
-- survivable on-course drop; the staircase floats 50+ studs over RaceFloor
-- for most of the climb, leaving plenty of air for the poll to catch.
local FALL_DROP_STUDS = 24
-- Minimum downward speed - a jump's descent peaks well under this; a real
-- free fall passes it inside a fifth of a second.
local FALL_MIN_DOWN_SPEED = 35
local CHECK_INTERVAL_SECONDS = 0.15

-- Y of the step each racer most recently touched (NOT the furthest - a
-- player legitimately descending must compare against where they are now).
local lastStepY: { [Player]: number } = {}
-- One ragdoll per life; cleared on respawn.
local ragdolling: { [Player]: boolean } = {}

-- Swaps every Motor6D for a limited BallSocketConstraint and kills the
-- character. BreakJointsOnDeath=false keeps the sockets through death, so
-- the corpse ragdolls for the ~1s respawn window. Works for R15 (and R6 -
-- both rigs are pure Motor6D trees).
local function ragdollAndKill(player: Player, character: Model, humanoid: Humanoid)
	ragdolling[player] = true
	humanoid.BreakJointsOnDeath = false

	for _, descendant in ipairs(character:GetDescendants()) do
		if descendant:IsA("Motor6D") and descendant.Part0 and descendant.Part1 then
			local attachment0 = Instance.new("Attachment")
			attachment0.CFrame = descendant.C0
			attachment0.Parent = descendant.Part0

			local attachment1 = Instance.new("Attachment")
			attachment1.CFrame = descendant.C1
			attachment1.Parent = descendant.Part1

			local socket = Instance.new("BallSocketConstraint")
			socket.Attachment0 = attachment0
			socket.Attachment1 = attachment1
			socket.LimitsEnabled = true
			socket.TwistLimitsEnabled = true
			socket.Parent = descendant.Part0

			descendant.Enabled = false
		end
	end

	humanoid.Health = 0
end

local function checkForFalls()
	if RoundService.GetStatus() ~= "Racing" then
		return
	end

	for _, player in ipairs(RoundService.GetActivePlayers()) do
		local stepY = lastStepY[player]
		if not stepY or ragdolling[player] then
			continue
		end

		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not character or not humanoid or humanoid.Health <= 0 then
			continue
		end
		if not root or not root:IsA("BasePart") or root.Anchored then
			continue
		end

		if root.Position.Y < stepY - FALL_DROP_STUDS and root.AssemblyLinearVelocity.Y < -FALL_MIN_DOWN_SPEED then
			ragdollAndKill(player, character, humanoid)
		end
	end
end

-- // Lifecycle

function RagdollService.Init()
	StaircaseService.StepTouched.Event:Connect(function(player: Player, _stepIndex: number, _totalSteps: number, stepCFrame: CFrame)
		lastStepY[player] = stepCFrame.Y
	end)

	RoundService.RaceStarted.Event:Connect(function()
		-- Fresh course: nobody has touched a step yet.
		table.clear(lastStepY)
		table.clear(ragdolling)
	end)

	local function watchRespawns(player: Player)
		player.CharacterAdded:Connect(function()
			-- New life: back at the start pad, no step under their belt.
			lastStepY[player] = nil
			ragdolling[player] = nil
		end)
	end
	Players.PlayerAdded:Connect(watchRespawns)
	for _, player in ipairs(Players:GetPlayers()) do
		watchRespawns(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		lastStepY[player] = nil
		ragdolling[player] = nil
	end)
end

function RagdollService.Start()
	task.spawn(function()
		while true do
			task.wait(CHECK_INTERVAL_SECONDS)
			checkForFalls()
		end
	end)
end

return RagdollService
