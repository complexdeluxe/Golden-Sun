--!strict

local Combat = require("../Contracts/CombatTypes")
local Assets = require("../Contracts/AssetManifest")
local Remote = require("../Contracts/RemoteContract")
local Math = require("./SandboxMath")
local Encounter = require("../Data/BlackSabbathEncounter")
local MoveCatalog = require("../Data/MoveCatalogData")
local CompanionCatalog = require("../Data/CompanionCatalog")

local Limits = Combat.Phase2Limits
local Heavy = Combat.HighRiskHeavy
local PLAYER = "player"
local COMPANION = "companion"
local COMPANION_TWO = "companion_2"
local CHECK_GRACE_SECONDS = 0.15
local SABBATH = "black_sabbath"
local ALLOWED: Combat.ActionLegality = { canUse = true }
local RING_LEAD_SECONDS = 0.12
local RING_APPROACH_SECONDS = 0.65
local RING_HIT_WINDOW_SECONDS = 0.45
local RING_RESET_SECONDS = 0.22
-- Enemy attacks wait on a server-side defence ring. The telegraph gives the
-- client time to finish the last animation and warn the player first.
local DEFEND_TELEGRAPH_SECONDS = 1.0
local DEFEND_APPROACH_SECONDS = 0.65
local DEFEND_BLOCK_WINDOW_SECONDS = 0.40
local DEFEND_DODGE_WINDOW_SECONDS = 0.14
local BLOCK_DAMAGE_FRACTION = 0.5
local DODGE_RESOLVE = 5
local DEFEND_RING_GAP_SECONDS = 0.25

export type ActOpponent = {
	id: string,
	label: string,
	jabLabel: string,
	jabVfxKey: Combat.BattleVfxKey?,
	heavyLabel: string,
	hp: number?,
	jabPower: number?,
	heavyPower: number?,
	heavyStatus: ("Bleed" | "Stun")?,
	spriteKey: Assets.AssetKey?,
	enemyTier: Combat.EnemyTier?,
	silhouette: boolean?,
	appearance: Combat.FighterLook?,
	standId: string?,
	standSpriteKey: Assets.AssetKey?,
	-- The heavy can only be blocked (ranged or unseen attacks).
	heavyBlockOnly: boolean?,
	rare: boolean?,
}

-- A companion's Stand skill. Power is a multiple of the companion's basic hit.
export type CompanionSkill = {
	id: string,
	label: string,
	target: "Single" | "AllFoes" | "Self" | "Ally",
	power: number,
	trueDamage: boolean?,
	freezeTurns: number?,
	-- Heals this fraction of the target's max HP.
	heal: number?,
	-- Heals the companion for this fraction of the damage dealt.
	drain: number?,
	cooldown: number?,
}

export type ActCompanion = {
	-- CompanionCatalog id; fills skills when they are not given.
	companionId: string?,
	-- The companion's own skills. Nil or empty: basic strikes only.
	skills: { CompanionSkill }?,
	-- The server plays the companion's turns (default). False hands them to the client.
	auto: boolean?,
	label: string,
	spriteKey: Assets.AssetKey?,
	-- Party companions scale the base companion. Nil keeps the base numbers.
	hpScale: number?,
	powerScale: number?,
	speed: number?,
}

type Actor = {
	view: Combat.SandboxActorState,
	physical: number,
	special: number,
	defense: number,
	focus: number,
	baseDodge: number,
	smoke: boolean,
	whetstone: boolean,
	stunned: boolean,
	lowHpTriggered: boolean,
	fireStartedAfterPrimary: boolean,
	naturalTurns: number,
	readyTurnByMove: { [string]: number },
	skills: { CompanionSkill }?,
	auto: boolean?,
	bleedSourceId: string?,
}

type Challenge = {
	id: string,
	move: Encounter.Move,
	actorId: string,
	targetId: string,
	results: { Combat.QteCheckResult },
	nextIndex: number,
	grade: number,
} & (
	{ mode: "Manual", kind: "Standard" | "HighRiskThreeCheck", rings: { Combat.ManualQteCheck } }
	| { mode: "UntimedCue", kind: "HighRiskThreeCheck", cues: { Combat.QteInput } }
)

-- An enemy attack paused before damage, waiting on the target's defence ring.
type Defense = {
	id: string,
	enemyId: string,
	targetId: string,
	intent: Combat.SandboxIntent,
	status: ("Bleed" | "Stun")?,
	vfxKey: Combat.BattleVfxKey?,
	telegraphAt: number,
	-- One ring for a normal hit; boss heavies ask for several in a row.
	rings: { Combat.ManualQteCheck },
	dodges: { { opens: number, closes: number } },
	results: { Combat.QteCheckResult },
	grades: { Combat.DefenseGrade },
	nextIndex: number,
	blockOnly: boolean,
}

-- Torment and Raid rules the encounter sets on the enemy side.
export type EnemyRules = {
	-- Every heavy can only be blocked.
	blockOnlyHeavies: boolean?,
	-- Chance (0-1) that a jab can only be blocked.
	blockOnlyJabChance: number?,
	-- Heavy windups can't be interrupted by an offensive hit.
	uninterruptibleHeavies: boolean?,
	-- Rings a boss heavy asks for (Raid bosses). Nil or 1: one ring.
	bossHeavyChecks: number?,
}

export type State = {
	playerMoves: { Encounter.Move }?,
	id: string,
	level: number,
	act: number,
	stage: "Night" | "Neutral",
	enemyId: string,
	enemyIds: { string },
	actOpponent: ActOpponent?,
	actOpponents: { [string]: ActOpponent }?,
	waveStartsOn: number?,
	mode: Combat.QteMode,
	revision: number,
	round: number,
	actors: { [string]: Actor },
	roster: { string },
	tieOrder: { [string]: number },
	queue: { Combat.TurnOrderEntry },
	queueIndex: number,
	active: string?,
	outcome: Combat.CombatOutcome,
	log: { Combat.SandboxLogEvent },
	intent: Combat.SandboxIntent?,
	intents: { [string]: Combat.SandboxIntent },
	exposed: boolean,
	qte: Challenge?,
	defense: Defense?,
	-- Torment and bosses shrink the defence windows (1 = normal).
	defenseWindowScale: number?,
	enemyRules: EnemyRules?,
	joestarRetreat: boolean?,
	retreatAttempted: boolean?,
	random: () -> number,
	clock: () -> number,
	charges: number,
	heals: number,
	medKit: boolean,
	stock: { [Combat.BeltItemId]: number },
	tactic: Combat.TacticMode,
	redirects: number,
	assistUsed: boolean,
}

local Battle = {}
local finishTurn: (actor: Actor) -> ()

local function blocked(reason: string): Combat.ActionLegality
	return { canUse = false, disabledReason = reason }
end

local function when(noIssue: boolean, reason: string): Combat.ActionLegality
	return if noIssue then ALLOWED else blocked(reason)
end

local function raise(state: State, event: Combat.SandboxLogEvent)

	table.insert(state.log, event)
end

local function note(state: State, kind: "Action" | "Guard" | "Defeated" | "Outcome" | "Assist" | "Resolve" | "Status", message: string, id: string?)
	raise(state, { turn = state.round, kind = kind, message = message, actorId = id })
end

local function qteOpen(state: State): boolean
	return state.qte ~= nil or state.defense ~= nil
end

local function chance(state: State, percent: number): boolean
	return percent >= 100 or (percent > 0 and state.random() * 100 < percent)
end

local function step(state: State): "LighterStrike" | "ShadowGrabWindup" | "ShadowGrabLanding" | "FadeIntoShadow"
	local beat = (state.round - 1) % 4
	if beat == 0 then return "LighterStrike" end
	if beat == 1 then return "ShadowGrabWindup" end
	if beat == 2 then return "ShadowGrabLanding" end
	return "FadeIntoShadow"
end

local function dodge(actor: Actor): number
	return math.min(50, actor.baseDodge + (if actor.smoke then 20 else 0))
end

local function addResolve(state: State, actor: Actor, gain: number): number
	local view = actor.view
	if view.onFireTurnsRemaining > 0 then return 0 end
	local delta = if gain < 0 then -math.min(view.resolve, -gain)
		else math.min(gain, Limits.ResolveGainPerTurn - view.resolveGainedThisTurn, Limits.MaxResolve - view.resolve)
	view.resolve += delta
	view.resolveGainedThisTurn += math.max(0, delta)
	if view.resolve == Limits.MaxResolve then
		view.onFireTurnsRemaining = Limits.OnFireTurns
		view.finisherReady = true
		actor.fireStartedAfterPrimary = state.active ~= view.id or not view.primaryAvailable
		note(state, "Resolve", view.displayName .. " is On Fire!", view.id)
	end
	return delta
end

local function stopFire(actor: Actor)
	actor.view.onFireTurnsRemaining = 0
	actor.view.finisherReady = false
	actor.view.resolve = 0
	actor.fireStartedAfterPrimary = false
end

local function firstLivingEnemyId(state: State): string
	for _, id in state.enemyIds do
		local enemy = state.actors[id]
		if enemy and enemy.view.hp > 0 then return id end
	end
	return state.enemyId
end

local function allEnemiesDown(state: State): boolean
	for _, id in state.enemyIds do
		local enemy = state.actors[id]
		if enemy and enemy.view.hp > 0 then return false end
	end
	return true
end

local function syncPrimaryEnemy(state: State)
	local primary = firstLivingEnemyId(state)
	state.enemyId = primary
	if state.actOpponents then
		state.actOpponent = state.actOpponents[primary] or state.actOpponent
		local nextIntent = state.intents[primary]
		if not nextIntent then
			for _, id in state.enemyIds do
				if state.intents[id] then
					nextIntent = state.intents[id]
					break
				end
			end
		end
		state.intent = nextIntent
	end
end

local function livingAllyId(state: State, excluded: string?): string?
	for _, id in state.roster do
		local view = state.actors[id].view
		if id ~= excluded and view.team == "Player" and view.hp > 0 then return id end
	end
	return nil
end

