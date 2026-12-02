--!strict
-- Calls into the server's TitleRemotes. When the remotes aren't there (the
-- server failed to start them, or a client-only test place), every call
-- returns { ok = false } with a message instead of erroring or hanging.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Remote = require(ReplicatedStorage.Shared.Contracts.RemoteContract)

local WAIT_SECONDS = 8

local TitleConnection = {}

local folder: Instance? = nil
local looked = false

local function remotes(): Instance?
	if folder and folder.Parent then
		return folder
	end
	if looked then
		folder = ReplicatedStorage.Shared:FindFirstChild(Remote.Title.FolderName)
		return folder
	end
	looked = true
	folder = ReplicatedStorage.Shared:WaitForChild(Remote.Title.FolderName, WAIT_SECONDS)
	return folder
end

-- Invokes a title route by name. Always returns a table with `ok`.
function TitleConnection.call(name: string, payload: any?): any
	local found = remotes()
	local remote = if found then found:FindFirstChild(name) else nil
	if not remote or not remote:IsA("RemoteFunction") then
		return { ok = false, message = "The server isn't ready. Try again." }
	end
	local ok, result = pcall(function()
		return (remote :: RemoteFunction):InvokeServer(payload)
	end)
	if not ok or type(result) ~= "table" then
		return { ok = false, message = "Lost the server's reply. Try again." }
	end
	return result
end

TitleConnection.routes = Remote.Title

return TitleConnection
