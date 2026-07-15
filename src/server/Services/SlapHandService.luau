--[[
	SlapHandService

	The Slap Hand troll items: short-range melee knockback Tools, active
	ONLY between race start and race end.

	Ownership/equipping ride the normal cosmetic pipeline (ShopConfig
	Category "Troll", data.Purchases, data.Cosmetics.Equipped.Troll, the
	Inventory's TROLL tab); this service owns everything physical:

	- Builds the three hands as Tools IN CODE (same pattern as
	  GamepassService's coils - no runtime asset loading, nothing for
	  exploiters to steal from ReplicatedStorage/Workspace): a HAND ON A
	  STICK - the gripped Handle is the shaft, the cartoon hand is welded
	  to its far end. CanBeDropped is false and grants are dedupe-guarded,
	  so hands can never be handed around or duplicated.
	- Grants the player's equipped hand at RaceStarted and again after an
	  in-race respawn; removes every hand from every player (Backpack,
	  Character, StarterGear) at RaceEnded. Nothing is ever granted in the
	  Lobby/Intermission/Countdown/Ended phases.
	- Runs the swing server-side off Tool.Activated (which replicates -
	  no remote for the client to spam with forged arguments): swing
	  animation + whoosh, then a short hit window that picks AT MOST one
	  target in front of the attacker. The client never chooses targets,
	  timings, or force values.

	Server-side validation on every swing/hit:
	  status == Racing, attacker is an active racer, attacker alive and
	  unfrozen, attacker owns the hand, cooldown expired, spawn protection
	  expired (both directions), target is a DIFFERENT active racer, alive,
	  not anchored (winner ceremony / admin freeze), within HIT_RANGE_STUDS,
	  inside the front HIT_ARC_DEGREES cone, and with a clear line of sight
	  (you can't slap through steps or walls). One swing hits one target
	  once; a swing with no valid target still spends the cooldown, so
	  whiffing can't be spammed either.

	Knockback is a capped VELOCITY target (mass-independent by definition):
	an immediate assembly-velocity overwrite PLUS a ~0.15s LinearVelocity
	hold that stops the humanoid's ground friction from cancelling the
	launch - the hold constraint simulates on the target's own client and
	self-destructs (see applyHit; this replaced the original bare velocity
	set, which standing targets shrugged off). No damage, no joint
	breaking, no anchoring, no stat/state changes - if the fling carries
	someone off the course, RagdollService's normal fall detection takes
	over.

	All tuning lives in SlapHandConfig; sounds in AudioConfig.SERVER_SFX.
	Requires RoundService + PlayerDataService; nothing requires this back.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local SlapHandConfig = require(Shared:WaitForChild("Config"):WaitForChild("SlapHandConfig"))
local ShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("ShopConfig"))
local AudioConfig = require(Shared:WaitForChild("Config"):WaitForChild("AudioConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local RoundService = require(script.Parent:WaitForChild("RoundService"))
local PlayerDataService = require(script.Parent:WaitForChild("PlayerDataService"))

local SlapHandService = {}

local cooldownRemote = Remotes.Get("SlapHandCooldown")

-- os.clock() until which each player may not swing / may not be hit.
local cooldownUntil: { [Player]: number } = {}
local protectedUntil: { [Player]: number } = {}
-- One swing at a time per player (the hit window outlives Activated).
local swinging: { [Player]: boolean } = {}

-- The shared rainbow spectrum (the Rainbow hand's RainbowColors from the
-- config), as a ColorSequence for emitters/trails.
local function rainbowSequence(): ColorSequence
	local colors: { Color3 } = { Color3.new(1, 1, 1) }
	for _, item in ipairs(SlapHandConfig.ITEMS) do
		if item.Visual and item.Visual.RainbowColors then
			colors = item.Visual.RainbowColors
			break
		end
	end
	if #colors == 1 then
		return ColorSequence.new(colors[1])
	end
	local keypoints = {}
	for i, color in ipairs(colors) do
		table.insert(keypoints, ColorSequenceKeypoint.new((i - 1) / (#colors - 1), color))
	end
	return ColorSequence.new(keypoints)
end

-- // Config lookups

local function findItem(itemId: string?)
	if type(itemId) ~= "string" then
		return nil
	end
	for _, item in ipairs(SlapHandConfig.ITEMS) do
		if item.Id == itemId then
			return item
		end
	end
	return nil
end

local function findItemByToolName(toolName: string)
	for _, item in ipairs(SlapHandConfig.ITEMS) do
		if item.ToolName == toolName then
			return item
		end
	end
	return nil
end

-- Display name comes from ShopConfig (the single source of shop identity).
local function displayName(itemId: string): string
	for _, item in ipairs(ShopConfig.ITEMS) do
		if item.Id == itemId then
			return item.Name
		end
	end
	return itemId
end

local function ownsItem(player: Player, itemId: string): boolean
	local data = PlayerDataService.Get(player)
	return data ~= nil and table.find(data.Purchases, itemId) ~= nil
end

local function isActiveRacer(player: Player): boolean
	return RoundService.GetStatus() == "Racing"
		and table.find(RoundService.GetActivePlayers(), player) ~= nil
end

-- // Sounds (positional, with sensible rolloff so a slap is audible to
-- // nearby racers but doesn't carry across the whole course)

local function playSoundAt(part: BasePart, defName: string)
	local def = AudioConfig.SERVER_SFX[defName]
	if not def then
		warn("[SlapHandService] unknown server sfx '" .. defName .. "'")
		return
	end
	if not def.AssetId or def.AssetId <= 0 then
		return -- placeholder: stay silent, never fall back to legacy sounds
	end

	local sound = Instance.new("Sound")
	sound.Name = "Sfx_" .. defName
	sound.SoundId = "rbxassetid://" .. def.AssetId
	sound.Volume = def.Volume
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = 8
	sound.RollOffMaxDistance = 120
	sound.Parent = part
	sound:Play()
	Debris:AddItem(sound, 4)
end

-- // Tool construction
--
-- A hand ON A STICK: the Handle is a shaft the avatar grips near its lower
-- end, and the chunky cartoon hand (palm slab + four fingers + thumb) is
-- welded to the shaft's top - the player swings the stick, the mounted
-- hand does the slapping. Everything is built at the origin so the
-- WeldConstraints capture the relative offsets; exactly ONE Handle exists
-- per tool. All parts are massless/non-colliding so the tool never
-- disturbs character physics.

local STICK_LENGTH = 2.8
local STICK_THICKNESS = 0.32
-- Where the avatar's fist sits on the shaft, in Handle-local Y: the lower
-- portion of the stick, leaving most of it (plus the hand) reaching out.
local GRIP_LOCAL_Y = -1.05

local function makeToolPart(name: string, size: Vector3, cframe: CFrame, material: string?): BasePart
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Material = Enum.Material[material or "SmoothPlastic"]
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.Massless = true
	return part
end

local function buildToolModel(tool: Tool, visual)
	local palmColor = visual.PalmColor or Color3.new(1, 1, 1)
	local handMaterial = visual.Material
	local rainbow: { Color3 }? = visual.RainbowColors
	local function rainbowAt(i: number): Color3
		return rainbow[((i - 1) % #rainbow) + 1]
	end

	-- The stick = the one and only Handle (origin-local, shaft along +Y;
	-- the Grip below puts the fist at GRIP_LOCAL_Y).
	local stickVisual = visual.Stick or {}
	local stick = makeToolPart(
		"Handle",
		Vector3.new(STICK_THICKNESS, STICK_LENGTH, STICK_THICKNESS),
		CFrame.new(),
		stickVisual.Material or "Wood"
	)
	stick.Color = stickVisual.Color or Color3.fromRGB(150, 110, 70)
	stick.Parent = tool

	local function weldTo(part: BasePart)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = stick
		weld.Part1 = part
		weld.Parent = stick
		part.Parent = tool
	end

	-- Accent bands spaced up the shaft (gold rings / rainbow rings) - what
	-- keeps the three variants reading as one item family with clear tiers.
	for i, bandColor in ipairs(stickVisual.Bands or {}) do
		local band = makeToolPart(
			"StickBand" .. i,
			Vector3.new(STICK_THICKNESS + 0.1, 0.14, STICK_THICKNESS + 0.1),
			CFrame.new(0, -0.35 + (i - 1) * 0.55, 0),
			stickVisual.BandMaterial or "Metal"
		)
		band.Color = bandColor
		weldTo(band)
	end

	-- The hand, mounted on the shaft's top end: palm base overlaps the
	-- stick tip slightly so the joint reads as solid, fingers up (+Y),
	-- palm face forward (-Z).
	local palmCenterY = STICK_LENGTH / 2 + 1.35 / 2 - 0.1
	local palm = makeToolPart("Palm", Vector3.new(1.15, 1.35, 0.42), CFrame.new(0, palmCenterY, 0), handMaterial)
	palm.Color = if rainbow then rainbowAt(6) else palmColor
	weldTo(palm)

	-- Four fingers along the palm's top edge, middle two the longest.
	local fingerHeights = { 0.7, 0.9, 0.85, 0.6 }
	for i, height in ipairs(fingerHeights) do
		local x = -0.42 + (i - 1) * 0.28
		local finger = makeToolPart(
			"Finger" .. i,
			Vector3.new(0.24, height, 0.38),
			CFrame.new(x, palmCenterY + 0.675 + height / 2 - 0.02, 0),
			handMaterial
		)
		finger.Color = if rainbow then rainbowAt(i) else palmColor
		weldTo(finger)
	end

	-- Thumb off the palm's side, angled outward.
	local thumb = makeToolPart(
		"Thumb",
		Vector3.new(0.24, 0.62, 0.38),
		CFrame.new(0.66, palmCenterY + 0.18, 0) * CFrame.Angles(0, 0, math.rad(-30)),
		handMaterial
	)
	thumb.Color = if rainbow then rainbowAt(5) else palmColor
	weldTo(thumb)

	-- Premium layers ride the HAND (the visual star), not the shaft.
	if visual.Light then
		local light = Instance.new("PointLight")
		light.Color = visual.Light.Color or Color3.new(1, 1, 1)
		light.Brightness = visual.Light.Brightness or 1
		light.Range = visual.Light.Range or 8
		light.Shadows = false
		light.Parent = palm
	end

	local fxAttachment = Instance.new("Attachment")
	fxAttachment.Name = "SlapFx"
	fxAttachment.Parent = palm

	if visual.Sparkle then
		local sparkle = Instance.new("ParticleEmitter")
		sparkle.Name = "HandSparkle"
		sparkle.Color = if typeof(visual.Sparkle) == "table"
			then ColorSequence.new(visual.Sparkle[1], visual.Sparkle[2] or visual.Sparkle[1])
			else rainbowSequence()
		sparkle.LightEmission = 1
		sparkle.Size = NumberSequence.new(0.12, 0)
		sparkle.Lifetime = NumberRange.new(0.5, 0.9)
		sparkle.Rate = 6 -- a gentle glitter, not a firehose
		sparkle.Speed = NumberRange.new(0.4, 1)
		sparkle.SpreadAngle = Vector2.new(180, 180)
		sparkle.Parent = fxAttachment
	end

	if visual.Trail then
		-- Spans the mounted hand, so a swing paints the arc the hand travels.
		local a0 = Instance.new("Attachment")
		a0.Name = "TrailTop"
		a0.Position = Vector3.new(0, 1.1, 0)
		a0.Parent = palm
		local a1 = Instance.new("Attachment")
		a1.Name = "TrailBottom"
		a1.Position = Vector3.new(0, -0.6, 0)
		a1.Parent = palm

		local trail = Instance.new("Trail")
		trail.Name = "HandTrail"
		trail.Attachment0 = a0
		trail.Attachment1 = a1
		trail.Color = rainbowSequence()
		trail.Lifetime = 0.3 -- just enough to paint the swing arc
		trail.LightEmission = 0.8
		trail.WidthScale = NumberSequence.new(1, 0)
		trail.MinLength = 0.15 -- idle micro-movement paints nothing
		trail.Parent = palm
	end
end

-- // Swing animation
--
-- The swing is an arm-and-tool slash, not a punch: R15 rigs play the
-- Roblox-owned default Tool Slash through the server-side Animator
-- (replicates to every client; Action priority so it layers over
-- run/jump/climb without replacing them and can't loop) - the arm sweeps
-- the whole stick through the front arc with the mounted hand leading. R6
-- rigs fall back to the classic "toolanim" StringValue, which the default
-- Animate script turns into the original one-arm slash.
--
-- One live track per player: a new swing stops the previous track first
-- (belt and braces - cooldowns already make overlap impossible), and the
-- track is stopped when the tool leaves the hand mid-swing so the arm
-- never freezes. Death/respawn/round-end destroy the Animator or the tool,
-- which kills the track with them.

local activeSwingTracks: { [Player]: AnimationTrack } = {}

local function playSwingAnimation(player: Player, tool: Tool)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not humanoid then
		return
	end

	if humanoid.RigType == Enum.HumanoidRigType.R15 and animator then
		local animation = tool:FindFirstChild("SwingAnimation") :: Animation?
		if not animation then
			animation = Instance.new("Animation")
			animation.Name = "SwingAnimation"
			animation.AnimationId = "rbxassetid://" .. SlapHandConfig.SWING_ANIMATION_ID
			animation.Parent = tool
		end
		local ok, track = pcall(function()
			return animator:LoadAnimation(animation)
		end)
		if ok and track then
			local previous = activeSwingTracks[player]
			if previous and previous.IsPlaying then
				previous:Stop(0.05)
			end
			activeSwingTracks[player] = track

			track.Priority = Enum.AnimationPriority.Action
			track.Looped = false
			track:Play(0.05)
			local connection
			connection = tool.Unequipped:Connect(function()
				track:Stop(0.1)
				connection:Disconnect()
			end)
			task.delay(2, function()
				if connection.Connected then
					connection:Disconnect()
				end
			end)
		end
	else
		local toolanim = Instance.new("StringValue")
		toolanim.Name = "toolanim"
		toolanim.Value = "Slash"
		toolanim.Parent = tool
	end
end

-- // Hit resolution

local function characterRoot(character: Model?): BasePart?
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function isAlive(character: Model?): boolean
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0
end

-- Picks the nearest valid target inside the front cone, or nil.
local function findTarget(attacker: Player): (Player?, BasePart?)
	local attackerRoot = characterRoot(attacker.Character)
	if not attackerRoot then
		return nil, nil
	end

	local look = attackerRoot.CFrame.LookVector
	local lookFlat = Vector3.new(look.X, 0, look.Z)
	if lookFlat.Magnitude < 0.01 then
		return nil, nil
	end
	lookFlat = lookFlat.Unit
	local minDot = math.cos(math.rad(SlapHandConfig.HIT_ARC_DEGREES / 2))

	local bestPlayer: Player? = nil
	local bestRoot: BasePart? = nil
	local bestDistance = math.huge
	local now = os.clock()

	for _, target in ipairs(RoundService.GetActivePlayers()) do
		if target == attacker then
			continue
		end
		if now < (protectedUntil[target] or 0) then
			continue -- spawn protection: can't be slapped
		end
		local targetRoot = characterRoot(target.Character)
		if not targetRoot or targetRoot.Anchored or not isAlive(target.Character) then
			continue -- dead, mid-respawn, or frozen (ceremony/admin)
		end

		local offset = targetRoot.Position - attackerRoot.Position
		local distance = offset.Magnitude
		if distance > SlapHandConfig.HIT_RANGE_STUDS or distance < 0.01 then
			continue
		end

		local offsetFlat = Vector3.new(offset.X, 0, offset.Z)
		if offsetFlat.Magnitude > 0.01 and lookFlat:Dot(offsetFlat.Unit) < minDot then
			continue -- outside the front cone
		end

		if SlapHandConfig.REQUIRE_LINE_OF_SIGHT then
			local params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { attacker.Character, target.Character }
			params.RespectCanCollide = true -- only solid world geometry blocks
			params.IgnoreWater = true
			if Workspace:Raycast(attackerRoot.Position, offset, params) then
				continue -- a step/wall/obstacle is in the way
			end
		end

		if distance < bestDistance then
			bestPlayer, bestRoot, bestDistance = target, targetRoot, distance
		end
	end

	return bestPlayer, bestRoot
end

-- One-shot world burst where the slap lands (server-side, replicates).
local function playImpactFx(targetRoot: BasePart, item)
	local visual = item.Visual or {}

	local attachment = Instance.new("Attachment")
	attachment.Name = "SlapImpactBurst"
	attachment.Parent = targetRoot

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = if visual.ImpactColors == "Rainbow"
		then rainbowSequence()
		elseif typeof(visual.ImpactColors) == "table" then ColorSequence.new(
			visual.ImpactColors[1],
			visual.ImpactColors[2] or visual.ImpactColors[1]
		)
		else ColorSequence.new(Color3.new(1, 1, 1))
	emitter.LightEmission = 1
	emitter.Size = NumberSequence.new(0.55, 0)
	emitter.Lifetime = NumberRange.new(0.25, 0.45)
	emitter.Speed = NumberRange.new(9, 16)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Enabled = false
	emitter.Parent = attachment

	emitter:Emit(18) -- small and readable - never obscures the stairs
	Debris:AddItem(attachment, 1.5)
end

local function applyHit(attacker: Player, target: Player, targetRoot: BasePart, item, tool: Tool)
	local attackerRoot = characterRoot(attacker.Character)
	if not attackerRoot or targetRoot.Anchored then
		return
	end

	-- Push directly away from the attacker (falling back to the attacker's
	-- facing if they're overlapping), flattened, plus enough lift that the
	-- target leaves the step instead of sticking to it.
	local away = targetRoot.Position - attackerRoot.Position
	local awayFlat = Vector3.new(away.X, 0, away.Z)
	local direction = if awayFlat.Magnitude > 0.01 then awayFlat.Unit else attackerRoot.CFrame.LookVector

	local velocity = direction * item.KnockbackSpeed + Vector3.new(0, item.UpwardSpeed, 0)
	if velocity.Magnitude > SlapHandConfig.MAX_LAUNCH_SPEED then
		velocity = velocity.Unit * SlapHandConfig.MAX_LAUNCH_SPEED
	end

	-- Knockback = a VELOCITY target, not an impulse, so avatar mass never
	-- matters (heavy and light rigs fly identically) - applied two ways:
	-- 1) an immediate assembly-velocity overwrite (never additive, so
	--    repeated slaps can't compound into an extreme launch), and
	-- 2) a short-lived LinearVelocity constraint that HOLDS that velocity
	--    for KNOCKBACK_HOLD_SECONDS. The hold is the load-bearing half: a
	--    standing humanoid's ground friction/balance controller cancels a
	--    bare one-frame velocity set almost instantly (why old slaps felt
	--    weak); the constraint simulates on the target's own client (no
	--    network-ownership change) and out-muscles friction just long
	--    enough to get them airborne, then destroys itself and normal
	--    control returns by itself. No damage, no joints broken, no
	--    Humanoid stats or state touched.
	targetRoot.AssemblyLinearVelocity = velocity

	local existing = targetRoot:FindFirstChild("SlapKnockback")
	if existing then
		existing:Destroy() -- a second slap replaces, never stacks with, the first
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = "SlapKnockback"
	attachment.Parent = targetRoot

	local push = Instance.new("LinearVelocity")
	push.Name = "SlapKnockbackVelocity"
	push.Attachment0 = attachment
	push.RelativeTo = Enum.ActuatorRelativeTo.World
	push.VectorVelocity = velocity
	push.MaxForce = math.huge -- safe: velocity is capped and the hold is ~0.15s
	push.Parent = attachment

	task.delay(SlapHandConfig.KNOCKBACK_HOLD_SECONDS, function()
		attachment:Destroy() -- takes the LinearVelocity with it
	end)

	for _, soundName in ipairs(item.ImpactSounds or {}) do
		playSoundAt(targetRoot, soundName)
	end
	playImpactFx(targetRoot, item)

	-- Brief reaction on the tool: a puff from the mounted hand's palm.
	local palm = tool:FindFirstChild("Palm")
	local fx = palm and palm:FindFirstChild("SlapFx")
	local sparkle = fx and fx:FindFirstChild("HandSparkle")
	if sparkle and sparkle:IsA("ParticleEmitter") then
		sparkle:Emit(10)
	end

	print(("[SlapHandService] %s slapped %s (%s)"):format(attacker.Name, target.Name, item.Id))
end

-- // The swing (Tool.Activated - replicated by the engine, no remote to spam)

local function onActivated(player: Player, item, tool: Tool)
	-- Validation gate. Failing any check just ignores the click: no
	-- animation, no sound, and crucially NO cooldown mutation, so spamming
	-- Activate can neither bypass nor extend anything.
	if item.Enabled == false then
		return
	end
	if not isActiveRacer(player) then
		return -- lobby / countdown / ceremony / not in this round
	end
	if tool.Parent ~= player.Character then
		return -- must actually be held
	end
	if not ownsItem(player, item.Id) then
		return -- revoked mid-session (admin removal)
	end
	local root = characterRoot(player.Character)
	if not root or root.Anchored or not isAlive(player.Character) then
		return
	end

	local now = os.clock()
	if now < (cooldownUntil[player] or 0) then
		return -- still cooling down (the client chip shows this)
	end
	if now < (protectedUntil[player] or 0) then
		return -- spawn protection: can't slap others yet
	end
	if swinging[player] then
		return
	end

	-- The swing is accepted: the cooldown starts NOW, hit or whiff.
	swinging[player] = true
	cooldownUntil[player] = now + item.CooldownSeconds
	cooldownRemote:FireClient(player, item.Id, item.CooldownSeconds)

	playSwingAnimation(player, tool)
	playSoundAt(root, item.SwingSound)

	-- Hit window: opens when the arm visibly reaches forward, closes
	-- shortly after. First valid target ends it - one hit per swing.
	task.spawn(function()
		task.wait(SlapHandConfig.HIT_DELAY_SECONDS)
		local deadline = os.clock() + SlapHandConfig.HIT_WINDOW_SECONDS
		while os.clock() < deadline do
			-- Conditions can change mid-window (death, race end, tool gone).
			if not isActiveRacer(player) or tool.Parent ~= player.Character or not isAlive(player.Character) then
				break
			end
			local target, targetRoot = findTarget(player)
			if target and targetRoot then
				applyHit(player, target, targetRoot, item, tool)
				break
			end
			task.wait(0.05)
		end
		swinging[player] = nil
	end)
end

-- // Granting / removal

local function buildTool(player: Player, item): Tool
	local tool = Instance.new("Tool")
	tool.Name = item.ToolName
	tool.ToolTip = displayName(item.Id) .. " - click to slap!"
	tool.CanBeDropped = false -- no dropping/trading/duplication
	-- The Grip is the point on the Handle that sits in the avatar's fist:
	-- the LOWER portion of the shaft (GRIP_LOCAL_Y), so the stick rises out
	-- of the fist with the mounted hand on its far end - shaft up, palm
	-- facing forward, tilted slightly out so it clears face and torso.
	tool.Grip = CFrame.new(0, GRIP_LOCAL_Y, 0) * CFrame.Angles(math.rad(-15), 0, 0)
	tool:SetAttribute("SlapHandItemId", item.Id)

	buildToolModel(tool, item.Visual or {})

	tool.Activated:Connect(function()
		onActivated(player, item, tool)
	end)

	return tool
end

-- Grants the player's currently equipped Slap Hand, only if a race is
-- running, they're in it, and they really own the item. Dedupe-guarded:
-- an existing copy anywhere means no new one.
local function grantEquippedHand(player: Player)
	if not isActiveRacer(player) then
		return
	end
	local data = PlayerDataService.Get(player)
	local itemId = data and data.Cosmetics and data.Cosmetics.Equipped and data.Cosmetics.Equipped.Troll
	local item = findItem(itemId)
	if not item or item.Enabled == false or not ownsItem(player, item.Id) then
		return
	end

	local backpack = player:FindFirstChildOfClass("Backpack")
	local character = player.Character
	if not backpack then
		return
	end
	for _, def in ipairs(SlapHandConfig.ITEMS) do
		if backpack:FindFirstChild(def.ToolName) or (character and character:FindFirstChild(def.ToolName)) then
			return -- already holding a slap hand (respawn re-grant raced)
		end
	end

	buildTool(player, item).Parent = backpack
end

-- Sweeps every Slap Hand out of a player's Backpack, Character, and
-- StarterGear (we never write to StarterGear, but the sweep guarantees
-- nothing respawns a hand into the lobby even if something else did).
local function removeHands(player: Player)
	local containers = {
		player:FindFirstChildOfClass("Backpack"),
		player.Character,
		player:FindFirstChild("StarterGear"),
	}
	for _, container in ipairs(containers) do
		if container then
			for _, child in ipairs(container:GetChildren()) do
				if child:IsA("Tool") and findItemByToolName(child.Name) then
					child:Destroy()
				end
			end
		end
	end
end

local function onRaceStarted()
	table.clear(cooldownUntil) -- fresh race, fresh cooldowns
	table.clear(swinging)
	for _, player in ipairs(RoundService.GetActivePlayers()) do
		grantEquippedHand(player)
	end
end

local function onRaceEnded()
	for _, player in ipairs(Players:GetPlayers()) do
		removeHands(player)
	end
	table.clear(swinging)
end

-- // Lifecycle

function SlapHandService.Init()
	RoundService.RaceStarted.Event:Connect(onRaceStarted)
	RoundService.RaceEnded.Event:Connect(onRaceEnded)

	local function watchPlayer(player: Player)
		player.CharacterAdded:Connect(function()
			-- In-race respawn: brief protection both ways, then the hand
			-- comes back. Deferred a frame so the fresh Backpack exists
			-- before the dedupe check runs (same trick as the coils). The
			-- grant re-checks Racing status, so a round that ended while
			-- they were respawning grants nothing.
			if isActiveRacer(player) then
				protectedUntil[player] = os.clock() + SlapHandConfig.SPAWN_PROTECTION_SECONDS
			end
			task.defer(grantEquippedHand, player)
		end)
	end
	Players.PlayerAdded:Connect(watchPlayer)
	for _, player in ipairs(Players:GetPlayers()) do
		watchPlayer(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		cooldownUntil[player] = nil
		protectedUntil[player] = nil
		swinging[player] = nil
		activeSwingTracks[player] = nil
	end)
end

function SlapHandService.Start() end

return SlapHandService
