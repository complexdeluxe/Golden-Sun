--!strict

local DevAuth = require("../src/shared/Core/DevAuth")
local SlotStore = require("../src/shared/Core/CharacterSlotStore")
local Session = require("../src/shared/Core/CampaignSession")
local Drops = require("../src/shared/Core/CampaignDrops")
local Math = require("../src/shared/Core/SandboxMath")
local Companions = require("../src/shared/Data/CompanionCatalog")
local StandRoster = require("../src/shared/Data/StandRosterConfig")
local Hub = require("../src/shared/Contracts/HubTypes")
local Remote = require("../src/shared/Contracts/RemoteContract")

-- 1. DevAuth
assert(DevAuth.isDev(999, 0, true) == true)
assert(DevAuth.isDev(12345, 12345, false) == true)
assert(DevAuth.isDev(12345, 99999, false) == false)
assert(DevAuth.isDev(12345, nil, false) == false)

-- 2. CharacterSlotStore custom firstName/bloodlineId + syncDraft
do
	local db: { [number]: { [string]: unknown } } = {}
	local n = 0
	local storeApi = SlotStore.new({
		load = function(u) return db[u], true end,
		update = function(u, tx)
			local nextVal = tx(db[u])
			if nextVal then db[u] = nextVal end
			return nextVal, true
		end,
	}, function()
		n += 1
		return "id-" .. tostring(n)
	end)
	local cid, err = storeApi.create(1, 2, {
		firstName = "Jotaro",
		bloodlineId = "kujo",
		level = 1,
		age = 17,
		gender = "Male",
		race = "Human",
	})
	assert(cid ~= nil and err == nil)
	local listed = assert(storeApi.list(1))
	local slot2 = listed[2]
	assert(slot2.identity and slot2.identity.firstName == "Jotaro" and slot2.identity.bloodlineId == "kujo")
	assert(storeApi.syncDraft(1, cid :: string, 7, { skinToneId = "Brown", hairStyleId = "cap" }) == true)
	local listedAfter = assert(storeApi.list(1))
	local synced = listedAfter[2].identity
	assert(synced and synced.level == 7 and synced.firstName == "Jotaro" and synced.bloodlineId == "kujo")
end

