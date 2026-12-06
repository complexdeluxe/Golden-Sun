--!strict
-- Title menu services: settings saved per player, the character name check,
-- and Server Select (the live public server list, joining a server, Quick
-- Join and private server codes).
--
-- Settings live in their own DataStore row per player, apart from the
-- campaign profile. Public servers publish a heartbeat to a MemoryStore
-- sorted map every HEARTBEAT_SECONDS; a record expires on its own when a
-- server stops. Private server codes map to reserved-server access codes in
-- a DataStore so they work for as long as the reserved server can.
--
-- In Studio, settings stay in server memory unless the place opts into the
-- Studio DataStore (ServerScriptService attribute UseTutorialDataStore), and
-- teleports are refused because Studio can't run them.

local DataStoreService = game:GetService("DataStoreService")
local MemoryStoreService = game:GetService("MemoryStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local TextService = game:GetService("TextService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Title = require("@game/ReplicatedStorage/Shared/Contracts/TitleTypes")
local Remote = require("@game/ReplicatedStorage/Shared/Contracts/RemoteContract")
local CharacterName = require("@game/ReplicatedStorage/Shared/Core/CharacterName")
local Directory = require("@game/ReplicatedStorage/Shared/Core/ServerDirectory")
local Bloodlines = require("@game/ReplicatedStorage/Shared/Core/BloodlineRoll")
local CampaignProfile = require("@game/ReplicatedStorage/Shared/Core/CampaignProfile")
local SaveService = require("./SaveService")

local TELEPORT_COOLDOWN = 3
local FRIEND_CACHE_SECONDS = 60
local LIST_LIMIT = 100
local CODE_ATTEMPTS = 5

local function bind(useStudioDataStore: boolean, saves: typeof(SaveService.new(false, false)))
	local routes = Remote.Title
	assert(not Shared:FindFirstChild(routes.FolderName), "Title remotes already exist")
	local folder = Instance.new("Folder")
	folder.Name = routes.FolderName

	local isStudio = RunService:IsStudio()
	local useDataStore = not isStudio or useStudioDataStore
	local isPrivate = game.PrivateServerId ~= ""
	local startedAt = os.time()

	-- Settings ------------------------------------------------------------------
	local settingsStore: GlobalDataStore? = nil
	if useDataStore then
		settingsStore = DataStoreService:GetDataStore(if isStudio then "PBA_PlayerSettings_Studio_v1" else "PBA_PlayerSettings_v1")
	end
	local settingsMemory: { [number]: Title.Settings } = {}

	local function loadSettings(userId: number): Title.Settings
		local cached = settingsMemory[userId]
		if cached then
			return cached
		end
		local store = settingsStore
		local settings = Title.DEFAULT_SETTINGS :: Title.Settings
		if store then
			local ok, raw = pcall(function()
				return store:GetAsync("player:" .. userId)
			end)
			if ok then
				settings = Title.sanitizeSettings(raw)
				settingsMemory[userId] = settings
			else
				warn("Settings load failed for user", userId)
			end
		else
			settingsMemory[userId] = settings
		end
		return settings
	end

	local function saveSettings(userId: number, raw: unknown): Title.SaveSettingsResponse
		local settings = Title.sanitizeSettings(raw)
		local store = settingsStore
		if store then
			local ok = pcall(function()
				store:SetAsync("player:" .. userId, settings, { userId })
			end)
			if not ok then
				return { ok = false, message = "Couldn't save settings. Try again.", settings = loadSettings(userId) }
			end
		end
		settingsMemory[userId] = settings
		return { ok = true, settings = settings }
	end

	-- Names -----------------------------------------------------------------------
	local function checkName(player: Player, raw: unknown): Title.CheckNameResponse
		if type(raw) ~= "string" or #raw > 64 then
			return { ok = false, message = "Enter a name." }
		end
		local name, problem = CharacterName.clean(raw)
		if not name then
			return { ok = false, message = problem or "Enter a name." }
		end
		local ok, filtered = pcall(function()
			local result = TextService:FilterStringAsync(name, player.UserId, Enum.TextFilterContext.PublicChat)
			return result:GetNonChatStringForBroadcastAsync()
		end)
		if not ok then
			return { ok = false, message = "Couldn't check that name. Try again." }
		end
		if filtered ~= name then
			return { ok = false, message = "That name isn't allowed." }
		end
		return { ok = true, name = name }
	end

	-- Server directory --------------------------------------------------------------
	local servers: MemoryStoreSortedMap? = nil
	local okMap, map = pcall(function()
		return MemoryStoreService:GetSortedMap("PBA_PublicServers_v1")
	end)
	if okMap then
		servers = map
	else
		warn("Server directory map unavailable", map)
	end
	local codes: GlobalDataStore? = nil
	if not isStudio then
		codes = DataStoreService:GetDataStore("PBA_PrivateServers_v1")
	end

	local departing: { [Player]: boolean } = {}
	local function ownRecord(): Directory.Record
		local userIds, names = {}, {}
		for _, player in Players:GetPlayers() do
			if departing[player] then continue end
			table.insert(userIds, player.UserId)
			table.insert(names, player.DisplayName)
		end
		return {
			jobId = if game.JobId ~= "" then game.JobId else "studio",
			players = #userIds,
			maxPlayers = Players.MaxPlayers,
			startedAt = startedAt,
			userIds = userIds,
			displayNames = names,
		}
	end

	local closing, heartbeatQueued, heartbeatRunning = false, false, false
	local lastWriteOk: boolean? = nil
	local function heartbeat()
		local map = servers
		if closing or heartbeatRunning or not map or isPrivate or game.JobId == "" then return end
		heartbeatRunning = true
		local ok, problem = pcall(function()
			map:SetAsync(game.JobId, ownRecord(), Directory.RECORD_SECONDS)
		end)
		heartbeatRunning = false
		lastWriteOk = ok
		if not ok then warn("Server directory heartbeat failed", problem) end
	end
	local function queueHeartbeat()
		if closing or heartbeatQueued then return end
		heartbeatQueued = true
		task.delay(0.25, function()
			while heartbeatRunning and not closing do task.wait(0.25) end
			heartbeatQueued = false
			heartbeat()
		end)
	end
	Players.PlayerAdded:Connect(function() queueHeartbeat() end)
	Players.PlayerRemoving:Connect(function(player)
		departing[player] = true
		queueHeartbeat()
		task.defer(function()
			while player.Parent == Players do task.wait() end
			departing[player] = nil
		end)
	end)
	task.spawn(function()
		while not closing do
			heartbeat()
			task.wait(Directory.HEARTBEAT_SECONDS)
		end
	end)
	game:BindToClose(function()
		closing = true
		local map = servers
		if map and not isPrivate and game.JobId ~= "" then
			while heartbeatRunning do task.wait() end
			local ok, problem = pcall(function() map:RemoveAsync(game.JobId) end)
			if not ok then warn("Server directory removal failed", problem) end
		end
	end)

	local function readRecords(): ({ Directory.Record }, boolean)
		local available = false
		local list: { Directory.Record } = {}
		local seen: { [string]: boolean } = {}
		local map = servers
		if map then
			local ok, items = pcall(function()
				return map:GetRangeAsync(Enum.SortDirection.Ascending, LIST_LIMIT)
			end)
			if not ok then warn("Server directory read failed", items) end
			if ok and type(items) == "table" then
				available = true
				for _, item in items do
					local value = item.value
					if type(value) == "table" and type(value.jobId) == "string" and not seen[value.jobId] then
						seen[value.jobId] = true
						table.insert(list, value :: Directory.Record)
					end
				end
			end
		end
		-- This server is always listed, even before its first heartbeat lands
		-- and in private servers.
		local own = ownRecord()
		for i, record in list do
			if record.jobId == own.jobId then
				list[i] = own
				return list, available
			end
		end
		table.insert(list, own)
		return list, available
	end

	local friendCache: { [number]: { at: number, ids: { [number]: boolean } } } = {}
	local function friendsOf(userId: number): { [number]: boolean }
		local cached = friendCache[userId]
		if cached and os.clock() - cached.at < FRIEND_CACHE_SECONDS then
			return cached.ids
		end
		local ids: { [number]: boolean } = {}
		pcall(function()
			local pages = Players:GetFriendsAsync(userId)
			while true do
				for _, friend in pages:GetCurrentPage() do
					ids[friend.Id] = true
				end
				if pages.IsFinished then
					break
				end
				pages:AdvanceToNextPageAsync()
			end
		end)
		friendCache[userId] = { at = os.clock(), ids = ids }
		return ids
	end

	local privateCode: string? = nil
	if isPrivate and codes then
		local store = codes
		task.spawn(function()
			local ok, code = pcall(function()
				return store:GetAsync("server:" .. game.PrivateServerId)
			end)
			if ok and type(code) == "string" then
				privateCode = code
			end
		end)
	end

	local function list(player: Player): Title.ListServersResponse
		local records, available = readRecords()
		local refreshedAt = os.time()
		local entries = Directory.entries(records, friendsOf(player.UserId), ownRecord().jobId)
		return {
			ok = true, servers = entries, privateCode = privateCode, canTeleport = not isStudio, refreshedAt = refreshedAt,
			directoryHealth = Title.directoryHealth(isStudio, available, lastWriteOk),
		}
	end

	local lastTeleport: { [number]: number } = {}
	local function teleport(player: Player, options: TeleportOptions): Title.JoinResponse
		if isStudio then
			return { ok = false, message = "Teleports only work in the published game." }
		end
		local now = os.clock()
		if lastTeleport[player.UserId] and now - lastTeleport[player.UserId] < TELEPORT_COOLDOWN then
			return { ok = false, message = "Already joining. One moment." }
		end
		lastTeleport[player.UserId] = now
		local ok, err = pcall(function()
			TeleportService:TeleportAsync(game.PlaceId, { player }, options)
		end)
		if not ok then
			warn("Teleport failed", player.UserId, err)
			lastTeleport[player.UserId] = nil
			return { ok = false, message = "Couldn't join that server. Try another." }
		end
		return { ok = true, message = "Joining..." }
	end

	local function joinJob(player: Player, jobId: unknown): Title.JoinResponse
		if type(jobId) ~= "string" or #jobId > 64 then
			return { ok = false, message = "Pick a server first." }
		end
		if jobId == game.JobId then
			return { ok = false, message = "You're already in this server." }
		end
		local records = readRecords()
		for _, record in records do
			if record.jobId == jobId then
				if record.players >= record.maxPlayers then
					return { ok = false, message = "That server is full." }
				end
				local options = Instance.new("TeleportOptions")
				options.ServerInstanceId = jobId
				return teleport(player, options)
			end
		end
		return { ok = false, message = "That server has closed. Refresh the list." }
	end

	local function quickJoin(player: Player): Title.JoinResponse
		local entries = Directory.entries(readRecords(), friendsOf(player.UserId), ownRecord().jobId)
		local target = Directory.quickJoin(entries)
		if not target then
			return { ok = false, message = "No other servers are open right now." }
		end
		local options = Instance.new("TeleportOptions")
		options.ServerInstanceId = target.jobId
		return teleport(player, options)
	end

	local function createPrivate(player: Player): Title.CreatePrivateResponse
		local store = codes
		if isStudio or not store then
			return { ok = false, message = "Private servers only work in the published game." }
		end
		local okReserve, accessCode, privateServerId = pcall(function()
			return TeleportService:ReserveServer(game.PlaceId)
		end)
		if not okReserve or type(accessCode) ~= "string" then
			return { ok = false, message = "Couldn't make a private server. Try again." }
		end
		for _ = 1, CODE_ATTEMPTS do
			local code = Directory.makeCode(function(n)
				return math.random(n)
			end)
			local claimed = false
			local okWrite = pcall(function()
				store:UpdateAsync("code:" .. code, function(old)
					if old ~= nil then
						return nil
					end
					claimed = true
					return { accessCode = accessCode, privateServerId = privateServerId, createdBy = player.UserId, createdAt = os.time() }
				end)
			end)
			if okWrite and claimed then
				pcall(function()
					store:SetAsync("server:" .. tostring(privateServerId), code)
				end)
				return { ok = true, code = code }
			end
		end
		return { ok = false, message = "Couldn't save a code. Try again." }
	end

	local function joinCode(player: Player, raw: unknown): Title.JoinResponse
		local code = if type(raw) == "string" and #raw <= 32 then Directory.normalizeCode(raw) else nil
		if not code then
			return { ok = false, message = `Codes are {Directory.CODE_LENGTH} letters and numbers.` }
		end
		if code == privateCode then
			return { ok = false, message = "You're already in that server." }
		end
		local store = codes
		if isStudio or not store then
			return { ok = false, message = "Private servers only work in the published game." }
		end
		local ok, record = pcall(function()
			return store:GetAsync("code:" .. code)
		end)
		if not ok then
			return { ok = false, message = "Couldn't look up that code. Try again." }
		end
		if type(record) ~= "table" or type(record.accessCode) ~= "string" then
			return { ok = false, message = "No server has that code." }
		end
		local options = Instance.new("TeleportOptions")
		options.ReservedServerAccessCode = record.accessCode
		return teleport(player, options)
	end

	-- Remotes ---------------------------------------------------------------------------
	local busy: { [number]: boolean } = {}
	local function route(name: string, handler: (Player, unknown) -> any)
		local remote = Instance.new("RemoteFunction")
		remote.Name = name
		remote.OnServerInvoke = function(player: Player, payload: unknown)
			if busy[player.UserId] then
				return { ok = false, message = "One moment." }
			end
			busy[player.UserId] = true
			local ok, result = pcall(handler, player, payload)
			busy[player.UserId] = nil
			if not ok then
				warn("Title route failed", name, result)
				return { ok = false, message = "Something went wrong. Try again." }
			end
			return result
		end
		remote.Parent = folder
	end

	route(routes.GetSettings.name, function(player)
		return { ok = true, settings = loadSettings(player.UserId) }
	end)
	route(routes.SaveSettings.name, function(player, payload)
		return saveSettings(player.UserId, payload)
	end)
	route(routes.CheckName.name, checkName)
	route(routes.CharacterSlots.name, function(player, payload)
		local slots = saves.slots
		if not slots then return { ok = false, disabled = true } end
		if type(payload) ~= "table" then return { ok = false, message = "Invalid slot request." } end
		local request = payload :: { [string]: unknown }
		local userId = player.UserId
		if request.kind == "List" then
			local entries = slots.list(userId)
			return if entries then { ok = true, slots = entries } else { ok = false, message = "Character saves unavailable. Try again." }
		end
		if request.kind ~= "Select" and saves.hasCharacter(player) then
			return { ok = false, message = "Rejoin to choose a different character." }
		end
		local index = request.index
		if type(index) ~= "number" or index < 1 or index > 3 or index % 1 ~= 0 then
			return { ok = false, message = "That slot is locked." }
		end
		if request.kind == "RollBloodline" then
			local offer = slots.rollDraft(userId, index, Bloodlines.roll(math.random))
			return if offer then { ok = true, bloodlineId = offer.bloodlineId, rollsRemaining = 1 + Bloodlines.maxRerolls - offer.count }
				else { ok = false, message = "Slot unavailable or roll limit reached." }
		end
		if request.kind == "Create" and type(request.identity) == "table" then
			local input = request.identity :: { [string]: unknown }
			local submitted = input.appearance
			if type(submitted) ~= "table" then return { ok = false, message = "Check your appearance." } end
			local look = table.clone(submitted :: { [string]: unknown })
			if look.model == nil then
				look.model = if input.model == "RobloxAvatar" then "RobloxAvatar" else "CustomR6"
			end
			local appearance = CampaignProfile.appearance(look)
			local age, gender, origin = input.age, input.gender, input.origin
			if not appearance or type(age) ~= "number" or age < 15 or age > 25 or age % 1 ~= 0
				or (gender ~= "Male" and gender ~= "Female") or (origin ~= "Part1_Hamon" and origin ~= "Part3_Stand") then
				return { ok = false, message = "Check your character choices." }
			end
			local name = checkName(player, input.firstName)
			if not name.ok then return name end
			local bloodline = Bloodlines.roll(math.random)
			local id, reason = slots.create(userId, index, {
				firstName = name.name, appearance = appearance, age = age, gender = gender,
				origin = origin, bloodlineId = bloodline, rolledBloodline = bloodline, race = "Human", level = 1,
				model = appearance.model,
			})
			if not id then return { ok = false, message = if reason == "OccupiedSlot" then "Slot already filled. Reopen Character Select." else "Character save unavailable. Try again." } end
			local _, _, saved = slots.resolve(userId, index, id)
			return { ok = true, characterId = id, bloodlineId = if saved then saved.bloodlineId else nil }
		end
		local id = request.characterId
		if type(id) ~= "string" or #id > 64 then return { ok = false, message = "Choose a character first." } end
		if request.kind == "UpdateSlot" or request.kind == "RerollSlotBloodline" then
			local name: string? = nil
			local look = request.appearance
			local reroll: string? = nil
			local requestId: string? = nil
			if request.kind == "RerollSlotBloodline" then
				local token = request.requestId
				if type(token) ~= "string" or #token > 64 or not string.match(token, "^[%w_%-]+$") then
					return { ok = false, message = "Provide a reroll request ID." }
				end
				requestId = token
				look, reroll = nil, Bloodlines.roll(math.random)
			else
				if request.firstName ~= nil then
					local checked = checkName(player, request.firstName)
					if not checked.ok then return checked end
					name = checked.name
				end
				if (look ~= nil and not CampaignProfile.appearance(look)) or (name == nil and look == nil) then
					return { ok = false, message = "Choose a name or valid appearance." }
				end
			end
			local applied, rolled = saves.customize(player, index, id, name, look, reroll, requestId)
			if not applied then
				return { ok = false, message = "Slot unavailable or reroll limit reached." }
			end
			return { ok = true, bloodlineId = rolled, slots = slots.list(userId) }
		end
		if request.kind == "Select" and saves.selectCharacter(player, index, id) then return { ok = true } end
		if request.kind == "Wipe" and slots.wipe(userId, index, id) then return { ok = true } end
		return { ok = false, message = "That character is unavailable. Reopen Character Select." }
	end)
	route(routes.ListServers.name, function(player)
		return list(player)
	end)
	route(routes.JoinServer.name, joinJob)
	route(routes.QuickJoin.name, function(player)
		return quickJoin(player)
	end)
	route(routes.CreatePrivateServer.name, function(player)
		return createPrivate(player)
	end)
	route(routes.JoinPrivateCode.name, joinCode)

	Players.PlayerRemoving:Connect(function(player)
		settingsMemory[player.UserId] = nil
		friendCache[player.UserId] = nil
		lastTeleport[player.UserId] = nil
		busy[player.UserId] = nil
	end)

	folder.Parent = Shared
end

return table.freeze({ bind = bind })
