--!strict

local Campaign = require("../Data/CampaignPartsData")
local Map = require("../Contracts/MapTypes")
local Save = require("../Contracts/SaveTypes")

export type Life = { id: string, settled: boolean, isFinalAttempt: boolean }
export type Event = {
	lifeId: string, battleId: string, act: number, part: number, nodeId: Map.NodeId,
	outcome: "Clear" | "Defeat", kitId: string?, years: number,
}
export type Bridge = {
	life: (number, boolean?) -> Life?,
	apply: (number, Event) -> boolean,
}
export type Saved = {
	lifeId: string?,
	clears: { [string]: { [Map.NodeId]: boolean } },
	pending: Event?,
	-- Present until the heir starts an encounter. Rank 0 means no bonus has been paid.
	starterPurseRank: number?,
	-- The route position (Act) of the last encounter started. Breaks ties for the Bag backdrop.
	lastAct: number?,
}

local Progression = {}
function Progression.nodeId(id: unknown): boolean
	return id == "F1" or id == "F2" or id == "F3" or id == "F4" or id == "F5" or id == "F6" or id == "F7"
		or id == "D1" or id == "D2" or id == "D3" or id == "Castle"
end

function Progression.decode(value: unknown): Saved?
	if value == nil then return { clears = {} } end
	if type(value) ~= "table" then return nil end
	local raw = value :: { [string]: unknown }
	if type(raw.clears) ~= "table" or (raw.lifeId ~= nil and type(raw.lifeId) ~= "string") then return nil end
	local purse = raw.starterPurseRank
	if purse ~= nil and (type(purse) ~= "number" or not (purse >= 0 and purse <= 3 and purse % 1 == 0)
		or raw.lifeId == nil) then return nil end
	for act, nodes in raw.clears :: { [string]: unknown } do
		if (act ~= "2" and act ~= "3" and act ~= "4" and act ~= "5") or type(nodes) ~= "table" then return nil end
		for id, cleared in nodes :: { [string]: unknown } do
			if not Progression.nodeId(id) or cleared ~= true then return nil end
		end
	end
	local last = raw.lastAct
	if last ~= nil and (type(last) ~= "number" or not (last >= 1 and last <= 5 and last % 1 == 0)) then return nil end
	if raw.pending ~= nil then
		if type(raw.pending) ~= "table" then return nil end
		local event = raw.pending :: { [string]: unknown }
		local act, part, years = event.act, event.part, event.years
		if type(event.lifeId) ~= "string" or event.lifeId ~= raw.lifeId or type(event.battleId) ~= "string"
			or not Progression.nodeId(event.nodeId) or (event.outcome ~= "Clear" and event.outcome ~= "Defeat")
			or (event.outcome == "Defeat" and event.nodeId ~= "Castle")
			or type(act) ~= "number" or not (act >= 1 and act <= 5 and act % 1 == 0)
			or type(part) ~= "number" or not (part >= 1 and part <= 5 and part % 1 == 0)
			or type(years) ~= "number" or not (years >= 0 and years <= 4 and years % 1 == 0)
			or (event.kitId ~= nil and type(event.kitId) ~= "string") then return nil end
	end
	return raw :: Saved
end

-- A Part opens once the Part before it on the route has cleared this node.
Progression.UnlockNode = "D3" :: Map.NodeId
Progression.Acts = 5

function Progression.clears(progression: Saved, first: { [Map.NodeId]: boolean }, act: number): { [Map.NodeId]: boolean }
	return if act == 1 then first else progression.clears[tostring(act)] or {}
end

function Progression.unlocked(progression: Saved, first: { [Map.NodeId]: boolean }, act: number, origin: Save.Origin?): boolean
	if act <= 1 then return true end
	if act > Progression.Acts then return false end
	if not origin then
		return Progression.clears(progression, first, act - 1)[Progression.UnlockNode] == true
	end
	local function partDone(storyPart: number): boolean
		local partAct = Progression.actForPart(origin, storyPart)
		return partAct ~= nil and Progression.clears(progression, first, partAct)[Progression.UnlockNode] == true
	end
	local starterPart = Progression.part(origin, 1).storyPart
	local targetPart = Progression.part(origin, act).storyPart
	if targetPart == starterPart then
		return true
	elseif targetPart == 1 or targetPart == 3 then
		-- Clearing your starter Origin unlocks the alternate Origin (alongside your own sequel).
		return partDone(starterPart)
	elseif targetPart == 2 then
		-- Part 1 D3 unlocks Part 2.
		return partDone(1)
	elseif targetPart == 4 then
		-- Part 3 D3 unlocks Part 4.
		return partDone(3)
	elseif targetPart == 5 then
		-- Part 5 requires clearing BOTH Part 2 D3 and Part 4 D3.
		return partDone(2) and partDone(4)
	end
	return Progression.clears(progression, first, act - 1)[Progression.UnlockNode] == true
end

-- The furthest Part opened on the route.
function Progression.currentAct(progression: Saved, first: { [Map.NodeId]: boolean }): number
	local act = 1
	while act < Progression.Acts and Progression.unlocked(progression, first, act + 1) do act += 1 end
	return act
end

-- The Act that plays a story Part on this origin's route.
function Progression.actForPart(origin: Save.Origin, storyPart: number): number?
	for act, entry in Campaign.OriginRoutes[origin] do
		if entry.storyPart == storyPart then return act end
	end
	return nil
end

-- What a locked Act asks for, in player words.
function Progression.requirement(origin: Save.Origin, act: number): string
	local node = string.gsub(Progression.UnlockNode, "^D", "Dungeon ")
	local starterPart = Progression.part(origin, 1).storyPart
	local targetPart = Progression.part(origin, act).storyPart
	if targetPart == 1 or targetPart == 3 then
		return `Complete Part {starterPart} {node}`
	elseif targetPart == 2 then
		return `Complete Part 1 {node}`
	elseif targetPart == 4 then
		return `Complete Part 3 {node}`
	elseif targetPart == 5 then
		return `Complete Part 2 & Part 4 {node}`
	end
	return `Complete Part {starterPart} {node}`
end

function Progression.part(origin: Save.Origin, act: number): Campaign.Part
	return Campaign.Parts[Campaign.OriginRoutes[origin][act].storyPart]
end

function Progression.node(origin: Save.Origin, act: number, id: Map.NodeId): Campaign.Node
	for _, node in Progression.part(origin, act).nodes do
		if node.id == id then return node end
	end
	error("Missing campaign catalog node")
end

-- Nine years per Act. The final Castle awards four years on a first clear.
-- Early flags and the three dungeons account for the other five.
function Progression.years(id: Map.NodeId): number
	if id == "Castle" then return 4 end
	return if id == "F1" or id == "F2" or id == "F4" or id == "D2" or id == "D3" then 1 else 0
end

return table.freeze(Progression)