-- 3 & 4. CampaignSession: ClaimVehicleBonus + SetTormentLevel + StartNode (stepKind, carryHpRatio, carryResolve)
do
	local rows: { [number]: { [string]: unknown } } = {}
	local clockVal = 200
	local seq = 0
	local sess = Session.new({
		load = function(u) return rows[u], true end,
		update = function(u, tx)
			local nextVal = tx(rows[u])
			if nextVal then rows[u] = nextVal end
			return nextVal, true
		end,
	}, function() return clockVal end, function()
		seq += 1
		return "sess-" .. tostring(seq)
	end)

	local function ok(res: Remote.CampaignResponse): Hub.CampaignSnapshot
		assert(res.ok, if res.ok then "" else res.message)
		return res.snapshot
	end

	local creatorSnap = ok(sess.get(1))
	assert(creatorSnap.scene.kind == "Creator")
	ok(sess.submit(1, {
		kind = "CommitAppearance",
		sessionId = creatorSnap.sessionId,
		expectedRevision = creatorSnap.revision,
		appearance = { skinToneId = "Tan", hairStyleId = "buzz" },
	}))
	rows[1].tutorialCompleted = true
	rows[1].origin = "Part3_Stand"
	local snap = ok(sess.get(1))
	assert(snap.scene.kind == "Hub")
	-- Unlock Torment 2 by recording a Castle clear on the live profile row before opening a new session.
	local camp = (rows[1].campaign :: any)
	camp.actOne.clears.Castle = true
	sess.close(1)
	snap = ok(sess.get(1))
	assert(snap.scene.kind == "Hub")
	local startYen = snap.character.yen

	-- Claim Gold Car (+35 yen)
	snap = ok(sess.submit(1, {
		kind = "ClaimVehicleBonus",
		sessionId = snap.sessionId,
		expectedRevision = snap.revision,
		tier = "Gold",
		vehicleKind = "Car",
		claimToken = "gold-car-1",
	}))
	assert(snap.character.yen == startYen + 35)

	-- Duplicate claimToken rejected
	local dup = sess.submit(1, {
		kind = "ClaimVehicleBonus",
		sessionId = snap.sessionId,
		expectedRevision = snap.revision,
		tier = "Gold",
		vehicleKind = "Car",
		claimToken = "gold-car-1",
	})
	assert(not dup.ok and dup.code == "IllegalAction")

	-- Claim Diamond Train (+350 yen + bonus med-kit)
	snap = ok(sess.submit(1, {
		kind = "ClaimVehicleBonus",
		sessionId = snap.sessionId,
		expectedRevision = snap.revision,
		tier = "Diamond",
		vehicleKind = "Train",
		claimToken = "diamond-train-1",
	}))
	assert(snap.character.yen == startYen + 35 + 350)

	-- Torment Level clamp / validation (1 Castle cleared => maxTorment = 2)
	local lockedT = sess.submit(1, {
		kind = "SetTormentLevel",
		sessionId = snap.sessionId,
		expectedRevision = snap.revision,
		level = 5,
	})
	assert(not lockedT.ok)

	snap = ok(sess.submit(1, {
		kind = "SetTormentLevel",
		sessionId = snap.sessionId,
		expectedRevision = snap.revision,
		level = 2,
	}))
	assert((snap.character.tormentLevel or 0) == 2 and (snap.character.maxTormentLevel or 0) == 2)

	-- Navigate to ActMap and start Grunt, HardFight, RareStand with carryHpRatio/carryResolve
	snap = ok(sess.submit(1, {
		kind = "Navigate",
		sessionId = snap.sessionId,
		expectedRevision = snap.revision,
		destination = "ActMap",
	}))
	assert(snap.scene.kind == "ActMap")
	local f1PlayId = snap.scene.map.nodes[1].playOptions[1].id

	local function testStep(stepKind: "Grunt" | "HardFight" | "RareStand", expectedEnemySubstr: string?)
		local started = ok(sess.submit(1, {
			kind = "StartNode",
			sessionId = snap.sessionId,
			expectedRevision = snap.revision,
			nodeId = "F1",
			playOptionId = f1PlayId,
			stepKind = stepKind,
			carryHpRatio = 0.5,
			carryResolve = 42,
			tormentLevel = 1,
		}))
		assert(started.scene.kind == "ActEncounter")
		local bId = started.scene.encounter.battleId
		local battleRes = sess.battle(1, { kind = "Get", request = { battleId = bId } })
		assert(battleRes.ok)
		local p = battleRes.snapshot.actors[1]
		assert(p.hp < p.maxHp, "Expected carryHpRatio < 1 to reduce starting HP")
		assert(p.resolve == 42, "Expected carryResolve == 42")
		if expectedEnemySubstr then
			assert(string.find(battleRes.snapshot.actors[2].displayName, expectedEnemySubstr, 1, true) ~= nil)
		end
		-- Retreat back to ActResults then ActMap
		local retRes = sess.battle(1, {
			kind = "Secondary",
			request = { kind = "Retreat", battleId = bId, expectedRevision = battleRes.snapshot.revision, actorId = p.id },
		})
		assert(retRes.ok)
		snap = ok(sess.get(1))
		snap = ok(sess.submit(1, {
			kind = "Navigate",
			sessionId = snap.sessionId,
			expectedRevision = snap.revision,
			destination = "ActMap",
		}))
	end

	testStep("Grunt", nil)
	testStep("HardFight", "Stand Enforcer")
	testStep("RareStand", "N'Doul")
end

-- 5. CampaignDrops
do
	local f1Possible = Drops.possibleFor(1, "F1", 0)
	local hasTonioOnF1 = false
	for _, entry in f1Possible do
		if entry.entryId == "tonio-water" then hasTonioOnF1 = true end
	end
	assert(not hasTonioOnF1, "F1 possible drops must not mutate tonio-water stock")
	local rolled = Drops.rollRewards(1, "F1", 0, function() return 0.99 end)
	for _, drop in rolled do
		assert(drop.entryId ~= "tonio-water")
	end
	local d1Possible = Drops.possibleFor(1, "D1", 4)
	assert(#d1Possible >= 3)
end

-- 6. SandboxMath variance
do
	local base = {
		raw = 40,
		defense = 10,
		armor = 0,
		act = 1,
	}
	assert(Math.damage(base) == Math.damage(base), "nil variance must be deterministic")
	local low = Math.damage({ raw = 40, defense = 10, armor = 0, act = 1, variance = 0.88 })
	local high = Math.damage({ raw = 40, defense = 10, armor = 0, act = 1, variance = 1.12 })
	assert(low < high, `Expected low variance ({low}) < high variance ({high})`)
end

-- 7. CompanionCatalog
do
	local avdol = Companions.ById.avdol
	assert(avdol and avdol.standSpriteKey == "MagiciansRedSheet")
	assert(#avdol.abilities >= 2 and avdol.abilities[1].name == "Crossfire Hurricane")
	local danny = Companions.ById.danny
	assert(danny and danny.spriteKey == "DannyIdle")
	assert(#danny.abilities >= 1 and danny.abilities[1].name == "Fierce Bite")
end

-- 8. StandRosterConfig
assert(StandRoster.isReady("magicians_red") == true)
assert(StandRoster.isReady("hermit_purple") == false)
assert(StandRoster.statusFor("hermit_purple") == "IdleOnly")
assert(StandRoster.statusFor("nonexistent_stand") == "Disabled")
print("hotfix_v2_sweep PASS")
