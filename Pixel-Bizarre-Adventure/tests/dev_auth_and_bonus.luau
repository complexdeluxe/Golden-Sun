--!strict

local DevAuth = require("../src/shared/Core/DevAuth")
local DevWorkbench = require("../src/shared/Core/DevWorkbench")
local CampaignProfile = require("../src/shared/Core/CampaignProfile")
local CampaignSession = require("../src/shared/Core/CampaignSession")
local LoadoutValidator = require("../src/shared/Core/LoadoutValidator")
local Progression = require("../src/shared/Core/CampaignProgression")
local Remote = require("../src/shared/Contracts/RemoteContract")
local Hub = require("../src/shared/Contracts/HubTypes")

-- 1. DevAuth allowlist + Studio bypass
assert(DevAuth.isAllowed(140138148, false) == true, "Bryce should be allowed on live servers")
assert(DevAuth.isAllowed(134390604, false) == true, "Complex/Rike should be allowed on live servers")
assert(DevAuth.isAllowed(12345, false) == false, "Random user must not be allowed on live servers")
assert(DevAuth.isAllowed(12345, true) == true, "Studio Play should allow dev testing")

-- 2. CampaignSession ClaimBonusYen & devAdmin
local rows: { [number]: { [string]: unknown } } = {}
local now, ids = 1000, 0
local store: CampaignSession.Store = {
	load = function(userId) return rows[userId], true end,
	update = function(userId, transform)
		local updated = transform(rows[userId])
		if updated then rows[userId] = updated end
		return updated, true
	end,
}
local bridge: Progression.Bridge = {
	life = function()
		return { id = "life-1", generation = 1, currentAge = 20, ageLimit = 75, recoveriesLeft = 5, isFinalAttempt = false, settled = false }
	end,
	apply = function() return "Applied" end,
}
local session = CampaignSession.new(store, function() return now end, function() ids += 1; return `id-{ids}` end, function() return now end, function() return 0.5 end, bridge)

local USER = 140138148
local baseCampaign = CampaignProfile.decode(nil)
assert(baseCampaign)
baseCampaign.appearance = { skinToneId = "Fair", hairStyleId = "cap", hairColorHex = "#242633" }
baseCampaign.equippedLoadout = {
	slotMoveIds = { "chariot_rapier_jab", "chariot_reaper_pierce", "chariot_lightspeed_jabs" },
	finisherMoveId = "chariot_nothing_is_faster",
}
baseCampaign.starterStand = "silver_chariot"

rows[USER] = {
	version = 1,
	tutorialCompleted = true,
	origin = "Part3_Stand",
	campaignWriteRevision = 0,
	campaign = baseCampaign,
}

local function okSnap(resp: Remote.CampaignResponse): Hub.CampaignSnapshot
	assert(resp.ok == true, if not resp.ok then resp.message else "")
	return resp.snapshot
end

local snap = okSnap(session.get(USER))
local startYen = snap.character.yen

local function click(id: string): Remote.CampaignResponse
	return session.submit(USER, { sessionId = snap.sessionId, expectedRevision = snap.revision, kind = "ClickTraffic", offerId = id })
end

local forged = session.submit(USER, {
	sessionId = snap.sessionId, expectedRevision = snap.revision, kind = "ClaimBonusYen", source = "GoldenCar", amount = 35,
})
assert(not forged.ok and forged.code == "InvalidRequest")
local guessed = click("not-a-server-offer")
assert(not guessed.ok and guessed.code == "IllegalAction")

-- The deterministic server window starts on Diamond Car for this player.
local diamond = assert(snap.traffic)
assert(diamond.source == "DiamondCar" and diamond.requiredClicks == 3)
snap = okSnap(click(diamond.id))
assert(snap.character.yen == startYen and assert(snap.traffic).clicks == 1)
local rapid = click(diamond.id)
assert(not rapid.ok and rapid.code == "IllegalAction")
now += 1
snap = okSnap(click(diamond.id))
assert(snap.character.yen == startYen and assert(snap.traffic).clicks == 2)
now += 1
snap = okSnap(click(diamond.id))
assert(snap.character.yen == startYen + 70 and snap.traffic == nil)
assert(snap.scene.kind == "Hub")
local found = false
for _, entry in snap.scene.inventory.entries do
	if entry.entryId == "diamond-cache" and entry.kind == "Stack" and entry.quantity == 1 then found = true end
