--!strict

local Players = game:GetService("Players")
local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local HttpService = game:GetService("HttpService")

local Session = require("@game/ReplicatedStorage/Shared/Core/TutorialSession")
local Fight = require("@game/ReplicatedStorage/Shared/Core/TutorialFight")
local Combat = require("@game/ReplicatedStorage/Shared/Contracts/CombatTypes")
local Save = require("@game/ReplicatedStorage/Shared/Contracts/SaveTypes")
local Remote = require("@game/ReplicatedStorage/Shared/Contracts/RemoteContract")

type Route = (number, { [string]: unknown }) -> Remote.TutorialResponse | Remote.ChooseOriginResponse

local function validRevision(value: unknown): boolean
	return type(value) == "number" and value >= 1 and value <= 2 ^ 53 and value % 1 == 0
end

local function invalid(message: string): Remote.Rejected
	return { ok = false, code = "InvalidRequest", message = message }
end

local function bind(store: Session.Store, recordOnboarding: (Player, number) -> ())
	local function now(): number
		return workspace:GetServerTimeNow()
	end
	local session = Session.new(store, function()
		return HttpService:GenerateGUID(false)
	end, function()
		return math.random()
	end, now)
	local inFlight: { [number]: boolean } = {}

	local folder = Instance.new("Folder")
	folder.Name = Remote.FolderName
	assert(not Shared:FindFirstChild(folder.Name), "Tutorial remotes already exist")

	local function createRemote(name: string, handler: Route)
		local remote = Instance.new("RemoteFunction")
		remote.Name = name
		remote.OnServerInvoke = function(player: Player, payload: unknown)
			if type(payload) ~= "table" then
				return invalid("Expected a tutorial request.")
			end
			local userId = player.UserId
			if player.Parent ~= Players or inFlight[userId] then
				return { ok = false, code = "NotReady", message = "Wait for the current tutorial request." }
			end
			inFlight[userId] = true
			local ok, result = pcall(handler, userId, payload :: { [string]: unknown })
			inFlight[userId] = nil
			if player.Parent ~= Players then
				session.remove(userId)
			end
			if not ok then
				warn("Tutorial request failed", name, result)
				return { ok = false, code = "NotReady", message = "The tutorial request failed. Try again." }
			end
			if result.ok then
				if result.profile.origin then recordOnboarding(player, 5)
				elseif result.profile.tutorialCompleted then recordOnboarding(player, 4)
				elseif name == Remote.StartTutorial.name then recordOnboarding(player, 3) end
			end
			return result
		end
		remote.Parent = folder
	end

	createRemote(Remote.StartTutorial.name, function(userId, payload)
		if next(payload) ~= nil then
			return invalid("StartTutorial takes an empty request.")
		end
		return session.start(userId)
	end)
	createRemote(Remote.SubmitPrimaryAction.name, function(userId, payload)
		local move = payload.moveId
		local target = payload.targetId
		if type(payload.battleId) ~= "string" or not validRevision(payload.expectedRevision)
			or (move ~= "QuickStrike" and move ~= "HeavyStrike" and move ~= "Defend")
			or (target ~= nil and type(target) ~= "string")
		then
			return invalid("Invalid move, target, or battle revision.")
		end
		local request: Combat.ActionRequest = {
			battleId = payload.battleId :: string,
			expectedRevision = payload.expectedRevision :: number,
			moveId = move,
			targetId = target :: string?,
		}
		return session.submit(userId, request)
	end)
	createRemote(Remote.RetryTutorial.name, function(userId, payload)
		if type(payload.battleId) ~= "string" or not validRevision(payload.expectedRevision) then
			return invalid("Invalid battle or revision.")
		end
		return session.retry(userId, { battleId = payload.battleId :: string, expectedRevision = payload.expectedRevision :: number })
	end)
	createRemote(Remote.ChooseOrigin.name, function(userId, payload)
		local origin = payload.origin
		if origin ~= "Part1_Hamon" and origin ~= "Part3_Stand" then
			return invalid("Choose a valid origin.")
		end
		return session.choose(userId, { origin = origin :: Save.Origin })
	end)

	-- The tutorial fight on the current combat rules (Core/TutorialFight). Same
	-- request checks as the Act battle routes; Manual QTE rings that run out are
	-- missed on a timer and pushed with TutorialFightSnapshotChanged.
	local fightRoutes = Remote.TutorialFight
	local fightUpdates = Instance.new("RemoteEvent")
	fightUpdates.Name = fightRoutes.TutorialFightSnapshotChanged.name
	fightUpdates.Parent = folder

	local timers: { [number]: { battleId: string, deadline: number } } = {}
	local function scheduleCheck(player: Player)
		local userId = player.UserId
		local battleId, deadline = session.nextCheck(userId)
		local previous = timers[userId]
		if previous and previous.battleId == battleId and previous.deadline == deadline then return end
		timers[userId] = nil
		if player.Parent ~= Players or not battleId or not deadline then return end
		local timer = { battleId = battleId, deadline = deadline }
		timers[userId] = timer
		local function expire()
			if player.Parent ~= Players or timers[userId] ~= timer then return end
			if inFlight[userId] then
				task.delay(0.05, expire)
				return
			end
			timers[userId] = nil
			inFlight[userId] = true
			local ok, result = pcall(session.expireChecks, userId, timer.battleId)
			inFlight[userId] = nil
			if not ok then
				warn("Tutorial QTE timeout failed", result)
			elseif result and player.Parent == Players then
				if result.ok and result.profile.tutorialCompleted then recordOnboarding(player, 4) end
				fightUpdates:FireClient(player, result.snapshot)
			end
			scheduleCheck(player)
		end
		task.delay(math.max(0, deadline - now()), expire)
	end

	local function createFightRemote(name: string, handler: (number, { [string]: unknown }) -> Remote.TutorialFightResponse)
		local remote = Instance.new("RemoteFunction")
		remote.Name = name
		remote.OnServerInvoke = function(player: Player, payload: unknown)
			if type(payload) ~= "table" then
				return invalid("Expected a tutorial fight request.")
			end
			local userId = player.UserId
			if player.Parent ~= Players or inFlight[userId] then
				return { ok = false, code = "NotReady", message = "Wait for the current tutorial request." }
			end
			inFlight[userId] = true
			local ok, result = pcall(handler, userId, payload :: { [string]: unknown })
			inFlight[userId] = nil
			if player.Parent ~= Players then
				session.remove(userId)
				return { ok = false, code = "NotReady", message = "You left the tutorial." }
			end
			scheduleCheck(player)
			if not ok then
				warn("Tutorial fight request failed", name, result)
				return { ok = false, code = "NotReady", message = "The tutorial request failed. Try again." }
			end
			if result.ok then
				recordOnboarding(player, if result.profile.tutorialCompleted then 4 else 3)
			end
			return result
		end
		remote.Parent = folder
	end

	createFightRemote(fightRoutes.StartTutorialFight.name, function(userId, payload)
		if next(payload) ~= nil then
			return invalid("StartTutorialFight takes an empty request.")
		end
		return session.startFight(userId)
	end)
	createFightRemote(fightRoutes.RestartTutorialFight.name, function(userId, payload)
		if type(payload.battleId) ~= "string" or not validRevision(payload.expectedRevision) then
			return invalid("Invalid battle or revision.")
		end
		return session.restartFight(userId, { battleId = payload.battleId :: string, expectedRevision = payload.expectedRevision :: number })
	end)

	local function addFightCommand(name: string, kind: "Get" | "Primary" | "Secondary" | "Check" | "Mode")
		createFightRemote(name, function(userId, payload)
			local actor = payload.actorId
			local valid = type(payload.battleId) == "string"
			if kind == "Primary" or kind == "Secondary" or kind == "Mode" then
				valid = valid and validRevision(payload.expectedRevision)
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
				)
			elseif kind == "Mode" then
				valid = valid and (payload.qteMode == "Manual" or payload.qteMode == "UntimedCue" or payload.qteMode == "AutoGood")
			elseif kind == "Check" then
				local index, input = payload.checkIndex, payload.input
				valid = valid and type(payload.challengeId) == "string" and (index == 1 or index == 2 or index == 3)
					and (input == "Confirm" or input == "Left" or input == "Center" or input == "Right")
			end
			if not valid then
				return invalid("Invalid battle input.")
			end
			return session.fight(userId, ({ kind = kind, request = payload } :: unknown) :: Fight.Command)
		end)
	end
	addFightCommand(fightRoutes.GetTutorialFightSnapshot.name, "Get")
	addFightCommand(fightRoutes.SubmitTutorialFightPrimary.name, "Primary")
	addFightCommand(fightRoutes.SubmitTutorialFightSecondary.name, "Secondary")
	addFightCommand(fightRoutes.SubmitTutorialFightQteCheck.name, "Check")
	addFightCommand(fightRoutes.SetTutorialFightQteMode.name, "Mode")

	Players.PlayerRemoving:Connect(function(player)
		timers[player.UserId] = nil
		session.remove(player.UserId)
	end)
	folder.Parent = Shared
end

return table.freeze({ bind = bind })
