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
local Assets = require("../Contracts/AssetManifest")
local BuildCatalog = require("../Data/BuildCatalogData")

export type Attempt = { battleId: string, nodeId: Map.NodeId, mode: Map.RunMode, act: number?, lifeId: string?, kitId: string? }
type ResultOutcome = "Clear" | "Defeat" | "Retreat"
export type SavedResult = {
	attempt: Attempt,
	outcome: ResultOutcome,
	yen: number,
	levels: number,
}
export type Progress = { clears: { [Map.NodeId]: boolean }, recruited: boolean, pending: Attempt?, result: SavedResult? }
export type Fight = {
	attempt: Attempt,
	origin: Save.Origin,
	battle: Battle.State,
	startingStock: { [Combat.BeltItemId]: number },
	waves: { { Battle.ActOpponent } },
	waveIndex: number,
	weightedBossWave: number?,
	isCastle: boolean,
	retreated: boolean,
	contributed: boolean,
	stageTag: Map.StageTag,
	stageAssetKey: Assets.AssetKey?,
	-- Banner text for each wave that has one (a Rare Stand User's entrance).
	waveIntros: { [number]: string }?,
	tormentLevel: number?,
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
	return { battleId = id, nodeId = nodeId :: Map.NodeId, mode = mode, act = act :: number?,
		lifeId = raw.lifeId :: string?, kitId = raw.kitId :: string? }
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
		result = { attempt = attempt, outcome = outcome, yen = yen, levels = levels }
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
		rewards = { yen = result.yen, levels = result.levels, items = {} },
	}
end

-- Authentic squadmates from the Parts 1-5 enemy roster so Flags & Dungeons
-- feature multi-enemy teams (2-3 foes) instead of lone enemies.
local SQUAD_ADDS: { [string]: { string } } = {
	["1:F1"] = { "Street Thug" },
	["1:F2"] = { "Street Thug" },
	["1:F3"] = { "Police Officer" },
	["1:F4"] = { "Police Officer" },
	["1:D2"] = { "Undead Officer" },
	["1:F5"] = { "Ghoul" },
	["1:F6"] = { "Spirit" },
	["1:F7"] = { "Possessed Warrior" },
	["2:F1"] = { "New York Thug" },
	["2:F2"] = { "Vampire Cultist" },
	["2:D1"] = { "Vampire Cultist" },
	["2:F3"] = { "German Cyber-Soldier" },
	["2:F4"] = { "Undead Subject" },
	["2:D2"] = { "Vampire Cultist" },
	["2:F5"] = { "Hamon Disciple" },
	["2:F6"] = { "Pillar Guard" },
	["2:F7"] = { "Ancient Mask Bearer" },
	["2:D3"] = { "Pillar Guard" },
	["3:F1"] = { "Prison Guard", "Prison Guard" },
	["3:F2"] = { "Possessed Student" },
	["3:F3"] = { "Freighter Smuggler" },
	["3:F4"] = { "Hired Assassin" },
	["3:D2"] = { "Fog Zombie", "Puppet Corpse" },
	["3:F5"] = { "Desert Raider" },
	["3:F6"] = { "Shadow Stalker" },
	["3:F7"] = { "Mansion Watchguard" },
	["3:D3"] = { "Vampire Servant" },
	["4:F1"] = { "Morioh Delinquent" },
	["4:F2"] = { "Toy Soldier Squad" },
	["4:D1"] = { "Electric Drone" },
	["4:F3"] = { "Harvest Scavenger" },
	["4:F4"] = { "Footprint Chaser" },
	["4:D2"] = { "Manga Trap" },
	["4:F5"] = { "Air-Bubble Sniper" },
	["4:F6"] = { "Hair Soldier" },
	["4:F7"] = { "Heat-Seeking Bomb" },
	["4:D3"] = { "Bomb Minion" },
	["5:F1"] = { "Passione Lookout" },
	["5:F2"] = { "Shadow-Bound Stalker" },
	["5:D1"] = { "Passione Enforcer" },
	["5:F3"] = { "La Squadra Scout" },
	["5:F4"] = { "Aging Enforcer" },
	["5:D2"] = { "Frost Assassin" },
	["5:F5"] = { "Passione Enforcer" },
	["5:F6"] = { "Iron Ambusher" },
	["5:F7"] = { "Underground Ambusher" },
	["5:D3"] = { "Soul-Swap Shade" },
}

-- Difficulty rework. Normal Flags fight at the old Hard numbers; the extra
-- challenge after a clear comes from Torment levels shared across every map.
ActBattle.NormalFlagBaseline = 1.2
ActBattle.MaxTorment = 10

export type Torment = {
	level: number,
	-- Enemy HP and damage multiplier on top of the node's difficulty.
	statScale: number,
	-- Defence ring windows shrink toward 45%.
	defenseWindowScale: number,
	rules: Battle.EnemyRules,
	-- Multiplier on rare drop chances, and extra percentage points for Bizarre drops.
	dropChanceScale: number,
	bizarreBonusPp: number,
}

-- Torment 0 is the plain Normal fight. Each level adds 25% enemy stats and
-- tightens the defence ring; from 1 every heavy is block-only and jabs
-- increasingly are, so perfect-dodging everything stops working; from 4 heavy
-- windups can't be interrupted.
function ActBattle.torment(level: number?): Torment
	local tier = math.clamp(math.floor(level or 0), 0, ActBattle.MaxTorment)
	return {
		level = tier,
		statScale = 1 + 0.25 * tier,
		defenseWindowScale = math.max(0.45, 1 - 0.06 * tier),
		rules = if tier == 0 then {} else {
			blockOnlyHeavies = true,
			blockOnlyJabChance = math.min(0.5, 0.08 * tier),
			uninterruptibleHeavies = tier >= 4,
		},
		dropChanceScale = 1 + 0.15 * tier,
		bizarreBonusPp = 0.5 * tier,
	}
end

-- Scales a drop chance (0-100) for a Torment level; Bizarre drops also gain flat points.
function ActBattle.tormentDropChance(basePercent: number, level: number?, bizarre: boolean?): number
	local torment = ActBattle.torment(level)
	return math.min(100, basePercent * torment.dropChanceScale + (if bizarre then torment.bizarreBonusPp else 0))
end

-- Raid bosses keep Easy / Medium / Hard; boss heavies ask for more rings on harder settings.
export type RaidDifficulty = "Easy" | "Medium" | "Hard"
function ActBattle.raid(difficulty: RaidDifficulty): { statScale: number, rules: Battle.EnemyRules, defenseWindowScale: number }
	if difficulty == "Hard" then
		return { statScale = 1.45, defenseWindowScale = 0.8, rules = { bossHeavyChecks = 3, blockOnlyHeavies = true } }
	elseif difficulty == "Medium" then
		return { statScale = 1.2, defenseWindowScale = 0.9, rules = { bossHeavyChecks = 2 } }
	end
	return { statScale = 1, defenseWindowScale = 1, rules = { bossHeavyChecks = 1 } }
end

-- Maps the play option's difficulty multiplier (1 / 1.2 / 1.45) to a Raid setting.
function ActBattle.raidDifficulty(difficultyMult: number?): RaidDifficulty
	local mult = difficultyMult or 1
	return if mult >= 1.4 then "Hard" elseif mult >= 1.15 then "Medium" else "Easy"
end

-- Rare Stand Users: always on an origin's first two Act 1 Flags (first clear),
-- otherwise this chance per Flag fight.
ActBattle.RareEncounterChance = 0.08

local function pick<T>(random: () -> number, list: { T }): T
	return list[math.clamp(math.floor(random() * #list) + 1, 1, #list)]
end

-- Stands a generated grunt may carry: playable ones with a battle sheet.
-- `playable` comes from BuildCatalogData once the playable Stand pass lands;
-- until then every Stand with a sheet counts.
function ActBattle.gruntStands(storyPart: number?): { BuildCatalog.Stand }
	local all: { BuildCatalog.Stand } = {}
	local matching: { BuildCatalog.Stand } = {}
	for _, stand in BuildCatalog.Stands do
		if (stand :: any).playable == false or stand.sheetKey == nil then continue end
		table.insert(all, stand)
		if stand.storyPart == storyPart then table.insert(matching, stand) end
	end
	return if #matching > 0 then matching else all
end

export type GruntOptions = {
	storyPart: number,
	act: number,
	-- How many grunts. Each gets its own look (and Stand from Part 3 on).
	count: number,
	idPrefix: string,
	-- Labels to draw from; nil uses "Stand User" / "Thug".
	labels: { string }?,
	hp: number?,
	-- Light grunts hit softer (Act 1 openers).
	light: boolean?,
	diffScale: number?,
}

local fallbackEnemySprite: Assets.AssetKey = "OgreBrawlerIdle"
local gruntSprite: { Assets.AssetKey } = {
	"OgreBrawlerIdle", "OgreLookoutIdle", "JailThugIdle", "OgreKnifemanIdle", "HarborDuelistIdle",
}

local function spriteForPart(part: number): Assets.AssetKey
	return gruntSprite[part] or fallbackEnemySprite
end

-- A randomized 2D squad. Part 3 and later can also roll a separate Stand sprite.
function ActBattle.gruntSquad(random: () -> number, options: GruntOptions): { Battle.ActOpponent }
	local scale = options.diffScale or 1
	local act = options.act
	local stands = if options.storyPart >= 3 then ActBattle.gruntStands(options.storyPart) else {}
	local squad: { Battle.ActOpponent } = {}
	for i = 1, options.count do
		local stand = if #stands > 0 then pick(random, stands) else nil
		local labels = options.labels
		local base = if labels and #labels > 0 then labels[(i - 1) % #labels + 1] elseif stand then "Stand User" else "Thug"
		table.insert(squad, {
			id = `{options.idPrefix}_{i}`,
			label = if stand then `{base} ({stand.name})` else base,
			hp = math.max(1, math.round((options.hp or (20 + 7 * act)) * scale)),
			jabLabel = if stand then `{stand.name} Jab` else "Strike",
			heavyLabel = if stand then `{stand.name} Rush` else "Heavy Blow",
			jabPower = math.max(1, math.round((if options.light then 3 else math.max(5, 6 + 2 * act)) * scale)),
			heavyPower = math.max(1, math.round((if options.light then 5 else math.max(9, 11 + 3 * act)) * scale)),
			enemyTier = "Normal" :: Combat.EnemyTier,
			spriteKey = spriteForPart(options.storyPart),
			standId = if stand then stand.id else nil,
			standSpriteKey = if stand then stand.sheetKey else nil,
		})
	end
	return squad
end

-- Rolls a Rare Stand User for a Flag fight. Returns the opponent and its intro.
function ActBattle.rollRareEncounter(random: () -> number, storyPart: number, act: number, guaranteed: boolean,
	diffScale: number?): (Battle.ActOpponent?, string?)
	local pool = Encounters.RareStandUsers[storyPart]
	if not pool or #pool == 0 then return nil, nil end
	if not guaranteed and random() >= ActBattle.RareEncounterChance then return nil, nil end
	local entry = pick(random, pool)
	local scale = diffScale or 1
	local stand = if entry.standId then BuildCatalog.StandsById[entry.standId] else nil
	local opponent: Battle.ActOpponent = {
		id = entry.id, label = entry.label, jabLabel = entry.jabLabel, heavyLabel = entry.heavyLabel,
		heavyStatus = entry.heavyStatus, heavyBlockOnly = entry.heavyBlockOnly, enemyTier = entry.enemyTier, rare = true,
		standId = entry.standId, standSpriteKey = if stand then stand.sheetKey else nil,
		-- Tougher than a grunt, softer than the Flag's named foe: it shows up as
		-- an extra wave with no rest in between.
		hp = math.max(1, math.round((30 + 12 * act) * scale)),
		jabPower = math.max(1, math.round((5 + 2 * act) * scale)),
		heavyPower = math.max(1, math.round((10 + 3 * act) * scale)),
		spriteKey = spriteForPart(storyPart),
	}
	return opponent, entry.intro
end

function ActBattle.new(
	attempt: Attempt, origin: Save.Origin, level: number, stock: { [Combat.BeltItemId]: number },
	physicalBonus: number, focus: number, partner: Battle.ActCompanion?, random: () -> number, clock: () -> number,
	bonus: { power: number, maxHp: number, defense: number, speed: number }?,
	playerMoves: { MoveData.Move }?, standSpriteKey: Assets.AssetKey?, difficultyMult: number?, tormentLevel: number?,
	options: { companions: { Battle.ActCompanion }?, path: Map.FlagPath?, flagBoss: boolean?, joestar: boolean? }?
): Fight
	local route = Encounters.Routes[origin]
	local act, id = attempt.act or 1, attempt.nodeId
	local node = Progression.node(origin, act, id)
	-- Flags: Normal is the old Hard, and Torment stacks on it. Dungeons and the
	-- Castle are Raid bosses that keep Easy / Medium / Hard.
	local torment = ActBattle.torment(if node.kind == "Flag" then tormentLevel else 0)
	local raid = if node.kind ~= "Flag" then ActBattle.raid(ActBattle.raidDifficulty(difficultyMult)) else nil
	-- Act 1's authored opening Flags stay at their tuned numbers for new players.
	local opener = act == 1 and (id == "F1" or id == "F2")
	local diffScale = if raid then raid.statScale
		else math.max(difficultyMult or 1, if opener then 1 else ActBattle.NormalFlagBaseline) * torment.statScale
	local storyPart = Progression.part(origin, act).storyPart
	local legacy = act == 1 and (id == "F1" or id == "F2" or id == "D1")
	local waves: { { Battle.ActOpponent } } = {}
	local stageTag: Map.StageTag = node.stageTag or "Neutral"
	local stageAssetKey = node.stageAssetKey
	local function addSquad(baseGroup: { Battle.ActOpponent }, adds: { string }?, squadHp: number, light: boolean?)
		if not adds then return end
		for i, label in adds do
			table.insert(baseGroup, {
				id = `add_{storyPart}_{id}_{i}`,
				label = label,
				hp = math.max(1, math.round(squadHp * diffScale)),
				jabLabel = "Strike",
				heavyLabel = "Heavy Blow",
				jabPower = math.max(1, math.round((if light then 3 else math.max(5, 6 + 2 * act)) * diffScale)),
				heavyPower = math.max(1, math.round((if light then 5 else math.max(9, 11 + 3 * act)) * diffScale)),
				enemyTier = "Normal" :: Combat.EnemyTier,
			})
		end
	end
	if legacy then
		local firstId = id :: Map.ActOneNodeId
		for waveIdx, opp in route.waves[firstId] do
			local main = table.clone(opp)
			if diffScale ~= 1 then
				main.hp = math.max(1, math.round((main.hp or 46) * diffScale))
				main.jabPower = math.max(1, math.round((main.jabPower or 8) * diffScale))
				main.heavyPower = math.max(1, math.round((main.heavyPower or 15) * diffScale))
			end
			local group = { main }
			if id ~= "D1" or waveIdx == 1 then
				addSquad(group, SQUAD_ADDS[`{storyPart}:{id}`], 10, true)
			end
			table.insert(waves, group)
		end
		local stage = Starter.ActOneRoutes[origin].stages[firstId]
		stageTag, stageAssetKey = stage.tag, stage.assetKey
	else
		local function opponent(
			key: string, name: string, hp: number, heavy: string, multiplier: number,
			tier: Combat.EnemyTier?, silhouette: boolean?, jab: string?
		): Battle.ActOpponent
			-- Strip "/ <StandName>" suffix from doc labels (e.g. "Enya / Justice" -> "Enya").
			local cleanName = string.match(name, "^(.-)%s*/") or name
			return {
				id = key, label = cleanName, hp = math.max(1, math.round(hp * diffScale)), jabLabel = jab or "Quick Strike", heavyLabel = heavy,
				jabPower = math.max(1, math.round((8 + 2 * act) * diffScale)), heavyPower = math.max(1, math.round((14 + 3 * act) * multiplier * diffScale)),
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
			local w1 = { opponent(approach.id, approach.opponent, 28 + 9 * act, "Heavy Strike", 1, "Normal") }
			addSquad(w1, SQUAD_ADDS[`{storyPart}:{id}`], 20 + 6 * act)
			table.insert(waves, w1)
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
			local mainGroup = { opponent(key, node.opponent, 36 + 12 * act, "Heavy Strike", 1, tier) }
			local adds = SQUAD_ADDS[`{storyPart}:{id}`]
			if node.kind == "Flag" and adds then
				for _, grunt in ActBattle.gruntSquad(random, {
					storyPart = storyPart, act = act, count = #adds, labels = adds, idPrefix = `add_{storyPart}_{id}`,
					hp = 20 + 7 * act, diffScale = diffScale,
				}) do
					table.insert(mainGroup, grunt)
				end
			end
			table.insert(waves, mainGroup)
		end
	end
	local waveIntros: { [number]: string } = {}
	if node.kind == "Flag" and not (options and options.path) then
		local guaranteed = act == 1 and (id == "F1" or id == "F2") and attempt.mode == "FirstClear"
		local rareUser, intro = ActBattle.rollRareEncounter(random, storyPart, act, guaranteed, diffScale)
		if rareUser then
			table.insert(waves, { rareUser })
			waveIntros[#waves] = intro
		end
	end
	local path = if options then options.path else nil
	local weightedBossWave: number? = nil
	if path then
		local clash = ActBattle.gruntSquad(random, { storyPart = storyPart, act = act,
			count = if path == "HarderFight" then 3 else 2, idPrefix = "flag_clash", diffScale = (difficultyMult or 1) * torment.statScale })
		local intro: string? = nil
		if path == "RareEvent" then
			local rare, label = ActBattle.rollRareEncounter(random, storyPart, act, true, (difficultyMult or 1) * torment.statScale)
			if rare then clash, intro = { rare }, label end
		end
		if not (options and options.flagBoss) then
			waves, waveIntros = { clash }, {}
			waveIntros[1] = intro
		else
			table.insert(waves, 1, clash)
			local intros: { [number]: string } = {}
			for index, text in waveIntros do intros[index + 1] = text end
			intros[1] = intro
			waveIntros = intros
			weightedBossWave = #waves
			local last = waves[#waves]
			local boss = table.clone(last[1])
			boss.enemyTier = "Boss"
			last[1] = boss
		end
	end
	for _, group in waves do
		for index, authored in group do
			if authored.spriteKey and not authored.appearance then continue end
			local enemy = table.clone(authored)
			enemy.spriteKey, enemy.appearance = enemy.spriteKey or spriteForPart(storyPart), nil
			group[index] = enemy
		end
	end
	local companions: { Battle.ActCompanion } = {}
	for _, entry in (if options and options.companions then options.companions elseif partner then { partner } else {}) do
		if not (legacy and id == "D1" and entry.label == route.recruit.label) then table.insert(companions, entry) end
	end
	local battle = Battle.newActEncounter(attempt.battleId, {
		level = level, opponent = waves[1][1], opponents = waves[1], stock = stock,
		physicalBonus = physicalBonus, focus = focus, companions = companions,
		act = act, stageTag = if not legacy and stageTag == "Night" then "Night" else nil, bonus = bonus,
		playerMoves = playerMoves, standSpriteKey = standSpriteKey,
		enemyRules = if raid then raid.rules elseif torment.level > 0 then torment.rules else nil,
		defenseWindowScale = if raid then raid.defenseWindowScale elseif torment.level > 0 then torment.defenseWindowScale else nil,
	}, random, clock)
	battle.joestarRetreat = node.kind == "Flag" and options ~= nil and options.joestar == true
	return {
		attempt = attempt, origin = origin, startingStock = stock, retreated = false, contributed = false,
		waves = waves, waveIndex = 1, weightedBossWave = weightedBossWave, isCastle = node.kind == "Castle",
		stageTag = stageTag, stageAssetKey = stageAssetKey, waveIntros = waveIntros, tormentLevel = torment.level,
		battle = battle,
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
	local act, id = fight.attempt.act or 1, fight.attempt.nodeId
	local yen, levels = 0, 0
	if outcome == "Victory" then
		if act == 1 and (id == "F1" or id == "F2" or id == "D1") then
			local firstYen = Encounters.FirstClearYen[id :: Map.ActOneNodeId]
			yen, levels = if first then firstYen else math.floor(firstYen / 2), if first then 1 else 0
		else
			local node = Progression.node(fight.origin, act, id)
			local rewards = Economy.computeNodeRewards(act, node.kind, id, fight.attempt.mode)
			yen, levels = rewards.yen, rewards.xpLevels
		end
	end
	return {
		attempt = fight.attempt,
		outcome = if fight.retreated then "Retreat" elseif outcome == "Victory" then "Clear" else "Defeat",
		yen = yen, levels = levels,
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
		Battle.startNextWaveGroup(fight.battle, fight.waves[fight.waveIndex], fight.waveIndex,
			if fight.waveIntros then fight.waveIntros[fight.waveIndex] else nil)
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