local function applyDamage(state: State, source: Actor, target: Actor, damage: number, moveId: string, grade: number?,
	vfxKey: Combat.BattleVfxKey?, clipKey: Combat.BattleClipKey?, critical: boolean?, defenseGrade: Combat.DefenseGrade?)
	local view = target.view
	local before = view.hp
	view.hp = math.max(0, view.hp - damage)
	local damageTaken = before - view.hp
	local verb = if view.id == PLAYER then "take" else "takes"
	raise(state, {
		turn = state.round, kind = "Damage", actorId = source.view.id, targetId = view.id,
		moveId = moveId, amount = damageTaken, qteGrade = grade, vfxKey = vfxKey, clipKey = clipKey,
		critical = if critical then true else nil, defenseGrade = defenseGrade,
		message = string.format("%s%s %s %d damage%s", if critical then "Critical! " else "", view.displayName, verb, damageTaken,
			if defenseGrade == "Block" then " through the block." else "."),
	})
	if view.hp == 0 then
		local surrender = view.team == "Enemy" and state.actOpponent ~= nil
		note(state, "Defeated", view.displayName .. (if surrender then " yields." else " falls."), view.id)
		if view.team == "Enemy" then
			state.intents[view.id] = nil
			if allEnemiesDown(state) then
				state.outcome = "Victory"
			else
				syncPrimaryEnemy(state)
			end
		elseif not livingAllyId(state) then
			state.outcome = "Defeat"
		end
		if state.outcome ~= "InProgress" then
			state.active = nil
			state.intent = nil
			table.clear(state.intents)
			if not surrender then
				note(state, "Outcome", if state.outcome == "Victory" then view.displayName .. " is defeated." else "The party falls.")
			end
		end
	elseif view.team == "Player" and not target.lowHpTriggered and before > view.maxHp * 0.25 and view.hp <= view.maxHp * 0.25 then
		target.lowHpTriggered = true
		addResolve(state, target, Limits.LowHpResolve)
	end
end

local function applyStatus(target: Actor, source: Actor, id: "Bleed" | "AntiRegen", turns: number)
	for i = #target.view.statuses, 1, -1 do
		local status = target.view.statuses[i]
		if status.id == id then
			turns = math.max(turns, status.turnsRemaining or 0)
			table.remove(target.view.statuses, i)
		end
	end
	if id == "Bleed" then target.bleedSourceId = source.view.id end
	table.insert(target.view.statuses, {
		id = id, label = if id == "Bleed" then "Bleeding" else "Anti-Regen", isRemovable = true, turnsRemaining = turns,
	})
end

local function canInterrupt(state: State, target: Actor): boolean
	local intent = state.intents[target.view.id] or (if target.view.id == state.enemyId then state.intent else nil)
	return intent ~= nil and intent.offensiveInterruptible
end

local function anyInterruptible(state: State): boolean
	for _, id in state.enemyIds do
		local enemy = state.actors[id]
		if enemy and enemy.view.hp > 0 and canInterrupt(state, enemy) then return true end
	end
	return false
end

local function cancelGrab(state: State, sourceId: string, offensive: boolean, targetId: string?)
	local id = targetId or state.enemyId
	local intent = assert(state.intents[id] or state.intent)
	state.intents[id] = nil
	if state.intent == intent then state.intent = nil end
	syncPrimaryEnemy(state)
	state.exposed = offensive
	raise(state, {
		turn = state.round, kind = if offensive then "Interrupt" else "UVCancel", actorId = sourceId,
		targetId = id, intentId = intent.id,
		message = if offensive then intent.label .. " breaks. " .. state.actors[id].view.displayName .. " is Exposed (-15 Mitigation)."
			else "UV Flash cancels Shadow Grab.",
	})
end

local function resolveHit(state: State, actor: Actor, target: Actor, move: Encounter.Move,
	challenge: Challenge?, exposurePp: number, whetstone: boolean, onFire: boolean): boolean
	local grade = if challenge then challenge.grade else nil
	local highRisk = move.qte == "HighRiskThreeCheck"
	if not chance(state, Math.hitPercent(dodge(target), actor.view.precisionPercent + (move.precisionPp or 0), highRisk or move.trait == "Basic")) then
		raise(state, {
			turn = state.round, kind = "Dodged", message = target.view.displayName .. " dodges.",
			actorId = actor.view.id, targetId = target.view.id, moveId = move.id, qteGrade = grade,
			vfxKey = move.vfxKey, clipKey = move.clipKey,
		})
		return false
	end

	local interrupted = canInterrupt(state, target) and (move.trait == "WindupInterrupt" or (highRisk and grade == 3))
	local timing = if highRisk then Heavy.timingByGrade[grade or 0]
		elseif grade == nil then 1 elseif grade == 1 then 1.10 else 0.90
	local shatter = highRisk and grade == 3
	if shatter then target.view.isDefending = false end

	local raw = Math.basicRaw(state.level, Math.scalingStat(move.tag, actor.physical, actor.special)) * move.multiplier
	local critical = chance(state, if onFire then 25 else 10)
	local damage = Math.damage({
		raw = raw, timing = timing, critical = critical, onFire = onFire, defense = target.defense, armor = target.view.armor,
		penetrationPp = if whetstone then 15 else 0, exposurePp = exposurePp,
		guarding = target.view.isDefending, act = state.act,
		roll = state.random(), critMultiplier = Math.critMultiplier(actor.focus),
	})
	applyDamage(state, actor, target, damage, move.id, grade, move.vfxKey, move.clipKey, critical)
	local effect = move.onHit
	if effect and target.view.hp > 0 and chance(state, effect.chance) then
		applyStatus(target, actor, effect.status, effect.turns)
	end
	if interrupted and state.outcome == "InProgress" then cancelGrab(state, actor.view.id, true, target.view.id) end
	return true
end

local function resolvePrimary(state: State, actor: Actor, target: Actor, move: Encounter.Move, challenge: Challenge?)
	local grade = if challenge then challenge.grade else nil
	local highRisk = move.qte == "HighRiskThreeCheck"
	local exposurePp = if state.exposed then Limits.ExposedMitigationPp else 0
	state.exposed = false

	local resolveDelta = 0
	if highRisk and grade ~= 3 then
		resolveDelta = addResolve(state, actor, Heavy.resolveOnPartialOrFailed)
	end
	if highRisk and grade == 0 then
		raise(state, {
			turn = state.round, kind = "FailedQTE_0of3", message = "0/3. Missed timing.",
			actorId = actor.view.id, targetId = target.view.id, moveId = move.id, qteGrade = 0, resolveDelta = resolveDelta,
		})
		return
	end

	local landed = false
	if move.targeting == "AllAllies" then
		for _, id in state.roster do
			local ally = state.actors[id]
			if ally.view.team == "Player" and ally.view.hp > 0 then
				local healed = math.min(ally.view.maxHp - ally.view.hp, math.floor(ally.view.maxHp * move.multiplier))
				ally.view.hp += healed
				raise(state, { turn = state.round, kind = "Action", actorId = actor.view.id, targetId = id,
					moveId = move.id, amount = healed, message = ally.view.displayName .. " recovers " .. healed .. " HP." })
			end
		end
		landed = true
	else
		local whetstone, onFire = actor.whetstone, actor.view.onFireTurnsRemaining > 0
		local targets = if move.targeting == "AllEnemies" then state.enemyIds else { target.view.id }
		for _, id in targets do
			local foe = state.actors[id]
			if foe.view.hp > 0 then
				landed = resolveHit(state, actor, foe, move, challenge, if foe == target then exposurePp else 0, whetstone, onFire) or landed
			end
		end
		if landed then actor.whetstone = false end
	end
	if move.trait == "Finisher" then stopFire(actor)
	elseif landed and highRisk and grade == 3 then resolveDelta = addResolve(state, actor, Heavy.resolveOnLandedFull)
	elseif landed and not highRisk then resolveDelta = addResolve(state, actor, if move.trait == "Basic" then 8 else 10) end
	if landed and resolveDelta ~= 0 then
		raise(state, { turn = state.round, kind = "Resolve", actorId = actor.view.id, moveId = move.id, qteGrade = grade,
			resolveDelta = resolveDelta, message = string.format("Resolve %+d.", resolveDelta) })
	end
	if state.outcome ~= "InProgress" or not landed or move.targeting == "AllAllies" then return end
	local manualPerfect = challenge ~= nil and challenge.mode == "Manual" and grade == #challenge.results
	local partner = state.actors[if actor.view.id == PLAYER then livingAllyId(state, PLAYER) or COMPANION else PLAYER]
	if manualPerfect and target.view.hp > 0 and not state.assistUsed and partner and partner.view.hp > 0 and not partner.stunned then
		state.assistUsed = true
		note(state, "Assist", partner.view.displayName .. " follows up at 25% strength.", partner.view.id)
		local assistRaw = Math.basicRaw(state.level, math.max(partner.physical, partner.special))
		applyDamage(state, partner, target, Math.damage({
			raw = assistRaw * Limits.ManualAssistStrength, defense = target.defense, armor = target.view.armor,
			guarding = target.view.isDefending, act = state.act, roll = state.random(),
		}), "Assist", nil)
	end
end

local function setIntent(state: State, targetId: string, grab: boolean)
	local landing = if grab then state.round + 1 else state.round
	state.intent = {
		id = state.id .. ":" .. tostring(landing), actorId = SABBATH, moveId = if grab then "ShadowGrab" else "LighterStrike",
		label = if grab then "Shadow Grab" else "Lighter Strike", targetId = targetId, landingTurn = landing,
		telegraphKind = if grab then "Heavy" else "Attack", estimatedPower = (8 + 0.72 * state.level) * (if grab then Limits.ShadowGrabMultiplier else 1),
		targeting = "Single", stage = if grab then "Windup" else "Scheduled", offensiveInterruptible = grab, uvCancelable = grab,
	}
end

