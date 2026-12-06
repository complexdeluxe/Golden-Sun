--!strict

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local AnalyticsService = game:GetService("AnalyticsService")
local HttpService = game:GetService("HttpService")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")

local Remote = require("@game/ReplicatedStorage/Shared/Contracts/RemoteContract")
local Session = require("@game/ReplicatedStorage/Shared/Core/CampaignSession")
local ActBattle = require("@game/ReplicatedStorage/Shared/Core/CampaignActBattle")
local DevAuth = require("@game/ReplicatedStorage/Shared/Core/DevAuth")
local Progression = require("@game/ReplicatedStorage/Shared/Core/CampaignProgression")
local PublicHubWorld = require("./PublicHubWorld")
local HubMusicService = require("./HubMusicService")

local onboardingSteps = table.freeze({
	"Joined", "AppearanceCreated", "TutorialStarted", "TutorialCleared", "OriginChosen",
	"HubVisited", "Act1_F1_Cleared", "Act1_D1_Cleared", "CompanionRecruited",
})

type Payload = { [string]: unknown }
type Handler = (number, Payload) -> Remote.CampaignResponse | Remote.ActBattleResponse

local PartyService = require("./PartyService")
local Attributes = require("@game/ReplicatedStorage/Shared/Contracts/PlayerAttributes")

local function errorResponse(code: Remote.CampaignErrorCode, message: string): Remote.CampaignResponse
	return { ok = false, code = code, message = message }
end

