--!strict

local Campaign = require("../src/shared/Core/CampaignSession")
local Profile = require("../src/shared/Core/CampaignProfile")
local Economy = require("../src/shared/Core/Phase4Economy")
local Phase4 = require("../src/shared/Core/Phase4Profile")
local Party = require("../src/server/PartyService")
local Progression = require("../src/shared/Core/CampaignProgression")
local Map = require("../src/shared/Contracts/MapTypes")
local Remote = require("../src/shared/Contracts/RemoteContract")
local Hub = require("../src/shared/Contracts/HubTypes")

type Row = { [string]: unknown }
local now, serial = 100, 0
local rows: { [number]: Row } = {}
local store: Campaign.Store = {
	load = function(id) return rows[id], true end,
	update = function(id, change)
		local updated = change(rows[id])
		if updated then rows[id] = updated end
		return updated, true
	end,
}
local function makeId()
	serial += 1
	return "pba-" .. serial
end
local function clock() return now end
local function lucky() return 0.001 end
local session = Campaign.new(store, clock, makeId, clock, lucky, nil, true)
local user = 1
local savedProfile = Profile.default()
savedProfile.devLevelOverride = 24
rows[user] = { version = 1, tutorialCompleted = true, origin = "Part3_Stand", campaign = savedProfile }

local function accept(reply: Remote.CampaignResponse): Hub.CampaignSnapshot
	assert(reply.ok, if reply.ok then "" else reply.message)
	return reply.snapshot
end

local snap = accept(session.get(user))
local function action(fields: Row): Remote.CampaignResponse
	fields.sessionId, fields.expectedRevision = snap.sessionId, snap.revision
	return session.submit(user, (fields :: unknown) :: Remote.CampaignActionRequest)
end
local function submit(fields: Row)
	snap = accept(action(fields))
end

submit({ kind = "CommitAppearance", appearance = { skinToneId = "Tan", hairStyleId = "bald", model = "RobloxAvatar" } })
session.close(user)
snap = accept(session.get(user))
assert(snap.character.appearance and snap.character.appearance.model == "RobloxAvatar")
assert(snap.loadout and snap.loadout.starterStandReady == false and not snap.loadout.equippedStand)
assert(not action({ kind = "AwakenStarterStand" }).ok)
assert(not action({ kind = "UseObtainment", itemId = "stand-arrow:3" }).ok)
local plainPower = assert(snap.stats).fight.power
submit({ kind = "SetGearSlot", slot = "Weapon", entryId = "training-wraps" })
assert(assert(snap.stats).fight.power == plainPower + 4)
local phase4 = assert(Phase4.decode(rows[user])).phase4
phase4.items["tested-gear"] = {
	uuid = "tested-gear", familyId = "training-wraps", slot = "Weapon", tier = 1, rarity = "Rare",
	baseStats = { { statId = "Physical", value = 10 } }, rolledLines = { { affixId = "flat_physical", value = 3 } },
	temperLevel = 5, temperPityFailures = 0, cursed = false,
}
rows[user].phase4 = phase4
snap = accept(session.syncRow(user, rows[user]))
submit({ kind = "SetGearSlot", slot = "Weapon", entryId = "tested-gear" })
assert(assert(snap.stats).fight.power == plainPower + assert(Economy.equippedStats(phase4.items["tested-gear"]).Physical))
assert(assert(Phase4.decode(rows[user])).phase4.equippedGear["tested-gear"])
submit({ kind = "SetGearSlot", slot = "Weapon", entryId = "training-wraps" })
assert(not assert(Phase4.decode(rows[user])).phase4.equippedGear["tested-gear"])
submit({ kind = "Navigate", destination = "ActMap" })

local function battle(reply: Remote.ActBattleResponse): Map.ActBattleSnapshot
	assert(reply.ok, if reply.ok then "" else reply.message)
	if reply.campaignSnapshot then snap = reply.campaignSnapshot end
	return reply.snapshot
end

