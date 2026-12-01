--!strict
-- Character save slots for Character Select.
--
-- A player starts with OPEN_SLOTS open slots; the rest up to MAX_SLOTS are
-- locked and will be bought with Robux. An open slot is empty ("???") until
-- a character is created in it.
--
-- Session only for now: the server keeps one character per player and has no
-- slot contract yet, so slots, names, age, gender and bloodline reset when the
-- player rejoins. The appearance itself is still committed to the server
-- through the campaign's CommitAppearance. Swap this store for a server-backed
-- one when the contract lands; the screens only use the functions below.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AppearanceTypes = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)

export type Gender = "Male" | "Female"

export type Character = {
	firstName: string,
	gender: Gender,
	age: number,
	bloodlineId: string,
	race: string,
	primary: string?,
	level: number,
	appearance: AppearanceTypes.Appearance,
}

export type Slot = {
	index: number,
	locked: boolean,
	character: Character?,
}

local SlotStore = {}

SlotStore.OPEN_SLOTS = 3
SlotStore.MAX_SLOTS = 6
SlotStore.MIN_AGE = 15
SlotStore.MAX_AGE = 20
SlotStore.NAME_MAX = 14

export type Store = {
	list: (self: Store) -> { Slot },
	get: (self: Store, index: number) -> Slot?,
	save: (self: Store, index: number, character: Character) -> (boolean, string?),
	-- Stub for the Robux purchase. Returns false and a message until it exists.
	unlock: (self: Store, index: number) -> (boolean, string?),
}

-- Trims and checks a typed first name. Returns the clean name or an error.
-- Display only: a name other players can see must also pass TextService
-- filtering on the server once names are saved.
function SlotStore.cleanName(raw: string): (string?, string?)
	local name = string.gsub(string.gsub(raw, "^%s+", ""), "%s+$", "")
	name = string.gsub(name, "%s+", " ")
	if name == "" then
		return nil, "Enter a name."
	end
	if #name > SlotStore.NAME_MAX then
		return nil, `Names are up to {SlotStore.NAME_MAX} letters.`
	end
	if string.find(name, "[^%a '%-]") then
		return nil, "Letters, spaces, ' and - only."
	end
	return name, nil
end

function SlotStore.new(): Store
	local slots: { Slot } = {}
	for index = 1, SlotStore.MAX_SLOTS do
		slots[index] = { index = index, locked = index > SlotStore.OPEN_SLOTS, character = nil }
	end

	local store = {} :: Store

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
		slot.character = table.clone(character)
		return true, nil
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
