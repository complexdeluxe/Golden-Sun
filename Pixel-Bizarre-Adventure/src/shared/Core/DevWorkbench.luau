--!strict

local Catalog = require("../Data/BuildCatalogData")
local Bloodline = require("../Data/BloodlineTreeData")
local Campaign = require("./CampaignProfile")
local Economy = require("./Phase4Economy")
local Phase = require("./Phase4Profile")
local PhaseData = require("../Data/Phase4EconomyData")
local Lineage = require("./SuccessionProfile")
local Progression = require("./CampaignProgression")
local Map = require("../Contracts/MapTypes")
local Save = require("../Contracts/SaveTypes")

export type Row = { [string]: unknown }

local function read(raw: Row): Row?
	local phase = Phase.decode(raw)
	local _, lineage = Lineage.decodeRow(raw)
	if not phase then return nil end
	lineage = lineage or Lineage.new(phase.campaign.progression.lifeId or "dev-life", 75)
	local build: Row = Lineage.fields(raw.devBuild) or {}
	local gear: { { uuid: string, label: string } } = {}
	for uuid, item in phase.phase4.items do
		table.insert(gear, { uuid = uuid, label = item.familyId .. " T" .. item.tier .. " +" .. item.temperLevel })
	end
	table.sort(gear, function(a: { uuid: string, label: string }, b: { uuid: string, label: string }) return a.uuid < b.uuid end)
	local origin: Save.Origin? = if raw.origin == "Part1_Hamon" or raw.origin == "Part3_Stand" then raw.origin else nil
	local kit = if origin == "Part1_Hamon" then "hamon" else "stand_origin"
	return {
		race = phase.phase4.race, act = Progression.currentAct(phase.campaign.progression, phase.campaign.actOne.clears, origin),
		origin = raw.origin, level = Campaign.level(phase.campaign), age = lineage.life.age, recoveries = lineage.life.recoveriesRemaining,
		appearance = phase.campaign.appearance,
		echoes = lineage.echoes, unlockedHeirlooms = lineage.unlockedHeirlooms,
		marks = if lineage.mastery[kit] then lineage.mastery[kit].marks else 0,
		yen = phase.campaign.yen, shards = phase.phase4.salvageShards, materials = phase.phase4.materials, holyWater = phase.phase4.holyWater,
		gear = gear, stand = build.stand or phase.campaign.starterStand, technique = build.technique, physical = build.physical or 0, focus = build.focus or 0,
	}
end

local limits = table.freeze({
	marks = 8, age = 74, recoveries = 5, act = 5, yen = 1_000_000, shards = 1_000_000,
	materials = 1_000_000, holyWater = 100, physical = 20, focus = 20, echoes = 1_000_000,
}) :: { [string]: number }

