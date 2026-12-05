--!strict

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local DevAuth = require("@game/ReplicatedStorage/Shared/Core/DevAuth")
local Workbench = require("@game/ReplicatedStorage/Shared/Core/DevWorkbench")
local Campaign = require("@game/ReplicatedStorage/Shared/Core/CampaignSession")

type Reply = { ok: boolean, message: string?, state: Workbench.Row? }
type Access = {
	isSafeHub: (number) -> boolean,
	withHubAction: <T>(number, () -> T, T) -> T,
	refreshDevProfile: (Player, unknown?) -> (),
}

local function bind(store: Campaign.Store, access: Access)
	local remote = Instance.new("RemoteFunction")
	remote.Name = "LocalDevWorkbench"
	local denied: Reply = { ok = false, message = "Developer tools not permitted." }
	local hubOnly: Reply = { ok = false, message = "Enter Morioh to edit this test profile." }
	local busy: Reply = { ok = false, message = "Game is processing an action. Try again." }
	remote.OnServerInvoke = function(player: Player, key: unknown, value: unknown): Reply
		if player.Parent ~= Players or not DevAuth.isAllowed(player.UserId, RunService:IsStudio()) then
			return denied
		end
		if type(key) ~= "string" or #key > 32 then return hubOnly end
		local userId = player.UserId
		return access.withHubAction(userId, function(): Reply
			if not access.isSafeHub(userId) then return hubOnly end
			if key == "read" then
				local raw, available = store.load(userId)
				if not available or type(raw) ~= "table" then return hubOnly end
				local state = Workbench.read(raw :: Workbench.Row)
				return if state then { ok = true, state = state } else hubOnly
			end
			local reason: string? = nil
			local guid = HttpService:GenerateGUID(false)
			local rng = Random.new()
			local result, available = store.update(userId, function(raw)
				if type(raw) ~= "table" then return nil end
				local updated
				updated, reason = Workbench.apply(raw :: Workbench.Row, key, value, guid, function() return rng:NextNumber() end)
				return updated
			end)
			if not available or type(result) ~= "table" then return { ok = false, message = reason or "Profile change failed." } end
			access.refreshDevProfile(player, result)
			return { ok = true, state = Workbench.read(result :: Workbench.Row) }
		end, busy)
	end
	remote.Parent = ReplicatedStorage.Shared
end

return table.freeze({ bind = bind })
