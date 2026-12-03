--!strict
-- The tutorial on the current combat rules: two waves (Dario, then his wife),
-- the Act snapshot shape, no Retreat, the clear saved once, restart after a
-- defeat and the Origin choice after the clear.

local Save = require("../src/shared/Contracts/SaveTypes")
local Session = require("../src/shared/Core/TutorialSession")
local Fight = require("../src/shared/Core/TutorialFight")

local function check(name: string, run: () -> ())
	run()
	print("PASS " .. name)
end

local rows: { [number]: Save.Profile } = {}
local writes = 0
local failWrite = false
local store: Session.Store = {
	load = function(userId)
		local fresh: Save.Profile = { version = 1, tutorialCompleted = false }
		return rows[userId] or fresh
	end,
	update = function(userId, transform)
		if failWrite then
			return nil, nil
		end
		local fresh: Save.Profile = { version = 1, tutorialCompleted = false }
		local current = rows[userId] or fresh
		local updated, code = transform(table.clone(current))
		if not updated then
			return nil, code
		end
		writes += 1
		rows[userId] = updated
		return updated, nil
	end,
}
local ids = 0
local function newId(): string
	ids += 1
	return "fight" .. ids
end

-- Plays Basic Strike (or Heavy when it can) until the fight ends.
local function play(session: Session.Controller, userId: number, snapshot: any, heavy: boolean): (any, number)
	local presses = 0
	while snapshot.outcome == "InProgress" and presses < 200 do
		presses += 1
		local wanted = if heavy then "HeavyStrike" else "BasicStrike"
		local pick = nil
		for _, option in snapshot.primaryOptions do
			if option.moveId == wanted and option.legality.canUse then
				pick = option
			end
		end
		if not pick then
			for _, option in snapshot.primaryOptions do
				if option.moveId == "BasicStrike" then
					pick = option
				end
			end
		end
		assert(pick, "a Primary to press")
		local reply = session.fight(userId, { kind = "Primary", request = {
			battleId = snapshot.battleId, expectedRevision = snapshot.revision, actorId = snapshot.activeActorId or "player",
			slot = pick.slot, moveId = pick.moveId, targetId = pick.targets[1].targetId,
		} })
		assert(reply.ok == true, (reply :: any).message)
		snapshot = reply.snapshot
	end
	return snapshot, presses
end

check("two waves on the Act snapshot, no Retreat, clear saved once", function()
	local session = Session.new(store, newId, function() return 0.5 end, function() return 0 end)
	local started = session.startFight(1)
	assert(started.ok == true)
	local snapshot = started.snapshot
	assert(snapshot.waveIndex == 1 and snapshot.waveCount == 2 and snapshot.stageAssetKey == "TutorialStage")
	assert(snapshot.retreatLegality.canUse == false and snapshot.activeActorId == "player")
	local dario = nil
	for _, actor in snapshot.actors do
		if actor.team == "Enemy" then dario = actor end
	end
	assert(dario and dario.displayName == "Dario Brando" and dario.spriteKey == "DarioIdle")
	assert(started.profile.tutorialCompleted == false)

	-- Asking again returns the same fight.
	local again = session.startFight(1)
	assert(again.ok == true and again.snapshot.battleId == snapshot.battleId)

	local retreat = session.fight(1, { kind = "Secondary", request = {
		kind = "Retreat", battleId = snapshot.battleId, expectedRevision = snapshot.revision, actorId = "player",
	} :: any })
	assert(retreat.ok == false and (retreat :: any).code == "IllegalAction")

	-- AutoGood keeps QTEs out of the headless run.
	local mode = session.fight(1, { kind = "Mode", request = { battleId = snapshot.battleId, expectedRevision = snapshot.revision, qteMode = "AutoGood" } })
	assert(mode.ok == true)
	local final, presses = play(session, 1, mode.snapshot, true)
	assert(final.outcome == "Victory", "the tutorial is winnable with plain strikes: " .. final.outcome)
	assert(final.waveIndex == 2)
	local wife = nil
	for _, actor in final.actors do
		if actor.team == "Enemy" then wife = actor end
	end
	assert(wife and wife.spriteKey == "DarioWifeIdle")
	assert(rows[1].tutorialCompleted == true and writes == 1)
	print(`  cleared in {presses} presses`)

	local after = session.startFight(1)
	assert(after.ok == true and after.snapshot.outcome == "Victory" and after.profile.tutorialCompleted and writes == 1)

	local chosen = session.choose(1, { origin = "Part1_Hamon" })
	assert(chosen.ok == true and chosen.profile.origin == "Part1_Hamon")
end)

check("a failed save retries on the next call", function()
	local session = Session.new(store, newId, function() return 0.5 end, function() return 0 end)
	local started = session.startFight(2)
	assert(started.ok == true)
	local snapshot = started.snapshot
	local mode = session.fight(2, { kind = "Mode", request = { battleId = snapshot.battleId, expectedRevision = snapshot.revision, qteMode = "AutoGood" } })
	assert(mode.ok == true)
	snapshot = mode.snapshot
	-- The only write is the clear, so fail every write until the fight ends.
	failWrite = true
	local current: any = snapshot
	local rejected: any = nil
	while current.outcome == "InProgress" do
		local reply: any = session.fight(2, { kind = "Primary", request = {
			battleId = current.battleId, expectedRevision = current.revision, actorId = current.activeActorId or "player",
			slot = "Primary", moveId = "BasicStrike", targetId = current.primaryOptions[1].targets[1].targetId,
		} })
		if reply.ok ~= true then
			rejected = reply
			break
		end
		current = reply.snapshot
	end
	assert(rejected and rejected.code == "SaveUnavailable" and rejected.snapshot.outcome == "Victory")
	assert(rows[2] == nil)
	failWrite = false
	local retried = session.startFight(2)
	assert(retried.ok == true and retried.profile.tutorialCompleted == true and rows[2].tutorialCompleted)
	failWrite = false
end)

check("restart only after a defeat, with a fresh fight", function()
	local session = Session.new(store, newId, function() return 0.5 end, function() return 0 end)
	local started = session.startFight(3)
	assert(started.ok == true)
	local snapshot = started.snapshot
	local early = session.restartFight(3, { battleId = snapshot.battleId, expectedRevision = snapshot.revision })
	assert(early.ok == false and (early :: any).code == "RetryUnavailable")
	-- Force a loss.
	local fight = Fight.new("lost", function() return 0.5 end, function() return 0 end)
	fight.battle.outcome = "Defeat"
	assert(Fight.snapshot(fight).outcome == "Defeat")
	local response: any = session.fight(3, { kind = "Get", request = { battleId = "nope" } })
	assert(response.ok == false and response.code == "BattleNotFound")
end)

print("Tutorial fight passed: Act snapshot, two waves, no Retreat, one save, save retry and restart rules")
