--!strict

local Appearance = require("../src/shared/Contracts/CharacterAppearanceTypes")
local Assets = require("../src/shared/Contracts/AssetManifest")
local Combat = require("../src/shared/Contracts/CombatTypes")
local Hub = require("../src/shared/Contracts/HubTypes")
local Map = require("../src/shared/Contracts/MapTypes")
local Remote = require("../src/shared/Contracts/RemoteContract")
local Session = require("../src/shared/Core/CampaignSession")

local rows: { [number]: { [string]: unknown } } = {}
local now = 100
local id = 0
local failWrite = false
local loseResponse = false
local roll = 0.5
local store: Session.Store = {
	load = function(userId) return rows[userId], true end,
	update = function(userId, transform)
		if failWrite then return nil, false end
		local updated = transform(rows[userId])
		if updated then rows[userId] = updated end
		if loseResponse then
			loseResponse = false
			return nil, false
		end
		return updated, true
	end,
}

local function session()
	return Session.new(store, function() return now end, function()
		id += 1
		return "session-" .. tostring(id)
	end, nil, function() return roll end)
end

local function accepted(result: Remote.CampaignResponse): Hub.CampaignSnapshot
	assert(result.ok, if result.ok then "" else result.message)
	return result.snapshot
end

local function denied(result: Remote.CampaignResponse, code: Remote.CampaignErrorCode)
	assert(not result.ok and result.code == code, "Expected " .. code)
end