local function validAction(payload: Payload): boolean
	local revision = payload.expectedRevision
	if type(payload.sessionId) ~= "string" or type(revision) ~= "number" or revision < 1 or revision >= 2 ^ 53 or revision % 1 ~= 0 then
		return false
	end

	local kind = payload.kind
	if kind == "CommitAppearance" then return type(payload.appearance) == "table" end
	if kind == "SaveLoadout" then return type(payload.loadout) == "table" end
	if kind == "AwakenStarterStand" then return true end
	if kind == "Navigate" then return payload.destination == "Hub" or payload.destination == "ActMap" end
	if kind == "OpenPart" then
		local part = payload.part
		return type(part) == "number" and part >= 1 and part <= 5 and part % 1 == 0
	end
	if kind == "SetParty" then
		local ids = payload.companionIds
		if type(ids) ~= "table" or #ids > 2 then return false end
		for key, id in ids do
			if type(key) ~= "number" or type(id) ~= "string" or #id > 64 then return false end
		end
		return true
	end
	if kind == "SpendStatPoints" then
		local amount = payload.amount
		return type(payload.stat) == "string" and type(amount) == "number" and amount >= 1 and amount <= 50 and amount % 1 == 0
	end
	if kind == "ResetStatPoints" then return true end
	if kind == "StartNode" or kind == "PrepareFlagRun" then
		local nodeId, option, lobby = payload.nodeId, payload.playOptionId, payload.lobbyId
		return Progression.nodeId(nodeId) and type(option) == "string" and #option <= 80
			and (kind == "StartNode" or lobby == nil or (type(lobby) == "string" and #lobby <= 64))
	end
	if kind == "ChooseFlagPath" then
		local path, supply = payload.path, payload.supply
		return type(payload.runId) == "string" and #payload.runId <= 64
			and (path == "GruntFight" or path == "HarderFight" or path == "SupplyCache" or path == "RareEvent")
			and (if path == "SupplyCache" then (supply == "Shop" or supply == "Heal" or supply == "Buff") else supply == nil)
	end
	if kind == "ContinueFlagRun" then
		local node, option = payload.nodeId, payload.playOptionId
		return type(payload.runId) == "string" and #payload.runId <= 64
			and ((node == nil and option == nil) or (Progression.nodeId(node) and type(option) == "string" and #option <= 80))
	end
	if kind == "EquipStand" then return type(payload.standId) == "string" and #payload.standId <= 64 end
	if kind == "UseObtainment" then return type(payload.itemId) == "string" and #payload.itemId <= 64 end
	if kind == "ClickTraffic" then return type(payload.offerId) == "string" and #payload.offerId <= 64 end
	if kind == "ClaimWorldBoss" then return type(payload.bossId) == "string" and #payload.bossId <= 64 end
	if kind == "PurchaseOffer" then return type(payload.offerId) == "string" and type(payload.quantity) == "number" end
	if kind == "RecruitCompanion" then return type(payload.offerId) == "string" end
	if kind == "SetGearSlot" or kind == "SetBeltSlot" then
		if payload.entryId ~= nil and type(payload.entryId) ~= "string" then return false end
		if kind == "SetBeltSlot" then return type(payload.index) == "number" end
		local slot = payload.slot
		return slot == "Weapon" or slot == "Head" or slot == "Body" or slot == "Accessory"
	end
	return false
end

local RELEASE_MODE = game:GetService("ServerScriptService"):GetAttribute("RELEASE_MODE") == true

local function bind(store: Session.Store, bridge: Progression.Bridge, unlockHall: (number) -> boolean)
	local function now(): number return workspace:GetServerTimeNow() end
	local rng = Random.new()
	local function makeId(): string return HttpService:GenerateGUID(false) end
	local function random(): number return rng:NextNumber() end
	local boss = PartyService.newWorldBoss(makeId, 4200, random)
	local party = PartyService.new(os.clock, makeId, function(userId) return Players:GetPlayerByUserId(userId) ~= nil end)
	local session = Session.new(store, os.time, makeId, now, random, bridge, RELEASE_MODE, boss,
		game:GetService("ServerScriptService"):GetAttribute("PBA_DUNGEON_RUNS") == true)
	local inFlight: { [number]: boolean } = {}
	local pendingClose: { [number]: boolean } = {}
	local shuttingDown = false
	local funnel: { [Player]: number } = {}

	local function recordOnboarding(player: Player, through: number)
		if player.Parent ~= Players then return end
		-- Roblox counts each onboarding step once per user. The local cursor
		-- also avoids re-emitting it from every refresh or battle reply.
		for step = (funnel[player] or 0) + 1, through do
			local ok = pcall(function()
				AnalyticsService:LogOnboardingFunnelStepEvent(player, step, onboardingSteps[step])
			end)
			if not ok then break end
			funnel[player] = step
		end
	end

	local function close(userId: number)
		if inFlight[userId] then
			pendingClose[userId] = true
			return
		end
		pendingClose[userId] = nil
		inFlight[userId] = true
		session.close(userId)
		inFlight[userId] = nil
	end

	local function finish(userId: number)
		inFlight[userId] = nil
		if pendingClose[userId] or shuttingDown then close(userId) end
	end

	local routes = Remote.Campaign
	local folder = Instance.new("Folder")
	folder.Name = routes.FolderName
	assert(not Shared:FindFirstChild(folder.Name), "Campaign remotes already exist")

	local actRoutes = Remote.ActBattle
	local actFolder = Instance.new("Folder")
	actFolder.Name = actRoutes.FolderName
	assert(not Shared:FindFirstChild(actFolder.Name), "Act battle remotes already exist")

	local updates = Instance.new("RemoteEvent")
	updates.Name = routes.CampaignSnapshotChanged.name
	updates.Parent = folder
	local actUpdates = Instance.new("RemoteEvent")
	actUpdates.Name = actRoutes.ActBattleSnapshotChanged.name
	actUpdates.Parent = actFolder
	local station = Instance.new("RemoteEvent")
	station.Name = routes.OpenHubStation.name
	station.Parent = folder
	local hubWorld = PublicHubWorld.new(station, session.isSafeHub, session.appearance)
	local function syncPlayer(player: Player)
		if player.Parent ~= Players then return end
		local level = session.level(player.UserId)
		if level then player:SetAttribute(Attributes.Level, level) end
		player:SetAttribute(Attributes.Guild, session.guild(player.UserId))
		hubWorld.sync(player)
	end
	HubMusicService.bind(folder)

	local function distributeBossLoot()
		if shuttingDown or boss.view(0).hp > 0 then return end
		for _, player in Players:GetPlayers() do
			local id = player.UserId
			local status = boss.view(id)
			if inFlight[id] or not status.rewardItemId then continue end
			inFlight[id] = true
			task.spawn(function()
				local ok, result = pcall(session.claimWorldBoss, id, status.id)
				finish(id)
				if not ok then
					warn("World Boss reward could not be granted", result)
				elseif result.ok and player.Parent == Players then
					updates:FireClient(player, result.snapshot)
				end
			end)
		end
	end

	local timers: { [number]: { battleId: string, deadline: number } } = {}
	local function scheduleCheck(player: Player)
		local userId = player.UserId
		local battleId, deadline = session.nextCheck(userId)
		local previous = timers[userId]
		if previous and previous.battleId == battleId and previous.deadline == deadline then return end
		timers[userId] = nil
		if shuttingDown or player.Parent ~= Players or not battleId or not deadline then return end
		local timer = { battleId = battleId, deadline = deadline }
		timers[userId] = timer
		local function expire()
			if shuttingDown or player.Parent ~= Players or timers[userId] ~= timer then return end
			if inFlight[userId] then
				task.delay(0.05, expire)
				return
			end
			timers[userId] = nil
			inFlight[userId] = true
			local ok, result = pcall(session.expireChecks, userId, timer.battleId)
			finish(userId)
			if not ok then
				warn("Act battle QTE timeout failed", result)
			elseif result and result.ok and player.Parent == Players then
				syncPlayer(player)
				recordOnboarding(player, session.onboarding(userId))
				actUpdates:FireClient(player, result.snapshot)
				if result.campaignSnapshot then updates:FireClient(player, result.campaignSnapshot) end
			end
			scheduleCheck(player)
			task.defer(distributeBossLoot)
		end
		task.delay(math.max(0, deadline - now()), expire)
	end

	local function addFunction(parent: Folder, name: string, handler: Handler)
		local fn = Instance.new("RemoteFunction")
		fn.Name = name
		fn.OnServerInvoke = function(player: Player, value: unknown)
			local id = player.UserId
			if type(value) ~= "table" then return errorResponse("InvalidRequest", "Expected a campaign request.") end
			if shuttingDown or player.Parent ~= Players or inFlight[id] then
				return errorResponse("NotReady", "Wait for the current campaign request.")
			end
			inFlight[id] = true
			local ok, result = pcall(handler, id, value :: Payload)
			finish(id)
			scheduleCheck(player)
			if not ok then
				warn("Campaign request failed", name, result)
				return errorResponse("SaveUnavailable", "The campaign request could not be completed.")
			end
			syncPlayer(player)
			if result.ok then recordOnboarding(player, session.onboarding(id)) end
			task.defer(distributeBossLoot)
			return result
		end
		fn.Parent = parent
	end

	local inspect = Instance.new("RemoteFunction")
	inspect.Name = routes.InspectPlayer.name
	inspect.OnServerInvoke = function(player: Player, raw: unknown): Remote.InspectResponse
		if player.Parent ~= Players or type(raw) ~= "table" then return { ok = false } end
		local target = (raw :: Payload).targetUserId
		if type(target) ~= "number" or target % 1 ~= 0 or math.abs(target) >= 2 ^ 53 then return { ok = false } end
		local other = Players:GetPlayerByUserId(target)
		if not other then return { ok = false } end
		local build = session.inspect(target)
		if build and not build.name then build.name = other.DisplayName end
		return { ok = build ~= nil, build = build }
	end
	inspect.Parent = folder
	local drops = Instance.new("RemoteFunction")
	drops.Name = routes.GetPossibleDrops.name
	drops.OnServerInvoke = function(player: Player, raw: unknown): Remote.PossibleDropsResponse
		if player.Parent ~= Players or type(raw) ~= "table" then return { ok = false, drops = {} } end
		local payload = raw :: Payload
		local tier = if payload.tormentLevel == nil then 0 else payload.tormentLevel
		if not Progression.nodeId(payload.nodeId) or type(tier) ~= "number" then return { ok = false, drops = {} } end
		return session.possibleDrops(player.UserId, payload.nodeId :: any, tier)
	end
	drops.Parent = folder

	addFunction(folder, routes.GetCampaignSnapshot.name, function(userId, payload)
		if next(payload) then return errorResponse("InvalidRequest", "GetCampaignSnapshot takes an empty request.") end
		return session.get(userId)
	end)
	addFunction(folder, routes.SubmitCampaignAction.name, function(userId, payload)
		if payload.kind == "DevAdmin" then
			if not DevAuth.isAllowed(userId, RunService:IsStudio()) or type(payload.command) ~= "string" then
				return errorResponse("InvalidRequest", "Admin action not permitted.")
			end
			if payload.command == "UnlockHall" then
				if not unlockHall(userId) then return errorResponse("SaveUnavailable", "Could not unlock the test Hall.") end
				return session.get(userId)
			end
			local value = payload.value
			if payload.command == "SetGuild" and type(value) == "string" then
				if value == "" then value = nil
				elseif #value <= 32 then
					local ok, filtered = pcall(function()
						return game:GetService("TextService"):FilterStringAsync(value :: string, userId):GetNonChatStringForBroadcastAsync()
					end)
					if not ok or filtered ~= value then return errorResponse("InvalidRequest", "Use an allowed Guild name.") end
				end
			end
			return session.devAdmin(userId, payload.command, value)
		end
		if not validAction(payload) then return errorResponse("InvalidRequest", "Invalid campaign action or session revision.") end
		if payload.kind == "PrepareFlagRun" and payload.lobbyId ~= nil then
			local lobby = party.view(userId).lobby
			local nodeId, option, lobbyId = payload.nodeId :: string, payload.playOptionId :: string, payload.lobbyId :: string
			if not lobby or not party.canEnter(userId, lobbyId, lobby.act, nodeId, option) then
				return errorResponse("IllegalAction", "Join a launched Flag lobby first.")
			end
			return session.enterFlagLobby(userId, lobby.act, lobby.nodeId, lobby.playOptionId, lobby.id,
				payload.sessionId :: string, payload.expectedRevision :: number)
		end
		if payload.kind == "CommitAppearance" then
			local look = table.clone(payload.appearance :: Payload)
			local player = Players:GetPlayerByUserId(userId)
			if look.model == nil and player then look.model = player:GetAttribute(Attributes.AvatarModel) end
			payload = table.clone(payload)
			payload.appearance = look
		end
		return session.submit(userId, (payload :: unknown) :: Remote.CampaignActionRequest)
	end)

	local function addActFunction(name: string, kind: "Get" | "Primary" | "Secondary" | "Check" | "Mode")
		addFunction(actFolder, name, function(userId, payload)
			local revision, actor = payload.expectedRevision, payload.actorId
			local valid = type(payload.battleId) == "string"
			if kind == "Primary" or kind == "Secondary" or kind == "Mode" then
				valid = valid and type(revision) == "number" and revision >= 1 and revision < 2 ^ 53 and revision % 1 == 0
			end
			if kind == "Primary" then
				valid = valid and type(actor) == "string" and type(payload.moveId) == "string"
					and (payload.slot == "Primary" or payload.slot == "BonusPrimary")
					and (payload.targetId == nil or type(payload.targetId) == "string")
			elseif kind == "Secondary" then
				local action = payload.kind
				valid = valid and type(actor) == "string" and (
					action == "EndTurn" or action == "Retreat"
					or (action == "UseBeltItem" and type(payload.itemId) == "string" and type(payload.targetId) == "string")
					or (action == "CompanionGuardRedirect" and type(payload.intentId) == "string" and type(payload.recipientId) == "string")
					or (action == "SetCompanionTactic" and (payload.tacticMode == "Aggressive"
						or payload.tacticMode == "Defensive" or payload.tacticMode == "Support"))
				)
			elseif kind == "Mode" then
				valid = valid and (payload.qteMode == "Manual" or payload.qteMode == "UntimedCue" or payload.qteMode == "AutoGood")
			elseif kind == "Check" then
				local index, input = payload.checkIndex, payload.input
				valid = valid and type(payload.challengeId) == "string" and (index == 1 or index == 2 or index == 3)
					and (input == "Confirm" or input == "Left" or input == "Center" or input == "Right")
			end
			if not valid then return { ok = false, code = "InvalidRequest", message = "Invalid battle input." } end
			return session.battle(userId, ({ kind = kind, request = payload } :: unknown) :: ActBattle.Command)
		end)
	end
	addActFunction(actRoutes.GetActBattleSnapshot.name, "Get")
	addActFunction(actRoutes.SubmitActBattlePrimary.name, "Primary")
	addActFunction(actRoutes.SubmitActBattleSecondary.name, "Secondary")
	addActFunction(actRoutes.SubmitActBattleQteCheck.name, "Check")
	addActFunction(actRoutes.SetActBattleQteMode.name, "Mode")
	actFolder.Parent = Shared
	folder.Parent = Shared

	local partyRoutes = Remote.Party
	local partyFolder = Instance.new("Folder")
	partyFolder.Name = partyRoutes.FolderName
	local partyChanged = Instance.new("RemoteEvent")
	partyChanged.Name = partyRoutes.PartyChanged.name
	partyChanged.Parent = partyFolder
	local partyAction = Instance.new("RemoteFunction")
	partyAction.Name = partyRoutes.SubmitPartyAction.name
	local lastPartyAction: { [number]: number } = {}
	local function notify(ids: { number })
		for _, id in ids do
			local player = Players:GetPlayerByUserId(id)
			if player then partyChanged:FireClient(player, party.view(id)) end
		end
	end
	partyAction.OnServerInvoke = function(player: Player, raw: unknown): Remote.PartyResponse
		local id = player.UserId
		local function response(problem: string?): Remote.PartyResponse
			return { ok = problem == nil, message = problem, snapshot = party.view(id) }
		end
		if player.Parent ~= Players or type(raw) ~= "table" then return response("Invalid party request.") end
		local action = raw :: Payload
		local kind = action.kind
		if kind == "Get" then return response(nil) end
		local time, last = os.clock(), lastPartyAction[id]
		if last and time - last < 0.15 then return response("Wait before your next party action.") end
		lastPartyAction[id] = time
		local previous = party.view(id)
		local affected = previous.members
		local problem: string?
		if kind == "Host" and type(action.nodeId) == "string" and type(action.playOptionId) == "string" and #action.playOptionId <= 80 then
			local act = session.flagAct(id, action.nodeId, action.playOptionId)
			problem = if act then party.apply(id, { kind = "Host", act = act, nodeId = action.nodeId, playOptionId = action.playOptionId })
				else "Open an available Flag on the campaign map."
		elseif kind == "Invite" and type(action.targetId) == "number" and action.targetId > 0
			and action.targetId < 2 ^ 53 and action.targetId % 1 == 0 then
			problem = party.apply(id, { kind = "Invite", targetId = action.targetId })
			if not problem then table.insert(affected, action.targetId) end
		elseif (kind == "Accept" or kind == "Decline") and type(action.inviteId) == "string" and #action.inviteId <= 64 then
			problem = party.apply(id, { kind = kind, inviteId = action.inviteId })
		elseif kind == "Join" and type(action.lobbyId) == "string" and #action.lobbyId <= 64 then
			problem = party.apply(id, { kind = "Join", lobbyId = action.lobbyId })
		elseif kind == "Launch" or kind == "Leave" then
			problem = party.apply(id, { kind = kind })
		else
			return response("Invalid party request.")
		end
		if not problem then
			for _, member in party.view(id).members do
				if not table.find(affected, member) then table.insert(affected, member) end
			end
			notify(affected)
		end
		return response(problem)
	end
	partyAction.Parent = partyFolder
	local bossStatus = Instance.new("RemoteFunction")
	bossStatus.Name = partyRoutes.GetWorldBoss.name
	bossStatus.OnServerInvoke = function(player: Player) return boss.view(player.UserId) end
	bossStatus.Parent = partyFolder
	partyFolder.Parent = Shared

	local function joined(player: Player)
		if player:GetAttribute(Attributes.Level) == nil then player:SetAttribute(Attributes.Level, 1) end
		player:SetAttribute(Attributes.Guild, nil)
		recordOnboarding(player, 1)
	end
	Players.PlayerAdded:Connect(joined)
	for _, player in Players:GetPlayers() do joined(player) end
	Players.PlayerRemoving:Connect(function(player)
		funnel[player] = nil
		timers[player.UserId] = nil
		lastPartyAction[player.UserId] = nil
		local affected = party.view(player.UserId).members
		party.disconnect(player.UserId)
		notify(affected)
		close(player.UserId)
	end)
	task.spawn(function()
		while not shuttingDown do
			task.wait(30)
			if shuttingDown then break end
			for _, player in Players:GetPlayers() do
				local id = player.UserId
				if not inFlight[id] then
					inFlight[id] = true
					task.spawn(function()
						session.renew(id)
						finish(id)
					end)
				end
			end
		end
	end)
	game:BindToClose(function()
		shuttingDown = true
		for _, player in Players:GetPlayers() do task.spawn(close, player.UserId) end
		local deadline = os.clock() + 10
		while next(inFlight) and os.clock() < deadline do task.wait() end
	end)

	local function withHubAction<T>(userId: number, handler: () -> T, busy: T): T
		-- Keep navigation and combat transitions idle through a Hub-checked write.
		if shuttingDown or inFlight[userId] then
			return busy
		end
		inFlight[userId] = true
		local ok, result = pcall(handler)
		finish(userId)
		if not ok then error(result) end
		return result
	end

	local function withLineageAction(userId: number, handler: () -> Remote.LineageActionResponse): Remote.LineageActionResponse
		return withHubAction(userId, handler, { ok = false, code = "SaveUnavailable", message = "Wait for the current campaign request." })
	end

	local function refreshDevProfile(player: Player, raw: unknown?)
		local response = if raw ~= nil then session.syncRow(player.UserId, raw) else session.get(player.UserId)
		if response.ok then
			syncPlayer(player)
			updates:FireClient(player, response.snapshot)
		end
	end

	return table.freeze({ isSafeHub = session.isSafeHub, withLineageAction = withLineageAction, withHubAction = withHubAction,
		recordOnboarding = recordOnboarding, refreshDevProfile = refreshDevProfile })
end

return table.freeze({ bind = bind })