local function apply(raw: Row, key: string, value: unknown, uuid: string, random: () -> number): (Row?, string?)
	local phase = Phase.decode(raw)
	local _, lineage = Lineage.decodeRow(raw)
	if not phase then return nil, "Open Morioh first." end
	lineage = lineage or Lineage.new(phase.campaign.progression.lifeId or "dev-life", 75)
	local campaign = phase.campaign
	local economy = table.clone(phase.phase4)
	local updated = table.clone(raw)
	local build = table.clone(Lineage.fields(raw.devBuild) or {})
	local upper = limits[key]
	if upper then
		local lower = if key == "age" then 18 elseif key == "act" then 1 else 0
		if type(value) ~= "number" or not Phase.integer(value, lower, upper) then
			return nil, ("Enter a whole number from %d to %d."):format(lower, upper)
		end
		if key == "age" or key == "recoveries" or key == "marks" or key == "echoes" then
			lineage = table.clone(lineage)
			lineage.revision += 1
			if key == "echoes" then
				lineage.echoes = value
			elseif key == "marks" then
				local kit = if raw.origin == "Part1_Hamon" then "hamon" else "stand_origin"
				lineage.mastery = table.clone(lineage.mastery)
				lineage.mastery[kit] = { marks = value, targetMode = "Default", utilityVariant = "Default" }
			else
				lineage.life = table.clone(lineage.life)
				if key == "age" then lineage.life.age = value else lineage.life.recoveriesRemaining = value end
			end
			updated.lineage = lineage
		elseif key == "yen" then
			campaign.yen = value
		elseif key == "shards" then
			economy.salvageShards = value
		elseif key == "materials" then
			economy.materials = value
		elseif key == "holyWater" then
			economy.holyWater = value
		elseif key == "physical" or key == "focus" then
			build[key] = value
		elseif key == "act" then
			local origin = raw.origin
			if origin ~= "Part1_Hamon" and origin ~= "Part3_Stand" then return nil, "Choose an origin first." end
			campaign.actOne = { clears = {}, recruited = false }
			campaign.progression = { clears = {}, lifeId = lineage.life.id }
			for act = 1, value - 1 do
				local clears: { [Map.NodeId]: boolean } = {}
				for _, node in Progression.part(origin, act).nodes do clears[node.id] = true end
				if act == 1 then campaign.actOne.clears = clears else campaign.progression.clears[tostring(act)] = clears end
			end
			economy.act = value
		end
	elseif key == "skin" or key == "hair" or key == "hairColor" then
		local appearance = campaign.appearance
		if not appearance or type(value) ~= "string" then return nil, "Create a character first." end
		local nextAppearance = Campaign.appearance({
			skinToneId = if key == "skin" then value else appearance.skinToneId,
			hairStyleId = if key == "hair" then value else appearance.hairStyleId,
			hairColorHex = if key == "hairColor" then value else appearance.hairColorHex,
		})
		if not nextAppearance then return nil, "Choose an appearance option from the catalog." end
		campaign.appearance = nextAppearance
	elseif key == "toggleHeirloom" then
		if type(value) ~= "string" or not Bloodline.HeirloomsById[value] or value == Bloodline.StarterHeirloomId then
			return nil, "Choose an unlockable heirloom from the catalog."
		end
		lineage = table.clone(lineage)
		lineage.revision += 1
		lineage.unlockedHeirlooms = table.clone(lineage.unlockedHeirlooms)
		if lineage.unlockedHeirlooms[value] then
			lineage.unlockedHeirlooms[value] = nil
			lineage.carriedHeirlooms = table.clone(lineage.carriedHeirlooms)
			local index = table.find(lineage.carriedHeirlooms, value)
			if index then table.remove(lineage.carriedHeirlooms, index) end
			if lineage.attunedHeirloom == value then lineage.attunedHeirloom = nil end
		else
			lineage.unlockedHeirlooms[value] = true
		end
	elseif key == "race" then
		if type(value) ~= "string" or not (PhaseData.Cyberware.RacialTolerance :: { [string]: number })[value] then
			return nil, "Choose a race in the catalog."
		end
		economy.race = value :: PhaseData.RaceId
	elseif key == "stand" or key == "technique" then
		if type(value) ~= "string" or (value ~= "" and not (if key == "stand" then Catalog.StandsById[value] else (Catalog.Techniques :: { [string]: string })[value])) then
			return nil, "Choose an entry in the catalog."
		end
		local chosen = if value == "" then nil else value
		build[key] = chosen
		if key == "stand" then
			campaign.starterStand = chosen
			campaign.equippedLoadout = nil
		elseif campaign.starterStand == nil then
			campaign.equippedLoadout = nil
		end
	elseif key == "grant" then
		if value ~= "Common" and value ~= "Rare" and value ~= "Epic" and value ~= "Legendary" then return nil, "Choose a gear rarity." end
		local item = Economy.generateGearDrop(economy.act, value, "Weapon", "dev-stand-test", false, random, function() return uuid end)
		economy.items = table.clone(economy.items)
		economy.items[item.uuid] = {
			uuid = item.uuid, familyId = "training-wraps", slot = "Weapon", tier = economy.act, rarity = value,
			baseStats = { { statId = "Physical", value = item.baseStatPts } }, rolledLines = item.rolledLines,
			temperLevel = 0, temperPityFailures = 0, cursed = false,
		}
	elseif key == "remove" then
		if type(value) ~= "string" or not economy.items[value] then return nil, "This gear is no longer in your bag." end
		economy.items = table.clone(economy.items)
		economy.equippedGear = table.clone(economy.equippedGear)
		economy.items[value] = nil
		economy.equippedGear[value] = nil
	else
		return nil, "Unknown test control."
	end
	local storedCampaign = Lineage.fields(raw.campaign)
	local nextCampaign: Row = if storedCampaign then table.clone(storedCampaign) else {}
	for name, field in (campaign :: any) do nextCampaign[name] = field end
	if key == "stand" then
		nextCampaign.starterStand = campaign.starterStand
		nextCampaign.equippedLoadout = nil
	elseif key == "technique" and campaign.starterStand == nil then
		nextCampaign.equippedLoadout = nil
	end
	updated.campaign = nextCampaign
	updated.campaignWriteRevision = phase.campaignRevision + 1
	updated.phase4 = economy
	updated.lineage = lineage
	updated.devBuild = build
	economy.revision += 1
	return updated, nil
end

return table.freeze({ read = read, apply = apply })