local function landEnemyAttack(state: State, enemy: Actor, target: Actor, intent: Combat.SandboxIntent,
	status: ("Bleed" | "Stun")?, vfxKey: Combat.BattleVfxKey?, defenseGrade: Combat.DefenseGrade?)
	if target.view.hp == 0 or enemy.view.hp == 0 then
		note(state, "Action", intent.label .. " loses its target.", enemy.view.id)
		return
	end
	if defenseGrade == "Dodge" then
		raise(state, {
			turn = state.round, kind = "Dodged", actorId = enemy.view.id, targetId = target.view.id, moveId = intent.moveId,
			vfxKey = vfxKey, defenseGrade = "Dodge", message = "Perfect dodge! " .. intent.label .. " misses.",
		})
		local gain = addResolve(state, target, DODGE_RESOLVE)
		if gain > 0 then
			raise(state, {
				turn = state.round, kind = "Resolve", actorId = target.view.id, resolveDelta = gain,
				message = string.format("Resolve %+d.", gain),
			})
		end
		return
	end
	local damage = Math.damage({
		raw = intent.estimatedPower, defense = target.defense, armor = target.view.armor,
		guarding = target.view.isDefending, act = state.act, stageMatch = state.stage == "Night", roll = state.random(),
	})
	if defenseGrade == "Block" then damage = math.max(1, math.floor(damage * BLOCK_DAMAGE_FRACTION)) end
	applyDamage(state, enemy, target, damage, intent.moveId, nil, vfxKey, nil, nil, defenseGrade)
	-- A Block also stops the hit's status.
	if status and defenseGrade ~= "Block" and target.view.hp > 0 and not target.view.isDefending
		and chance(state, Math.statusChance(100, Math.focusResist(target.focus))) then
		if status == "Stun" then
			target.stunned = true
		else
			applyStatus(target, enemy, "Bleed", 2)
		end
		note(state, "Status", target.view.displayName .. (if status == "Stun" then " is Stunned." else " is Bleeding."), target.view.id)
	end
end

-- Pauses the attack on a server-side defence ring when the player is the
-- target and plays Manual QTEs. Returns true while the battle waits on it.
local function beginDefense(state: State, enemy: Actor, target: Actor, intent: Combat.SandboxIntent,
	status: ("Bleed" | "Stun")?, vfxKey: Combat.BattleVfxKey?): boolean
	if state.mode ~= "Manual" or target.view.id ~= PLAYER then return false end
	local scale = math.clamp(state.defenseWindowScale or 1, 0.25, 2)
	local rules = state.enemyRules
	local count = if rules and rules.bossHeavyChecks and enemy.view.enemyTier == "Boss" and intent.telegraphKind == "Heavy"
		then math.clamp(math.floor(rules.bossHeavyChecks), 1, 5) else 1
	local now = state.clock()
	local halfBlock = (DEFEND_BLOCK_WINDOW_SECONDS + math.clamp(target.focus, 0, 150) / 1000) * scale / 2
	local halfDodge = DEFEND_DODGE_WINDOW_SECONDS * scale / 2
	local blockOnly = intent.blockOnly == true
	local rings: { Combat.ManualQteCheck } = {}
	local dodges: { { opens: number, closes: number } } = {}
	local startsAt = now + DEFEND_TELEGRAPH_SECONDS
	for index = 1, count do
		local overlapAt = startsAt + DEFEND_APPROACH_SECONDS
		rings[index] = {
			index = index, approachStartsAtServerTime = startsAt, overlapAtServerTime = overlapAt,
			opensAtServerTime = overlapAt - halfBlock, closesAtServerTime = overlapAt + halfBlock,
		}
		dodges[index] = { opens = overlapAt - halfDodge, closes = overlapAt + halfDodge }
		startsAt = overlapAt + halfBlock + DEFEND_RING_GAP_SECONDS
	end
	state.defense = {
		id = state.id .. ":defend:" .. intent.id .. ":" .. tostring(state.revision),
		enemyId = enemy.view.id, targetId = target.view.id, intent = intent, status = status, vfxKey = vfxKey,
		telegraphAt = now, blockOnly = blockOnly, rings = rings, dodges = dodges,
		results = table.create(count, "Pending" :: Combat.QteCheckResult), grades = {}, nextIndex = 1,
	}
	raise(state, {
		turn = state.round, kind = "Telegraph", actorId = enemy.view.id, targetId = target.view.id, moveId = intent.moveId,
		intentId = intent.id, vfxKey = vfxKey,
		message = enemy.view.displayName .. " readies " .. intent.label
			.. (if count > 1 then string.format("! %d checks", count) else "")
			.. (if blockOnly then "! It can't be dodged. Block!" else "! Block or dodge!"),
	})
	return true
end

-- Returns true when the attack waits on the player's defence ring.
local function enemyTurn(state: State, enemyId: string): boolean
	local intent = state.intents[enemyId] or (if enemyId == state.enemyId then state.intent else nil)
	if not intent or intent.landingTurn ~= state.round then return false end
	local enemy = state.actors[enemyId]
	if not enemy or enemy.view.hp == 0 then return false end
	local target = state.actors[intent.targetId]
	local grab = intent.moveId == "ShadowGrab"
	local flag = if state.actOpponents then state.actOpponents[enemyId] else state.actOpponent
	local vfxKey = if flag and intent.moveId == "FlagJab" then flag.jabVfxKey else nil
	local status: ("Bleed" | "Stun")? = if grab then "Stun" elseif flag and intent.moveId == "FlagHeavy" then flag.heavyStatus else nil
	state.intents[enemyId] = nil
	if state.intent == intent then state.intent = nil end
	syncPrimaryEnemy(state)
	if target.view.hp == 0 then
		note(state, "Action", intent.label .. " loses its target.", enemyId)
		return false
	end
	if not chance(state, 100 - dodge(target)) then
		raise(state, {
			turn = state.round, kind = "Dodged", actorId = enemyId, targetId = target.view.id,
			moveId = intent.moveId, vfxKey = vfxKey, message = target.view.displayName .. " dodges " .. intent.label .. ".",
		})
		return false
	end
	if beginDefense(state, enemy, target, intent, status, vfxKey) then return true end
	landEnemyAttack(state, enemy, target, intent, status, vfxKey, nil)
	return false
end

local function startRound(state: State)
	state.queue = {}
	state.queueIndex = 0
	state.assistUsed = false
	local target = livingAllyId(state) or PLAYER
	local beat = step(state)
	local opponents = state.actOpponents
	if opponents then
		for index, id in state.enemyIds do
			local enemy = state.actors[id]
			local flag = opponents[id]
			if not enemy or enemy.view.hp == 0 or not flag then
				state.intents[id] = nil
				continue
			end
			local flagBeat = (state.round - (state.waveStartsOn or 1) + (index - 1)) % 4
			if flagBeat == 2 and state.intents[id] then
				state.intents[id].stage = "Landing"
				state.intents[id].offensiveInterruptible = false
			else
				local windup = flagBeat == 1
				local landing = state.round + (if windup then 1 else 0)
				local rules = state.enemyRules
				local blockOnly = (windup and flag.heavyBlockOnly == true)
					or (rules ~= nil and (if windup then rules.blockOnlyHeavies == true
						else chance(state, 100 * (rules.blockOnlyJabChance or 0))))
				state.intents[id] = {
					id = state.id .. ":" .. id .. ":" .. tostring(landing), actorId = flag.id,
					moveId = if windup then "FlagHeavy" else "FlagJab",
					label = if windup then flag.heavyLabel else flag.jabLabel, targetId = target, landingTurn = landing,
					telegraphKind = if windup then "Heavy" else "Attack",
					estimatedPower = if windup then (flag.heavyPower or 15) else (flag.jabPower or 8),
					targeting = "Single", stage = if windup then "Windup" else "Scheduled",
					offensiveInterruptible = windup and not (rules and rules.uninterruptibleHeavies),
					uvCancelable = false,
					blockOnly = if blockOnly then true else nil,
				}
			end
		end
		syncPrimaryEnemy(state)
	elseif beat == "LighterStrike" then
		setIntent(state, target, false)
	elseif beat == "ShadowGrabWindup" then
		setIntent(state, target, true)
		note(state, "Action", "Black Sabbath winds up Shadow Grab.", SABBATH)
	elseif beat == "ShadowGrabLanding" and state.intent then
		state.intent.stage = "Landing"
		state.intent.uvCancelable = false
		state.intent.offensiveInterruptible = false
	elseif beat == "FadeIntoShadow" then
		note(state, "Status", "Black Sabbath fades (+20 Dodge).", SABBATH)
	end
	if not opponents then
		state.actors[SABBATH].baseDodge = if beat == "FadeIntoShadow" then Limits.FadeDodgePp else 0
	end

	for _, id in state.roster do
		local view = state.actors[id].view
		if view.hp > 0 then
			table.insert(state.queue, { actorId = id, speed = Math.effectiveSpeed(view.speed, view.onFireTurnsRemaining > 0) })
		end
	end
	table.sort(state.queue, function(a, b) return Math.turnComesFirst(a, b, state.round, state.tieOrder) end)
end

local function expireAntiRegen(actor: Actor)
	for i = #actor.view.statuses, 1, -1 do
		local status = actor.view.statuses[i]
		if status.id == "AntiRegen" then
			local remaining = (status.turnsRemaining or 1) - 1
			if remaining <= 0 then table.remove(actor.view.statuses, i) else status.turnsRemaining = remaining end
		end
	end
end

function finishTurn(actor: Actor)
	local view = actor.view
	expireAntiRegen(actor)
	view.primaryAvailable = false
	view.secondaryAvailable = false
	view.bonusPrimaryAvailable = false
	actor.whetstone = false
	if view.onFireTurnsRemaining > 0 and not actor.fireStartedAfterPrimary then
		view.onFireTurnsRemaining -= 1
		if view.onFireTurnsRemaining == 0 then stopFire(actor) end
	end
end

local COMPANION_STRIKE: CompanionSkill = { id = "CompanionStrike", label = "Strike", target = "Single", power = 1 }
local COMPANION_CRIT_PERCENT = 10

local function livingTeam(state: State, team: "Player" | "Enemy"): { Actor }
	local list: { Actor } = {}
	for _, id in state.roster do
		local actor = state.actors[id]
		if actor and actor.view.team == team and actor.view.hp > 0 then table.insert(list, actor) end
	end
	return list
end

local function hpRatio(actor: Actor): number
	return actor.view.hp / math.max(1, actor.view.maxHp)
end

-- Lowest (or highest) current HP; ties keep roster order.
local function pickByHp(list: { Actor }, lowest: boolean, ratio: boolean?): Actor?
	local best: Actor? = nil
	local bestValue = 0
	for _, actor in list do
		local value = if ratio then hpRatio(actor) else actor.view.hp
		if not best or (if lowest then value < bestValue else value > bestValue) then
			best, bestValue = actor, value
		end
	end
	return best
