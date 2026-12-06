--!strict

local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local Attributes = require("@game/ReplicatedStorage/Shared/Contracts/PlayerAttributes")
local Profile = require("@game/ReplicatedStorage/Shared/Core/CampaignProfile")
local Bloodlines = require("@game/ReplicatedStorage/Shared/Core/BloodlineRoll")
local Slots = require("@game/ReplicatedStorage/Shared/Core/CharacterSlotStore")
local Progress = require("@game/ReplicatedStorage/Shared/Core/TutorialProgress")
local Session = require("@game/ReplicatedStorage/Shared/Core/TutorialSession")
local CampaignSession = require("@game/ReplicatedStorage/Shared/Core/CampaignSession")
local Save = require("@game/ReplicatedStorage/Shared/Contracts/SaveTypes")
local Remote = require("@game/ReplicatedStorage/Shared/Contracts/RemoteContract")

local function new(useStudioDataStore: boolean, useSlots: boolean)
	local studio = RunService:IsStudio()
	useSlots = Slots.enabled(studio, useSlots, game:GetService("ServerScriptService"):GetAttribute("DisableCharacterSlots") == true,
		workspace:GetAttribute("PBA_SkipTitle") == true)
	local memory: { [string]: { [string]: unknown } } = {}
	local selected: { [number]: { player: Player, key: string, characterId: string, index: number, identity: { [string]: unknown }? } } = {}
	local dataStore: GlobalDataStore? = nil
	if not studio then
		dataStore = DataStoreService:GetDataStore("PBA_TutorialProfiles_v1")
	elseif useStudioDataStore then
		dataStore = DataStoreService:GetDataStore("PBA_TutorialProfiles_Studio_v1")
	end
	local getOptions: any = nil
	if dataStore then
		local okOpt, opt = pcall(function()
			local o = Instance.new("DataStoreGetOptions")
			o.UseCache = false
			return o
		end)
		if okOpt then getOptions = opt end
	end

	local function loadKey(key: string): (unknown, boolean)
		local db = dataStore
		if not db then return memory[key], true end
		local ok, raw = pcall(function()
			return if getOptions then (db :: any):GetAsync(key, getOptions) else db:GetAsync(key)
		end)
		if not ok then
			warn("Profile load failed:", raw)
			return nil, false
		end
		return raw, true
	end

	local function updateKey(key: string, transform: (unknown) -> { [string]: unknown }?): (unknown, boolean)
		local db = dataStore
		if not db then
			local value = transform(memory[key])
			if value then memory[key] = value end
			return value, true
		end
		local ok, raw = pcall(function() return db:UpdateAsync(key, transform) end)
		if not ok then
			warn("Profile update failed:", raw)
			return nil, false
		end
		return raw, true
	end

	local function playerKey(userId: number): string return "player:" .. userId end
	local slots = Slots.new({
		load = function(userId) return loadKey(playerKey(userId)) end,
		update = function(userId, transform) return updateKey(playerKey(userId), transform) end,
	}, function() return HttpService:GenerateGUID(false) end, function(key: string): unknown
		local raw, loaded = loadKey(key)
		return if loaded then raw else nil
	end)

	local function activeKey(userId: number): string?
		if not useSlots then return playerKey(userId) end
		local entry = selected[userId]
		local current = Players:GetPlayerByUserId(userId)
		return if entry and (not current or entry.player == current) then entry.key else nil
	end

	local function selectCharacter(player: Player, index: number, characterId: string): boolean
		local existing = selected[player.UserId]
		if existing and existing.player == player then
			return existing.characterId == characterId and existing.index == index
		end
		local key, _, identity = slots.resolve(player.UserId, index, characterId)
		if not key or player.Parent ~= Players then return false end
		local raw, available = loadKey(key)
		if not available or player.Parent ~= Players then return false end
		local profile = if type(raw) == "table" then Profile.decode((raw :: { [string]: unknown }).campaign) else nil
		if type(raw) == "table" then
			local cached = (raw :: { [string]: unknown }).characterIdentity
			if type(cached) == "table" then identity = cached :: { [string]: unknown } end
		end
		local originalModel = if identity then identity.model else nil
		local savedLook = if profile then profile.appearance else nil
		player:SetAttribute(Attributes.AvatarModel, if savedLook and savedLook.model then savedLook.model elseif originalModel == "RobloxAvatar" then "RobloxAvatar" else "CustomR6")
		player:SetAttribute(Attributes.Level, if profile then Profile.level(profile) else 1)
		selected[player.UserId] = { player = player, key = key, characterId = characterId, index = index, identity = identity }
		return true
	end

	Players.PlayerRemoving:Connect(function(player)
		local entry = selected[player.UserId]
		task.delay(30, function()
			if selected[player.UserId] == entry then selected[player.UserId] = nil end
		end)
	end)

	local function load(userId: number): (unknown, boolean)
		local key = activeKey(userId)
		if not key then return nil, false end
		return loadKey(key)
	end

	local function update(userId: number, transform: (unknown) -> { [string]: unknown }?): (unknown, boolean)
		local key = activeKey(userId)
		if not key then return nil, false end
		local identity = if useSlots and selected[userId] then selected[userId].identity else nil
		return updateKey(key, function(raw)
			local nextRow = transform(raw)
			if nextRow and identity then
				if nextRow.characterIdentity == nil then nextRow.characterIdentity = identity end
				if nextRow.bloodline == nil then nextRow.bloodline = Bloodlines.known(identity.rolledBloodline) end
			end
			return nextRow
		end)
	end

	local campaign: CampaignSession.Store = { load = load, update = update }
	local tutorial: Session.Store = {
		load = function(userId)
			local raw, available = load(userId)
			return if available then Progress.decode(raw) else nil
		end,
		update = function(userId, transform)
			local rejection: Remote.ErrorCode? = nil
			local raw, available = update(userId, function(old)
				rejection = nil
				local current = Progress.decode(old)
				if not current then return nil end
				local updated, reason = transform(current)
				rejection = reason
				if not updated then return nil end
				local value: { [string]: unknown } =
					if type(old) == "table" then table.clone(old :: { [string]: unknown }) else {}
				value.version = updated.version
				value.tutorialCompleted = updated.tutorialCompleted
				value.origin = updated.origin
				return value
			end)
			if not available then return nil, nil end
			if raw == nil then return nil, rejection end
			return Progress.decode(raw), nil
		end,
	}
	return {
		tutorial = tutorial, campaign = campaign,
		slots = if useSlots then slots else nil, selectCharacter = selectCharacter,
		customize = function(player: Player, index: number, characterId: string, name: string?, look: unknown, reroll: string?, requestId: string?): (boolean, string?)
			local key, _, draft = slots.resolve(player.UserId, index, characterId)
			if not key or player.Parent ~= Players then return false, nil end
			local raw, available = updateKey(key, function(old)
				return Slots.customize(old, draft, name, look, reroll, os.time(), requestId)
			end)
			if not available or type(raw) ~= "table" then return false, nil end
			local saved = raw :: { [string]: unknown }
			local receipts = saved.bloodlineRollReceipts
			local rolled = if requestId and type(receipts) == "table" then (receipts :: { [string]: unknown })[requestId] else nil
			return true, Bloodlines.known(rolled)
		end,
		hasCharacter = function(player: Player)
			local entry = selected[player.UserId]
			return entry ~= nil and entry.player == player
		end,
	}
end

return table.freeze({ new = new })
