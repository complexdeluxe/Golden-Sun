--!strict

local Battle = require("./BlackSabbathBattle")
local MoveData = require("../Data/BlackSabbathEncounter")
local Combat = require("../Contracts/CombatTypes")
local Map = require("../Contracts/MapTypes")
local Remote = require("../Contracts/RemoteContract")
local Save = require("../Contracts/SaveTypes")
local Starter = require("../Data/CampaignStarter")
local Encounters = require("../Data/ActOneEncounters")
local Progression = require("./CampaignProgression")
local Economy = require("./Phase4Economy")
local Drops = require("./CampaignDrops")
local Assets = require("../Contracts/AssetManifest")

export type StepKind = "Grunt" | "HardFight" | "RareStand"
export type Attempt = {
	battleId: string, nodeId: Map.NodeId, mode: Map.RunMode, act: number?, lifeId: string?, kitId: string?,
	stepKind: StepKind?, tormentLevel: number?,
}
type ResultOutcome = "Clear" | "Defeat" | "Retreat"
export type SavedResult = {
	attempt: Attempt,
	outcome: ResultOutcome,
	yen: number,
	levels: number,
	items: { Map.ItemReward }?,
	remainingHpRatio: number?,
	remainingResolve: number?,
}
export type Progress = { clears: { [Map.NodeId]: boolean }, recruited: boolean, pending: Attempt?, result: SavedResult? }
export type Fight = {
	attempt: Attempt,
	origin: Save.Origin,
	battle: Battle.State,
	startingStock: { [Combat.BeltItemId]: number },
	waves: { { Battle.ActOpponent } },
	waveIndex: number,
	isCastle: boolean,
	retreated: boolean,
	contributed: boolean,
	stageTag: Map.StageTag,
	stageAssetKey: Assets.AssetKey?,
}
export type Command =
	{ kind: "Get", request: Remote.GetActBattleSnapshotRequest }
	| { kind: "Primary", request: Remote.ActBattlePrimaryRequest }
	| { kind: "Secondary", request: Remote.ActBattleSecondaryRequest }
	| { kind: "Check", request: Remote.ActBattleQteCheckRequest }
	| { kind: "Mode", request: Remote.ActBattleQteModeRequest }

local ActBattle = {}

local function decodeAttempt(value: unknown, legacy: boolean): Attempt?
	if type(value) ~= "table" then return nil end
	local raw = value :: { [string]: unknown }
	local id, mode = raw.battleId, raw.mode
	local nodeId = if legacy then "F1" else raw.nodeId
	if type(id) ~= "string" or id == "" or (mode ~= "FirstClear" and mode ~= "Replay") then return nil end
	local act = raw.act
	if not Progression.nodeId(nodeId) or (act ~= nil and (type(act) ~= "number" or act % 1 ~= 0 or act < 1 or act > 5))
		or (raw.lifeId ~= nil and type(raw.lifeId) ~= "string") or (raw.kitId ~= nil and type(raw.kitId) ~= "string") then return nil end
	local stepKind = raw.stepKind
	local tormentLevel = raw.tormentLevel
	return { battleId = id, nodeId = nodeId :: Map.NodeId, mode = mode, act = act :: number?,
		lifeId = raw.lifeId :: string?, kitId = raw.kitId :: string?,
		stepKind = if stepKind == "Grunt" or stepKind == "HardFight" or stepKind == "RareStand" then stepKind else nil,
		tormentLevel = if type(tormentLevel) == "number" and tormentLevel >= 0 and tormentLevel <= 10 and tormentLevel % 1 == 0 then tormentLevel else nil,
	}
end

