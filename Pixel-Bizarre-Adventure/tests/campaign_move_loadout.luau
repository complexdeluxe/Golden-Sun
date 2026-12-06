--!strict

local Battle = require("../src/shared/Core/BlackSabbathBattle")
local Campaign = require("../src/shared/Core/CampaignSession")
local Combat = require("../src/shared/Contracts/CombatTypes")
local Hub = require("../src/shared/Contracts/HubTypes")
local Fresh = require("./support/fresh_campaign")
local Validator = require("../src/shared/Core/LoadoutValidator")

local rows: { [number]: { [string]: unknown } } = {}
local store: Campaign.Store = {
	load = function(userId) return rows[userId], true end,
	update = function(userId, transform)
		local nextRow = transform(rows[userId])
		if nextRow then rows[userId] = nextRow end
		return nextRow, true
	end,
}
local serial = 0
local function id(): string
	serial += 1
	return "loadout-test-" .. serial
end
local function clock(): number return 100 end
local function roll(): number return 0 end
local first = Campaign.new(store, clock, id, clock, roll)
local hamon = Fresh(store, first, 1, "Part1_Hamon", id)
local stand = Fresh(store, first, 2, "Part3_Stand", id)

local function save(session: typeof(first), userId: number, current: Hub.CampaignSnapshot, loadout: unknown)
	return session.submit(userId, {
		kind = "SaveLoadout", sessionId = current.sessionId, expectedRevision = current.revision, loadout = loadout,
	})
end

local function failed(loadout: unknown)
	local reply = save(first, 1, hamon, loadout)
	assert(not reply.ok and reply.code == "InvalidRequest")
end
failed({ slotMoveIds = { "BasicStrike", "BasicStrike" } })
failed({ slotMoveIds = { "BasicStrike", "Defend" } })
failed({ slotMoveIds = { "BasicStrike", "made_up" } })
failed({ slotMoveIds = { [1] = "BasicStrike", [3] = "HeavyStrike" } })
failed({ slotMoveIds = { "HeavyStrike" } })
failed({ slotMoveIds = { "BasicStrike", "hamon_ripple_strike" } })
local unavailable = save(first, 2, stand, { slotMoveIds = { "BasicStrike", "HamonInterrupt" } })
assert(not unavailable.ok and unavailable.code == "IllegalAction")
local lockedFinisher = save(first, 2, stand, { slotMoveIds = { "BasicStrike" }, finisherMoveId = "chariot_nothing_is_faster" })
assert(not lockedFinisher.ok and lockedFinisher.code == "IllegalAction")
assert(Validator.shape({ slotMoveIds = { "BasicStrike", "chariot_nothing_is_faster" } }) == nil)
local lockedStand = save(first, 2, stand, { slotMoveIds = { "chariot_rapier_jab" } })
assert(not lockedStand.ok and lockedStand.code == "IllegalAction")
local forbiddenAwakening = first.submit(1, {
	kind = "AwakenStarterStand", sessionId = hamon.sessionId, expectedRevision = hamon.revision,
})
assert(not forbiddenAwakening.ok and forbiddenAwakening.code == "IllegalAction")
assert(Validator.limit(false, false) == 5 and Validator.limit(true, false) == 6 and Validator.limit(true, true) == 7)

