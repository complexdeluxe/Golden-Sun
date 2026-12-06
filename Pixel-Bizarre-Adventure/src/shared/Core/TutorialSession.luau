--!strict

local Combat = require("../Contracts/CombatTypes")
local Remote = require("../Contracts/RemoteContract")
local Save = require("../Contracts/SaveTypes")
local Engine = require("./CombatEngine")
local Progress = require("./TutorialProgress")
local Fight = require("./TutorialFight")

export type Store = {
	load: (userId: number) -> Save.Profile?,
	-- Returns the committed profile, or nil with an optional domain rejection.
	update: (userId: number, transform: (Save.Profile) -> (Save.Profile?, Remote.ErrorCode?)) -> (Save.Profile?, Remote.ErrorCode?),
}

type Session = {
	profile: Save.Profile,
	battle: Engine.Battle,
	-- The tutorial on the current combat rules, once started.
	fight: Fight.Fight?,
}

local function rejected(code: Remote.ErrorCode, message: string, session: Session?): Remote.Rejected
	return {
		ok = false,
		code = code,
		message = message,
		snapshot = if session then Engine.snapshot(session.battle) else nil,
	}
end

local function response(session: Session): Remote.TutorialResponse
	return { ok = true, snapshot = Engine.snapshot(session.battle), profile = table.clone(session.profile) }
end

export type Controller = {
	read start: (number) -> Remote.TutorialResponse,
	read submit: (number, Combat.ActionRequest) -> Remote.TutorialResponse,
	read retry: (number, Remote.RetryTutorialRequest) -> Remote.TutorialResponse,
	read choose: (number, Remote.ChooseOriginRequest) -> Remote.ChooseOriginResponse,
	read remove: (number) -> (),
	read startFight: (number) -> Remote.TutorialFightResponse,
	read restartFight: (number, Remote.RestartTutorialFightRequest) -> Remote.TutorialFightResponse,
	read fight: (number, Fight.Command) -> Remote.TutorialFightResponse,
	-- The open fight's next QTE ring deadline, for the server's timer.
	read nextCheck: (number) -> (string?, number?),
	-- Misses the rings whose windows closed. Nil when nothing changed.
	read expireChecks: (number, string) -> Remote.TutorialFightResponse?,
}