end
assert(found and not click(diamond.id).ok)
session.close(USER)
snap = okSnap(session.get(USER))
assert(snap.traffic == nil and not click(diamond.id).ok)

now = 1040
snap = okSnap(session.get(USER))
local golden = assert(snap.traffic)
assert(golden.source == "GoldenCar" and golden.requiredClicks == 1)
now = golden.expiresAt
assert(not click(golden.id).ok)
now = 1060
snap = okSnap(session.get(USER))
golden = assert(snap.traffic)
assert(golden.source == "GoldenTrain" and golden.requiredClicks == 1)
snap = okSnap(click(golden.id))
assert(snap.character.yen == startYen + 170)

-- Client-awarded expedition Yen is retired.
local spoofed = session.submit(USER, {
	sessionId = snap.sessionId,
	expectedRevision = snap.revision,
	kind = "ClaimBonusYen",
	source = "Expedition",
	amount = 85,
})
assert(not spoofed.ok and spoofed.code == "InvalidRequest" and snap.character.yen == startYen + 170)

-- devAdmin commands
snap = okSnap(session.devAdmin(USER, "AddYen", 500))
assert(snap.character.yen == startYen + 670)
snap = okSnap(session.devAdmin(USER, "SetYen", 12345))
assert(snap.character.yen == 12345)
snap = okSnap(session.devAdmin(USER, "SetLevel", 25))
assert(snap.character.level == 25)
snap = okSnap(session.devAdmin(USER, "SetLevel", 100))
assert(snap.character.level == 100)
snap = okSnap(session.devAdmin(USER, "UnlockAll", nil))
assert(snap.parts and #snap.parts == 5)
for _, p in snap.parts do
	assert(p.state ~= "Locked", `Part {p.part} should be unlocked after UnlockAll`)
end
snap = okSnap(session.devAdmin(USER, "JumpPart", 4))
assert(snap.scene.kind == "ActMap" and snap.scene.map.part == 4)

-- WipeSave resets progress cleanly back to Lv 1 & starting Yen while keeping appearance
snap = okSnap(session.devAdmin(USER, "WipeSave", nil))
assert(snap.scene.kind == "Hub" and snap.character.level == 1 and snap.character.yen == startYen)
assert(snap.character.appearance ~= nil and snap.character.appearance.hairStyleId == "cap")

-- 3. DevWorkbench preserves equippedLoadout and starterStand across apply
rows[USER].campaign = baseCampaign
local rawRow = rows[USER]
local readState = DevWorkbench.read(rawRow)
assert(readState ~= nil and readState.origin == "Part3_Stand")
local updatedRow, wbErr = DevWorkbench.apply(rawRow, "physical", 5, "guid-1", function() return 0.5 end)
assert(updatedRow ~= nil and wbErr == nil)
local decodedCampaign = CampaignProfile.decode((updatedRow :: { [string]: unknown }).campaign)
assert(decodedCampaign ~= nil)
assert(decodedCampaign.starterStand == "silver_chariot", "DevWorkbench must preserve starterStand")
assert(decodedCampaign.equippedLoadout ~= nil and decodedCampaign.equippedLoadout.slotMoveIds[1] == "chariot_rapier_jab",
	"DevWorkbench must preserve equippedLoadout")
local readAfter = DevWorkbench.read(updatedRow :: { [string]: unknown })
assert(readAfter ~= nil and readAfter.physical == 5)

-- 4. Selecting Star Platinum in DevWorkbench equips its Stand + moves immediately
local spRow, spErr = DevWorkbench.apply(updatedRow :: { [string]: unknown }, "stand", "star_platinum", "guid-2", function() return 0.5 end)
assert(spRow ~= nil and spErr == nil)
local spCampaign = assert(CampaignProfile.decode((spRow :: { [string]: unknown }).campaign))
assert(spCampaign.starterStand == "star_platinum", "DevWorkbench stand apply must update campaign.starterStand")
assert(spCampaign.equippedLoadout == nil, "DevWorkbench stand apply must clear old equippedLoadout")
local spLoadout = LoadoutValidator.effective(spCampaign.equippedLoadout, "Part3_Stand", 5, spCampaign.starterStand, nil)
assert(spLoadout.slotMoveIds[1] == "star_platinum_basic"
	and spLoadout.slotMoveIds[2] == "star_platinum_skill"
	and spLoadout.slotMoveIds[3] == "star_platinum_heavy"
	and spLoadout.finisherMoveId == "star_platinum_finisher",
	"LoadoutValidator.effective must auto-equip Star Platinum's 4 moves")

-- 5. Live DataStore stale-cache simulation: syncRow adopts committed UpdateAsync row
local liveBacking: { [string]: unknown } = {
	version = 1,
	tutorialCompleted = true,
	origin = "Part3_Stand",
	campaignWriteRevision = 0,
	campaign = baseCampaign,
}
local cachedRow: { [string]: unknown }? = nil
local function shallowClone(t: { [string]: unknown }): { [string]: unknown }
	local out: { [string]: unknown } = {}
	for k, v in t do out[k] = v end
	return out
end
local staleCacheStore: CampaignSession.Store = {
	-- Simulate Roblox GetAsync 4s cache returning the pre-workbench row.
	load = function(_userId) return cachedRow or liveBacking, true end,
	update = function(_userId, transform)
		local updated = transform(liveBacking)
		if updated then
			liveBacking = updated
		end
		return updated, true
	end,
}
local liveSession = CampaignSession.new(
	staleCacheStore,
	function() return now end,
	function() ids += 1; return `live-id-{ids}` end,
	function() return now end,
	function() return 0.5 end,
	bridge
)
local liveSnap0 = okSnap(liveSession.get(USER))
cachedRow = shallowClone(liveBacking)
local committedRow, staleWbErr = staleCacheStore.update(USER, function(raw)
	if type(raw) ~= "table" then return nil end
	local updated, err = DevWorkbench.apply(raw :: DevWorkbench.Row, "stand", "star_platinum", "guid-live", function() return 0.5 end)
	assert(err == nil, err)
	return updated
end)
assert(committedRow ~= nil and staleWbErr == true)

-- syncRow must adopt Star Platinum + bump revision even though load() returns cachedRow!
local syncedSnap = okSnap(liveSession.syncRow(USER, committedRow))
assert(syncedSnap.revision > liveSnap0.revision, "syncRow must advance revision after DevWorkbench commit")
assert(syncedSnap.loadout ~= nil and syncedSnap.loadout.equippedStand == "star_platinum",
	"syncRow must equip Star Platinum even when GetAsync is cached")
assert(syncedSnap.loadout.equipped.slotMoveIds[1] == "star_platinum_basic",
	"syncRow must expose Star Platinum moves immediately")

-- Subsequent devAdmin write + ActMap battle StartNode must succeed without StaleRevision
syncedSnap = okSnap(liveSession.devAdmin(USER, "AddYen", 250))
syncedSnap = okSnap(liveSession.submit(USER, {
	sessionId = syncedSnap.sessionId,
	expectedRevision = syncedSnap.revision,
	kind = "Navigate",
	destination = "ActMap",
}))
assert(syncedSnap.scene.kind == "ActMap")
local f1Resp = okSnap(liveSession.submit(USER, {
	sessionId = syncedSnap.sessionId,
	expectedRevision = syncedSnap.revision,
	kind = "StartNode",
	nodeId = "F1",
	playOptionId = "F1:first",
}))
assert(f1Resp.scene.kind == "ActEncounter")
local battleResp = liveSession.battle(USER, {
	kind = "Get",
	request = { battleId = f1Resp.scene.encounter.battleId },
})
assert(battleResp.ok == true, "battle Get after syncRow must succeed")
local foundStarPlatinumBasic = false
for _, opt in battleResp.snapshot.primaryOptions do
	if opt.moveId == "star_platinum_basic" then
		foundStarPlatinumBasic = true
		break
	end
end
assert(foundStarPlatinumBasic, "StartNode after syncRow must enter battle with Star Platinum's moves")

print("DevAuth, ClaimBonusYen, devAdmin, DevWorkbench, and live syncRow passed!")
