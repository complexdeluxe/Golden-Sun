--!strict

local Combat = require("../Contracts/CombatTypes")

export type Trait = "Basic" | "Guard" | "Finisher" | "WindupInterrupt"
export type OnHit = { read status: "AntiRegen" | "Bleed", read turns: number, read chance: number }
export type Move = {
	read id: Combat.SandboxMoveId,
	read label: string,
	read tag: Combat.ScalingTag,
	read cost: number,
	read multiplier: number,
	read qte: "None" | "Standard" | "HighRiskThreeCheck",
	read trait: Trait?,
	read source: "Universal" | "Hamon" | "SilverChariot",
	read cooldown: number?,
	read precisionPp: number?,
	read onHit: OnHit?,
	read presentationActor: "Stand"?,
	read clipKey: Combat.BattleClipKey?,
	read vfxKey: Combat.BattleVfxKey?,
	read description: string?,
}

-- Compatibility entries for the existing combat HUD and sandbox. Authored
-- kit moves can join this catalog as their effects and UI are implemented.
local moves: { Move } = {
	{ id = "BasicStrike", label = "Basic Strike", tag = "AutoBest", cost = 0, multiplier = 1, qte = "None", trait = "Basic", source = "Universal" },
	{ id = "HeavyStrike", label = "Heavy Strike", tag = "Physical", cost = 3, multiplier = 1.50, qte = "Standard", source = "Universal" },
	{ id = "HighRiskHeavy", label = "High-Risk Heavy", tag = "Hybrid", cost = 3,
		multiplier = Combat.HighRiskHeavy.baseMultiplier, qte = "HighRiskThreeCheck", source = "Universal" },
	{ id = "Defend", label = "Defend", tag = "Physical", cost = 0, multiplier = 0, qte = "None", trait = "Guard", source = "Universal" },
	{ id = "HamonInterrupt", label = "Hamon Interrupt", tag = "Special", cost = 2, multiplier = 0.75,
		qte = "None", trait = "WindupInterrupt", source = "Hamon" },
	{ id = "Finisher", label = "Finisher", tag = "AutoBest", cost = 0, multiplier = 2, qte = "None", trait = "Finisher", source = "Universal" },
	{ id = "hamon_ripple_strike", label = "Ripple Strike", tag = "Special", cost = 0, multiplier = 1, qte = "None",
		trait = "Basic", source = "Hamon", onHit = { status = "AntiRegen", turns = 1, chance = 100 }, clipKey = "basic", vfxKey = "HamonSpark",
		description = "A Hamon strike that applies Anti-Regen for one turn." },
	{ id = "hamon_zoom_punch", label = "Zoom Punch", tag = "Special", cost = 2, multiplier = 1.15, qte = "Standard",
		trait = "WindupInterrupt", source = "Hamon", cooldown = 1, onHit = { status = "AntiRegen", turns = 1, chance = 100 },
		clipKey = "skill", vfxKey = "HamonZoomArc", description = "Interrupts a valid windup and applies Anti-Regen." },
	{ id = "chariot_rapier_jab", label = "Rapier Jab", tag = "Physical", cost = 0, multiplier = 1, qte = "None",
		trait = "Basic", source = "SilverChariot", presentationActor = "Stand", clipKey = "basic", vfxKey = "ChariotThrust", description = "Silver Chariot's quick rapier thrust." },
	{ id = "chariot_reaper_pierce", label = "Reaper Pierce", tag = "Physical", cost = 2, multiplier = 1.40, qte = "Standard",
		source = "SilverChariot", presentationActor = "Stand", cooldown = 2, onHit = { status = "Bleed", turns = 2, chance = 15 }, clipKey = "skill",
		vfxKey = "ChariotThrust", description = "Rapier thrust with a 15% chance to inflict two turns of Bleed." },
	{ id = "chariot_lightspeed_jabs", label = "Lightspeed Jabs", tag = "Physical", cost = 3, multiplier = 1.70, qte = "HighRiskThreeCheck",
		source = "SilverChariot", presentationActor = "Stand", cooldown = 2, clipKey = "heavy", vfxKey = "ChariotBarrage",
		description = "A four-hit visual barrage with one damage roll, graded by three timing checks." },
	{ id = "chariot_nothing_is_faster", label = "Nothing Is Faster", tag = "Physical", cost = 0, multiplier = 2, qte = "None",
		trait = "Finisher", source = "SilverChariot", presentationActor = "Stand", precisionPp = 15, clipKey = "finisher", vfxKey = "ChariotBarrage",
		description = "Spends On Fire for a thrust with 15 extra points of Precision." },
}
local byId: { [string]: Move } = {}
local universal: { Move } = {}
for _, move in moves do
	if move.onHit then table.freeze(move.onHit) end
	table.freeze(move)
	byId[move.id] = move
	if move.source == "Universal" then table.insert(universal, move) end
end

return table.freeze({
	Moves = table.freeze(moves), ById = table.freeze(byId), Universal = table.freeze(universal),
	isBasic = function(id: Combat.SandboxMoveId): boolean return byId[id].trait == "Basic" end,
})