local function new(store: Store, newId: () -> string, random: (() -> number)?, clock: (() -> number)?): Controller
	local sessions: { [number]: Session } = {}

	local function start(userId: number): Remote.TutorialResponse
		local existing = sessions[userId]
		if existing then
			if not existing.profile.tutorialCompleted then
				local fresh = store.load(userId)
				if fresh then
					existing.profile = fresh
					if fresh.tutorialCompleted then
						existing.battle.outcome = "Victory"
					end
				end
			end
			return response(existing)
		end

		local profile = store.load(userId)
		if not profile then
			return rejected("SaveUnavailable", "Your profile could not be loaded. Try again.", nil)
		end
		local battle = Engine.new(newId())
		if profile.tutorialCompleted then
			battle.outcome = "Victory"
			table.insert(battle.log, { turn = 1, kind = "Outcome" :: "Outcome", message = "Tutorial already complete." })
		end
		local session: Session = { profile = profile, battle = battle, fight = nil }
		sessions[userId] = session
		return response(session)
	end

	local function submit(userId: number, request: Combat.ActionRequest): Remote.TutorialResponse
		local session = sessions[userId]
		if not session or request.battleId ~= session.battle.id then
			return rejected("BattleNotFound", "Open the current tutorial battle.", session)
		end
		if request.expectedRevision ~= session.battle.revision then
			return rejected("StaleRevision", "The battle has advanced. Check the updated turn.", session)
		end
		local staged, reason = Engine.apply(session.battle, request)
		if not staged then
			return rejected("IllegalAction", reason or "Select an available action.", session)
		end

		if staged.outcome == "Victory" and not session.profile.tutorialCompleted then
			local committed = store.update(userId, function(profile)
				return Progress.complete(profile), nil
			end)
			if not committed then
				return rejected("SaveUnavailable", "Victory could not be saved. Try this action again.", session)
			end
			session.profile = committed
		end
		session.battle = staged
		return response(session)
	end

	local function retry(userId: number, request: Remote.RetryTutorialRequest): Remote.TutorialResponse
		local session = sessions[userId]
		if not session or request.battleId ~= session.battle.id then
			return rejected("BattleNotFound", "Open the current tutorial battle.", session)
		end
		if request.expectedRevision ~= session.battle.revision then
			return rejected("StaleRevision", "The battle has advanced.", session)
		end
		if session.battle.outcome ~= "Defeat" then
			return rejected("RetryUnavailable", "Retry is available after a defeat.", session)
		end
		session.battle = Engine.new(newId())
		return response(session)
	end

	local function choose(userId: number, request: Remote.ChooseOriginRequest): Remote.ChooseOriginResponse
		local session = sessions[userId]
		local profile = if session then session.profile else store.load(userId)
		if profile and not profile.tutorialCompleted then
			local fresh = store.load(userId)
			if fresh then
				profile = fresh
				if session then
					session.profile = fresh
				end
			end
		end
		if not profile or not profile.tutorialCompleted then
			return rejected("TutorialIncomplete", "Win the tutorial before choosing an origin.", session)
		end
		if profile.origin == request.origin then
			return { ok = true, profile = table.clone(profile) }
		end
		if profile.origin then
			return rejected("OriginAlreadyChosen", "This profile already has an origin.", session)
		end
		local committed, code = store.update(userId, function(currentProfile)
			return Progress.choose(currentProfile, request.origin)
		end)
		if not committed then
			if code == "OriginAlreadyChosen" then
				return rejected(code, "This profile already has an origin.", session)
			end
			return rejected("SaveUnavailable", "Your origin could not be saved. Try again.", session)
		end
		if session then
			session.profile = committed
		end
		return { ok = true, profile = table.clone(committed) }
	end

	local roll = random or function() return math.random() end
	local now = clock or os.clock

	local function load(userId: number): Session?
		local existing = sessions[userId]
		if existing then
			return existing
		end
		local profile = store.load(userId)
		if not profile then
			return nil
		end
		local battle = Engine.new(newId())
		if profile.tutorialCompleted then
			battle.outcome = "Victory"
		end
		local session: Session = { profile = profile, battle = battle, fight = nil }
		sessions[userId] = session
		return session
	end

	local function fightRejected(code: Remote.SandboxErrorCode, message: string, fight: Fight.Fight?): Remote.TutorialFightResponse
		return { ok = false, code = code, message = message, snapshot = if fight then Fight.snapshot(fight) else nil }
	end

	-- Saves the tutorial clear once the last wave falls. A failed save keeps the
	-- Victory on screen; the next call tries again.
	local function settle(session: Session, fight: Fight.Fight, userId: number): Remote.TutorialFightResponse
		if fight.battle.outcome == "Victory" and not session.profile.tutorialCompleted then
			local committed = store.update(userId, function(profile)
				return Progress.complete(profile), nil
			end)
			if not committed then
				return fightRejected("SaveUnavailable", "Victory could not be saved. Trying again...", fight)
			end
			session.profile = committed
		end
		return { ok = true, snapshot = Fight.snapshot(fight), profile = table.clone(session.profile) }
	end

	local function startFight(userId: number): Remote.TutorialFightResponse
		local session = load(userId)
		if not session then
			return fightRejected("SaveUnavailable", "Your profile could not be loaded. Try again.", nil)
		end
		local open = session.fight
		if not open or open.battle.outcome == "Defeat" then
			open = Fight.new(newId(), roll, now)
			session.fight = open
		end
		return settle(session, open :: Fight.Fight, userId)
	end

	local function restartFight(userId: number, request: Remote.RestartTutorialFightRequest): Remote.TutorialFightResponse
		local session = sessions[userId]
		local open = if session then session.fight else nil
		if not session or not open or open.id ~= request.battleId then
			return fightRejected("BattleNotFound", "Open the current tutorial fight.", open)
		end
		if open.battle.revision ~= request.expectedRevision then
			return fightRejected("StaleRevision", "The fight has advanced.", open)
		end
		if open.battle.outcome ~= "Defeat" then
			return fightRejected("RetryUnavailable", "Retry is available after a defeat.", open)
		end
		local fresh = Fight.new(newId(), roll, now)
		session.fight = fresh
		return settle(session, fresh, userId)
	end

	local function fight(userId: number, command: Fight.Command): Remote.TutorialFightResponse
		local session = sessions[userId]
		local open = if session then session.fight else nil
		if not session or not open or open.id ~= command.request.battleId then
			return fightRejected("BattleNotFound", "Open the current tutorial fight.", open)
		end
		local reply = Fight.apply(open, command)
		if reply.ok ~= true then
			local raw = reply :: any
			return { ok = false, code = raw.code, message = raw.message, snapshot = raw.snapshot }
		end
		return settle(session, open, userId)
	end

	local function nextCheck(userId: number): (string?, number?)
		local session = sessions[userId]
		local open = if session then session.fight else nil
		if not open then
			return nil, nil
		end
		local deadline = Fight.nextDeadline(open)
		return if deadline then open.id else nil, deadline
	end

	local function expireChecks(userId: number, battleId: string): Remote.TutorialFightResponse?
		local session = sessions[userId]
		local open = if session then session.fight else nil
		if not session or not open or open.id ~= battleId or not Fight.expireChecks(open) then
			return nil
		end
		return settle(session, open, userId)
	end

	return table.freeze({
		start = start,
		submit = submit,
		retry = retry,
		choose = choose,
		remove = function(userId: number) sessions[userId] = nil end,
		startFight = startFight,
		restartFight = restartFight,
		fight = fight,
		nextCheck = nextCheck,
		expireChecks = expireChecks,
	})
end

return table.freeze({ new = new })
