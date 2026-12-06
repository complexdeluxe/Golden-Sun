--!strict
-- Server-side defence rings, the input lockout during any QTE, damage ranges
-- with crit scaling, and manual target selection.

local Battle = require("../src/shared/Core/BlackSabbathBattle")
local Math = require("../src/shared/Core/SandboxMath")
local Combat = require("../src/shared/Contracts/CombatTypes")
local Remote = require("../src/shared/Contracts/RemoteContract")
local MoveCatalog = require("../src/shared/Data/MoveCatalogData")
local TutorialFight = require("../src/shared/Core/TutorialFight")

local function check(name: string, run: () -> ())
	run()
	print("PASS " .. name)
end

local now = 0
local roll = 0.5

local function thug(id: string, hp: number?): Battle.ActOpponent
	return { id = id, label = "Thug " .. id, jabLabel = "Jab", heavyLabel = "Haymaker", hp = hp or 400, jabPower = 10, heavyPower = 16 }
end

local function fight(opponents: { Battle.ActOpponent }?): Battle.State
	now, roll = 100, 0.5
	local group = opponents or { thug("a") }
	return Battle.newActEncounter("defend", {
		level = 5, act = 1, opponent = group[1], opponents = group, stock = { MineralWater = 2 },
		physicalBonus = 0, focus = 0, playerMoves = MoveCatalog.Universal,
	}, function() return roll end, function() return now end)
end

local function ok(reply: Remote.SandboxResponse): Combat.SandboxSnapshot
	assert(reply.ok, if reply.ok then "" else reply.message)
	return reply.snapshot
end

local function strike(state: Battle.State, target: string): Remote.SandboxResponse
	return Battle.submitPrimary(state, {
		battleId = state.id, expectedRevision = state.revision, actorId = "player", slot = "Primary",
		moveId = "BasicStrike", targetId = target,
	})
end

local function defensePrompt(snapshot: Combat.SandboxSnapshot): (Combat.QtePrompt, Combat.DefensePrompt, Combat.ManualQteCheck)
	local prompt = assert(snapshot.qtePrompt, "expected a defence prompt")
	assert(prompt.mode == "Manual", "defence prompts are Manual rings")
	return prompt, assert(prompt.defense, "expected prompt.defense"), prompt.checks[1]
end

local function press(state: Battle.State, prompt: Combat.QtePrompt): Remote.SandboxResponse
	return Battle.submitCheck(state, { battleId = state.id, challengeId = prompt.id, checkIndex = 1, input = "Confirm" })
end

local function lastEvent(snapshot: Combat.SandboxSnapshot, kind: string): Combat.SandboxLogEvent?
	for i = #snapshot.log, 1, -1 do
		if snapshot.log[i].kind == kind then return snapshot.log[i] end
	end
	return nil
end

local function hpOf(snapshot: Combat.SandboxSnapshot, id: string): number
	for _, actor in snapshot.actors do
		if actor.id == id then return actor.hp end
	end
	error("no actor " .. id)
end

-- Plays the player's strike and returns the snapshot paused on the thug's jab.
local function toDefense(state: Battle.State): Combat.SandboxSnapshot
	local snapshot = ok(strike(state, "a"))
	assert(snapshot.activeActorId == nil, "nobody acts while an enemy attack waits on the ring")
	return snapshot
end

check("enemy attacks pause on a telegraphed server-side defence ring", function()
	local state = fight()
	local snapshot = toDefense(state)
	local prompt, defense, ring = defensePrompt(snapshot)
	assert(defense.attackerId == "a" and defense.targetId == "player" and defense.label == "Jab")
	assert(defense.telegraphAtServerTime == now and ring.approachStartsAtServerTime > now, "the ring starts after the telegraph")
	assert(ring.opensAtServerTime < defense.dodgeOpensAtServerTime and defense.dodgeClosesAtServerTime < ring.closesAtServerTime)
	assert(defense.blockOnly == false and defense.blockDamageFraction == 0.5)
	local telegraph = assert(lastEvent(snapshot, "Telegraph"))
	assert(telegraph.actorId == "a" and telegraph.targetId == "player")
	assert(Battle.nextDeadline(state) == ring.closesAtServerTime + 0.15)
	assert(prompt.nextCheckIndex == 1)
end)

