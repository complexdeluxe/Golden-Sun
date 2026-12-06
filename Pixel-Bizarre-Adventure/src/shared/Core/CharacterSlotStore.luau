--!strict

local Tutorial = require("./TutorialProgress")
local Campaign = require("./CampaignProfile")
local Bloodlines = require("./BloodlineRoll")
local Builds = require("../Data/BuildCatalogData")
local Phase4 = require("./Phase4Profile")

type Row = { [string]: unknown }
type ProfileStore = {
	load: (number) -> (unknown, boolean),
	update: (number, (unknown) -> Row?) -> (unknown, boolean),
}
type RollOffer = { bloodlineId: string, count: number }
type Directory = { version: number, slots: { [string]: string }, legacyId: string?, drafts: { [string]: Row }, rolls: { [string]: RollOffer } }
export type Slot = { index: number, locked: boolean, characterId: string?, identity: Row? }
export type Failure = "SaveUnavailable" | "InvalidProfile" | "LockedSlot" | "OccupiedSlot" | "CharacterChanged"

local OPEN_SLOTS = 3
local MAX_SLOTS = 6

local function directory(row: Row): Directory?
	local raw = row.characterDirectory
	if type(raw) ~= "table" then return nil end
	local fields = raw :: Row
	if fields.version ~= 1 or type(fields.slots) ~= "table" then return nil end
	local slots: { [string]: string } = {}
	local seen: { [string]: boolean } = {}
	for key, id in fields.slots :: { [unknown]: unknown } do
		if type(key) ~= "string" or not string.match(key, "^[1-6]$") or type(id) ~= "string"
			or #id > 64 or not string.match(id, "^[%w%-]+$") or seen[id] then return nil end
		slots[key], seen[id] = id, true
	end
	local drafts: { [string]: Row } = {}
	if type(fields.drafts) == "table" then
		for id, value in fields.drafts :: Row do
			if seen[id] and type(value) == "table" then drafts[id] = table.clone(value :: Row) end
		end
	end
		local rolls: { [string]: RollOffer } = {}
	if type(fields.rolls) == "table" then
		for key, entry in fields.rolls :: Row do
			if not string.match(key, "^[1-3]$") or type(entry) ~= "table" then continue end
			local offer = entry :: Row
			local id, count = Bloodlines.known(offer.bloodlineId), offer.count
			if id and type(count) == "number" and count >= 1 and count <= 4 and count % 1 == 0 then
				rolls[key] = { bloodlineId = id, count = count }
			end
		end
	end
	return { version = 1, slots = slots, legacyId = if type(fields.legacyId) == "string" then fields.legacyId else nil,
		drafts = drafts, rolls = rolls }
end

local function snapshot(saved: Directory, row: Row, loadCharacter: ((string) -> unknown)?): { Slot }
	local slots: { Slot } = {}
	for index = 1, MAX_SLOTS do
		local id = saved.slots[tostring(index)]
		local identity: Row? = nil
		if id then
			local raw = if id == saved.legacyId then row else (if loadCharacter then loadCharacter("char:" .. id) else nil)
			local character = if type(raw) == "table" then raw :: Row else nil
			local cached = if character then character.characterIdentity else nil
			local draft = saved.drafts[id]
			identity = if type(cached) == "table" and type((cached :: Row).firstName) == "string" then table.clone(cached :: Row)
				elseif draft then table.clone(draft)
				else { firstName = "Adventurer", age = 18, gender = "Male", bloodlineId = "", race = "Human", level = 1,
					appearance = { skinToneId = "Tan", hairStyleId = "bald" } }
			identity.primary = if identity.origin == "Part1_Hamon" then "Hamon" else "Unbound"
			if character then
				local profile = Campaign.decode(character.campaign)
				if profile then
					identity.level = Campaign.level(profile)
					local stand = if profile.starterStand then Builds.StandsById[profile.starterStand] else nil
					identity.primary = if stand then stand.name else profile.learnedTechnique or (if (character.origin or identity.origin) == "Part1_Hamon" then "Hamon" else "Unbound")
					local economy = Phase4.decode(character)
					if economy then identity.race = economy.phase4.race end
					if profile.appearance then
						local look = table.clone(profile.appearance)
						if look.model == nil and identity.model == "RobloxAvatar" then look.model = "RobloxAvatar" end
						identity.appearance, identity.model = look, look.model or "CustomR6"
					end
				end
				local owned = Bloodlines.known(character.bloodline)
				if owned then identity.bloodlineId = owned end
				if character.origin ~= nil then identity.origin = character.origin end
			end
		end
		slots[index] = { index = index, locked = index > OPEN_SLOTS, characterId = id, identity = identity }
	end
	return slots
