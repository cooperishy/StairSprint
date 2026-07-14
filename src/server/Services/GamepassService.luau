--[[
	GamepassService

	Checks gamepass ownership via MarketplaceService (cached per player,
	re-checked every OWNERSHIP_CACHE_SECONDS) and applies each pass's effect:

	- Speed Coil / Jump Coil: a classic coil TOOL handed out for the duration
	  of every race (granted at race start and on mid-race respawns, removed
	  when the race ends). Like the classic Roblox gear, the boost applies
	  ONLY while the coil is held - through MovementService, so nothing ever
	  permanently modifies WalkSpeed/JumpPower and the boost composes with
	  events/boosts. Grants are dedupe-guarded, so resetting can't stack
	  coils, and CanBeDropped = false so they can't be handed around.
	- VIP: +ExtraWinCoins on every win, a set of exclusive gold cosmetics
	  granted permanently into the player's inventory the moment ownership
	  is known, and a gold sparkle when they join the lobby.
	- Double Coins: doubles the win coin reward.
	- SpecialEffects ("Rainbow Cosmetic Pack"): grants the exclusive Rainbow
	  cosmetics. Nothing is force-equipped - they're normal Inventory
	  cosmetics the player equips/unequips like anything else.

	Pass-exclusive cosmetics are declared in ShopConfig via
	ExclusiveToPass = "<pass Id>"; grantPassCosmetics() grants every owned
	pass's set idempotently (join, data load, periodic re-check, mid-session
	purchase), which also auto-migrates players who owned a pass before its
	rewards changed.

	Requires MovementService, RoundService, and PlayerDataService; none of
	them require this back.

	NOTE: passes are identified in code by their string Id ("SpeedCoil");
	GamepassConfig.GamepassId holds the numeric Creator Hub id used for
	prompting/ownership. Init() validates the config and warns about
	placeholder or misplaced ids - see that file's field guide.
]]

local Players = game:GetService("Players")
local MarketplaceService = game:GetService("MarketplaceService")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local GamepassConfig = require(Shared:WaitForChild("Config"):WaitForChild("GamepassConfig"))
local PlayerDataConfig = require(Shared:WaitForChild("Config"):WaitForChild("PlayerDataConfig"))
local ShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("ShopConfig"))

local MovementService = require(script.Parent:WaitForChild("MovementService"))
local RoundService = require(script.Parent:WaitForChild("RoundService"))
local PlayerDataService = require(script.Parent:WaitForChild("PlayerDataService"))

local GamepassService = {}

local ownership: { [Player]: { [string]: boolean } } = {}
local joinSparkleDone: { [Player]: boolean } = {}

-- Admin-panel testing override: makes Owns() report true for every pass for
-- this player, session-only (cleared on leave). NOTE: while active,
-- grantPassCosmetics will insert the pass-exclusive cosmetics into the
-- player's PERSISTED Purchases - acceptable for developer testing accounts.
local testOverride: { [Player]: boolean } = {}

local function findPass(id: string)
	for _, pass in ipairs(GamepassConfig.PASSES) do
		if pass.Id == id then
			return pass
		end
	end
	return nil
end

local function checkOwnership(player: Player)
	local owned = {}
	for _, pass in ipairs(GamepassConfig.PASSES) do
		local ok, result = pcall(function()
			return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.GamepassId)
		end)
		owned[pass.Id] = ok and result or false
	end
	ownership[player] = owned
end

function GamepassService.Owns(player: Player, passId: string): boolean
	if testOverride[player] then
		return true
	end
	local owned = ownership[player]
	return owned ~= nil and owned[passId] == true
end

-- // Coil tools
--
-- Race-scoped Tools, built in code so there's no runtime asset loading to
-- fail. Classic coil behavior: the boost applies only while the tool is
-- equipped (held). The boost goes through MovementService under a dedicated
-- key, so it stacks correctly with everything else and is force-cleared at
-- race end even if an unequip signal is missed.

