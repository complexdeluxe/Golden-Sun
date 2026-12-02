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
-- Phase 2 test hook: set the workspace attribute PBA_StartInSandbox = true to
-- skip straight to the Black Sabbath Night sandbox (Combat HUD v2).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

ReplicatedStorage:WaitForChild("Shared"):WaitForChild("Contracts")

local SandboxController = require(script.Parent.Sandbox.SandboxController)
local CampaignController = require(script.Parent.Campaign.CampaignController)
local TitleScreen = require(script.Parent.Title.TitleScreen)
local ClientSettings = require(script.Parent.Settings.ClientSettings)
local Audio = require(script.Parent.Audio.Audio)

local player = Players.LocalPlayer
local playerGui = player:WaitForChild("PlayerGui")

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
if workspace:GetAttribute("PBA_SkipTitle") ~= true then
	local slot = TitleScreen.show(playerGui)
	local character = slot.character
	if character then
		options.appearance = character.appearance
	end
end

CampaignController.run(playerGui, options)