function ActBattle.decode(value: unknown, legacyF1: unknown): Progress?
	local legacy = value == nil and legacyF1 ~= nil
	local source = if legacy then legacyF1 else value
	local clears: { [Map.NodeId]: boolean } = {}
	if source == nil then return { clears = clears, recruited = false } end
	if type(source) ~= "table" then return nil end
	local raw = source :: { [string]: unknown }
	local recruited = false
	if legacy then
		if type(raw.cleared) ~= "boolean" then return nil end
		if raw.cleared then clears.F1 = true end
	else
		if type(raw.clears) ~= "table" or type(raw.recruited) ~= "boolean" then return nil end
		for key, cleared in raw.clears :: { [string]: unknown } do
			if (not Progression.nodeId(key)) or cleared ~= true then return nil end
			clears[key :: Map.NodeId] = true
		end
		recruited = raw.recruited
		if (clears.F2 and not clears.F1) or (clears.D1 and not clears.F2) or (recruited and not clears.D1) then return nil end
	end
	local pending = decodeAttempt(raw.pending, legacy)
	if raw.pending ~= nil and not pending then return nil end
	local result: SavedResult? = nil
	if raw.result ~= nil then
		if pending or type(raw.result) ~= "table" then return nil end
		local row = raw.result :: { [string]: unknown }
		local attempt = decodeAttempt(row.attempt, legacy)
		local outcome, yen, levels = row.outcome, row.yen, row.levels
		if not attempt or (outcome ~= "Clear" and outcome ~= "Defeat" and outcome ~= "Retreat")
			or type(yen) ~= "number" or not (yen >= 0 and yen < 2 ^ 53 and yen % 1 == 0)
			or type(levels) ~= "number" or (levels ~= 0 and levels ~= 1) then return nil end
		result = {
			attempt = attempt, outcome = outcome, yen = yen, levels = levels,
			items = if type(row.items) == "table" then row.items :: any else nil,
			remainingHpRatio = if type(row.remainingHpRatio) == "number" then row.remainingHpRatio else nil,
			remainingResolve = if type(row.remainingResolve) == "number" then row.remainingResolve else nil,
		}
	end
	return { clears = clears, recruited = recruited, pending = pending, result = result }
end

function ActBattle.option(nodeId: Map.NodeId, cleared: boolean, act: number?): Map.PlayOption
	return {
		id = nodeId .. (if cleared then ":replay" else ":first"),
		label = if cleared then "Replay" else "Set out",
		mode = if cleared then "Replay" else "FirstClear",
		tier = act or 1,
		levelsOnClear = if cleared or nodeId == "Castle" then 0 else 1,
		legality = { canUse = true },
	}
end

function ActBattle.companion(origin: Save.Origin?, progress: Progress): Map.CompanionView
	if not origin or not progress.clears.D1 then return { state = "Locked" } end
	local recruit = Encounters.Routes[origin].recruit
	if progress.recruited then
		return {
			state = "Recruited", companionId = recruit.companionId,
			label = recruit.label, description = recruit.description, spriteKey = recruit.spriteKey,
		}
	end
	return {
		state = "Offered", offerId = "D1:recruit:" .. recruit.companionId, companionId = recruit.companionId,
		label = recruit.label, description = recruit.description, spriteKey = recruit.spriteKey, legality = { canUse = true },
	}
end

local function encounterId(attempt: Attempt): string
	return attempt.battleId .. ":" .. attempt.nodeId
end

function ActBattle.encounter(fight: Fight): Map.ActiveEncounter
	local attempt = fight.attempt
	return {
		encounterId = encounterId(attempt), battleId = attempt.battleId, nodeId = attempt.nodeId, mode = attempt.mode,
		stageTag = fight.stageTag,
	}
end

function ActBattle.resultView(result: SavedResult): Map.EncounterResult
	return {
		encounterId = encounterId(result.attempt), nodeId = result.attempt.nodeId, mode = result.attempt.mode, outcome = result.outcome,
		act = result.attempt.act or 1,
		rewards = { yen = result.yen, levels = result.levels, items = result.items or {} },
		stepKind = result.attempt.stepKind,
		remainingHpRatio = result.remainingHpRatio,
		remainingResolve = result.remainingResolve,
	}
end