check("no Primary, Secondary, Retreat or mode change while a defence ring is open", function()
	local state = fight()
	local snapshot = toDefense(state)
	for _, option in snapshot.primaryOptions do assert(not option.legality.canUse) end
	local primary = strike(state, "a")
	assert(not primary.ok and primary.code == "QtePending")
	local endTurn = Battle.submitSecondary(state, { battleId = state.id, expectedRevision = state.revision, actorId = "player", kind = "EndTurn" })
	assert(not endTurn.ok and endTurn.code == "QtePending")
	local water: Remote.SandboxSecondaryRequest = {
		battleId = state.id, expectedRevision = state.revision, actorId = "player", kind = "UseBeltItem",
		itemId = "MineralWater" :: Combat.BeltItemId, targetId = "player",
	}
	local item = Battle.submitSecondary(state, water)
	assert(not item.ok and item.code == "QtePending")
	local retreat = Battle.attemptFlagRetreat(state, { battleId = state.id, expectedRevision = state.revision }, "player")
	assert(not retreat.ok and retreat.code == "QtePending")
	local mode = Battle.setQteMode(state, { battleId = state.id, expectedRevision = state.revision, qteMode = "AutoGood" })
	assert(not mode.ok and mode.code == "QtePending")
end)

check("no Primary or Secondary while an offensive ring is open", function()
	local state = fight()
	local heavy = ok(Battle.submitPrimary(state, {
		battleId = state.id, expectedRevision = state.revision, actorId = "player", slot = "Primary",
		moveId = "HeavyStrike", targetId = "a",
	}))
	local prompt = assert(heavy.qtePrompt)
	assert(prompt.mode == "Manual" and prompt.defense == nil)
	local again = strike(state, "a")
	assert(not again.ok and again.code == "QtePending")
	local endTurn = Battle.submitSecondary(state, { battleId = state.id, expectedRevision = state.revision, actorId = "player", kind = "EndTurn" })
	assert(not endTurn.ok and endTurn.code == "QtePending")
end)

check("a press in the dodge window avoids the hit and builds Resolve", function()
	local state = fight()
	local snapshot = toDefense(state)
	local before = hpOf(snapshot, "player")
	local prompt, defense = defensePrompt(snapshot)
	now = (defense.dodgeOpensAtServerTime + defense.dodgeClosesAtServerTime) / 2
	local after = ok(press(state, prompt))
	assert(hpOf(after, "player") == before)
	local dodged = assert(lastEvent(after, "Dodged"))
	assert(dodged.defenseGrade == "Dodge" and dodged.actorId == "a")
	assert(after.qtePrompt == nil and after.activeActorId == "player", "the next turn starts once the hit resolves")
	assert(after.actors[1].resolve > 0)
end)

check("a press in the outer window blocks half the hit", function()
	local full = fight()
	local missSnap = toDefense(full)
	local missBefore = hpOf(missSnap, "player")
	local _, _, missRing = defensePrompt(missSnap)
	now = missRing.closesAtServerTime + 0.16
	assert(Battle.expireChecks(full))
	local missed = Battle.snapshot(full)
	local fullDamage = missBefore - hpOf(missed, "player")
	assert(fullDamage > 0 and assert(lastEvent(missed, "Damage")).defenseGrade == "Miss")

	local state = fight()
	local snapshot = toDefense(state)
	local before = hpOf(snapshot, "player")
	local prompt, defense, ring = defensePrompt(snapshot)
	now = (ring.opensAtServerTime + defense.dodgeOpensAtServerTime) / 2
	local after = ok(press(state, prompt))
	local blocked = before - hpOf(after, "player")
	assert(assert(lastEvent(after, "Damage")).defenseGrade == "Block")
	assert(blocked == math.max(1, math.floor(fullDamage * 0.5)), `block {blocked} vs full {fullDamage}`)
end)

check("an early press during the approach is a miss", function()
	local state = fight()
	local snapshot = toDefense(state)
	local prompt, _, ring = defensePrompt(snapshot)
	now = ring.approachStartsAtServerTime - 0.01
	local early = press(state, prompt)
	assert(not early.ok and early.code == "InvalidCheck", "presses before the ring appears are ignored")
	now = ring.approachStartsAtServerTime + 0.01
	local after = ok(press(state, prompt))
	assert(assert(lastEvent(after, "Damage")).defenseGrade == "Miss")
end)

check("block-only attacks turn a perfect press into a Block", function()
	local state = fight()
	-- Torment marks attacks block-only on the intent; strike until one lands.
	local snapshot: Combat.SandboxSnapshot? = nil
	for _ = 1, 6 do
		for _, intent in state.intents do intent.blockOnly = true end
		local reply = ok(strike(state, "a"))
		if reply.qtePrompt then
			snapshot = reply
			break
		end
	end
	local prompt, defense = defensePrompt(assert(snapshot))
	assert(defense.blockOnly)
	now = (defense.dodgeOpensAtServerTime + defense.dodgeClosesAtServerTime) / 2
	local after = ok(press(state, prompt))
	assert(assert(lastEvent(after, "Damage")).defenseGrade == "Block")
end)