local function currentFight(): Map.ActBattleSnapshot
	local current = snap.scene
	assert(current.kind == "ActEncounter")
	return battle(session.battle(user, { kind = "Get", request = { battleId = current.encounter.battleId } }))
end

local function player(view: Map.ActBattleSnapshot)
	for _, actor in view.actors do
		if actor.id == view.playerActorId then return actor end
	end
	error("Missing player")
end

local function defending(view: Map.ActBattleSnapshot): boolean
	local prompt = view.qtePrompt
	return prompt ~= nil and prompt.mode == "Manual" and prompt.defense ~= nil
end

local function letHitsLand(view: Map.ActBattleSnapshot): Map.ActBattleSnapshot
	while defending(view) do
		local _, closesAt = session.nextCheck(user)
		now = assert(closesAt) + 0.01
		view = battle(assert(session.expireChecks(user, view.battleId)))
	end
	return view
end

local function finish(view: Map.ActBattleSnapshot): Map.ActBattleSnapshot
	for _ = 1, 100 do
		view = letHitsLand(view)
		if view.outcome ~= "InProgress" then break end
		local actor = assert(view.activeActorId)
		local attack = false
		for _, option in view.primaryOptions do
			if option.legality.canUse and option.moveId == "BasicStrike" then
				view = battle(session.battle(user, { kind = "Primary", request = { battleId = view.battleId,
					expectedRevision = view.revision, actorId = actor, slot = option.slot, moveId = option.moveId,
					targetId = option.targets[1].targetId } }))
				attack = true
				break
			end
		end
		if not attack then
			view = battle(session.battle(user, { kind = "Secondary", request = { kind = "EndTurn" :: "EndTurn",
				battleId = view.battleId, expectedRevision = view.revision, actorId = actor } }))
		end
	end
	assert(view.outcome == "Victory", view.outcome)
	return view
end

