--!strict
-- Client-side accumulator for per-fighter damage dealt in the most recent battle,
-- powering the Bit Heroes-style post-battle STATS damage breakdown modal.

export type Entry = {
	actorId: string,
	name: string,
	team: "Player" | "Enemy",
	damage: number,
}

local BattleStatsStore = {}

local currentBattleId: string? = nil
local entries: { [string]: Entry } = {}

function BattleStatsStore.begin(battleId: string)
	if currentBattleId == battleId then
		return
	end
	currentBattleId = battleId
	table.clear(entries)
end

function BattleStatsStore.register(actorId: string, name: string, team: "Player" | "Enemy")
	if not entries[actorId] then
		entries[actorId] = { actorId = actorId, name = name, team = team, damage = 0 }
	else
		entries[actorId].name = name
		entries[actorId].team = team
	end
end

function BattleStatsStore.recordDamage(actorId: string, name: string, team: "Player" | "Enemy", amount: number)
	if amount <= 0 then return end
	BattleStatsStore.register(actorId, name, team)
	entries[actorId].damage += math.round(amount)
end

function BattleStatsStore.list(): { Entry }
	local out: { Entry } = {}
	for _, e in entries do
		table.insert(out, table.clone(e))
	end
	table.sort(out, function(a, b)
		if a.damage ~= b.damage then
			return a.damage > b.damage
		end
		if a.team ~= b.team then
			return a.team == "Player"
		end
		return a.name < b.name
	end)
	return out
end

return BattleStatsStore
