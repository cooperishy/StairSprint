--[[
	StaircaseService

	Builds a new race course in Workspace at the start of every Intermission
	phase, and cleans up the previous one first. Also detects when an active
	player touches the finish platform and ends the round.

	Course shape: a classic Roblox staircase - straight flights of separated
	floating steps with a uniform rise/advance (every step clearly leads to
	the next; no connectors, no shortcut platforms), joined by larger landing
	platforms wherever the path turns. Turns are biased back toward the
	course origin whenever the next flight would drift past
	MAX_DISTANCE_FROM_START, which keeps the whole course compact above the
	race platform area instead of wandering off over the void.

	Landings are deliberately named "Landing<n>", NOT "Step<n>":
	RNGEventService targets parts named "Step*" for its stair-affecting
	events (fake/exploding/moving/ice stairs), so landings act as safe
	checkpoints an event can never collapse - a destroyed landing would
	sever the only route between two flights.

	Fires StepTouched(player, stepIndex, totalSteps, stepCFrame) whenever an
	active player touches a new step, purely as a generic progress signal -
	RaceProgressService is what turns that into rank/standings. This keeps
	StaircaseService itself with no notion of "progress" or "rank".

	Depends directly on RoundService (StatusChanged to know when to
	generate, GetStatus/GetActivePlayers/EndRound for finish detection).
	This is a deliberate one-directional dependency: RoundService does NOT
	require StaircaseService back - a two-way require between them would
	throw a "required recursively" error. Generation is a few hundred
	Instance.new() calls and finishes well inside the several-second buffer
	between Intermission starting and the race countdown ending, so no
	explicit hand-off/waiting is needed.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local StaircaseConfig = require(Shared:WaitForChild("Config"):WaitForChild("StaircaseConfig"))
local RoundConfig = require(Shared:WaitForChild("Config"):WaitForChild("RoundConfig"))
local AudioConfig = require(Shared:WaitForChild("Config"):WaitForChild("AudioConfig"))

local RoundService = require(script.Parent:WaitForChild("RoundService"))

local StaircaseService = {}

-- Fired (player, stepIndex, totalSteps, stepCFrame) whenever an active player
-- touches a new step. RaceProgressService subscribes to this for live
-- rank/standings.
StaircaseService.StepTouched = Instance.new("BindableEvent")

local currentContainer: Folder? = nil
local finishTriggered = false
local currentTotalSteps = 0

-- Furthest step index each player has touched on the current course - the
-- server-side evidence of an actual climb, used to reject finish touches
-- from exploiters who teleport straight to the top without ever touching a
-- step. Cleared on every Generate.
local furthestStepTouched: { [Player]: number } = {}

-- A legitimate winner must have touched a step at least this far up the
-- course. Below 1.0 to tolerate skipping the last few steps with a lucky
-- jump-boost leap from the final landing, but far too high to reach without
-- actually climbing.
local FINISH_MIN_PROGRESS = 0.9

-- Which checkpoint steps each player has already chimed on this course
-- (cleared on every Generate, so a new course chimes again).
local checkpointChimed: { [Player]: { [number]: boolean } } = {}

-- Step indices that are milestone platforms (25/50/75% of the climb),
-- rebuilt on every Generate. Milestones chime with a bigger sting.
local milestoneIndices: { [number]: boolean } = {}

-- Distinct milestone platforms each player has touched on the current
-- course - the basis for end-of-round checkpoint participation coins
-- (PlayerDataService). A SET of step indices, so re-touching adds nothing,
-- and deliberately NOT reset on death/respawn (unlike furthestStepTouched):
-- participation pays for the furthest checkpoint reached at any point in
-- the round. Cleared only on Generate (the next round's fresh course).
local milestonesReached: { [Player]: { [number]: boolean } } = {}

-- // Rainbow mode (the admin panel's global RAINBOW ROUND event)
--
-- While enabled, the course's Step*/Landing* parts are painted in a
-- repeating rainbow: the current course immediately, and every course
-- Generate() builds until it's disabled. Original colors are kept per part
-- so disabling mid-round restores the theme's look (the next round rebuilds
-- from scratch anyway). Paint touches ONLY BasePart.Color, so events that
-- hide/move/collide-toggle steps keep working unchanged; an event that
-- captures-and-reverts colors (e.g. Ice Stairs) crossing a rainbow boundary
-- can leave a few steps rainbow-tinted until the next course - harmless and
-- self-healing.
local rainbowMode = false
local rainbowOriginals: { [BasePart]: Color3 } = {}

-- One full hue cycle every RAINBOW_HUE_STEPS steps - short enough that the
-- rainbow visibly repeats up the course instead of drifting imperceptibly.
local RAINBOW_HUE_STEPS = 24

local function paintRainbowCourse()
	local container = currentContainer
	if not container then
		return
	end
	for _, child in ipairs(container:GetChildren()) do
		if child:IsA("BasePart") then
			local stepIndex = tonumber(child.Name:match("^Step(%d+)$"))
			local landingIndex = tonumber(child.Name:match("^Landing(%d+)$"))
			if stepIndex or landingIndex then
				if rainbowOriginals[child] == nil then
					rainbowOriginals[child] = child.Color
				end
				-- Landings walk the spectrum in big strides (7 is coprime
				-- with the 24-step cycle, so consecutive landings never
				-- repeat a hue until all 24 have been used).
				local hueIndex = stepIndex or (landingIndex * 7)
				child.Color = Color3.fromHSV((hueIndex % RAINBOW_HUE_STEPS) / RAINBOW_HUE_STEPS, 0.72, 1)
			end
		end
	end
end

local function clearRainbowPaint()
	for part, color in pairs(rainbowOriginals) do
		if part.Parent then
			part.Color = color
		end
	end
	table.clear(rainbowOriginals)
end

function StaircaseService.SetRainbowMode(enabled: boolean)
	if rainbowMode == enabled then
		return
	end
	rainbowMode = enabled
	if enabled then
		paintRainbowCourse()
	else
		clearRainbowPaint()
	end
end

-- // Helpers

local function makePart(container: Folder, color: Color3, cframe: CFrame, size: Vector3, name: string): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = true
	part.Material = Enum.Material.Plastic
	part.Color = color
	-- Studded tops / inlet bottoms: the classic Roblox brick look.
	part.TopSurface = Enum.SurfaceType.Studs
	part.BottomSurface = Enum.SurfaceType.Inlet
	part.Size = size
	part.CFrame = cframe
	part.Parent = container
	return part
end

local function pickTheme()
	local themes = StaircaseConfig.THEMES
	return themes[math.random(1, #themes)]
end

-- // Finish line

local function isActiveParticipant(player: Player): boolean
	for _, active in ipairs(RoundService.GetActivePlayers()) do
		if active == player then
			return true
		end
	end
	return false
end

local function onFinishTouched(hit: BasePart)
	if finishTriggered or RoundService.GetStatus() ~= "Racing" then
		return
	end

	local character = hit:FindFirstAncestorOfClass("Model")
	local player = character and Players:GetPlayerFromCharacter(character)
	if not player or not isActiveParticipant(player) then
		return
	end

	-- Anti-exploit: winning requires having actually climbed. A teleporting
	-- exploiter arrives at the finish without ever touching the upper steps,
	-- so their furthest touched step exposes them.
	local required = math.floor(currentTotalSteps * FINISH_MIN_PROGRESS)
	if (furthestStepTouched[player] or 0) < required then
		warn(("[StaircaseService] ignored finish touch from %s (furthest step %d of %d - never climbed)"):format(
			player.Name,
			furthestStepTouched[player] or 0,
			currentTotalSteps
		))
		return
	end

	finishTriggered = true
	RoundService.EndRound(player)
end

-- Positional one-shot, defined in AudioConfig.SERVER_SFX (same pattern as
-- RNGEventService's helper; placeholder AssetId 0 = silent no-op).
local function playSoundAt(part: BasePart, defName: string)
	local def = AudioConfig.SERVER_SFX[defName]
	if not def or not def.AssetId or def.AssetId <= 0 then
		return
	end
	local sound = Instance.new("Sound")
	sound.Name = "Sfx_" .. defName
	sound.SoundId = "rbxassetid://" .. def.AssetId
	sound.Volume = def.Volume
	sound.Parent = part
	sound:Play()
	Debris:AddItem(sound, 4)
end

-- // Per-step touch tracking (progress signal only - see module header)

local function wireStepTouched(step: BasePart, index: number, totalSteps: number)
	step.Touched:Connect(function(hit)
		local character = hit:FindFirstAncestorOfClass("Model")
		local player = character and Players:GetPlayerFromCharacter(character)
		if not player then
			return
		end
		if index > (furthestStepTouched[player] or 0) then
			furthestStepTouched[player] = index
		end
		StaircaseService.StepTouched:Fire(player, index, totalSteps, step.CFrame)

		-- Checkpoint/milestone chime: once per player per step per course.
		local isMilestone = milestoneIndices[index] == true
		if isMilestone then
			local reached = milestonesReached[player]
			if not reached then
				reached = {}
				milestonesReached[player] = reached
			end
			reached[index] = true
		end
		if isMilestone or index % StaircaseConfig.CHECKPOINT_STEP_INTERVAL == 0 then
			local chimed = checkpointChimed[player]
			if not chimed then
				chimed = {}
				checkpointChimed[player] = chimed
			end
			if not chimed[index] then
				chimed[index] = true
				playSoundAt(step, if isMilestone then "Milestone" else "Checkpoint")
			end
		end
	end)
end

-- // Generation
--
-- The course is built as a sequence of straight flights. Within a flight,
-- each step sits `advance` studs further along the current heading (both
-- step width and advance interpolate with climb progress - see config) and
-- STEP_RISE studs higher than the last. Between flights, a landing platform
-- is placed where the next step would have gone, the heading turns by a
-- random entry from TURN_DEGREES (sign chosen by pickTurn below), and the
-- next flight continues from the landing's far edge.

-- Chooses which way to turn at a landing. Prefers a random direction, but
-- rejects any candidate whose next flight could end further than
-- MAX_DISTANCE_FROM_START from the origin (projected with the longest
-- possible flight); if both directions would, takes whichever ends nearer.
local function pickTurn(angle: number, position: Vector3, origin: Vector3): number
	local magnitude = StaircaseConfig.TURN_DEGREES[math.random(1, #StaircaseConfig.TURN_DEGREES)]
	local signs = if math.random() < 0.5 then { 1, -1 } else { -1, 1 }

	local projection = StaircaseConfig.FLIGHT_LENGTH_MAX * StaircaseConfig.STEP_ADVANCE_END
		+ StaircaseConfig.LANDING_SIDE_START

	local bestAngle = angle
	local bestDistance = math.huge
	for _, sign in ipairs(signs) do
		local candidate = angle + math.rad(magnitude * sign)
		local endPoint = position + CFrame.Angles(0, candidate, 0).LookVector * projection
		local horizontal = Vector3.new(endPoint.X - origin.X, 0, endPoint.Z - origin.Z).Magnitude
		if horizontal <= StaircaseConfig.MAX_DISTANCE_FROM_START then
			return candidate
		end
		if horizontal < bestDistance then
			bestDistance = horizontal
			bestAngle = candidate
		end
	end
	return bestAngle
end

-- Visual-only checkpoint flag planted at the edge of every Nth step. Named
-- Checkpoint* and non-collide so RNG events and gameplay ignore it.
-- `side` is +1 (right edge) or -1 (left edge) so milestones can plant a
-- flag on both sides of the platform.
local function addCheckpointFlag(container: Folder, stepCFrame: CFrame, index: number, platformWidth: number, side: number?)
	side = side or 1
	local poleHeight = StaircaseConfig.CHECKPOINT_POLE_HEIGHT
	local poleCFrame = stepCFrame * CFrame.new(
		side * (platformWidth / 2 - 0.5),
		StaircaseConfig.STEP_THICKNESS / 2 + poleHeight / 2,
		0
	)
	local pole = makePart(container, StaircaseConfig.CHECKPOINT_POLE_COLOR, poleCFrame, Vector3.new(0.6, poleHeight, 0.6), "CheckpointPole" .. index)
	pole.CanCollide = false

	local flag = makePart(
		container,
		StaircaseConfig.CHECKPOINT_FLAG_COLOR,
		poleCFrame * CFrame.new(-side * 1.4, poleHeight / 2 - 0.8, 0),
		Vector3.new(2.2, 1.4, 0.2),
		"CheckpointFlag" .. index
	)
	flag.CanCollide = false
end

local function addObstacle(container: Folder, theme, stepCFrame: CFrame, index: number, stepWidth: number)
	local side = if math.random() < 0.5 then -1 else 1
	local localOffset = Vector3.new(
		side * (stepWidth / 2 - StaircaseConfig.OBSTACLE_SIZE.X / 2),
		StaircaseConfig.STEP_THICKNESS / 2 + StaircaseConfig.OBSTACLE_SIZE.Y / 2,
		0
	)
	makePart(container, theme.ObstacleColor, stepCFrame * CFrame.new(localOffset), StaircaseConfig.OBSTACLE_SIZE, "Obstacle" .. index)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

-- Decorative classic-style cloud cluster: chunky white blocks, non-collide,
-- offset to the side of the path.
local function addCloudCluster(container: Folder, nearPosition: Vector3)
	local angle = math.random() * 2 * math.pi
	local distance = math.random(StaircaseConfig.CLOUD_MIN_OFFSET, StaircaseConfig.CLOUD_MAX_OFFSET)
	local center = nearPosition
		+ Vector3.new(math.cos(angle) * distance, math.random(-4, 6), math.sin(angle) * distance)

	for i = 1, 3 do
		local size = Vector3.new(math.random(6, 10), math.random(2, 3), math.random(4, 7))
		local offset = Vector3.new(math.random(-4, 4), math.random(-1, 1), math.random(-3, 3))
		local puff = makePart(container, Color3.fromRGB(248, 248, 252), CFrame.new(center + offset), size, "Cloud")
		puff.CanCollide = false
		puff.CastShadow = false
		puff.Transparency = 0.15
	end
end

-- Milestone platform decorations: a flag on each side. The platform itself
-- is a normal (wide) Step, so progress and events treat it like any other.
local function decorateMilestone(container: Folder, stepCFrame: CFrame, index: number)
	addCheckpointFlag(container, stepCFrame, index, StaircaseConfig.MILESTONE_SIZE.X, 1)
	addCheckpointFlag(container, stepCFrame, index, StaircaseConfig.MILESTONE_SIZE.X, -1)
end

-- Finish-platform dressing, deliberately minimal (the old banner arch +
-- trophy were clutter): a smooth platform face, a glowing accent trim
-- around its rim, and a big floating "END" marker bobbing above it -
-- a clean finish point that still reads as important from far down the
-- staircase. All named Finish* (never Step*), so events and progress
-- ignore them.
local function decorateFinish(container: Folder, platformCFrame: CFrame, platformSize: Vector3)
	-- The platform itself gets a clean face (no studs - it's a destination,
	-- not a step).
	local finish = container:FindFirstChild("FinishLine")
	if finish and finish:IsA("BasePart") then
		finish.Material = Enum.Material.SmoothPlastic
		finish.TopSurface = Enum.SurfaceType.Smooth
	end

	-- Glowing rim: a thin neon slab just under the platform, slightly wider,
	-- so a gold edge outlines it from every direction.
	local trim = makePart(
		container,
		Color3.fromRGB(255, 200, 40),
		platformCFrame * CFrame.new(0, -(platformSize.Y / 2) - 0.15, 0),
		Vector3.new(platformSize.X + 1.4, 0.3, platformSize.Z + 1.4),
		"FinishTrim"
	)
	trim.Material = Enum.Material.Neon
	trim.CanCollide = false

	-- Floating "END": invisible anchored holder + world-space billboard.
	-- Stud-sized (BillboardGui scale units are studs) so it has real
	-- presence in the world and stays readable from a distance;
	-- LightInfluence 0 keeps it readable through Darkness/fog events.
	local marker = makePart(
		container,
		Color3.new(1, 1, 1),
		platformCFrame * CFrame.new(0, 7.5, 0),
		Vector3.new(1, 1, 1),
		"FinishEndMarker"
	)
	marker.Transparency = 1
	marker.CanCollide = false

	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(255, 210, 120)
	glow.Brightness = 2
	glow.Range = 22
	glow.Parent = marker

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "FinishEndBillboard"
	billboard.Size = UDim2.new(14, 0, 6, 0)
	billboard.MaxDistance = 600
	billboard.LightInfluence = 0
	billboard.Parent = marker

	local label = Instance.new("TextLabel")
	label.Size = UDim2.new(1, 0, 1, 0)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold -- the game-wide font (Theme.Fonts; server modules can't require the client Theme)
	label.TextScaled = true
	label.TextColor3 = Color3.fromRGB(255, 200, 40)
	label.TextStrokeColor3 = Color3.fromRGB(16, 16, 22)
	label.TextStrokeTransparency = 0.2
	label.Text = "END"
	label.Parent = billboard

	-- Gentle float: ~1 stud bob on a slow loop. A server-side tween on an
	-- anchored part replicates smoothly enough for slow ambient motion, and
	-- dies with the container when the course is rebuilt.
	TweenService:Create(marker, TweenInfo.new(2.4, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		CFrame = marker.CFrame * CFrame.new(0, 1, 0),
	}):Play()
end

local function buildCourse(container: Folder, theme, origin: Vector3): (BasePart, { any })
	local stepTarget = math.random(StaircaseConfig.STEP_COUNT_MIN, StaircaseConfig.STEP_COUNT_MAX)

	-- Milestone step indices for this course (25/50/75%)
	table.clear(milestoneIndices)
	for _, fraction in ipairs(StaircaseConfig.MILESTONE_FRACTIONS) do
		milestoneIndices[math.floor(stepTarget * fraction)] = true
	end

	local angle = math.random() * 2 * math.pi
	local rotation = CFrame.Angles(0, angle, 0)
	local forward = rotation.LookVector
	local position = origin + forward * StaircaseConfig.FIRST_STEP_OFFSET
		+ Vector3.new(0, StaircaseConfig.STEP_RISE, 0)

	local steps = {}
	local landingCount = 0
	local flightCount = 0

	while true do
		flightCount += 1
		local flightLength = math.random(StaircaseConfig.FLIGHT_LENGTH_MIN, StaircaseConfig.FLIGHT_LENGTH_MAX)
		flightLength = math.min(flightLength, stepTarget - #steps)
		local stepColor = theme.StepColors[(flightCount - 1) % #theme.StepColors + 1]

		for _ = 1, flightLength do
			local index = #steps + 1
			-- Difficulty progression: 0 at the first step, 1 at the last.
			local t = index / stepTarget
			local stepWidth = lerp(StaircaseConfig.STEP_WIDTH_START, StaircaseConfig.STEP_WIDTH_END, t)
			local advance = lerp(StaircaseConfig.STEP_ADVANCE_START, StaircaseConfig.STEP_ADVANCE_END, t)

			local cframe = CFrame.new(position) * rotation
			local isMilestone = milestoneIndices[index] == true
			local stepSize = if isMilestone
				then StaircaseConfig.MILESTONE_SIZE
				else Vector3.new(stepWidth, StaircaseConfig.STEP_THICKNESS, StaircaseConfig.STEP_DEPTH)
			local part = makePart(
				container,
				if isMilestone then theme.LandingColor else stepColor,
				cframe,
				stepSize,
				"Step" .. index
			)
			table.insert(steps, { part = part, cframe = cframe })

			if isMilestone then
				decorateMilestone(container, cframe, index)
			elseif index > 3 and t < StaircaseConfig.OBSTACLE_MAX_PROGRESS and math.random() < StaircaseConfig.OBSTACLE_CHANCE then
				addObstacle(container, theme, cframe, index, stepWidth)
			end
			if index % StaircaseConfig.CHECKPOINT_STEP_INTERVAL == 0 and not isMilestone then
				addCheckpointFlag(container, cframe, index, stepWidth)
			end

			-- Climbing into the sky: cloud density scales with height.
			if math.random() < t * StaircaseConfig.CLOUD_MAX_CHANCE then
				addCloudCluster(container, position)
			end

			position += forward * advance + Vector3.new(0, StaircaseConfig.STEP_RISE, 0)
		end

		-- `position` is now where the next step would go; center the (deeper)
		-- platform so its near edge lines up with where that step's near edge
		-- would have been, keeping the gap consistent.
		local t = math.min(#steps / stepTarget, 1)
		local advance = lerp(StaircaseConfig.STEP_ADVANCE_START, StaircaseConfig.STEP_ADVANCE_END, t)
		local isFinish = #steps >= stepTarget
		local landingSide = lerp(StaircaseConfig.LANDING_SIDE_START, StaircaseConfig.LANDING_SIDE_END, t)
		local platformSize = if isFinish
			then StaircaseConfig.FINISH_SIZE
			else Vector3.new(landingSide, StaircaseConfig.STEP_THICKNESS, landingSide)
		local platformCenter = position + forward * ((platformSize.Z - StaircaseConfig.STEP_DEPTH) / 2)
		local platformCFrame = CFrame.new(platformCenter) * rotation

		if isFinish then
			local finish = makePart(container, StaircaseConfig.FINISH_COLOR, platformCFrame, platformSize, "FinishLine")
			decorateFinish(container, platformCFrame, platformSize)
			return finish, steps
		end

		landingCount += 1
		makePart(container, theme.LandingColor, platformCFrame, platformSize, "Landing" .. landingCount)

		-- Decorative support post hanging below the landing - grounds the
		-- floating platforms visually without adding a walkable surface.
		local support = makePart(
			container,
			StaircaseConfig.SUPPORT_COLOR,
			platformCFrame * CFrame.new(0, -(StaircaseConfig.SUPPORT_BEAM_DROP + platformSize.Y) / 2, 0),
			Vector3.new(1.2, StaircaseConfig.SUPPORT_BEAM_DROP, 1.2),
			"Support" .. landingCount
		)
		support.CanCollide = false

		angle = pickTurn(angle, platformCenter, origin)
		rotation = CFrame.Angles(0, angle, 0)
		forward = rotation.LookVector
		-- Far edge of the landing plus the current step gap, one rise higher.
		position = platformCenter
			+ forward * (platformSize.Z / 2 + advance - StaircaseConfig.STEP_DEPTH / 2)
			+ Vector3.new(0, StaircaseConfig.STEP_RISE, 0)
	end
end

-- // Public API

-- The current staircase's Folder (its Step*/Landing*/Obstacle*/FinishLine
-- children), or nil if none has been generated yet. RNGEventService uses
-- this for effects like Ice Stairs; ShopService uses it to find FinishLine
-- for victory-effect visuals.
function StaircaseService.GetContainer(): Folder?
	return currentContainer
end

function StaircaseService.Cleanup()
	if currentContainer then
		currentContainer:Destroy()
		currentContainer = nil
	end
	-- The painted parts were just destroyed with the container; their saved
	-- colors must not leak into the next course's paint bookkeeping.
	table.clear(rainbowOriginals)
end

-- How many distinct milestone checkpoints this player touched on the
-- current course (0-3). PlayerDataService reads this at round end for the
-- participation reward.
function StaircaseService.GetMilestonesReached(player: Player): number
	local reached = milestonesReached[player]
	if not reached then
		return 0
	end
	local count = 0
	for _ in pairs(reached) do
		count += 1
	end
	return count
end

function StaircaseService.Generate()
	StaircaseService.Cleanup()
	finishTriggered = false
	table.clear(checkpointChimed)
	table.clear(furthestStepTouched)
	table.clear(milestonesReached)

	local raceStart = Workspace:FindFirstChild(RoundConfig.RACE_START_NAME)
	if not raceStart or not raceStart:IsA("BasePart") then
		warn("[StaircaseService] missing '" .. RoundConfig.RACE_START_NAME .. "' part in Workspace - cannot generate")
		return
	end

	local theme = pickTheme()
	print(("[StaircaseService] Generating staircase (theme: %s)"):format(theme.Name))

	local container = Instance.new("Folder")
	container.Name = "Staircase"
	container.Parent = Workspace
	currentContainer = container

	local finishPart, steps = buildCourse(container, theme, raceStart.Position)

	local totalSteps = #steps
	currentTotalSteps = totalSteps
	for i, stepData in ipairs(steps) do
		wireStepTouched(stepData.part, i, totalSteps)
	end

	finishPart.Touched:Connect(onFinishTouched)

	-- Courses generated during an active Rainbow Round come out rainbow too.
	if rainbowMode then
		paintRainbowCourse()
	end
end

-- // Lifecycle

function StaircaseService.Init()
	RoundService.StatusChanged.Event:Connect(function(newStatus: string)
		if newStatus == "Intermission" then
			StaircaseService.Generate()
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		furthestStepTouched[player] = nil
		checkpointChimed[player] = nil
		milestonesReached[player] = nil
	end)

	-- Death sends a racer back to the bottom (RoundService respawn-teleports
	-- them to RaceStart), so their furthest-step record resets with them -
	-- the same rule RNGEventService and RaceProgressService apply. This keeps
	-- the finish gate honest: after dying you have to actually re-climb, not
	-- coast in on the pre-death record.
	local function watchRespawns(player: Player)
		player.CharacterAdded:Connect(function()
			furthestStepTouched[player] = nil
		end)
	end
	Players.PlayerAdded:Connect(watchRespawns)
	for _, player in ipairs(Players:GetPlayers()) do
		watchRespawns(player)
	end
end

function StaircaseService.Start()
	-- Nothing to do on Start; generation is entirely driven by RoundService's
	-- StatusChanged event (see Init above).
end

return StaircaseService
