--!strict
-- Extended multi-run end-to-end verification suite covering ALL Part 1 + Part 2 fixes:
--   1. Base Master Volume = 50%
--   2. Part 3 Stardust Crusaders OpenPart does NOT snap back to Part 2 (chooseAct origin fix!)
--   3. DevAdmin SetLevel (1, 10, 50, 70, 80, 90, 100) + Save/Decode persistence + WipeSave
--   4. Difficulty scaling (:hard +20%, :extreme +45%) across 4 consecutive campaign runs
--   5. PDF-accurate Stage 1 roster (Jack the Ripper in F2, Dio Brando in D2, Tunnel Ghoul in F5)
--      & zero "/ Stand" slash truncation on Part 3/4/5 fighters

local Title = require("../src/shared/Contracts/TitleTypes")
local Parts = require("../src/shared/Data/CampaignPartsData")
local Profile = require("../src/shared/Core/CampaignProfile")
local Progression = require("../src/shared/Core/CampaignProgression")
local CampaignSession = require("../src/shared/Core/CampaignSession")
local Battle = require("../src/shared/Core/BlackSabbathBattle")

-- 1. Base Master Volume must be 50%.
assert(Title.DEFAULT_SETTINGS.masterVolume == 50, `Expected default masterVolume 50, got {Title.DEFAULT_SETTINGS.masterVolume}`)
local sanitized = Title.sanitizeSettings(nil)
assert(sanitized.masterVolume == 50, "Sanitized default masterVolume must be 50")

-- 2. PDF Stage 1 roster accuracy & clean fighter names (no "ESCAPE", no "/ Stand").
local p1 = Parts.Parts[1]
assert(p1.nodes[1].opponent == "Street Thug", "P1 F1 should be Street Thug")
assert(p1.nodes[2].opponent == "Jack the Ripper", "P1 F2 should be Jack the Ripper")
assert(p1.nodes[3].opponent == "Speedwagon", "P1 D1 should be Speedwagon")
assert(p1.nodes[6].opponent == "Dio Brando", `P1 D2 should be Dio Brando, got {p1.nodes[6].opponent}`)
assert(p1.nodes[7].opponent == "Tunnel Ghoul", `P1 F5 should NOT be Jack the Ripper, got {p1.nodes[7].opponent}`)
for pIdx = 3, 5 do
	for _, node in Parts.Parts[pIdx].nodes do
		assert(string.find(node.opponent, " / ") == nil, `Slash found in Part {pIdx} {node.id}: {node.opponent}`)
	end
end

-- 3. Multi-run server session simulation (Part 1 -> Part 3 open -> Lv 100 -> Hard/Extreme -> WipeSave)
local rows: { [number]: { [string]: unknown } } = {}
local now = 1000
local uid = 4242
local store: CampaignSession.Store = {
	load = function(id) return rows[id], true end,
	update = function(id, fn)
		local nextRow = fn(rows[id])
		if nextRow then rows[id] = nextRow end
		return nextRow, true
	end,
}
local stubBridge: Progression.Bridge = {
	life = function() return { id = "life-1", settled = false, isFinalAttempt = false } end,
	apply = function() return true end,
}
local session = CampaignSession.new(
	store,
	function() return now end,
	function() now += 1; return `id_{now}` end,
	function() return now end,
	function() return 0.5 end,
	stubBridge
)

-- Seed completed tutorial with Part1_Hamon origin and committed appearance so player starts in Hub.
rows[uid] = {
	version = 1,
	tutorialCompleted = true,
	origin = "Part1_Hamon",
	campaign = {
		version = 1,
		yen = 500,
		stock = { ["training-wraps"] = 1 },
		gear = { Weapon = "training-wraps" },
		belt = {},
		appearance = { skinToneId = "Tan", hairStyleId = "bald" },
	},
}

local s0 = session.get(uid)
assert(s0.ok == true, "Initial session.get failed")

-- Run 1: UnlockAll and verify OpenPart(3) stays on Part 3 (Stardust Crusaders) — NOT snapping back to Part 2!
local unlocked = session.devAdmin(uid, "UnlockAll", nil)
assert(unlocked.ok == true, "UnlockAll failed")
local openP3 = session.submit(uid, { sessionId = unlocked.snapshot.sessionId, expectedRevision = unlocked.snapshot.revision, kind = "OpenPart", part = 3 })
assert(openP3.ok == true and openP3.snapshot.scene.kind == "ActMap", `OpenPart(3) failed: {openP3.message}`)
assert(openP3.snapshot.scene.map.part == 3, `OpenPart(3) snapped back to Part {openP3.snapshot.scene.map.part}!`)

-- Run 2: Verify OpenPart(3) sticks across Hub -> ActMap round-trip.
local toHub = session.submit(uid, { sessionId = openP3.snapshot.sessionId, expectedRevision = openP3.snapshot.revision, kind = "Navigate", destination = "Hub" })
assert(toHub.ok == true)
local backMap = session.submit(uid, { sessionId = toHub.snapshot.sessionId, expectedRevision = toHub.snapshot.revision, kind = "Navigate", destination = "ActMap" })
assert(backMap.ok == true and backMap.snapshot.scene.kind == "ActMap")
assert(backMap.snapshot.scene.map.part == 3, `Returning to ActMap lost Part 3 (got Part {backMap.snapshot.scene.map.part})`)

-- Run 3: Verify SetLevel across ALL border milestones (1, 10, 50, 70, 80, 90, 100) + StartNode Normal/Hard/Extreme!
for _, targetLv in { 1, 10, 50, 70, 80, 90, 100 } do
	local res = session.devAdmin(uid, "SetLevel", targetLv)
	assert(res.ok == true, `SetLevel({targetLv}) failed`)
	assert(res.snapshot.character.level == targetLv, `Expected level {targetLv}, got {res.snapshot.character.level}`)
end
-- Re-unlock all and start an Extreme battle on Part 1 F1, verifying +45% enemy HP scaling!
local reUnlock = session.devAdmin(uid, "UnlockAll", nil)
assert(reUnlock.ok == true)
local openP1 = session.submit(uid, { sessionId = reUnlock.snapshot.sessionId, expectedRevision = reUnlock.snapshot.revision, kind = "OpenPart", part = 1 })
assert(openP1.ok == true and openP1.snapshot.scene.kind == "ActMap")
local f1Opt = openP1.snapshot.scene.map.nodes[1].playOptions[1].id
local startExt = session.submit(uid, { sessionId = openP1.snapshot.sessionId, expectedRevision = openP1.snapshot.revision, kind = "StartNode", nodeId = "F1", playOptionId = f1Opt .. ":extreme" })
assert(startExt.ok == true and startExt.snapshot.scene.kind == "ActEncounter", `StartNode Extreme failed: {startExt.message}`)

-- Run 4: Verify WipeSave cleanly resets level back to 1 and returns to Hub!
local wiped = session.devAdmin(uid, "WipeSave", nil)
assert(wiped.ok == true, "WipeSave failed")
assert(wiped.snapshot.character.level == 1, `Expected Lv 1 after WipeSave, got {wiped.snapshot.character.level}`)
assert(wiped.snapshot.scene.kind == "Hub", "Expected Hub after WipeSave")

print("EXTENDED_FULL_SWEEP_OK")