local selected = save(first, 1, hamon, { slotMoveIds = { "BasicStrike", "HamonInterrupt" } })
assert(selected.ok and #assert(selected.snapshot.loadout).equipped.slotMoveIds == 2)
local late = save(first, 1, hamon, { slotMoveIds = { "BasicStrike", "HeavyStrike" } })
assert(not late.ok and late.code == "StaleRevision")
first.close(1)

local resumed = Campaign.new(store, clock, id, clock, roll)
local joined = resumed.get(1)
assert(joined.ok and joined.snapshot.sessionId ~= selected.snapshot.sessionId)
local equipped = assert(joined.snapshot.loadout).equipped
assert(table.concat(equipped.slotMoveIds, ",") == "BasicStrike,HamonInterrupt" and equipped.finisherMoveId == nil)

local function start(session: typeof(first), userId: number, current: Hub.CampaignSnapshot)
	local map = session.submit(userId, {
		kind = "Navigate", sessionId = current.sessionId, expectedRevision = current.revision, destination = "ActMap",
	})
	assert(map.ok and map.snapshot.scene.kind == "ActMap")
	local node = map.snapshot.scene.map.nodes[1]
	local locked = save(session, userId, map.snapshot, { slotMoveIds = { "BasicStrike" } })
	assert(not locked.ok and locked.code == "IllegalAction")
	local started = session.submit(userId, {
		kind = "StartNode", sessionId = map.snapshot.sessionId, expectedRevision = map.snapshot.revision,
		nodeId = node.id, playOptionId = node.playOptions[1].id,
	})
	assert(started.ok and started.snapshot.scene.kind == "ActEncounter")
	local snapshot = session.battle(userId, { kind = "Get", request = {
		battleId = started.snapshot.scene.encounter.battleId,
	} })
	assert(snapshot.ok)
	return snapshot.snapshot
end

local hamonPilot = save(resumed, 1, joined.snapshot, { slotMoveIds = { "hamon_ripple_strike", "hamon_zoom_punch", "HamonInterrupt" } })
assert(hamonPilot.ok)
local fight = start(resumed, 1, hamonPilot.snapshot)
local otherFight = start(first, 2, stand)
local function contains(snap: typeof(fight), id: Combat.SandboxMoveId): boolean
	for _, move in snap.primaryOptions do if move.moveId == id then return true end end
	return false
end
assert(contains(fight, "hamon_ripple_strike") and contains(fight, "HamonInterrupt") and contains(fight, "Defend"))
assert(not contains(fight, "HeavyStrike") and not contains(fight, "Finisher"))
assert(not contains(otherFight, "HamonInterrupt") and contains(otherFight, "HeavyStrike"))
local ignored = resumed.battle(1, { kind = "Primary", request = {
	battleId = fight.battleId, expectedRevision = fight.revision, actorId = assert(fight.activeActorId),
	slot = "Primary", moveId = "HeavyStrike", targetId = fight.primaryOptions[1].targets[1].targetId,
} })
assert(not ignored.ok and ignored.code == "IllegalAction")
local ripple = resumed.battle(1, { kind = "Primary", request = {
	battleId = fight.battleId, expectedRevision = fight.revision, actorId = assert(fight.activeActorId),
	slot = "Primary", moveId = "hamon_ripple_strike", targetId = fight.primaryOptions[1].targets[1].targetId,
} })
assert(ripple.ok)
local function hasEffect(log: { Combat.SandboxLogEvent }, key: Combat.BattleVfxKey): boolean
	for _, event in log do if event.vfxKey == key and event.kind == "Damage" then return true end end
	return false
end
assert(hasEffect(ripple.snapshot.log, "HamonSpark"))

local awakeningPlayer = Fresh(store, first, 3, "Part3_Stand", id)
assert(assert(awakeningPlayer.loadout).starterStandReady)
local awakened = first.submit(3, {
	kind = "AwakenStarterStand", sessionId = awakeningPlayer.sessionId, expectedRevision = awakeningPlayer.revision,
})
assert(awakened.ok and assert(awakened.snapshot.loadout).equippedStand == "silver_chariot")
local duplicate = first.submit(3, {
	kind = "AwakenStarterStand", sessionId = awakened.snapshot.sessionId, expectedRevision = awakened.snapshot.revision,
})
assert(duplicate.ok and duplicate.snapshot.revision == awakened.snapshot.revision)
first.close(3)
local rejoined = resumed.get(3)
assert(rejoined.ok and assert(rejoined.snapshot.loadout).equippedStand == "silver_chariot")
local chariot = start(resumed, 3, rejoined.snapshot)
assert(chariot.actors[1].standSpriteKey == "SilverChariotSheet")
assert(contains(chariot, "chariot_rapier_jab") and contains(chariot, "chariot_reaper_pierce"))
assert(contains(chariot, "chariot_nothing_is_faster") and not contains(chariot, "Finisher"))
local finisher = chariot.primaryOptions[#chariot.primaryOptions]
assert(finisher.moveId == "chariot_nothing_is_faster" and not finisher.legality.canUse)
assert(string.find(finisher.legality.disabledReason, "On Fire", 1, true) ~= nil)
local automatic = resumed.battle(3, { kind = "Mode", request = {
	battleId = chariot.battleId, expectedRevision = chariot.revision, qteMode = "AutoGood",
} })
assert(automatic.ok)
local reaper = resumed.battle(3, { kind = "Primary", request = {
	battleId = chariot.battleId, expectedRevision = automatic.snapshot.revision, actorId = chariot.playerActorId,
	slot = "Primary", moveId = "chariot_reaper_pierce", targetId = chariot.primaryOptions[1].targets[1].targetId,
} })
assert(reaper.ok and hasEffect(reaper.snapshot.log, "ChariotThrust"))
local checkedCooldown = false
local checkedBleed = false
for _, option in reaper.snapshot.primaryOptions do
	if option.moveId == "chariot_reaper_pierce" then
		checkedCooldown = not option.legality.canUse and string.find(option.legality.disabledReason, "Ready in", 1, true) ~= nil
	end
end
for _, event in reaper.snapshot.log do
	if event.kind == "Damage" and event.moveId == "Bleed" and event.actorId == chariot.playerActorId then checkedBleed = true end
end
assert(checkedCooldown and checkedBleed)
local jab = resumed.battle(3, { kind = "Primary", request = {
	battleId = chariot.battleId, expectedRevision = reaper.snapshot.revision, actorId = chariot.playerActorId,
	slot = "Primary", moveId = "chariot_rapier_jab", targetId = chariot.primaryOptions[1].targets[1].targetId,
} })
assert(jab.ok and hasEffect(jab.snapshot.log, "ChariotThrust"))

-- Reach Fire through ordinary battle turns to prove a named finisher retains
-- the universal meter and action rules.
local durable = Battle.newActEncounter("finisher-test", {
	level = 1, focus = 0, physicalBonus = 0, stock = {},
	opponent = { id = "dummy", label = "Training Dummy", jabLabel = "Tap", heavyLabel = "Swing", hp = 1800, jabPower = 1, heavyPower = 1 },
	playerMoves = Validator.battleMoves(assert(rejoined.snapshot.loadout).equipped),
}, roll, clock)
-- AutoGood keeps the dummy's defence rings out of this headless run.
local before = assert(Battle.setQteMode(durable, {
	battleId = "finisher-test", expectedRevision = Battle.snapshot(durable).revision, qteMode = "AutoGood",
}).snapshot)
for _ = 1, 16 do
	if before.actors[1].finisherReady then break end
	local hit = Battle.submitPrimary(durable, {
		battleId = before.battleId, expectedRevision = before.revision, actorId = before.playerActorId,
		slot = "Primary", moveId = "chariot_rapier_jab", targetId = "dummy",
	})
	assert(hit.ok)
	before = hit.snapshot
end
assert(before.actors[1].finisherReady)
local finish = Battle.submitPrimary(durable, {
	battleId = before.battleId, expectedRevision = before.revision, actorId = before.playerActorId,
	slot = "Primary", moveId = "chariot_nothing_is_faster", targetId = "dummy",
})
assert(finish.ok and not finish.snapshot.actors[1].finisherReady)
assert(hasEffect(finish.snapshot.log, "ChariotBarrage"))

print("PASS: Fresh origins, starter awakening, loadout persistence, combat enforcement, and move cues")
