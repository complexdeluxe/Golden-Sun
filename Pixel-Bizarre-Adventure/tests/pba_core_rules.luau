--!strict

local ActBattle = require("../src/shared/Core/CampaignActBattle")
local Battle = require("../src/shared/Core/BlackSabbathBattle")
local Moves = require("../src/shared/Data/MoveCatalogData")
local Builds = require("../src/shared/Data/BuildCatalogData")
local Campaign = require("../src/shared/Core/CampaignSession")
local Profile = require("../src/shared/Core/CampaignProfile")
local Slots = require("../src/shared/Core/CharacterSlotStore")
local Bloodlines = require("../src/shared/Core/BloodlineRoll")
local Flags = require("../src/shared/Core/FlagRunSession")
local Phase4 = require("../src/shared/Core/Phase4Profile")
local Stats = require("../src/shared/Core/CharacterStats")
local Succession = require("../src/shared/Core/SuccessionSession")

local now = 100
local function clock() return now end
local function lucky() return 0.01 end
local function battle(moves: { Moves.Move })
	local first: Battle.ActOpponent = { id = "a", label = "A", jabLabel = "Jab", heavyLabel = "Heavy", hp = 250 }
	local second: Battle.ActOpponent = { id = "b", label = "B", jabLabel = "Jab", heavyLabel = "Heavy", hp = 250 }
	return Battle.newActEncounter("case", { level = 10, opponent = first, opponents = { first, second }, stock = { MineralWater = 2 },
		physicalBonus = 0, focus = 0, playerMoves = moves, companions = {
			{ label = "One", speed = 1 }, { label = "Two", speed = 1 },
		} }, lucky, clock)
end
local function primary(state: Battle.State, id: string, target: string?)
	return Battle.submitPrimary(state, { battleId = state.id, expectedRevision = state.revision, actorId = "player",
		slot = "Primary", moveId = id, targetId = target })
end

local sweep = assert(Moves.ById.hamon_sunlight_wave)
assert(sweep.targeting == "AllEnemies" and Moves.ById.chariot_lightspeed_jabs.targeting == "AllEnemies")
for _, stand in Builds.PlayableStands do
	if stand.storyPart == 3 and stand.arrowCore and stand.id ~= "silver_chariot" then
		local matches = false
		for _, move in Moves.Moves do
			if move.source == stand.id and move.targeting == "AllEnemies" then matches = true end
		end
		assert(matches, stand.id)
	end
end

local state = battle({ sweep })
local player = state.actors.player.view
local startingStamina = player.stamina
assert(not primary(state, sweep.id, "companion_2").ok)
local started = primary(state, sweep.id, nil)
assert(started.ok and player.stamina == startingStamina - sweep.cost)
local prompt = assert(started.snapshot.qtePrompt)
assert(prompt.mode == "Manual")
local closes = prompt.checks[1].closesAtServerTime
assert(Battle.nextDeadline(state) == closes + 0.15)
now = closes + 0.10
assert(not Battle.expireChecks(state))
local result = Battle.submitCheck(state, { battleId = state.id, challengeId = prompt.id, checkIndex = 1, input = "Confirm" })
assert(result.ok and player.resolve == 10)
assert(state.actors.a.view.hp < 250 and state.actors.b.view.hp < 250 and state.actors.companion_2.view.hp > 0)
assert(not Battle.submitCheck(state, { battleId = state.id, challengeId = prompt.id, checkIndex = 1, input = "Confirm" }).ok)

	local crew = battle({ sweep })
	assert(Battle.setQteMode(crew, { battleId = crew.id, expectedRevision = crew.revision, qteMode = "AutoGood" }).ok)
	assert(primary(crew, sweep.id, nil).ok)
	local secondActed = false
	for _, event in crew.log do
		if event.actorId == "companion_2" and event.kind == "Damage" then secondActed = true end
	end
	assert(secondActed and crew.actors.companion_2.view.team == "Player")

for act = 1, 5 do
	for _, node in ({ "F1", "D1", "Castle" } :: { "F1" | "D1" | "Castle" }) do
		local encounter = ActBattle.new({ battleId = "sprite-test", act = act, nodeId = node, mode = "FirstClear" },
			"Part1_Hamon", 10, {}, 0, 0, nil, lucky, clock)
		for _, wave in encounter.waves do
			for _, foe in wave do assert(foe.spriteKey and foe.appearance == nil) end
		end
		assert(not ActBattle.snapshot(encounter).retreatLegality.canUse)
	end
end

local heal: Moves.Move = { id = "test-heal", label = "Test Heal", source = "Hamon", tag = "Special", cost = 1,
	multiplier = 0.25, targeting = "AllAllies", qte = "None" }
local support = battle({ heal })
support.actors.player.view.hp = 5
support.actors.companion.view.hp = 0
support.actors.companion_2.view.hp = 5
assert(not primary(support, heal.id, "a").ok)
assert(primary(support, heal.id, nil).ok)
assert(support.actors.player.view.hp > 5 and support.actors.companion_2.view.hp > 5)
assert(support.actors.companion.view.hp == 0 and support.actors.a.view.hp == 250)

local retreat = battle({ sweep })
local runner = retreat.actors.player.view
assert(not Battle.retreatLegality(retreat).canUse)
retreat.joestarRetreat = true
assert(not Battle.retreatLegality(retreat).canUse)
runner.hp = math.ceil(runner.maxHp * 0.40) - 1
assert(Battle.retreatLegality(retreat).canUse)
retreat.random = function() return 0.99 end
local response, escaped = Battle.attemptFlagRetreat(retreat, { battleId = retreat.id, expectedRevision = retreat.revision }, "player")
assert(response.ok and not escaped and retreat.retreatAttempted)
retreat.round = 2
runner.secondaryAvailable = true
assert(not Battle.retreatLegality(retreat).canUse)

