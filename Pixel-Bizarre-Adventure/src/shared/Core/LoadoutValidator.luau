--!strict

local Combat = require("../Contracts/CombatTypes")
local Contract = require("../Contracts/LoadoutTypes")
local Save = require("../Contracts/SaveTypes")
local Catalog = require("../Data/MoveCatalogData")

local function owns(id: Combat.SandboxMoveId, origin: Save.Origin, stand: "silver_chariot"?): boolean
	local source = Catalog.ById[id].source
	return source == "Universal" or (source == "Hamon" and origin == "Part1_Hamon")
		or (source == "SilverChariot" and stand == "silver_chariot")
end

local function shape(value: unknown): Contract.Saved?
	if type(value) ~= "table" then return nil end
	local fields = value :: { [string]: unknown }
	local slots = fields.slotMoveIds
	if type(slots) ~= "table" then return nil end
	local finisherId: Combat.SandboxMoveId? = nil
	if fields.finisherMoveId ~= nil then
		if type(fields.finisherMoveId) ~= "string" then return nil end
		local move = Catalog.ById[fields.finisherMoveId]
		if not move or move.trait ~= "Finisher" then return nil end
		finisherId = move.id
	end
	local ids: { Combat.SandboxMoveId } = {}
	local seen: { [string]: boolean } = {}
	local count = 0
	for i, candidate in slots :: { [unknown]: unknown } do
		if type(i) ~= "number" or i < 1 or i > 7 or i % 1 ~= 0 or type(candidate) ~= "string"
			or #candidate > 32 or seen[candidate] then return nil end
		local move = Catalog.ById[candidate]
		if not move or move.trait == "Guard" or move.trait == "Finisher" then return nil end
		ids[i], seen[candidate] = move.id, true
		count += 1
	end
	-- Every legal equipment selection needs a zero-cost basic attack.
	local basics = 0
	for _, id in ids do if Catalog.isBasic(id) then basics += 1 end end
	if basics ~= 1 then return nil end
	for i = 1, count do if not ids[i] then return nil end end
	return { slotMoveIds = ids, finisherMoveId = finisherId }
end

local function limit(unbound: boolean, tacticalBreadth: boolean): number
	return 5 + (if unbound then 1 else 0) + (if tacticalBreadth then 1 else 0)
end

local function default(origin: Save.Origin, stand: "silver_chariot"?): Contract.Saved
	if stand then
		return { slotMoveIds = { "chariot_rapier_jab", "chariot_reaper_pierce", "chariot_lightspeed_jabs" }, finisherMoveId = "chariot_nothing_is_faster" }
	end
	local ids: { Combat.SandboxMoveId } = { "BasicStrike", "HeavyStrike", "HighRiskHeavy" }
	if origin == "Part1_Hamon" then ids[#ids + 1] = "HamonInterrupt" end
	return { slotMoveIds = ids, finisherMoveId = "Finisher" }
end

local function allowed(loadout: Contract.Saved, origin: Save.Origin, slotLimit: number, stand: "silver_chariot"?): boolean
	if #loadout.slotMoveIds > slotLimit then return false end
	for _, id in loadout.slotMoveIds do if not owns(id, origin, stand) then return false end end
	return loadout.finisherMoveId == nil or owns(loadout.finisherMoveId, origin, stand)
end

local function effective(saved: Contract.Saved?, origin: Save.Origin, slotLimit: number, stand: "silver_chariot"?): Contract.Saved
	return if saved and allowed(saved, origin, slotLimit, stand) then saved else default(origin, stand)
end

local function view(saved: Contract.Saved?, origin: Save.Origin, slotLimit: number, stand: "silver_chariot"?): Contract.View
	local available: { Contract.MoveDisplay } = {}
	for _, move in Catalog.Moves do
		if move.id ~= "Defend" and owns(move.id, origin, stand) then table.insert(available, { id = move.id, label = move.label }) end
	end
	return {
		equipped = effective(saved, origin, slotLimit, stand), available = available, slotLimit = slotLimit,
		starterStandReady = origin == "Part3_Stand" and stand == nil,
		equippedStand = stand,
	}
end

local function battleMoves(loadout: Contract.Saved): { Catalog.Move }
	local moves: { Catalog.Move } = {}
	for _, id in loadout.slotMoveIds do table.insert(moves, Catalog.ById[id]) end
	table.insert(moves, Catalog.ById.Defend)
	if loadout.finisherMoveId then table.insert(moves, Catalog.ById[loadout.finisherMoveId]) end
	return moves
end

return table.freeze({ shape = shape, limit = limit, allowed = allowed, effective = effective, view = view, battleMoves = battleMoves })