local COIL_ORDER = { "SpeedCoil", "JumpCoil" }

local COIL_DEFS = {
	SpeedCoil = {
		-- Player-facing name is "Speed Stick" (rebranded); the pass Id and
		-- MovementService key stay "SpeedCoil*" - ids are load-bearing.
		ToolName = "Speed Stick",
		ToolTip = "Hold to run faster!",
		Color = Color3.fromRGB(255, 89, 89),
		MovementKey = "SpeedCoilTool",
		Apply = function(player: Player, pass)
			MovementService.SetSpeedBonus(player, "SpeedCoilTool", pass.WalkSpeedBonus)
		end,
		Clear = function(player: Player)
			MovementService.SetSpeedBonus(player, "SpeedCoilTool", nil)
		end,
	},
	JumpCoil = {
		ToolName = "Jump Stick",
		ToolTip = "Hold to jump higher!",
		Color = Color3.fromRGB(126, 229, 96),
		MovementKey = "JumpCoilTool",
		Apply = function(player: Player, pass)
			MovementService.SetJumpBonus(player, "JumpCoilTool", pass.JumpPowerBonus)
		end,
		Clear = function(player: Player)
			MovementService.SetJumpBonus(player, "JumpCoilTool", nil)
		end,
	},
}

local function buildCoilTool(player: Player, passId: string): Tool
	local def = COIL_DEFS[passId]
	local pass = findPass(passId)

	local tool = Instance.new("Tool")
	tool.Name = def.ToolName
	tool.ToolTip = def.ToolTip
	tool.CanBeDropped = false -- no dropping/trading/duplication shenanigans
	tool.Grip = CFrame.Angles(0, 0, math.rad(90)) -- stand the coil upright in hand

	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Shape = Enum.PartType.Cylinder
	handle.Size = Vector3.new(2.6, 0.7, 0.7)
	handle.Color = def.Color
	handle.Material = Enum.Material.Neon
	handle.CanCollide = false
	handle.Parent = tool

	local glow = Instance.new("PointLight")
	glow.Color = def.Color
	glow.Brightness = 1
	glow.Range = 6
	glow.Parent = handle

	tool.Equipped:Connect(function()
		def.Apply(player, pass)
	end)
	tool.Unequipped:Connect(function()
		def.Clear(player)
	end)
	-- Destroy() while equipped doesn't reliably fire Unequipped.
	tool.Destroying:Connect(function()
		def.Clear(player)
	end)

	return tool
end

local function giveCoil(player: Player, passId: string)
	if not GamepassService.Owns(player, passId) then
		return
	end
	local def = COIL_DEFS[passId]
	local backpack = player:FindFirstChildOfClass("Backpack")
	local character = player.Character
	-- Dedupe guard: one coil per pass, ever - respawn/reset re-grants go
	-- through here and bail if the tool already exists anywhere.
	if (backpack and backpack:FindFirstChild(def.ToolName)) or (character and character:FindFirstChild(def.ToolName)) then
		return
	end
	if not backpack then
		return
	end
	buildCoilTool(player, passId).Parent = backpack
end

local function giveOwnedCoils(player: Player)
	for _, passId in ipairs(COIL_ORDER) do
		giveCoil(player, passId)
	end
end

local function removeCoils(player: Player)
	for _, passId in ipairs(COIL_ORDER) do
		local def = COIL_DEFS[passId]
		local backpack = player:FindFirstChildOfClass("Backpack")
		local held = player.Character and player.Character:FindFirstChild(def.ToolName)
		local stored = backpack and backpack:FindFirstChild(def.ToolName)
		if held then
			held:Destroy()
		end
		if stored then
			stored:Destroy()
		end
		def.Clear(player) -- belt & braces: never let a boost outlive its tool
	end
end

local function onRaceStarted()
	for _, player in ipairs(RoundService.GetActivePlayers()) do
		giveOwnedCoils(player)
	end
end

