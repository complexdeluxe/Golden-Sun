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
local CharacterName = require(ReplicatedStorage.Shared.Core.CharacterName)

export type Gender = "Male" | "Female"
-- The starting origin picked in the Creator (Part 1 Hamon or Part 3 Stand).
export type Origin = "Part1_Hamon" | "Part3_Stand"
-- How the character is drawn: the custom 2D sprite, or (later) the
-- player's own Roblox avatar captured in 8 frames.
export type Model = "Custom2D" | "RobloxAvatar"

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
	character: Character?,
}

local SlotStore = {}

SlotStore.OPEN_SLOTS = 3
SlotStore.MAX_SLOTS = 9
SlotStore.MIN_AGE = 15
SlotStore.MAX_AGE = 25
SlotStore.NAME_MAX = CharacterName.MAX

export type Store = {
	list: (self: Store) -> { Slot },
	get: (self: Store, index: number) -> Slot?,
	save: (self: Store, index: number, character: Character) -> (boolean, string?),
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

	function store.wipe(_self: Store, index: number): boolean
		local slot = slots[index]
		if not slot or slot.character == nil then
			return false
		end
		slot.character = nil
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
