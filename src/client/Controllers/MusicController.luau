--[[
	MusicController

	State-driven background music with smooth crossfades:
	  Lobby                     -> Lobby track
	  Intermission + Countdown  -> Countdown track (anticipation)
	  Racing                    -> Race track
	  Racing, last 30 seconds   -> RaceIntense track
	  Ended (with a winner)     -> Winner sting (one-shot)

	Tracks come from AudioConfig.MUSIC; any with AssetId 0 is skipped and
	reported once in a warning so it's obvious which ids still need pasting
	in. The race's durationSeconds (broadcast with the Racing status) is
	what schedules the intense swap - no extra server ticking.

	SettingsController drives SetEnabled from the player's saved "Music"
	setting; the desired track is remembered while muted, so unmuting
	resumes whatever should be playing. Sound effects (Sfx) are gated
	independently.
]]

local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AudioConfig = require(Shared:WaitForChild("Config"):WaitForChild("AudioConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local MusicController = {}

local FADE_SECONDS = 0.8
local INTENSE_LAST_SECONDS = 30

local tracks: { [string]: Sound } = {}
local trackVolumes: { [string]: number } = {}
local desiredTrack: string? = nil
local musicEnabled = true
local intenseThread: thread? = nil

local function buildTracks()
	local missing = {}
	for name, def in pairs(AudioConfig.MUSIC) do
		if def.AssetId and def.AssetId > 0 then
			local sound = Instance.new("Sound")
			sound.Name = "Music_" .. name
			sound.SoundId = "rbxassetid://" .. def.AssetId
			sound.Volume = 0
			sound.Looped = def.Looped ~= false
			sound.Parent = SoundService
			tracks[name] = sound
			trackVolumes[name] = def.Volume
		else
			table.insert(missing, name)
		end
	end
	if #missing > 0 then
		table.sort(missing)
		warn("[MusicController] No AssetId set for music track(s): "
			.. table.concat(missing, ", ")
			.. " - paste audio ids into AudioConfig.MUSIC to enable them.")
	end
end

-- Idempotent: fades the one track that should be audible up and everything
-- else down. Safe to call on every state/setting change.
local function applyTrack()
	local targetName = if musicEnabled then desiredTrack else nil
	local target = targetName and tracks[targetName]

	for name, sound in pairs(tracks) do
		if sound == target then
			if not sound.IsPlaying then
				sound:Play()
			end
			TweenService:Create(sound, TweenInfo.new(FADE_SECONDS), { Volume = trackVolumes[name] }):Play()
		elseif sound.IsPlaying then
			TweenService:Create(sound, TweenInfo.new(FADE_SECONDS), { Volume = 0 }):Play()
			task.delay(FADE_SECONDS, function()
				-- Still faded out (not re-selected mid-fade)? Actually stop.
				if sound.Volume <= 0.01 then
					sound:Stop()
				end
			end)
		end
	end
end

function MusicController.SetTrack(name: string?)
	desiredTrack = name
	applyTrack()
end

function MusicController.SetEnabled(enabled: boolean)
	musicEnabled = enabled
	applyTrack()
end

local function onRoundStatusChanged(status: string, data: { [string]: any }?)
	if intenseThread then
		task.cancel(intenseThread)
		intenseThread = nil
	end

	if status == "Lobby" then
		MusicController.SetTrack("Lobby")
	elseif status == "Intermission" or status == "Countdown" then
		MusicController.SetTrack("Countdown")
	elseif status == "Racing" then
		MusicController.SetTrack("Race")
		local duration = data and data.durationSeconds
		if duration and tracks.RaceIntense then
			intenseThread = task.delay(math.max(0, duration - INTENSE_LAST_SECONDS), function()
				intenseThread = nil
				MusicController.SetTrack("RaceIntense")
			end)
		end
	elseif status == "Ended" then
		MusicController.SetTrack(if data and data.winnerName then "Winner" else nil)
	end
end

function MusicController.Init()
	buildTracks()
	Remotes.Get("RoundStatusChanged").OnClientEvent:Connect(onRoundStatusChanged)
end

function MusicController.Start() end

return MusicController
