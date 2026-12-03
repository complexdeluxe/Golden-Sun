--!strict
-- One place for the tutorial to talk to the tutorial server.
--
-- Uses the real RemoteFunctions under ReplicatedStorage.Shared.TutorialRemotes
-- when the server has created them. If they don't appear within a few seconds
-- it falls back to an offline copy of the same rules (Core/TutorialSession
-- with an in-memory profile), so the tutorial can still be played in Studio.
--
-- The fight routes (startFight ... setQteMode) run the tutorial on the current
-- combat rules (Core/TutorialFight) and answer like the Act battle routes. A
-- call that never comes back returns `lost = true` so the fight can resync.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RemoteContract = require(ReplicatedStorage.Shared.Contracts.RemoteContract)
local MapTypes = require(ReplicatedStorage.Shared.Contracts.MapTypes)
local SaveTypes = require(ReplicatedStorage.Shared.Contracts.SaveTypes)
local TutorialSession = require(ReplicatedStorage.Shared.Core.TutorialSession)

type TutorialResponse = RemoteContract.TutorialResponse
type ChooseOriginResponse = RemoteContract.ChooseOriginResponse
type FightResponse = RemoteContract.TutorialFightResponse
type FightSnapshot = MapTypes.ActBattleSnapshot

export type Connection = {
	isMock: boolean,
	startTutorial: () -> TutorialResponse,
	chooseOrigin: (origin: SaveTypes.Origin) -> ChooseOriginResponse,
	startFight: () -> FightResponse,
	restartFight: (battleId: string, expectedRevision: number) -> FightResponse,
	getFight: (battleId: string) -> FightResponse,
	submitPrimary: (request: RemoteContract.ActBattlePrimaryRequest) -> FightResponse,
	submitSecondary: (request: RemoteContract.ActBattleSecondaryRequest) -> FightResponse,
	submitQteCheck: (request: RemoteContract.ActBattleQteCheckRequest) -> FightResponse,
	setQteMode: (request: RemoteContract.ActBattleQteModeRequest) -> FightResponse,
	-- Snapshots the server pushes (a Manual QTE ring that ran out).
	onFightChanged: (listener: (FightSnapshot) -> ()) -> () -> (),
}

local REMOTE_WAIT_SECONDS = 5

local function lost(): any
	return { ok = false, code = "NotReady", message = "Lost contact with the server. Checking the fight...", lost = true }
end

local function remoteConnection(folder: Instance): Connection
	local function get(name: string): RemoteFunction
		local remote = folder:WaitForChild(name)
		assert(remote:IsA("RemoteFunction"), `{name} should be a RemoteFunction`)
		return remote
	end
	local routes = RemoteContract.TutorialFight
	local startRemote = get(RemoteContract.StartTutorial.name)
	local originRemote = get(RemoteContract.ChooseOrigin.name)
	local fightStart = get(routes.StartTutorialFight.name)
	local fightRestart = get(routes.RestartTutorialFight.name)
	local fightGet = get(routes.GetTutorialFightSnapshot.name)
	local fightPrimary = get(routes.SubmitTutorialFightPrimary.name)
	local fightSecondary = get(routes.SubmitTutorialFightSecondary.name)
	local fightCheck = get(routes.SubmitTutorialFightQteCheck.name)
	local fightMode = get(routes.SetTutorialFightQteMode.name)
	local changed = folder:WaitForChild(routes.TutorialFightSnapshotChanged.name)
	assert(changed:IsA("RemoteEvent"), "TutorialFightSnapshotChanged should be a RemoteEvent")

	local function call(remote: RemoteFunction, payload: any): any
		local success, result = pcall(function()
			return remote:InvokeServer(payload)
		end)
		if not success or type(result) ~= "table" then
			return lost()
		end
		return result
	end

	return {
		isMock = false,
		startTutorial = function()
			local result = call(startRemote, {})
			if result.lost then
				return { ok = false, code = "NotReady", message = "Couldn't reach the server. Try again." }
			end
			return result :: TutorialResponse
		end,
		chooseOrigin = function(origin)
			local result = call(originRemote, { origin = origin })
			if result.lost then
				return { ok = false, code = "NotReady", message = "Couldn't reach the server. Try again." }
			end
			return result :: ChooseOriginResponse
		end,
		startFight = function()
			return call(fightStart, {})
		end,
		restartFight = function(battleId, expectedRevision)
			return call(fightRestart, { battleId = battleId, expectedRevision = expectedRevision })
		end,
		getFight = function(battleId)
			return call(fightGet, { battleId = battleId })
		end,
		submitPrimary = function(request)
			return call(fightPrimary, request)
		end,
		submitSecondary = function(request)
			return call(fightSecondary, request)
		end,
		submitQteCheck = function(request)
			return call(fightCheck, request)
		end,
		setQteMode = function(request)
			return call(fightMode, request)
		end,
		onFightChanged = function(listener)
			local connection = (changed :: RemoteEvent).OnClientEvent:Connect(function(snapshot: any)
				if type(snapshot) == "table" then
					listener(snapshot :: FightSnapshot)
				end
			end)
			return function()
				connection:Disconnect()
			end
		end,
	}
