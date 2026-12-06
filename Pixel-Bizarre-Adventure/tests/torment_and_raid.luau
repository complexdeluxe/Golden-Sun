--!strict
-- Difficulty rework: Normal Flags at the old Hard baseline, shared Torment
-- levels, and Raid bosses with multi-ring heavies.

local ActBattle = require("../src/shared/Core/CampaignActBattle")
local Battle = require("../src/shared/Core/BlackSabbathBattle")
local Combat = require("../src/shared/Contracts/CombatTypes")
local Remote = require("../src/shared/Contracts/RemoteContract")

local function check(name: string, run: () -> ())
	run()
	print("PASS " .. name)
end

local now = 0
local function clock(): number return now end

local function flag(torment: number?, mult: number?): ActBattle.Fight
	now = 0
	return ActBattle.new({ battleId = "t", nodeId = "F1", mode = "Replay", act = 2 },
		"Part3_Stand", 12, {}, 0, 0, nil, function() return 0.5 end, clock, nil, nil, nil, mult, torment)
end

local function bossHp(fight: ActBattle.Fight): number
	return fight.waves[1][1].hp or 0
end

check("Torment scales stats, windows and drops, and clamps", function()
	local zero = ActBattle.torment(0)
	assert(zero.statScale == 1 and zero.defenseWindowScale == 1 and zero.rules.blockOnlyHeavies == nil)
	local five = ActBattle.torment(5)
	assert(five.statScale == 2.25 and math.abs(five.defenseWindowScale - 0.7) < 1e-9)
	assert(five.rules.blockOnlyHeavies and five.rules.uninterruptibleHeavies and (five.rules.blockOnlyJabChance or 0) > 0)
	assert(ActBattle.torment(99).level == ActBattle.MaxTorment and ActBattle.torment(-3).level == 0)
	assert(ActBattle.torment(10).defenseWindowScale == 0.45)
	assert(ActBattle.tormentDropChance(10, 0) == 10 and ActBattle.tormentDropChance(10, 4) == 16)
	assert(ActBattle.tormentDropChance(2, 4, true) == 2 * 1.6 + 2 and ActBattle.tormentDropChance(90, 10) == 100)
end)

check("Normal Flags fight at the old Hard numbers", function()
	local normal = flag(0, 1)
	local hard = flag(0, 1.2)
	assert(bossHp(normal) == bossHp(hard), "Normal is the old Hard")
	assert(bossHp(normal) == math.round((36 + 12 * 2) * 1.2))
	-- Act 1's authored openers keep their numbers.
	local opener = ActBattle.new({ battleId = "o", nodeId = "F1", mode = "Replay", act = 1 },
		"Part3_Stand", 1, {}, 0, 0, nil, function() return 0.5 end, clock)
	assert(opener.battle.enemyRules == nil)
end)

check("Torment stacks on Normal and sets block-only rules", function()
	local normal = flag(0)
	local tormented = flag(3)
	assert(bossHp(tormented) == math.round((36 + 12 * 2) * 1.2 * 1.75), `hp {bossHp(tormented)}`)
	assert(tormented.tormentLevel == 3 and tormented.battle.defenseWindowScale == ActBattle.torment(3).defenseWindowScale)
	assert(normal.battle.enemyRules == nil)
	-- Play rounds until a heavy windup shows: it must be block-only.
	local state = tormented.battle
	local reply = Battle.setQteMode(state, { battleId = state.id, expectedRevision = state.revision, qteMode = "AutoGood" })
	assert(reply.ok)
	local sawHeavy = false
	for _ = 1, 8 do
		for _, intent in state.intents do
			if intent.telegraphKind == "Heavy" then
				sawHeavy = true
				assert(intent.blockOnly == true, "Torment heavies are block-only")
			end
		end
		if sawHeavy then break end
		Battle.submitPrimary(state, {
			battleId = state.id, expectedRevision = state.revision, actorId = "player", slot = "Primary", moveId = "Defend", targetId = "player",
		})
	end
	assert(sawHeavy)
	local four = flag(4).battle
	assert(four.enemyRules and four.enemyRules.uninterruptibleHeavies)
end)

