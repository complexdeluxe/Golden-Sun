--!strict

local DataStoreService = game:GetService("DataStoreService")
local RunService = game:GetService("RunService")
local Players = game:GetService("Players")
local HttpService = game:GetService("HttpService")
local Slots = require("@game/ReplicatedStorage/Shared/Core/CharacterSlotStore")
local Progress = require("@game/ReplicatedStorage/Shared/Core/TutorialProgress")
local Session = require("@game/ReplicatedStorage/Shared/Core/TutorialSession")
local CampaignSession = require("@game/ReplicatedStorage/Shared/Core/CampaignSession")
local Save = require("@game/ReplicatedStorage/Shared/Contracts/SaveTypes")
local Remote = require("@game/ReplicatedStorage/Shared/Contracts/RemoteContract")

local function new(useStudioDataStore: boolean, useSlots: boolean)
	local memory: { [string]: { [string]: unknown } } = {}
	local selected: { [number]: { player: Player, key: string, characterId: string, index: number } } = {}
	local dataStore: GlobalDataStore? = nil
	if not RunService:IsStudio() then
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
		local key = slots.profileKey(player.UserId, index, characterId)
		if not key or player.Parent ~= Players then return false end
		selected[player.UserId] = { player = player, key = key, characterId = characterId, index = index }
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
		return updateKey(key, transform)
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
		hasCharacter = function(player: Player)
			local entry = selected[player.UserId]
			return entry ~= nil and entry.player == player
		end,
	}
end

return table.freeze({ new = new })
