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

-- GoldenCar (35) succeeds
snap = okSnap(session.submit(USER, {
	sessionId = snap.sessionId,
	expectedRevision = snap.revision,
	kind = "ClaimBonusYen",
	source = "GoldenCar",
	amount = 35,
}))
assert(snap.character.yen == startYen + 35)

-- Over cap GoldenCar rejected
local badCap = session.submit(USER, {
	sessionId = snap.sessionId,
	expectedRevision = snap.revision,
	kind = "ClaimBonusYen",
	source = "GoldenCar",
	amount = 50,
})
assert(not badCap.ok and badCap.code == "InvalidRequest")

-- Cooldown rejects immediate second GoldenTrain (< 3s)
local cooldown = session.submit(USER, {
	sessionId = snap.sessionId,
	expectedRevision = snap.revision,
	kind = "ClaimBonusYen",
	source = "GoldenTrain",
	amount = 100,
})
assert(not cooldown.ok and cooldown.code == "IllegalAction")

-- Advance 4s -> GoldenTrain (100) succeeds
now += 4
snap = okSnap(session.submit(USER, {
	sessionId = snap.sessionId,
	expectedRevision = snap.revision,
	kind = "ClaimBonusYen",
	source = "GoldenTrain",
	amount = 100,
}))
assert(snap.character.yen == startYen + 135)

-- Expedition (85) succeeds
snap = okSnap(session.submit(USER, {
	sessionId = snap.sessionId,
	expectedRevision = snap.revision,
	kind = "ClaimBonusYen",
	source = "Expedition",
	amount = 85,
}))
assert(snap.character.yen == startYen + 220)

-- devAdmin commands
snap = okSnap(session.devAdmin(USER, "AddYen", 500))
assert(snap.character.yen == startYen + 720)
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

print("DevAuth, ClaimBonusYen, devAdmin, and DevWorkbench passed!")
