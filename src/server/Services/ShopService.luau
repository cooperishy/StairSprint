--[[
	ShopService

	The cosmetics backend. Catalog-wide direct purchasing is GONE (cosmetics
	drop from Lucky Rolls - LuckyRollService - or come from gamepasses/admin
	grants). The one narrow exception is the PurchaseWithCoins remote below:
	items that explicitly declare a CoinPrice in ShopConfig (currently just
	the Basic Slap Hand troll item) can be bought directly with coins.
	Beyond that, this service owns the two things that remain per-cosmetic:

	1. Equipping, over the ShopEquip RemoteFunction (a toggle: equipping the
	   already-equipped item unequips it; one item per Category). Mutates the
	   same cached table PlayerDataService owns, so the next autosave/leave
	   save picks it up.

	2. Every cosmetic category's VISUAL:
	     Trail         - trail behind the character
	     Aura          - ambient particles around the character
	     JumpEffect    - burst under the character on Humanoid state Jumping
	     RespawnEffect - burst around the character on every (re)spawn
	     VictoryEffect - particle burst at the finish line for the winner
	     Title / NameColor - custom overhead name tag
	   Visuals are (re)built by applyAllCosmetics on CharacterAdded, on
	   DataLoaded (a join's character can exist before its data), and after
	   every equip/unequip.

	Items are handcrafted through the ShopConfig VISUAL VOCABULARY (see that
	file's header): multi-stop Colors, layered trail cores, tapered widths,
	PointLights, extra emitter layers, twinkle overlays, and gradient
	nameplate text. Everything here interprets those fields with safe
	defaults, so a bare `Color` item still renders like it always did.

	Requires RoundService, StaircaseService, and PlayerDataService; none of
	them require ShopService back.
]]

local Players = game:GetService("Players")
local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local ShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("ShopConfig"))
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local RoundService = require(script.Parent:WaitForChild("RoundService"))
local StaircaseService = require(script.Parent:WaitForChild("StaircaseService"))
local PlayerDataService = require(script.Parent:WaitForChild("PlayerDataService"))

local ShopService = {}

local equipFunction = Remotes.GetFunction("ShopEquip")

local function findItem(itemId: string)
	for _, item in ipairs(ShopConfig.ITEMS) do
		if item.Id == itemId then
			return item
		end
	end
	return nil
end

local function isOwned(data: { [string]: any }, itemId: string): boolean
	return table.find(data.Purchases, itemId) ~= nil
end

-- Rainbow cosmetics (the Rainbow Cosmetic Pack): one shared spectrum.
-- Trails sweep it along their length; particle effects cycle through it over
-- each particle's lifetime; the nameplate uses it as a text UIGradient.
local RAINBOW_SEQUENCE = ColorSequence.new({
	ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 70, 70)),
	ColorSequenceKeypoint.new(0.2, Color3.fromRGB(255, 170, 40)),
	ColorSequenceKeypoint.new(0.4, Color3.fromRGB(255, 240, 70)),
	ColorSequenceKeypoint.new(0.6, Color3.fromRGB(70, 230, 100)),
	ColorSequenceKeypoint.new(0.8, Color3.fromRGB(70, 160, 255)),
	ColorSequenceKeypoint.new(1, Color3.fromRGB(190, 90, 255)),
})

