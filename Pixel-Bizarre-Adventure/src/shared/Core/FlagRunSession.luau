--!strict

local Map = require("../Contracts/MapTypes")
local Combat = require("../Contracts/CombatTypes")

export type Run = {
	id: string, act: number, nodeId: Map.NodeId, optionId: string,
	phase: "ChoosePath" | "Fighting" | "ChooseNext" | "Complete",
	step: number, hp: number?, resolve: number, lobbyId: string?,
	progress: number, targetProgress: number, supplyCaches: number,
}

local paths: { Map.FlagPath } = { "GruntFight", "HarderFight", "SupplyCache", "RareEvent" }

local function new(id: string, act: number, nodeId: Map.NodeId, optionId: string, resolve: number?, lobbyId: string?, dungeonSegment: boolean?): Run
	return { id = id, act = act, nodeId = nodeId, optionId = optionId, phase = "ChoosePath", step = 1, resolve = resolve or 0, lobbyId = lobbyId,
		progress = 0, targetProgress = if dungeonSegment then 5 else 3, supplyCaches = 0 }
end

local function canChoose(run: Run, path: Map.FlagPath): boolean
	return run.phase == "ChoosePath" and (path ~= "SupplyCache" or run.supplyCaches < 2)
end

local function weight(path: Map.FlagPath): number
	return if path == "HarderFight" then 1.5 elseif path == "SupplyCache" then 0.5 else 1
end

local function reachesBoss(run: Run, path: Map.FlagPath): boolean
	return run.progress + weight(path) >= run.targetProgress
end

local function view(run: Run): Map.FlagRunView
	local available: { Map.FlagPath } = {}
	for _, path in paths do if canChoose(run, path) then table.insert(available, path) end end
	return {
		id = run.id, act = run.act, nodeId = run.nodeId, phase = run.phase, step = run.step,
		hp = run.hp, resolve = run.resolve, lobbyId = run.lobbyId, paths = available,
		progress = run.progress, targetProgress = run.targetProgress, supplyCaches = run.supplyCaches,
	}
end

local function modifiers(path: Map.FlagPath, supply: Map.SupplyChoice?, rareRoll: number): (number, number, number, number)
	if path == "HarderFight" then return 1.30, 0, 2, 0 end
	if path == "RareEvent" then
		if rareRoll < 0.5 then return 1.15, 0, 4, 0 end
		return 0.9, 0.15, 0, 0
	end
	if path == "SupplyCache" then
		if supply == "Shop" then return 0.95, 0.40, 2, 12 end
		if supply == "Buff" then return 1, 0, 4, 0 end
		return 1, 0.25, 0, 0
	end
	return 0.85, 0, 0, 0
end

local function endFight(run: Run, path: Map.FlagPath, won: boolean, hp: number, resolve: number)
	run.hp = hp
	run.resolve = math.clamp(resolve, 0, Combat.Phase2Limits.MaxResolve)
	if path == "SupplyCache" then run.supplyCaches += 1 end
	if won then run.progress = math.min(run.targetProgress, run.progress + weight(path)) end
	run.phase = if won and run.progress < run.targetProgress then "ChooseNext" else "Complete"
end

return table.freeze({ new = new, view = view, modifiers = modifiers, endFight = endFight, canChoose = canChoose, reachesBoss = reachesBoss })
