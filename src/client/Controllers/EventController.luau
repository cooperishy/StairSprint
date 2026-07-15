-- Listens for RNGEventTriggered/RNGEventEnded and drives EventHud. Also
-- owns the client-side halves of events that need them (the Earthquake's
-- camera shake - each client shakes its own view).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local RNGEventConfig = require(Shared:WaitForChild("Config"):WaitForChild("RNGEventConfig"))

local ClientRoot = script.Parent.Parent
local EventHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("EventHud"))
local AnnounceBanner = require(ClientRoot:WaitForChild("UI"):WaitForChild("AnnounceBanner"))
local GlobalEventHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("GlobalEventHud"))
local Sfx = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sfx"))

local localPlayer = Players.LocalPlayer

local EventController = {}

-- // Earthquake camera shake (via Humanoid.CameraOffset, so it needs no
-- // camera-type takeover and composes with everything else)

local shakeConnection: RBXScriptConnection? = nil

local function stopCameraShake()
	if shakeConnection then
		shakeConnection:Disconnect()
		shakeConnection = nil
	end
	local character = localPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid then
		humanoid.CameraOffset = Vector3.zero
	end
end

local function startCameraShake()
	stopCameraShake()
	local magnitude = RNGEventConfig.QUAKE_CAMERA_MAGNITUDE
	shakeConnection = RunService.RenderStepped:Connect(function()
		local character = localPlayer.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.CameraOffset = Vector3.new(
				(math.random() - 0.5) * 2 * magnitude,
				(math.random() - 0.5) * 2 * magnitude,
				(math.random() - 0.5) * 2 * magnitude
			)
		end
	end)
end

function EventController.Init()
	EventHud.Mount()
	Remotes.Get("RNGEventTriggered").OnClientEvent:Connect(function(name, duration, rarity)
		EventHud.Show(name, duration, rarity)
		if name == "Earthquake" then
			startCameraShake()
		end
		if rarity == "Legendary" then
			Sfx.Play("EventLegendary")
		elseif rarity == "Epic" then
			Sfx.Play("EventEpic")
		else
			Sfx.Play("EventStart")
		end
	end)
	Remotes.Get("RNGEventEnded").OnClientEvent:Connect(function()
		stopCameraShake()
		EventHud.Hide()
		Sfx.Play("EventEnd")
	end)

	-- Admin-sent global announcements/events (cross-server): every player
	-- sees the banner, not just admins.
	Remotes.Get("GlobalAnnouncement").OnClientEvent:Connect(function(text: string, kind: string?)
		if type(text) == "string" and #text > 0 then
			AnnounceBanner.Show(text, kind)
		end
	end)

	-- Ongoing global event state (e.g. DOUBLE COINS): the bottom-right info
	-- panel with name/description/remaining time. A table shows/replaces it,
	-- nil clears it immediately. Distinct from the disaster banner above -
	-- this is persistent boost state, not a round event.
	Remotes.Get("GlobalEventState").OnClientEvent:Connect(function(state: { [string]: any }?)
		if type(state) == "table" and type(state.name) == "string" and type(state.description) == "string" then
			GlobalEventHud.Show(state.name, state.description, tonumber(state.durationSeconds))
		else
			GlobalEventHud.Hide()
		end
	end)

	-- Defense in depth: events only exist while Racing, so any transition
	-- away from it clears the banner even if an ended-broadcast was lost
	-- (Hide is a no-op when the banner is already hidden; no sting here -
	-- nothing "ended" from the player's point of view).
	Remotes.Get("RoundStatusChanged").OnClientEvent:Connect(function(status: string)
		if status ~= "Racing" then
			EventHud.Hide()
			stopCameraShake()
		end
	end)
end

function EventController.Start() end

return EventController
