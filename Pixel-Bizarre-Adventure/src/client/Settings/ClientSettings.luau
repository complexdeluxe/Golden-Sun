--!strict
-- The player's settings on this client: the saved copy from the server,
-- with a change signal so screens, the battle HUD and Audio follow along.
--
-- load() asks the server once (it is safe to call many times). Until it
-- answers, get() returns the defaults.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Title = require(ReplicatedStorage.Shared.Contracts.TitleTypes)
local TitleConnection = require(script.Parent.Parent.Title.TitleConnection)

export type Settings = Title.Settings

local ClientSettings = {}

local current: Settings = Title.sanitizeSettings(nil)
local changed = Instance.new("BindableEvent")
local loading = false
local loaded = false

ClientSettings.DEFAULTS = Title.DEFAULT_SETTINGS

function ClientSettings.get(): Settings
	return current
end

-- Calls `listener` now and after every change. Returns a disconnect function.
function ClientSettings.watch(listener: (Settings) -> ()): () -> ()
	local connection = changed.Event:Connect(listener)
	task.spawn(listener, current)
	return function()
		connection:Disconnect()
	end
end

local function apply(settings: Settings)
	current = Title.sanitizeSettings(settings)
	changed:Fire(current)
end

-- Fetches the saved settings from the server, once.
function ClientSettings.load()
	if loading or loaded then
		return
	end
	loading = true
	local response = TitleConnection.call(TitleConnection.routes.GetSettings.name)
	loading = false
	if response.ok and response.settings then
		loaded = true
		apply(response.settings)
	end
end

-- Saves to the profile. On success the new settings apply everywhere.
-- Returns whether it saved and a message when it didn't.
function ClientSettings.save(settings: Settings): (boolean, string?)
	local clean = Title.sanitizeSettings(settings)
	local response = TitleConnection.call(TitleConnection.routes.SaveSettings.name, clean)
	if response.ok and response.settings then
		loaded = true
		apply(response.settings)
		return true, nil
	end
	return false, response.message or "Couldn't save settings."
end

return ClientSettings
