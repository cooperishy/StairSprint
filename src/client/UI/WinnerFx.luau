--[[
	WinnerFx

	Presentation-only: the end-of-round winner ceremony. Runs entirely
	client-side (each client renders its own copy), so it costs the server
	nothing and needs no replication:

	    - every camera smoothly pans to the winner at the finish platform,
	      then slowly orbits them
	    - the winner plays a victory cheer (Roblox-owned emote animation,
	      rendered locally on every client)
	    - confetti rains off them, fireworks burst around them, and a
	      spotlight picks them out from above
	    (victory music is MusicController's job; the WINNER card with
	    name/time/coins is RoundHud's - this module is the world show.)

	RoundController calls Celebrate(winnerName) when a round ends with a
	winner and Stop() on the next status change. Stop restores the camera
	and destroys everything created here, so a celebration can never leak
	into the next round - and if the winner leaves mid-ceremony the camera
	restores itself the same way.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Debris = game:GetService("Debris")

local Sfx = require(script.Parent:WaitForChild("Sfx"))

local WinnerFx = {}

local CONFETTI_COLORS = {
	Color3.fromRGB(196, 40, 28), -- Bright red
	Color3.fromRGB(245, 205, 48), -- Bright yellow
	Color3.fromRGB(13, 105, 172), -- Bright blue
	Color3.fromRGB(75, 151, 75), -- Bright green
}

-- Roblox-owned R15 "Cheer" emote - safe for any game to play. Loaded with a
-- pcall and rendered locally on each client; if it ever fails to load the
-- ceremony simply runs without the emote.
local CHEER_ANIMATION_ID = "rbxassetid://507770677"

local CAMERA_PAN_SECONDS = 1.6
local ORBIT_RADIUS = 10
local ORBIT_HEIGHT = 4
local ORBIT_SPEED = 0.3 -- radians/second; a slow, dignified drift

local activeInstances: { Instance } = {}
local burstThread: thread? = nil
local followConnection: RBXScriptConnection? = nil
local cameraTween: Tween? = nil
local cheerTrack: AnimationTrack? = nil
local cinematicActive = false

local function fireworkBurst(origin: Vector3)
	local burstPart = Instance.new("Part")
	burstPart.Anchored = true
	burstPart.CanCollide = false
	burstPart.Transparency = 1
	burstPart.Size = Vector3.new(1, 1, 1)
	burstPart.Position = origin
		+ Vector3.new(math.random(-8, 8), math.random(8, 14), math.random(-8, 8))

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(CONFETTI_COLORS[math.random(1, #CONFETTI_COLORS)])
	emitter.LightEmission = 0.7
	emitter.Size = NumberSequence.new(0.4)
	emitter.Lifetime = NumberRange.new(0.5, 0.9)
	emitter.Speed = NumberRange.new(18, 26)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Enabled = false
	emitter.Parent = burstPart

	burstPart.Parent = Workspace
	emitter:Emit(35)
	Sfx.Play("Firework")
	Debris:AddItem(burstPart, 1.5)
end

-- Restores camera control to the local player. Safe to call twice.
local function stopCinematic()
	cinematicActive = false
	if cameraTween then
		cameraTween:Cancel()
		cameraTween = nil
	end
	if followConnection then
		followConnection:Disconnect()
		followConnection = nil
	end
	if cheerTrack then
		cheerTrack:Stop(0.2)
		cheerTrack = nil
	end

	local camera = Workspace.CurrentCamera
	if camera and camera.CameraType == Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Custom
		local character = Players.LocalPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			camera.CameraSubject = humanoid
		end
	end
end

-- The winner's victory emote, rendered locally on this client. Playing an
-- animation on another player's Animator client-side only affects the local
-- view - which is exactly right, since every client runs the same ceremony.
local function playCheer(character: Model)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local animator = humanoid and humanoid:FindFirstChildOfClass("Animator")
	if not animator then
		return
	end
	local ok, track = pcall(function()
		local animation = Instance.new("Animation")
		animation.AnimationId = CHEER_ANIMATION_ID
		return (animator :: Animator):LoadAnimation(animation)
	end)
	if ok and track then
		cheerTrack = track
		track.Priority = Enum.AnimationPriority.Action
		track.Looped = true
		track:Play(0.2)
	end
end

function WinnerFx.Celebrate(winnerName: string)
	WinnerFx.Stop()

	local winner = Players:FindFirstChild(winnerName)
	local character = winner and (winner :: Player).Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return -- winner already left; RoundHud's card still shows the result
	end
	local rootPart = root :: BasePart

	playCheer(character :: Model)

	-- Confetti raining off the winner (the attachment follows them for free)
	local attachment = Instance.new("Attachment")
	attachment.Position = Vector3.new(0, 3, 0)
	attachment.Parent = rootPart
	table.insert(activeInstances, attachment)
	Sfx.Play("Confetti")

	for _, color in ipairs(CONFETTI_COLORS) do
		local confetti = Instance.new("ParticleEmitter")
		confetti.Color = ColorSequence.new(color)
		confetti.Size = NumberSequence.new(0.35)
		confetti.Lifetime = NumberRange.new(1, 1.6)
		confetti.Rate = 12
		confetti.Speed = NumberRange.new(8, 14)
		confetti.SpreadAngle = Vector2.new(70, 70)
		confetti.Acceleration = Vector3.new(0, -30, 0)
		confetti.RotSpeed = NumberRange.new(-180, 180)
		confetti.Parent = attachment
	end

	-- Spotlight from above (follows the winner via the frame loop below)
	local lightPart = Instance.new("Part")
	lightPart.Anchored = true
	lightPart.CanCollide = false
	lightPart.Transparency = 1
	lightPart.Size = Vector3.new(1, 1, 1)
	lightPart.Position = rootPart.Position + Vector3.new(0, 18, 0)
	local spotlight = Instance.new("SpotLight")
	spotlight.Face = Enum.NormalId.Bottom
	spotlight.Angle = 40
	spotlight.Brightness = 4
	spotlight.Range = 30
	spotlight.Parent = lightPart
	lightPart.Parent = Workspace
	table.insert(activeInstances, lightPart)

	-- // Camera cinematic + follow loop

	local camera = Workspace.CurrentCamera
	cinematicActive = camera ~= nil

	-- The orbit starts in FRONT of the winner, so the opening pan lands
	-- facing them (and their cheer), then drifts slowly around.
	local forward = rootPart.CFrame.LookVector
	local angle = math.atan2(forward.X, forward.Z)

	local function ceremonyCameraCFrame(): CFrame
		local center = rootPart.Position
		local offset = Vector3.new(math.sin(angle), 0, math.cos(angle)) * ORBIT_RADIUS
			+ Vector3.new(0, ORBIT_HEIGHT, 0)
		return CFrame.lookAt(center + offset, center + Vector3.new(0, 2, 0))
	end

	if camera then
		camera.CameraType = Enum.CameraType.Scriptable
		cameraTween = TweenService:Create(
			camera,
			TweenInfo.new(CAMERA_PAN_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.InOut),
			{ CFrame = ceremonyCameraCFrame() }
		)
		cameraTween:Play()
	end

	local elapsed = 0
	followConnection = RunService.RenderStepped:Connect(function(dt)
		-- Winner despawned/left mid-ceremony: hand the camera back instead of
		-- orbiting an empty spot (world FX clean up on the next Stop anyway).
		if not rootPart.Parent then
			stopCinematic()
			return
		end

		elapsed += dt

		lightPart.Position = rootPart.Position + Vector3.new(0, 18, 0)

		-- The opening pan owns the camera for its duration; after that the
		-- slow orbit takes over (and keeps following if the winner moves).
		if cinematicActive and camera and elapsed >= CAMERA_PAN_SECONDS then
			angle += dt * ORBIT_SPEED
			camera.CFrame = ceremonyCameraCFrame()
		end
	end)

	-- Firework bursts around the winner until Stop
	burstThread = task.spawn(function()
		while true do
			fireworkBurst(rootPart.Position)
			task.wait(0.7)
		end
	end)
end

function WinnerFx.Stop()
	stopCinematic()
	if burstThread then
		task.cancel(burstThread)
		burstThread = nil
	end
	for _, instance in ipairs(activeInstances) do
		instance:Destroy()
	end
	activeInstances = {}
end

return WinnerFx
