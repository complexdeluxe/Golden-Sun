--!strict
-- The Part carousel, the full campaign map, the party and stat points.

local Campaign = require("../src/shared/Core/CampaignSession")
local Profile = require("../src/shared/Core/CampaignProfile")
local Progression = require("../src/shared/Core/CampaignProgression")
local Hub = require("../src/shared/Contracts/HubTypes")
local Map = require("../src/shared/Contracts/MapTypes")
local Save = require("../src/shared/Contracts/SaveTypes")

local rows: { [number]: { [string]: unknown } } = {}
local now, counter = 1700000000, 0
local store: Campaign.Store = {
	load = function(id) return rows[id], true end,
	update = function(id, transform)
		local updated = transform(rows[id])
		if updated then rows[id] = updated end
		return updated, true
	end,
}
local function clock(): number return now end
local function makeId(): string
	counter += 1
	return "party-" .. counter
end
local bridge: Progression.Bridge = {
	life = function() return { id = "life-1", settled = false, isFinalAttempt = false } end,
	apply = function() return "Applied" end,
}
local session = Campaign.new(store, clock, makeId, clock, function() return 0 end, bridge)

local function campaign(userId: number): Hub.CampaignSnapshot
	local reply = session.get(userId)
	assert(reply.ok, if reply.ok then "" else reply.message)
	return reply.snapshot
end
local function submit(userId: number, view: Hub.CampaignSnapshot, fields: { [string]: any })
	local request = table.clone(fields)
	request.sessionId = view.sessionId
	request.expectedRevision = view.revision
	return session.submit(userId, request :: any)
end
local function ok(reply: any): Hub.CampaignSnapshot
	assert(reply.ok, if reply.ok then "" else reply.message)
	return reply.snapshot
end
local function seed(userId: number, origin: Save.Origin)
	rows[userId] = {
		version = 1, tutorialCompleted = true, origin = origin,
		campaign = {
			version = 1, yen = 500, stock = { ["training-wraps"] = 1 }, gear = { Weapon = "training-wraps" }, belt = {},
			appearance = { skinToneId = "Tan", hairStyleId = "bald" },
		},
	}
end
local function partState(view: Hub.CampaignSnapshot, part: number): Hub.PartView
	for _, entry in assert(view.parts) do
		if entry.part == part then return entry end
	end
	error("missing part " .. part)
end
-- Wins the first available node and returns the Results snapshot and the fight's first battle snapshot.
local function win(userId: number, view: Hub.CampaignSnapshot): (Hub.CampaignSnapshot, any)
	assert(view.scene.kind == "ActMap")
	local selected: Map.NodeView? = nil
	for _, node in view.scene.map.nodes do
		if node.state == "Available" then selected = node; break end
	end
	local node = assert(selected)
	local started = ok(submit(userId, view, { kind = "StartNode", nodeId = node.id, playOptionId = node.playOptions[1].id }))
	assert(started.scene.kind == "ActEncounter")
	local battleId = started.scene.encounter.battleId
	local initial = session.battle(userId, { kind = "Get", request = { battleId = battleId } })
	assert(initial.ok)
	local first = initial.snapshot
	-- AutoGood keeps the defence rings out of this headless run.
	local auto = session.battle(userId, { kind = "Mode", request = { battleId = battleId, expectedRevision = first.revision, qteMode = "AutoGood" } })
	assert(auto.ok)
	local battle = auto.snapshot
	for _ = 1, 240 do
		if battle.outcome ~= "InProgress" then break end
		local actorId = assert(battle.activeActorId)
		local targetId = actorId
		for _, actor in battle.actors do if actor.team == "Enemy" and actor.hp > 0 then targetId = actor.id end end
		local reply = session.battle(userId, { kind = "Primary", request = {
			battleId = battleId, expectedRevision = battle.revision, actorId = actorId,
			slot = "Primary", moveId = "BasicStrike", targetId = targetId,
		} })
		assert(reply.ok, if reply.ok then "" else reply.message)
		battle = reply.snapshot
	end
	assert(battle.outcome == "Victory")
	return campaign(userId), first
