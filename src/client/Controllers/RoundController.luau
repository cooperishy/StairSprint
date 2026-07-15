--[[
	RoundController

	Owns client-side behavior for the Round System: listens to the remotes
	RoundService fires and drives RoundHud accordingly. RoundHud only renders
	what this tells it to - it has no remote/game knowledge of its own.

	Also runs the visible race countdown timer: the server sends the race's
	durationSeconds once with the "Racing" status, and this counts it down
	locally (no per-second server ticking needed). The server's own timeout
	is what actually ends the round; this display just mirrors it.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local ClientRoot = script.Parent.Parent
local RoundHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("RoundHud"))
local Sfx = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sfx"))
local WinnerFx = require(ClientRoot:WaitForChild("UI"):WaitForChild("WinnerFx"))
local Fx = require(ClientRoot:WaitForChild("UI"):WaitForChild("Fx"))

local localPlayer = Players.LocalPlayer

local RoundController = {}

local currentStatus = ""
local timerThread: thread? = nil

-- The stats payload PlayerDataService broadcasts after awarding the winner
-- (time / coins / new-PB). It races the "Ended" status broadcast, so
-- whichever arrives second enriches the already-visible card.
local celebrationInfo: { [string]: any }? = nil

local URGENT_REMAINING_SECONDS = 30
local GO_LINGER_SECONDS = 0.8 -- how long the big "GO!" stays up after the race starts

-- // Race timer

local function stopRaceTimer()
	if timerThread then
		task.cancel(timerThread)
		timerThread = nil
	end
	RoundHud.SetRaceTimer(nil)
end

local function startRaceTimer(durationSeconds: number)
	stopRaceTimer()
	timerThread = task.spawn(function()
		local deadline = os.clock() + durationSeconds
		while true do
			local remaining = math.max(0, deadline - os.clock())
			local text = ("%d:%02d"):format(remaining // 60, remaining % 60)
			RoundHud.SetRaceTimer(text, remaining <= URGENT_REMAINING_SECONDS)
			if remaining <= 0 then
				break
			end
			task.wait(0.25)
		end
	end)
end

-- // Status

local function formatStatus(status: string, data: { [string]: any }?): string
	if status == "Lobby" then
		return "Lobby"
	elseif status == "Intermission" then
		return "Get ready..."
	elseif status == "Countdown" then
		return "Race starting!"
	elseif status == "Racing" then
		return "Race in progress"
	elseif status == "Ended" then
		if data and data.winnerName then
			return "Round over"
		end
		return "Round over - no winner"
	end
	return status
end

local function onRoundStatusChanged(status: string, data: { [string]: any }?)
	currentStatus = status
	RoundHud.SetStatusText(formatStatus(status, data), status)

	if status ~= "Countdown" and status ~= "Racing" then
		RoundHud.SetCountdownText("")
	elseif status == "Racing" then
		-- Let the "GO!" from the race countdown land, then clear it - it used
		-- to stay on screen for the entire race.
		task.delay(GO_LINGER_SECONDS, function()
			if currentStatus == "Racing" then
				RoundHud.SetCountdownText("")
			end
		end)
	end

	if status == "Racing" and data and data.durationSeconds then
		startRaceTimer(data.durationSeconds)
	else
		stopRaceTimer()
	end

	if status == "Intermission" then
		Sfx.Play("Teleport")
		-- Arrival sparkle once the server-side teleport has landed us.
		task.delay(0.3, function()
			Fx.BurstAt(localPlayer.Character)
		end)
	end

	if status == "Ended" then
		if data and data.winnerName then
			-- The full ceremony: camera pan + cheer (WinnerFx),
			-- victory music (MusicController), and the WINNER card - shown
			-- with whatever stats have arrived, enriched when the
			-- WinnerCelebration payload lands. (No extra Sfx sting here: the
			-- Winner music track IS the fanfare - the two used to stack.)
			local info = { winnerName = data.winnerName }
			if celebrationInfo and celebrationInfo.winnerName == data.winnerName then
				info = celebrationInfo
			end
			RoundHud.ShowWinnerCard(info)
			WinnerFx.Celebrate(data.winnerName)
		else
			RoundHud.ShowNoWinnerCard()
			Sfx.Play("NoWinner")
		end
	else
		celebrationInfo = nil
		RoundHud.HideWinnerCard()
		WinnerFx.Stop()
	end
end

local function onWinnerCelebration(info: { [string]: any })
	celebrationInfo = info
	-- Already showing the card from the Ended broadcast? Enrich it in place.
	if currentStatus == "Ended" and type(info.winnerName) == "string" then
		RoundHud.ShowWinnerCard(info :: any)
	end
end

-- // Countdowns

local function onLobbyCountdownTick(secondsLeft: number)
	if secondsLeft < 0 then
		RoundHud.SetCountdownText("Waiting for players...")
	else
		RoundHud.SetCountdownText(tostring(secondsLeft))
		-- Only beep the final stretch - 30 beeps per lobby would grate.
		if secondsLeft >= 1 and secondsLeft <= 5 then
			Sfx.Play("CountdownBeep")
		end
	end
end

local function onRaceCountdownTick(label: string)
	RoundHud.SetCountdownText(label)
	if label == "GO!" then
		Sfx.Play("Go")
	else
		Sfx.Play("CountdownBeep")
	end
end

-- // Lifecycle

-- There is deliberately NO death sound: the custom sting was removed, and
-- Roblox's own "uuhhh" (the "Died" Sound the RbxCharacterSounds script
-- creates inside every character's HumanoidRootPart) is muted below for
-- every character - each client hears every character's sounds locally, so
-- this must cover all players, not just the local one. Volume 0 (rather
-- than destroying) because the sound script would just recreate a missing
-- Sound; the ChildAdded watch catches recreation anyway.
local function muteDeathSound(character: Model)
	task.spawn(function()
		local root = character:WaitForChild("HumanoidRootPart", 10)
		if not root then
			return
		end
		local function silence(child: Instance)
			if child.Name == "Died" and child:IsA("Sound") then
				child.Volume = 0
			end
		end
		for _, child in ipairs(root:GetChildren()) do
			silence(child)
		end
		root.ChildAdded:Connect(silence)
	end)
end

local function watchPlayerCharacters(player: Player)
	player.CharacterAdded:Connect(muteDeathSound)
	if player.Character then
		muteDeathSound(player.Character)
	end
end

-- Respawn feedback for the local player only (each client sees its own).
-- The first spawn of the session is silent - only real respawns get the
-- shimmer + burst.
local firstSpawn = true

local function onCharacterAdded(character: Model)
	if firstSpawn then
		firstSpawn = false
		return
	end
	Sfx.Play("Respawn")
	task.delay(0.2, function()
		Fx.BurstAt(character)
	end)
end

function RoundController.Init()
	RoundHud.Mount()
	Remotes.Get("RoundStatusChanged").OnClientEvent:Connect(onRoundStatusChanged)
	Remotes.Get("LobbyCountdownTick").OnClientEvent:Connect(onLobbyCountdownTick)
	Remotes.Get("RaceCountdownTick").OnClientEvent:Connect(onRaceCountdownTick)
	Remotes.Get("WinnerCelebration").OnClientEvent:Connect(onWinnerCelebration)

	localPlayer.CharacterAdded:Connect(onCharacterAdded)
	if localPlayer.Character then
		onCharacterAdded(localPlayer.Character)
	end

	-- Mute the default death sound on EVERY character (see muteDeathSound).
	Players.PlayerAdded:Connect(watchPlayerCharacters)
	for _, player in ipairs(Players:GetPlayers()) do
		watchPlayerCharacters(player)
	end
end

function RoundController.Start()
	-- Nothing to do on Start; everything here is remote-event-driven (see Init).
end

return RoundController
