--[[
	AdminService

	Secure chat-command system for admins.

	Permissions are UserId-based ONLY (usernames can change and can be
	spoofed by lookalikes). Anyone not authorized is silently ignored - no
	error, no hint the command system exists.

	Chat capture works on both chat systems:
	- Legacy chat: player.Chatted fires normally.
	- TextChatService (the modern default): player.Chatted never fires, so
	  one TextChatCommand per command is registered instead; its Triggered
	  event fires server-side with the sender's TextSource (UserId included)
	  and the raw text. Bonus: TextChatCommands are never broadcast to chat.

	Adding a command = adding one entry to the `commands` table below.
	Every handler returns a human-readable result string, logged to the
	server output.

	Commands (all take effect immediately; data changes go through
	PlayerDataService's normal sync/save pipeline):
	  :coins <player> <amount>      set coins
	  :addcoins <player> <amount>   add coins
	  :removecoins <player> <amount> remove coins
	  :wins <player> <amount>       set wins
	  :addwins <player> <amount>    add wins
	  :event <eventName>            force an RNG event (Racing only)
	  :startrace                    skip the lobby countdown
	  :skipintermission             alias of :startrace (the lobby wait is the only long timer)
	  :endrace                      end the current race with no winner
	  :resetdata <player>           reset a player's saved data (saves + respawns them)
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local MessagingService = game:GetService("MessagingService")
local TextService = game:GetService("TextService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("ShopConfig"))
local RarityConfig = require(Shared:WaitForChild("Config"):WaitForChild("RarityConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local MovementService = require(script.Parent:WaitForChild("MovementService"))
local PlayerDataService = require(script.Parent:WaitForChild("PlayerDataService"))
local RoundService = require(script.Parent:WaitForChild("RoundService"))
local RNGEventService = require(script.Parent:WaitForChild("RNGEventService"))
local GamepassService = require(script.Parent:WaitForChild("GamepassService"))
local ShopService = require(script.Parent:WaitForChild("ShopService"))
-- For the Rainbow Round global event (SetRainbowMode paints the staircase).
-- One-directional: StaircaseService never requires this back.
local StaircaseService = require(script.Parent:WaitForChild("StaircaseService"))

local AdminService = {}

-- =====================================================================
-- ADMINS - add or remove UserIds here (find yours on your Roblox profile
-- URL). Usernames are deliberately not supported.
-- =====================================================================
local ADMINS: { [number]: boolean } = {
	[2773785827] = true, -- cooperishy
	[146215761] = true, -- KingerBTW
}

-- The game's creator is always an admin, and Studio sessions are always
-- allowed so commands can be tested in Play Solo (Studio test players have
-- placeholder UserIds).
local function isAdmin(userId: number): boolean
	if ADMINS[userId] then
		return true
	end
	if game.CreatorType == Enum.CreatorType.User and userId == game.CreatorId then
		return true
	end
	if RunService:IsStudio() then
		return true
	end
	return false
end

-- Case-insensitive exact match first, then prefix match on Name or
-- DisplayName (so ":coins coop 100" finds "cooperm...").
local function findPlayer(query: string?): Player?
	if not query then
		return nil
	end
	local lowered = query:lower()
	local prefixMatch: Player? = nil
	for _, player in ipairs(Players:GetPlayers()) do
		local name = player.Name:lower()
		if name == lowered then
			return player
		end
		if name:sub(1, #lowered) == lowered or player.DisplayName:lower():sub(1, #lowered) == lowered then
			prefixMatch = player
		end
	end
	return prefixMatch
end

-- // Commands - each takes (admin, args) and returns a result string.

local commands: { [string]: (admin: Player?, args: { string }) -> string } = {}

local function resolveTargetAndAmount(args: { string }): (Player?, number?)
	return findPlayer(args[1]), tonumber(args[2])
end

commands.coins = function(_, args)
	local target, amount = resolveTargetAndAmount(args)
	if not target or not amount then
		return "usage: :coins <player> <amount>"
	end
	PlayerDataService.SetCoins(target, amount)
	return ("set %s's coins to %d"):format(target.Name, amount)
end

commands.addcoins = function(_, args)
	local target, amount = resolveTargetAndAmount(args)
	if not target or not amount then
		return "usage: :addcoins <player> <amount>"
	end
	PlayerDataService.AddCoins(target, amount)
	return ("added %d coins to %s"):format(amount, target.Name)
end

commands.removecoins = function(_, args)
	local target, amount = resolveTargetAndAmount(args)
	if not target or not amount then
		return "usage: :removecoins <player> <amount>"
	end
	PlayerDataService.AddCoins(target, -amount)
	return ("removed %d coins from %s"):format(amount, target.Name)
end

commands.wins = function(_, args)
	local target, amount = resolveTargetAndAmount(args)
	if not target or not amount then
		return "usage: :wins <player> <amount>"
	end
	PlayerDataService.SetWins(target, amount)
	return ("set %s's wins to %d"):format(target.Name, amount)
end

commands.addwins = function(_, args)
	local target, amount = resolveTargetAndAmount(args)
	if not target or not amount then
		return "usage: :addwins <player> <amount>"
	end
	PlayerDataService.AddWins(target, amount)
	return ("added %d wins to %s"):format(amount, target.Name)
end

commands.event = function(_, args)
	local query = args[1]
	if not query then
		return "usage: :event <eventName>"
	end
	if RNGEventService.ForceEvent(query) then
		return "forced event " .. query
	end
	return "no such event (or no race running): " .. query
end

commands.startrace = function()
	if RoundService.SkipLobbyCountdown() then
		return "skipping lobby countdown"
	end
	return "not in the lobby phase (status: " .. RoundService.GetStatus() .. ")"
end

commands.skipintermission = commands.startrace

commands.endrace = function()
	if RoundService.GetStatus() ~= "Racing" then
		return "no race in progress"
	end
	RoundService.EndRound(nil)
	return "race ended"
end

commands.resetdata = function(_, args)
	local target = findPlayer(args[1])
	if not target then
		return "usage: :resetdata <player>"
	end
	PlayerDataService.ResetData(target)
	-- Respawn so equipped-cosmetic visuals (trail/aura/name tag) rebuild
	-- from the now-empty data instead of lingering on the character.
	target:LoadCharacter()
	return ("reset saved data for %s"):format(target.Name)
end

-- // Dispatch

local function onMessage(userId: number, message: string)
	if not isAdmin(userId) then
		return
	end
	if message:sub(1, 1) ~= ":" then
		return
	end

	local args = {}
	for word in message:sub(2):gmatch("%S+") do
		table.insert(args, word)
	end
	local commandName = table.remove(args, 1)
	local command = commandName and commands[commandName:lower()]
	if not command then
		return
	end

	local admin = Players:GetPlayerByUserId(userId)
	local ok, result = pcall(command, admin, args)
	print(("[AdminService] %s: %s"):format(message, if ok then result else "ERROR: " .. tostring(result)))
end

-- =====================================================================
-- ADMIN PANEL - server half.
--
-- Every panel request arrives over the AdminCommand RemoteFunction and is
-- re-verified against isAdmin(player.UserId) BEFORE any handler runs. The
-- client UI (AdminHud) is pure convenience - a modified client can invoke
-- these remotes directly and gets exactly the same authorization wall.
-- Every executed action is logged to the server output.
-- =====================================================================

-- // Per-admin session state (testing toggles)

local godMode: { [Player]: boolean } = {}
local frozenByAdmin: { [Player]: boolean } = {}

local function applyGodMode(player: Player)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	if godMode[player] then
		humanoid.MaxHealth = 1e9
		humanoid.Health = 1e9
	else
		humanoid.MaxHealth = 100
		humanoid.Health = 100
	end
end

-- Freeze = movement lock + anchored root (the same recipe the winner
-- ceremony uses: the lock stops input, the anchor stops physics/rotation).
local function setFrozen(target: Player, frozen: boolean)
	frozenByAdmin[target] = if frozen then true else nil
	MovementService.SetLocked(target, frozen)
	local root = target.Character and target.Character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		root.Anchored = frozen
	end
end

-- // Global (cross-server) communication via MessagingService

local GLOBAL_TOPIC = "StairSprint_Global_v1"
local GLOBAL_COOLDOWN_SECONDS = 10 -- per admin; spam guard on top of the client's confirm dialog
local GLOBAL_TEXT_MAX = 180 -- MessagingService payloads cap at 1KB; keep well under

-- Curated global events: the panel sends a Kind, every server applies its
-- effect and shows its banner. DoubleCoins is the one with a real gameplay
-- effect (PlayerDataService's round-reward multiplier); the others are hype
-- banners for community moments.
--
-- An event with an `Info` block also lights up the bottom-right GLOBAL
-- EVENT info panel on every client for Info.DurationSeconds (name +
-- description + live remaining time; see GlobalEventHud). Banner-only
-- events (no Info) are momentary announcements with no ongoing state, so
-- they deliberately don't show a persistent panel.
local DOUBLE_COINS_SECONDS = 15 * 60
local RAINBOW_ROUND_SECONDS = 10 * 60

-- Rainbow Round's real effect: the staircase is painted in a repeating
-- rainbow (current course immediately, and every course generated while the
-- window is active - StaircaseService owns the paint), and every player
-- wears a rainbow trail (ShopService applies/reapplies it through the same
-- respawn plumbing as equipped cosmetics). A repeat send while one is
-- already running just restarts the timer; expiry reverts both.
local rainbowRoundThread: thread? = nil

local function setRainbowRoundActive(durationSeconds: number)
	if rainbowRoundThread then
		task.cancel(rainbowRoundThread)
	end
	StaircaseService.SetRainbowMode(true)
	ShopService.SetGlobalRainbowTrails(true)
	rainbowRoundThread = task.delay(durationSeconds, function()
		rainbowRoundThread = nil
		StaircaseService.SetRainbowMode(false)
		ShopService.SetGlobalRainbowTrails(false)
	end)
end

local GLOBAL_EVENTS: { [string]: { Text: string, Apply: (() -> ())?, Info: { Name: string, Description: string, DurationSeconds: number }? } } = {
	DoubleCoins = {
		Text = "💰 DOUBLE COINS FOR 15 MINUTES! 💰",
		Apply = function()
			PlayerDataService.SetWinCoinMultiplier(2, DOUBLE_COINS_SECONDS)
		end,
		Info = {
			Name = "💰 DOUBLE COINS",
			Description = "Every round reward pays 2× coins - wins AND checkpoint rewards!",
			DurationSeconds = DOUBLE_COINS_SECONDS,
		},
	},
	RainbowRound = {
		Text = "🌈 RAINBOW ROUND! 🌈",
		Apply = function()
			setRainbowRoundActive(RAINBOW_ROUND_SECONDS)
		end,
		Info = {
			Name = "🌈 RAINBOW ROUND",
			Description = "The staircase turns rainbow and every racer gets a rainbow trail!",
			DurationSeconds = RAINBOW_ROUND_SECONDS,
		},
	},
	BonusEvent = { Text = "🎉 BONUS EVENT! 🎉" },
	AdminEvent = { Text = "⭐ ADMIN EVENT! ⭐" },
}

local lastGlobalSendAt: { [number]: number } = {} -- userId -> os.clock()
local globalAnnouncementRemote = Remotes.Get("GlobalAnnouncement")
local globalEventStateRemote = Remotes.Get("GlobalEventState")

-- The currently active timed global event (this server's view of it - every
-- server runs handleGlobalMessage, so the state matches everywhere). Drives
-- the clients' bottom-right info panel; a new event replaces the previous
-- one, and expiry clears the panel on every client immediately.
local activeGlobalEvent: { Name: string, Description: string, EndsAt: number }? = nil
local activeGlobalEventThread: thread? = nil

local function snapshotGlobalEventState(): { [string]: any }?
	if not activeGlobalEvent then
		return nil
	end
	return {
		name = activeGlobalEvent.Name,
		description = activeGlobalEvent.Description,
		durationSeconds = math.max(0, activeGlobalEvent.EndsAt - os.clock()),
	}
end

local function setActiveGlobalEvent(info: { Name: string, Description: string, DurationSeconds: number })
	if activeGlobalEventThread then
		task.cancel(activeGlobalEventThread)
		activeGlobalEventThread = nil
	end
	activeGlobalEvent = {
		Name = info.Name,
		Description = info.Description,
		EndsAt = os.clock() + info.DurationSeconds,
	}
	globalEventStateRemote:FireAllClients(snapshotGlobalEventState())
	activeGlobalEventThread = task.delay(info.DurationSeconds, function()
		activeGlobalEvent = nil
		activeGlobalEventThread = nil
		globalEventStateRemote:FireAllClients(nil)
	end)
end

-- Runs on EVERY server (including the sender's - MessagingService delivers
-- published messages back to the publisher, so there is exactly one code
-- path). Payloads are validated: a compromised topic can't inject effects.
local function handleGlobalMessage(data: any)
	if type(data) ~= "table" then
		return
	end
	if data.type == "Announce" and type(data.text) == "string" then
		print(("[AdminService] Global announcement from %s: %s"):format(tostring(data.sender), data.text))
		globalAnnouncementRemote:FireAllClients(data.text:sub(1, GLOBAL_TEXT_MAX), "announce")
	elseif data.type == "Event" and type(data.kind) == "string" then
		local event = GLOBAL_EVENTS[data.kind]
		if not event then
			return
		end
		print(("[AdminService] Global event from %s: %s"):format(tostring(data.sender), data.kind))
		if event.Apply then
			event.Apply()
		end
		if event.Info then
			setActiveGlobalEvent(event.Info)
		end
		globalAnnouncementRemote:FireAllClients(event.Text, "event")
	end
end

-- Publishes to every active server; if MessagingService is unavailable
-- (Studio without API access, outage) the message still applies to THIS
-- server so testing works, and the reply says so.
local function publishGlobal(payload: { [string]: any }): (boolean, string)
	local ok, err = pcall(function()
		MessagingService:PublishAsync(GLOBAL_TOPIC, payload)
	end)
	if ok then
		return true, "sent to every active server"
	end
	handleGlobalMessage(payload)
	warn("[AdminService] MessagingService publish failed (" .. tostring(err) .. ") - applied to this server only.")
	return true, "MessagingService unavailable - applied to THIS server only"
end

-- Broadcast text must be filtered like any user-generated string. In Studio
-- (where the filter web call fails) the raw text passes through for testing;
-- in production a filter failure blocks the send.
local function filterForBroadcast(admin: Player, text: string): (boolean, string)
	local ok, result = pcall(function()
		local filterResult = TextService:FilterStringAsync(text, admin.UserId)
		return filterResult:GetNonChatStringForBroadcastAsync()
	end)
	if ok and type(result) == "string" then
		return true, result
	end
	if RunService:IsStudio() then
		return true, text
	end
	return false, "Text filtering failed - not sent"
end

local function checkGlobalCooldown(admin: Player): (boolean, string)
	local last = lastGlobalSendAt[admin.UserId]
	local now = os.clock()
	if last and now - last < GLOBAL_COOLDOWN_SECONDS then
		return false, ("Slow down - wait %ds between global sends"):format(math.ceil(GLOBAL_COOLDOWN_SECONDS - (now - last)))
	end
	lastGlobalSendAt[admin.UserId] = now
	return true, ""
end

-- // Panel actions - each takes (admin, payload) and returns
-- // (success, result string | table). Dispatch validates admin first.

local panelActions: { [string]: (admin: Player, payload: { [string]: any }) -> (boolean, string | { any }) } = {}

local function resolveTarget(payload: { [string]: any }): Player?
	local userId = tonumber(payload.targetUserId)
	return userId and Players:GetPlayerByUserId(userId)
end

local function sanitizeAmount(value: any): number?
	local amount = tonumber(value)
	if not amount then
		return nil
	end
	return math.clamp(math.floor(amount), -1e9, 1e9)
end

-- Round controls

panelActions.StartRound = function()
	if RoundService.SkipLobbyCountdown() then
		return true, "Skipping lobby countdown"
	end
	return false, "Not in the lobby phase (status: " .. RoundService.GetStatus() .. ")"
end
panelActions.SkipCountdown = panelActions.StartRound

panelActions.EndRound = function()
	if RoundService.GetStatus() ~= "Racing" then
		return false, "No race in progress"
	end
	RoundService.EndRound(nil)
	return true, "Race ended (no winner)"
end

panelActions.RestartRound = function()
	if RoundService.GetStatus() == "Racing" then
		RoundService.EndRound(nil)
	end
	-- Skip the next lobby countdown as soon as the loop reaches it, so the
	-- next race starts immediately.
	task.spawn(function()
		for _ = 1, 100 do -- ~20s upper bound; the end-round delay is 8s
			if RoundService.GetStatus() == "Lobby" and RoundService.SkipLobbyCountdown() then
				return
			end
			task.wait(0.2)
		end
	end)
	return true, "Restarting: race ends, next one starts immediately"
end

panelActions.ForceWinner = function(admin, payload)
	if RoundService.GetStatus() ~= "Racing" then
		return false, "No race in progress"
	end
	local target = resolveTarget(payload) or admin
	RoundService.EndRound(target)
	return true, ("Winner ceremony forced for %s"):format(target.Name)
end

panelActions.ReturnLobby = function()
	if RoundService.GetStatus() == "Racing" then
		RoundService.EndRound(nil)
		return true, "Race ended - everyone returns after the end-round delay"
	end
	-- The one official lobby spawn (Workspace.Lobby.LobbySpawn) - resolved
	-- through RoundService so every lobby-return path uses the same part.
	local lobbyPart = RoundService.GetLobbySpawn()
	if not lobbyPart then
		return false, "Lobby spawn part not found"
	end
	for _, player in ipairs(Players:GetPlayers()) do
		if player.Character then
			player.Character:PivotTo(lobbyPart.CFrame + Vector3.new(0, 3, 0))
		end
	end
	return true, "Teleported everyone to the lobby"
end

-- Event controls

panelActions.GetEventStates = function()
	return true, RNGEventService.GetEventStates()
end

panelActions.ForceEvent = function(_, payload)
	if RNGEventService.ForceEvent(tostring(payload.event)) then
		return true, "Forced event: " .. tostring(payload.event)
	end
	return false, "No such event, or no race running"
end

panelActions.QueueEvent = function(_, payload)
	if RNGEventService.QueueNextEvent(tostring(payload.event)) then
		return true, "Queued as the next event: " .. tostring(payload.event)
	end
	return false, "No such event"
end

panelActions.SetEventEnabled = function(_, payload)
	local enabled = payload.enabled == true
	if RNGEventService.SetEventEnabled(tostring(payload.event), enabled) then
		return true, (if enabled then "Enabled " else "Disabled ") .. tostring(payload.event)
	end
	return false, "No such event"
end

-- Player controls

panelActions.GiveCoins = function(_, payload)
	local target, amount = resolveTarget(payload), sanitizeAmount(payload.amount)
	if not target or not amount then
		return false, "Need a target player and an amount"
	end
	PlayerDataService.AddCoins(target, amount)
	return true, ("Gave %d coins to %s"):format(amount, target.Name)
end

panelActions.SetCoins = function(_, payload)
	local target, amount = resolveTarget(payload), sanitizeAmount(payload.amount)
	if not target or not amount then
		return false, "Need a target player and an amount"
	end
	PlayerDataService.SetCoins(target, amount)
	return true, ("Set %s's coins to %d"):format(target.Name, amount)
end

panelActions.GiveAllCosmetics = function(_, payload)
	local target = resolveTarget(payload)
	local data = target and PlayerDataService.Get(target)
	if not target or not data then
		return false, "Target's data isn't loaded"
	end
	local added = 0
	for _, item in ipairs(ShopConfig.ITEMS) do
		if not table.find(data.Purchases, item.Id) then
			table.insert(data.Purchases, item.Id)
			added += 1
		end
	end
	PlayerDataService.Sync(target)
	return true, ("Gave %s %d cosmetic(s) - full catalog owned"):format(target.Name, added)
end

panelActions.ResetCosmetics = function(_, payload)
	local target = resolveTarget(payload)
	local data = target and PlayerDataService.Get(target)
	if not target or not data then
		return false, "Target's data isn't loaded"
	end
	table.clear(data.Purchases)
	data.Cosmetics.Equipped = {}
	PlayerDataService.Sync(target)
	target:LoadCharacter() -- rebuild visuals from the now-empty data
	return true, ("Cleared %s's cosmetics (owned + equipped)"):format(target.Name)
end

-- // Cosmetic management (the Admin Panel's COSMETICS tab) - grants and
-- // removals are PERMANENT: they mutate the target's Purchases like a roll
-- // drop would, sync to their client, and persist immediately via SaveNow.
-- // This is also the ONLY way Exclusive-rarity cosmetics enter the game.

local function findCosmetic(itemId: string)
	for _, item in ipairs(ShopConfig.ITEMS) do
		if item.Id == itemId then
			return item
		end
	end
	return nil
end

panelActions.GrantCosmetic = function(_, payload)
	local target = resolveTarget(payload)
	local data = target and PlayerDataService.Get(target)
	if not target or not data then
		return false, "Target's data isn't loaded"
	end
	local item = findCosmetic(tostring(payload.itemId))
	if not item then
		return false, "Unknown cosmetic: " .. tostring(payload.itemId)
	end
	if table.find(data.Purchases, item.Id) then
		return false, ("%s already owns %s"):format(target.Name, item.Name)
	end
	table.insert(data.Purchases, item.Id)
	PlayerDataService.Sync(target)
	task.spawn(PlayerDataService.SaveNow, target)
	return true, ("Granted %s (%s) to %s - saved"):format(item.Name, tostring(item.Rarity), target.Name)
end

panelActions.RemoveCosmetic = function(_, payload)
	local target = resolveTarget(payload)
	local data = target and PlayerDataService.Get(target)
	if not target or not data then
		return false, "Target's data isn't loaded"
	end
	local item = findCosmetic(tostring(payload.itemId))
	if not item then
		return false, "Unknown cosmetic: " .. tostring(payload.itemId)
	end
	local index = table.find(data.Purchases, item.Id)
	if not index then
		return false, ("%s doesn't own %s"):format(target.Name, item.Name)
	end
	table.remove(data.Purchases, index)
	-- A removed cosmetic can't stay equipped; rebuild the world visuals so
	-- the trail/aura/nameplate reflect the new state immediately.
	if data.Cosmetics.Equipped[item.Category] == item.Id then
		data.Cosmetics.Equipped[item.Category] = nil
		ShopService.RefreshCosmetics(target)
	end
	PlayerDataService.Sync(target)
	task.spawn(PlayerDataService.SaveNow, target)
	return true, ("Removed %s from %s - saved"):format(item.Name, target.Name)
end

-- Bulk grant with optional filters: category, rarity, or both. Grants
-- Exclusive-rarity items when asked for them (rarity = "Exclusive"), but
-- deliberately skips ExclusiveToPass items - those belong to their gamepass
-- (grant them individually if a test account really needs one).
panelActions.GrantCosmeticSet = function(_, payload)
	local target = resolveTarget(payload)
	local data = target and PlayerDataService.Get(target)
	if not target or not data then
		return false, "Target's data isn't loaded"
	end
	local category = if type(payload.category) == "string" and #payload.category > 0 then payload.category else nil
	local rarity = if type(payload.rarity) == "string" and #payload.rarity > 0 then payload.rarity else nil
	if rarity and not RarityConfig.INFO[rarity] then
		return false, "Unknown rarity: " .. rarity
	end
	if not category and not rarity then
		return false, "Pick a category and/or a rarity first"
	end

	local added = 0
	for _, item in ipairs(ShopConfig.ITEMS) do
		if
			not item.ExclusiveToPass
			and (not category or item.Category == category)
			and (not rarity or item.Rarity == rarity)
			and not table.find(data.Purchases, item.Id)
		then
			table.insert(data.Purchases, item.Id)
			added += 1
		end
	end
	if added == 0 then
		return false, ("%s already owns everything matching that filter"):format(target.Name)
	end
	PlayerDataService.Sync(target)
	task.spawn(PlayerDataService.SaveNow, target)
	return true, ("Granted %d cosmetic(s) [%s%s] to %s - saved"):format(
		added,
		category or "any category",
		if rarity then ", " .. rarity else "",
		target.Name
	)
end

panelActions.GiveGamepassEffects = function(_, payload)
	local target = resolveTarget(payload)
	if not target then
		return false, "Need a target player"
	end
	local enabled = payload.enabled == true
	GamepassService.SetTestOverride(target, enabled)
	return true, ("%s gamepass testing override for %s"):format(if enabled then "Enabled" else "Disabled", target.Name)
end

panelActions.Heal = function(_, payload)
	local target = resolveTarget(payload)
	local humanoid = target and target.Character and target.Character:FindFirstChildOfClass("Humanoid")
	if not target or not humanoid then
		return false, "Target has no character"
	end
	humanoid.Health = humanoid.MaxHealth
	return true, ("Healed %s"):format(target.Name)
end

panelActions.Teleport = function(admin, payload)
	local target = resolveTarget(payload)
	if not target or not target.Character or not admin.Character then
		return false, "Both players need characters"
	end
	admin.Character:PivotTo(target.Character:GetPivot() * CFrame.new(2, 0, 2))
	return true, ("Teleported you to %s"):format(target.Name)
end

panelActions.Bring = function(admin, payload)
	local target = resolveTarget(payload)
	if not target or not target.Character or not admin.Character then
		return false, "Both players need characters"
	end
	-- An admin-frozen target stays frozen; unanchor just long enough to move.
	local root = target.Character:FindFirstChild("HumanoidRootPart")
	local wasAnchored = root and root:IsA("BasePart") and root.Anchored
	if wasAnchored then
		(root :: BasePart).Anchored = false
	end
	target.Character:PivotTo(admin.Character:GetPivot() * CFrame.new(2, 0, 2))
	if wasAnchored then
		(root :: BasePart).Anchored = true
	end
	return true, ("Brought %s to you"):format(target.Name)
end

panelActions.Freeze = function(_, payload)
	local target = resolveTarget(payload)
	if not target then
		return false, "Need a target player"
	end
	setFrozen(target, true)
	return true, ("Froze %s"):format(target.Name)
end

panelActions.Unfreeze = function(_, payload)
	local target = resolveTarget(payload)
	if not target then
		return false, "Need a target player"
	end
	setFrozen(target, false)
	return true, ("Unfroze %s"):format(target.Name)
end

-- Testing (acts on the admin themself)

panelActions.GodMode = function(admin, payload)
	godMode[admin] = if payload.enabled == true then true else nil
	applyGodMode(admin)
	return true, (if godMode[admin] then "God mode ON" else "God mode OFF")
end

panelActions.InfiniteCoins = function(admin)
	PlayerDataService.SetCoins(admin, 999999999)
	return true, "Coins set to 999,999,999 (testing)"
end

panelActions.ResetMyData = function(admin)
	PlayerDataService.ResetData(admin)
	admin:LoadCharacter()
	return true, "Your saved data was reset"
end

panelActions.ReloadMyData = function(admin)
	PlayerDataService.ReloadData(admin)
	return true, "Data re-fetched from the DataStore (unsaved session changes discarded)"
end

panelActions.RefreshInventory = function(admin)
	PlayerDataService.Sync(admin)
	return true, "Data re-synced to your client"
end

panelActions.ResetDailyReward = function(admin)
	local data = PlayerDataService.Get(admin)
	if not data or type(data.DailyReward) ~= "table" then
		return false, "Data isn't loaded"
	end
	data.DailyReward.LastClaimAt = 0
	PlayerDataService.Sync(admin)
	return true, "Daily reward is claimable again"
end

-- Global controls

panelActions.GlobalAnnounce = function(admin, payload)
	local text = tostring(payload.text or ""):gsub("^%s+", ""):gsub("%s+$", "")
	if #text == 0 then
		return false, "Announcement text is empty"
	end
	if #text > GLOBAL_TEXT_MAX then
		return false, ("Announcement too long (max %d characters)"):format(GLOBAL_TEXT_MAX)
	end
	local cooldownOk, cooldownMessage = checkGlobalCooldown(admin)
	if not cooldownOk then
		return false, cooldownMessage
	end
	local filterOk, filtered = filterForBroadcast(admin, text)
	if not filterOk then
		return false, filtered
	end
	return publishGlobal({ type = "Announce", text = filtered, sender = admin.Name })
end

panelActions.GlobalEvent = function(admin, payload)
	local kind = tostring(payload.kind or "")
	if not GLOBAL_EVENTS[kind] then
		return false, "Unknown global event kind"
	end
	local cooldownOk, cooldownMessage = checkGlobalCooldown(admin)
	if not cooldownOk then
		return false, cooldownMessage
	end
	return publishGlobal({ type = "Event", kind = kind, sender = admin.Name })
end

-- // Panel dispatch

local function onAdminCommand(player: Player, action: any, payload: any): (boolean, string | { any })
	if not isAdmin(player.UserId) then
		return false, "Unauthorized"
	end
	if type(action) ~= "string" then
		return false, "Bad request"
	end
	local handler = panelActions[action]
	if not handler then
		return false, "Unknown action: " .. action
	end

	local ok, success, result = pcall(handler, player, if type(payload) == "table" then payload else {})
	if not ok then
		warn(("[AdminService][Panel] %s (%d) %s ERRORED: %s"):format(player.Name, player.UserId, action, tostring(success)))
		return false, "Action errored - see server log"
	end
	-- Audit log: who did what, and what happened. GetEventStates is the one
	-- read-only poll - logging it would drown the log.
	if action ~= "GetEventStates" then
		print(("[AdminService][Panel] %s (%d): %s -> %s"):format(
			player.Name,
			player.UserId,
			action,
			if type(result) == "string" then result else "<table>"
		))
	end
	return success, result
end

-- // Lifecycle

function AdminService.Init()
	-- Legacy chat path (no-op under TextChatService, where Chatted never fires).
	local function watchChat(player: Player)
		player.Chatted:Connect(function(message)
			onMessage(player.UserId, message)
		end)
	end
	Players.PlayerAdded:Connect(watchChat)
	for _, player in ipairs(Players:GetPlayers()) do
		watchChat(player)
	end

	-- TextChatService path: one TextChatCommand per command name.
	for name in pairs(commands) do
		local chatCommand = Instance.new("TextChatCommand")
		chatCommand.Name = "Admin_" .. name
		chatCommand.PrimaryAlias = ":" .. name
		chatCommand.Triggered:Connect(function(textSource: TextSource, unfilteredText: string)
			onMessage(textSource.UserId, unfilteredText)
		end)
		chatCommand.Parent = TextChatService
	end

	-- // Admin panel remotes

	-- AdminCheck only gates whether the client BUILDS the panel UI - it
	-- reveals nothing and grants nothing; AdminCommand re-verifies on every
	-- single action.
	Remotes.GetFunction("AdminCheck").OnServerInvoke = function(player)
		return isAdmin(player.UserId)
	end
	Remotes.GetFunction("AdminCommand").OnServerInvoke = onAdminCommand

	-- God mode must survive respawns while toggled on; both testing tables
	-- clear on leave.
	local function watchAdminState(player: Player)
		player.CharacterAdded:Connect(function()
			if godMode[player] then
				task.defer(applyGodMode, player)
			end
		end)
	end
	Players.PlayerAdded:Connect(watchAdminState)
	for _, player in ipairs(Players:GetPlayers()) do
		watchAdminState(player)
	end
	Players.PlayerRemoving:Connect(function(player)
		godMode[player] = nil
		frozenByAdmin[player] = nil
	end)

	-- // Cross-server global channel

	-- Studio without API access can't subscribe; the publish path already
	-- degrades to local-only, so just warn.
	local subscribed, subscribeError = pcall(function()
		MessagingService:SubscribeAsync(GLOBAL_TOPIC, function(message)
			handleGlobalMessage(message.Data)
		end)
	end)
	if not subscribed then
		warn("[AdminService] MessagingService subscribe failed (" .. tostring(subscribeError) .. ") - global sends will apply to this server only.")
	end

	-- Late loaders/joiners: the global-event info panel broadcasts on
	-- transitions, so answer the ClientReady handshake with the current
	-- state (remaining duration already adjusted by the snapshot).
	Remotes.Get("ClientReady").OnServerEvent:Connect(function(player)
		local state = snapshotGlobalEventState()
		if state then
			globalEventStateRemote:FireClient(player, state)
		end
	end)
end

function AdminService.Start() end

return AdminService
