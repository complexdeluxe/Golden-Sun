--!strict
-- Remembers whether a player has ever seen daytime in the hub, so their first
-- one can open with Morioh Cho Radio. The client asks once per hub visit when
-- day comes; the answer is true only the first time ever. Studio keeps it in
-- memory, so every Studio session starts as a first visit.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Remote = require("@game/ReplicatedStorage/Shared/Contracts/RemoteContract")

local function bind(folder: Folder)
	local store: GlobalDataStore? = if RunService:IsStudio() then nil else DataStoreService:GetDataStore("PBA_HubFirstDay_v1")
	local heard: { [number]: boolean } = {}
	local remote = Instance.new("RemoteFunction")
	remote.Name = Remote.Campaign.ClaimFirstHubDay.name
	remote.Parent = folder
	remote.OnServerInvoke = function(player: Player): boolean
		local userId = player.UserId
		if heard[userId] then return false end
		heard[userId] = true
		local db = store
		if not db then return true end
		local first = false
		local ok = pcall(function()
			db:UpdateAsync(`u_{userId}`, function(old: unknown)
				first = old ~= true
				return true
			end)
		end)
		-- If the save can't be reached, skip the special track rather than
		-- replaying it on every visit.
		return ok and first
	end
	Players.PlayerRemoving:Connect(function(player)
		heard[player.UserId] = nil
	end)
end

return table.freeze({ bind = bind })