local function onRaceFinished()
	for _, player in ipairs(Players:GetPlayers()) do
		removeCoils(player)
	end
	-- Covers players who left mid-race with a boost key still set.
	MovementService.ClearKeyForAllPlayers(COIL_DEFS.SpeedCoil.MovementKey)
	MovementService.ClearKeyForAllPlayers(COIL_DEFS.JumpCoil.MovementKey)
end

-- // Pass-exclusive cosmetics (VIP gold set, Rainbow Cosmetic Pack)

-- Grants every ShopConfig item whose ExclusiveToPass names a pass the
-- player owns, permanently into their inventory. Idempotent - called
-- whenever ownership or data becomes known (join, data load, periodic
-- re-check, mid-session purchase); items persist in data.Purchases like any
-- bought cosmetic and equip through the normal Inventory flow. Because it
-- diffs against Purchases every time, players who bought a pass BEFORE its
-- reward set changed (e.g. Special Effects becoming the Rainbow Cosmetic
-- Pack) are migrated automatically on their next ownership check.
local function grantPassCosmetics(player: Player)
	local data = PlayerDataService.Get(player)
	if not data then
		return -- DataLoaded hook below retries once the data exists
	end

	local grantedCount = 0
	for _, item in ipairs(ShopConfig.ITEMS) do
		local passId = item.ExclusiveToPass
		if passId and GamepassService.Owns(player, passId) and not table.find(data.Purchases, item.Id) then
			table.insert(data.Purchases, item.Id)
			grantedCount += 1
		end
	end
	if grantedCount > 0 then
		PlayerDataService.Sync(player)
		print(("[GamepassService] Granted %d pass-exclusive cosmetic(s) to %s"):format(grantedCount, player.Name))
	end
end

-- One-time gold sparkle when a VIP joins the lobby.
local function playVipJoinSparkle(player: Player)
	if joinSparkleDone[player] or not GamepassService.Owns(player, "VIP") then
		return
	end
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end
	joinSparkleDone[player] = true

	local attachment = Instance.new("Attachment")
	attachment.Name = "VipJoinSparkle"
	attachment.Parent = root

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = ColorSequence.new(Color3.fromRGB(255, 215, 0))
	emitter.LightEmission = 1
	emitter.Size = NumberSequence.new(0.8, 0)
	emitter.Lifetime = NumberRange.new(0.6, 1)
	emitter.Speed = NumberRange.new(6, 12)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Enabled = false
	emitter.Parent = attachment

	emitter:Emit(30)
	Debris:AddItem(attachment, 2)
end

-- Admin-panel hook: toggle the every-pass testing override for a player and
-- immediately apply/refresh what it implies (cosmetic grants; coils if a
-- race is running). Disabling stops future Owns() checks from passing -
-- already-granted cosmetics stay, race-scoped coils vanish at race end.
function GamepassService.SetTestOverride(player: Player, enabled: boolean)
	testOverride[player] = if enabled then true else nil
	if enabled then
		grantPassCosmetics(player)
		if RoundService.GetStatus() == "Racing" and table.find(RoundService.GetActivePlayers(), player) then
			giveOwnedCoils(player)
		end
	end
end

-- // Coin passes

local function onRaceEnded(winner: Player?)
	if not winner then
		return
	end

	if GamepassService.Owns(winner, "VIP") then
		PlayerDataService.AddCoins(winner, findPass("VIP").ExtraWinCoins)
	end

	if GamepassService.Owns(winner, "DoubleCoins") then
		local bonus = findPass("DoubleCoins").CoinMultiplierBonus
		PlayerDataService.AddCoins(winner, math.floor(PlayerDataConfig.WIN_COIN_REWARD * bonus))
	end
end

-- (The old always-on "Special Effects" purple aura is gone by design: the
-- pass now grants the Rainbow cosmetics above, and nothing auto-equips.)

-- // Lifecycle

