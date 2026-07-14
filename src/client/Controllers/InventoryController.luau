--[[
	InventoryController

	Owns inventory behavior: populates InventoryHud with the item catalog
	(rows stay hidden until owned), tracks the player's own data (via
	PlayerDataUpdated) to know what's owned/equipped, and calls the
	ShopEquip RemoteFunction on clicks. ShopEquip is a server-side toggle -
	clicking the equipped item unequips it - and enforces one item per
	category, so this controller never computes anything authoritative.
	Registered on the sidebar's INVENTORY button. InventoryHud only renders.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))
local ShopConfig = require(Shared:WaitForChild("Config"):WaitForChild("ShopConfig"))

local ClientRoot = script.Parent.Parent
local InventoryHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("InventoryHud"))
local Sidebar = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sidebar"))
local Sfx = require(ClientRoot:WaitForChild("UI"):WaitForChild("Sfx"))
local Notifier = require(ClientRoot:WaitForChild("UI"):WaitForChild("Notifier"))

local InventoryController = {}

local currentData: { [string]: any }? = nil

local function refreshStates()
	if not currentData then
		return
	end
	for _, item in ipairs(ShopConfig.ITEMS) do
		local owned = table.find(currentData.Purchases, item.Id) ~= nil
		local equipped = currentData.Cosmetics.Equipped[item.Category] == item.Id
		InventoryHud.UpdateItemState(item.Id, if equipped then "Equipped" elseif owned then "Owned" else "Hidden")
	end
end

local function onAction(item)
	-- pcall: a server-side error in the handler would otherwise throw here
	-- and surface as a silent broken button instead of feedback.
	local ok, success, message = pcall(function()
		return Remotes.GetFunction("ShopEquip"):InvokeServer(item.Id)
	end)
	if not ok then
		success, message = false, "Something went wrong - try again"
	end

	if not success then
		Sfx.Play("Error")
		Notifier.Show(message, "error")
	else
		-- The server's message starts with "Equipped" or "Unequipped",
		-- which tells us which sound fits.
		Sfx.Play(if message:match("^Unequipped") then "Unequip" else "Equip")
		Notifier.Show(message, "info")
	end
end

function InventoryController.Init()
	InventoryHud.Mount()
	InventoryHud.SetItems(ShopConfig.ITEMS, onAction)
	Sidebar.RegisterButton("Inventory", function()
		InventoryHud.Toggle()
		-- Opening the menu acknowledges the sidebar's "new items" badge; the
		-- NEW! chips on the rows themselves stay until each item is equipped.
		Sidebar.SetBadge("Inventory", false)
	end)

	Remotes.Get("PlayerDataUpdated").OnClientEvent:Connect(function(data)
		currentData = data
		refreshStates()
	end)
end

function InventoryController.Start() end

return InventoryController