end

-- The same session the server runs, with a profile that lives until the
-- client leaves. Manual QTE rings that run out are missed on a timer.
local function mockConnection(): Connection
	local USER = 0
	local profile: SaveTypes.Profile? = nil
	local ids = 0
	local session = TutorialSession.new({
		load = function(_userId)
			return profile or { version = SaveTypes.PROFILE_VERSION, tutorialCompleted = false }
		end,
		update = function(_userId, transform)
			local current = profile or { version = SaveTypes.PROFILE_VERSION, tutorialCompleted = false }
			local updated, code = transform(table.clone(current))
			if updated then
				profile = updated
			end
			return updated, code
		end,
	}, function()
		ids += 1
		return `mock-tutorial-{ids}`
	end, math.random, function()
		return workspace:GetServerTimeNow()
	end)

	local listeners: { [number]: (FightSnapshot) -> () } = {}
	local nextListener = 0
	local timerToken = 0
	local function schedule()
		timerToken += 1
		local token = timerToken
		local battleId, deadline = session.nextCheck(USER)
		if not battleId or not deadline then
			return
		end
		task.delay(math.max(0, deadline - workspace:GetServerTimeNow()), function()
			if token ~= timerToken then
				return
			end
			local result = session.expireChecks(USER, battleId :: string)
			if result then
				for _, listener in listeners do
					task.spawn(listener, result.snapshot :: FightSnapshot)
				end
			end
			schedule()
		end)
	end
	local function fight(kind: string, request: any): FightResponse
		local result = session.fight(USER, { kind = kind, request = request } :: any)
		schedule()
		return result
	end

	return {
		isMock = true,
		startTutorial = function()
			return session.start(USER)
		end,
		chooseOrigin = function(origin)
			return session.choose(USER, { origin = origin })
		end,
		startFight = function()
			return session.startFight(USER)
		end,
		restartFight = function(battleId, expectedRevision)
			return session.restartFight(USER, { battleId = battleId, expectedRevision = expectedRevision })
		end,
		getFight = function(battleId)
			return fight("Get", { battleId = battleId })
		end,
		submitPrimary = function(request)
			return fight("Primary", request)
		end,
		submitSecondary = function(request)
			return fight("Secondary", request)
		end,
		submitQteCheck = function(request)
			return fight("Check", request)
		end,
		setQteMode = function(request)
			return fight("Mode", request)
		end,
		onFightChanged = function(listener)
			nextListener += 1
			local key = nextListener
			listeners[key] = listener
			return function()
				listeners[key] = nil
			end
		end,
	}
end

local TutorialConnection = {}

function TutorialConnection.connect(): Connection
	local folder = ReplicatedStorage.Shared:WaitForChild(RemoteContract.FolderName, REMOTE_WAIT_SECONDS)
	if folder then
		return remoteConnection(folder)
	end
	warn("[PBA] TutorialRemotes not found. Playing the tutorial offline.")
	return mockConnection()
end

return TutorialConnection