local function bossFight(mult: number): ActBattle.Fight
	now = 0
	return ActBattle.new({ battleId = "raid", nodeId = "Castle", mode = "FirstClear", act = 1 },
		"Part1_Hamon", 20, {}, 0, 0, nil, function() return 0.5 end, clock, nil, nil, nil, mult)
end

local function ok(reply: Remote.SandboxResponse): Combat.SandboxSnapshot
	assert(reply.ok, if reply.ok then "" else reply.message)
	return reply.snapshot
end

-- Defends until the boss heavy opens a multi-ring prompt, then returns it.
local function toBossHeavy(fight: ActBattle.Fight): Combat.SandboxSnapshot
	local state = fight.battle
	for _ = 1, 20 do
		local snapshot = Battle.snapshot(state)
		local prompt = snapshot.qtePrompt
		if prompt and prompt.mode == "Manual" and prompt.defense and #prompt.checks > 1 then return snapshot end
		if prompt then
			now = assert(Battle.nextDeadline(state)) + 0.01
			Battle.expireChecks(state)
		else
			ok(Battle.submitPrimary(state, {
				battleId = state.id, expectedRevision = state.revision, actorId = "player", slot = "Primary",
				moveId = "Defend", targetId = "player",
			}))
		end
	end
	error("no boss heavy")
end

local function pressAll(fight: ActBattle.Fight, snapshot: Combat.SandboxSnapshot, pick: (index: number, ring: Combat.ManualQteCheck, dodge: Combat.DodgeWindow) -> number?): Combat.SandboxSnapshot
	local state = fight.battle
	local prompt = assert(snapshot.qtePrompt)
	assert(prompt.mode == "Manual")
	local defense = assert(prompt.defense)
	local windows = assert(defense.dodgeWindows)
	local last = snapshot
	for index, ring in prompt.checks do
		local at = pick(index, ring, windows[index])
		if at then
			now = at
			last = ok(Battle.submitCheck(state, { battleId = state.id, challengeId = prompt.id, checkIndex = index, input = "Confirm" }))
		else
			now = ring.closesAtServerTime + 0.16
			assert(Battle.expireChecks(state))
			last = Battle.snapshot(state)
		end
	end
	return last
end

local function lastDefense(snapshot: Combat.SandboxSnapshot): Combat.DefenseGrade?
	for i = #snapshot.log, 1, -1 do
		local event = snapshot.log[i]
		if event.defenseGrade then return event.defenseGrade end
	end
	return nil
end

check("Raid settings map to Easy / Medium / Hard", function()
	assert(ActBattle.raidDifficulty(1) == "Easy" and ActBattle.raidDifficulty(1.2) == "Medium" and ActBattle.raidDifficulty(1.45) == "Hard")
	assert(ActBattle.raid("Hard").rules.bossHeavyChecks == 3 and ActBattle.raid("Easy").rules.bossHeavyChecks == 1)
	assert(bossHp(bossFight(1.45)) > bossHp(bossFight(1)))
end)

check("Hard Raid boss heavies ask for three rings", function()
	local fight = bossFight(1.45)
	local snapshot = toBossHeavy(fight)
	local prompt = assert(snapshot.qtePrompt)
	assert(prompt.mode == "Manual")
	assert(#prompt.checks == 3 and prompt.checks[2].approachStartsAtServerTime > prompt.checks[1].closesAtServerTime)
	-- Block every ring (Hard heavies are block-only anyway).
	local after = pressAll(fight, snapshot, function(_, ring, _) return (ring.opensAtServerTime + ring.overlapAtServerTime) / 2 end)
	assert(lastDefense(after) == "Block")

	local missed = bossFight(1.45)
	local missedSnap = toBossHeavy(missed)
	local result = pressAll(missed, missedSnap, function(index, ring, _)
		if index == 2 then return nil end
		return ring.overlapAtServerTime
	end)
	assert(lastDefense(result) == "Miss", "one missed ring lets the heavy land")
end)

check("Medium Raid: two perfect rings dodge", function()
	local fight = bossFight(1.2)
	local snapshot = toBossHeavy(fight)
	assert(#assert(snapshot.qtePrompt).checks == 2)
	local after = pressAll(fight, snapshot, function(_, _, dodge) return (dodge.opensAtServerTime + dodge.closesAtServerTime) / 2 end)
	assert(lastDefense(after) == "Dodge")
end)

print("Torment, Normal baseline and Raid boss rings passed")