local run = Flags.new("weighted", 1, "F1", "F1:first")
for _ = 1, 2 do
	assert(Flags.canChoose(run, "SupplyCache"))
	Flags.endFight(run, "SupplyCache", true, 10, 25)
	run.phase = "ChoosePath"
end
assert(run.progress == 1 and not Flags.canChoose(run, "SupplyCache"))
for _, path in Flags.view(run).paths do assert(path ~= "SupplyCache") end
assert(not Flags.reachesBoss(run, "HarderFight"))
Flags.endFight(run, "HarderFight", true, 10, 30)
assert(run.progress == 2.5 and Flags.reachesBoss(run, "GruntFight"))
Flags.endFight(run, "GruntFight", true, 5, 35)
assert(run.phase == "Complete" and run.progress == 3)
assert(Flags.new("dungeon", 2, "D1", "D1:first", nil, nil, true).targetProgress == 5)

type Row = { [string]: unknown }
local rows: { [number]: Row } = {}
local store: Campaign.Store = {
	load = function(id) return rows[id], true end,
	update = function(id, update)
		local nextRow = update(rows[id])
		if nextRow then rows[id] = nextRow end
		return nextRow, true
	end,
}
local serial = 0
local function id()
	serial += 1
	return "id-" .. serial
end
local slots = Slots.new(store, id)
assert(Bloodlines.roll(function() return 0 end) == "joestar" and Bloodlines.roll(function() return 0.51 end) ~= "joestar")
assert(assert(slots.rollDraft(1, 1, "joestar")).count == 1)
assert(assert(Slots.new(store, id).rollDraft(1, 1, "brando")).count == 2)
local characterId = assert(slots.create(1, 1, { firstName = "Erina", bloodlineId = "joestar" }))
local _, _, draft = slots.resolve(1, 1, characterId)
assert(draft and draft.rolledBloodline == "brando" and draft.bloodlineId == "brando")
assert(not slots.rollDraft(1, 1, "joestar"))

local profile = Profile.default()
profile.appearance = { skinToneId = "Tan", hairStyleId = "bald" }
profile.devLevelOverride = 2
profile.stats.Power, profile.stats.Vitality = 2, 8
profile.starterStand = "silver_chariot"
local row: Row = { version = 1, tutorialCompleted = true, origin = "Part3_Stand", campaign = profile }
local economy = assert(Phase4.decode(row)).phase4
economy.race = "Cyborg"
row.phase4 = economy
local edited = assert(Slots.customize(row, draft, "Irene", { skinToneId = "Deep", hairStyleId = "bald" }, "joestar", now, "first-roll"))
local saved = assert(Profile.decode(edited.campaign))
assert(saved.yen == profile.yen and saved.appearance and saved.appearance.skinToneId == "Deep")
assert(Stats.total(saved.stats) == 3 and saved.stats.Power == 2 and saved.stats.Vitality == 1)
assert(edited.bloodline == "joestar")
local repeated = assert(Slots.customize(edited, draft, nil, nil, "brando", now, "first-roll"))
assert(repeated.bloodline == "joestar" and repeated.bloodlineRerolls == 1)
local listing = Slots.new(store, id, function() return edited end)
local slot = assert(assert(listing.list(1))[1].identity)
assert(slot.primary == "Silver Chariot" and slot.race == "Cyborg" and slot.firstName == "Irene")
assert(slot.bloodlineId == "joestar")
assert(not Slots.customize({ campaignLease = { expiresAt = now + 1 } }, draft, "Locked", nil, nil, now))
local second = assert(Slots.customize(edited, draft, nil, nil, "brando", now))
local third = assert(Slots.customize(second, draft, nil, nil, "kujo", now))
assert(not Slots.customize(third, draft, nil, nil, "joestar", now))

rows[2] = third
local session = Campaign.new(store, clock, id)
assert(session.get(2).ok)
local before = assert(session.inspect(2))
assert(before.bloodline == "kujo" and before.name == "Irene" and before.race == "Cyborg" and before.stand == "silver_chariot")
assert(not session.devAdmin(2, "SetBloodline", "invented").ok)
assert(session.devAdmin(2, "SetBloodline", "Joestar").ok)
assert(session.devAdmin(2, "SetGuild", "Speedwagon Foundation").ok)
local after = assert(session.inspect(2))
assert(after.bloodline == "joestar" and after.guild == "Speedwagon Foundation")
session.close(2)
assert(session.get(2).ok and assert(session.inspect(2)).guild == "Speedwagon Foundation")
assert(session.devAdmin(2, "SetGuild", nil).ok and not assert(session.inspect(2)).guild)

local lineage = Succession.new(store, { clock = function() return math.floor(now) end, makeId = id, isSafeHub = function() return true end })
local opened = lineage.GetLineageSnapshot(2)
assert(opened.ok)
local grant = lineage.unlockHallForTest(2, opened.snapshot.lifeId)
assert(grant.ok and grant.changed and grant.snapshot.bloodlineTree.echoesBalance == 100)
local again = lineage.unlockHallForTest(2, opened.snapshot.lifeId)
assert(again.ok and not again.changed and again.snapshot.bloodlineTree.echoesBalance == 100)

print("PASS: AoE, both allies, grace, retreat, weighted runs, slot moves, inspect and authorized admin writes")
