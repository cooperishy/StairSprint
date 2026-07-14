--[[
	Sfx

	Tiny client-side sound-effect player for UI and game-feel moments.

	All sound definitions live in AudioConfig.SFX (shared config). Every
	entry is a placeholder AssetId to fill from the Creator Store; an entry
	still at 0 plays nothing (silent no-op) - there are deliberately no
	legacy rbxasset:// fallbacks. One aggregated warning at startup lists
	every slot still waiting for an id.

	Presentation-only, like the other UI modules: nothing here knows about
	game state. Controllers (and Theme's button helper) call Sfx.Play.
	SettingsController drives Sfx.SetEnabled from the player's saved
	"Sound Effects" setting - background music is separate (MusicController)
	so the two mute independently.
]]

local SoundService = game:GetService("SoundService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local AudioConfig = require(Shared:WaitForChild("Config"):WaitForChild("AudioConfig"))

local Sfx = {}

local enabled = true

-- One Sound instance per effect, created lazily and reused. :Play() on an
-- already-playing Sound restarts it, which is fine for short UI blips.
local sounds: { [string]: Sound } = {}

do
	local missing = {}
	for name, def in pairs(AudioConfig.SFX) do
		if not def.AssetId or def.AssetId <= 0 then
			table.insert(missing, name)
		end
	end
	if #missing > 0 then
		table.sort(missing)
		warn("[Sfx] No AssetId set for sound(s): "
			.. table.concat(missing, ", ")
			.. " - paste Creator Store audio ids into AudioConfig.SFX to enable them.")
	end
end

function Sfx.SetEnabled(value: boolean)
	enabled = value
end

function Sfx.Play(name: string)
	if not enabled then
		return
	end

	local def = AudioConfig.SFX[name]
	if not def then
		warn("[Sfx] unknown sound '" .. name .. "'")
		return
	end
	if not def.AssetId or def.AssetId <= 0 then
		return -- placeholder not filled yet: stay silent
	end

	local sound = sounds[name]
	if not sound then
		sound = Instance.new("Sound")
		sound.Name = "Sfx_" .. name
		sound.SoundId = "rbxassetid://" .. def.AssetId
		sound.Volume = def.Volume
		sound.Parent = SoundService
		sounds[name] = sound
	end
	sound:Play()
end

return Sfx
