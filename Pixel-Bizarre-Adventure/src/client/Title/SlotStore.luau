--!strict
-- Character save slots for Character Select.
--
-- A player starts with OPEN_SLOTS open slots; the rest up to MAX_SLOTS are
-- locked and will be bought with Robux. An open slot is empty ("???") until
-- a character is created in it.
--
-- The server owns the slot directory in builds with character saves enabled.

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AppearanceTypes = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)
local CharacterName = require(ReplicatedStorage.Shared.Core.CharacterName)
local Remote = require(ReplicatedStorage.Shared.Contracts.RemoteContract)

export type Gender = "Male" | "Female"
-- The starting origin picked in the Creator (Part 1 Hamon or Part 3 Stand).
export type Origin = "Part1_Hamon" | "Part3_Stand"
-- How the character is drawn: custom R6 rendered 2D, or the player's own
-- Roblox avatar rendered in the stepped R6 pipeline.
export type Model = "CustomR6" | "Custom2D" | "RobloxAvatar"

export type Character = {
	firstName: string,
	gender: Gender,
	age: number,
	bloodlineId: string,
	race: string,
	primary: string?,
	level: number,
	appearance: AppearanceTypes.Appearance,
	origin: Origin?,
	model: Model?,
}

export type Slot = {
	index: number,
	locked: boolean,
	characterId: string?,
	character: Character?,
}

local SlotStore = {}

SlotStore.OPEN_SLOTS = 3
SlotStore.MAX_SLOTS = 6
SlotStore.MIN_AGE = 15
SlotStore.MAX_AGE = 25
SlotStore.NAME_MAX = CharacterName.MAX

export type Store = {
	list: (self: Store) -> { Slot },
	get: (self: Store, index: number) -> Slot?,
	refresh: (self: Store) -> (boolean, string?),
	select: (self: Store, slot: Slot) -> (boolean, string?),
	save: (self: Store, index: number, character: Character) -> (boolean, string?),
	update: (self: Store, index: number, character: Character) -> (boolean, string?),
	rollDraft: (self: Store, index: number) -> (string?, number?, string?),
	rerollBloodline: (self: Store, index: number) -> (string?, string?),
	-- Stub for the Robux purchase. Returns false and a message until it exists.
	unlock: (self: Store, index: number) -> (boolean, string?),
	-- Empties a slot's character. Returns false when there was nothing to wipe.
	wipe: (self: Store, index: number) -> boolean,
}

-- Trims and checks a typed first name: letters, single spaces and . ' -
-- ("John D. Gold"). Returns the clean name or an error. The Creator also
-- asks the server to run it through Roblox's text filter before saving.
function SlotStore.cleanName(raw: string): (string?, string?)
	return CharacterName.clean(raw)
end

function SlotStore.new(): Store
	local slots: { Slot } = {}
	for index = 1, SlotStore.MAX_SLOTS do
		slots[index] = { index = index, locked = index > SlotStore.OPEN_SLOTS, character = nil }
	end

	local store = {} :: Store
	local serverBacked = false
	local function request(payload: { [string]: unknown }): any
		local title = ReplicatedStorage.Shared:WaitForChild(Remote.Title.FolderName, 10)
		local remote = if title then title:FindFirstChild(Remote.Title.CharacterSlots.name) else nil
		if not remote or not remote:IsA("RemoteFunction") then return nil end
		local ok, result = pcall(function() return remote:InvokeServer(payload) end)
		return if ok and type(result) == "table" then result else nil
	end

	function store.refresh(_self: Store): (boolean, string?)
		local reply = request({ kind = "List" })
		if reply and reply.disabled then return true, nil end
		if not reply or not reply.ok then return false, "Character saves unavailable. Try again." end
		serverBacked = true
		for _, entry in reply.slots do
			slots[entry.index] = { index = entry.index, locked = entry.locked, characterId = entry.characterId, character = entry.identity }
		end
		return true, nil
	end

	function store.select(_self: Store, slot: Slot): (boolean, string?)
		if not serverBacked then return true, nil end
		local reply = request({ kind = "Select", index = slot.index, characterId = slot.characterId })
		if reply and reply.ok then return true, nil end
		return false, if reply then reply.message else "Couldn't open that character."
	end

	function store.list(_self: Store): { Slot }
		return slots
	end

	function store.get(_self: Store, index: number): Slot?
		return slots[index]
	end

	function store.save(_self: Store, index: number, character: Character): (boolean, string?)
		local slot = slots[index]
		if not slot then
			return false, "That slot doesn't exist."
		end
		if slot.locked then
			return false, "That slot is locked."
		end
		if serverBacked then
			local reply = request({ kind = "Create", index = index, identity = character })
			if not reply or not reply.ok then return false, if reply then reply.message else "Character save unavailable." end
			slot.characterId = reply.characterId
			if type(reply.bloodlineId) == "string" and reply.bloodlineId ~= "" then
				character = table.clone(character)
				character.bloodlineId = reply.bloodlineId
			end
		end
		slot.character = table.clone(character)
		return true, nil
	end

	function store.rollDraft(_self: Store, index: number): (string?, number?, string?)
		if not serverBacked then return nil, nil, nil end
		local reply = request({ kind = "RollBloodline", index = index })
		if not reply or not reply.ok then
			return nil, nil, if reply then reply.message else "Roll unavailable."
		end
		return reply.bloodlineId, reply.rollsRemaining, nil
	end

	function store.rerollBloodline(_self: Store, index: number): (string?, string?)
		local slot = slots[index]
		if not slot or not slot.character or not slot.characterId then
			return nil, "Choose an occupied slot first."
		end
		if not serverBacked then return nil, nil end
		local reply = request({
			kind = "RerollSlotBloodline",
			index = index,
			characterId = slot.characterId,
			requestId = HttpService:GenerateGUID(false),
		})
		if not reply or not reply.ok then
			return nil, if reply then reply.message else "Reroll unavailable."
		end
		if type(reply.bloodlineId) == "string" then
			slot.character.bloodlineId = reply.bloodlineId
		end
		return reply.bloodlineId, nil
	end

	function store.update(_self: Store, index: number, character: Character): (boolean, string?)
		local slot = slots[index]
		if not slot or slot.character == nil then
			return false, "Choose an occupied slot to customize."
		end
		if slot.locked then
			return false, "That slot is locked."
		end
		local merged = table.clone(character)
		merged.level = slot.character.level
		merged.primary = slot.character.primary
		merged.race = slot.character.race
		if serverBacked and slot.characterId then
			local reply = request({
				kind = "UpdateSlot",
				index = index,
				characterId = slot.characterId,
				firstName = merged.firstName,
				appearance = merged.appearance,
			})
			if reply and reply.ok then
				slot.character = merged
				return true, nil
			end
			return false, if reply then reply.message else "Character save unavailable."
		end
		slot.character = merged
		return true, nil
	end

	function store.wipe(_self: Store, index: number): boolean
		local slot = slots[index]
		if not slot or slot.character == nil then
			return false
		end
		if serverBacked then
			local reply = request({ kind = "Wipe", index = index, characterId = slot.characterId })
			if not reply or not reply.ok then return false end
		end
		slot.character, slot.characterId = nil, nil
		return true
	end

	function store.unlock(_self: Store, index: number): (boolean, string?)
		local slot = slots[index]
		if not slot or not slot.locked then
			return false, nil
		end
		return false, "Buying more slots with Robux is coming soon."
	end

	return store
end

return SlotStore