end

-- A fresh Stand profile: Part 3 is open, the next Part waits on its Castle.
local STAND = 1
seed(STAND, "Part3_Stand")
local view = campaign(STAND)
assert(#assert(view.parts) == 5)
assert(partState(view, 3).state == "Available" and partState(view, 3).act == 1)
assert(partState(view, 1).state == "Locked" and partState(view, 1).requirement == "Complete Part 3 Castle")
assert(partState(view, 2).requirement == "Complete Part 1 Castle")
assert(partState(view, 4).requirement == "Complete Part 3 Castle")
assert(partState(view, 5).requirement == "Complete Part 2 & Part 4 Castle")
assert(view.focusPart == 3)

-- Old saves without party or stats decode, and the party starts empty.
local party = assert(view.party)
assert(#party.members == 0 and party.maxMembers == 2)
local owned: { [string]: string } = {}
for _, card in party.roster do owned[card.companionId] = card.rarity end
assert(owned.dio_brando == "Epic" and owned.okuyasu == "Rare" and owned.hired_assassin == "Uncommon" and owned.danny == "Common")
assert(owned.avdol == nil, "Avdol joins only after recruitment")
assert(party.roster[1].companionId == "dio_brando", "best rarity first")

-- Locked Parts can't be opened.
local locked = submit(STAND, view, { kind = "OpenPart", part = 1 })
assert(not locked.ok and locked.code == "NodeLocked")
view = assert(locked.snapshot)
view = ok(submit(STAND, view, { kind = "OpenPart", part = 3 }))
assert(view.scene.kind == "ActMap" and view.scene.map.part == 3 and #view.scene.map.nodes == 11)
local castle = view.scene.map.nodes[11]
assert(castle.id == "Castle" and castle.state == "Locked")

-- Party: up to two owned companions, each once.
assert(not submit(STAND, view, { kind = "SetParty", companionIds = { "avdol" } }).ok)
assert(not submit(STAND, view, { kind = "SetParty", companionIds = { "danny", "danny" } }).ok)
assert(not submit(STAND, view, { kind = "SetParty", companionIds = { "danny", "okuyasu", "dio_brando" } }).ok)
view = ok(submit(STAND, view, { kind = "SetParty", companionIds = { "dio_brando", "okuyasu" } }))
assert(table.concat(assert(view.party).members, ",") == "dio_brando,okuyasu")
assert(view.scene.kind == "ActMap", "the party can change on the map")

-- Slot 1 fights beside the player.
local results, firstFight = win(STAND, view)
local names: { [string]: boolean } = {}
for _, actor in firstFight.actors do names[actor.displayName] = true end
assert(names["Dio Brando"], "Dio fights in slot 1")
assert(names["Okuyasu Nijimura"] and assert(view.party).fightingMembers == 2, "both companion slots fight")
assert(results.focusPart == 3)

-- Stat points: three per level.
view = ok(submit(STAND, results, { kind = "Navigate", destination = "Hub" }))
local stats = assert(view.stats)
assert(stats.level == 2 and stats.unspent == 3 and stats.spendLegality.canUse)
assert(not submit(STAND, view, { kind = "SpendStatPoints", stat = "Vitality", amount = 4 }).ok)
assert(not submit(STAND, view, { kind = "SpendStatPoints", stat = "Luck", amount = 1 }).ok)
local baseHp = stats.fight.maxHp
view = ok(submit(STAND, view, { kind = "SpendStatPoints", stat = "Vitality", amount = 3 }))
stats = assert(view.stats)
assert(stats.unspent == 0 and stats.spent.Vitality == 3 and stats.fight.maxHp == baseHp + 6 and not stats.spendLegality.canUse)
local persisted = rows[STAND].campaign :: { [string]: any }
assert(persisted.stats.Vitality == 3 and persisted.party[1] == "dio_brando")
view = ok(submit(STAND, view, { kind = "ResetStatPoints" }))
assert(assert(view.stats).unspent == 3)
view = ok(submit(STAND, view, { kind = "SpendStatPoints", stat = "Vitality", amount = 3 }))

-- The points reach the fight.
view = ok(submit(STAND, view, { kind = "OpenPart", part = 3 }))
local _, second = win(STAND, view)
for _, actor in second.actors do
	if actor.id == "player" then assert(actor.maxHp == assert(view.stats).fight.maxHp, "Vitality raises Max HP in battle") end
end

-- D3 exposes the Castle. Its clear opens the next Parts (Part 1 and Part 4), while Part 3 stays open.
local profile = assert(Profile.decode(rows[STAND].campaign))
assert(Progression.currentAct(profile.progression, profile.actOne.clears, "Part3_Stand") == 1)
local actOne = (rows[STAND].campaign :: { [string]: any }).actOne
for _, id in { "F1", "F2", "D1", "F3", "F4", "D2", "F5", "F6", "F7", "D3" } do actOne.clears[id] = true end
now += 1
view = campaign(STAND)
assert(partState(view, 1).state == "Locked")
assert(partState(view, 4).state == "Locked")
view = ok(submit(STAND, view, { kind = "OpenPart", part = 3 }))
assert(view.scene.kind == "ActMap" and view.scene.map.nodes[11].state == "Available")
view = win(STAND, view)
assert(partState(view, 1).state == "Available" and partState(view, 4).state == "Available" and partState(view, 3).state == "Cleared")
assert(partState(view, 2).state == "Locked" and partState(view, 5).state == "Locked")
view = ok(submit(STAND, view, { kind = "OpenPart", part = 4 }))
assert(view.scene.kind == "ActMap" and view.scene.map.act == 4 and view.scene.map.part == 4)
view = ok(submit(STAND, view, { kind = "OpenPart", part = 1 }))
assert(view.scene.kind == "ActMap" and view.scene.map.act == 2 and view.scene.map.part == 1)
-- The pick sticks across Hub trips while that Part is unfinished.
view = ok(submit(STAND, view, { kind = "Navigate", destination = "Hub" }))
view = ok(submit(STAND, view, { kind = "Navigate", destination = "ActMap" }))
assert(view.scene.kind == "ActMap" and view.scene.map.act == 2)
view = ok(submit(STAND, view, { kind = "OpenPart", part = 3 }))
assert(view.scene.kind == "ActMap" and view.scene.map.act == 1 and view.scene.map.nodes[11].state == "Cleared")

-- The Bag uses the next unfinished Part after the opener is cleared.
assert(view.focusPart == 1)

-- Recruiting the story companion fills a free party slot.
local HAMON = 2
seed(HAMON, "Part1_Hamon")
local hamon = campaign(HAMON)
assert(partState(hamon, 1).state == "Available"
	and partState(hamon, 3).requirement == "Complete Part 1 Castle"
	and partState(hamon, 4).requirement == "Complete Part 3 Castle"
	and partState(hamon, 5).requirement == "Complete Part 2 & Part 4 Castle")
hamon = ok(submit(HAMON, hamon, { kind = "SetParty", companionIds = { "danny" } }))
hamon = ok(submit(HAMON, hamon, { kind = "OpenPart", part = 1 }))
for _ = 1, 3 do
	local result = win(HAMON, hamon)
	if result.companion.state == "Offered" then
		result = ok(submit(HAMON, result, { kind = "RecruitCompanion", offerId = result.companion.offerId }))
		assert(table.concat(assert(result.party).members, ",") == "danny,speedwagon")
	end
	hamon = ok(submit(HAMON, result, { kind = "Navigate", destination = "ActMap" }))
end

print("Party and Parts passed: carousel locks, full map, party slots, test companions, stat points")