local function colorsToSequence(colors: { Color3 }): ColorSequence
	if #colors == 1 then
		return ColorSequence.new(colors[1])
	end
	local keypoints = {}
	for i, color in ipairs(colors) do
		table.insert(keypoints, ColorSequenceKeypoint.new((i - 1) / (#colors - 1), color))
	end
	return ColorSequence.new(keypoints)
end

-- Every cosmetic visual takes its color through here: Rainbow beats a
-- multi-stop Colors array beats a single Color - so every tier of item
-- works in every category with zero per-effect code.
local function itemColorSequence(item: any): ColorSequence
	if item and item.Rainbow then
		return RAINBOW_SEQUENCE
	end
	if item and item.Colors and #item.Colors > 0 then
		return colorsToSequence(item.Colors)
	end
	return ColorSequence.new((item and item.Color) or Color3.new(1, 1, 1))
end

-- Visual tables write ranges as {min, max} arrays (configs stay plain data).
local function toRange(value: any, defaultMin: number, defaultMax: number): NumberRange
	if type(value) == "table" and type(value[1]) == "number" then
		return NumberRange.new(value[1], value[2] or value[1])
	end
	return NumberRange.new(defaultMin, defaultMax)
end

-- PointLight from a Visual.Light table ({ Color, Brightness, Range }).
local function buildLight(parent: Instance, name: string, def: { [string]: any })
	local light = Instance.new("PointLight")
	light.Name = name
	light.Color = def.Color or Color3.new(1, 1, 1)
	light.Brightness = def.Brightness or 1
	light.Range = def.Range or 8
	light.Shadows = false
	light.Parent = parent
	return light
end

-- // Visual application

-- Attachments have to be direct children of the BasePart they track, so a
-- Trail's instances (Trail + 2 Attachments, plus the optional core layer's
-- three more and the optional light) can't share one holder Folder - each is
-- cleaned up by name instead.
local TRAIL_NAMES = {
	"EquippedTrail",
	"EquippedTrailAttachment0",
	"EquippedTrailAttachment1",
	"EquippedTrailCore",
	"EquippedTrailCoreAttachment0",
	"EquippedTrailCoreAttachment1",
	"EquippedTrailLight",
}

local function clearTrail(root: BasePart)
	for _, name in ipairs(TRAIL_NAMES) do
		local existing = root:FindFirstChild(name)
		if existing then
			existing:Destroy()
		end
	end
end

local function buildTrailLayer(root: BasePart, name: string, halfHeight: number): (Trail, Attachment, Attachment)
	local a0 = Instance.new("Attachment")
	a0.Name = name .. "Attachment0"
	a0.Position = Vector3.new(0, halfHeight, 0)
	a0.Parent = root

	local a1 = Instance.new("Attachment")
	a1.Name = name .. "Attachment1"
	a1.Position = Vector3.new(0, -halfHeight, 0)
	a1.Parent = root

	local trail = Instance.new("Trail")
	trail.Name = name
	trail.Attachment0 = a0
	trail.Attachment1 = a1
	trail.Parent = root
	return trail, a0, a1
end

local function applyTrail(player: Player, character: Model)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end

	clearTrail(root)

	local data = PlayerDataService.Get(player)
	local trailId = data and data.Cosmetics.Equipped.Trail
	local item = trailId and findItem(trailId)
	if not item then
		return
	end

	local visual = item.Visual or {}

	local trail = buildTrailLayer(root, "EquippedTrail", 1)
	trail.Color = itemColorSequence(item)
	trail.Lifetime = visual.Lifetime or 1
	trail.LightEmission = visual.LightEmission or 0.5
	if visual.Taper then
		trail.WidthScale = NumberSequence.new(1, 0)
	end

	-- Bright inner core: a second, thinner trail in a hot solid color -
	-- what makes Epic+ trails read as layered instead of tinted.
	if visual.Core then
		local core = buildTrailLayer(root, "EquippedTrailCore", 0.45)
		core.Color = ColorSequence.new(visual.Core)
		core.Lifetime = (visual.Lifetime or 1) * 0.65
		core.LightEmission = 1
		core.Transparency = NumberSequence.new(0.15, 1)
		if visual.Taper then
			core.WidthScale = NumberSequence.new(1, 0)
		end
	end

	-- Legendary/Mythic trails cast real light on the world around the runner.
	if visual.Light then
		buildLight(root, "EquippedTrailLight", visual.Light)
	end
end

-- // Rainbow Round trail (the admin panel's global RAINBOW ROUND event)
--
-- A free rainbow trail every player wears while the event is active.
-- Deliberately separate instance names from TRAIL_NAMES so it never fights
-- the player's own equipped Trail cosmetic - both can render at once, and
-- clearing one never clears the other.

local RAINBOW_ROUND_TRAIL_NAMES = {
	"RainbowRoundTrail",
	"RainbowRoundTrailAttachment0",
	"RainbowRoundTrailAttachment1",
}

local globalRainbowTrails = false

local function applyRainbowRoundTrail(character: Model)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end

	for _, name in ipairs(RAINBOW_ROUND_TRAIL_NAMES) do
		local existing = root:FindFirstChild(name)
		if existing then
			existing:Destroy()
		end
	end

	if not globalRainbowTrails then
		return
	end

	local trail = buildTrailLayer(root, "RainbowRoundTrail", 1)
	trail.Color = RAINBOW_SEQUENCE
	trail.Lifetime = 0.8
	trail.LightEmission = 0.8
end

-- AdminService flips this on/off with the Rainbow Round global event.
-- Respawns while active are covered by applyAllCosmetics (the same plumbing
-- that reapplies equipped cosmetics on every character).
function ShopService.SetGlobalRainbowTrails(enabled: boolean)
	globalRainbowTrails = enabled
	for _, player in ipairs(Players:GetPlayers()) do
		if player.Character then
			applyRainbowRoundTrail(player.Character)
		end
	end
end

local AURA_NAME = "EquippedAura"
local NAME_TAG_NAME = "EquippedNameTag"

local function equippedItem(player: Player, category: string)
	local data = PlayerDataService.Get(player)
	local itemId = data and data.Cosmetics.Equipped[category]
	return itemId and findItem(itemId)
end

-- One ambient emitter with the aura vocabulary's fields; layered emitters
-- (Visual.Extra) and the Twinkle overlay run through the same builder.
local function buildAuraEmitter(parent: Instance, colorSequence: ColorSequence, visual: { [string]: any }): ParticleEmitter
	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = colorSequence
	emitter.LightEmission = visual.LightEmission or 0.7
	emitter.Size = NumberSequence.new(visual.Size or 0.5, visual.SizeEnd or 0)
	emitter.Lifetime = toRange(visual.Lifetime, 1, 1.6)
	emitter.Rate = visual.Rate or 10
	emitter.Speed = toRange(visual.Speed, 1.5, 3)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Acceleration = Vector3.new(0, if visual.Rise ~= nil then visual.Rise else 3, 0)
	emitter.Parent = parent
	return emitter
end

local function applyAura(player: Player, character: Model)
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return
	end

	local existing = root:FindFirstChild(AURA_NAME)
	if existing then
		existing:Destroy()
	end

	local item = equippedItem(player, "Aura")
	if not item then
		return
	end

	local visual = item.Visual or {}

	local attachment = Instance.new("Attachment")
	attachment.Name = AURA_NAME
	attachment.Parent = root

	buildAuraEmitter(attachment, itemColorSequence(item), visual)

	-- White star-sparkle overlay (or a custom Color3) - the "premium dust"
	-- layer on high-rarity auras.
	if visual.Twinkle then
		local twinkleColor = if typeof(visual.Twinkle) == "Color3" then visual.Twinkle else Color3.new(1, 1, 1)
		buildAuraEmitter(attachment, ColorSequence.new(twinkleColor), {
			Size = 0.15,
			Rate = 8,
			Speed = { 0.5, 1.5 },
			Lifetime = { 0.6, 1.2 },
			LightEmission = 1,
			Rise = 1,
		})
	end

	-- Additional handcrafted layers (sparks over magma, stars over galaxy...).
	for _, layer in ipairs(visual.Extra or {}) do
		local layerColors = if layer.Colors then colorsToSequence(layer.Colors) else itemColorSequence(item)
		buildAuraEmitter(attachment, layerColors, layer)
	end

	if visual.Light then
		buildLight(attachment, "AuraLight", visual.Light)
	end
end

-- Custom overhead nameplate: EVERY character always gets one showing the
-- player's username (Roblox's default name display is always hidden so the
-- two never stack, and every player's tag looks consistent). Cosmetics only
-- ENHANCE it: an equipped NameColor tints (or gradients) the username, an
-- equipped Title adds a second line under it - neither is required for the
-- plate to exist.
--
-- The plate is deliberately parented to HumanoidRootPart, NOT Head: on join
-- the character spawns as a stock rig and Roblox applies the player's avatar
-- appearance moments later, REPLACING body parts - including the Head, which
-- destroyed a head-parented plate right after it was built ("no username on
-- join, but re-equipping a Title brings it back" - the rebuild landed on the
-- final Head). HumanoidRootPart is never swapped by appearance loading.
local function applyNameTag(player: Player, character: Model)
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not root or not humanoid then
		return
	end

	local existing = root:FindFirstChild(NAME_TAG_NAME)
	if existing then
		existing:Destroy()
	end
	-- Also clear a plate a previous version may have left on the Head.
	local head = character:FindFirstChild("Head")
	local stale = head and head:FindFirstChild(NAME_TAG_NAME)
	if stale then
		stale:Destroy()
	end

	local titleItem = equippedItem(player, "Title")
	local colorItem = equippedItem(player, "NameColor")
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None

	local billboard = Instance.new("BillboardGui")
	billboard.Name = NAME_TAG_NAME
	billboard.Size = UDim2.new(0, 200, 0, 46)
	billboard.StudsOffset = Vector3.new(0, 3.4, 0) -- root-relative: same spot above the head as the old head-relative 1.9
	billboard.MaxDistance = 80
	billboard.LightInfluence = 0 -- names stay readable through Darkness/fog events
	billboard.Parent = root

	local nameLabel = Instance.new("TextLabel")
	nameLabel.Size = UDim2.new(1, 0, 0, 24)
	nameLabel.BackgroundTransparency = 1
	nameLabel.Font = Enum.Font.GothamBold
	nameLabel.TextSize = 18
	nameLabel.TextStrokeColor3 = Color3.fromRGB(16, 16, 22)
	nameLabel.TextStrokeTransparency = 0.2
	nameLabel.Text = player.Name
	-- A TextLabel's color is a single Color3, but a UIGradient multiplies it -
	-- so gradient/rainbow names are white text under a spectrum gradient.
	if colorItem and colorItem.Rainbow then
		nameLabel.TextColor3 = Color3.new(1, 1, 1)
		local rainbow = Instance.new("UIGradient")
		rainbow.Color = RAINBOW_SEQUENCE
		rainbow.Parent = nameLabel
	elseif colorItem and colorItem.Gradient then
		nameLabel.TextColor3 = Color3.new(1, 1, 1)
		local gradient = Instance.new("UIGradient")
		gradient.Color = colorsToSequence(colorItem.Gradient)
		gradient.Parent = nameLabel
	else
		nameLabel.TextColor3 = (colorItem and colorItem.Color) or Color3.new(1, 1, 1)
	end
	nameLabel.Parent = billboard

	if titleItem then
		local titleLabel = Instance.new("TextLabel")
		titleLabel.Position = UDim2.new(0, 0, 0, 24)
		titleLabel.Size = UDim2.new(1, 0, 0, 18)
		titleLabel.BackgroundTransparency = 1
		titleLabel.Font = Enum.Font.GothamBold
		titleLabel.TextSize = 13
		titleLabel.TextStrokeColor3 = Color3.fromRGB(16, 16, 22)
		titleLabel.TextStrokeTransparency = 0.2
		titleLabel.Text = "« " .. titleItem.Name .. " »"
		if titleItem.TitleGradient then
			titleLabel.TextColor3 = Color3.new(1, 1, 1)
			local gradient = Instance.new("UIGradient")
			gradient.Color = colorsToSequence(titleItem.TitleGradient)
			gradient.Parent = titleLabel
		else
			titleLabel.TextColor3 = titleItem.TitleColor or Color3.fromRGB(255, 200, 40)
		end
		titleLabel.Parent = billboard
	end
end

local function applyAllCosmetics(player: Player)
	local character = player.Character
	if not character then
		return
	end
	applyTrail(player, character)
	applyAura(player, character)
	applyNameTag(player, character)
	applyRainbowRoundTrail(character)
end

-- One-shot burst around the character when they (re)spawn - the
-- RespawnEffect cosmetic slot. Fired from the CharacterAdded watcher below;
-- checked at spawn time (like JumpEffect at jump time) so equipping needs no
-- connection management.
local function playRespawnEffect(player: Player, character: Model)
	local item = equippedItem(player, "RespawnEffect")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not item or not root or not root:IsA("BasePart") then
		return
	end

	local visual = item.Visual or {}

	local attachment = Instance.new("Attachment")
	attachment.Name = "RespawnEffectBurst"
	attachment.Parent = root

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = itemColorSequence(item)
	emitter.LightEmission = 0.9
	emitter.Size = NumberSequence.new(visual.Size or 1, 0)
	emitter.Lifetime = toRange(visual.Lifetime, 0.4, 0.7)
	emitter.Speed = toRange(visual.Speed, 10, 18)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Enabled = false
	emitter.Parent = attachment

	emitter:Emit(visual.Count or 25)
	Debris:AddItem(attachment, 2)
end

-- One connection per character; checks the equipped JumpEffect at jump
-- time, so equipping/unequipping needs no connection management.
local function watchJumps(player: Player, character: Model)
	task.spawn(function()
		local humanoid = character:FindFirstChildOfClass("Humanoid") or character:WaitForChild("Humanoid", 5)
		if not humanoid then
			return
		end
		humanoid.StateChanged:Connect(function(_, newState)
			if newState ~= Enum.HumanoidStateType.Jumping then
				return
			end
			local item = equippedItem(player, "JumpEffect")
			local root = character:FindFirstChild("HumanoidRootPart")
			if not item or not root then
				return
			end

			local visual = item.Visual or {}

			local attachment = Instance.new("Attachment")
			attachment.Position = Vector3.new(0, -2.5, 0)
			attachment.Parent = root

			local emitter = Instance.new("ParticleEmitter")
			emitter.Color = itemColorSequence(item)
			emitter.LightEmission = 0.8
			emitter.Size = NumberSequence.new(visual.Size or 0.8, 0)
			emitter.Lifetime = toRange(visual.Lifetime, 0.3, 0.5)
			emitter.Speed = toRange(visual.Speed, 8, 14)
			emitter.SpreadAngle = Vector2.new(180, 180)
			emitter.Enabled = false
			emitter.Parent = attachment

			emitter:Emit(visual.Count or 12)
			Debris:AddItem(attachment, 1.5)
		end)
	end)
end

local function playVictoryEffect(winner: Player)
	local item = equippedItem(winner, "VictoryEffect")
	local container = StaircaseService.GetContainer()
	local finishPart = container and container:FindFirstChild("FinishLine")
	if not item or not finishPart then
		return
	end

	local visual = item.Visual or {}

	local attachment = Instance.new("Attachment")
	attachment.Parent = finishPart

	local emitter = Instance.new("ParticleEmitter")
	emitter.Color = itemColorSequence(item)
	emitter.LightEmission = 0.6
	emitter.Lifetime = toRange(visual.Lifetime, 1, 2)
	emitter.Rate = visual.Rate or 80
	emitter.Speed = toRange(visual.Speed, 10, 20)
	if visual.Size then
		emitter.Size = NumberSequence.new(visual.Size, 0)
	end
	emitter.Parent = attachment

	task.delay(1.5, function()
		emitter.Enabled = false
	end)
	task.delay(4, function()
		attachment:Destroy()
	end)
end

-- // RemoteFunction handlers

local function onEquip(player: Player, itemId: string): (boolean, string)
	local item = findItem(itemId)
	if not item then
		return false, "Unknown item"
	end

	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Data not loaded yet"
	end

	if not isOwned(data, itemId) then
		return false, "Not owned"
	end

	-- Toggle: clicking the already-equipped item unequips it. Equipping is
	-- keyed by Category, so equipping something else in the same category
	-- still just replaces it (one cosmetic per category).
	if data.Cosmetics.Equipped[item.Category] == itemId then
		data.Cosmetics.Equipped[item.Category] = nil
		PlayerDataService.Sync(player)
		applyAllCosmetics(player) -- slot is now empty, so its visual clears
		return true, "Unequipped " .. item.Name
	end

	data.Cosmetics.Equipped[item.Category] = itemId
	PlayerDataService.Sync(player)
	applyAllCosmetics(player)

	return true, "Equipped " .. item.Name
end

-- Direct coin purchase, ONLY for items that declare a CoinPrice in
-- ShopConfig (currently just the Basic Slap Hand). This is deliberately NOT
-- a return of the old catalog-wide ShopPurchase remote: cosmetics without a
-- CoinPrice stay roll/gamepass/admin-only, and this handler refuses them.
local function onPurchaseWithCoins(player: Player, itemId: any): (boolean, string)
	if type(itemId) ~= "string" then
		return false, "Bad request"
	end
	local item = findItem(itemId)
	if not item or type(item.CoinPrice) ~= "number" or item.CoinPrice <= 0 then
		return false, "That item can't be bought with coins"
	end

	local data = PlayerDataService.Get(player)
	if not data then
		return false, "Data not loaded yet"
	end
	if isOwned(data, itemId) then
		return false, "Already owned"
	end
	if data.Coins < item.CoinPrice then
		return false, ("Not enough coins - %s costs %d coins"):format(item.Name, item.CoinPrice)
	end

	PlayerDataService.AddCoins(player, -item.CoinPrice) -- fires the data sync
	table.insert(data.Purchases, item.Id)
	PlayerDataService.Sync(player)
	print(("[ShopService] %s bought %s for %d coins"):format(player.Name, item.Id, item.CoinPrice))

	return true, ("Unlocked %s!"):format(item.Name)
end

-- // Public API (Admin Panel cosmetic management goes through these so the
-- // world visuals refresh without a full respawn)

-- Rebuilds every equipped visual from current data - AdminService calls it
-- after removing an equipped cosmetic.
function ShopService.RefreshCosmetics(player: Player)
	applyAllCosmetics(player)
end

-- // Lifecycle

function ShopService.Init()
	equipFunction.OnServerInvoke = onEquip
	Remotes.GetFunction("PurchaseWithCoins").OnServerInvoke = onPurchaseWithCoins

	-- The cosmetic appliers look parts up with FindFirstChild, so wait for
	-- the rig to actually be assembled before applying - otherwise a spawn
	-- can silently skip the trail/aura/name tag. (Everything anchors to
	-- HumanoidRootPart, so that's the only part to wait on.)
	local function applyWhenRigReady(player: Player, character: Model)
		task.spawn(function()
			character:WaitForChild("HumanoidRootPart", 5)
			applyAllCosmetics(player)
			playRespawnEffect(player, character)
		end)
	end

	local function watchCharacters(player: Player)
		player.CharacterAdded:Connect(function(character)
			watchJumps(player, character)
			applyWhenRigReady(player, character)
		end)
		-- Final authoritative apply once the avatar's appearance has finished
		-- loading: appearance application swaps body parts out from under
		-- anything applied to the fresh spawn rig, so one more idempotent
		-- rebuild after it settles guarantees the nameplate/cosmetics exist
		-- no matter how the spawn/appearance/data races resolve.
		player.CharacterAppearanceLoaded:Connect(function()
			applyAllCosmetics(player)
		end)
		-- A character that already exists when this Service boots (always the
		-- case in Play Solo) fired CharacterAdded long ago, and DataLoaded can
		-- fire before Init() connects to it (defaults load with zero yields
		-- when DataStores are off) - without this, that first character never
		-- got its nameplate/cosmetics until the first equip rebuilt them,
		-- which read as "usernames only appear when a Title is equipped".
		if player.Character then
			watchJumps(player, player.Character)
			applyWhenRigReady(player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(watchCharacters)
	for _, player in ipairs(Players:GetPlayers()) do
		watchCharacters(player)
	end

	-- A joining player's character can spawn before their data loads;
	-- re-apply once the data is actually there.
	PlayerDataService.DataLoaded.Event:Connect(function(player)
		applyAllCosmetics(player)
	end)

	RoundService.RaceEnded.Event:Connect(function(winner: Player?)
		if winner then
			playVictoryEffect(winner)
		end
	end)
end

function ShopService.Start() end

return ShopService