end

local function new(store: ProfileStore, makeId: () -> string, loadCharacter: ((string) -> unknown)?)
	local function list(userId: number): ({ Slot }?, Failure?)
		local raw, available = store.load(userId)
		if not available then return nil, "SaveUnavailable" end
		if type(raw) == "table" and (raw :: Row).characterDirectory ~= nil then
			local saved = directory(raw :: Row)
			if not saved then return nil, "InvalidProfile" end
			return snapshot(saved, raw :: Row, loadCharacter), nil
		end

		-- The legacy campaign remains at the root and slot 1 adopts it in place.
		-- Other systems can continue to read the old layout during migration.
		local legacyId = makeId()
		local updated, writable = store.update(userId, function(value)
			local tutorial = Tutorial.decode(value)
			if not tutorial then return nil end
			local row: Row = if type(value) == "table" then table.clone(value :: Row)
				else { version = tutorial.version, tutorialCompleted = tutorial.tutorialCompleted }
			if row.characterDirectory ~= nil then return if directory(row) then row else nil end
			local campaign = Campaign.decode(row.campaign)
			if not campaign then return nil end
			local slots: { [string]: string } = {}
			if tutorial.tutorialCompleted or campaign.appearance ~= nil then slots["1"] = legacyId end
			row.characterDirectory = { version = 1, slots = slots, legacyId = slots["1"], drafts = {} }
			return row
		end)
		if not writable then return nil, "SaveUnavailable" end
		local saved = if type(updated) == "table" then directory(updated :: Row) else nil
		if not saved then return nil, "InvalidProfile" end
		return snapshot(saved, updated :: Row, loadCharacter), nil
	end

	local function create(userId: number, index: number, identity: Row?): (string?, Failure?)
		if index < 1 or index > OPEN_SLOTS or index % 1 ~= 0 then return nil, "LockedSlot" end
		local slots, listError = list(userId)
		if not slots then return nil, listError end
		local key = tostring(index)
		local id = makeId()
		local failure: Failure = "InvalidProfile"
		local updated, available = store.update(userId, function(value)
			failure = "InvalidProfile"
			if type(value) ~= "table" then return nil end
			local row = value :: Row
			local saved = directory(row)
			if not saved then return nil end
			if saved.slots[key] then
				failure = "OccupiedSlot"
				return nil
			end
			local nextRow = table.clone(row)
			saved.slots[key] = id
			local draft = if identity then table.clone(identity) else nil
			local roll = saved.rolls[key]
			if draft and roll then draft.bloodlineId, draft.rolledBloodline = roll.bloodlineId, roll.bloodlineId end
			saved.drafts[id], saved.rolls[key] = draft, nil
			nextRow.characterDirectory = saved
			return nextRow
		end)
		if not available then return nil, "SaveUnavailable" end
		return if updated then id else nil, if updated then nil else failure
	end

	-- A stale session must never bind a replacement occupant by slot index.
	local function resolve(userId: number, index: number, characterId: string): (string?, Failure?, Row?)
		if index < 1 or index > OPEN_SLOTS or index % 1 ~= 0 then return nil, "LockedSlot", nil end
		local raw, available = store.load(userId)
		if not available then return nil, "SaveUnavailable", nil end
		local saved = if type(raw) == "table" then directory(raw :: Row) else nil
		if not saved then return nil, "InvalidProfile", nil end
		if saved.slots[tostring(index)] ~= characterId then return nil, "CharacterChanged", nil end
		local key = "player:" .. userId
		local row = raw :: Row
		local identity = saved.drafts[characterId]
		if saved.legacyId == characterId then
			local profile = Campaign.decode(row.campaign)
			return key, nil, { level = if profile then Campaign.level(profile) else 1, appearance = if profile then profile.appearance else nil }
		end
		return "char:" .. characterId, nil, if identity then table.clone(identity) else nil
	end

	local function profileKey(userId: number, index: number, characterId: string): (string?, Failure?)
		local key, failure = resolve(userId, index, characterId)
		return key, failure
	end

	local function wipe(userId: number, index: number, characterId: string): boolean
		if index < 1 or index > OPEN_SLOTS or index % 1 ~= 0 then return false end
		local key = tostring(index)
		local committed, available = store.update(userId, function(value)
			if type(value) ~= "table" then return nil end
			local raw = value :: Row
			local saved = directory(raw)
			if not saved or saved.slots[key] ~= characterId then return nil end
			saved.slots[key], saved.drafts[characterId] = nil, nil
			local row = table.clone(raw)
			row.characterDirectory = saved
			return row
		end)
		return available and committed ~= nil
	end

		local function rollDraft(userId: number, index: number, candidate: string): RollOffer?
		if index < 1 or index > OPEN_SLOTS or index % 1 ~= 0 or not Bloodlines.known(candidate) or not list(userId) then return nil end
		local key = tostring(index)
		local value, available = store.update(userId, function(old)
			if type(old) ~= "table" then return nil end
			local row = old :: Row
			local saved = directory(row)
			if not saved or saved.slots[key] then return nil end
			local previous = saved.rolls[key]
			local count = if previous then previous.count else 0
			if count >= 1 + Bloodlines.maxRerolls then return nil end
			saved.rolls[key] = { bloodlineId = candidate, count = count + 1 }
			local nextRow = table.clone(row)
			nextRow.characterDirectory = saved
			return nextRow
		end)
		local saved = if available and type(value) == "table" then directory(value :: Row) else nil
		return if saved then saved.rolls[key] else nil
	end

	return table.freeze({ list = list, create = create, profileKey = profileKey, resolve = resolve, wipe = wipe, rollDraft = rollDraft })