local first = session()
local rival = session()
local creator = accepted(first.get(1))
assert(creator.scene.kind == "Creator")
local hairColors = assert(creator.scene.catalog.hairColors)
assert(#hairColors == 8 and hairColors[1].hex == "#242633")
for _, skin in creator.scene.catalog.skinTones do
	assert(skin.bodySpriteKey and Assets[skin.bodySpriteKey])
end
for _, hair in creator.scene.catalog.hairStyles do
	if hair.id == "bald" then
		assert(hair.overlaySpriteKey == nil)
	else
		assert(hair.overlaySpriteKey and Assets[hair.overlaySpriteKey])
	end
	assert(hair.accentSpriteKey == (if hair.id == "cap" then "HairCapTrim" else nil))
end
denied(rival.get(1), "ProfileLocked")
local invalidLook: Appearance.Appearance = { skinToneId = "Deep", hairStyleId = "bald", hairColorHex = "#112233" }
denied(first.submit(1, {
	kind = "CommitAppearance", sessionId = creator.sessionId, expectedRevision = creator.revision,
	appearance = invalidLook,
}), "IllegalAction")
local deepBald: Appearance.Appearance = { skinToneId = "Deep", hairStyleId = "bald" }
local look: Remote.CampaignActionRequest = {
	kind = "CommitAppearance", appearance = deepBald,
	sessionId = creator.sessionId, expectedRevision = creator.revision,
}
local tutorial = accepted(first.submit(1, look))
assert(tutorial.scene.kind == "Tutorial" and tutorial.character.appearance and tutorial.character.appearance.skinToneId == "Deep")
assert(tutorial.character.appearance.hairColorHex == "#242633")
local baldSprites = assert(tutorial.character.appearanceSprites)
assert(baldSprites.bodySpriteKey == "PlayerBodyDeep")
assert(baldSprites.overlaySpriteKey == nil and baldSprites.accentSpriteKey == nil)
denied(first.submit(1, look), "StaleRevision")

-- Simulate the existing tutorial routes writing the root profile.
rows[1].tutorialCompleted = true
assert(accepted(first.get(1)).scene.kind == "OriginSelect")
rows[1].origin = "Part1_Hamon"
local hub = accepted(first.get(1))
assert(hub.scene.kind == "Hub" and hub.character.origin == "Part1_Hamon")
assert(hub.scene.hub.shopOffers[1].item.iconKey == "BrimmedCapIcon")
assert(hub.scene.inventory.entries[1].item.iconKey == "TrainingWrapsIcon")

local purchase: Remote.CampaignActionRequest = {
	kind = "PurchaseOffer", offerId = "tonio-water", quantity = 2,
	sessionId = hub.sessionId, expectedRevision = hub.revision,
}
failWrite = true
denied(first.submit(1, purchase), "SaveUnavailable")
assert(accepted(first.get(1)).character.yen == hub.character.yen)
failWrite = false
loseResponse = true
denied(first.submit(1, purchase), "SaveUnavailable")
denied(first.submit(1, purchase), "StaleRevision")
local stocked = accepted(first.get(1))
assert(stocked.character.yen == hub.character.yen - 20)
assert(stocked.scene.kind == "Hub")
local waterCount = 0
for _, entry in stocked.scene.inventory.entries do
	if entry.kind == "Stack" and entry.beltItemId == "MineralWater" then waterCount = entry.quantity end
end
assert(waterCount == 4)

local geared = accepted(first.submit(1, {
	kind = "SetGearSlot", sessionId = stocked.sessionId, expectedRevision = stocked.revision,
	slot = "Weapon", entryId = "training-wraps",
}))
local belted = accepted(first.submit(1, {
	kind = "SetBeltSlot", sessionId = geared.sessionId, expectedRevision = geared.revision,
	index = 1, entryId = "tonio-water",
}))
denied(first.submit(1, {
	kind = "SetBeltSlot", sessionId = belted.sessionId, expectedRevision = belted.revision,
	index = 2, entryId = "tonio-water",
}), "IllegalAction")

local map = accepted(first.submit(1, {
	kind = "Navigate", sessionId = belted.sessionId, expectedRevision = belted.revision, destination = "ActMap",
}))
assert(map.scene.kind == "ActMap" and map.scene.map.nodes[2].state == "Locked")
assert(map.scene.map.act == 1 and map.scene.map.part == 1)
local hamonNodes = map.scene.map.nodes
assert(hamonNodes[1].stageAssetKey == "OgreStreetStage" and hamonNodes[1].stageTag == "Neutral")
assert(hamonNodes[2].stageAssetKey == "NightAlleyStage" and hamonNodes[2].stageTag == "Night")
assert(hamonNodes[3].stageAssetKey == "OgreHideoutStage")
denied(first.submit(1, {
	kind = "StartNode", sessionId = map.sessionId, expectedRevision = map.revision, nodeId = "F2", playOptionId = "F2:first",
}), "NodeLocked")
denied(first.submit(1, {
	kind = "SetBeltSlot", sessionId = map.sessionId, expectedRevision = map.revision, index = 1, entryId = nil,
}), "IllegalAction")

now += 100
first.renew(1)
now += 90
denied(rival.get(1), "ProfileLocked")
first.close(1)
local restored = accepted(rival.get(1))
assert(restored.sessionId ~= creator.sessionId and restored.scene.kind == "Hub")
assert(restored.character.appearance and restored.character.appearance.skinToneId == "Deep")
assert(restored.character.origin == "Part1_Hamon" and restored.character.yen == stocked.character.yen)
assert(restored.scene.inventory.gear[1].entryId == "training-wraps")
assert(restored.scene.inventory.belt[1].entryId == "tonio-water")

rows[2] = { version = 1, tutorialCompleted = true, origin = "Part3_Stand" }
local migrating = accepted(first.get(2))
assert(migrating.scene.kind == "Creator" and migrating.character.origin == "Part3_Stand")
local tanCap: Appearance.Appearance = { skinToneId = "Tan", hairStyleId = "cap", hairColorHex = "#f2c94c" }
local migrated = accepted(first.submit(2, {
	kind = "CommitAppearance", appearance = tanCap,
	sessionId = migrating.sessionId, expectedRevision = migrating.revision,
}))
assert(migrated.scene.kind == "Hub" and migrated.character.origin == "Part3_Stand")
local capView = assert(migrated.character.appearance)
local capSprites = assert(migrated.character.appearanceSprites)
assert(capView.hairColorHex == "#F2C94C" and capSprites.bodySpriteKey == "PlayerBodyTan")
assert(capSprites.overlaySpriteKey == "HairCap" and capSprites.accentSpriteKey == "HairCapTrim" and Assets.HairCapTrim)
local savedCap = ((rows[2].campaign :: { appearance: unknown }).appearance :: { [string]: unknown })
assert(savedCap.hairColorHex == "#F2C94C" and savedCap.accentSpriteKey == nil)
local standMap = accepted(first.submit(2, {
	kind = "Navigate", sessionId = migrated.sessionId, expectedRevision = migrated.revision, destination = "ActMap",
}))
assert(standMap.scene.kind == "ActMap" and standMap.scene.map.act == 1 and standMap.scene.map.part == 3)
local standNodes = standMap.scene.map.nodes
assert(standNodes[1].id == "F1" and standNodes[1].stageAssetKey == "TokyoJailStage")
assert(standNodes[2].prerequisites[1] == "F1" and standNodes[2].stageAssetKey == "TokyoSchoolyardStage")
assert(standNodes[3].prerequisites[1] == "F2" and standNodes[3].stageAssetKey == "TigerBalmGardenStage")
assert(standNodes[1].playOptions[1].legality.canUse)

now += 181
local recovered = accepted(rival.get(2))
assert(recovered.scene.kind == "Hub")
local recoveredLook = assert(recovered.character.appearance)
local recoveredSprites = assert(recovered.character.appearanceSprites)
assert(recoveredLook.hairColorHex == "#F2C94C" and recoveredSprites.accentSpriteKey == "HairCapTrim")
local changed = first.submit(2, {
	kind = "PurchaseOffer", offerId = "tonio-water", quantity = 1,
	sessionId = migrated.sessionId, expectedRevision = migrated.revision,
})
denied(changed, "ProfileLocked")
assert(accepted(rival.get(2)).character.yen == migrated.character.yen)

rows[3] = {
	version = 1, tutorialCompleted = true, origin = "Part1_Hamon",
	campaign = {
		version = 1, yen = 60, stock = {}, gear = {}, belt = {},
		appearance = { skinToneId = "Fair", hairStyleId = "spiky" },
	},
}
local legacy = accepted(first.get(3))
assert(legacy.scene.kind == "Hub")
local legacyLook = assert(legacy.character.appearance)
local legacySprites = assert(legacy.character.appearanceSprites)
assert(legacyLook.hairColorHex == "#242633" and legacySprites.bodySpriteKey == "PlayerBodyFair")
assert(legacySprites.overlaySpriteKey == "HairSpiky" and legacySprites.accentSpriteKey == nil)

local function startF1(controller: typeof(first), userId: number, current: Hub.CampaignSnapshot, option: string): Remote.CampaignResponse
	return controller.submit(userId, {
		kind = "StartNode", sessionId = current.sessionId, expectedRevision = current.revision, nodeId = "F1", playOptionId = option,
	})
end

local function navigate(controller: typeof(first), userId: number, current: Hub.CampaignSnapshot, destination: "ActMap" | "Hub"): Hub.CampaignSnapshot
	return accepted(controller.submit(userId, {
		kind = "Navigate", sessionId = current.sessionId, expectedRevision = current.revision, destination = destination,
	}))
end

local function battleAccepted(reply: Remote.ActBattleResponse): (Map.ActBattleSnapshot, Hub.CampaignSnapshot?)
	assert(reply.ok, if reply.ok then "" else reply.message)
	return reply.snapshot, reply.campaignSnapshot
end

local function defending(snapshot: Map.ActBattleSnapshot): boolean
	local prompt = snapshot.qtePrompt
	return prompt ~= nil and prompt.mode == "Manual" and prompt.defense ~= nil
end

-- Lets any enemy attack waiting on the defence ring land (a missed defence).
local function letHitsLand(controller: typeof(first), userId: number, current: Map.ActBattleSnapshot,
	receipt: Hub.CampaignSnapshot?): (Map.ActBattleSnapshot, Hub.CampaignSnapshot?)
	while defending(current) do
		local _, closesAt = controller.nextCheck(userId)
		now = assert(closesAt) + 0.01
		current, receipt = battleAccepted(assert(controller.expireChecks(userId, current.battleId)))
	end
	return current, receipt
end

local function attack(controller: typeof(first), userId: number, current: Map.ActBattleSnapshot, move: "BasicStrike" | "HeavyStrike" | "Defend"): (Map.ActBattleSnapshot, Hub.CampaignSnapshot?)
	local actorId = assert(current.activeActorId)
	for _, option in current.primaryOptions do
		if option.moveId == move and option.legality.canUse then
			local snapshot, receipt = battleAccepted(controller.battle(userId, { kind = "Primary", request = {
				battleId = current.battleId, expectedRevision = current.revision, actorId = actorId,
				slot = option.slot, moveId = move, targetId = option.targets[1].targetId,
			} }))
			if snapshot.qtePrompt ~= nil and not defending(snapshot) then return snapshot, receipt end
			return letHitsLand(controller, userId, snapshot, receipt)
		end
	end
	assert(current.endTurnLegality.canUse)
	local skip: Remote.SandboxSecondaryRequest = {
		battleId = current.battleId, expectedRevision = current.revision, actorId = actorId, kind = "EndTurn",
	}
	local snapshot, receipt = battleAccepted(controller.battle(userId, { kind = "Secondary", request = skip }))
	return letHitsLand(controller, userId, snapshot, receipt)
end

local function finishWithBasics(controller: typeof(first), userId: number, current: Map.ActBattleSnapshot)
	local result: Hub.CampaignSnapshot? = nil
	-- Up to 40 presses: a Rare Stand User wave can follow the Flag's first wave.
	for _ = 1, 40 do
		current, result = attack(controller, userId, current, "BasicStrike")
		if current.outcome ~= "InProgress" then break end
	end
	assert(current.outcome == "Victory", `finished {current.outcome}, wave {current.waveIndex}/{current.waveCount}`)
	return current, result
end

rival.close(1)
local f1Map = navigate(rival, 1, accepted(rival.get(1)), "ActMap")
loseResponse = true
denied(startF1(rival, 1, f1Map, "F1:first"), "SaveUnavailable")
local encounter = accepted(rival.get(1))
assert(encounter.scene.kind == "ActEncounter")
local idF1 = encounter.scene.encounter.battleId
local unauthorized = first.battle(3, { kind = "Get", request = { battleId = idF1 } })
assert(not unauthorized.ok and unauthorized.code == "BattleNotFound")
local fight = battleAccepted(rival.battle(1, { kind = "Get", request = { battleId = idF1 } }))
assert(fight.stageAssetKey == "OgreStreetStage" and fight.waveIndex == 1 and fight.waveCount == 1)
assert(fight.actors[2].displayName == "Street Thug" and fight.companion == nil)
assert(#fight.belt.items == 1 and fight.belt.items[1].itemId == "MineralWater" and fight.belt.items[1].stock == 4)

fight = attack(rival, 1, fight, "HeavyStrike")
assert(fight.qtePrompt and fight.qtePrompt.mode == "Manual" and fight.qtePrompt.checkResults[1] == "Pending")
local deadlineId, closesAt = rival.nextCheck(1)
assert(deadlineId == idF1 and closesAt)
now = closesAt + 0.01
fight = battleAccepted(assert(rival.expireChecks(1, idF1)))
-- The thug's jab now waits on the player's defence ring; no Primary is accepted until it resolves.
local defendPrompt = assert(fight.qtePrompt)
assert(defendPrompt.mode == "Manual")
local defense = assert(defendPrompt.defense)
assert(defense.attackerId == fight.actors[2].id and defense.targetId == fight.playerActorId and fight.activeActorId == nil)
local _, defendClosesAt = rival.nextCheck(1)
now = assert(defendClosesAt) + 0.01
fight = battleAccepted(assert(rival.expireChecks(1, idF1)))
assert(fight.turn == 2 and fight.qtePrompt == nil and fight.enemyIntents[1].stage == "Windup")
local water: Remote.SandboxSecondaryRequest = {
	battleId = idF1, expectedRevision = fight.revision, kind = "UseBeltItem",
	actorId = fight.playerActorId, targetId = fight.playerActorId, itemId = "MineralWater" :: Combat.BeltItemId,
}
fight = battleAccepted(rival.battle(1, { kind = "Secondary", request = water }))
assert(fight.belt.items[1].stock == 3 and fight.belt.beltChargesRemaining == 2)

failWrite = true
local terminal, awaitingResults = finishWithBasics(rival, 1, fight)
assert(awaitingResults == nil and terminal.activeActorId == nil)
assert(accepted(rival.get(1)).scene.kind == "ActEncounter")
failWrite = false
now += 3
loseResponse = true
assert(accepted(rival.get(1)).scene.kind == "ActEncounter")
local savedVictory = accepted(rival.get(1))
assert(savedVictory.scene.kind == "ActResults" and savedVictory.scene.result.outcome == "Clear")
assert(savedVictory.scene.result.rewards.levels == 1 and savedVictory.character.level == 2)
assert(savedVictory.character.yen == f1Map.character.yen + 12)
local repeated, receipt = battleAccepted(rival.battle(1, { kind = "Primary", request = {
	battleId = idF1, expectedRevision = 1, actorId = fight.playerActorId, slot = "Primary", moveId = "BasicStrike", targetId = fight.actors[2].id,
} }))
assert(repeated.revision == terminal.revision and receipt and receipt.revision == savedVictory.revision)
assert(accepted(rival.get(1)).character.yen == savedVictory.character.yen)
rival.close(1)

local rejoined = accepted(first.get(1))
assert(rejoined.scene.kind == "ActResults" and rejoined.scene.result.encounterId == savedVictory.scene.result.encounterId)
local postFightHub = navigate(first, 1, rejoined, "Hub")
assert(postFightHub.scene.kind == "Hub")
for _, entry in postFightHub.scene.inventory.entries do
	-- The belt consumed one and the first Flag drop stocked one.
	if entry.kind == "Stack" and entry.beltItemId == "MineralWater" then assert(entry.quantity == 4) end
end
local replayMap = navigate(first, 1, postFightHub, "ActMap")
assert(replayMap.scene.kind == "ActMap" and replayMap.scene.map.nodes[1].state == "Cleared")
assert(replayMap.scene.map.nodes[1].playOptions[1].levelsOnClear == 0)
local replayEncounter = accepted(startF1(first, 1, replayMap, "F1:replay"))
assert(replayEncounter.scene.kind == "ActEncounter")
local replayBattle = battleAccepted(first.battle(1, { kind = "Get", request = { battleId = replayEncounter.scene.encounter.battleId } }))
local _, replayReceipt = finishWithBasics(first, 1, replayBattle)
assert(replayReceipt and replayReceipt.scene.kind == "ActResults" and replayReceipt.scene.result.rewards.levels == 0)
assert(replayReceipt.character.level == 2 and replayReceipt.character.yen == savedVictory.character.yen + 6)

local tokyoMap = navigate(rival, 2, accepted(rival.get(2)), "ActMap")
local tokyo = accepted(startF1(rival, 2, tokyoMap, "F1:first"))
assert(tokyo.scene.kind == "ActEncounter")
local tokyoBattle = battleAccepted(rival.battle(2, { kind = "Get", request = { battleId = tokyo.scene.encounter.battleId } }))
assert(tokyoBattle.stageAssetKey == "TokyoJailStage" and tokyoBattle.actors[2].displayName == "Stand-Awakened Jail Thug")
local function retreat(current: typeof(tokyoBattle))
	return battleAccepted(rival.battle(2, { kind = "Secondary", request = {
		kind = "Retreat", battleId = current.battleId, expectedRevision = current.revision, actorId = current.playerActorId,
	} }))
end
roll = 0.99
tokyoBattle = retreat(tokyoBattle)
assert(tokyoBattle.outcome == "InProgress" and not tokyoBattle.retreatLegality.canUse)
tokyoBattle = attack(rival, 2, tokyoBattle, "Defend")
roll = 0.5
local escape, escapeReceipt = retreat(tokyoBattle)
assert(escape.outcome == "Retreated" and escapeReceipt and escapeReceipt.scene.kind == "ActResults")
assert(escapeReceipt.scene.result.outcome == "Retreat" and escapeReceipt.scene.result.rewards.yen == 0)
local nextTokyo = navigate(rival, 2, escapeReceipt, "ActMap")
assert(accepted(startF1(rival, 2, nextTokyo, "F1:first")).scene.kind == "ActEncounter")
rival.close(2)
local interrupted = accepted(first.get(2))
assert(interrupted.scene.kind == "ActMap" and interrupted.scene.map.nodes[1].state == "Available")
local restarted = accepted(startF1(first, 2, interrupted, "F1:first"))
assert(restarted.scene.kind == "ActEncounter")
local doomed = battleAccepted(first.battle(2, { kind = "Get", request = { battleId = restarted.scene.encounter.battleId } }))
local loss: Hub.CampaignSnapshot? = nil
for _ = 1, 30 do
	doomed, loss = attack(first, 2, doomed, "Defend")
	if doomed.outcome ~= "InProgress" then break end
end
assert(doomed.outcome == "Defeat" and loss and loss.scene.kind == "ActResults")
assert(loss.scene.result.outcome == "Defeat" and loss.scene.result.rewards.yen == 0 and loss.character.level == 1)

local function advertisedBattle(controller: typeof(first), userId: number, onMap: Hub.CampaignSnapshot, index: number)
	assert(onMap.scene.kind == "ActMap")
	local node = onMap.scene.map.nodes[index]
	local play = assert(node.playOptions[1])
	local running = accepted(controller.submit(userId, {
		kind = "StartNode", sessionId = onMap.sessionId, expectedRevision = onMap.revision,
		nodeId = node.id, playOptionId = play.id,
	}))
	assert(running.scene.kind == "ActEncounter" and running.scene.encounter.nodeId == node.id)
	return battleAccepted(controller.battle(userId, { kind = "Get", request = { battleId = running.scene.encounter.battleId } }))
end

local function advanceToDungeon(controller: typeof(first), userId: number, f1Receipt: Hub.CampaignSnapshot, opponent: string)
	local afterFlag = navigate(controller, userId, f1Receipt, "ActMap")
	assert(afterFlag.scene.kind == "ActMap")
	assert(afterFlag.scene.map.nodes[1].state == "Cleared" and afterFlag.scene.map.nodes[2].state == "Available")
	assert(afterFlag.scene.map.nodes[3].state == "Locked")
	local f2 = advertisedBattle(controller, userId, afterFlag, 2)
	-- Part 3's first two Flags always end with a Rare Stand User wave; Part 1 has none.
	assert(f2.actors[2].displayName == opponent and f2.waveCount == (if opponent == "Kakyoin" then 2 else 1))
	for _ = 1, 3 do f2 = attack(controller, userId, f2, "BasicStrike") end
	if opponent == "Kakyoin" then
		assert(f2.endTurnLegality.canUse and not f2.actors[1].primaryAvailable)
	else
		assert(f2.actors[1].statuses[1].id == "Bleed")
	end
	local _, flagReceipt = finishWithBasics(controller, userId, f2)
	assert(flagReceipt and flagReceipt.scene.kind == "ActResults" and flagReceipt.scene.result.nodeId == "F2")
	assert(flagReceipt.character.level == 3 and flagReceipt.companion.state == "Locked")
	local dungeonMap = navigate(controller, userId, flagReceipt, "ActMap")
	assert(dungeonMap.scene.kind == "ActMap" and dungeonMap.scene.map.nodes[3].state == "Available")
	return advertisedBattle(controller, userId, dungeonMap, 3)
end

local hamonDungeon = advanceToDungeon(first, 1, assert(replayReceipt), "Jack the Ripper")
assert(hamonDungeon.waveIndex == 1 and hamonDungeon.waveCount == 2 and not hamonDungeon.retreatLegality.canUse)
assert(hamonDungeon.actors[2].displayName == "Ogre Street Lookout")
local dungeonRetreat: Remote.ActBattleSecondaryRequest = {
	battleId = hamonDungeon.battleId, expectedRevision = hamonDungeon.revision, actorId = hamonDungeon.playerActorId, kind = "Retreat",
}
local deniedEscape = first.battle(1, { kind = "Secondary", request = dungeonRetreat })
assert(not deniedEscape.ok and deniedEscape.code == "IllegalAction")
hamonDungeon = attack(first, 1, hamonDungeon, "BasicStrike")
assert(hamonDungeon.waveIndex == 1 and hamonDungeon.actors[1].hp < hamonDungeon.actors[1].maxHp)
local drink: Remote.SandboxSecondaryRequest = {
	battleId = hamonDungeon.battleId, expectedRevision = hamonDungeon.revision, kind = "UseBeltItem",
	actorId = hamonDungeon.playerActorId, targetId = hamonDungeon.playerActorId, itemId = "MineralWater" :: Combat.BeltItemId,
}
hamonDungeon = battleAccepted(first.battle(1, { kind = "Secondary", request = drink }))
local beforeWave = hamonDungeon
local finale, earlyReceipt = attack(first, 1, beforeWave, "BasicStrike")
assert(earlyReceipt == nil and finale.waveIndex == 2 and finale.outcome == "InProgress")
assert(finale.battleId == beforeWave.battleId and finale.encounterId == beforeWave.encounterId and finale.revision > beforeWave.revision)
assert(finale.actors[2].displayName == "Speedwagon" and finale.actors[1].hp == beforeWave.actors[1].hp)
assert(finale.actors[1].resolve >= beforeWave.actors[1].resolve and finale.belt.beltChargesRemaining == 2)
assert(finale.belt.items[1].stock == beforeWave.belt.items[1].stock)
local _, dungeonReceipt = finishWithBasics(first, 1, finale)
assert(dungeonReceipt and dungeonReceipt.scene.kind == "ActResults" and dungeonReceipt.scene.result.nodeId == "D1")
assert(dungeonReceipt.scene.result.rewards.yen == 30 and dungeonReceipt.character.level == 4)
local offer = dungeonReceipt.companion
assert(offer.state == "Offered" and offer.companionId == "speedwagon" and offer.spriteKey == "CompanionIdle")

local hire: Remote.CampaignActionRequest = {
	kind = "RecruitCompanion", offerId = offer.offerId, sessionId = dungeonReceipt.sessionId, expectedRevision = dungeonReceipt.revision,
}
loseResponse = true
denied(first.submit(1, hire), "SaveUnavailable")
local hired = accepted(first.get(1))
assert(hired.companion.state == "Recruited" and hired.character.yen == dungeonReceipt.character.yen)
denied(first.submit(1, hire), "StaleRevision")
first.close(1)
local persistedHire = accepted(rival.get(1))
assert(persistedHire.companion.state == "Recruited" and persistedHire.companion.companionId == "speedwagon")
local allClear = navigate(rival, 1, persistedHire, "ActMap")
assert(allClear.scene.kind == "ActMap" and allClear.scene.map.nodes[3].state == "Cleared")
local rematch = advertisedBattle(rival, 1, allClear, 3)
assert(rematch.companion == nil)
local _, dungeonReplay = finishWithBasics(rival, 1, rematch)
assert(dungeonReplay and dungeonReplay.scene.kind == "ActResults" and dungeonReplay.scene.result.rewards.levels == 0)
assert(dungeonReplay.scene.result.rewards.yen == 15 and dungeonReplay.character.level == 4 and dungeonReplay.companion.state == "Recruited")
local withPartner = navigate(rival, 1, dungeonReplay, "ActMap")
local accompanied = advertisedBattle(rival, 1, withPartner, 1)
assert(accompanied.companion and accompanied.actors[2].displayName == "Speedwagon")

local standRetry = navigate(first, 2, assert(loss), "ActMap")
local firstTokyo = advertisedBattle(first, 2, standRetry, 1)
local _, clearedTokyo = finishWithBasics(first, 2, firstTokyo)
local standDungeon = advanceToDungeon(first, 2, assert(clearedTokyo), "Kakyoin")
assert(standDungeon.stageAssetKey == "TigerBalmGardenStage" and standDungeon.actors[2].displayName == "Harbor Sword Duelist")
local lastTokyoWave, standReceipt = finishWithBasics(first, 2, standDungeon)
assert(lastTokyoWave.waveIndex == 2 and lastTokyoWave.actors[2].displayName == "Avdol")
assert(standReceipt and standReceipt.companion.state == "Offered" and standReceipt.companion.companionId == "avdol")
local standHub = navigate(first, 2, standReceipt, "Hub")
assert(standHub.companion.state == "Offered")
local hiredAvdol = accepted(first.submit(2, {
	kind = "RecruitCompanion", offerId = standHub.companion.offerId,
	sessionId = standHub.sessionId, expectedRevision = standHub.revision,
}))
assert(hiredAvdol.companion.state == "Recruited" and hiredAvdol.companion.companionId == "avdol")

rows[4] = {
	version = 1, tutorialCompleted = true, origin = "Part1_Hamon",
	campaign = {
		version = 1, yen = 72, stock = {}, gear = {}, belt = {}, appearance = { skinToneId = "Tan", hairStyleId = "buzz" },
		f1 = { cleared = true, result = { attempt = { battleId = "previous-flag", mode = "FirstClear" }, outcome = "Clear", yen = 12, levels = 1 } },
	},
}
local oldF1 = accepted(first.get(4))
assert(oldF1.character.level == 2 and oldF1.character.yen == 72 and oldF1.scene.kind == "ActResults")
assert(oldF1.scene.result.encounterId == "previous-flag:F1")
local continued = navigate(first, 4, oldF1, "ActMap")
assert(continued.scene.kind == "ActMap" and continued.scene.map.nodes[2].state == "Available")

print("Campaign server passed: both Origins through D1, wave carryover, recruitment, replay, save recovery, and F1 migration")