end

local function skillReady(actor: Actor, skill: CompanionSkill): boolean
	return (actor.readyTurnByMove[skill.id] or 0) <= actor.naturalTurns
end

export type CompanionPlan = { skill: CompanionSkill, targetIds: { string } }

-- What the companion does this turn. Heals go to the most hurt ally once one
-- drops under half HP (three quarters on Support). Area skills fire when two or
-- more foes stand. Single hits pick the lowest-HP foe on Aggressive (finish
-- someone off) and the highest-HP foe otherwise (wear the big one down).
function Battle.planCompanionTurn(state: State, actor: Actor): CompanionPlan?
	local foes = livingTeam(state, "Enemy")
	if #foes == 0 then return nil end
	local allies = livingTeam(state, "Player")
	local ready: { CompanionSkill } = {}
	for _, skill in actor.skills or {} do
		if skillReady(actor, skill) then table.insert(ready, skill) end
	end
	local healLine = if state.tactic == "Support" then 0.75 else 0.5
	for _, skill in ready do
		if not skill.heal then continue end
		local hurt = if skill.target == "Self" then actor else pickByHp(allies, true, true)
		if hurt and hpRatio(hurt) < healLine then return { skill = skill, targetIds = { hurt.view.id } } end
	end
	local best: CompanionSkill? = nil
	if #foes >= 2 then
		for _, skill in ready do
			if skill.target == "AllFoes" and skill.power > 0 and (not best or skill.power > best.power) then best = skill end
		end
	end
	if best then
		local ids: { string } = {}
		for _, foe in foes do table.insert(ids, foe.view.id) end
		return { skill = best, targetIds = ids }
	end
	for _, skill in ready do
		if skill.target == "Single" and skill.power > 0 and (not best or skill.power > best.power) then best = skill end
	end
	local target = assert(pickByHp(foes, state.tactic == "Aggressive"))
	return { skill = best or COMPANION_STRIKE, targetIds = { target.view.id } }
end

local function companionTurn(state: State, actor: Actor)
	local plan = Battle.planCompanionTurn(state, actor)
	if not plan then return end
	local skill = plan.skill
	local view = actor.view
	if skill.cooldown then actor.readyTurnByMove[skill.id] = actor.naturalTurns + skill.cooldown + 1 end
	raise(state, {
		turn = state.round, kind = "Action", actorId = view.id, targetId = if #plan.targetIds == 1 then plan.targetIds[1] else nil,
		moveId = skill.id, clipKey = if skill.id == COMPANION_STRIKE.id then "basic" else "skill",
		message = view.displayName .. " uses " .. skill.label .. ".",
	})
	if skill.heal then
		local target = state.actors[plan.targetIds[1]]
		local gain = math.min(target.view.maxHp - target.view.hp, math.floor(target.view.maxHp * skill.heal))
		target.view.hp += gain
		note(state, "Status", string.format("%s recovers %d HP.", target.view.displayName, gain), target.view.id)
		return
	end
	local raw = Math.basicRaw(state.level, math.max(actor.physical, actor.special)) * skill.power
	for _, id in plan.targetIds do
		local target = state.actors[id]
		if not target or target.view.hp == 0 or state.outcome ~= "InProgress" then continue end
		local critical = chance(state, COMPANION_CRIT_PERCENT)
		local damage = if skill.trueDamage
			then Math.damage({ raw = raw, critical = critical, critMultiplier = Math.critMultiplier(actor.focus), defense = 0, armor = 0, act = state.act, roll = state.random() })
			else Math.damage({
				raw = raw, critical = critical, critMultiplier = Math.critMultiplier(actor.focus), defense = target.defense,
				armor = target.view.armor, guarding = target.view.isDefending, act = state.act, roll = state.random(),
			})
		applyDamage(state, actor, target, damage, skill.id, nil, nil, if skill.id == COMPANION_STRIKE.id then "basic" else "skill", critical)
		if skill.drain and view.hp > 0 then
			view.hp = math.min(view.maxHp, view.hp + math.floor(damage * skill.drain))
		end
		local intent = state.intents[id] or (if id == state.enemyId then state.intent else nil)
		if skill.freezeTurns and target.view.hp > 0 and intent then
			state.intents[id] = nil
			if state.intent == intent then state.intent = nil end
			syncPrimaryEnemy(state)
			note(state, "Status", target.view.displayName .. " is frozen and loses " .. intent.label .. ".", id)
		end
	end
	if state.outcome == "InProgress" then addResolve(state, actor, 8) end
end

local function nextTurn(state: State)
	state.active = nil
	while state.outcome == "InProgress" do
		state.queueIndex += 1
		local entry = state.queue[state.queueIndex]
		if not entry then
			state.round += 1
			startRound(state)
			continue
		end
		local actor = state.actors[entry.actorId]
		local view = actor.view
		if view.hp == 0 then continue end
		actor.naturalTurns += 1
		for i = #view.statuses, 1, -1 do
			local status = view.statuses[i]
			if status.id ~= "Bleed" then continue end
			local remaining = (status.turnsRemaining or 1) - 1
			if remaining == 0 then table.remove(view.statuses, i) else status.turnsRemaining = remaining end
			if status.id == "Bleed" and actor.bleedSourceId then
				local source = state.actors[actor.bleedSourceId] or state.actors[state.enemyId]
				applyDamage(state, source, actor, 2, "Bleed", nil)
				if view.hp == 0 then break end
			end
		end
		if view.hp == 0 then continue end
		if view.team == "Enemy" then
			expireAntiRegen(actor)
			if enemyTurn(state, view.id) then return end
			continue
		end

		state.active = view.id
		view.isDefending = false
		view.resolveGainedThisTurn = 0
		view.primaryAvailable = not actor.stunned
		view.secondaryAvailable = true
		view.bonusPrimaryAvailable = false
		actor.smoke = false
		actor.whetstone = false
		actor.fireStartedAfterPrimary = false
		if state.round > 1 then view.stamina = math.min(view.maxStamina, view.stamina + 1) end
		if actor.stunned then note(state, "Status", view.displayName .. " loses the Primary to Stun.", view.id) end
		if actor.auto then
			if not actor.stunned then companionTurn(state, actor) end
			actor.stunned = false
			state.active = nil
			finishTurn(actor)
			continue
		end
		actor.stunned = false
		return
	end
end

local function endTurn(state: State, actor: Actor)
	finishTurn(actor)
	nextTurn(state)
end

local function canAct(state: State, actor: Actor?): Combat.ActionLegality
	if state.qte then return blocked("Finish the active QTE.") end
	if state.defense then return blocked("Defend against the incoming attack first.") end
	return when(state.outcome == "InProgress" and actor ~= nil and state.active == actor.view.id, "Wait for this fighter's turn.")
end

local function secondaryLegality(state: State, actor: Actor?): Combat.ActionLegality
	local legality = canAct(state, actor)
	if not legality.canUse then return legality end
	return when(assert(actor).view.secondaryAvailable, "Secondary already spent.")
end

local function availablePrimarySlot(actor: Actor): Combat.PrimarySlot?
	local view = actor.view
	if view.primaryAvailable then return "Primary" end
	return if view.bonusPrimaryAvailable then "BonusPrimary" else nil
end

local function endTurnLegality(state: State, actor: Actor?): Combat.ActionLegality
	local legality = canAct(state, actor)
	if not legality.canUse then return legality end
	return when(availablePrimarySlot(assert(actor)) == nil, "A Primary is still available.")
end

local function completePrimary(state: State, actor: Actor)
	if state.outcome == "InProgress" and availablePrimarySlot(actor) == nil then
		endTurn(state, actor)
	end
end

local function primaryLegality(state: State, actor: Actor, move: Encounter.Move, slot: Combat.PrimarySlot): Combat.ActionLegality
	local legality = canAct(state, actor)
	if not legality.canUse then return legality end
	local view = actor.view
	if availablePrimarySlot(actor) ~= slot then
		return blocked(if slot == "BonusPrimary" then "No Bonus Primary available." else "Primary is unavailable.")
	end
	if view.stamina < move.cost then return blocked("Not enough Stamina.") end
	local wait = (actor.readyTurnByMove[move.id] or 0) - actor.naturalTurns
	if wait > 0 then return blocked(string.format("Ready in %d turn%s.", wait, if wait == 1 then "" else "s")) end
	if move.trait == "Finisher" and not view.finisherReady then return blocked("Finisher requires On Fire.") end
	if move.id == "HamonInterrupt" and not anyInterruptible(state) then return blocked("No interruptible windup.") end
	return ALLOWED
end

local function targetOdds(state: State, actor: Actor, move: Encounter.Move, target: Actor): Combat.TargetOdds
	local view = target.view
	local defensive = move.trait == "Guard" or move.targeting == "AllAllies"
	local valid = view.hp > 0 and (if move.targeting == "AllAllies" then view.team == "Player"
		elseif defensive then view.id == actor.view.id else view.team == "Enemy")
	local precision = actor.view.precisionPercent + (move.precisionPp or 0)
	local targetDodge = dodge(target)
	local hit = if defensive then 100 else Math.hitPercent(targetDodge, precision, move.qte == "HighRiskThreeCheck" or move.trait == "Basic")
	local damageMin, damageMax
	if not defensive and move.multiplier then
		local timing = if move.qte == "HighRiskThreeCheck" then 1 elseif move.qte == "Standard" then 1.10 else 1
		damageMin, damageMax = Math.damageRange({
			raw = Math.basicRaw(state.level, Math.scalingStat(move.tag, actor.physical, actor.special)) * move.multiplier,
			timing = timing, onFire = actor.view.onFireTurnsRemaining > 0, defense = target.defense, armor = view.armor,
			penetrationPp = if actor.whetstone then 15 else 0, exposurePp = if state.exposed then Limits.ExposedMitigationPp else 0,
			guarding = view.isDefending, act = state.act,
		})
	end
	return {
		targetId = view.id, legality = when(valid, "Pick a living target for this move."),
		damageMin = damageMin, damageMax = damageMax,
		effectiveDodgePercent = if defensive then 0 else Math.dodgePercent(targetDodge, precision),
		hitIfExecutedPercent = hit,
		interruptIfExecutedPercent = if canInterrupt(state, target) and (move.trait == "WindupInterrupt" or move.qte == "HighRiskThreeCheck") then hit else nil,
	}
