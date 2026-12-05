--!strict

local Combat = require("../Contracts/CombatTypes")
local Contract = require("../Contracts/LoadoutTypes")
local Save = require("../Contracts/SaveTypes")
local Catalog = require("../Data/MoveCatalogData")

local function owns(id: Combat.SandboxMoveId, origin: Save.Origin, stand: string?, technique: string?): boolean
	local source = Catalog.ById[id].source
	return source == "Universal" or (source == "Hamon" and (origin == "Part1_Hamon" or technique == "Hamon"))
		or (source == "SilverChariot" and stand == "silver_chariot")
		or (stand ~= nil and source == stand)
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
			or #candidate > 48 or seen[candidate] then return nil end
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

local function default(origin: Save.Origin, stand: string?, technique: string?): Contract.Saved
	if stand == "silver_chariot" then
		return { slotMoveIds = { "chariot_rapier_jab", "chariot_reaper_pierce", "chariot_lightspeed_jabs" }, finisherMoveId = "chariot_nothing_is_faster" }
	elseif stand and Catalog.ById[stand .. "_basic"] then
		local slots: { Combat.SandboxMoveId } = { stand .. "_basic" }
		if Catalog.ById[stand .. "_skill"] then table.insert(slots, stand .. "_skill") end
		if Catalog.ById[stand .. "_heavy"] then table.insert(slots, stand .. "_heavy") end
		local fin = if Catalog.ById[stand .. "_finisher"] then stand .. "_finisher" else "Finisher"
		return { slotMoveIds = slots, finisherMoveId = fin }
	end
	if technique == "Hamon" then
		return { slotMoveIds = { "hamon_ripple_strike", "hamon_zoom_punch", "HeavyStrike", "HamonInterrupt" }, finisherMoveId = "Finisher" }
	end
	local ids: { Combat.SandboxMoveId } = { "BasicStrike", "HeavyStrike", "HighRiskHeavy" }
	if origin == "Part1_Hamon" then ids[#ids + 1] = "HamonInterrupt" end
	return { slotMoveIds = ids, finisherMoveId = "Finisher" }
end

local function allowed(loadout: Contract.Saved, origin: Save.Origin, slotLimit: number, stand: string?, technique: string?): boolean
	if #loadout.slotMoveIds > slotLimit then return false end
	for _, id in loadout.slotMoveIds do if not owns(id, origin, stand, technique) then return false end end
	return loadout.finisherMoveId == nil or owns(loadout.finisherMoveId, origin, stand, technique)
end

local function effective(saved: Contract.Saved?, origin: Save.Origin, slotLimit: number, stand: string?, technique: string?): Contract.Saved
	return if saved and allowed(saved, origin, slotLimit, stand, technique) then saved else default(origin, stand, technique)
end

local function view(saved: Contract.Saved?, origin: Save.Origin, slotLimit: number, stand: string?, technique: string?): Contract.View
	local available: { Contract.MoveDisplay } = {}
	for _, move in Catalog.Moves do
		if move.id ~= "Defend" and owns(move.id, origin, stand, technique) then table.insert(available, { id = move.id, label = move.label }) end
	end
	return {
		equipped = effective(saved, origin, slotLimit, stand, technique), available = available, slotLimit = slotLimit,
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
