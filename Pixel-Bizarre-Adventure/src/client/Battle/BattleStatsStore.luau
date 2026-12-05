--!strict
-- Summarizes a campaign encounter's server battle log for the Results screen.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Combat = require(ReplicatedStorage.Shared.Contracts.CombatTypes)

export type Entry = { actorId: string, name: string, team: "Player" | "Enemy", damage: number }
local currentEncounter: string? = nil
local fighters: { [string]: Entry } = {}
local results: { Entry } = {}
local BattleStatsStore = {}

function BattleStatsStore.capture(encounterId: string, snapshot: Combat.BattleHudSnapshot, finished: boolean)
	if currentEncounter ~= encounterId then
		currentEncounter = encounterId
		table.clear(fighters)
		table.clear(results)
	end
	for _, actor in snapshot.actors do
		fighters[actor.id] = { actorId = actor.id, name = actor.displayName, team = actor.team, damage = 0 }
	end
	if not finished then return end

	table.clear(results)
	for _, entry in fighters do entry.damage = 0 end
	for _, event in snapshot.log do
		local attacker = if event.actorId then fighters[event.actorId] else nil
		if event.kind == "Damage" and attacker and event.amount and event.amount > 0 then
			attacker.damage += event.amount
		end
	end
	for _, entry in fighters do table.insert(results, entry) end
	table.sort(results, function(a, b)
		if a.damage ~= b.damage then return a.damage > b.damage end
		if a.team ~= b.team then return a.team == "Player" end
		if a.name ~= b.name then return a.name < b.name end
		return a.actorId < b.actorId
	end)
end

function BattleStatsStore.list(encounterId: string): { Entry }
	return if currentEncounter == encounterId then table.clone(results) else {}
end

return table.freeze(BattleStatsStore)