end

local function qteMode(state: State, move: Encounter.Move): Combat.QteMode?
	if move.qte == "None" then return nil end
	if state.mode == "Manual" then return "Manual" end
	return if move.qte == "HighRiskThreeCheck" then "UntimedCue" else "AutoGood"
end

local function movesFor(state: State, actor: Actor): { Encounter.Move }
	if state.playerMoves then
		return if actor.view.id == PLAYER then state.playerMoves else MoveCatalog.Universal
	end
	return Encounter.Moves
end

local function viewOptions(state: State, actor: Actor?): { Combat.PrimaryOption }
	local options: { Combat.PrimaryOption } = {}
	if actor then
		local slot = availablePrimarySlot(actor) or "Primary"
		for _, move in movesFor(state, actor) do
			local targets: { Combat.TargetOdds } = {}
			if move.trait == "Guard" then
				table.insert(targets, targetOdds(state, actor, move, actor))
			else
				for _, id in (if move.targeting == "AllAllies" then state.roster else state.enemyIds) do
					local odds = targetOdds(state, actor, move, state.actors[id])
					if odds.legality.canUse then table.insert(targets, odds) end
				end
				if #targets == 0 then
					table.insert(targets, targetOdds(state, actor, move, state.actors[state.enemyId]))
				end
			end
			table.insert(options, {
				moveId = move.id, label = move.label, scalingTag = move.tag, staminaCost = move.cost, slot = slot,
				isBasic = move.trait == "Basic", targeting = move.targeting,
				legality = primaryLegality(state, actor, move, slot), targets = targets,
				qte = move.qte, effectiveQteMode = qteMode(state, move),
			})
		end
	end
	return options
end

