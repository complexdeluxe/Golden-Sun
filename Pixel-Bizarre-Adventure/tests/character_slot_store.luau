--!strict

local Slots = require("../src/shared/Core/CharacterSlotStore")
local Campaign = require("../src/shared/Core/CampaignProfile")
local Session = require("../src/shared/Core/CampaignSession")
local Fresh = require("./support/fresh_campaign")

type Row = { [string]: unknown }
local legacyCampaign = assert(Campaign.decode(nil))
legacyCampaign.yen = 725
local rows: { [number]: Row } = {
	[2] = { version = 1, tutorialCompleted = true, origin = "Part1_Hamon", campaign = legacyCampaign },
}
local unavailable = false
local writes = 0
local store = {
	load = function(userId: number): (unknown, boolean)
		if unavailable then return nil, false end
		return rows[userId], true
	end,
	update = function(userId: number, transform: (unknown) -> Row?): (unknown, boolean)
		if unavailable then return nil, false end
		local changed = transform(rows[userId])
		if changed then
			writes += 1
			rows[userId] = changed
		end
		return changed, true
	end,
}
local serial = 0
local function makeId()
	serial += 1
	return "character-" .. tostring(serial)
end

local first = Slots.new(store, makeId)
local fresh = assert(first.list(1))
assert(#fresh == 6 and fresh[1].characterId == nil and not fresh[3].locked and fresh[4].locked)
local adopted = assert(assert(first.list(2))[1].characterId)
assert(rows[2].campaign == legacyCampaign and legacyCampaign.yen == 725)
local other = assert(first.create(2, 2))
assert(other ~= adopted)
local duplicate, occupied = first.create(2, 2)
assert(duplicate == nil and occupied == "OccupiedSlot")
local lockedId, locked = first.create(2, 4)
assert(lockedId == nil and locked == "LockedSlot")

local restarted = Slots.new(store, makeId)
local rejoined = assert(restarted.list(2))
assert(rejoined[1].characterId == adopted and rejoined[2].characterId == other)
local stale, staleReason = restarted.profileKey(2, 2, adopted)
assert(stale == nil and staleReason == "CharacterChanged")
assert(restarted.profileKey(2, 1, adopted) == "player:2")
assert(restarted.profileKey(2, 2, other) == "char:" .. other)
assert(rows[2].campaign == legacyCampaign)
assert(not restarted.wipe(2, 1, other))
assert(restarted.wipe(2, 1, adopted))
assert(assert(restarted.list(2))[1].characterId == nil)
local replacement = assert(restarted.create(2, 1))
assert(restarted.profileKey(2, 1, replacement) == "char:" .. replacement)
assert(not restarted.wipe(2, 1, adopted) and rows[2].campaign == legacyCampaign)

local profiles: { [string]: Row } = {}
local function sessionFor(index: number, characterId: string)
	local key = assert(restarted.profileKey(2, index, characterId))
	local scoped: Session.Store = {
		load = function() return profiles[key], true end,
		update = function(_, transform)
			local committed = transform(profiles[key])
			if committed then profiles[key] = committed end
			return committed, true
		end,
	}
	return Session.new(scoped, function() return 100 end, makeId), scoped
end

local firstSlot, firstStore = sessionFor(1, replacement)
local secondSlot, secondStore = sessionFor(2, other)
local hamon = Fresh(firstStore, firstSlot, 2, "Part1_Hamon", makeId)
local stand = Fresh(secondStore, secondSlot, 2, "Part3_Stand", makeId)
assert(hamon.character.origin == "Part1_Hamon" and stand.character.origin == "Part3_Stand")
firstSlot.close(2)
secondSlot.close(2)
local firstRejoin = sessionFor(1, replacement).get(2)
local secondRejoin = sessionFor(2, other).get(2)
assert(firstRejoin.ok and firstRejoin.snapshot.character.origin == "Part1_Hamon")
assert(secondRejoin.ok and secondRejoin.snapshot.character.origin == "Part3_Stand")

unavailable = true
local priorWrites = writes
local failed, reason = restarted.list(3)
assert(failed == nil and reason == "SaveUnavailable" and writes == priorWrites)
assert(rows[3] == nil)

print("PASS: slot directory migration, rejoin, locked slots, stale selection and unavailable saves")
