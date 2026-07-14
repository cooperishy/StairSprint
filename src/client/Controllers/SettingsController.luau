--[[
	SettingsController

	Owns the player's settings: builds the SettingsHud toggles, applies each
	setting to the systems it controls (Music -> MusicController, Sound
	Effects -> Sfx), and persists changes through the UpdateSetting
	RemoteFunction into PlayerDataService (so they save with the rest of the
	player's data and come back on rejoin via PlayerDataUpdated).

	Toggles apply locally the instant they're clicked - persistence happens
	in the background, and the PlayerDataUpdated echo re-applies the same
	value harmlessly.

	Adding a future setting = one entry in SETTINGS here (+ its key in
	PlayerDataConfig.DEFAULT_DATA.Settings and PlayerDataService's
	whitelist).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local ClientRoot = script.Parent.Parent
local SettingsHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("SettingsHud"))
local Sidebar = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sidebar"))
local Sfx = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sfx"))
local MusicController = require(script.Parent:WaitForChild("MusicController"))

local SettingsController = {}

local SETTINGS = {
	{
		Key = "MusicEnabled",
		Label = "🎵 Music",
		Apply = function(value: boolean)
			MusicController.SetEnabled(value)
		end,
	},
	{
		Key = "SfxEnabled",
		Label = "🔊 Sound Effects",
		Apply = function(value: boolean)
			Sfx.SetEnabled(value)
		end,
	},
}

local function persist(key: string, value: boolean)
	task.spawn(function()
		-- pcall: the toggle already applied locally; a failed save should log,
		-- not error out of this thread. The saved value comes back (or not) on
		-- the next PlayerDataUpdated either way.
		local ok, err = pcall(function()
			return Remotes.GetFunction("UpdateSetting"):InvokeServer(key, value)
		end)
		if not ok then
			warn(("[SettingsController] failed to persist %s: %s"):format(key, tostring(err)))
		end
	end)
end

function SettingsController.Init()
	SettingsHud.Mount()
	Sidebar.RegisterButton("Settings", SettingsHud.Toggle)

	for _, setting in ipairs(SETTINGS) do
		SettingsHud.AddToggle(setting.Key, setting.Label, function(value)
			setting.Apply(value)
			persist(setting.Key, value)
		end)
	end

	-- Saved settings arriving from the server (on join, and echoed after
	-- every persist): sync visuals and re-apply.
	Remotes.Get("PlayerDataUpdated").OnClientEvent:Connect(function(data)
		local saved = data.Settings
		if type(saved) ~= "table" then
			return
		end
		for _, setting in ipairs(SETTINGS) do
			local value = saved[setting.Key]
			if type(value) == "boolean" then
				SettingsHud.SetToggle(setting.Key, value)
				setting.Apply(value)
			end
		end
	end)
end

function SettingsController.Start() end

return SettingsController
