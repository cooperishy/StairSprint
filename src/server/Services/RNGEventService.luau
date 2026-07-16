--[[
	RNGEventService

	While a race is active, waits an interval (MIN/MAX_INTERVAL_SECONDS - a
	short gap of calm) then triggers a random weighted event from
	RNGEventConfig.EVENTS for its configured duration, then reverts it and
	repeats. Only one event runs at a time, and the same event never fires
	twice in a row.

	Requires RoundService (to know when Racing starts/ends) and
	StaircaseService (several events need the current step parts) - same
	one-directional dependency pattern used elsewhere: neither of those
	Services knows RNGEventService exists.

	To add a new event: write a Start(players, duration)/Stop(players) pair
	in `handlers` below with a matching Id, then add that Id to
	RNGEventConfig.EVENTS.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Lighting = game:GetService("Lighting")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local RNGEventConfig = require(Shared:WaitForChild("Config"):WaitForChild("RNGEventConfig"))
local RoundConfig = require(Shared:WaitForChild("Config"):WaitForChild("RoundConfig"))
local AudioConfig = require(Shared:WaitForChild("Config"):WaitForChild("AudioConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local MovementService = require(script.Parent:WaitForChild("MovementService"))
local RoundService = require(script.Parent:WaitForChild("RoundService"))
local StaircaseService = require(script.Parent:WaitForChild("StaircaseService"))

local RNGEventService = {}

local eventTriggeredRemote = Remotes.Get("RNGEventTriggered")
local eventEndedRemote = Remotes.Get("RNGEventEnded")

local loopThread: thread? = nil

-- // Shared helpers

local function getSteps(container: Folder): { BasePart }
	local steps = {}
	for _, part in ipairs(container:GetChildren()) do
		if part:IsA("BasePart") and part.Name:match("^Step") then
			table.insert(steps, part)
		end
	end
	return steps
end

-- Returns up to `count` distinct random entries from `list`, order not preserved.
local function pickRandomDistinct(list: { any }, count: number): { any }
	local pool = table.clone(list)
	local picked = {}
	for _ = 1, math.min(count, #pool) do
		local index = math.random(1, #pool)
		table.insert(picked, table.remove(pool, index))
	end
	return picked
end

-- Positional hazard sound, defined in AudioConfig.SERVER_SFX. Every entry
-- is a placeholder AssetId (0 = silent no-op, no legacy fallbacks) - see
-- AudioConfig for how to fill them. Looped sounds aren't Debris-cleaned;
-- they die with their parent part (e.g. the lava plane on Stop).
local function playSoundAt(part: BasePart, defName: string)
	local def = AudioConfig.SERVER_SFX[defName]
	if not def then
		warn("[RNGEventService] unknown server sfx '" .. defName .. "'")
		return
	end
	if not def.AssetId or def.AssetId <= 0 then
		return -- placeholder not filled yet: stay silent
	end

	local sound = Instance.new("Sound")
	sound.Name = "Sfx_" .. defName
	sound.SoundId = "rbxassetid://" .. def.AssetId
	sound.Volume = def.Volume
	sound.Looped = def.Looped == true
	sound.Parent = part
	sound:Play()
	if not sound.Looped then
		Debris:AddItem(sound, 4)
	end
end

-- // Near-player targeting
--
-- Step-targeting events used to pick uniformly over the whole course; with
-- 300+ steps and picks of 5-6, almost every pick landed far from any racer
-- and the event was effectively invisible. Track each racer's furthest step
-- (via StaircaseService.StepTouched) and target the window just ahead of
-- them instead, so hazards always land where players are about to be.

local playerStepIndex: { [Player]: number } = {}

local function buildStepIndexMap(): { [number]: BasePart }
	local byIndex = {}
	local container = StaircaseService.GetContainer()
	if container then
		for _, part in ipairs(getSteps(container)) do
			local n = tonumber(part.Name:match("^Step(%d+)$"))
			if n then
				byIndex[n] = part
			end
		end
	end
	return byIndex
end

-- Steps within NEAR_PLAYER_RANGE ahead of any active racer, deduped. Falls
-- back to the first stretch of the course if nobody has touched a step yet
-- (an event that fires immediately after GO).
local function getStepsNearPlayers(): { BasePart }
	local byIndex = buildStepIndexMap()
	local candidates: { BasePart } = {}
	local seen: { [BasePart]: boolean } = {}

	local function addWindow(startIndex: number)
		for i = startIndex + 1, startIndex + RNGEventConfig.NEAR_PLAYER_RANGE do
			local part = byIndex[i]
			if part and not seen[part] then
				seen[part] = true
				table.insert(candidates, part)
			end
		end
	end

	for _, player in ipairs(RoundService.GetActivePlayers()) do
		addWindow(playerStepIndex[player] or 0)
	end
	if #candidates == 0 then
		addWindow(0)
	end
	return candidates
end

local function getLeadStepIndex(): number
	local lead = 0
	for _, player in ipairs(RoundService.GetActivePlayers()) do
		lead = math.max(lead, playerStepIndex[player] or 0)
	end
	return lead
end

-- // Effect handlers - each Start(players, duration) is paired with a
-- // Stop(players) that undoes exactly what Start did. Stop must be safe to
-- // call even if Start was never called (onRaceEnded force-calls every
-- // Stop as a safety net).

local handlers = {}

handlers.HighGravity = {
	Start = function()
		Workspace.Gravity = RNGEventConfig.HIGH_GRAVITY
	end,
	Stop = function()
		Workspace.Gravity = RNGEventConfig.NORMAL_GRAVITY
	end,
}

-- Speed/jump events go through MovementService under one shared key, so
-- they compose with (instead of overwrite) the movement lock, gamepass
-- coils, and paid boosts - and survive a mid-event respawn. One key for all
-- three is safe: Speed events share a ConflictGroup and only one plain event
-- runs at a time, so no two of these are ever active together... except
-- SpeedBoost+JumpBoost under Chaos Mode, which touch different stats anyway.
local MOVEMENT_KEY = "RNGEvent"

handlers.SpeedBoost = {
	Start = function(players: { Player })
		for _, player in ipairs(players) do
			MovementService.SetSpeedMultiplier(player, MOVEMENT_KEY, RNGEventConfig.SPEED_BOOST_MULTIPLIER)
		end
	end,
	Stop = function()
		MovementService.ClearKeyForAllPlayers(MOVEMENT_KEY)
	end,
}

handlers.SlowSpeed = {
	Start = function(players: { Player })
		for _, player in ipairs(players) do
			MovementService.SetSpeedMultiplier(player, MOVEMENT_KEY, RNGEventConfig.SLOW_SPEED_MULTIPLIER)
		end
	end,
	Stop = function()
		MovementService.ClearKeyForAllPlayers(MOVEMENT_KEY)
	end,
}

-- Moon Jump absorbed the old separate Low Gravity event: higher jumps AND
-- floatier falls together (which is why it now carries the Gravity
-- ConflictGroup in the config - it fights HighGravity for Workspace.Gravity).
handlers.JumpBoost = {
	Start = function(players: { Player })
		Workspace.Gravity = RNGEventConfig.MOON_JUMP_GRAVITY
		for _, player in ipairs(players) do
			MovementService.SetJumpMultiplier(player, MOVEMENT_KEY, RNGEventConfig.JUMP_BOOST_MULTIPLIER)
		end
	end,
	Stop = function()
		Workspace.Gravity = RNGEventConfig.NORMAL_GRAVITY
		MovementService.ClearKeyForAllPlayers(MOVEMENT_KEY)
	end,
}

-- Original state is stored in a wrapper table per part, NOT as
-- `map[part] = part.CustomPhysicalProperties` directly - that value is nil
-- for a part with default physics (i.e. every step), and assigning nil into
-- a Lua table stores nothing, which made the old Stop() iterate an empty
-- table and never revert anything.
local iceOriginalState: { [BasePart]: { props: PhysicalProperties?, material: Enum.Material, color: Color3 } } = {}

handlers.IceStairs = {
	Start = function()
		local container = StaircaseService.GetContainer()
		if not container then
			return
		end
		iceOriginalState = {}
		for _, part in ipairs(getSteps(container)) do
			iceOriginalState[part] = {
				props = part.CustomPhysicalProperties,
				material = part.Material,
				color = part.Color,
			}
			-- The high FrictionWeight is what actually makes this slippery:
			-- surface friction is a FrictionWeight-weighted average between
			-- the two touching parts, so at the old default weight of 1 the
			-- character's own friction mostly cancelled out the 0.02.
			part.CustomPhysicalProperties = PhysicalProperties.new(
				0.7,
				RNGEventConfig.ICE_FRICTION,
				0.2,
				RNGEventConfig.ICE_FRICTION_WEIGHT,
				1
			)
			part.Material = Enum.Material.Ice
			part.Color = RNGEventConfig.ICE_COLOR
		end

		-- Freeze crackle where the racers are
		local nearSteps = getStepsNearPlayers()
		if #nearSteps > 0 then
			playSoundAt(nearSteps[1], "IceCast")
		end
	end,
	Stop = function()
		for part, state in pairs(iceOriginalState) do
			if part.Parent then
				part.CustomPhysicalProperties = state.props
				part.Material = state.material
				part.Color = state.color
			end
		end
		iceOriginalState = {}
	end,
}

-- Lightning Storm: every LIGHTNING_INTERVAL_SECONDS, a step near a racer
-- flashes bright yellow as a telegraph, then a bolt strikes it and damages
-- anyone within LIGHTNING_RADIUS. (Replaced BouncyStairs, which couldn't be
-- made to work: humanoid landing physics absorbs step elasticity, so the
-- event had no visible effect.)
local lightningThread: thread? = nil
local lightningTargets: { { part: BasePart, originalColor: Color3 } } = {}
local lightningBolts: { BasePart } = {}

handlers.LightningStrikes = {
	Start = function()
		lightningThread = task.spawn(function()
			while true do
				-- Bias strikes toward occupied ground: most bolts target the
				-- tight window at a racer's feet (their current step through
				-- +HOT_RANGE), the rest roam the normal near-player window.
				-- The old uniform 14-step window meant strikes almost never
				-- connected; the telegraph keeps the hot ones dodgeable.
				local targets: { BasePart }
				if math.random() < RNGEventConfig.LIGHTNING_PLAYER_BIAS then
					local byIndex = buildStepIndexMap()
					targets = {}
					for _, player in ipairs(RoundService.GetActivePlayers()) do
						local current = playerStepIndex[player] or 0
						for i = math.max(current, 1), current + RNGEventConfig.LIGHTNING_HOT_RANGE do
							local part = byIndex[i]
							if part then
								table.insert(targets, part)
							end
						end
					end
					if #targets == 0 then
						targets = getStepsNearPlayers()
					end
				else
					targets = getStepsNearPlayers()
				end
				if #targets > 0 then
					local step = targets[math.random(1, #targets)]
					local originalColor = step.Color
					step.Color = RNGEventConfig.LIGHTNING_TELEGRAPH_COLOR
					table.insert(lightningTargets, { part = step, originalColor = originalColor })

					task.delay(RNGEventConfig.LIGHTNING_WARNING_SECONDS, function()
						-- Color already restored = Stop() reverted this entry
						-- before the bolt landed; fizzle.
						if not step.Parent or step.Color == originalColor then
							return
						end
						step.Color = originalColor

						local bolt = Instance.new("Part")
						bolt.Name = "LightningBolt"
						bolt.Anchored = true
						bolt.CanCollide = false
						bolt.Material = Enum.Material.Neon
						bolt.Color = Color3.fromRGB(255, 255, 160)
						bolt.Size = Vector3.new(1.5, 40, 1.5)
						bolt.CFrame = step.CFrame * CFrame.new(0, 20, 0)

						local flash = Instance.new("PointLight")
						flash.Color = Color3.fromRGB(255, 255, 200)
						flash.Brightness = 6
						flash.Range = 45
						flash.Parent = bolt

						bolt.Parent = Workspace
						table.insert(lightningBolts, bolt)
						Debris:AddItem(bolt, 0.25)
						playSoundAt(step, "ThunderCrack")

						-- Spark burst at the strike point (parented to the
						-- step so it outlives the short-lived bolt).
						local sparks = Instance.new("ParticleEmitter")
						sparks.Color = ColorSequence.new(Color3.fromRGB(255, 255, 200))
						sparks.LightEmission = 1
						sparks.Size = NumberSequence.new(0.6, 0)
						sparks.Lifetime = NumberRange.new(0.25, 0.5)
						sparks.Speed = NumberRange.new(25, 40)
						sparks.SpreadAngle = Vector2.new(180, 180)
						sparks.Enabled = false
						sparks.Parent = step
						sparks:Emit(20)
						Debris:AddItem(sparks, 1)

						for _, player in ipairs(RoundService.GetActivePlayers()) do
							local character = player.Character
							local root = character and character:FindFirstChild("HumanoidRootPart")
							local humanoid = character and character:FindFirstChildOfClass("Humanoid")
							if root and root:IsA("BasePart") and humanoid then
								if (root.Position - step.Position).Magnitude <= RNGEventConfig.LIGHTNING_RADIUS then
									humanoid:TakeDamage(RNGEventConfig.LIGHTNING_DAMAGE)
								end
							end
						end
					end)
				end
				task.wait(RNGEventConfig.LIGHTNING_INTERVAL_SECONDS)
			end
		end)
	end,
	Stop = function()
		if lightningThread then
			task.cancel(lightningThread)
			lightningThread = nil
		end
		for _, entry in ipairs(lightningTargets) do
			if entry.part.Parent then
				entry.part.Color = entry.originalColor
			end
		end
		lightningTargets = {}
		for _, bolt in ipairs(lightningBolts) do
			if bolt.Parent then
				bolt:Destroy()
			end
		end
		lightningBolts = {}
	end,
}

-- Spike Traps: red blade ridges (two back-to-back wedges) on steps near
-- racers. Phase 2 rework - they used to sit static for the whole event, a
-- one-time toll you paid once and forgot. Now they POP in cycles: retracted
-- and harmless -> a half-risen ORANGE warning peek -> springing to full
-- height RED (only then do they damage, with the pop sound) -> retract ->
-- repeat. Crossing a spiked step is a timing read, and the rhythm is per-
-- trap so a line of them ripples rather than firing in unison.
local spikeEntries: { { parts: { BasePart }, connections: { RBXScriptConnection }, thread: thread } } = {}

handlers.SpikeTraps = {
	Start = function()
		spikeEntries = {}
		for _, step in ipairs(pickRandomDistinct(getStepsNearPlayers(), RNGEventConfig.SPIKE_TRAP_COUNT)) do
			local lastDamageAt: { [Player]: number } = {}
			local entry = { parts = {}, connections = {}, thread = nil :: thread? }
			local active = false -- damage only while fully risen

			local spikeSize = RNGEventConfig.SPIKE_SIZE
			-- CFrame for the ridge at a given rise (0 = flush with the step
			-- top, 1 = fully risen).
			local function ridgeCFrame(side: number, rise: number): CFrame
				return step.CFrame
					* CFrame.new(0, step.Size.Y / 2 + spikeSize.Y * (rise - 0.5), 0)
					* CFrame.new(0, 0, side * spikeSize.Z / 2)
					* CFrame.Angles(0, if side == 1 then 0 else math.pi, 0)
			end

			for _, side in ipairs({ 1, -1 }) do
				local wedge = Instance.new("WedgePart")
				wedge.Name = "SpikeTrap"
				wedge.Anchored = true
				wedge.CanCollide = false
				wedge.Material = Enum.Material.Plastic
				wedge.Color = Color3.fromRGB(196, 40, 28) -- Bright red
				wedge.Size = spikeSize
				wedge.Transparency = 1 -- starts retracted
				wedge.CFrame = ridgeCFrame(side, 0)
				wedge.Parent = Workspace
				table.insert(entry.parts, wedge)

				table.insert(entry.connections, wedge.Touched:Connect(function(hit)
					if not active then
						return
					end
					local character = hit:FindFirstAncestorOfClass("Model")
					local player = character and Players:GetPlayerFromCharacter(character)
					local humanoid = character and character:FindFirstChildOfClass("Humanoid")
					if not player or not humanoid then
						return
					end
					local now = os.clock()
					if lastDamageAt[player] and now - lastDamageAt[player] < RNGEventConfig.SPIKE_DAMAGE_COOLDOWN_SECONDS then
						return
					end
					lastDamageAt[player] = now
					humanoid:TakeDamage(RNGEventConfig.SPIKE_DAMAGE)
				end))
			end

			local function setRidge(rise: number, color: Color3, transparency: number)
				for sideIndex, side in ipairs({ 1, -1 }) do
					local wedge = entry.parts[sideIndex]
					wedge.Color = color
					wedge.Transparency = transparency
					wedge.CFrame = ridgeCFrame(side, rise)
				end
			end

			entry.thread = task.spawn(function()
				task.wait(math.random() * 1.2) -- desync the traps so they ripple
				while true do
					-- Warning: half-risen, orange, harmless.
					setRidge(0.5, Color3.fromRGB(255, 160, 40), 0.25)
					task.wait(RNGEventConfig.SPIKE_WARNING_SECONDS)
					-- Pop: full height, red, damaging.
					setRidge(1, Color3.fromRGB(196, 40, 28), 0)
					active = true
					if entry.parts[1] then
						playSoundAt(entry.parts[1], "SpikesPop")
					end
					task.wait(RNGEventConfig.SPIKE_UP_SECONDS)
					-- Retract.
					active = false
					setRidge(0, Color3.fromRGB(196, 40, 28), 1)
					task.wait(RNGEventConfig.SPIKE_DOWN_SECONDS)
				end
			end)

			table.insert(spikeEntries, entry)
		end
	end,
	Stop = function()
		for _, entry in ipairs(spikeEntries) do
			if entry.thread then
				task.cancel(entry.thread)
			end
			for _, connection in ipairs(entry.connections) do
				connection:Disconnect()
			end
			for _, part in ipairs(entry.parts) do
				if part.Parent then
					part:Destroy()
				end
			end
		end
		spikeEntries = {}
	end,
}

-- Darkness: a real blackout down to ~3 visible steps. Two things have to be
-- true for that:
--   1. Ambient light is the key - Brightness alone only dims direct
--      sunlight, and ambient/OutdoorAmbient fill kept the old version
--      readable. All three bottom out together.
--   2. Classic fog (FogStart/FogEnd) is silently IGNORED while an
--      Atmosphere instance lives in Lighting - and this game ships one, so
--      the old fog values never rendered at all. The scene Atmosphere is
--      unparented for the event and the SAME instance is reparented on
--      Stop: nothing is created or destroyed, so repeated Darkness events
--      can't stack, leak, or permanently alter the map's lighting.
-- Both captures are nil-guarded, so a double-Start (ChaosMode overlap, or
-- the race-end force-stop after a normal Stop) can never capture the
-- darkened state as "normal". ScreenGuis ignore Lighting entirely, and
-- every world-space plate (nameplates, END marker) sets LightInfluence 0,
-- so the UI stays legible while the world goes black.
local darknessAtmosphere: Atmosphere? = nil
local darknessOriginalOutdoorAmbient: Color3? = nil

handlers.Darkness = {
	Start = function()
		if not darknessAtmosphere then
			local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
			if atmosphere then
				darknessAtmosphere = atmosphere
				atmosphere.Parent = nil
			end
		end
		if not darknessOriginalOutdoorAmbient then
			darknessOriginalOutdoorAmbient = Lighting.OutdoorAmbient
		end
		Lighting.Brightness = RNGEventConfig.DARKNESS_BRIGHTNESS
		Lighting.Ambient = RNGEventConfig.DARKNESS_AMBIENT
		Lighting.OutdoorAmbient = RNGEventConfig.DARKNESS_OUTDOOR_AMBIENT
		Lighting.FogColor = RNGEventConfig.FOG_COLOR
		Lighting.FogStart = RNGEventConfig.FOG_START
		Lighting.FogEnd = RNGEventConfig.FOG_END
	end,
	Stop = function()
		Lighting.Brightness = RNGEventConfig.NORMAL_BRIGHTNESS
		Lighting.Ambient = RNGEventConfig.NORMAL_AMBIENT
		Lighting.FogStart = RNGEventConfig.NORMAL_FOG_START
		Lighting.FogEnd = RNGEventConfig.NORMAL_FOG_END
		Lighting.FogColor = RNGEventConfig.NORMAL_FOG_COLOR
		if darknessOriginalOutdoorAmbient then
			Lighting.OutdoorAmbient = darknessOriginalOutdoorAmbient
			darknessOriginalOutdoorAmbient = nil
		end
		if darknessAtmosphere then
			darknessAtmosphere.Parent = Lighting
			darknessAtmosphere = nil
		end
	end,
}

-- Wind blows in strong gusts (fresh random horizontal direction each time)
-- with lulls between. The old constant force was mostly cancelled by ground
-- friction while walking; on/off gusts land mid-stride and mid-jump, which
-- is what actually shoves players around. Phase 2: the push is softer, and
-- the event's presence comes from a constant ambient roar (looped sound on
-- each racer, so it follows them) plus streaking particles that visibly
-- blow in the gust's direction while it's on.
local windForces: { { attachment: Attachment, vectorForce: VectorForce, streaks: ParticleEmitter, sound: Sound } } = {}
local windThread: thread? = nil

handlers.Wind = {
	Start = function(players: { Player })
		for _, player in ipairs(players) do
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				local attachment = Instance.new("Attachment")
				attachment.Name = "WindAttachment"
				attachment.Parent = root

				local vectorForce = Instance.new("VectorForce")
				vectorForce.Name = "WindForce"
				vectorForce.Attachment0 = attachment
				vectorForce.Force = Vector3.zero
				vectorForce.RelativeTo = Enum.ActuatorRelativeTo.World
				vectorForce.Parent = root

				-- Streaks: near-white motes whose world-space Acceleration is
				-- set to the gust direction each gust, so they visibly tear
				-- past the player the way the force is pushing them.
				local streaks = Instance.new("ParticleEmitter")
				streaks.Name = "WindStreaks"
				streaks.Color = ColorSequence.new(Color3.fromRGB(235, 240, 250))
				streaks.LightEmission = 0.3
				streaks.Size = NumberSequence.new(0.35, 0)
				streaks.Transparency = NumberSequence.new(0.35, 1)
				streaks.Lifetime = NumberRange.new(0.4, 0.7)
				streaks.Rate = 0 -- enabled per gust
				streaks.Speed = NumberRange.new(2, 4)
				streaks.SpreadAngle = Vector2.new(180, 180)
				streaks.Parent = attachment

				-- Ambient roar that travels with the racer for the whole event.
				local sound: Sound? = nil
				local def = AudioConfig.SERVER_SFX.WindLoop
				if def and def.AssetId and def.AssetId > 0 then
					sound = Instance.new("Sound")
					sound.Name = "Sfx_WindLoop"
					sound.SoundId = "rbxassetid://" .. def.AssetId
					sound.Volume = def.Volume
					sound.Looped = true
					sound.Parent = root
					sound:Play()
				end

				table.insert(windForces, {
					attachment = attachment,
					vectorForce = vectorForce,
					streaks = streaks,
					sound = sound :: any,
				})
			end
		end

		windThread = task.spawn(function()
			while true do
				local angle = math.random() * 2 * math.pi
				local direction = Vector3.new(math.cos(angle), 0, math.sin(angle))
				for _, entry in ipairs(windForces) do
					entry.vectorForce.Force = direction * RNGEventConfig.WIND_GUST_FORCE
					entry.streaks.Acceleration = direction * 70
					entry.streaks.Rate = RNGEventConfig.WIND_STREAK_RATE
					-- Whoosh accent at each player as their gust hits
					local root = entry.vectorForce.Parent
					if root and root:IsA("BasePart") and root.Parent then
						playSoundAt(root, "WindGust")
					end
				end
				task.wait(RNGEventConfig.WIND_GUST_SECONDS)
				for _, entry in ipairs(windForces) do
					entry.vectorForce.Force = Vector3.zero
					entry.streaks.Rate = 0
				end
				task.wait(RNGEventConfig.WIND_LULL_SECONDS)
			end
		end)
	end,
	Stop = function()
		if windThread then
			task.cancel(windThread)
			windThread = nil
		end
		for _, entry in ipairs(windForces) do
			if entry.sound then
				entry.sound:Destroy()
			end
			entry.vectorForce:Destroy()
			entry.attachment:Destroy() -- destroys the streak emitter with it
		end
		windForces = {}
	end,
}

-- Fake Stairs: a handful of steps are tinted as a subtle warning; stepping
-- on one starts a short timer, then it drops out from under whoever is on
-- it (CanCollide off, fades out). Reverted at Stop for anything that never
-- got triggered so the course stays passable if the race is still going.
local fakeStairsEntries: { { part: BasePart, originalColor: Color3, collapsed: boolean, connection: RBXScriptConnection } } = {}

handlers.FakeStairs = {
	Start = function()
		local container = StaircaseService.GetContainer()
		if not container then
			return
		end
		fakeStairsEntries = {}

		for _, step in ipairs(pickRandomDistinct(getStepsNearPlayers(), RNGEventConfig.FAKE_STAIRS_COUNT)) do
			local originalColor = step.Color
			step.Color = Color3.fromRGB(255, 70, 70)

			local entry = { part = step, originalColor = originalColor, collapsed = false, connection = nil :: RBXScriptConnection? }
			entry.connection = step.Touched:Connect(function(hit)
				if entry.collapsed then
					return
				end
				local character = hit:FindFirstAncestorOfClass("Model")
				if not (character and Players:GetPlayerFromCharacter(character)) then
					return
				end
				entry.collapsed = true
				task.delay(RNGEventConfig.FAKE_STAIRS_COLLAPSE_DELAY, function()
					if step.Parent then
						step.CanCollide = false
						step.Transparency = 0.6
					end
				end)
			end)

			table.insert(fakeStairsEntries, entry)
		end
	end,
	Stop = function()
		for _, entry in ipairs(fakeStairsEntries) do
			if entry.connection then
				entry.connection:Disconnect()
			end
			if entry.part.Parent then
				entry.part.CanCollide = true
				entry.part.Transparency = 0
				entry.part.Color = entry.originalColor
			end
		end
		fakeStairsEntries = {}
	end,
}

-- Falling Meteors: spawns unanchored balls above steps near the racers
-- (targets recomputed per meteor, so the shower follows the pack) with an
-- initial downward velocity so they arrive fast. Auto-cleaned by Debris,
-- and Stop force-destroys any still airborne.
local meteorThread: thread? = nil
local activeMeteors: { BasePart } = {}

handlers.FallingMeteors = {
	Start = function()
		local container = StaircaseService.GetContainer()
		if not container then
			return
		end

		meteorThread = task.spawn(function()
			for _ = 1, RNGEventConfig.METEOR_COUNT do
				local targets = getStepsNearPlayers()
				if #targets > 0 then
					local step = targets[math.random(1, #targets)]

					-- Impact telegraph: a glowing red disc marks the target
					-- step for roughly the fall time, so at the faster Phase 2
					-- cadence dodging stays a read, never luck. Short-lived via
					-- Debris, so it needs no Stop bookkeeping.
					local marker = Instance.new("Part")
					marker.Name = "MeteorTelegraph"
					marker.Shape = Enum.PartType.Cylinder
					marker.Anchored = true
					marker.CanCollide = false
					marker.Material = Enum.Material.Neon
					marker.Color = Color3.fromRGB(255, 80, 60)
					marker.Transparency = 0.4
					marker.Size = Vector3.new(0.2, 6, 6)
					-- Cylinders lie along their X axis; roll 90° so the disc lies flat on the step.
					marker.CFrame = step.CFrame * CFrame.new(0, step.Size.Y / 2 + 0.15, 0) * CFrame.Angles(0, 0, math.rad(90))
					marker.Parent = Workspace
					Debris:AddItem(marker, RNGEventConfig.METEOR_TELEGRAPH_SECONDS)

					local meteor = Instance.new("Part")
					meteor.Name = "Meteor"
					meteor.Shape = Enum.PartType.Ball
					meteor.Size = RNGEventConfig.METEOR_SIZE
					meteor.Color = Color3.fromRGB(105, 64, 40) -- Reddish brown
					meteor.Material = Enum.Material.Plastic
					meteor.CanCollide = true
					meteor.Position = step.Position + Vector3.new(0, RNGEventConfig.METEOR_FALL_HEIGHT, 0)
					meteor.AssemblyLinearVelocity = Vector3.new(0, -RNGEventConfig.METEOR_DROP_SPEED, 0)

					-- Glowing ember trail + a small light: modern burning-rock
					-- read, still just one emitter per meteor.
					local trail = Instance.new("ParticleEmitter")
					trail.Color = ColorSequence.new(Color3.fromRGB(255, 170, 60), Color3.fromRGB(255, 60, 20))
					trail.LightEmission = 1
					trail.Size = NumberSequence.new(2.5, 0)
					trail.Transparency = NumberSequence.new(0.1, 1)
					trail.Lifetime = NumberRange.new(0.3, 0.5)
					trail.Rate = 60
					trail.Speed = NumberRange.new(2, 4)
					trail.Parent = meteor

					local glow = Instance.new("PointLight")
					glow.Color = Color3.fromRGB(255, 140, 50)
					glow.Brightness = 2
					glow.Range = 14
					glow.Parent = meteor

					meteor.Parent = Workspace

					-- Impact boom on first contact with anything
					local impactPlayed = false
					meteor.Touched:Connect(function()
						if impactPlayed then
							return
						end
						impactPlayed = true
						playSoundAt(meteor, "MeteorImpact")
					end)

					table.insert(activeMeteors, meteor)
					Debris:AddItem(meteor, 6)
				end
				task.wait(RNGEventConfig.METEOR_INTERVAL_SECONDS)
			end
		end)
	end,
	Stop = function()
		if meteorThread then
			task.cancel(meteorThread)
			meteorThread = nil
		end
		for _, meteor in ipairs(activeMeteors) do
			if meteor.Parent then
				meteor:Destroy()
			end
		end
		activeMeteors = {}
	end,
}

-- Moving Platforms: a handful of existing steps travel back and forth.
-- Phase 2: every platform gets its OWN motion - random travel distance and
-- period, and some bob vertically instead of sliding sideways - and moving
-- steps are tinted so players can read at a glance which ones travel.
-- Original CFrame + color are restored at Stop.
local movingPlatformEntries: { { part: BasePart, originalCFrame: CFrame, originalColor: Color3, tween: Tween } } = {}

handlers.MovingPlatforms = {
	Start = function()
		local container = StaircaseService.GetContainer()
		if not container then
			return
		end
		movingPlatformEntries = {}

		for _, step in ipairs(pickRandomDistinct(getStepsNearPlayers(), RNGEventConfig.MOVING_PLATFORM_COUNT)) do
			local originalCFrame = step.CFrame
			local originalColor = step.Color
			step.Color = RNGEventConfig.MOVING_PLATFORM_COLOR

			local period = RNGEventConfig.MOVING_PLATFORM_PERIOD_MIN
				+ math.random() * (RNGEventConfig.MOVING_PLATFORM_PERIOD_MAX - RNGEventConfig.MOVING_PLATFORM_PERIOD_MIN)
			local offset: Vector3
			if math.random() < RNGEventConfig.MOVING_PLATFORM_VERTICAL_CHANCE then
				offset = Vector3.new(0, RNGEventConfig.MOVING_PLATFORM_VERTICAL_DISTANCE, 0)
			else
				local distance = RNGEventConfig.MOVING_PLATFORM_DISTANCE_MIN
					+ math.random() * (RNGEventConfig.MOVING_PLATFORM_DISTANCE_MAX - RNGEventConfig.MOVING_PLATFORM_DISTANCE_MIN)
				-- Local X is across the path (radial); random sign so
				-- neighboring platforms don't all march in step.
				offset = Vector3.new(if math.random() < 0.5 then distance else -distance, 0, 0)
			end

			local tween = TweenService:Create(
				step,
				TweenInfo.new(period, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
				{ CFrame = originalCFrame * CFrame.new(offset) }
			)
			tween:Play()
			table.insert(movingPlatformEntries, {
				part = step,
				originalCFrame = originalCFrame,
				originalColor = originalColor,
				tween = tween,
			})
		end
	end,
	Stop = function()
		for _, entry in ipairs(movingPlatformEntries) do
			entry.tween:Cancel()
			if entry.part.Parent then
				entry.part.CFrame = entry.originalCFrame
				entry.part.Color = entry.originalColor
			end
		end
		movingPlatformEntries = {}
	end,
}

-- Lava Rising: a big glowing plane starts below the course and tweens
-- upward over the event's full duration, damaging (with a per-player
-- cooldown) anyone it touches.
local lavaPart: BasePart? = nil
local lavaTouchedConnection: RBXScriptConnection? = nil

handlers.LavaRising = {
	Start = function(players: { Player }, duration: number)
		local raceStart = Workspace:FindFirstChild(RoundConfig.RACE_START_NAME)
		local racePosition = if raceStart and raceStart:IsA("BasePart") then raceStart.Position else Vector3.zero

		-- Start just below the LOWEST racer, not below the course floor - on
		-- a ~700-stud staircase, lava rising from the bottom never reached
		-- anyone who'd made progress.
		local lowestY = math.huge
		for _, player in ipairs(players) do
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				lowestY = math.min(lowestY, root.Position.Y)
			end
		end
		if lowestY == math.huge then
			lowestY = racePosition.Y
		end
		local startY = lowestY - RNGEventConfig.LAVA_START_BELOW_PLAYERS

		local lava = Instance.new("Part")
		lava.Name = "RisingLava"
		lava.Anchored = true
		lava.CanCollide = false
		-- Plastic like everything else (classic look) - the saturated orange
		-- alone reads as "danger" without Neon's modern glow.
		lava.Material = Enum.Material.Plastic
		lava.Color = Color3.fromRGB(255, 100, 0)
		lava.Size = Vector3.new(460, 2, 460)
		-- Centered on the RACE platform - this was CFrame.new(0, startY, 0),
		-- which is the lobby's XZ, 700 studs from every racer: the event had
		-- literally never touched a player.
		lava.CFrame = CFrame.new(racePosition.X, startY, racePosition.Z)

		-- Glow + rising embers so the lava reads as dangerous from far above.
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 120, 30)
		light.Brightness = 2
		light.Range = 40
		light.Parent = lava

		local embers = Instance.new("ParticleEmitter")
		embers.Color = ColorSequence.new(Color3.fromRGB(255, 140, 40))
		embers.LightEmission = 0.6
		embers.Size = NumberSequence.new(0.5)
		embers.Lifetime = NumberRange.new(0.8, 1.4)
		embers.Rate = 25
		embers.Speed = NumberRange.new(8, 14)
		embers.SpreadAngle = Vector2.new(15, 15)
		embers.Parent = lava

		lava.Parent = Workspace
		lavaPart = lava
		playSoundAt(lava, "LavaRumble")

		local lastDamageAt: { [Player]: number } = {}
		lavaTouchedConnection = lava.Touched:Connect(function(hit)
			local character = hit:FindFirstAncestorOfClass("Model")
			local player = character and Players:GetPlayerFromCharacter(character)
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if not player or not humanoid then
				return
			end
			local now = os.clock()
			if lastDamageAt[player] and now - lastDamageAt[player] < RNGEventConfig.LAVA_DAMAGE_COOLDOWN_SECONDS then
				return
			end
			lastDamageAt[player] = now
			humanoid:TakeDamage(RNGEventConfig.LAVA_DAMAGE)
		end)

		TweenService:Create(lava, TweenInfo.new(duration, Enum.EasingStyle.Linear), {
			CFrame = CFrame.new(racePosition.X, startY + RNGEventConfig.LAVA_RISE_HEIGHT, racePosition.Z),
		}):Play()
	end,
	Stop = function()
		if lavaTouchedConnection then
			lavaTouchedConnection:Disconnect()
			lavaTouchedConnection = nil
		end
		if lavaPart then
			lavaPart:Destroy()
			lavaPart = nil
		end
	end,
}

-- Spinning Blades: neon blades sweep across steps at shin height for the
-- event's duration. Phase 2 rework - the old version was a small anchored
-- COLLIDING block whose spin just shoved players around unpredictably and
-- rarely mattered. Now: a full-step-width glowing blade, non-collide, with
-- touch damage on a cooldown - crossing its step means timing a jump over
-- the sweep, which is a real skill check instead of physics jank.
local randomObstacleEntries: { { part: BasePart, spinConnection: RBXScriptConnection, touchConnection: RBXScriptConnection } } = {}

handlers.RandomObstacles = {
	Start = function()
		local container = StaircaseService.GetContainer()
		if not container then
			return
		end
		randomObstacleEntries = {}

		for _, step in ipairs(pickRandomDistinct(getStepsNearPlayers(), RNGEventConfig.RANDOM_OBSTACLE_COUNT)) do
			local blade = Instance.new("Part")
			blade.Name = "SpinningBlade"
			blade.Anchored = true
			blade.CanCollide = false
			blade.Material = Enum.Material.Neon
			blade.Color = Color3.fromRGB(255, 60, 50)
			blade.Size = RNGEventConfig.RANDOM_OBSTACLE_SIZE
			blade.CFrame = step.CFrame * CFrame.new(0, RNGEventConfig.RANDOM_OBSTACLE_HEIGHT_ABOVE_STEP, 0)
			blade.Parent = Workspace
			playSoundAt(blade, "SpikesPop")

			local spinConnection = RunService.Heartbeat:Connect(function(dt)
				blade.CFrame = blade.CFrame * CFrame.Angles(0, math.rad(RNGEventConfig.RANDOM_OBSTACLE_SPIN_DEGREES_PER_SECOND * dt), 0)
			end)

			local lastDamageAt: { [Player]: number } = {}
			local touchConnection = blade.Touched:Connect(function(hit)
				local character = hit:FindFirstAncestorOfClass("Model")
				local player = character and Players:GetPlayerFromCharacter(character)
				local humanoid = character and character:FindFirstChildOfClass("Humanoid")
				if not player or not humanoid then
					return
				end
				local now = os.clock()
				if lastDamageAt[player] and now - lastDamageAt[player] < RNGEventConfig.BLADE_DAMAGE_COOLDOWN_SECONDS then
					return
				end
				lastDamageAt[player] = now
				humanoid:TakeDamage(RNGEventConfig.BLADE_DAMAGE)
			end)

			table.insert(randomObstacleEntries, { part = blade, spinConnection = spinConnection, touchConnection = touchConnection })
		end
	end,
	Stop = function()
		for _, entry in ipairs(randomObstacleEntries) do
			entry.spinConnection:Disconnect()
			entry.touchConnection:Disconnect()
			if entry.part.Parent then
				entry.part:Destroy()
			end
		end
		randomObstacleEntries = {}
	end,
}

-- Exploding Stairs: distinct from Fake Stairs - a handful of steps flash a
-- warning color, then explode (a damage Explosion, and the step vanishes)
-- rather than quietly dropping out from underfoot. The step is hidden
-- (invisible + non-collide) rather than Destroy()ed: with separated floating
-- steps, a permanently missing step leaves an ~8-stud gap rising 4 studs -
-- unjumpable going up - so Stop() must be able to restore the course.
local explodingStairsEntries: { { part: BasePart, originalColor: Color3 } } = {}
local explodingPulseThreads: { thread } = {}
-- Last time each humanoid took blast damage, shared across every explosion
-- in the event. Explosion.Hit fires once per PART it touches (a character is
-- ~16 parts), so an unguarded TakeDamage stacked ~16x into an instant kill
-- from full health; neighboring steps can also detonate the same tick. The
-- cooldown collapses all of that into one hit. Reset in Start/Stop so dead
-- humanoids aren't held across rounds.
local explodingDamagedAt: { [Humanoid]: number } = {}

handlers.ExplodingStairs = {
	Start = function()
		local container = StaircaseService.GetContainer()
		if not container then
			return
		end
		explodingStairsEntries = {}
		explodingPulseThreads = {}
		explodingDamagedAt = {}

		for _, step in ipairs(pickRandomDistinct(getStepsNearPlayers(), RNGEventConfig.EXPLODING_STAIRS_COUNT)) do
			local originalColor = step.Color
			step.Color = Color3.fromRGB(255, 120, 0)
			table.insert(explodingStairsEntries, { part = step, originalColor = originalColor })

			-- Burning-fuse telegraph: the step pulses orange <-> hot yellow
			-- for the warning window instead of sitting in one static tint.
			-- Self-terminating (runs exactly the warning duration).
			table.insert(explodingPulseThreads, task.spawn(function()
				local flashes = math.max(1, math.floor(RNGEventConfig.EXPLODING_STAIRS_WARNING_SECONDS / 0.25))
				for i = 1, flashes do
					if not step.Parent or step.Color == originalColor then
						return -- container cleaned up, or Stop() reverted us
					end
					step.Color = if i % 2 == 0 then Color3.fromRGB(255, 120, 0) else Color3.fromRGB(255, 210, 60)
					task.wait(0.25)
				end
			end))

			task.delay(RNGEventConfig.EXPLODING_STAIRS_WARNING_SECONDS, function()
				-- Guards against a step whose staircase was already cleaned
				-- up (next round started, or Stop() ran but this delayed
				-- callback was already scheduled) - the container's Destroy()
				-- clears Parent on every descendant. Stop() restoring the
				-- original color is also the "this entry was reverted" signal.
				if not step.Parent or step.Color == originalColor then
					return
				end

				local position = step.Position
				step.CanCollide = false
				step.Transparency = 1
				playSoundAt(step, "ExplosionBoom")

				-- One-shot smoke burst; particles render even though the step
				-- itself is now invisible.
				local smoke = Instance.new("ParticleEmitter")
				smoke.Color = ColorSequence.new(Color3.fromRGB(90, 90, 90))
				smoke.Size = NumberSequence.new(1.5, 3)
				smoke.Transparency = NumberSequence.new(0.2, 1)
				smoke.Lifetime = NumberRange.new(0.6, 1.2)
				smoke.Speed = NumberRange.new(6, 12)
				smoke.SpreadAngle = Vector2.new(180, 180)
				smoke.Enabled = false
				smoke.Parent = step
				smoke:Emit(25)
				Debris:AddItem(smoke, 2)

				-- Hot flash under the smoke - one extra Emit, no ongoing cost.
				local flash = Instance.new("ParticleEmitter")
				flash.Color = ColorSequence.new(Color3.fromRGB(255, 160, 40), Color3.fromRGB(255, 60, 20))
				flash.LightEmission = 1
				flash.Size = NumberSequence.new(2, 0)
				flash.Lifetime = NumberRange.new(0.2, 0.4)
				flash.Speed = NumberRange.new(10, 18)
				flash.SpreadAngle = Vector2.new(180, 180)
				flash.Enabled = false
				flash.Parent = step
				flash:Emit(15)
				Debris:AddItem(flash, 1)

				-- Expanding shockwave ring: sells the blast size at a glance
				-- (its final diameter matches the damage radius).
				local ring = Instance.new("Part")
				ring.Name = "ExplosionShockwave"
				ring.Shape = Enum.PartType.Cylinder
				ring.Anchored = true
				ring.CanCollide = false
				ring.Material = Enum.Material.Neon
				ring.Color = Color3.fromRGB(255, 170, 60)
				ring.Transparency = 0.2
				ring.Size = Vector3.new(0.3, 2, 2)
				ring.CFrame = CFrame.new(position) * CFrame.Angles(0, 0, math.rad(90))
				ring.Parent = Workspace
				TweenService:Create(ring, TweenInfo.new(0.5, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Size = Vector3.new(0.3, RNGEventConfig.EXPLODING_STAIRS_BLAST_RADIUS * 2.4, RNGEventConfig.EXPLODING_STAIRS_BLAST_RADIUS * 2.4),
					Transparency = 1,
				}):Play()
				Debris:AddItem(ring, 0.7)

				local explosion = Instance.new("Explosion")
				explosion.Position = position
				explosion.BlastRadius = RNGEventConfig.EXPLODING_STAIRS_BLAST_RADIUS
				explosion.BlastPressure = 0 -- no physics ragdoll-fling; deals a fixed, predictable damage amount instead
				explosion.Hit:Connect(function(hitPart)
					local character = hitPart:FindFirstAncestorOfClass("Model")
					local humanoid = character and character:FindFirstChildOfClass("Humanoid")
					if not humanoid or humanoid.Health <= 0 then
						return
					end
					-- One hit per player per cooldown window, no matter how
					-- many body parts this blast (or a simultaneous neighbor)
					-- touches - see explodingDamagedAt above.
					local now = os.clock()
					local lastHit = explodingDamagedAt[humanoid]
					if lastHit and now - lastHit < RNGEventConfig.EXPLODING_STAIRS_DAMAGE_COOLDOWN_SECONDS then
						return
					end
					explodingDamagedAt[humanoid] = now
					-- Half of MAX health, whatever that currently is - never
					-- flat, never lethal on its own from full health.
					humanoid:TakeDamage(humanoid.MaxHealth * RNGEventConfig.EXPLODING_STAIRS_DAMAGE_FRACTION)
				end)
				explosion.Parent = Workspace
			end)
		end
	end,
	Stop = function()
		for _, thread in ipairs(explodingPulseThreads) do
			task.cancel(thread)
		end
		explodingPulseThreads = {}
		for _, entry in ipairs(explodingStairsEntries) do
			if entry.part.Parent then
				entry.part.Color = entry.originalColor
				entry.part.CanCollide = true
				entry.part.Transparency = 0
			end
		end
		explodingStairsEntries = {}
		explodingDamagedAt = {}
	end,
}

-- Giant Rolling Objects: distinct from Falling Meteors - spawned just above
-- a step a few indices AHEAD of the lead racer (they used to spawn at the
-- top of the course, where nobody is mid-race), so they tumble down the
-- flight toward the leader and everyone behind them.
local rollingThread: thread? = nil
local activeRollingObjects: { BasePart } = {}

handlers.GiantRollingObjects = {
	Start = function()
		local container = StaircaseService.GetContainer()
		if not container then
			return
		end

		rollingThread = task.spawn(function()
			for _ = 1, RNGEventConfig.ROLLING_OBJECT_COUNT do
				-- Recomputed per boulder so the barrage follows the pack.
				local byIndex = buildStepIndexMap()
				local spawnIndex = getLeadStepIndex() + RNGEventConfig.ROLLING_SPAWN_AHEAD_STEPS
				local step = byIndex[spawnIndex]
				while not step and spawnIndex > 1 do
					spawnIndex -= 1
					step = byIndex[spawnIndex]
				end
				if not step then
					break
				end

				local ball = Instance.new("Part")
				ball.Name = "RollingBoulder"
				ball.Shape = Enum.PartType.Ball
				ball.Size = RNGEventConfig.ROLLING_OBJECT_SIZE
				ball.Color = Color3.fromRGB(99, 95, 98) -- Dark stone grey
				ball.Material = Enum.Material.Plastic
				ball.CanCollide = true
				ball.Position = step.Position + Vector3.new(0, 5, 0)
				ball.AssemblyAngularVelocity = Vector3.new(math.random(-10, 10), math.random(-10, 10), math.random(-10, 10))

				local dust = Instance.new("ParticleEmitter")
				dust.Color = ColorSequence.new(Color3.fromRGB(160, 150, 140))
				dust.Size = NumberSequence.new(1, 2.5)
				dust.Transparency = NumberSequence.new(0.4, 1)
				dust.Lifetime = NumberRange.new(0.5, 0.9)
				dust.Rate = 15
				dust.Speed = NumberRange.new(2, 5)
				dust.Parent = ball

				ball.Parent = Workspace
				playSoundAt(ball, "BoulderRoll") -- looped rumble; dies with the boulder

				table.insert(activeRollingObjects, ball)
				Debris:AddItem(ball, RNGEventConfig.ROLLING_OBJECT_LIFETIME_SECONDS)
				task.wait(RNGEventConfig.ROLLING_OBJECT_INTERVAL_SECONDS)
			end
		end)
	end,
	Stop = function()
		if rollingThread then
			task.cancel(rollingThread)
			rollingThread = nil
		end
		for _, ball in ipairs(activeRollingObjects) do
			if ball.Parent then
				ball:Destroy()
			end
		end
		activeRollingObjects = {}
	end,
}

-- (Fog Bank was removed in Phase 2 - it never changed how anyone played.
-- Its roster slot went to the Tornado below.)

-- Crumbling Steps: steps near racers crack (tint + shake), collapse with a
-- dust burst, stay gone a few seconds, then return. Time-based waves,
-- unlike Fake Stairs which trigger on touch.
local crumbleEntries: { { part: BasePart, originalColor: Color3, originalCFrame: CFrame } } = {}
local crumbleThreads: { thread } = {}

handlers.CrumblingSteps = {
	Start = function()
		crumbleEntries = {}
		crumbleThreads = {}

		for _, step in ipairs(pickRandomDistinct(getStepsNearPlayers(), RNGEventConfig.CRUMBLING_STEP_COUNT)) do
			local entry = { part = step, originalColor = step.Color, originalCFrame = step.CFrame }
			table.insert(crumbleEntries, entry)

			table.insert(crumbleThreads, task.spawn(function()
				step.Color = RNGEventConfig.CRUMBLE_COLOR

				-- Shake in place as the warning
				local shakeSteps = 6
				for _ = 1, shakeSteps do
					step.CFrame = entry.originalCFrame
						* CFrame.new(math.random(-15, 15) / 100, 0, math.random(-15, 15) / 100)
					task.wait(RNGEventConfig.CRUMBLE_SHAKE_SECONDS / shakeSteps)
				end
				step.CFrame = entry.originalCFrame

				-- Collapse: dust + sound, then hide
				local dust = Instance.new("ParticleEmitter")
				dust.Color = ColorSequence.new(Color3.fromRGB(150, 145, 140))
				dust.Size = NumberSequence.new(1.2, 2.5)
				dust.Transparency = NumberSequence.new(0.3, 1)
				dust.Lifetime = NumberRange.new(0.5, 1)
				dust.Speed = NumberRange.new(4, 8)
				dust.SpreadAngle = Vector2.new(180, 180)
				dust.Enabled = false
				dust.Parent = step
				dust:Emit(20)
				Debris:AddItem(dust, 2)
				playSoundAt(step, "StepCrumble")

				step.CanCollide = false
				step.Transparency = 1
				task.wait(RNGEventConfig.CRUMBLE_HIDDEN_SECONDS)

				if step.Parent then
					step.CanCollide = true
					step.Transparency = 0
					step.Color = entry.originalColor
				end
			end))
		end
	end,
	Stop = function()
		for _, thread in ipairs(crumbleThreads) do
			task.cancel(thread)
		end
		crumbleThreads = {}
		for _, entry in ipairs(crumbleEntries) do
			if entry.part.Parent then
				entry.part.CFrame = entry.originalCFrame
				entry.part.CanCollide = true
				entry.part.Transparency = 0
				entry.part.Color = entry.originalColor
			end
		end
		crumbleEntries = {}
	end,
}

-- Falling Debris: heavy stone blocks drop near the racers and lie on the
-- stairs as brief obstacles before crumbling away. Distinct from meteors
-- (fiery, fast, bouncy) - debris is slow, blocky, and blocks the path.
local debrisThread: thread? = nil
local activeDebris: { BasePart } = {}

handlers.FallingDebris = {
	Start = function()
		debrisThread = task.spawn(function()
			-- A little size/color variety so a pile of blocks reads as
			-- rubble rather than cloned crates.
			local rubbleColors = {
				Color3.fromRGB(120, 116, 120),
				Color3.fromRGB(99, 95, 98),
				Color3.fromRGB(140, 130, 118),
			}
			for _ = 1, RNGEventConfig.DEBRIS_COUNT do
				local targets = getStepsNearPlayers()
				if #targets > 0 then
					local step = targets[math.random(1, #targets)]
					local block = Instance.new("Part")
					block.Name = "FallingDebris"
					block.Size = RNGEventConfig.DEBRIS_SIZE * (0.8 + math.random() * 0.5)
					block.Color = rubbleColors[math.random(1, #rubbleColors)]
					block.Material = Enum.Material.Plastic
					block.CanCollide = true
					block.CFrame = CFrame.new(step.Position + Vector3.new(0, RNGEventConfig.DEBRIS_FALL_HEIGHT, 0))
						* CFrame.Angles(math.random() * 0.6, math.random() * math.pi, math.random() * 0.6)
					block.AssemblyLinearVelocity = Vector3.new(0, -RNGEventConfig.DEBRIS_DROP_SPEED, 0)
					block.AssemblyAngularVelocity = Vector3.new(math.random(-6, 6), math.random(-6, 6), math.random(-6, 6))

					-- First touch: impact thud + dust burst; and a block that
					-- lands ON someone (still falling fast) actually hurts.
					local impactPlayed = false
					block.Touched:Connect(function(hit)
						local character = hit:FindFirstAncestorOfClass("Model")
						local humanoid = character and character:FindFirstChildOfClass("Humanoid")
						if humanoid and block.AssemblyLinearVelocity.Y < -15 then
							humanoid:TakeDamage(RNGEventConfig.DEBRIS_HIT_DAMAGE)
						end

						if impactPlayed then
							return
						end
						impactPlayed = true
						playSoundAt(block, "DebrisImpact")

						local dust = Instance.new("ParticleEmitter")
						dust.Color = ColorSequence.new(Color3.fromRGB(150, 145, 140))
						dust.Size = NumberSequence.new(1.2, 2.5)
						dust.Transparency = NumberSequence.new(0.3, 1)
						dust.Lifetime = NumberRange.new(0.4, 0.8)
						dust.Speed = NumberRange.new(4, 8)
						dust.SpreadAngle = Vector2.new(180, 180)
						dust.Enabled = false
						dust.Parent = block
						dust:Emit(15)
					end)

					block.Parent = Workspace
					table.insert(activeDebris, block)
					Debris:AddItem(block, RNGEventConfig.DEBRIS_LIFETIME_SECONDS)
				end
				task.wait(RNGEventConfig.DEBRIS_INTERVAL_SECONDS)
			end
		end)
	end,
	Stop = function()
		if debrisThread then
			task.cancel(debrisThread)
			debrisThread = nil
		end
		for _, block in ipairs(activeDebris) do
			if block.Parent then
				block:Destroy()
			end
		end
		activeDebris = {}
	end,
}

-- Toxic Cloud: a big green cloud spawns at the racers and drifts up the
-- course over the event's duration, damaging anyone who lingers inside it.
local toxicCloud: BasePart? = nil
local toxicThread: thread? = nil

handlers.ToxicCloud = {
	Start = function(_players: { Player }, duration: number)
		local candidates = getStepsNearPlayers()
		if #candidates == 0 then
			return
		end
		local startStep = candidates[math.random(1, #candidates)]
		local startIndex = tonumber(startStep.Name:match("^Step(%d+)$")) or 1

		-- Drift target: TOXIC_TRAVEL_STEPS ahead (or the highest step that exists)
		local byIndex = buildStepIndexMap()
		local targetIndex = startIndex + RNGEventConfig.TOXIC_TRAVEL_STEPS
		local targetStep = byIndex[targetIndex]
		while not targetStep and targetIndex > startIndex do
			targetIndex -= 1
			targetStep = byIndex[targetIndex]
		end
		targetStep = targetStep or startStep

		local cloud = Instance.new("Part")
		cloud.Name = "ToxicCloud"
		cloud.Shape = Enum.PartType.Ball
		-- Visible diameter slightly under the damage diameter (2 * radius),
		-- so "inside the cloud" always means "taking damage", never the
		-- other way around.
		cloud.Size = Vector3.one * (RNGEventConfig.TOXIC_RADIUS * 1.8)
		cloud.Anchored = true
		cloud.CanCollide = false
		cloud.Material = Enum.Material.Plastic
		cloud.Color = Color3.fromRGB(110, 200, 90)
		-- More opaque than v1 (0.45): the sphere must read as a solid THING
		-- to stay out of, not a tint you can squint through.
		cloud.Transparency = 0.35
		cloud.Position = startStep.Position + Vector3.new(0, 6, 0)

		local fumes = Instance.new("ParticleEmitter")
		fumes.Color = ColorSequence.new(Color3.fromRGB(120, 220, 100), Color3.fromRGB(70, 150, 60))
		fumes.LightEmission = 0.4
		fumes.Size = NumberSequence.new(2, 4.5)
		fumes.Transparency = NumberSequence.new(0.25, 1)
		fumes.Lifetime = NumberRange.new(1, 1.8)
		fumes.Rate = 40
		fumes.Speed = NumberRange.new(2, 4)
		fumes.SpreadAngle = Vector2.new(180, 180)
		fumes.Parent = cloud

		-- Heavy vapor sinking off the underside - poison gas pools downward,
		-- which is what makes "don't stand under/in it" legible instantly.
		local sink = Instance.new("ParticleEmitter")
		sink.Color = ColorSequence.new(Color3.fromRGB(90, 180, 70))
		sink.Size = NumberSequence.new(1.5, 3)
		sink.Transparency = NumberSequence.new(0.35, 1)
		sink.Lifetime = NumberRange.new(0.8, 1.4)
		sink.Rate = 18
		sink.Speed = NumberRange.new(3, 6)
		sink.Acceleration = Vector3.new(0, -14, 0)
		sink.SpreadAngle = Vector2.new(40, 40)
		sink.EmissionDirection = Enum.NormalId.Bottom
		sink.Parent = cloud

		local glow = Instance.new("PointLight")
		glow.Color = Color3.fromRGB(120, 220, 100)
		glow.Brightness = 1.5
		glow.Range = 18
		glow.Parent = cloud

		cloud.Parent = Workspace
		toxicCloud = cloud
		playSoundAt(cloud, "ToxicBubbles")

		TweenService:Create(cloud, TweenInfo.new(duration, Enum.EasingStyle.Linear), {
			Position = targetStep.Position + Vector3.new(0, 6, 0),
		}):Play()

		-- Lingering inside costs health, tick by tick
		toxicThread = task.spawn(function()
			while true do
				for _, player in ipairs(RoundService.GetActivePlayers()) do
					local character = player.Character
					local root = character and character:FindFirstChild("HumanoidRootPart")
					local humanoid = character and character:FindFirstChildOfClass("Humanoid")
					if root and root:IsA("BasePart") and humanoid then
						if (root.Position - cloud.Position).Magnitude <= RNGEventConfig.TOXIC_RADIUS then
							humanoid:TakeDamage(RNGEventConfig.TOXIC_DAMAGE)
						end
					end
				end
				task.wait(RNGEventConfig.TOXIC_DAMAGE_INTERVAL_SECONDS)
			end
		end)
	end,
	Stop = function()
		if toxicThread then
			task.cancel(toxicThread)
			toxicThread = nil
		end
		if toxicCloud then
			toxicCloud:Destroy()
			toxicCloud = nil
		end
	end,
}

-- Tornado (Epic): a visible funnel wanders up the course at a steady,
-- readable pace. Racers inside PULL_RADIUS are dragged toward the eye
-- (VectorForce, like Wind - constraints simulate on the owning client, so
-- forces actually move player characters); anyone who lets it reach
-- THROW_RADIUS is flung up and away once per cooldown. The steady drift is
-- what keeps it fair: watch its line, take the wide side of the step.
local tornadoParts: { BasePart } = {}
local tornadoForces: { [Player]: { attachment: Attachment, vectorForce: VectorForce } } = {}
local tornadoConnection: RBXScriptConnection? = nil

handlers.Tornado = {
	Start = function(players: { Player })
		local byIndex = buildStepIndexMap()
		if not next(byIndex) then
			return
		end

		-- Start at the back of the pack and drift up the course.
		local startIndex = math.huge
		for _, player in ipairs(RoundService.GetActivePlayers()) do
			startIndex = math.min(startIndex, playerStepIndex[player] or 0)
		end
		if startIndex == math.huge then
			startIndex = 0
		end
		startIndex = math.max(1, startIndex)

		-- Funnel: stacked spinning cylinders widening with height, dust
		-- pouring off each ring. (Cylinders lie along X; rolled 90° upright.)
		local segments = 4
		local segmentHeight = RNGEventConfig.TORNADO_HEIGHT / segments
		tornadoParts = {}
		for i = 1, segments do
			local alpha = (i - 0.5) / segments
			local radius = RNGEventConfig.TORNADO_BASE_RADIUS
				+ (RNGEventConfig.TORNADO_TOP_RADIUS - RNGEventConfig.TORNADO_BASE_RADIUS) * alpha
			local ring = Instance.new("Part")
			ring.Name = "TornadoFunnel"
			ring.Shape = Enum.PartType.Cylinder
			ring.Anchored = true
			ring.CanCollide = false
			ring.Material = Enum.Material.Plastic
			ring.Color = Color3.fromRGB(150, 148, 155)
			ring.Transparency = 0.35 + alpha * 0.25
			ring.Size = Vector3.new(segmentHeight, radius * 2, radius * 2)

			local swirl = Instance.new("ParticleEmitter")
			swirl.Color = ColorSequence.new(Color3.fromRGB(170, 165, 160), Color3.fromRGB(120, 115, 112))
			swirl.Size = NumberSequence.new(1.5, 3.5)
			swirl.Transparency = NumberSequence.new(0.35, 1)
			swirl.Lifetime = NumberRange.new(0.5, 1)
			swirl.Rate = 25
			swirl.Speed = NumberRange.new(10, 18)
			swirl.SpreadAngle = Vector2.new(180, 180)
			swirl.Parent = ring

			ring.Parent = Workspace
			table.insert(tornadoParts, ring)
		end
		playSoundAt(tornadoParts[1], "TornadoRoar") -- looped; dies with the funnel

		-- Orbiting debris chunks sell the suction.
		local chunks: { BasePart } = {}
		for i = 1, 4 do
			local chunk = Instance.new("Part")
			chunk.Name = "TornadoDebris"
			chunk.Anchored = true
			chunk.CanCollide = false
			chunk.Material = Enum.Material.Plastic
			chunk.Color = Color3.fromRGB(105, 64, 40)
			chunk.Size = Vector3.one * (1 + math.random() * 1.2)
			chunk.Parent = Workspace
			table.insert(chunks, chunk)
			table.insert(tornadoParts, chunk)
		end

		-- Per-player force rigs (same pattern as Wind).
		tornadoForces = {}
		for _, player in ipairs(players) do
			local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				local attachment = Instance.new("Attachment")
				attachment.Name = "TornadoAttachment"
				attachment.Parent = root
				local vectorForce = Instance.new("VectorForce")
				vectorForce.Name = "TornadoForce"
				vectorForce.Attachment0 = attachment
				vectorForce.Force = Vector3.zero
				vectorForce.RelativeTo = Enum.ActuatorRelativeTo.World
				vectorForce.Parent = root
				tornadoForces[player] = { attachment = attachment, vectorForce = vectorForce }
			end
		end

		local progress = startIndex
		local spin = 0
		local throwCooldownUntil: { [Player]: number } = {}
		local throwUntil: { [Player]: number } = {}
		local throwVector: { [Player]: Vector3 } = {}

		tornadoConnection = RunService.Heartbeat:Connect(function(dt)
			progress += dt * RNGEventConfig.TORNADO_STEPS_PER_SECOND
			spin += dt * 6

			-- Funnel base: interpolate between consecutive step positions so
			-- the drift is smooth even across turns; clamp at the top.
			local lower = byIndex[math.floor(progress)]
			local upper = byIndex[math.floor(progress) + 1]
			local base: Vector3
			if lower and upper then
				base = lower.Position:Lerp(upper.Position, progress - math.floor(progress))
			elseif lower then
				base = lower.Position
			else
				return -- ran off the top of the course; hold position
			end

			for i, ring in ipairs(tornadoParts) do
				if ring.Name == "TornadoFunnel" then
					local height = (i - 0.5) * segmentHeight
					ring.CFrame = CFrame.new(base + Vector3.new(0, height, 0))
						* CFrame.Angles(0, spin * (1 + i * 0.3), 0)
						* CFrame.Angles(0, 0, math.rad(90))
				end
			end
			for i, chunk in ipairs(chunks) do
				local angle = spin * 2 + i * (math.pi / 2)
				local orbitRadius = 6 + i * 1.5
				chunk.CFrame = CFrame.new(base + Vector3.new(
					math.cos(angle) * orbitRadius,
					4 + i * 4 + math.sin(spin * 3 + i) * 1.5,
					math.sin(angle) * orbitRadius
				)) * CFrame.Angles(spin, angle, 0)
			end

			-- Pull / throw
			local now = os.clock()
			for player, rig in pairs(tornadoForces) do
				local root = rig.vectorForce.Parent
				if not (root and root:IsA("BasePart") and root.Parent) then
					continue
				end
				local delta = base - root.Position
				local flat = Vector3.new(delta.X, 0, delta.Z)
				local distance = flat.Magnitude

				if now < (throwUntil[player] or 0) then
					rig.vectorForce.Force = throwVector[player] or Vector3.zero
				elseif distance < RNGEventConfig.TORNADO_THROW_RADIUS and now >= (throwCooldownUntil[player] or 0) then
					local away = if distance > 0.1 then -flat.Unit else Vector3.xAxis
					throwVector[player] = (Vector3.yAxis * 0.75 + away * 0.65) * RNGEventConfig.TORNADO_THROW_FORCE
					throwUntil[player] = now + RNGEventConfig.TORNADO_THROW_SECONDS
					throwCooldownUntil[player] = now + RNGEventConfig.TORNADO_THROW_COOLDOWN_SECONDS
					rig.vectorForce.Force = throwVector[player]
				elseif distance < RNGEventConfig.TORNADO_PULL_RADIUS and distance > 0.1 then
					rig.vectorForce.Force = flat.Unit * RNGEventConfig.TORNADO_PULL_FORCE
				else
					rig.vectorForce.Force = Vector3.zero
				end
			end
		end)
	end,
	Stop = function()
		if tornadoConnection then
			tornadoConnection:Disconnect()
			tornadoConnection = nil
		end
		for _, rig in pairs(tornadoForces) do
			rig.vectorForce:Destroy()
			rig.attachment:Destroy()
		end
		tornadoForces = {}
		for _, part in ipairs(tornadoParts) do
			if part.Parent then
				part:Destroy()
			end
		end
		tornadoParts = {}
	end,
}

-- Earthquake (Epic): the whole nearby course shudders - steps jitter in
-- waves, rocks rain down, and every few seconds a couple of steps give way
-- entirely for a moment (route around the hole or wait it out). The camera
-- shake is client-side: EventController sees the "Earthquake" banner
-- broadcast and shakes each player's own camera for the duration.
local quakeThreads: { thread } = {}
local quakeOriginalCFrames: { [BasePart]: CFrame } = {}
local quakeCollapsedEntries: { { part: BasePart, originalColor: Color3 } } = {}
local quakeRocks: { BasePart } = {}
local quakeRumblePart: BasePart? = nil

handlers.Earthquake = {
	Start = function()
		quakeThreads = {}
		quakeOriginalCFrames = {}
		quakeCollapsedEntries = {}
		quakeRocks = {}

		-- Looped rumble from an invisible emitter part parked at the pack.
		local anchorSteps = getStepsNearPlayers()
		if anchorSteps[1] then
			local rumble = Instance.new("Part")
			rumble.Name = "QuakeRumble"
			rumble.Anchored = true
			rumble.CanCollide = false
			rumble.Transparency = 1
			rumble.Size = Vector3.one
			rumble.Position = anchorSteps[1].Position
			rumble.Parent = Workspace
			quakeRumblePart = rumble
			playSoundAt(rumble, "EarthquakeRumble")
		end

		-- Jitter waves: nearby steps shudder around their true CFrame.
		table.insert(quakeThreads, task.spawn(function()
			while true do
				local steps = getStepsNearPlayers()
				for _, step in ipairs(steps) do
					if not quakeOriginalCFrames[step] then
						quakeOriginalCFrames[step] = step.CFrame
					end
				end
				for _ = 1, 4 do
					local offset = RNGEventConfig.QUAKE_SHAKE_OFFSET
					for _, step in ipairs(steps) do
						local original = quakeOriginalCFrames[step]
						if original and step.Parent then
							step.CFrame = original * CFrame.new(
								(math.random() - 0.5) * 2 * offset,
								(math.random() - 0.5) * offset,
								(math.random() - 0.5) * 2 * offset
							)
						end
					end
					task.wait(0.08)
				end
				for _, step in ipairs(steps) do
					local original = quakeOriginalCFrames[step]
					if original and step.Parent then
						step.CFrame = original
					end
				end
				task.wait(RNGEventConfig.QUAKE_WAVE_INTERVAL_SECONDS)
			end
		end))

		-- Falling rocks: small physical debris raining near the pack.
		table.insert(quakeThreads, task.spawn(function()
			while true do
				local targets = getStepsNearPlayers()
				if #targets > 0 then
					local step = targets[math.random(1, #targets)]
					local rock = Instance.new("Part")
					rock.Name = "QuakeRock"
					rock.Size = RNGEventConfig.QUAKE_ROCK_SIZE * (0.7 + math.random() * 0.6)
					rock.Color = Color3.fromRGB(99, 95, 98)
					rock.Material = Enum.Material.Plastic
					rock.CanCollide = true
					rock.CFrame = CFrame.new(step.Position + Vector3.new(
						math.random(-4, 4),
						RNGEventConfig.QUAKE_ROCK_FALL_HEIGHT,
						math.random(-4, 4)
					)) * CFrame.Angles(math.random() * 2, math.random() * 2, math.random() * 2)
					rock.AssemblyAngularVelocity = Vector3.new(math.random(-8, 8), math.random(-8, 8), math.random(-8, 8))
					rock.Parent = Workspace
					table.insert(quakeRocks, rock)
					Debris:AddItem(rock, 5)
				end
				task.wait(RNGEventConfig.QUAKE_ROCK_INTERVAL_SECONDS)
			end
		end))

		-- Collapses: a couple of nearby steps give way, then return.
		table.insert(quakeThreads, task.spawn(function()
			while true do
				task.wait(RNGEventConfig.QUAKE_COLLAPSE_INTERVAL_SECONDS)
				for _, step in ipairs(pickRandomDistinct(getStepsNearPlayers(), RNGEventConfig.QUAKE_COLLAPSE_COUNT)) do
					local entry = { part = step, originalColor = step.Color }
					table.insert(quakeCollapsedEntries, entry)
					task.spawn(function()
						local dust = Instance.new("ParticleEmitter")
						dust.Color = ColorSequence.new(Color3.fromRGB(150, 145, 140))
						dust.Size = NumberSequence.new(1.2, 2.5)
						dust.Transparency = NumberSequence.new(0.3, 1)
						dust.Lifetime = NumberRange.new(0.5, 1)
						dust.Speed = NumberRange.new(4, 8)
						dust.SpreadAngle = Vector2.new(180, 180)
						dust.Enabled = false
						dust.Parent = step
						dust:Emit(18)
						Debris:AddItem(dust, 2)
						playSoundAt(step, "StepCrumble")

						step.CanCollide = false
						step.Transparency = 1
						task.wait(RNGEventConfig.QUAKE_COLLAPSE_HIDDEN_SECONDS)
						if step.Parent then
							step.CanCollide = true
							step.Transparency = 0
							step.Color = entry.originalColor
						end
					end)
				end
			end
		end))
	end,
	Stop = function()
		for _, thread in ipairs(quakeThreads) do
			task.cancel(thread)
		end
		quakeThreads = {}
		for step, original in pairs(quakeOriginalCFrames) do
			if step.Parent then
				step.CFrame = original
			end
		end
		quakeOriginalCFrames = {}
		for _, entry in ipairs(quakeCollapsedEntries) do
			if entry.part.Parent then
				entry.part.CanCollide = true
				entry.part.Transparency = 0
				entry.part.Color = entry.originalColor
			end
		end
		quakeCollapsedEntries = {}
		for _, rock in ipairs(quakeRocks) do
			if rock.Parent then
				rock:Destroy()
			end
		end
		quakeRocks = {}
		if quakeRumblePart then
			quakeRumblePart:Destroy()
			quakeRumblePart = nil
		end
	end,
}

-- Fire Wall (Rare): a burning wall ignites a few steps BEHIND the lowest
-- racer and climbs the course at a fixed pace - the whole pack has to keep
-- moving. It spawns smoldering (translucent, harmless, roaring) for a
-- warning window before igniting, and its face always spans the path
-- (oriented by the step it's crossing).
local fireWallPart: BasePart? = nil
local fireWallConnection: RBXScriptConnection? = nil
local fireWallTouchConnection: RBXScriptConnection? = nil

handlers.FireWall = {
	Start = function()
		local byIndex = buildStepIndexMap()
		if not next(byIndex) then
			return
		end

		local lowest = math.huge
		for _, player in ipairs(RoundService.GetActivePlayers()) do
			lowest = math.min(lowest, playerStepIndex[player] or 0)
		end
		if lowest == math.huge then
			lowest = 0
		end
		local startProgress = math.max(1, lowest - RNGEventConfig.FIREWALL_START_BEHIND_STEPS)

		local wall = Instance.new("Part")
		wall.Name = "FireWall"
		wall.Anchored = true
		wall.CanCollide = false
		wall.Material = Enum.Material.Neon
		wall.Color = Color3.fromRGB(255, 120, 20)
		wall.Transparency = 0.75 -- smoldering warning phase
		wall.Size = RNGEventConfig.FIREWALL_SIZE

		local flames = Instance.new("ParticleEmitter")
		flames.Color = ColorSequence.new(Color3.fromRGB(255, 180, 60), Color3.fromRGB(255, 60, 20))
		flames.LightEmission = 1
		flames.Size = NumberSequence.new(3, 0.5)
		flames.Transparency = NumberSequence.new(0.15, 1)
		flames.Lifetime = NumberRange.new(0.6, 1.1)
		flames.Rate = 60
		flames.Speed = NumberRange.new(10, 18)
		flames.SpreadAngle = Vector2.new(25, 25)
		flames.EmissionDirection = Enum.NormalId.Top
		flames.Parent = wall

		local smoke = Instance.new("ParticleEmitter")
		smoke.Color = ColorSequence.new(Color3.fromRGB(60, 55, 50))
		smoke.Size = NumberSequence.new(3, 7)
		smoke.Transparency = NumberSequence.new(0.4, 1)
		smoke.Lifetime = NumberRange.new(1.4, 2.4)
		smoke.Rate = 25
		smoke.Speed = NumberRange.new(8, 14)
		smoke.SpreadAngle = Vector2.new(30, 30)
		smoke.EmissionDirection = Enum.NormalId.Top
		smoke.Parent = wall

		-- Heat shimmer: tiny bright motes drifting off the face.
		local heat = Instance.new("ParticleEmitter")
		heat.Color = ColorSequence.new(Color3.fromRGB(255, 230, 160))
		heat.LightEmission = 1
		heat.Size = NumberSequence.new(0.4, 0)
		heat.Lifetime = NumberRange.new(0.4, 0.8)
		heat.Rate = 30
		heat.Speed = NumberRange.new(4, 8)
		heat.SpreadAngle = Vector2.new(180, 180)
		heat.Parent = wall

		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 130, 40)
		light.Brightness = 3
		light.Range = 40
		light.Parent = wall

		local function wallCFrameAt(progress: number): CFrame?
			local lower = byIndex[math.floor(progress)]
			local upper = byIndex[math.floor(progress) + 1]
			if lower and upper then
				local blended = lower.CFrame:Lerp(upper.CFrame, progress - math.floor(progress))
				return blended * CFrame.new(0, RNGEventConfig.FIREWALL_SIZE.Y / 2 - 2, 0)
			elseif lower then
				return lower.CFrame * CFrame.new(0, RNGEventConfig.FIREWALL_SIZE.Y / 2 - 2, 0)
			end
			return nil
		end

		wall.CFrame = wallCFrameAt(startProgress) or CFrame.new()
		wall.Parent = Workspace
		fireWallPart = wall
		playSoundAt(wall, "FireRoar") -- looped; dies with the wall

		-- Damage arms only once the warning window ends and the wall ignites.
		local ignited = false
		local lastDamageAt: { [Player]: number } = {}
		fireWallTouchConnection = wall.Touched:Connect(function(hit)
			if not ignited then
				return
			end
			local character = hit:FindFirstAncestorOfClass("Model")
			local player = character and Players:GetPlayerFromCharacter(character)
			local humanoid = character and character:FindFirstChildOfClass("Humanoid")
			if not player or not humanoid then
				return
			end
			local now = os.clock()
			if lastDamageAt[player] and now - lastDamageAt[player] < RNGEventConfig.FIREWALL_DAMAGE_COOLDOWN_SECONDS then
				return
			end
			lastDamageAt[player] = now
			humanoid:TakeDamage(RNGEventConfig.FIREWALL_DAMAGE)
		end)

		task.delay(RNGEventConfig.FIREWALL_WARNING_SECONDS, function()
			if wall.Parent then
				ignited = true
				wall.Transparency = 0.25
			end
		end)

		-- The climb: holds still through the warning, then advances.
		local progress = startProgress
		local elapsed = 0
		fireWallConnection = RunService.Heartbeat:Connect(function(dt)
			elapsed += dt
			if elapsed < RNGEventConfig.FIREWALL_WARNING_SECONDS then
				return
			end
			progress += dt * RNGEventConfig.FIREWALL_STEPS_PER_SECOND
			local cframe = wallCFrameAt(progress)
			if cframe then
				wall.CFrame = cframe
			end
		end)
	end,
	Stop = function()
		if fireWallConnection then
			fireWallConnection:Disconnect()
			fireWallConnection = nil
		end
		if fireWallTouchConnection then
			fireWallTouchConnection:Disconnect()
			fireWallTouchConnection = nil
		end
		if fireWallPart then
			fireWallPart:Destroy()
			fireWallPart = nil
		end
	end,
}

-- Chaos Mode (Legendary): runs 2-3 other events simultaneously for its
-- duration. Never picks ChaosMode itself, and never two events from the
-- same ConflictGroup (e.g. Low + High Gravity, which fight over
-- Workspace.Gravity) - that's what keeps the chaos fair rather than
-- contradictory.
local chaosSubEvents: { any } = {}

handlers.ChaosMode = {
	Start = function(players: { Player }, duration: number)
		local pool = {}
		for _, event in ipairs(RNGEventConfig.EVENTS) do
			if event.Id ~= "ChaosMode" then
				table.insert(pool, event)
			end
		end

		chaosSubEvents = {}
		local usedGroups: { [string]: boolean } = {}
		local target = math.random(RNGEventConfig.CHAOS_MIN_EVENTS, RNGEventConfig.CHAOS_MAX_EVENTS)
		while #chaosSubEvents < target and #pool > 0 do
			local candidate = table.remove(pool, math.random(1, #pool))
			local group = candidate.ConflictGroup
			if not (group and usedGroups[group]) then
				if group then
					usedGroups[group] = true
				end
				table.insert(chaosSubEvents, candidate)
			end
		end

		local names = {}
		for _, sub in ipairs(chaosSubEvents) do
			table.insert(names, sub.Name)
			local handler = handlers[sub.Id]
			if handler then
				handler.Start(players, duration)
			end
		end
		print("[RNGEventService] Chaos Mode: " .. table.concat(names, " + "))
	end,
	Stop = function(players: { Player })
		for _, sub in ipairs(chaosSubEvents) do
			local handler = handlers[sub.Id]
			if handler then
				handler.Stop(players)
			end
		end
		chaosSubEvents = {}
	end,
}

-- // Selection + run loop

local lastEventId: string? = nil

-- Admin panel state: events an admin has switched off (skipped by the
-- random picker; explicit ForceEvent still works), and an optional queued
-- override the next scheduled slot uses instead of rolling. Session-only.
local disabledEvents: { [string]: boolean } = {}
local queuedEventId: string? = nil

local function eventWeight(event): number
	local rarity = RNGEventConfig.RARITIES[event.Rarity]
	return if rarity then rarity.Weight else 1
end

-- Anti-repeat for the top tier: after a Legendary rolls naturally, the
-- picker keeps Legendary events out of the pool for the next
-- MIN_ROLLS_BETWEEN_LEGENDARY rolls (config). Everything below Legendary
-- stays pure RNG; admin ForceEvent/QueueNextEvent bypass pickEvent
-- entirely, so they're never suppressed. math.huge = no Legendary has
-- rolled yet, so nothing is suppressed at boot.
local rollsSinceLegendary = math.huge

-- Rarity-weighted pick over every enabled event except the one that just
-- ran, so the same event never fires twice in a row. Returns nil if an
-- admin has disabled everything (the loop just skips that slot).
local function pickEvent()
	local legendaryGap = RNGEventConfig.MIN_ROLLS_BETWEEN_LEGENDARY or 0
	local pool = {}
	local total = 0
	for _, event in ipairs(RNGEventConfig.EVENTS) do
		local legendarySuppressed = event.Rarity == "Legendary" and rollsSinceLegendary < legendaryGap
		if event.Id ~= lastEventId and not disabledEvents[event.Id] and not legendarySuppressed then
			table.insert(pool, event)
			total += eventWeight(event)
		end
	end
	if #pool == 0 then
		return nil
	end

	local picked = pool[1]
	local roll = math.random() * total
	local cumulative = 0
	for _, event in ipairs(pool) do
		cumulative += eventWeight(event)
		if roll <= cumulative then
			picked = event
			break
		end
	end

	if picked.Rarity == "Legendary" then
		rollsSinceLegendary = 0
	elseif rollsSinceLegendary ~= math.huge then
		rollsSinceLegendary += 1
	end
	return picked
end

local function runEvent(event)
	local handler = handlers[event.Id]
	if not handler then
		warn("[RNGEventService] no handler for event id " .. event.Id)
		return
	end

	local players = RoundService.GetActivePlayers()
	lastEventId = event.Id
	print(("[RNGEventService] %s (%ds, %s)"):format(event.Name, event.Duration, event.Rarity or "Common"))
	eventTriggeredRemote:FireAllClients(event.Name, event.Duration, event.Rarity or "Common")

	handler.Start(players, event.Duration)
	task.wait(event.Duration)
	handler.Stop(players)

	eventEndedRemote:FireAllClients()
end

-- Shared lookup for the admin hooks: by Id or display Name, case- and
-- space-insensitive.
local function findEvent(query: string?)
	if type(query) ~= "string" then
		return nil
	end
	local normalized = query:lower():gsub("%s", "")
	for _, event in ipairs(RNGEventConfig.EVENTS) do
		if event.Id:lower() == normalized or event.Name:lower():gsub("%s", "") == normalized then
			return event
		end
	end
	return nil
end

local function eventLoop()
	while RoundService.GetStatus() == "Racing" do
		local interval = math.random(RNGEventConfig.MIN_INTERVAL_SECONDS, RNGEventConfig.MAX_INTERVAL_SECONDS)
		task.wait(interval)
		if RoundService.GetStatus() ~= "Racing" then
			break
		end
		-- A queued admin override claims this slot; otherwise roll normally.
		local event = nil
		if queuedEventId then
			event = findEvent(queuedEventId)
			queuedEventId = nil
		end
		event = event or pickEvent()
		if event then
			runEvent(event)
		end
	end
end

-- Admin hook: force a specific event immediately during a race. Runs
-- alongside the normal loop, so it can overlap the scheduled event -
-- acceptable for an admin override. Works even on disabled events (the
-- disable only mutes the random picker; an explicit force is explicit).
function RNGEventService.ForceEvent(query: string): boolean
	if RoundService.GetStatus() ~= "Racing" then
		return false
	end
	local event = findEvent(query)
	if event then
		task.spawn(runEvent, event)
		return true
	end
	return false
end

-- Admin hook: the next scheduled event slot runs this event instead of a
-- random roll (works from the lobby too - it waits for the next slot).
function RNGEventService.QueueNextEvent(query: string): boolean
	local event = findEvent(query)
	if not event then
		return false
	end
	queuedEventId = event.Id
	return true
end

-- Admin hook: remove/restore an event from the random rotation.
function RNGEventService.SetEventEnabled(query: string, enabled: boolean): boolean
	local event = findEvent(query)
	if not event then
		return false
	end
	disabledEvents[event.Id] = if enabled then nil else true
	return true
end

-- Admin panel snapshot: every event with its live enabled/queued state.
function RNGEventService.GetEventStates(): { { Id: string, Name: string, Rarity: string, Enabled: boolean, Queued: boolean } }
	local states = {}
	for _, event in ipairs(RNGEventConfig.EVENTS) do
		table.insert(states, {
			Id = event.Id,
			Name = event.Name,
			Rarity = event.Rarity or "Common",
			Enabled = not disabledEvents[event.Id],
			Queued = queuedEventId == event.Id,
		})
	end
	return states
end

-- // Round integration

local function onRaceStarted()
	lastEventId = nil -- fresh race, any event is fair game again
	table.clear(playerStepIndex) -- fresh course, everyone back at step 0
	loopThread = task.spawn(eventLoop)
end

local function onRaceEnded()
	if loopThread then
		task.cancel(loopThread)
		loopThread = nil
	end
	-- The cancelled thread may have been mid-runEvent - inside its
	-- task.wait(duration) - which means the "event ended" broadcast that
	-- follows the wait never went out. Without this, the event banner stayed
	-- on every client's screen into the lobby.
	eventEndedRemote:FireAllClients()
	-- Force-revert every effect in case the race ended mid-event (cancelling
	-- the thread skips whatever Stop() call was still pending). Each Stop is
	-- pcall-isolated: one handler throwing mid-cleanup must degrade only its
	-- own effect, not skip every revert after it in the list (which used to
	-- leave players with event debris and stuck movement modifiers).
	Workspace.Gravity = RNGEventConfig.NORMAL_GRAVITY
	local function safeStop(name: string, ...)
		local ok, err = pcall(handlers[name].Stop, ...)
		if not ok then
			warn(("[RNGEventService] %s.Stop() failed during race-end cleanup: %s"):format(name, tostring(err)))
		end
	end
	safeStop("ChaosMode", RoundService.GetActivePlayers()) -- clears its sub-event list; the individual Stops below are safe to repeat
	-- Lighting is restored through Darkness.Stop (NOT inline property sets):
	-- it's the only revert that knows to reparent the scene Atmosphere and
	-- restore the captured OutdoorAmbient/FogColor - the old inline restore
	-- missed those.
	safeStop("Darkness")
	safeStop("Wind")
	safeStop("IceStairs")
	safeStop("FakeStairs")
	safeStop("FallingMeteors")
	safeStop("MovingPlatforms")
	safeStop("LavaRising")
	safeStop("RandomObstacles")
	safeStop("ExplodingStairs")
	safeStop("GiantRollingObjects")
	safeStop("LightningStrikes")
	safeStop("SpikeTraps")
	safeStop("CrumblingSteps")
	safeStop("FallingDebris")
	safeStop("ToxicCloud")
	safeStop("Tornado")
	safeStop("Earthquake")
	safeStop("FireWall")
	-- Covers SpeedBoost/SlowSpeed/JumpBoost in one call (they share the key).
	MovementService.ClearKeyForAllPlayers(MOVEMENT_KEY)
end

-- // Lifecycle

function RNGEventService.Init()
	RoundService.RaceStarted.Event:Connect(onRaceStarted)
	RoundService.RaceEnded.Event:Connect(onRaceEnded)

	-- Track each racer's furthest step for near-player event targeting.
	StaircaseService.StepTouched.Event:Connect(function(player: Player, stepIndex: number)
		if stepIndex > (playerStepIndex[player] or 0) then
			playerStepIndex[player] = stepIndex
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		playerStepIndex[player] = nil
	end)

	-- A respawned racer restarts from the bottom (RoundService teleports
	-- them there), so retarget events to the start of their climb rather
	-- than their pre-death furthest step.
	local function watchRespawns(player: Player)
		player.CharacterAdded:Connect(function()
			playerStepIndex[player] = 0
		end)
	end
	Players.PlayerAdded:Connect(watchRespawns)
	for _, player in ipairs(Players:GetPlayers()) do
		watchRespawns(player)
	end
end

function RNGEventService.Start() end

return RNGEventService