end

local function enabled(studio: boolean, studioSlots: boolean, disabled: boolean, skipTitle: boolean): boolean
	return not disabled and not skipTitle and (not studio or studioSlots)
end

-- Apply only identity fields to the character row. Existing campaign data is preserved.
local function customize(value: unknown, draft: Row?, firstName: string?, look: unknown, reroll: string?, now: number, requestId: string?): Row?
	local raw: Row = if type(value) == "table" then table.clone(value :: Row) else { version = 1, tutorialCompleted = false }
	local lease = raw.campaignLease
	if type(lease) == "table" then
		local expiresAt = (lease :: Row).expiresAt
		if type(expiresAt) == "number" and expiresAt > now then return nil end
	end
	local existing = raw.characterIdentity
	local identity: Row = if type(existing) == "table" then table.clone(existing :: Row) elseif draft then table.clone(draft) else {}
	if firstName then identity.firstName = firstName end
	if look ~= nil then
		local appearance = Campaign.appearance(look)
		if not appearance then return nil end
		identity.appearance, identity.model = appearance, appearance.model
		local current = raw.campaign
		if type(current) == "table" and (current :: Row).appearance ~= nil then
			local profile = table.clone(current :: Row)
			profile.appearance = appearance
			raw.campaign = profile
		end
	end
	if reroll then
		local savedReceipts = raw.bloodlineRollReceipts
		local receipts: Row = if type(savedReceipts) == "table" then table.clone(savedReceipts :: Row) else {}
		if requestId and receipts[requestId] then return raw end
		local count = if type(raw.bloodlineRerolls) == "number" then raw.bloodlineRerolls else 0
		local valid = Bloodlines.known(reroll)
		if not valid or count >= Bloodlines.maxRerolls then return nil end
		raw.bloodlineRerolls, raw.bloodline = count + 1, valid
		identity.bloodlineId = valid
		if requestId then receipts[requestId] = valid; raw.bloodlineRollReceipts = receipts end
	end
	raw.characterIdentity = identity
	local revision = raw.campaignWriteRevision
	raw.campaignWriteRevision = (if type(revision) == "number" then revision else 0) + 1
	return raw
end

return table.freeze({ new = new, enabled = enabled, customize = customize })