assert(not action({ kind = "PrepareFlagRun", nodeId = "F1", playOptionId = "F1:first:torment10" }).ok)
assert(not session.possibleDrops(user, "F1", 1).ok)
local preview = session.possibleDrops(user, "F1", 0)
assert(preview.ok and preview.drops[2].item.itemId == "stand-arrow:3" and preview.drops[2].chancePct == 100)
submit({ kind = "PrepareFlagRun", nodeId = "F1", playOptionId = "F1:first" })
local run = assert(snap.flagRun)
assert(run.phase == "ChoosePath" and #run.paths == 4)
assert(not action({ kind = "PrepareFlagRun", nodeId = "F1", playOptionId = "F1:first" }).ok)
assert(not action({ kind = "ChooseFlagPath", runId = "other", path = "HarderFight" }).ok)
submit({ kind = "ChooseFlagPath", runId = run.id, path = "GruntFight" })
local opening = currentFight()
local initialEnemyHp = opening.actors[2].maxHp
local openingActor = player(opening)
for _ = 1, 3 do
	opening = letHitsLand(opening)
	if opening.outcome ~= "InProgress" then break end
	local actor = assert(opening.activeActorId)
	local defended = false
	for _, option in opening.primaryOptions do
		if option.moveId == "Defend" and option.legality.canUse then
			opening = battle(session.battle(user, { kind = "Primary", request = { battleId = opening.battleId,
				expectedRevision = opening.revision, actorId = actor, slot = option.slot, moveId = "Defend" } }))
			defended = true
			break
		end
	end
	if not defended then
		opening = battle(session.battle(user, { kind = "Secondary", request = { kind = "EndTurn" :: "EndTurn",
			battleId = opening.battleId, expectedRevision = opening.revision, actorId = actor } }))
	end
end
opening = letHitsLand(opening)
local first = finish(opening)
local mid = assert(snap.flagRun)
assert(mid.phase == "ChooseNext" and mid.hp == player(first).hp and mid.resolve == player(first).resolve)
assert(mid.hp and mid.hp < player(first).maxHp and mid.resolve > 0)
assert(snap.scene.kind == "ActMap")
submit({ kind = "ContinueFlagRun", runId = mid.id })
submit({ kind = "ChooseFlagPath", runId = mid.id, path = "HarderFight" })
local second = currentFight()
assert(player(second).hp == mid.hp and player(second).resolve == mid.resolve and second.actors[2].maxHp > initialEnemyHp)
finish(second)
assert(assert(snap.flagRun).progress == 2.5)
submit({ kind = "ContinueFlagRun", runId = mid.id })
submit({ kind = "ChooseFlagPath", runId = mid.id, path = "SupplyCache", supply = "Heal" })
local withBoss = currentFight()
assert(withBoss.waveCount > 1)
finish(withBoss)
local finalRun = assert(snap.flagRun)
assert(finalRun.phase == "Complete" and finalRun.progress == 3 and finalRun.resolve > 0)
local function hasDrop(id: string): boolean
	if snap.scene.kind ~= "ActResults" then return false end
	for _, reward in snap.scene.result.rewards.items do
		if reward.item.itemId == id then return true end
	end
	return false
end
assert(hasDrop("stand-arrow:3") and hasDrop("hamon-catalyst"))

submit({ kind = "ContinueFlagRun", runId = finalRun.id, nodeId = "F2", playOptionId = "F2:first:torment" })
local chain = assert(snap.flagRun)
assert(chain.resolve == finalRun.resolve and chain.hp == nil)
submit({ kind = "ChooseFlagPath", runId = chain.id, path = "SupplyCache", supply = "Buff" })
local buffed = currentFight()
assert(player(buffed).resolve == finalRun.resolve and player(buffed).power >= openingActor.power + 4)
finish(buffed)
submit({ kind = "ContinueFlagRun", runId = chain.id })
submit({ kind = "ChooseFlagPath", runId = chain.id, path = "RareEvent" })
finish(currentFight())
assert(assert(snap.flagRun).progress == 1.5)
submit({ kind = "ContinueFlagRun", runId = chain.id })
submit({ kind = "ChooseFlagPath", runId = chain.id, path = "HarderFight" })
finish(currentFight())
submit({ kind = "Navigate", destination = "ActMap" })
assert(snap.tormentUnlocked == 2 and session.possibleDrops(user, "F2", 2).ok and not session.possibleDrops(user, "F2", 3).ok)
assert(not action({ kind = "StartNode", nodeId = "D1", playOptionId = "D1:first:torment" }).ok)
submit({ kind = "StartNode", nodeId = "D1", playOptionId = "D1:first" })
local bossBattle = finish(currentFight())
assert(hasDrop("stand-disc:3") and hasDrop("hamon-catalyst"))
-- Terminal retries replay the same receipt. They cannot roll or pay a second time.
local beforeRetry = assert(Profile.decode(rows[user].campaign)).stock["stand-disc:3"]
battle(session.battle(user, { kind = "Get", request = { battleId = bossBattle.battleId } }))
assert(assert(Profile.decode(rows[user].campaign)).stock["stand-disc:3"] == beforeRetry)
session.close(user)
snap = accept(session.get(user))
assert(hasDrop("stand-disc:3"))

submit({ kind = "Navigate", destination = "Hub" })
submit({ kind = "UseObtainment", itemId = "stand-arrow:3" })
assert(assert(snap.loadout).equippedStand ~= nil)
local firstStand = assert(snap.loadout).equippedStand
submit({ kind = "UseObtainment", itemId = "stand-disc:3" })
assert(assert(snap.loadout).equippedStand == firstStand and #assert(assert(snap.loadout).ownedStands) == 2)
submit({ kind = "EquipStand", standId = "star_platinum" })
assert(assert(snap.loadout).equippedStand == "star_platinum")
assert(not action({ kind = "UseObtainment", itemId = "stand-disc:3" }).ok)
submit({ kind = "UseObtainment", itemId = "hamon-catalyst" })
assert(not action({ kind = "UseObtainment", itemId = "hamon-catalyst" }).ok)
assert(assert(Profile.decode(rows[user].campaign)).learnedTechnique == "Hamon")

local ordinary = Economy.rollCampaignDrops(3, "Flag", false, false, false, function() return 0.10 end)
local torment = Economy.rollCampaignDrops(3, "Flag", false, true, false, function() return 0.10 end)
assert(not table.find(ordinary, "stand-arrow:3") and table.find(torment, "stand-arrow:3"))

-- Castle hits come from the combat log. Defeating the shared pool makes its reward grant once.
session.close(user)
local sharedBoss = Party.newWorldBoss(makeId, 20, lucky)
local bridge: Progression.Bridge = {
	life = function()
		return { id = "world-boss-life", generation = 1, currentAge = 20, ageLimit = 75, recoveriesLeft = 5,
			isFinalAttempt = false, settled = false }
	end,
	apply = function() return "Applied" end,
}
session = Campaign.new(store, clock, makeId, clock, lucky, bridge, true, sharedBoss)
snap = accept(session.get(user))
snap = accept(session.devAdmin(user, "UnlockAll", nil))
submit({ kind = "OpenPart", part = 3 })
submit({ kind = "StartNode", nodeId = "Castle", playOptionId = "Castle:replay" })
local castle = currentFight()
assert(sharedBoss.view(user).hp == 20)
local unrelated = session.claimWorldBoss(user, "forged-boss")
assert(not unrelated.ok)
local castleActor = assert(castle.activeActorId)
for _, option in castle.primaryOptions do
	if option.legality.canUse and option.moveId ~= "Defend" and #option.targets > 0 then
		castle = battle(session.battle(user, { kind = "Primary", request = { battleId = castle.battleId,
			expectedRevision = castle.revision, actorId = castleActor, slot = option.slot, moveId = option.moveId,
			targetId = option.targets[1].targetId } }))
		break
	end
end
local standing = sharedBoss.view(user)
assert(standing.hp == 0 and standing.damage == 20 and standing.rewardItemId == "stand-disc:3")
local stockBeforeClaim = assert(Profile.decode(rows[user].campaign)).stock["stand-disc:3"]
snap = accept(session.claimWorldBoss(user, standing.id))
assert(not session.claimWorldBoss(user, standing.id).ok)
assert(assert(Profile.decode(rows[user].campaign)).stock["stand-disc:3"] == stockBeforeClaim + 1)

-- Party member sitting in Hub with F1 uncleared (:first) can enter a launched F1 lobby hosted as F1:replay.
local ally = 2
local allyProfile = Profile.default()
allyProfile.appearance = { skinToneId = "Tan", hairStyleId = "bald", model = "CustomR6" }
rows[ally] = { version = 1, tutorialCompleted = true, origin = "Part1_Hamon", campaign = allyProfile }
local allySnap = accept(session.get(ally))
assert(allySnap.scene.kind == "Hub")
local lockedTormentJoin = session.enterFlagLobby(ally, 1, "F1", "F1:replay:torment1", "lobby-torment", allySnap.sessionId, allySnap.revision)
assert(not lockedTormentJoin.ok and lockedTormentJoin.code == "NodeLocked" and lockedTormentJoin.snapshot ~= nil)
allySnap = assert(lockedTormentJoin.snapshot)
local allyJoined = accept(session.enterFlagLobby(ally, 1, "F1", "F1:replay", "lobby-f1", allySnap.sessionId, allySnap.revision))
assert(allyJoined.scene.kind == "ActMap" and allyJoined.flagRun ~= nil and allyJoined.flagRun.nodeId == "F1" and allyJoined.flagRun.lobbyId == "lobby-f1")
local allyStep = accept(session.submit(ally, ({ kind = "ChooseFlagPath", runId = assert(allyJoined.flagRun).id, path = "GruntFight",
	sessionId = allyJoined.sessionId, expectedRevision = allyJoined.revision } :: unknown) :: Remote.CampaignActionRequest))
assert(allyStep.scene.kind == "ActEncounter")
session.close(ally)

print("PASS: release gate, Flag battles and carry, persisted obtainment and World Boss loot")