check("two enemies queue their rings one after the other", function()
	local state = fight({ thug("a"), thug("b") })
	local back_to_back = false
	for _ = 1, 8 do
		local snapshot = ok(strike(state, "a"))
		local previous: string? = nil
		while snapshot.qtePrompt do
			local _, defense = defensePrompt(snapshot)
			if previous and previous ~= defense.attackerId then back_to_back = true end
			previous = defense.attackerId
			now = assert(Battle.nextDeadline(state)) + 0.01
			assert(Battle.expireChecks(state))
			snapshot = Battle.snapshot(state)
		end
		assert(snapshot.activeActorId == "player")
		if back_to_back then break end
	end
	assert(back_to_back, "both foes should land rings in the same round")
end)

check("AutoGood keeps enemy attacks instant", function()
	local state = fight()
	ok(Battle.setQteMode(state, { battleId = state.id, expectedRevision = state.revision, qteMode = "AutoGood" }))
	local snapshot = ok(strike(state, "a"))
	assert(snapshot.qtePrompt == nil and snapshot.activeActorId == "player")
end)

check("damage rolls inside a min-max range with Focus-scaled crits", function()
	local hit: Math.DamageInput = { raw = 100, defense = 0, armor = 0, act = 1 }
	local low, high = Math.damageRange(hit)
	assert(low < Math.damage(hit) and Math.damage(hit) < high)
	assert(low == math.floor(100 * (1 - Math.DamageSpread)) and high == math.floor(100 * (1 + Math.DamageSpread)))
	local lowRoll = table.clone(hit); lowRoll.roll = 0
	local highRoll = table.clone(hit); highRoll.roll = 1
	assert(Math.damage(lowRoll) == low and Math.damage(highRoll) == high)
	assert(Math.critMultiplier(0) == 1.5 and Math.critMultiplier(30) > 1.5 and Math.critMultiplier(999) == 2)
	local crit = table.clone(hit); crit.critical = true; crit.critMultiplier = Math.critMultiplier(60)
	assert(Math.damage(crit) == math.floor(100 * 1.7))

	-- Live hits land inside the range the HUD previews.
	local state = fight()
	ok(Battle.setQteMode(state, { battleId = state.id, expectedRevision = state.revision, qteMode = "AutoGood" }))
	local snapshot = Battle.snapshot(state)
	local option = snapshot.primaryOptions[1]
	assert(option.moveId == "BasicStrike")
	local odds = option.targets[1]
	local minimum, maximum = assert(odds.damageMin), assert(odds.damageMax)
	assert(minimum < maximum)
	for _, value in { 0.11, 0.3, 0.7, 0.95 } do
		roll = value
		local reply = ok(strike(state, "a"))
		local damage = assert(lastEvent(reply, "Damage"))
		if damage.actorId == "player" and not damage.critical then
			assert(damage.amount and damage.amount >= minimum and damage.amount <= maximum,
				`damage {damage.amount} outside {minimum}-{maximum}`)
		end
	end
end)

check("single-target attacks hit the foe the player picks", function()
	local state = fight({ thug("a"), thug("b") })
	ok(Battle.setQteMode(state, { battleId = state.id, expectedRevision = state.revision, qteMode = "AutoGood" }))
	local snapshot = Battle.snapshot(state)
	local targets = snapshot.primaryOptions[1].targets
	assert(#targets == 2 and targets[2].targetId == "b")
	local beforeA, beforeB = hpOf(snapshot, "a"), hpOf(snapshot, "b")
	local after = ok(strike(state, "b"))
	assert(hpOf(after, "a") == beforeA and hpOf(after, "b") < beforeB)
	local bad = strike(state, "nobody")
	assert(not bad.ok and bad.code == "IllegalAction")
end)

check("the tutorial fight uses the same defence lockout", function()
	now = 50
	local tutorial = TutorialFight.new("tut", function() return 0.5 end, function() return now end)
	local start = TutorialFight.snapshot(tutorial)
	local reply = TutorialFight.apply(tutorial, { kind = "Primary", request = {
		battleId = start.battleId, expectedRevision = start.revision, actorId = "player", slot = "Primary",
		moveId = "BasicStrike", targetId = start.primaryOptions[1].targets[1].targetId,
	} })
	assert(reply.ok)
	local paused = reply.snapshot
	local prompt = assert(paused.qtePrompt)
	assert(prompt.mode == "Manual" and prompt.defense and paused.activeActorId == nil)
	local blocked = TutorialFight.apply(tutorial, { kind = "Primary", request = {
		battleId = paused.battleId, expectedRevision = paused.revision, actorId = "player", slot = "Primary",
		moveId = "BasicStrike", targetId = "dario",
	} })
	assert(not blocked.ok and blocked.code == "QtePending")
	now = assert(TutorialFight.nextDeadline(tutorial)) + 0.01
	assert(TutorialFight.expireChecks(tutorial))
	assert(TutorialFight.snapshot(tutorial).activeActorId == "player")
end)

print("Combat defence rings, QTE lockout, damage ranges and targeting passed")