function ActBattle.new(
	attempt: Attempt, origin: Save.Origin, level: number, stock: { [Combat.BeltItemId]: number },
	physicalBonus: number, focus: number, partner: Battle.ActCompanion?, random: () -> number, clock: () -> number,
	bonus: { power: number, maxHp: number, defense: number, speed: number }?,
	playerMoves: { MoveData.Move }?, standSpriteKey: Assets.AssetKey?,
	carryHpRatio: number?, carryResolve: number?
): Fight
	local route = Encounters.Routes[origin]
	local act, id = attempt.act or 1, attempt.nodeId
	local torment = math.clamp(attempt.tormentLevel or 0, 0, 10)
	local tormentMult = 1 + torment * 0.22
	local node = Progression.node(origin, act, id)
	local storyPart = Progression.part(origin, act).storyPart
	local legacy = act == 1 and (id == "F1" or id == "F2" or id == "D1") and attempt.stepKind == nil
	local waves: { { Battle.ActOpponent } } = {}
	local stageTag: Map.StageTag = node.stageTag or "Neutral"
	local stageAssetKey = node.stageAssetKey

	local function makeStepOpponent(
		key: string, name: string, hp: number, heavy: string, mult: number, tier: Combat.EnemyTier?, spriteKey: Assets.AssetKey?, jab: string?
	): Battle.ActOpponent
		return {
			id = key, label = name, hp = math.max(12, math.round(hp * tormentMult)),
			jabLabel = jab or "Quick Strike", heavyLabel = heavy,
			jabPower = math.round((8 + 2 * act) * tormentMult),
			heavyPower = math.floor((14 + 3 * act) * mult * tormentMult),
			enemyTier = tier, spriteKey = spriteKey,
		}
	end

	if attempt.stepKind == "Grunt" then
		local baseHp = math.round((22 + 6 * act) * tormentMult)
		local names = { "Street Punk", "Stand-Awakened Thug", "Enforcer Recruit", "Alley Bruiser" }
		local pick = names[(math.floor(random() * #names) % #names) + 1]
		local spr: Assets.AssetKey? = if origin == "Part3_Stand" then "JailThugIdle" else nil
		table.insert(waves, { makeStepOpponent("grunt_1", pick, baseHp, "Wild Haymaker", 0.95, "Normal", spr, "Jab") })
		stageTag = if act == 1 then Starter.ActOneRoutes[origin].stages[id :: Map.ActOneNodeId].tag else stageTag
		stageAssetKey = if act == 1 then Starter.ActOneRoutes[origin].stages[id :: Map.ActOneNodeId].assetKey else stageAssetKey
	elseif attempt.stepKind == "HardFight" then
		local baseHp = math.round((26 + 8 * act) * tormentMult)
		table.insert(waves, {
			makeStepOpponent("elite_1", "Stand Enforcer", baseHp, "Stand Rush", 1.08, "Miniboss", "JailThugIdle", "Rapid Strike"),
			makeStepOpponent("elite_2", "Harbor Ambush", math.round(baseHp * 0.78), "Razor Lunge", 0.95, "Normal", "HarborDuelistIdle", "Slash"),
		})
	elseif attempt.stepKind == "RareStand" then
		local baseHp = math.round((34 + 10 * act) * tormentMult)
		table.insert(waves, {
			makeStepOpponent("ndoul_geb", "N'Doul & Geb", baseHp, "Geb Water Spear", 1.22, "Miniboss", nil, "Blind Slash"),
		})
	elseif legacy then
		local firstId = id :: Map.ActOneNodeId
		for _, opp in route.waves[firstId] do
			if torment > 0 then
				local scaled = table.clone(opp)
				scaled.hp = math.round((opp.hp or 40) * tormentMult)
				table.insert(waves, { scaled })
			else
				table.insert(waves, { opp })
			end
		end
		local stage = Starter.ActOneRoutes[origin].stages[firstId]
		stageTag, stageAssetKey = stage.tag, stage.assetKey
	else
		local function opponent(
			key: string, name: string, hp: number, heavy: string, multiplier: number,
			tier: Combat.EnemyTier?, silhouette: boolean?, jab: string?
		): Battle.ActOpponent
			return {
				id = key, label = name, hp = math.round(hp * tormentMult), jabLabel = jab or "Quick Strike", heavyLabel = heavy,
				jabPower = math.round((8 + 2 * act) * tormentMult), heavyPower = math.floor((14 + 3 * act) * multiplier * tormentMult),
				enemyTier = tier, silhouette = silhouette,
			}
		end
		local key = node.opponentId or ("enemy_" .. id)
		if node.kind == "Dungeon" then
			local approach = node.approaches[1]
			for _, candidate in node.approaches do
				if candidate.id == node.defaultApproachId then
					approach = candidate
					break
				end
			end
			table.insert(waves, { opponent(approach.id, approach.opponent, 28 + 9 * act, "Heavy Strike", 1, "Normal") })
		end
		if node.kind == "Castle" then
			local hideIdentity = storyPart == 5
			for index, phase in node.phases do
				local move = phase.moves[#phase.moves]
				local phaseBoost = if index > 1 then 1.15 else 1
				table.insert(waves, {
					opponent(key .. "_" .. index, node.opponent, 45 + 15 * act, move.name, (move.multiplier or 1) * phaseBoost, "Boss", hideIdentity),
				})
			end
		elseif node.kind == "Dungeon" and storyPart == 1 and id == "D3" then
			-- Bruford and Tarkus fight side by side as twin Minibosses.
			local duoHp = math.floor((36 + 12 * act) * 0.65)
			table.insert(waves, {
				opponent("bruford", "Bruford", duoHp, "Danse Macabre", 1.0, "Miniboss", nil, "Hair Bind"),
				opponent("tarkus", "Tarkus", duoHp + 6, "Heaven-Hell Smash", 1.15, "Miniboss", nil, "Chain Slam"),
			})
		else
			local tier: Combat.EnemyTier = if node.kind == "Dungeon" then "Miniboss" else "Normal"
			table.insert(waves, { opponent(key, node.opponent, 36 + 12 * act, "Heavy Strike", 1, tier) })
		end
	end
	-- The Act 1 recruit is the D1 finale opponent, so he can't fight beside you there.
	local companion = if partner and not (legacy and id == "D1" and partner.label == route.recruit.label) then partner else nil
	return {
		attempt = attempt, origin = origin, startingStock = stock, retreated = false, contributed = false,
		waves = waves, waveIndex = 1, isCastle = node.kind == "Castle" and attempt.stepKind == nil,
		stageTag = stageTag, stageAssetKey = stageAssetKey,
		battle = Battle.newActEncounter(attempt.battleId, {
			level = level, opponent = waves[1][1], opponents = waves[1], stock = stock,
			physicalBonus = physicalBonus, focus = focus, companion = companion,
			act = act, stageTag = if not legacy and stageTag == "Night" then "Night" else nil, bonus = bonus,
			playerMoves = playerMoves, standSpriteKey = standSpriteKey,
			carryHpRatio = carryHpRatio, carryResolve = carryResolve, tormentLevel = torment,
		}, random, clock),
	}
end

function ActBattle.snapshot(fight: Fight): Map.ActBattleSnapshot
	local battle = fight.battle
	local snapshot = Battle.hudSnapshot(battle) :: Map.ActBattleSnapshot
	snapshot.encounterId = encounterId(fight.attempt)
	snapshot.stageTag, snapshot.stageAssetKey = fight.stageTag, fight.stageAssetKey
	snapshot.waveIndex, snapshot.waveCount = fight.waveIndex, #fight.waves
	if fight.isCastle then
		snapshot.bossPhase = fight.waveIndex
		snapshot.bossPhaseCount = #fight.waves
	end
	snapshot.outcome = if fight.retreated then "Retreated" else battle.outcome
	snapshot.retreatLegality = if fight.attempt.nodeId:sub(1, 1) ~= "F"
		then { canUse = false :: false, disabledReason = "Retreat is available in Flag fights." } else Battle.retreatLegality(battle)
	return snapshot
end

function ActBattle.result(fight: Fight): SavedResult?
	local outcome = fight.battle.outcome
	if not fight.retreated and outcome == "InProgress" then return nil end
	local first = fight.attempt.mode == "FirstClear"
	local isStep = fight.attempt.stepKind ~= nil
	local act, id = fight.attempt.act or 1, fight.attempt.nodeId
	local yen, levels = 0, 0
	if outcome == "Victory" then
		if isStep then
			local stepBase = if fight.attempt.stepKind == "RareStand" then 24 elseif fight.attempt.stepKind == "HardFight" then 18 else 10
			yen, levels = math.round(stepBase * (1 + (fight.attempt.tormentLevel or 0) * 0.2)), 0
		elseif act == 1 and (id == "F1" or id == "F2" or id == "D1") then
			local firstYen = Encounters.FirstClearYen[id :: Map.ActOneNodeId]
			yen, levels = if first then firstYen else math.floor(firstYen / 2), if first then 1 else 0
		else
			local node = Progression.node(fight.origin, act, id)
			local rewards = Economy.computeNodeRewards(act, node.kind, id, fight.attempt.mode)
			yen, levels = rewards.yen, rewards.xpLevels
		end
		if not isStep and (fight.attempt.tormentLevel or 0) > 0 then
			yen = math.round(yen * (1 + (fight.attempt.tormentLevel :: number) * 0.2))
		end
	end
	local playerView = fight.battle.actors.player and fight.battle.actors.player.view
	local hpRatio = if playerView and playerView.maxHp > 0 then math.clamp(playerView.hp / playerView.maxHp, 0.05, 1) else 1
	local remResolve = if playerView then playerView.resolve else 0
	return {
		attempt = fight.attempt,
		outcome = if fight.retreated then "Retreat" elseif outcome == "Victory" then "Clear" else "Defeat",
		yen = yen, levels = levels,
		remainingHpRatio = hpRatio,
		remainingResolve = remResolve,
	}
end

local function advanceWave(fight: Fight)
	if not fight.contributed then
		for _, entry in fight.battle.log do
			if entry.kind == "Damage" and entry.actorId == "player" and entry.targetId ~= "player" and (entry.amount or 0) > 0 then
				fight.contributed = true
				break
			end
		end
	end
	if fight.battle.outcome == "Victory" and fight.waveIndex < #fight.waves then
		fight.waveIndex += 1
		Battle.startNextWaveGroup(fight.battle, fight.waves[fight.waveIndex], fight.waveIndex)
	end
end

function ActBattle.apply(fight: Fight, command: Command): Remote.ActBattleResponse
	local reply: Remote.SandboxResponse? = nil
	local battle = fight.battle
	if not ActBattle.result(fight) then
		if command.kind == "Primary" then
			reply = Battle.submitPrimary(battle, command.request)
		elseif command.kind == "Secondary" then
			local request = command.request
			if request.kind == "Retreat" then
				if fight.attempt.nodeId:sub(1, 1) ~= "F" then
					return { ok = false, code = "IllegalAction", message = "Retreat is available in Flag fights.", snapshot = ActBattle.snapshot(fight) }
				end
				reply, fight.retreated = Battle.attemptFlagRetreat(battle, request, request.actorId)
			else
				reply = Battle.submitSecondary(battle, request)
			end
		elseif command.kind == "Check" then
			reply = Battle.submitCheck(battle, command.request)
		elseif command.kind == "Mode" then
			reply = Battle.setQteMode(battle, command.request)
		end
	end
	advanceWave(fight)
	local snapshot = ActBattle.snapshot(fight)
	if reply and not reply.ok and snapshot.outcome == "InProgress" then
		return { ok = false, code = reply.code, message = reply.message, snapshot = snapshot }
	end
	return { ok = true, snapshot = snapshot }
end

function ActBattle.nextDeadline(fight: Fight): number?
	return Battle.nextDeadline(fight.battle)
end

function ActBattle.expireChecks(fight: Fight): boolean
	local changed = Battle.expireChecks(fight.battle)
	if changed then advanceWave(fight) end
	return changed
end

return table.freeze(ActBattle)
