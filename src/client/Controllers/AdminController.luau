--[[
	AdminController

	Client half of the developer Admin Panel. On Init it asks the server
	(AdminCheck) whether the local player is an approved admin; for everyone
	else this controller does NOTHING - the panel UI, hotkey, and dev button
	are never created, so normal players have no trace of the feature.

	For verified admins it mounts AdminHud, binds the panel hotkey (F8 -
	change PANEL_HOTKEY below), and supplies the single `invoke` function
	every panel button routes through: it calls the AdminCommand
	RemoteFunction in a fresh thread and toasts the server's reply.

	SECURITY: the server re-verifies the caller's UserId on every AdminCheck
	and AdminCommand invoke (AdminService). Nothing on this side is trusted.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage:WaitForChild("Shared")
local Remotes = require(Shared:WaitForChild("Net"):WaitForChild("Remotes"))

local ClientRoot = script.Parent.Parent
local AdminHud = require(ClientRoot:WaitForChild("UI"):WaitForChild("AdminHud"))
local Notifier = require(ClientRoot:WaitForChild("UI"):WaitForChild("Notifier"))

local AdminController = {}

local PANEL_HOTKEY = Enum.KeyCode.F8

-- Fire an admin action. Always toasts string replies (success green /
-- failure red); `onResult` additionally receives the raw reply for callers
-- that need data back (event states) or follow-up UI work.
local function invoke(action: string, payload: { [string]: any }?, onResult: ((boolean, any) -> ())?)
	task.spawn(function()
		local ok, success, result = pcall(function()
			return Remotes.GetFunction("AdminCommand"):InvokeServer(action, payload)
		end)
		if not ok then
			success, result = false, "Request failed - see console"
		end
		if type(result) == "string" and #result > 0 then
			Notifier.Show(result, if success then "success" else "error")
		end
		if onResult then
			onResult(success == true, result)
		end
	end)
end

function AdminController.Init()
	-- The access check is a web-ish round trip; spawned so it never delays
	-- the other controllers' Init.
	task.spawn(function()
		local ok, isAdmin = pcall(function()
			return Remotes.GetFunction("AdminCheck"):InvokeServer()
		end)
		if not ok or isAdmin ~= true then
			return -- not an admin: build nothing, bind nothing
		end

		AdminHud.Mount(invoke)

		UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if not gameProcessed and input.KeyCode == PANEL_HOTKEY then
				AdminHud.Toggle()
			end
		end)

		Notifier.Show(("Admin panel ready - press %s or tap 🛠"):format(PANEL_HOTKEY.Name), "info")
	end)
end

function AdminController.Start() end

return AdminController