function GamepassService.Init()
	-- Config sanity check: surface placeholder ids in the server output
	-- instead of leaving buttons silently in "coming soon" mode - and call
	-- out the classic paste-into-the-wrong-field mistake by name (a numeric
	-- string in Id alongside a GamepassId of 0 means the real id landed in
	-- the wrong column - and also breaks effect lookups, which find passes
	-- by their string Id).
	local placeholders = {}
	for _, pass in ipairs(GamepassConfig.PASSES) do
		if not pass.GamepassId or pass.GamepassId <= 0 then
			if tonumber(pass.Id) then
				warn(("[GamepassService] '%s' has a numeric Id but GamepassId = 0 - the real id was pasted into the Id field; it belongs in GamepassId (GamepassConfig)."):format(tostring(pass.Id)))
			else
				table.insert(placeholders, tostring(pass.Id))
			end
		end
	end
	if #placeholders > 0 then
		warn("[GamepassService] GamepassId still 0 (buttons show 'coming soon') for: " .. table.concat(placeholders, ", "))
	end

	local function watchPlayer(player: Player)
		-- checkOwnership yields on MarketplaceService web calls; spawned so a
		-- slow response never stalls the PlayerAdded pipeline. Effects apply
		-- after the check resolves (an already-spawned character would
		-- otherwise race the ownership result and miss them).
		task.spawn(function()
			checkOwnership(player)
			grantPassCosmetics(player)
			playVipJoinSparkle(player)
		end)
		player.CharacterAdded:Connect(function()
			-- Mid-race respawn: RoundService puts the racer back at the start;
			-- their coils respawn with them. Deferred one frame so the fresh
			-- Backpack exists before the dedupe check runs against it.
			task.defer(function()
				if RoundService.GetStatus() == "Racing" and table.find(RoundService.GetActivePlayers(), player) then
					giveOwnedCoils(player)
				end
			end)
		end)
	end

	Players.PlayerAdded:Connect(watchPlayer)
	-- Players who joined before this Service initialized (always the case in
	-- Play Solo) were previously never checked at all: no coil effects, no
	-- aura, and no respawn watcher until the periodic re-check.
	for _, player in ipairs(Players:GetPlayers()) do
		watchPlayer(player)
	end

	Players.PlayerRemoving:Connect(function(player)
		ownership[player] = nil
		joinSparkleDone[player] = nil
		testOverride[player] = nil
	end)

	-- A player whose data loads after their ownership check still gets
	-- their pass cosmetics (grantPassCosmetics bails without data).
	PlayerDataService.DataLoaded.Event:Connect(function(player)
		grantPassCosmetics(player)
	end)

	RoundService.RaceStarted.Event:Connect(onRaceStarted)
	RoundService.RaceEnded.Event:Connect(function(winner: Player?)
		onRaceFinished()
		onRaceEnded(winner)
	end)

	-- A gamepass bought DURING a session must take effect immediately -
	-- without this, the ownership cache wouldn't notice the purchase until
	-- the next periodic re-check (up to OWNERSHIP_CACHE_SECONDS) or a
	-- rejoin. Refresh the buyer's ownership, re-apply effects, and if
	-- they're mid-race, hand over their coils on the spot.
	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player: Player, _gamepassId: number, wasPurchased: boolean)
		if not wasPurchased then
			return
		end
		task.spawn(function()
			checkOwnership(player)
			grantPassCosmetics(player)
			if RoundService.GetStatus() == "Racing" and table.find(RoundService.GetActivePlayers(), player) then
				giveOwnedCoils(player)
			end
		end)
	end)
end

function GamepassService.Start()
	task.spawn(function()
		while true do
			task.wait(GamepassConfig.OWNERSHIP_CACHE_SECONDS)
			for _, player in ipairs(Players:GetPlayers()) do
				checkOwnership(player)
				-- A pass bought outside the in-game prompt (e.g. website)
				-- surfaces here - grant its cosmetics too, not just detect it.
				grantPassCosmetics(player)
			end
		end
	end)
end

return GamepassService