local function beltPreview(state: State, actor: Actor?, target: Actor, item: Encounter.Item): Combat.BeltPreview
	local view = target.view
	local preview: Combat.BeltPreview = { targetId = view.id, summary = item.label, legality = secondaryLegality(state, actor) }
	local function unavailable(reason: string)
		if preview.legality.canUse then preview.legality = blocked(reason) end
	end

	if state.charges == 0 then unavailable("No belt charges remain.") end
	if state.stock[item.id] == 0 then unavailable("No stock remains.") end
	if view.hp == 0 then unavailable("Target is defeated.") end

	local removable: { Combat.StatusId } = {}
	for _, status in view.statuses do
		if status.isRemovable and (item.id ~= "CapreseSalad" or #removable == 0) then
			table.insert(removable, status.id)
		end
	end
	if item.healFraction then
		if state.heals == 0 then unavailable("Party heal limit reached.") end
		if item.id == "MedKit" and state.medKit then unavailable("The Med-Kit limit was reached.") end
		if item.id == "MineralWater" and (actor == nil or actor.view.id ~= view.id) then unavailable("Mineral Water targets the acting fighter.") end
		local gain = math.min(view.maxHp - view.hp, math.floor(view.maxHp * item.healFraction))
		preview.hpGain = gain
		preview.summary = string.format("+%d HP", gain)
		if item.id == "CapreseSalad" and #removable > 0 then
			preview.removes = removable
			preview.summary ..= " and cleanse 1 status"
		elseif gain == 0 then unavailable("Target is already at full HP.") end
	elseif item.id == "CoffeeGum" then
		local gain = math.min(2, view.maxStamina - view.stamina)
		preview.staminaGain = gain
		preview.summary = string.format("+%d Stamina", gain)
		if gain == 0 then unavailable("Target is already at full Stamina.") end
	elseif item.id == "PassioneEspresso" then
		local gain = if view.onFireTurnsRemaining > 0 then 0
			else math.min(15, Limits.ResolveGainPerTurn - view.resolveGainedThisTurn, Limits.MaxResolve - view.resolve)
		preview.resolveGain = gain
		preview.summary = string.format("+%d Resolve%s", gain, if view.resolve + gain == Limits.MaxResolve and gain > 0 then ", On Fire" else "")
		if gain == 0 then unavailable("Target cannot gain Resolve right now.") end
	elseif item.id == "SmokePellet" then
		local gain = math.min(20, 50 - dodge(target))
		if target.smoke then gain = 0 end
		preview.dodgeGainPp = gain
		preview.summary = string.format("+%d Dodge", gain)
		if preview.dodgeGainPp == 0 then unavailable("Dodge is already boosted.") end
	elseif item.id == "UVFlash" then
		local intent = state.intent
		preview.summary = "Guaranteed Shadow Cancel Only"
		if intent and intent.uvCancelable then preview.cancelsIntentId = intent.id else unavailable("No eligible Shadow Grab windup.") end
	elseif item.id == "SmellingSalts" then
		preview.removes = removable
		preview.summary = string.format("Cleanse %d statuses", #removable)
		if #removable == 0 then unavailable("No removable statuses.") end
	elseif item.id == "SpikedWhetstone" then
		preview.summary = "+15 Defense Penetration on the next landed Primary this turn"
		if actor == nil or actor ~= target or not (view.primaryAvailable or view.bonusPrimaryAvailable) then
			unavailable("Requires the acting fighter's remaining Primary.")
		end
	end
	return preview
end

local function itemTargets(state: State, item: Encounter.Item, actor: Actor?): { Combat.BeltPreview }
	local targets: { Combat.BeltPreview } = {}
	if item.id == "UVFlash" then
		table.insert(targets, beltPreview(state, actor, state.actors[state.enemyId], item))
	else
		for _, id in { PLAYER, COMPANION, COMPANION_TWO } do
			local target = state.actors[id]
			if target then table.insert(targets, beltPreview(state, actor, target, item)) end
		end
	end
	return targets
end

local function beltView(state: State, actor: Actor?): Combat.PartyBelt
	local items: { Combat.BeltItemView } = {}
	for _, item in Encounter.Items do
		if state.actOpponent and state.stock[item.id] == nil then continue end
		local targets = itemTargets(state, item, actor)
		local legality = targets[1].legality
		for _, target in targets do
			if target.legality.canUse then legality = ALLOWED end
		end
		table.insert(items, { itemId = item.id, label = item.label, stock = state.stock[item.id], targets = targets, legality = legality })
	end
	return { beltChargesRemaining = state.charges, directHealsRemaining = state.heals, medKitUsed = state.medKit, items = items }
end

local function redirectView(state: State, actor: Actor?): Combat.RedirectView?
	local intent = state.intent
	if not intent or intent.moveId ~= "ShadowGrab" then return nil end
	local legality = secondaryLegality(state, actor)
	local partner = state.actors[livingAllyId(state, PLAYER) or COMPANION]
	if not partner then return nil end
	local companion = partner.view
	if legality.canUse then
		legality = when(state.redirects > 0 and companion.hp > 0, "Companion redirect is unavailable.")
	end
	local targets: { Combat.RedirectTarget } = {}
	for _, id in { PLAYER, COMPANION, COMPANION_TWO } do
		local ally = state.actors[id]
		if not ally then continue end
		local recipient = ally.view
		table.insert(targets, {
			recipientId = id, recipientIsDefending = recipient.isDefending,
			legality = if not legality.canUse then legality else when(id ~= intent.targetId and recipient.hp > 0, "Choose a different living recipient."),
		})
	end
	return { intentId = intent.id, originalTargetId = intent.targetId, usesRemaining = state.redirects, legality = legality, targets = targets }
end

local function defenseView(defense: Defense): Combat.QtePrompt
	local intent = defense.intent
	local checks: { Combat.ManualQteCheck } = {}
	local windows: { Combat.DodgeWindow } = {}
	for index, ring in defense.rings do
		checks[index] = table.clone(ring)
		windows[index] = { opensAtServerTime = defense.dodges[index].opens, closesAtServerTime = defense.dodges[index].closes }
	end
	local current = math.min(defense.nextIndex, #defense.rings)
	return {
		id = defense.id, mode = "Manual", kind = if #checks > 1 then "HighRiskThreeCheck" else "Standard", checks = checks,
		checkResults = table.clone(defense.results), nextCheckIndex = if defense.nextIndex <= #defense.rings then defense.nextIndex else nil,
		defense = {
			attackerId = defense.enemyId, targetId = defense.targetId, intentId = intent.id, label = intent.label,
			telegraphKind = intent.telegraphKind, telegraphAtServerTime = defense.telegraphAt,
			dodgeOpensAtServerTime = defense.dodges[current].opens, dodgeClosesAtServerTime = defense.dodges[current].closes,
			dodgeWindows = windows, blockOnly = defense.blockOnly, blockDamageFraction = BLOCK_DAMAGE_FRACTION,
		},
	}
end

local function promptView(state: State): Combat.QtePrompt?
	if state.defense then return defenseView(state.defense) end
	local challenge = state.qte
	if not challenge then return nil end
	if challenge.mode == "Manual" then
		local manualChecks: { Combat.ManualQteCheck } = {}
		for index, ring in challenge.rings do
			manualChecks[index] = table.clone(ring)
		end
		return { id = challenge.id, mode = "Manual", kind = challenge.kind, checks = manualChecks, checkResults = table.clone(challenge.results), nextCheckIndex = challenge.nextIndex }
	end
	local checks: { Combat.UntimedQteCheck } = {}
	for index, cue in challenge.cues do
		checks[index] = { index = index, prompt = "Press " .. string.upper(cue), choices = table.clone(Encounter.Choices) }
	end
	return { id = challenge.id, mode = "UntimedCue", kind = "HighRiskThreeCheck", checks = checks, checkResults = table.clone(challenge.results), nextCheckIndex = challenge.nextIndex }
end

function Battle.hudSnapshot(state: State): Combat.BattleHudSnapshot
	local actors: { Combat.SandboxActorState } = {}
	for _, id in state.roster do
		local actor = state.actors[id]
		local view = table.clone(actor.view)
		view.statuses = {}
		for index, status in actor.view.statuses do view.statuses[index] = table.clone(status) end
		view.dodgePercent = dodge(actor)
		if actor.stunned then table.insert(view.statuses, { id = "Stun" :: "Stun", label = "Stun", isRemovable = false, turnsRemaining = 1 }) end
		if id == SABBATH and actor.baseDodge > 0 then
			table.insert(view.statuses, { id = "Fade" :: "Fade", label = "Fade", isRemovable = false, turnsRemaining = 1 })
		end
		if id == state.enemyId and state.exposed then table.insert(view.statuses, { id = "Exposed" :: "Exposed", label = "Exposed", isRemovable = false }) end
		table.insert(actors, view)
	end

	local active = if state.active then state.actors[state.active] else nil
	local partner = state.actors[livingAllyId(state, PLAYER) or COMPANION]
	local companion = if partner then partner.view else nil
	local exposureOwner: string? = nil
	if active and (active.view.primaryAvailable or active.view.bonusPrimaryAvailable or state.qte ~= nil) then
		exposureOwner = active.view.id
	elseif state.exposed then
		for i = state.queueIndex + 1, #state.queue do
			local actor = state.actors[state.queue[i].actorId]
			if actor.view.team == "Player" and actor.view.hp > 0 and not actor.stunned then
				exposureOwner = actor.view.id
				break
			end
		end
	end
	local enemyIntents: { Combat.SandboxIntent } = {}
	if state.actOpponents then
		for _, id in state.enemyIds do
			local intent = state.intents[id]
			if intent then table.insert(enemyIntents, table.clone(intent)) end
		end
	elseif state.intent then
		table.insert(enemyIntents, table.clone(state.intent))
	end
	return {
		battleId = state.id, revision = state.revision, turn = state.round, playerActorId = PLAYER,
		activeActorId = state.active, actors = actors, turnOrder = table.clone(state.queue),
		enemyIntents = enemyIntents, primaryOptions = viewOptions(state, active),
		endTurnLegality = endTurnLegality(state, active), belt = beltView(state, active),
		companion = if companion then {
			actorId = companion.id, tacticMode = state.tactic,
			tacticLegality = if companion.hp > 0 then secondaryLegality(state, active) else blocked("Companion is defeated."),
			assistAvailableThisRound = companion.hp > 0 and not state.assistUsed, redirect = redirectView(state, active),
		} else nil,
		exposure = if state.exposed then { targetId = state.enemyId, mitigationPenaltyPp = Limits.ExposedMitigationPp, exposedFollowUpActorId = exposureOwner } else nil,
		qteMode = state.mode, qtePrompt = promptView(state), log = table.clone(state.log),
	}
end

function Battle.snapshot(state: State): Combat.SandboxSnapshot
	local snapshot = Battle.hudSnapshot(state) :: Combat.SandboxSnapshot
	snapshot.stageTag = state.stage
	snapshot.blackSabbathStep = step(state)
	snapshot.outcome = state.outcome
	return snapshot
end

local function newActor(id: string, name: string, level: number, act: number): Actor
	local companion = id == COMPANION or id == COMPANION_TWO
	local enemy = id ~= PLAYER and not companion
	local hp = if enemy then math.floor((44 + 6 * level) * 1.65) else Math.playerHp(level, if companion then 0 else level)
	local focus = if companion then 30 else 0
	local offense = 2 * level + 4 * act
	local stat = if companion then math.floor(offense * 0.55) else offense
	local staminaStat = if companion then 20 else 40
	local sprite: "BlackSabbathIdle" | "CompanionIdle" | "PlayerIdle" = if enemy then "BlackSabbathIdle" elseif companion then "CompanionIdle" else "PlayerIdle"
	return {
		view = {
			id = id, displayName = name, hp = hp, maxHp = hp, team = if enemy then "Enemy" else "Player",
			stamina = if enemy then 0 else 3 + math.floor(staminaStat / 40),
			maxStamina = if enemy then 0 else 5 + math.floor(staminaStat / 20),
			armor = 0, speed = if enemy then 8 elseif companion then 10 else 12, power = stat,
			isDefending = false, spriteKey = sprite, primaryAvailable = false, secondaryAvailable = false,
			bonusPrimaryAvailable = false, resolve = 0, resolveGainedThisTurn = 0, onFireTurnsRemaining = 0,
			finisherReady = false, dodgePercent = 0, precisionPercent = Math.focusPrecision(focus), statuses = {},
		},
		physical = stat, special = stat, defense = if enemy then 50 + 10 * (act - 1) elseif act == 1 then 14 else 50,
		focus = focus, baseDodge = 0, smoke = false, whetstone = false, stunned = false,
		fireStartedAfterPrimary = false, lowHpTriggered = false,
		naturalTurns = 0, readyTurnByMove = {},
	}
end

function Battle.new(id: string, request: Remote.StartSandboxRequest, random: () -> number, clock: () -> number): State
	local level = request.level
	local act = math.ceil(level / 10)
	local stock: { [Combat.BeltItemId]: number } = {}
	for _, item in Encounter.Items do stock[item.id] = item.stock end
	local state: State = {
		id = id, level = level, act = act, stage = request.stageTag, mode = request.qteMode, revision = 1, round = 1,
		enemyId = SABBATH, enemyIds = { SABBATH }, intents = {},
		actors = {
			[PLAYER] = newActor(PLAYER, "You", level, act), [COMPANION] = newActor(COMPANION, "Companion", level, act),
			[SABBATH] = newActor(SABBATH, "Black Sabbath", level, act),
		},
		roster = { PLAYER, COMPANION, SABBATH }, tieOrder = { [PLAYER] = 1, [COMPANION] = 2, [SABBATH] = 3 },
		queue = {}, queueIndex = 0, outcome = "InProgress", log = {}, exposed = false,
		random = random, clock = clock, charges = Limits.PartyBeltCharges, heals = Limits.DirectHealsPerFight,
		medKit = false, stock = stock, tactic = "Aggressive", redirects = Limits.CompanionRedirectsPerFight, assistUsed = false,
	}
	if state.stage == "Night" then note(state, "Action", "Night falls. Black Sabbath rises from the shadows.", SABBATH) end
	startRound(state)
	nextTurn(state)
	return state
end

export type ActSetup = {
	playerMoves: { Encounter.Move }?,
	standSpriteKey: Assets.AssetKey?,
	act: number?,
	stageTag: ("Night" | "Neutral")?,
	level: number,
	opponent: ActOpponent,
	-- Optional multi-enemy wave 1 group. When provided, overrides `opponent`.
	opponents: { ActOpponent }?,
	stock: { [Combat.BeltItemId]: number },
	physicalBonus: number,
	focus: number,
	companion: ActCompanion?,
	companions: { ActCompanion }?,
	-- Stat point bonuses (CharacterStats.bonus). Nil adds nothing.
	bonus: { power: number, maxHp: number, defense: number, speed: number }?,
	-- Torment / Raid rules for the enemy side, and the defence ring scale.
	enemyRules: EnemyRules?,
	defenseWindowScale: number?,
}

local function actEnemy(opponent: ActOpponent, level: number, act: number): Actor
	local enemy = newActor(opponent.id, opponent.label, level, act)
	local hp = opponent.hp or 46
	enemy.view.hp, enemy.view.maxHp = hp, hp
	enemy.view.spriteKey = opponent.spriteKey
	enemy.view.enemyTier = opponent.enemyTier
	enemy.view.silhouette = opponent.silhouette
	enemy.view.appearance = opponent.appearance
	enemy.view.standId = opponent.standId
	enemy.view.standSpriteKey = opponent.standSpriteKey
	enemy.view.rare = opponent.rare
	enemy.defense = 14
	return enemy
end

-- The catalog skills for a companion, found by id or else by label.
function Battle.companionSkills(companion: ActCompanion): { CompanionSkill }
	local entry = (if companion.companionId then CompanionCatalog.ById[companion.companionId] else nil)
		or CompanionCatalog.ByLabel[companion.label]
	local skills: { CompanionSkill } = {}
	if not entry then return skills end
	for _, ability in entry.abilities do
		table.insert(skills, {
			id = ability.id, label = ability.name, target = ability.target, power = ability.power,
			trueDamage = ability.trueDamage, freezeTurns = ability.freezeTurns, heal = ability.heal,
			drain = ability.drain, cooldown = ability.cooldown,
		})
	end
	return skills
end

function Battle.newActEncounter(battleId: string, setup: ActSetup, random: () -> number, clock: () -> number): State
	local act = setup.act or 1
	local player = newActor(PLAYER, "You", setup.level, act)
	player.view.standSpriteKey = setup.standSpriteKey
	local bonus = setup.bonus
	if bonus then
		player.physical += bonus.power
		player.special += bonus.power
		player.view.maxHp += bonus.maxHp
		player.view.hp = player.view.maxHp
		player.defense += bonus.defense
		player.view.speed += bonus.speed
	end
	player.physical += setup.physicalBonus
	player.view.power = math.max(player.physical, player.special)
	player.focus = setup.focus
	player.view.precisionPercent = Math.focusPrecision(player.focus)
	local group = if setup.opponents and #setup.opponents > 0 then setup.opponents else { setup.opponent }
	local primary = group[1]
	local actors: { [string]: Actor } = { [PLAYER] = player }
	local roster: { string } = { PLAYER }
	local tieOrder: { [string]: number } = { [PLAYER] = 1 }
	local enemyIds: { string } = {}
	local actOpponents: { [string]: ActOpponent } = {}
	for index, opponent in group do
		local enemy = actEnemy(opponent, setup.level, act)
		actors[opponent.id] = enemy
		table.insert(roster, opponent.id)
		table.insert(enemyIds, opponent.id)
		actOpponents[opponent.id] = opponent
		tieOrder[opponent.id] = 1 + index
	end
	local state: State = {
		id = battleId, level = setup.level, act = act, stage = setup.stageTag or "Neutral", mode = "Manual", revision = 1, round = 1,
		enemyId = primary.id, enemyIds = enemyIds, actOpponent = primary, actOpponents = actOpponents,
		actors = actors, roster = roster, tieOrder = tieOrder,
		queue = {}, queueIndex = 0, outcome = "InProgress", log = {}, intents = {}, exposed = false,
		playerMoves = setup.playerMoves, enemyRules = setup.enemyRules, defenseWindowScale = setup.defenseWindowScale,
		random = random, clock = clock, charges = Limits.PartyBeltCharges, heals = Limits.DirectHealsPerFight,
		medKit = false, stock = table.clone(setup.stock), tactic = "Aggressive", redirects = 0, assistUsed = false,
	}
	local companions = setup.companions or (if setup.companion then { setup.companion } else {})
	for slot, entry in companions do
		if slot > 2 then break end
		local id = if slot == 1 then COMPANION else COMPANION_TWO
		local companion = newActor(id, entry.label, setup.level, act)
		companion.view.spriteKey = entry.spriteKey
		local hpScale, powerScale = entry.hpScale, entry.powerScale
		if hpScale then
			companion.view.maxHp = math.max(1, math.floor(companion.view.maxHp * hpScale))
			companion.view.hp = companion.view.maxHp
		end
		if powerScale then
			-- The base companion already fights at 0.55 of the player's offense.
			local offense = 2 * setup.level + 4 * act
			companion.physical = math.max(1, math.floor(offense * powerScale))
			companion.special = companion.physical
			companion.view.power = companion.physical
		end
		companion.view.speed = entry.speed or companion.view.speed
		companion.skills = entry.skills or Battle.companionSkills(entry)
		companion.auto = entry.auto ~= false
		state.actors[id] = companion
		table.insert(state.roster, slot + 1, id)
		state.tieOrder[id] = 10 + slot
	end
	startRound(state)
	nextTurn(state)
	return state
end

function Battle.startNextWaveGroup(state: State, opponents: { ActOpponent }, waveIndex: number, intro: string?)
	assert(state.outcome == "Victory" and state.actOpponent ~= nil and not qteOpen(state) and #opponents > 0)
	for _, previousEnemy in state.enemyIds do
		state.actors[previousEnemy] = nil
		state.tieOrder[previousEnemy] = nil
		state.intents[previousEnemy] = nil
	end
	for i = #state.roster, 1, -1 do
		local id = state.roster[i]
		if id ~= PLAYER and id ~= COMPANION and id ~= COMPANION_TWO then
			table.remove(state.roster, i)
		end
	end
	local enemyIds: { string } = {}
	local actOpponents: { [string]: ActOpponent } = {}
	local names: { string } = {}
	for index, opponent in opponents do
		state.actors[opponent.id] = actEnemy(opponent, state.level, state.act)
		table.insert(state.roster, opponent.id)
		table.insert(enemyIds, opponent.id)
		actOpponents[opponent.id] = opponent
		state.tieOrder[opponent.id] = 1 + index
		table.insert(names, opponent.label)
	end
	state.enemyIds = enemyIds
	state.enemyId = opponents[1].id
	state.actOpponent = opponents[1]
	state.actOpponents = actOpponents
	state.round += 1
	state.waveStartsOn = state.round
	state.outcome = "InProgress"
	state.exposed = false
	note(state, "Action", string.format("Wave %d: %s enters.", waveIndex, table.concat(names, " & ")), opponents[1].id)
	if intro then note(state, "Status", (if opponents[1].rare then "RARE STAND USER! " else "") .. intro, opponents[1].id) end
	startRound(state)
	nextTurn(state)
end

function Battle.startNextWave(state: State, opponent: ActOpponent, waveIndex: number)
	Battle.startNextWaveGroup(state, { opponent }, waveIndex)
end

-- Adds a mid-fight reinforcement (e.g. Dario's Wife stepping into the front
-- rank while Dario falls back, or a boss summoning adds).
function Battle.addReinforcement(state: State, opponent: ActOpponent, frontRank: boolean?)
	if state.actors[opponent.id] then return end
	local enemy = actEnemy(opponent, state.level, state.act)
	state.actors[opponent.id] = enemy
	if not state.actOpponents then state.actOpponents = {} end
	(state.actOpponents :: { [string]: ActOpponent })[opponent.id] = opponent
	if frontRank then
		table.insert(state.enemyIds, 1, opponent.id)
		-- Insert into roster right before existing enemies so visual order puts frontRank first.
		local insertAt = #state.roster + 1
		for i, id in state.roster do
			if id ~= PLAYER and id ~= COMPANION and id ~= COMPANION_TWO then
				insertAt = i
				break
			end
		end
		table.insert(state.roster, insertAt, opponent.id)
	else
		table.insert(state.enemyIds, opponent.id)
		table.insert(state.roster, opponent.id)
	end
	state.tieOrder[opponent.id] = 2 + #state.enemyIds
	local target = livingAllyId(state) or PLAYER
	state.intents[opponent.id] = {
		id = state.id .. ":" .. opponent.id .. ":" .. tostring(state.round + 1),
		actorId = opponent.id,
		moveId = "FlagJab",
		label = opponent.jabLabel,
		targetId = target,
		landingTurn = state.round + 1,
		telegraphKind = "Attack",
		estimatedPower = opponent.jabPower or 8,
		targeting = "Single",
		stage = "Scheduled",
		offensiveInterruptible = false,
		uvCancelable = false,
	}
	if state.outcome == "Victory" then
		state.outcome = "InProgress"
		state.active = PLAYER
		state.actors[PLAYER].view.primaryAvailable = true
		state.actors[PLAYER].view.secondaryAvailable = true
	end
	syncPrimaryEnemy(state)
	note(state, "Action", opponent.label .. " steps into the front rank!", opponent.id)
end

local function reject(state: State, code: Remote.SandboxErrorCode, message: string): Remote.SandboxResponse
	return { ok = false, code = code, message = message, snapshot = Battle.snapshot(state) }
end

local function commit(state: State): Remote.SandboxResponse
	state.revision += 1
	return { ok = true, snapshot = Battle.snapshot(state) }
end

local function checkRevision(state: State, request: Remote.SandboxBattleRevision): Remote.SandboxResponse?
	if state.id ~= request.battleId then return reject(state, "BattleNotFound", "This sandbox battle has ended.") end
	if state.revision ~= request.expectedRevision then return reject(state, "StaleRevision", "Sandbox state changed. Choose again.") end
	return nil
end

local function beginChallenge(state: State, mode: "Manual" | "UntimedCue", move: Encounter.Move, actor: Actor, target: Actor)
	local kind: "Standard" | "HighRiskThreeCheck" = if move.qte == "HighRiskThreeCheck" then "HighRiskThreeCheck" else "Standard"
	local count = if kind == "HighRiskThreeCheck" then 3 else 1
	local id = state.id .. ":qte:" .. tostring(state.revision)
	local results = table.create(count, "Pending" :: Combat.QteCheckResult)
	if mode == "Manual" then
		local rings: { Combat.ManualQteCheck } = {}
		local halfWindow = (RING_HIT_WINDOW_SECONDS + math.clamp(actor.focus, 0, 150) / 500) / 2
		local startsAt = state.clock() + RING_LEAD_SECONDS
		for index = 1, count do
			local overlapAt = startsAt + RING_APPROACH_SECONDS
			local closesAt = overlapAt + halfWindow
			rings[index] = {
				index = index,
				approachStartsAtServerTime = startsAt,
				overlapAtServerTime = overlapAt,
				opensAtServerTime = overlapAt - halfWindow,
				closesAtServerTime = closesAt,
			}
			startsAt = closesAt + RING_RESET_SECONDS
		end
		state.qte = {
			id = id, mode = "Manual" :: "Manual", kind = kind, move = move, actorId = actor.view.id, targetId = target.view.id,
			rings = rings, results = results, nextIndex = 1, grade = 0,
		}
		return
	end

	local cues: { Combat.QteInput } = {}
	for index = 1, count do
		cues[index] = Encounter.Choices[math.floor(state.random() * #Encounter.Choices) + 1]
	end
	state.qte = {
		id = id, mode = "UntimedCue" :: "UntimedCue", kind = "HighRiskThreeCheck" :: "HighRiskThreeCheck",
		move = move, actorId = actor.view.id, targetId = target.view.id,
		cues = cues, results = results, nextIndex = 1, grade = 0,
	}
end

function Battle.submitPrimary(state: State, request: Remote.SandboxPrimaryRequest): Remote.SandboxResponse
	local stale = checkRevision(state, request)
	if stale then return stale end
	local actor = state.actors[request.actorId]
	if not actor then return reject(state, "IllegalAction", "Unknown fighter.") end
	for _, move in movesFor(state, actor) do
		if move.id ~= request.moveId then continue end
		local legality = primaryLegality(state, actor, move, request.slot)
		if not legality.canUse then return reject(state, if qteOpen(state) then "QtePending" else "IllegalAction", legality.disabledReason) end
		local targetId = request.targetId or (if move.trait == "Guard" or move.targeting == "AllAllies" then actor.view.id
			elseif move.targeting == "AllEnemies" then firstLivingEnemyId(state) else "")
		local target = state.actors[targetId]
		if not target or not targetOdds(state, actor, move, target).legality.canUse then
			return reject(state, "IllegalAction", "Choose a legal target.")
		end

		local view = actor.view
		view.stamina -= move.cost
		if move.cooldown then actor.readyTurnByMove[move.id] = actor.naturalTurns + move.cooldown + 1 end
		if request.slot == "Primary" then
			view.primaryAvailable = false
			view.secondaryAvailable = false
		else
			view.bonusPrimaryAvailable = false
		end
		raise(state, {
			turn = state.round, kind = "Action", actorId = view.id, targetId = targetId, moveId = move.id, clipKey = move.clipKey,
			message = view.displayName .. (if view.id == PLAYER then " use " else " uses ") .. move.label .. ".",
		})
		if move.trait == "Guard" then
			view.isDefending = true
			view.stamina = math.min(view.maxStamina, view.stamina + 1)
			note(state, "Guard", if view.id == PLAYER then "You guard." else view.displayName .. " guards.", view.id)
		else
			local mode = qteMode(state, move)
			if mode == "Manual" or mode == "UntimedCue" then
				beginChallenge(state, mode, move, actor, target)
			else
				resolvePrimary(state, actor, target, move, nil)
			end
		end
		if not state.qte then completePrimary(state, actor) end
		return commit(state)
	end
	if MoveCatalog.ById[request.moveId] then return reject(state, "IllegalAction", "This move is not equipped.") end
	return reject(state, "InvalidRequest", "Unknown Primary.")
end

local function useItem(state: State, actor: Actor, target: Actor, item: Encounter.Item, preview: Combat.BeltPreview)
	local view = target.view
	view.hp += preview.hpGain or 0
	view.stamina += preview.staminaGain or 0
	if preview.resolveGain then addResolve(state, target, preview.resolveGain) end
	if preview.dodgeGainPp then target.smoke = true end
	if preview.removes then
		for index = #view.statuses, 1, -1 do
			if table.find(preview.removes, view.statuses[index].id) then table.remove(view.statuses, index) end
		end
	end
	if preview.cancelsIntentId then cancelGrab(state, actor.view.id, false) end
	if item.id == "SpikedWhetstone" then target.whetstone = true end
	if item.healFraction then state.heals -= 1 end
	if item.id == "MedKit" then state.medKit = true end
	state.stock[item.id] -= 1
	state.charges -= 1
	raise(state, {
		turn = state.round, kind = "ItemUsed", actorId = actor.view.id, targetId = view.id, moveId = item.id,
		message = (if actor.view.id == PLAYER then "You use " else actor.view.displayName .. " uses ") .. item.label .. ".",
	})
end

function Battle.submitSecondary(state: State, request: Remote.SandboxSecondaryRequest): Remote.SandboxResponse
	local stale = checkRevision(state, request)
	if stale then return stale end
	local actor = state.actors[request.actorId]
	if not actor then return reject(state, "IllegalAction", "Unknown fighter.") end
	local function illegal(reason: string): Remote.SandboxResponse
		return reject(state, if qteOpen(state) then "QtePending" else "IllegalAction", reason)
	end
	if request.kind == "EndTurn" then
		local legality = endTurnLegality(state, actor)
		if not legality.canUse then return illegal(legality.disabledReason) end
		endTurn(state, actor)
		return commit(state)
	end

	local legality = secondaryLegality(state, actor)
	if not legality.canUse then return illegal(legality.disabledReason) end

	if request.kind == "UseBeltItem" then
		for _, item in Encounter.Items do
		if item.id ~= request.itemId or state.stock[item.id] == nil then continue end
			for _, preview in itemTargets(state, item, actor) do
				if preview.targetId ~= request.targetId then continue end
				if not preview.legality.canUse then return illegal(preview.legality.disabledReason) end
				useItem(state, actor, state.actors[request.targetId], item, preview)
				actor.view.secondaryAvailable = false
				return commit(state)
			end
			return illegal("Choose a legal belt target.")
		end
		return illegal("This belt item is unavailable in the sandbox.")
	end
	if request.kind == "SetCompanionTactic" then
		local companion = state.actors[livingAllyId(state, PLAYER) or COMPANION]
		if not companion or companion.view.hp == 0 then return illegal("No living companion.") end
		if state.tactic == request.tacticMode then return illegal("This tactic is already selected.") end
		state.tactic = request.tacticMode
		note(state, "Action", "Companion tactic: " .. request.tacticMode .. ".", COMPANION)
	else
		local redirect = redirectView(state, actor)
		local intentId = request.intentId
		if not redirect or redirect.intentId ~= intentId then return illegal("No matching Shadow Grab.") end
		local recipient = state.actors[request.recipientId]
		if not recipient or not redirect.legality.canUse or not (recipient.view.team == "Player"
			and recipient.view.hp > 0 and recipient.view.id ~= redirect.originalTargetId) then
			return illegal("Choose a legal redirect recipient.")
		end
		assert(state.intent).targetId = request.recipientId
		state.redirects -= 1
		raise(state, {
			turn = state.round, kind = "Redirect", actorId = actor.view.id, targetId = recipient.view.id,
			intentId = intentId, message = "Shadow Grab redirects to " .. recipient.view.displayName .. ".",
		})
	end
	actor.view.secondaryAvailable = false
	return commit(state)
end

function Battle.setQteMode(state: State, request: Remote.SandboxQteModeRequest): Remote.SandboxResponse
	local stale = checkRevision(state, request)
	if stale then return stale end
	if qteOpen(state) then return reject(state, "QtePending", "Finish the active QTE first.") end
	state.mode = request.qteMode
	return commit(state)
end

function Battle.retreatLegality(state: State): Combat.ActionLegality
	local actor = state.actors[PLAYER]
	local legality = secondaryLegality(state, actor)
	if not legality.canUse then return legality end
	if not state.joestarRetreat or state.retreatAttempted then return blocked("Joestar retreat is unavailable.") end
	return when(state.round >= 2 or actor.view.hp * 5 < actor.view.maxHp * 2, "Retreat unlocks on turn 2 or below 40% HP.")
end

function Battle.attemptFlagRetreat(state: State, request: Remote.SandboxBattleRevision, actorId: string): (Remote.SandboxResponse, boolean)
	local stale = checkRevision(state, request)
	if stale then return stale, false end
	local legality = Battle.retreatLegality(state)
	if not legality.canUse then return reject(state, if qteOpen(state) then "QtePending" else "IllegalAction", legality.disabledReason), false end
	if actorId ~= PLAYER then return reject(state, "IllegalAction", "Only the player can retreat."), false end
	local player = state.actors[PLAYER].view
	local enemy = state.actors[state.enemyId].view
	player.secondaryAvailable = false
	state.retreatAttempted = true
	local escaped = chance(state, Math.flagFleePercent(player.speed, enemy.speed))
	if escaped then
		player.primaryAvailable = false
		state.active = nil
		state.intent = nil
	end
	note(state, if escaped then "Outcome" else "Action", if escaped then "You retreat." else "You couldn't get away.", PLAYER)
	return commit(state), escaped
end

local function checkResult(state: State, challenge: Challenge, hit: boolean)
	challenge.results[challenge.nextIndex] = if hit then "Hit" else "Miss"
	if hit then challenge.grade += 1 end
	challenge.nextIndex += 1
	if challenge.nextIndex > #challenge.results then
		state.qte = nil
		local actor = state.actors[challenge.actorId]
		resolvePrimary(state, actor, state.actors[challenge.targetId], challenge.move, challenge)
		completePrimary(state, actor)
	end
end

-- Several rings: any miss lets the hit land, all perfect dodges it, else a Block.
local function finalGrade(grades: { Combat.DefenseGrade }): Combat.DefenseGrade
	local dodged = true
	for _, grade in grades do
		if grade == "Miss" then return "Miss" end
		if grade ~= "Dodge" then dodged = false end
	end
	return if dodged then "Dodge" else "Block"
end

local function gradeDefense(defense: Defense, at: number): Combat.DefenseGrade
	local ring, dodgeWindow = defense.rings[defense.nextIndex], defense.dodges[defense.nextIndex]
	if at < ring.opensAtServerTime or at >= ring.closesAtServerTime + CHECK_GRACE_SECONDS then return "Miss" end
	if not defense.blockOnly and at >= dodgeWindow.opens and at <= dodgeWindow.closes then return "Dodge" end
	return "Block"
end

-- Records the current ring; once the last ring is in, the hit lands.
local function defendCheck(state: State, defense: Defense, grade: Combat.DefenseGrade)
	defense.results[defense.nextIndex] = if grade == "Miss" then "Miss" else "Hit"
	table.insert(defense.grades, grade)
	defense.nextIndex += 1
	if defense.nextIndex <= #defense.rings then return end
	state.defense = nil
	local enemy, target = state.actors[defense.enemyId], state.actors[defense.targetId]
	if enemy and target then
		landEnemyAttack(state, enemy, target, defense.intent, defense.status, defense.vfxKey, finalGrade(defense.grades))
	end
	if state.outcome == "InProgress" then nextTurn(state) end
end

function Battle.nextDeadline(state: State): number?
	local defense = state.defense
	if defense then return defense.rings[defense.nextIndex].closesAtServerTime + CHECK_GRACE_SECONDS end
	local challenge = state.qte
	return if challenge and challenge.mode == "Manual" then challenge.rings[challenge.nextIndex].closesAtServerTime + CHECK_GRACE_SECONDS else nil
end

local function expireChecksAt(state: State, now: number): boolean
	local expired = false
	while state.defense and now >= state.defense.rings[state.defense.nextIndex].closesAtServerTime + CHECK_GRACE_SECONDS do
		-- The next ring, or the next enemy's, has a later deadline.
		defendCheck(state, state.defense, "Miss")
		expired = true
	end
	if expired then
		state.revision += 1
		return true
	end
	local challenge = state.qte
	if not challenge or challenge.mode ~= "Manual" then return false end
	local changed = false
	while state.qte == challenge and now >= challenge.rings[challenge.nextIndex].closesAtServerTime + CHECK_GRACE_SECONDS do
		checkResult(state, challenge, false)
		changed = true
	end
	if changed then state.revision += 1 end
	return changed
end

function Battle.expireChecks(state: State): boolean
	return expireChecksAt(state, state.clock())
end

function Battle.submitCheck(state: State, request: Remote.SandboxQteCheckRequest): Remote.SandboxResponse
	local receivedAt = state.clock()
	expireChecksAt(state, receivedAt)
	local defense = state.defense
	if defense and state.id == request.battleId and defense.id == request.challengeId then
		if request.checkIndex ~= defense.nextIndex then return reject(state, "InvalidCheck", "Answer the current check in order.") end
		if request.input ~= "Confirm" then return reject(state, "InvalidCheck", "Use Confirm for this timing check.") end
		if receivedAt < defense.rings[defense.nextIndex].approachStartsAtServerTime then
			return reject(state, "InvalidCheck", "Wait for the ring.")
		end
		defendCheck(state, defense, gradeDefense(defense, receivedAt))
		return commit(state)
	end
	local challenge = state.qte
	if state.id ~= request.battleId or not challenge or challenge.id ~= request.challengeId then
		return reject(state, "ChallengeExpired", "That QTE is no longer active.")
	end
	local index = request.checkIndex
	if index ~= challenge.nextIndex then return reject(state, "InvalidCheck", "Answer the current check in order.") end
	if challenge.mode == "Manual" then
		local ring = challenge.rings[index]
		if request.input ~= "Confirm" then return reject(state, "InvalidCheck", "Use Confirm for this timing check.") end
		if receivedAt < ring.approachStartsAtServerTime then return reject(state, "InvalidCheck", "Wait for the next ring.") end
		checkResult(state, challenge, receivedAt >= ring.opensAtServerTime)
	else
		if request.input == "Confirm" then return reject(state, "InvalidCheck", "Choose a direction for the cue.") end
		checkResult(state, challenge, request.input == challenge.cues[index])
	end
	return commit(state)
end

return table.freeze(Battle)
