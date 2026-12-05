--!strict

local ActivityService = require("./ActivityService")
local BattleService = require("./BattleService")
local CampaignService = require("./CampaignService")
local Phase4Service = require("./Phase4Service")
local SaveService = require("./SaveService")
local SuccessionService = require("./SuccessionService")
local TitleService = require("./TitleService")
local HttpService = game:GetService("HttpService")
local Succession = require("@game/ReplicatedStorage/Shared/Core/SuccessionSession")
local Activity = require("@game/ReplicatedStorage/Shared/Core/ActivitySession")
local Bridge = require("@game/ReplicatedStorage/Shared/Core/CampaignProgressionBridge")
local HeirReset = require("@game/ReplicatedStorage/Shared/Core/CampaignHeirReset")

-- Persist saves & character slots by default (both Live and Studio when API Services exist;
-- SaveService gracefully falls back to memory on unpublished local .rbxlx files).
local sss = game:GetService("ServerScriptService")
local useStudioDataStore = sss:GetAttribute("UseTutorialDataStore") ~= false
local useSlots = workspace:GetAttribute("PBA_SkipTitle") ~= true and sss:GetAttribute("DisableCharacterSlots") ~= true
local saves = SaveService.new(useStudioDataStore, useSlots)
local checkHub: ((number) -> boolean)? = nil
local options: Succession.Options = {
	applyHeirReset = HeirReset.apply,
	clock = os.time,
	makeId = function() return HttpService:GenerateGUID(false) end,
	isSafeHub = function(userId: number): boolean
		return if checkHub then checkHub(userId) else false
	end,
}
local lineage = Succession.new(saves.campaign, options)
local activity = Activity.new(saves.campaign, options)
local campaignAccess = CampaignService.bind(saves.campaign, Bridge.new(lineage, activity))
checkHub = campaignAccess.isSafeHub
BattleService.bind(saves.tutorial, campaignAccess.recordOnboarding)
Phase4Service.bind(saves.campaign)
SuccessionService.bind(lineage, campaignAccess)
ActivityService.bind(activity, campaignAccess)
TitleService.bind(useStudioDataStore, saves)
