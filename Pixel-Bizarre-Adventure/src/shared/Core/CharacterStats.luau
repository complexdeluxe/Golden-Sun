--!strict
-- Stat points. Every level past 1 gives PointsPerLevel points to put into
-- Power, Vitality, Defense or Speed, up to Cap points each. Points can be
-- taken back for free at the Hub.
--
--   Power     +1 Power (both physical and special) per point
--   Vitality  +2 Max HP per point
--   Defense   +2 Defense per point (each Defense is 0.2% less damage taken)
--   Speed     +1 Speed for every 5 points

local Hub = require("../Contracts/HubTypes")
local Math = require("./SandboxMath")

export type Spent = { [Hub.StatId]: number }
export type Bonus = { power: number, maxHp: number, defense: number, speed: number }

local Stats = {}

Stats.PointsPerLevel = 3
Stats.Cap = 50
Stats.Order = table.freeze({ "Power", "Vitality", "Defense", "Speed" } :: { Hub.StatId })

function Stats.isStat(value: unknown): boolean
	return value == "Power" or value == "Vitality" or value == "Defense" or value == "Speed"
end

function Stats.empty(): Spent
	return { Power = 0, Vitality = 0, Defense = 0, Speed = 0 }
end

-- Nil (no points spent yet) decodes to all zeroes. Bad data fails the decode.
function Stats.decode(value: unknown): Spent?
	if value == nil then return Stats.empty() end
	if type(value) ~= "table" then return nil end
	local spent = Stats.empty()
	for key, amount in value :: { [unknown]: unknown } do
		if not Stats.isStat(key) or type(amount) ~= "number" or amount < 0 or amount > Stats.Cap or amount % 1 ~= 0 then
			return nil
		end
		spent[key :: Hub.StatId] = amount :: number
	end
	return spent
end

function Stats.total(spent: Spent): number
	local total = 0
	for _, id in Stats.Order do total += spent[id] or 0 end
	return total
end

function Stats.earned(level: number): number
	return math.max(0, level - 1) * Stats.PointsPerLevel
end

function Stats.unspent(level: number, spent: Spent): number
	return math.max(0, Stats.earned(level) - Stats.total(spent))
end

function Stats.bonus(spent: Spent): Bonus
	return {
		power = spent.Power or 0,
		maxHp = 2 * (spent.Vitality or 0),
		defense = 2 * (spent.Defense or 0),
		speed = (spent.Speed or 0) // 5,
	}
end

-- Smooth campaign combat stat curve (removes the abrupt Act 2 filler defense cliff).
function Stats.fight(level: number, act: number, physicalBonus: number, focus: number, bonus: Bonus)
	local power = 2 * level + 4 * act + bonus.power
	return {
		maxHp = Math.playerHp(level, level) + bonus.maxHp,
		power = power + physicalBonus,
		defense = 10 + 4 * act + math.floor(level * 0.6) + bonus.defense,
		speed = 12 + math.floor(level / 5) + bonus.speed,
		stamina = 5 + math.min(5, math.floor((focus + level + 30) / 15)),
		precision = Math.focusPrecision(focus),
	}
end

return table.freeze(Stats)
