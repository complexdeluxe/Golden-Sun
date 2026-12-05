--!strict
-- Client entry point.
--
-- Phase 3: the campaign. The campaign snapshot decides the screen: Character
-- Creator -> the Phase 1 Raining Carriage Crash tutorial -> Origin -> Public
-- Hub -> Act 1 map (F1 -> F2 -> D1) -> results and companion recruitment.
-- See Campaign/CampaignController.
--
-- The title screen (Title/TitleScreen) comes first: the menu, Character
-- Select and the Character Creator. The look made there is handed to the
-- campaign. Set the workspace attribute PBA_SkipTitle = true to skip it.
--
-- The opening (ReplicatedFirst/First/Opening) is already on screen when this
-- runs: the spinning sun, "The Golden Sun presents" and a villain transition
-- that reveals the title. The title is built underneath it and waits to start
-- its intro until the opening uncovers it. Set the workspace attribute
-- PBA_SkipOpening = true to remove it at once.
--
-- Phase 2 test hook: set the workspace attribute PBA_StartInSandbox = true to
-- skip straight to the Black Sabbath Night sandbox (Combat HUD v2).

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedFirst = game:GetService("ReplicatedFirst")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Contracts")
local AssetManifest = require(ReplicatedStorage.Shared.Contracts.AssetManifest)

-- Warm UI, stage, station backdrop (rbxthumb://), and icon assets in the background.
task.spawn(function()
	local ids: { string } = {}
	for _, value in AssetManifest :: { [string]: unknown } do
		if type(value) == "string" and value ~= "rbxassetid://0" and (string.sub(value, 1, 13) == "rbxassetid://" or string.sub(value, 1, 11) == "rbxthumb://") then
			table.insert(ids, value)
		end
	end
	if #ids > 0 then
		pcall(function()
			ContentProvider:PreloadAsync(ids)
		end)
	end
end)

local SandboxController = require(script.Parent.Sandbox.SandboxController)
local CampaignController = require(script.Parent.Campaign.CampaignController)
local TitleScreen = require(script.Parent.Title.TitleScreen)
local SlotSelect = require(script.Parent.Title.SlotSelect)
local Bloodlines = require(script.Parent.Title.Bloodlines)
local Opening = require(ReplicatedFirst:WaitForChild("First"):WaitForChild("Opening"))
local ClientSettings = require(script.Parent.Settings.ClientSettings)
local Audio = require(script.Parent.Audio.Audio)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

local opening = Opening.current() or Opening.start(playerGui)
local skipTitle = workspace:GetAttribute("PBA_SkipTitle") == true
if skipTitle or workspace:GetAttribute("PBA_StartInSandbox") == true or workspace:GetAttribute("PBA_SkipOpening") == true then
	opening.cancel()
end

-- Saved settings: volumes follow them everywhere; the title, the battle HUD
-- and the Creator read them as they open.
ClientSettings.watch(function(settings)
	Audio.setVolumes(settings.masterVolume, settings.musicVolume, settings.sfxVolume)
end)
task.spawn(ClientSettings.load)

if workspace:GetAttribute("PBA_StartInSandbox") == true then
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "PixelBattle"
	screenGui.Parent = playerGui
	SandboxController.run(screenGui)
	return
end

local options: CampaignController.Options = {}
if not skipTitle then
	-- The title art finishes loading under the sun, so the logo never shows
	-- half-loaded when it slides in.
	opening.preload(TitleScreen.assetIds())
	local slot = TitleScreen.show(playerGui, nil, { held = opening.covering })
	opening.stopTheme(1)
	local character = slot.character
	if character then
		options.appearance = character.appearance
		local line = Bloodlines.byId(character.bloodlineId)
		options.identity = {
			name = SlotSelect.fullName(character),
			bloodline = if line then line.name else nil,
			gender = character.gender :: string,
		}
		options.origin = character.origin
	end
else
	opening.stopTheme()
end

-- Keep an opaque black handoff curtain across Title -> Campaign so the 3D Roblox avatar never flashes.
local curtainGui = Instance.new("ScreenGui")
curtainGui.Name = "PbaHandoffCurtain"
curtainGui.DisplayOrder = 100
curtainGui.ScreenInsets = Enum.ScreenInsets.None
curtainGui.ResetOnSpawn = false
local curtain = Instance.new("Frame")
curtain.Size = UDim2.fromScale(1, 1)
curtain.BackgroundColor3 = Color3.new(0, 0, 0)
curtain.BorderSizePixel = 0
curtain.Parent = curtainGui
curtainGui.Parent = playerGui

CampaignController.run(playerGui, options)

task.delay(0.15, function()
	local fadeOut = TweenService:Create(curtain, TweenInfo.new(0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 1 })
	fadeOut.Completed:Once(function()
		curtainGui:Destroy()
	end)
	fadeOut:Play()
end)
