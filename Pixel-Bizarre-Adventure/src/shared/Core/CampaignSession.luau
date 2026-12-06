--!strict

local Hub = require("../Contracts/HubTypes")
local Assets = require("../Contracts/AssetManifest")
local Combat = require("../Contracts/CombatTypes")
local Remote = require("../Contracts/RemoteContract")
local Save = require("../Contracts/SaveTypes")
local Progress = require("./TutorialProgress")
local Profile = require("./CampaignProfile")
local ActBattle = require("./CampaignActBattle")
local Starter = require("../Data/CampaignStarter")
local Map = require("../Contracts/MapTypes")
local Progression = require("./CampaignProgression")
local Stats = require("./CharacterStats")
local Campaign = require("../Data/CampaignPartsData")
local Companions = require("../Data/CompanionCatalog")
local Battle = require("./BlackSabbathBattle")
local Lineage = require("./SuccessionProfile")
local BuildCatalog = require("../Data/BuildCatalogData")
local Economy = require("./Phase4Economy")
local Phase4 = require("./Phase4Profile")
local Inventory = require("../Contracts/InventoryTypes")
local Item = require("../Contracts/ItemInstanceTypes")
local Bloodlines = require("./BloodlineRoll")
local FlagRun = require("./FlagRunSession")
local LoadoutValidator = require("./LoadoutValidator")

export type Store = {
	load: (number) -> (unknown, boolean),
	-- A nil transform result cancels the transaction. The boolean reports storage availability.
	update: (number, (unknown) -> { [string]: unknown }?) -> (unknown, boolean),
}

type IdentityChange = { read field: "bloodline" | "guild", read value: string? }
type GearChange = { read slot: Inventory.GearSlot, read entryId: string? }
type Lease = { sessionId: string, expiresAt: number }
type Record = {
	profile: Profile.Profile,
	tutorial: Save.Profile,
	lease: Lease?,
	writeRevision: number,
	tacticalBreadth: boolean,
	devTechnique: string?,
	devPhysical: number,
	devFocus: number,
	phase4: Phase4.Saved?,
	bloodline: string?,
	cosmeticBloodline: string?,
	guild: string?,
	name: string?,
}
type State = {
	sessionId: string,
	revision: number,
	destination: Profile.Destination,
	record: Record,
	fight: ActBattle.Fight?,
	finishedBattles: { [string]: Remote.ActBattleResponse },
	settleAfter: number,
	fullRoute: boolean,
	-- The Act picked in the Part carousel for this session.
	selectedAct: number?,
	flagRun: FlagRun.Run?,
	flagFightId: string?,
	flagPath: Map.FlagPath?,
	flagSupply: Map.SupplyChoice?,
	retreatUsed: boolean?,
	traffic: Map.TrafficOffer?,
	trafficClickAt: number?,
	trafficWindow: number?,
	pendingDrops: { string }?,
	tormentLevel: number?,
	releaseMode: boolean,
}

local LEASE_SECONDS = 180
local RENEW_BEFORE_SECONDS = 90

local function decode(value: unknown): Record?
	local tutorial = Progress.decode(value)
	if not tutorial then return nil end
	local raw: { [string]: unknown } = if type(value) == "table" then value :: { [string]: unknown } else {}
	local profile = Profile.decode(raw.campaign)
	local storedRevision = raw.campaignWriteRevision
	local writeRevision = if storedRevision == nil then 0 else storedRevision
	if not profile or type(writeRevision) ~= "number" or writeRevision < 0 or writeRevision >= 2 ^ 53
		or writeRevision % 1 ~= 0 then return nil end
	local lease: Lease? = nil
	if raw.campaignLease ~= nil then
		if type(raw.campaignLease) ~= "table" then return nil end
		local fields = raw.campaignLease :: { [string]: unknown }
		local id, expiresAt = fields.sessionId, fields.expiresAt
		if type(id) ~= "string" or type(expiresAt) ~= "number" or not (expiresAt >= 0 and expiresAt < 2 ^ 53) then return nil end
		lease = { sessionId = id, expiresAt = expiresAt }
	end
	local economy = if raw.phase4 ~= nil then Phase4.decode(raw) else nil
	local _, lineage = Lineage.decodeRow(raw)
	local devBuild = if type(raw.devBuild) == "table" then raw.devBuild :: { [string]: unknown } else nil
	local devTech = if devBuild and type(devBuild.technique) == "string" and devBuild.technique ~= "" then devBuild.technique else nil
	local devPhys = if devBuild and type(devBuild.physical) == "number" then math.clamp(math.floor(devBuild.physical), 0, 20) else 0
	local devFoc = if devBuild and type(devBuild.focus) == "number" then math.clamp(math.floor(devBuild.focus), 0, 20) else 0
local identity: { [string]: unknown } = if type(raw.characterIdentity) == "table" then raw.characterIdentity :: { [string]: unknown } else {}
	return {
		bloodline = Bloodlines.known(raw.bloodline), cosmeticBloodline = Bloodlines.known(identity.bloodlineId), guild = if type(raw.guild) == "string" then raw.guild else nil,
		name = if type(identity.firstName) == "string" then identity.firstName else nil,
		profile = profile, tutorial = tutorial, lease = lease, writeRevision = writeRevision,
		tacticalBreadth = lineage ~= nil and (lineage.ranks.tactical_breadth or 0) > 0,
		devTechnique = devTech,
		devPhysical = devPhys,
		devFocus = devFoc, phase4 = if economy then economy.phase4 else nil,
	}
end

local function slotLimit(record: Record, origin: Save.Origin): number
	-- Until personal Stands are persisted, the Stand origin reserves its Stand budget.
	return LoadoutValidator.limit(origin == "Part1_Hamon", record.tacticalBreadth)
end

local function currentFight(state: State): ActBattle.Fight?
	local pending = state.record.profile.actOne.pending
	local fight = state.fight
	return if pending and fight and pending.battleId == fight.attempt.battleId then fight else nil
end

local function clearsFor(profile: Profile.Profile, act: number): { [Map.NodeId]: boolean }
	return Progression.clears(profile.progression, profile.actOne.clears, act)
end

local function partFinished(profile: Profile.Profile, act: number): boolean
	return clearsFor(profile, act).Castle == true
end

-- The Act the map opens on: the Part picked this session while it is still
-- open and unfinished, otherwise the earliest unfinished open Part.
local function chooseAct(profile: Profile.Profile, selected: number?, origin: Save.Origin?): number
	local first = profile.actOne.clears
	-- A Part the player picked opens even when it is finished, so cleared
	-- Parts can be replayed.
	if selected and Progression.unlocked(profile.progression, first, selected, origin) then
		return selected
	end
	local current = Progression.currentAct(profile.progression, first, origin)
	for act = 1, current do
		if Progression.unlocked(profile.progression, first, act, origin) and not partFinished(profile, act) then return act end
	end
	return if selected and Progression.unlocked(profile.progression, first, selected, origin) then selected else current
end

local function routeMap(profile: Profile.Profile, origin: Save.Origin, act: number): Hub.Scene
	local part = Progression.part(origin, act)
	local clears = clearsFor(profile, act)
	local nodes: { Map.NodeView } = {}
	for i, node in part.nodes do
		local previous = part.nodes[i - 1]
		local cleared = clears[node.id] == true
		local allowed = previous == nil or clears[previous.id] == true
		local stage = if act == 1 and (node.id == "F1" or node.id == "F2" or node.id == "D1")
			then Starter.ActOneRoutes[origin].stages[node.id :: Map.ActOneNodeId] else nil
		local view: Map.NodeView = {
			id = node.id, label = if stage then stage.label else node.location,
			stageTag = if stage then stage.tag else node.stageTag or "Neutral",
			stageAssetKey = if stage then stage.assetKey else node.stageAssetKey,
			prerequisites = if previous then { previous.id } else {},
			state = if cleared then "Cleared" else if allowed then "Available" else "Locked",
			playOptions = if allowed then { ActBattle.option(node.id, cleared, act) } else {},
		}
		table.insert(nodes, view)
	end
	return { kind = "ActMap", map = { act = act, part = part.storyPart, nodes = nodes } }
end

-- The Part carousel, in story order (Part 1 to Part 5).
local function partsView(profile: Profile.Profile, origin: Save.Origin?, fullRoute: boolean): { Hub.PartView }
	local views: { Hub.PartView } = {}
	for _, part in Campaign.Parts do
		local act = if origin then Progression.actForPart(origin, part.storyPart) else nil
		local open = act ~= nil and Progression.unlocked(profile.progression, profile.actOne.clears, act, origin)
			and (fullRoute or act == 1)
		local clears = if act then clearsFor(profile, act) else {}
		local cleared = 0
		for _, node in part.nodes do if clears[node.id] then cleared += 1 end end
		local castleNode = part.nodes[#part.nodes]
		local view: Hub.PartView = {
			part = part.storyPart, act = act or 0, title = part.title,
			state = if not open then "Locked" elseif clears.Castle then "Cleared" else "Available",
			requirement = if open or not origin or not act then (if origin then nil else "Finish the tutorial")
				elseif not fullRoute then "Coming soon" else Progression.requirement(origin, act),
			clearedNodes = cleared, totalNodes = #part.nodes, castleCleared = clears.Castle == true,
			stageAssetKey = castleNode.stageAssetKey,
		}
		table.insert(views, view)
	end
	return views
end

-- The Part furthest along among the unfinished open ones; ties go to the last played.
local function focusPart(profile: Profile.Profile, origin: Save.Origin?): number?
	if not origin then return nil end
	local first = profile.actOne.clears
	local best, bestCount = nil :: number?, -1
	local last = profile.progression.lastAct
	for act = 1, Progression.currentAct(profile.progression, first, origin) do
		if not Progression.unlocked(profile.progression, first, act, origin) or partFinished(profile, act) then continue end
		local count = 0
		for _ in clearsFor(profile, act) do count += 1 end
		if count > bestCount or (count == bestCount and act == last) then
			best, bestCount = act, count
		end
	end
	local act = best or Progression.currentAct(profile.progression, first, origin)
	return Progression.part(origin, act).storyPart
end

local function partyView(record: Record): Hub.PartyView
	local profile, tutorial = record.profile, record.tutorial
	local level = Profile.level(profile)
	local act = Progression.currentAct(profile.progression, profile.actOne.clears, tutorial.origin)
	local roster: { Hub.CompanionCardView } = {}
	for _, id in Profile.ownedCompanions(profile, tutorial) do
		local entry = Companions.ById[id]
		local abilities: { Hub.CompanionAbilityView } = {}
		for _, ability in entry.abilities do
			table.insert(abilities, { name = ability.name, detail = ability.detail, target = ability.target })
		end
		local offense = 2 * level + 4 * act
		table.insert(roster, {
			companionId = id, label = entry.label, rarity = entry.rarity, storyPart = entry.storyPart,
			description = entry.description, spriteKey = entry.spriteKey, abilities = abilities,
			stats = {
				maxHp = math.floor((42 + 3 * level) * entry.hpScale),
				power = math.max(1, math.floor(offense * entry.powerScale)),
				speed = entry.speed,
			},
		})
	end
	local rank: { [string]: number } = {}
	local rarityOrder: { Companions.Rarity } = Companions.RarityOrder
	for index, rarity in rarityOrder do rank[rarity] = index end
	table.sort(roster, function(a: Hub.CompanionCardView, b: Hub.CompanionCardView): boolean
		if rank[a.rarity] ~= rank[b.rarity] then return rank[a.rarity] < rank[b.rarity] end
		return a.label < b.label
	end)
	return {
		roster = roster, members = Profile.partyMembers(profile, tutorial), maxMembers = Companions.PartySlots,
		fightingMembers = Companions.PartySlots, legality = if tutorial.tutorialCompleted then { canUse = true }
			else { canUse = false, disabledReason = "Finish the tutorial first." },
	}
end

local function combatStats(record: Record, act: number): (number, number, Stats.Bonus)
	local profile = record.profile
	local level = Profile.level(profile)
	local physical, focus, defense = Economy.starterGearStats(level, profile.gear.Weapon, profile.gear.Head)
	local bonus = Stats.combatBonus(level, act, profile.stats, defense)
	local economy = record.phase4
	if economy then
		for id in economy.equippedGear do
			local gear = economy.items[id]
			if not gear then continue end
			local stats = Economy.equippedStats(gear)
			local special = stats.Special or 0
			physical += (stats.Physical or 0) - special
			focus += stats.Focus or 0
			bonus.power += special
			bonus.maxHp += stats.Health or 0
			bonus.defense += stats.Defense or 0
			bonus.speed += stats.Speed or 0
		end
	end
	return physical + record.devPhysical, focus + record.devFocus, bonus
end

local function statsView(record: Record, origin: Save.Origin?): Hub.StatsView
	local profile = record.profile
	local level = Profile.level(profile)
	local unspent = Stats.unspent(level, profile.stats)
	local act = Progression.currentAct(profile.progression, profile.actOne.clears, origin)
	local physical, focus, bonus = combatStats(record, act)
	return {
		level = level, pointsPerLevel = Stats.PointsPerLevel, cap = Stats.Cap, unspent = unspent,
		spent = table.clone(profile.stats), bonus = bonus,
		fight = Stats.fight(level, act, physical, focus, bonus),
		spendLegality = if unspent > 0 then { canUse = true } else { canUse = false, disabledReason = "No points left. Each level gives 3." },
		resetLegality = if Stats.total(profile.stats) > 0 then { canUse = true } else { canUse = false, disabledReason = "No points spent yet." },
	}
end

local function companions(record: Record): { Battle.ActCompanion }
	local result: { Battle.ActCompanion } = {}
	for _, id in Profile.partyMembers(record.profile, record.tutorial) do
		local entry = Companions.ById[id]
		if entry then
			local sprite: Assets.AssetKey = entry.spriteKey or "CompanionIdle"
			table.insert(result, { companionId = id, label = entry.label, spriteKey = sprite,
				hpScale = entry.hpScale, powerScale = entry.powerScale, speed = entry.speed })
		end
	end
	return result
end



local function scene(state: State): Hub.Scene
	local fight = currentFight(state)
	if fight then return { kind = "ActEncounter", encounter = ActBattle.encounter(fight) } end
	local record = state.record
	local profile = record.profile
	if state.flagRun and state.flagRun.phase ~= "Complete" and profile.actOne.result then
		profile = table.clone(profile)
		profile.actOne = table.clone(profile.actOne)
		profile.actOne.result = nil
	end
	local base = Profile.scene(profile, record.tutorial, state.destination)
	local economy = record.phase4
	if base.kind == "Hub" and economy then
		local ids: { string } = {}
		for id in economy.items do table.insert(ids, id) end
		table.sort(ids)
		for _, id in ids do
			local item: Item.ItemInstance = economy.items[id]
			local known = Starter.Items[item.familyId]
			local display: Inventory.ItemDisplay = if known then known.display else { itemId = item.familyId, label = item.familyId, description = "", iconKey = nil }
			local lines: { string } = {}
			for stat, value in Economy.equippedStats(item) do table.insert(lines, string.format("%+g %s", value, stat)) end
			table.sort(lines)
			table.insert(base.inventory.entries, {
				kind = "Gear" :: "Gear", entryId = id, item = display, slot = item.slot, tier = item.tier,
				rarity = item.rarity, baseStatLines = lines, equipLegality = { canUse = true :: true },
			})
			if economy.equippedGear[id] then
				for _, slot in base.inventory.gear do
					if slot.slot == item.slot then slot.entryId = id; break end
				end
			end
		end
	end
	if state.fullRoute and base.kind == "ActMap" then
		local origin = assert(record.tutorial.origin)
		return routeMap(record.profile, origin, chooseAct(record.profile, state.selectedAct, origin))
	end
	return base
end

local function snapshot(state: State): Hub.CampaignSnapshot
	local record = state.record
	local origin = record.tutorial.origin
	local loadout = if origin then LoadoutValidator.view(record.profile.equippedLoadout, origin, slotLimit(record, origin),
		record.profile.starterStand, record.devTechnique or record.profile.learnedTechnique) else nil
	if loadout then
		local owned: { string } = {}
		for id in record.profile.ownedStands or {} do table.insert(owned, id) end
		table.sort(owned)
		loadout.ownedStands = owned
		if state.releaseMode then loadout.starterStandReady = false end
	end
	local runView = if state.flagRun then FlagRun.view(state.flagRun) else nil
	local fight = currentFight(state)
	if runView and fight and fight.weightedBossWave and fight.waveIndex >= fight.weightedBossWave then
		runView.progress = runView.targetProgress
		runView.bossActive = true
	end
	return {
		flagRun = runView,
		traffic = if state.traffic then table.clone(state.traffic) else nil,
		sessionId = state.sessionId, revision = state.revision,
		character = {
			appearance = record.profile.appearance,
			appearanceSprites = Profile.appearanceSprites(record.profile.appearance),
			tutorialCompleted = record.tutorial.tutorialCompleted,
			origin = record.tutorial.origin,
			level = Profile.level(record.profile), yen = record.profile.yen,
		},
		scene = scene(state),
		companion = ActBattle.companion(record.tutorial.origin, record.profile.actOne),
		parts = partsView(record.profile, record.tutorial.origin, state.fullRoute),
		focusPart = focusPart(record.profile, record.tutorial.origin),
		party = partyView(record),
		stats = statsView(record, origin),
		loadout = loadout,
		tormentUnlocked = record.profile.tormentUnlocked or 0,
	}
end

local function reject(code: Remote.CampaignErrorCode, message: string, state: State?): Remote.CampaignResponse
	return { ok = false, code = code, message = message, snapshot = if state then snapshot(state) else nil }
end

local function new(
		store: Store, clock: () -> number, makeId: () -> string, battleClock: (() -> number)?, random: (() -> number)?,
	bridge: Progression.Bridge?, releaseMode: boolean?,
	worldBoss: { read hit: (number, number) -> (), read reward: (number, string) -> string?, read acknowledge: (number, string) -> () }?, dungeonSegments: boolean?
)
	local sessions: { [number]: State } = {}
	local battleNow = battleClock or clock
	local roll = random or function() return math.random() end

	local function transact(
		userId: number, id: string, operation: "Acquire" | "Renew" | "Write" | "Release",
		profile: Profile.Profile?, expectedWriteRevision: number?, gearChange: GearChange?, identityChange: IdentityChange?
	): (Record?, Remote.CampaignErrorCode, Record?)
		local rejection: Remote.CampaignErrorCode = "SaveUnavailable"
		local newerRecord: Record? = nil
		local committed, available = store.update(userId, function(value)
			rejection = "SaveUnavailable"
			newerRecord = nil
			local record = decode(value)
			if not record then return nil end
			local now = clock()
			local lease = record.lease
			local ownsLease = lease ~= nil and lease.sessionId == id
			if operation == "Acquire" then
				if lease and not ownsLease and lease.expiresAt > now then
					rejection = "ProfileLocked"
					return nil
				end
			elseif not ownsLease or (operation ~= "Release" and assert(lease).expiresAt <= now) then
				rejection = "ProfileLocked"
				return nil
			end
			if operation == "Write" and record.writeRevision ~= expectedWriteRevision then
				rejection = "StaleRevision"
				newerRecord = record
				return nil
			end

			local raw: { [string]: unknown } = if type(value) == "table" then table.clone(value :: { [string]: unknown }) else {}
			raw.version = record.tutorial.version
			raw.tutorialCompleted = record.tutorial.tutorialCompleted
			raw.origin = record.tutorial.origin
			if identityChange then raw[identityChange.field] = identityChange.value end
			if gearChange then
				local phase = record.phase4
				local entryId = gearChange.entryId
				if not phase or (entryId and (not phase.items[entryId] or phase.items[entryId].slot ~= gearChange.slot)) then
					rejection = "IllegalAction"
					return nil
				end
				local nextPhase = table.clone(phase)
				nextPhase.equippedGear = table.clone(phase.equippedGear)
				for itemId in phase.equippedGear do
					local item = phase.items[itemId]
					if item and item.slot == gearChange.slot then nextPhase.equippedGear[itemId] = nil end
				end
				if entryId then nextPhase.equippedGear[entryId] = true end
				nextPhase.revision += 1
				raw.phase4 = nextPhase
			end
			if profile then
				-- Patch only campaign-owned fields on the current row, including its shared wallet.
				local current = raw.campaign
				local campaign: { [string]: unknown } =
					if type(current) == "table" then table.clone(current :: { [string]: unknown }) else {}
				campaign.version = profile.version
				campaign.appearance = profile.appearance
				campaign.yen = profile.yen
				campaign.stock = profile.stock
				campaign.gear = profile.gear
				campaign.belt = profile.belt
				campaign.actOne = profile.actOne
				campaign.progression = profile.progression
				campaign.party = profile.party
				campaign.stats = Stats.withinBudget(Profile.level(profile), profile.stats)
				campaign.equippedLoadout = profile.equippedLoadout
				campaign.starterStand = profile.starterStand
				campaign.ownedStands = profile.ownedStands
				campaign.tormentUnlocked = profile.tormentUnlocked
				campaign.learnedTechnique = profile.learnedTechnique
				campaign.lastDrops = profile.lastDrops
				campaign.trafficClaimedAt = profile.trafficClaimedAt
				campaign.worldBossClaimId = profile.worldBossClaimId
				campaign.devLevelOverride = profile.devLevelOverride
				raw.campaign = campaign
			elseif raw.campaign == nil then
				raw.campaign = record.profile
			end
			raw.campaignWriteRevision = if operation == "Write" then record.writeRevision + 1 else record.writeRevision
			raw.campaignLease = if operation == "Release" then nil else { sessionId = id, expiresAt = now + LEASE_SECONDS }
			return raw
		end)
		if not available then return nil, "SaveUnavailable", nil end
		return if committed then decode(committed) else nil, rejection, newerRecord
	end

	local function replaceRecord(state: State, record: Record)
		local previousLife = state.record.profile.progression.lifeId
		local progression = record.profile.progression
		if previousLife ~= progression.lifeId and progression.starterPurseRank ~= nil then
			state.destination = "Hub"
			state.fight = nil
			state.finishedBattles = {}
			state.flagRun = nil
			state.pendingDrops = nil
			state.traffic = nil
		end
		if record.writeRevision ~= state.record.writeRevision
			or record.tutorial.tutorialCompleted ~= state.record.tutorial.tutorialCompleted
			or record.tutorial.origin ~= state.record.tutorial.origin
			or record.tacticalBreadth ~= state.record.tacticalBreadth
			or record.devTechnique ~= state.record.devTechnique
			or record.devPhysical ~= state.record.devPhysical
			or record.devFocus ~= state.record.devFocus
			or (if record.phase4 then record.phase4.revision else 0) ~= (if state.record.phase4 then state.record.phase4.revision else 0) then
			state.revision += 1
		end
		state.record = record
		if state.flagRun and state.flagFightId and record.profile.actOne.pending
			and record.profile.actOne.pending.battleId == state.flagFightId then
			state.flagRun.phase = "Fighting"
		end
	end

	local function drain(userId: number, state: State): boolean
		local existing = state.record.profile.progression
		local pending = existing.pending
		local event = pending or existing.deferredCastleClear
		if not event then return true end
		if not bridge then return false end
		-- Avoid retrying legacy clears while their earlier Castles are still open.
		if not pending and not Progression.unlocked(existing, state.record.profile.actOne.clears, event.act, state.record.tutorial.origin) then return true end
		local outcome = bridge.apply(userId, event)
		if outcome ~= "Applied" and (outcome ~= "OutOfOrder" or not pending) then return false end

		local profile = table.clone(state.record.profile)
		profile.progression = table.clone(existing)
		if pending then
			profile.progression.pending = nil
			-- The earlier build let players enter later Castles before qualifying.
			-- Keep a victory and its paid battle rewards. A premature wipe costs
			-- no recovery because the player was not eligible for that Castle.
			if outcome == "OutOfOrder" and event.outcome == "Clear" then
				profile.progression.deferredCastleClear = event
			end
		else
			profile.progression.deferredCastleClear = nil
		end
		local saved, _, newer = transact(userId, state.sessionId, "Write", profile, state.record.writeRevision)
		if saved then
			replaceRecord(state, saved)
			return not pending or drain(userId, state)
		end
		if newer then
			replaceRecord(state, newer)
			-- A terminal wipe may already have replaced the campaign with an heir.
			local progress = newer.profile.progression
			return progress.pending == nil and progress.deferredCastleClear == nil
		end
		return false
	end

	local function settle(userId: number, state: State, retry: boolean): Hub.CampaignSnapshot?
		local fight = state.fight
		if not fight then return nil end
		local result = ActBattle.result(fight)
		if not result then return nil end
		local run = state.flagRun
		local inRun = run ~= nil and run.phase == "Fighting"
		local won = result.outcome == "Clear"
		local path = state.flagPath
		local intermediate = inRun and path ~= nil and won and not FlagRun.reachesBoss(assert(run), path)
		if intermediate then result.yen, result.levels = 0, 0 end
		local saved = state.record.profile.actOne.result
		if not saved or saved.attempt.battleId ~= fight.attempt.battleId then
			if not retry or not currentFight(state) or battleNow() < state.settleAfter then return nil end
			local profile = table.clone(state.record.profile)
			local progress = table.clone(profile.actOne)
			progress.pending = nil
			progress.result = result
			local attempt = result.attempt
			local act, id = attempt.act or 1, attempt.nodeId
			local first = attempt.mode == "FirstClear"
			profile.progression = table.clone(profile.progression)
			if won and first and not intermediate then
				local clears = table.clone(clearsFor(profile, act))
				clears[id] = true
				if act == 1 then
					progress.clears = clears
				else
					profile.progression.clears = table.clone(profile.progression.clears)
					profile.progression.clears[tostring(act)] = clears
				end
			end
			if bridge and attempt.lifeId and first and not intermediate
				and (result.outcome == "Clear" or (id == "Castle" and result.outcome == "Defeat")) then
				profile.progression.pending = {
					lifeId = attempt.lifeId, battleId = attempt.battleId, act = act, part = Progression.part(fight.origin, act).storyPart,
					nodeId = id, outcome = result.outcome :: "Clear" | "Defeat",
					kitId = if fight.contributed then attempt.kitId else nil, years = Progression.years(id),
				}
			end
			profile.actOne = progress
			profile.yen += result.yen
			profile.stock = table.clone(profile.stock)
			if won and not intermediate then
				local part = Progression.part(fight.origin, act).storyPart
				local node = Progression.node(fight.origin, act, id)
				if node.kind == "Flag" then
					local curU = profile.tormentUnlocked or 0
					if curU == 0 then
						profile.tormentUnlocked = 1
					elseif state.tormentLevel and state.tormentLevel >= curU and curU < ActBattle.MaxTorment then
						profile.tormentUnlocked = curU + 1
					end
				end
				if not state.pendingDrops then
					local firstArrow = fight.origin == "Part3_Stand" and not profile.starterStand
						and (profile.stock["stand-arrow:3"] or 0) == 0
					state.pendingDrops = Economy.rollCampaignDrops(part, node.kind, first, state.tormentLevel or 0, firstArrow, roll)
				end
				profile.lastDrops = state.pendingDrops
				for _, drop in assert(state.pendingDrops) do
					profile.stock[drop] = (profile.stock[drop] or 0) + 1
				end
			else
				profile.lastDrops = nil
			end
			for _, entryId in profile.belt do
				local itemId = Starter.Items[entryId].beltItemId
				if itemId then
					local spent = (fight.startingStock[itemId] or 0) - (fight.battle.stock[itemId] or 0)
					profile.stock[entryId] = math.max(0, (profile.stock[entryId] or 0) - spent)
				end
			end
			local record, _, newerRecord = transact(userId, state.sessionId, "Write", profile, state.record.writeRevision)
			if not record then
				if newerRecord then replaceRecord(state, newerRecord) end
				state.settleAfter = battleNow() + 2
				return nil
			end
			replaceRecord(state, record)
		end
		if not drain(userId, state) then return nil end
		if inRun and state.flagRun == run then
			local actor = fight.battle.actors.player.view
			FlagRun.endFight(assert(run), assert(path), won, actor.hp, actor.resolve)
		end
		state.pendingDrops = nil
		local campaign = snapshot(state)
		state.finishedBattles[fight.attempt.battleId] = { ok = true, snapshot = ActBattle.snapshot(fight), campaignSnapshot = campaign }
		state.fight = nil
		state.settleAfter = 0
		return campaign
	end

	local function adoptLoadedRow(userId: number, state: State, value: unknown): Remote.CampaignResponse?
		local record = decode(value)
		if not record then return reject("SaveUnavailable", "Could not refresh this campaign profile.", nil) end
		local lease = record.lease
		if not lease or lease.sessionId ~= state.sessionId or lease.expiresAt <= clock() then
			sessions[userId] = nil
			return reject("ProfileLocked", "Campaign session expired. Refresh to reconnect.", nil)
		end
		local previous = state.record
		if record.writeRevision >= previous.writeRevision and (not previous.tutorial.tutorialCompleted or record.tutorial.tutorialCompleted)
			and (not previous.tutorial.origin or previous.tutorial.origin == record.tutorial.origin) then
			replaceRecord(state, record)
		end
		return nil
	end

	local sources: { Map.TrafficSource } = { "GoldenCar", "GoldenTrain", "DiamondCar", "DiamondTrain" }
	local function refreshTraffic(userId: number, state: State)
		local seconds = clock()
		local window = seconds - seconds % 20
		if state.trafficWindow == window then
			if state.traffic and state.traffic.expiresAt <= seconds then state.traffic = nil end
			return
		end
		state.traffic, state.trafficWindow, state.trafficClickAt = nil, window, nil
		local kind = scene(state).kind
		if (kind ~= "Hub" and kind ~= "ActMap") or seconds >= window + 12
			or (state.record.profile.trafficClaimedAt or -1) >= window then return end
		local source = sources[(window // 20 + userId) % #sources + 1]
		state.traffic = { id = makeId(), source = source, expiresAt = window + 12, clicks = 0,
			requiredClicks = if source == "DiamondCar" or source == "DiamondTrain" then 3 else 1 }
	end

	local function get(userId: number): Remote.CampaignResponse
		local state = sessions[userId]
		if not state then
			local id = makeId()
			local record, code = transact(userId, id, "Acquire")
			if not record then return reject(code, "Could not open this campaign profile. Try again.", nil) end
			local opened: State = {
				sessionId = id, revision = 1, record = record,
				destination = if record.profile.actOne.pending then "ActMap" else "Hub",
				finishedBattles = {}, settleAfter = 0, fullRoute = bridge ~= nil, releaseMode = releaseMode == true,
			}
			state = opened
			sessions[userId] = opened
		else
			local value, available = store.load(userId)
			local rejected = if available then adoptLoadedRow(userId, state, value)
				else reject("SaveUnavailable", "Could not refresh this campaign profile.", nil)
			if rejected then return rejected end
		end
		local settled = settle(userId, state, true)
		if not settled and not state.fight then drain(userId, state) end
		refreshTraffic(userId, state)
		return { ok = true, snapshot = settled or snapshot(state) }
	end

	-- Adopt an already-committed UpdateAsync row directly so Roblox's 4-second
	-- GetAsync read cache cannot hide live dev workbench edits from the session.
	local function syncRow(userId: number, value: unknown): Remote.CampaignResponse
		local state = sessions[userId]
		if not state then return get(userId) end
		local rejected = adoptLoadedRow(userId, state, value)
		if rejected then return rejected end
		local settled = settle(userId, state, true)
		if not settled and not state.fight then drain(userId, state) end
		refreshTraffic(userId, state)
		return { ok = true, snapshot = settled or snapshot(state) }
	end

	local function submit(userId: number, incoming: Remote.CampaignActionRequest): Remote.CampaignResponse
		local state = sessions[userId]
		if not state then return reject("NotReady", "Open the campaign first.", nil) end
		if assert(state.record.lease).expiresAt <= clock() then
			sessions[userId] = nil
			return reject("ProfileLocked", "Campaign session expired. Refresh to reconnect.", nil)
		end
		if state.sessionId ~= incoming.sessionId or state.revision ~= incoming.expectedRevision then
			return reject("StaleRevision", "Campaign state changed. Try again.", state)
		end

		if not drain(userId, state) then
			return reject("SaveUnavailable", "Progression is still saving. Try again.", state)
		end
		if state.revision ~= incoming.expectedRevision then return reject("StaleRevision", "Refresh the committed progression.", state) end
		local translated: Remote.CampaignActionRequest? = nil
		local selectedPath: Map.FlagPath? = nil
		local supply: Map.SupplyChoice? = nil
		local continuation: FlagRun.Run? = nil
		local run = state.flagRun
		if incoming.kind == "ChooseFlagPath" then
			if not run or run.id ~= incoming.runId or not FlagRun.canChoose(run, incoming.path)
				or (incoming.path == "SupplyCache") ~= (incoming.supply ~= nil) then
				return reject("IllegalAction", "Choose a path for the active Flag.", state)
			end
			selectedPath, supply = incoming.path, incoming.supply
			translated = { kind = "StartNode" :: "StartNode", sessionId = state.sessionId, expectedRevision = state.revision,
				nodeId = run.nodeId, playOptionId = run.optionId }
		elseif incoming.kind == "ContinueFlagRun" then
			if not run or run.id ~= incoming.runId then return reject("IllegalAction", "That Flag run is closed.", state) end
			if run.phase == "ChooseNext" and not incoming.nodeId then
				run.step, run.phase = run.step + 1, "ChoosePath"
				state.revision += 1
				return { ok = true, snapshot = snapshot(state) }
			end
			if run.phase ~= "Complete" or not run.hp or run.hp <= 0 or not incoming.nodeId
				or incoming.nodeId == run.nodeId or not incoming.playOptionId then
				return reject("IllegalAction", "Choose the next available Flag.", state)
			end
			continuation = run
			translated = { kind = "PrepareFlagRun" :: "PrepareFlagRun", sessionId = state.sessionId, expectedRevision = state.revision,
				nodeId = assert(incoming.nodeId), playOptionId = assert(incoming.playOptionId), lobbyId = nil }
		end
		local request: Remote.CampaignActionRequest = translated or incoming
		local entryScene = scene(state)
		if continuation and entryScene.kind == "ActResults" then
			local record = state.record
			local origin = assert(record.tutorial.origin)
			entryScene = routeMap(record.profile, origin, continuation.act)
		end
		local enteringMap = (request.kind == "Navigate" and request.destination == "ActMap") or request.kind == "OpenPart"
			and (entryScene.kind == "Hub" or entryScene.kind == "ActResults" or entryScene.kind == "ActMap")
		local life: Progression.Life? = nil
		if bridge and (enteringMap or ((request.kind == "StartNode" or request.kind == "PrepareFlagRun") and entryScene.kind == "ActMap")) then
			life = bridge.life(userId, request.kind == "Navigate" or request.kind == "OpenPart")
			if not life then return reject("SaveUnavailable", "Could not open the lineage ledger.", state) end
			if life.settled then return reject("IllegalAction", "This life has ended. Begin the next life at the Hub.", state) end
			local old = state.record.profile
			if old.progression.lifeId ~= life.id then
				local profile = table.clone(old)
				profile.progression = table.clone(old.progression)
				profile.progression.lifeId = life.id
				if old.progression.lifeId then
					profile.actOne = { clears = {}, recruited = false }
					profile.progression.clears = {}
					profile.progression.deferredCastleClear = nil
				end
				local bound, code, newer = transact(userId, state.sessionId, "Write", profile, state.record.writeRevision)
				if not bound then
					if newer then replaceRecord(state, newer) end
					return reject(code, "Could not bind this campaign to the current life.", state)
				end
				replaceRecord(state, bound)
				if request.kind == "StartNode" then return reject("StaleRevision", "Campaign life changed. Choose the stage again.", state) end
			end
		end
		local currentScene = if continuation then entryScene else scene(state)
		local updated: Profile.Profile? = nil
		local gearChange: GearChange? = nil
		if request.kind == "Navigate" or request.kind == "OpenPart" then
			if currentScene.kind ~= "Hub" and currentScene.kind ~= "ActMap" and currentScene.kind ~= "ActResults" then
				return reject("IllegalAction", "Finish the current scene first.", state)
			end
			local destination: Profile.Destination = "ActMap"
			if request.kind == "OpenPart" then
				local origin = state.record.tutorial.origin
				local part = request.part
				local act = if origin and type(part) == "number" then Progression.actForPart(origin, part) else nil
				local profile = state.record.profile
				if not act or not Progression.unlocked(profile.progression, profile.actOne.clears, act, origin)
					or (not state.fullRoute and act ~= 1) then
					return reject("NodeLocked", "That Part is still locked.", state)
				end
				state.selectedAct = act
			else
				destination = request.destination
			end
			state.destination = destination
			if currentScene.kind ~= "ActResults" and state.record.profile.actOne.result == nil then
				state.flagRun = nil
				state.revision += 1
				return { ok = true, snapshot = snapshot(state) }
			end
			updated = table.clone(state.record.profile)
			updated.actOne = table.clone(updated.actOne)
			updated.actOne.result = nil
		elseif request.kind == "StartNode" or request.kind == "PrepareFlagRun" then
			if currentScene.kind ~= "ActMap" then return reject("IllegalAction", "Open the Act Map first.", state) end
			local profile = state.record.profile
			local finalAttempt = request.nodeId == "Castle" and life ~= nil and life.isFinalAttempt
				and not clearsFor(profile, currentScene.map.act).Castle
			local option
			for _, node in currentScene.map.nodes do
				if node.id == request.nodeId then
					option = node.playOptions[1]
					break
				end
			end
			if not option then return reject("NodeLocked", "Clear the previous node first.", state) end
			-- Support :torment{N} (Flags) and :hard / :extreme suffixes.
			local rawOptId = request.playOptionId
			local diffMult = 1
			local tormentLevel: number? = nil
			local targetNode = Progression.node(assert(state.record.tutorial.origin), currentScene.map.act, request.nodeId)
			local tormentSuffix, tormentDigits = string.match(rawOptId, "(:torment(%d*))$")
			if tormentSuffix then
				local parsed = if tormentDigits ~= "" then tonumber(tormentDigits) else 1
				if not parsed or parsed < 1 or parsed > ActBattle.MaxTorment or parsed > (profile.tormentUnlocked or 0)
					or targetNode.kind ~= "Flag" then return reject("NodeLocked", "That Torment tier is locked.", state) end
				tormentLevel = parsed
				diffMult = if targetNode.kind == "Flag" then 1 else 1.65
				rawOptId = string.sub(rawOptId, 1, #rawOptId - #tormentSuffix)
			elseif request.nodeId ~= "Castle" then
				if string.sub(rawOptId, -8) == ":extreme" then
					diffMult = 1.45
					rawOptId = string.sub(rawOptId, 1, -9)
				elseif string.sub(rawOptId, -5) == ":hard" then
					diffMult = 1.2
					rawOptId = string.sub(rawOptId, 1, -6)
				end
			end
			local optionId = if finalAttempt then option.id .. ":confirm" else option.id
			if rawOptId ~= optionId then
				return reject("IllegalAction", if finalAttempt then "Final attempt: confirm that defeat ends this generation."
					else "Choose the available play option.", state)
			end
			if request.kind == "PrepareFlagRun" then
				if (targetNode.kind ~= "Flag" and not (dungeonSegments and targetNode.kind == "Dungeon")) or state.fight
					or (run and run.phase ~= "Complete")
					or (continuation and (not profile.actOne.result or profile.actOne.result.outcome ~= "Clear")) then
					return reject("IllegalAction", "Choose an available Flag.", state)
				end
				state.retreatUsed = false
				state.flagRun = FlagRun.new(makeId(), currentScene.map.act, request.nodeId, request.playOptionId,
					if continuation then continuation.resolve else nil, request.lobbyId, targetNode.kind == "Dungeon")
				state.revision += 1
				return { ok = true, snapshot = snapshot(state) }
			end
			if run and run.phase ~= "Complete" and not selectedPath then
				return reject("IllegalAction", "Choose a path for the active Flag or return to the Hub.", state)
			end
			local scale, heal, power, price = 1, 0, 0, 0
			if selectedPath then
				scale, heal, power, price = FlagRun.modifiers(selectedPath, supply, if selectedPath == "RareEvent" then roll() else 0)
				if profile.yen < price then return reject("InsufficientYen", "You need 12 Yen for the supply cache.", state) end
			end
			local fight = state.fight
			if selectedPath and fight and (selectedPath ~= state.flagPath or supply ~= state.flagSupply) then
				return reject("IllegalAction", "Retry the selected path while its save is pending.", state)
			end
			if fight and fight.attempt.nodeId ~= request.nodeId then
				-- A prior StartNode may have committed even if its save reply was lost.
				local refreshed = get(userId)
				if not refreshed.ok then return refreshed end
				if refreshed.snapshot.scene.kind ~= "ActMap" or refreshed.snapshot.revision ~= request.expectedRevision then
					return reject("StaleRevision", "Campaign state changed. Try again.", state)
				end
				fight = nil
			end
			if not fight then
				local stock: { [Combat.BeltItemId]: number } = {}
				for _, entryId in profile.belt do
					local itemId = Starter.Items[entryId].beltItemId
					if itemId then stock[itemId] = profile.stock[entryId] or 0 end
				end
				local origin = assert(state.record.tutorial.origin)
				local attempt: ActBattle.Attempt = {
					battleId = makeId(), nodeId = request.nodeId, mode = option.mode,
					act = if bridge then currentScene.map.act else nil, lifeId = if life then life.id else nil,
					kitId = if bridge then (if origin == "Part1_Hamon" then "hamon" else "stand_origin") else nil,
				}
				local loadout = LoadoutValidator.effective(profile.equippedLoadout, origin, slotLimit(state.record, origin),
					profile.starterStand, state.record.devTechnique or profile.learnedTechnique)
				local standEntry = if profile.starterStand then BuildCatalog.StandsById[profile.starterStand] else nil
				local standSheetKey = if standEntry then standEntry.sheetKey else nil
				local physical, focus, bonus = combatStats(state.record, currentScene.map.act)
				bonus.power += power
				fight = ActBattle.new(attempt, origin, Profile.level(profile), stock,
					physical, focus, nil, roll, battleNow, bonus,
					LoadoutValidator.battleMoves(loadout), standSheetKey, diffMult * scale, tormentLevel, {
						companions = companions(state.record), path = selectedPath,
						flagBoss = selectedPath ~= nil and run ~= nil and FlagRun.reachesBoss(run, selectedPath),
						joestar = state.record.bloodline == "joestar" and (not selectedPath or not state.retreatUsed),
					})
				state.flagPath, state.flagSupply = selectedPath, supply
				if selectedPath and run then
					local actor = fight.battle.actors.player.view
					actor.hp = math.min(actor.maxHp, (run.hp or actor.maxHp) + math.floor(actor.maxHp * heal))
					actor.resolve = run.resolve
					if actor.resolve == Combat.Phase2Limits.MaxResolve then
						actor.onFireTurnsRemaining, actor.finisherReady = Combat.Phase2Limits.OnFireTurns, true
					end
				end
				state.tormentLevel = tormentLevel
				state.fight = fight
				state.flagFightId = if selectedPath then fight.attempt.battleId else nil
			end
			updated = table.clone(profile)
			updated.actOne = table.clone(profile.actOne)
			updated.actOne.pending = assert(fight).attempt
			updated.actOne.result = nil
			updated.lastDrops = nil
			updated.yen -= price
			if price > 0 then
				updated.stock = table.clone(profile.stock)
				updated.stock["tonio-water"] = (updated.stock["tonio-water"] or 0) + 1
			end
			local playedAct = currentScene.map.act
			if profile.progression.starterPurseRank ~= nil or (bridge and profile.progression.lastAct ~= playedAct) then
				updated.progression = table.clone(profile.progression)
				updated.progression.starterPurseRank = nil
				if bridge then updated.progression.lastAct = playedAct end
			end
		elseif request.kind == "AwakenStarterStand" then
			if state.releaseMode then return reject("IllegalAction", "Earn a Stand Arrow in Part 3.", state) end
			if currentScene.kind ~= "Hub" or state.record.tutorial.origin ~= "Part3_Stand" then
				return reject("IllegalAction", "The Stand origin awakens its starter at the Hub.", state)
			end
			if state.record.profile.starterStand then return { ok = true, snapshot = snapshot(state) } end
			updated = table.clone(state.record.profile)
			updated.starterStand = "silver_chariot"
			updated.ownedStands = table.clone(updated.ownedStands or {})
			assert(updated.ownedStands).silver_chariot = true
			-- The pilot uses a deterministic starter so every tester can exercise the same kit.
			updated.equippedLoadout = nil
		elseif request.kind == "SaveLoadout" then
			local origin = state.record.tutorial.origin
			if currentScene.kind ~= "Hub" or not origin then
				return reject("IllegalAction", "Return to the Hub to save your move loadout.", state)
			end
			local loadout = LoadoutValidator.shape(request.loadout)
			if not loadout then return reject("InvalidRequest", "Choose distinct moves and exactly one basic attack.", state) end
			if not LoadoutValidator.allowed(loadout, origin, slotLimit(state.record, origin), state.record.profile.starterStand, state.record.devTechnique or state.record.profile.learnedTechnique) then
				return reject("IllegalAction", "This build cannot equip the selected moves.", state)
			end
			updated = table.clone(state.record.profile)
			updated.equippedLoadout = loadout
		elseif request.kind == "RecruitCompanion" then
			if currentScene.kind ~= "Hub" and currentScene.kind ~= "ActResults" then
				return reject("IllegalAction", "Recruit from Results or the Hub.", state)
			end
			local profile = state.record.profile
			local offer = ActBattle.companion(state.record.tutorial.origin, profile.actOne)
			if offer.state ~= "Offered" or offer.offerId ~= request.offerId then
				return reject("IllegalAction", "Choose the active companion offer.", state)
			end
			updated = table.clone(profile)
			updated.actOne = table.clone(profile.actOne)
			updated.actOne.recruited = true
			local party = profile.party
			if party and #party < Companions.PartySlots and not table.find(party, offer.companionId) then
				local grown = table.clone(party)
				table.insert(grown, offer.companionId)
				updated.party = grown
			end
		elseif request.kind == "SetGearSlot" and state.record.phase4 then
			if currentScene.kind ~= "Hub" then return reject("IllegalAction", "Return to the Hub to equip gear.", state) end
			local item = if request.entryId then state.record.phase4.items[request.entryId] else nil
			if item then
				if item.slot ~= request.slot then return reject("IllegalAction", "Choose gear for that slot.", state) end
				updated = table.clone(state.record.profile)
				updated.gear = table.clone(updated.gear)
				updated.gear[request.slot] = nil
				gearChange = { slot = request.slot, entryId = item.uuid }
			else
				local profile, code, message = Profile.update(state.record.profile, request, state.record.tutorial)
				if not profile then return reject(code or "IllegalAction", message or "Action is unavailable.", state) end
				updated = profile
				gearChange = { slot = request.slot, entryId = nil }
			end
		elseif request.kind == "EquipStand" then
			local profile = state.record.profile
			if currentScene.kind ~= "Hub" or not profile.ownedStands or not profile.ownedStands[request.standId] then
				return reject("IllegalAction", "Equip an owned Stand at the Hub.", state)
			end
			updated = table.clone(profile)
			updated.starterStand, updated.equippedLoadout = request.standId, nil
		elseif request.kind == "UseObtainment" then
			if currentScene.kind ~= "Hub" or (state.record.profile.stock[request.itemId] or 0) < 1 then
				return reject("IllegalAction", "Use an owned obtainment item at the Hub.", state)
			end
			updated = table.clone(state.record.profile)
			if request.itemId == "hamon-catalyst" then
				if updated.learnedTechnique then return reject("IllegalAction", "Hamon is already unlocked.", state) end
				updated.learnedTechnique = "Hamon"
			else
				local source, part = string.match(request.itemId, "^stand%-(%a+):([345])$")
				local pool: { string } = {}
				for _, stand in BuildCatalog.Stands do
					if stand.playable and not (updated.ownedStands and updated.ownedStands[stand.id])
						and stand.storyPart == tonumber(part) and ((source == "arrow" and stand.arrowCore) or (source == "disc" and stand.bossDisc)) then
						table.insert(pool, stand.id)
					end
				end
				if #pool == 0 then return reject("IllegalAction", "This item does not grant a Stand or technique.", state) end
				local acquired = pool[math.clamp(math.floor(roll() * #pool) + 1, 1, #pool)]
				updated.ownedStands = table.clone(updated.ownedStands or {})
				assert(updated.ownedStands)[acquired] = true
				updated.starterStand = updated.starterStand or acquired
			end
			if updated.starterStand ~= state.record.profile.starterStand then updated.equippedLoadout = nil end
			updated.stock = table.clone(updated.stock)
			updated.stock[request.itemId] -= 1
		elseif request.kind == "ClaimWorldBoss" then
			local profile = state.record.profile
			local drop = if worldBoss then worldBoss.reward(userId, request.bossId) else nil
			if worldBoss and profile.worldBossClaimId == request.bossId then
				worldBoss.acknowledge(userId, request.bossId)
			end
			if not drop or profile.worldBossClaimId == request.bossId or not Economy.dropDisplay(drop) then
				return reject("IllegalAction", "No unclaimed World Boss reward.", state)
			end
			updated = table.clone(profile)
			updated.worldBossClaimId = request.bossId
			updated.stock = table.clone(updated.stock)
			updated.stock[drop] = (updated.stock[drop] or 0) + 1
		elseif request.kind == "ClickTraffic" then
			local offer = state.traffic
			local seconds = clock()
			if (currentScene.kind ~= "Hub" and currentScene.kind ~= "ActMap") or not offer or offer.id ~= request.offerId
				or offer.expiresAt <= seconds or (state.record.profile.trafficClaimedAt or -1) >= assert(state.trafficWindow)
				or (state.trafficClickAt and battleNow() - state.trafficClickAt < 0.12) then
				return reject("IllegalAction", "This traffic reward is unavailable.", state)
			end
			if offer.clicks + 1 < offer.requiredClicks then
				offer.clicks += 1
				state.trafficClickAt = battleNow()
				state.revision += 1
				return { ok = true, snapshot = snapshot(state) }
			end
			updated = table.clone(state.record.profile)
			local train = offer.source == "GoldenTrain" or offer.source == "DiamondTrain"
			updated.yen += if offer.requiredClicks == 3 then (if train then 180 else 70) else (if train then 100 else 35)
			updated.trafficClaimedAt = seconds
			if offer.requiredClicks == 3 then
				updated.stock = table.clone(updated.stock)
				updated.stock["diamond-cache"] = (updated.stock["diamond-cache"] or 0) + 1
			end
		elseif request.kind == "ClaimBonusYen" then
			return reject("InvalidRequest", "This reward route has retired.", state)
		else
			local menuAction = request.kind == "SetParty" or request.kind == "SpendStatPoints" or request.kind == "ResetStatPoints"
			if request.kind == "CommitAppearance" then
				if currentScene.kind ~= "Creator" then return reject("IllegalAction", "Appearance has already been set.", state) end
			elseif menuAction then
				if currentScene.kind ~= "Hub" and currentScene.kind ~= "ActMap" then
					return reject("IllegalAction", "Change the party and stats from the Hub or the campaign map.", state)
				end
			elseif currentScene.kind ~= "Hub" then
				return reject("IllegalAction", "Return to the Hub to change the loadout or shop.", state)
			end
			local profile, code, message = Profile.update(state.record.profile, request, state.record.tutorial)
			if not profile then return reject(code or "IllegalAction", message or "Action is unavailable.", state) end
			updated = profile
		end
		local current, failure, newerRecord = transact(userId, state.sessionId, "Write", updated, state.record.writeRevision, gearChange)
		if not current then
			if request.kind == "StartNode" and failure ~= "SaveUnavailable" and failure ~= "StaleRevision" then state.fight = nil end
			if failure == "ProfileLocked" then
				sessions[userId] = nil
				return reject(failure, "This session no longer owns the profile.", nil)
			end
			if failure == "StaleRevision" then
				-- The atomic transform saw the newer wallet. Avoid a cached GetAsync here.
				replaceRecord(state, assert(newerRecord))
				if request.kind == "StartNode" and not currentFight(state) then state.fight = nil end
				settle(userId, state, true)
				return reject(failure, "Saved state changed. Try again.", state)
			end
			return reject(failure, "Could not save the change. Try again.", state)
		end

		replaceRecord(state, current)
		if request.kind == "ClickTraffic" then state.traffic = nil end
		if request.kind == "ClaimWorldBoss" and worldBoss then worldBoss.acknowledge(userId, request.bossId) end
		if selectedPath and run then
			run.phase = "Fighting"
		elseif request.kind == "StartNode" or request.kind == "Navigate" or request.kind == "OpenPart" then
			state.flagRun = nil
		end
		if request.kind ~= "StartNode" and not currentFight(state) then state.fight = nil end
		return { ok = true, snapshot = snapshot(state) }
	end

	local function reportBossDamage(userId: number, fight: ActBattle.Fight, before: number)
		if not worldBoss or not fight.isCastle then return end
		local damage = 0
		for index = before + 1, #fight.battle.log do
			local entry = fight.battle.log[index]
			local target = if entry.targetId then fight.battle.actors[entry.targetId] else nil
			if entry.kind == "Damage" and entry.actorId == "player" and (not target or target.view.team == "Enemy") then
				damage += entry.amount or 0
			end
		end
		if damage > 0 then worldBoss.hit(userId, damage) end
	end

	local function battle(userId: number, command: ActBattle.Command): Remote.ActBattleResponse
		local state = sessions[userId]
		if not state or assert(state.record.lease).expiresAt <= clock() then
			return { ok = false, code = "ProfileLocked", message = "Refresh the campaign to reconnect." }
		end
		local id = command.request.battleId
		local finished = state.finishedBattles[id]
		if finished then return finished end
		local fight = currentFight(state)
		if not fight or fight.attempt.battleId ~= id then
			return { ok = false, code = "BattleNotFound", message = "This battle is no longer open." }
		end
		local wasTerminal = ActBattle.result(fight) ~= nil
		local before = #fight.battle.log
		ActBattle.expireChecks(fight)
		local result = ActBattle.apply(fight, command)
		if fight.battle.retreatAttempted then state.retreatUsed = true end
		reportBossDamage(userId, fight, before)
		local finalized = settle(userId, state, not wasTerminal)
		if finalized then return state.finishedBattles[id] end
		return result
	end

	local function nextCheck(userId: number): (string?, number?)
		local state = sessions[userId]
		local fight = if state then currentFight(state) else nil
		if not fight then return nil, nil end
		return fight.attempt.battleId, ActBattle.nextDeadline(fight)
	end

	local function expireChecks(userId: number, battleId: string): Remote.ActBattleResponse?
		local state = sessions[userId]
		local fight = if state then currentFight(state) else nil
		if not state or not fight or fight.attempt.battleId ~= battleId then return nil end
		local before = #fight.battle.log
		if not ActBattle.expireChecks(fight) then return nil end
		reportBossDamage(userId, fight, before)
		local campaign = settle(userId, state, true)
		return { ok = true, snapshot = ActBattle.snapshot(fight), campaignSnapshot = campaign }
	end

	local function renew(userId: number)
		local state = sessions[userId]
		if not state or assert(state.record.lease).expiresAt - clock() > RENEW_BEFORE_SECONDS then return end
		local record, code = transact(userId, state.sessionId, "Renew")
		if record then
			replaceRecord(state, record)
			if state.fight then settle(userId, state, true) else drain(userId, state) end
		elseif code == "ProfileLocked" then
			sessions[userId] = nil
		end
	end

	local function close(userId: number)
		local state = sessions[userId]
		if not state then return end
		settle(userId, state, true)
		sessions[userId] = nil
		transact(userId, state.sessionId, "Release")
	end

		local function onboarding(userId: number): number
		local state = sessions[userId]
		if not state or not state.record.profile.appearance then return 1 end
		local tutorial, progress = state.record.tutorial, state.record.profile.actOne
		if not tutorial.tutorialCompleted then return 2 end
		if not tutorial.origin then return 4 end
		if progress.recruited then return 9 end
		if progress.clears.D1 then return 8 end
		if progress.clears.F1 then return 7 end
		return if scene(state).kind == "Hub" then 6 else 5
	end

	local function isSafeHub(userId: number): boolean
		local state = sessions[userId]
		local lease = if state then state.record.lease else nil
		return state ~= nil and lease ~= nil and lease.expiresAt > clock()
			and state.destination == "Hub" and scene(state).kind == "Hub"
	end

	local function devAdmin(userId: number, command: string, value: unknown): Remote.CampaignResponse
		local state = sessions[userId]
		if not state then return reject("NotReady", "Open the campaign first.", nil) end
		local profile = table.clone(state.record.profile)
		local identityChange: IdentityChange? = nil
		if command == "SetBloodline" then
			local bloodline = Bloodlines.known(value)
			if not bloodline then return reject("InvalidRequest", "Choose a known bloodline.", state) end
			identityChange = { field = "bloodline" :: "bloodline", value = bloodline }
		elseif command == "SetGuild" then
			if value ~= nil and (type(value) ~= "string" or #value > 32 or not string.match(value, "^[%w _%-]+$")) then
				return reject("InvalidRequest", "Choose a valid Gang or Guild name.", state)
			end
			identityChange = { field = "guild" :: "guild", value = value :: string? }
		elseif command == "UnlockAll" then
			local allNodes: { [Map.NodeId]: boolean } = {
				F1 = true, F2 = true, D1 = true, F3 = true, F4 = true,
				D2 = true, F5 = true, F6 = true, F7 = true, D3 = true, Castle = true,
			}
			local actOne = table.clone(profile.actOne)
			actOne.clears = table.clone(allNodes)
			profile.actOne = actOne
			local prog = table.clone(profile.progression)
			local clears: { [string]: { [Map.NodeId]: boolean } } = {}
			for act = 2, 5 do
				clears[tostring(act)] = table.clone(allNodes)
			end
			prog.clears = clears
			profile.progression = prog
		elseif command == "SetLevel" then
			local lv = if type(value) == "number" then math.clamp(math.floor(value), 1, 100) else 10
			local needed = math.max(0, math.min(50, lv) - 1)
			local nodeOrder: { Map.NodeId } = { "F1", "F2", "D1", "F3", "F4", "D2", "F5", "F6", "F7", "D3" }
			local actOne = table.clone(profile.actOne)
			actOne.clears = {}
			local prog = table.clone(profile.progression)
			local clears: { [string]: { [Map.NodeId]: boolean } } = {}
			for act = 1, 5 do
				local bucket: { [Map.NodeId]: boolean } = {}
				for _, nodeId in nodeOrder do
					if needed > 0 then
						bucket[nodeId] = true
						needed -= 1
					end
				end
				if act == 1 then
					actOne.clears = bucket
				elseif next(bucket) ~= nil then
					clears[tostring(act)] = bucket
				end
			end
			-- Store bonus level above 50 on devLevelOverride for testing Lv 60-100 borders.
			profile.devLevelOverride = if lv > 50 then lv else nil
			prog.clears = clears
			profile.actOne = actOne
			profile.progression = prog
		elseif command == "AddYen" then
			local amount = if type(value) == "number" then math.floor(value) else 1000
			profile.yen = math.max(0, profile.yen + amount)
		elseif command == "SetYen" then
			local amount = if type(value) == "number" then math.max(0, math.floor(value)) else 0
			profile.yen = amount
		elseif command == "JumpPart" then
			local part = if type(value) == "number" then math.clamp(math.floor(value), 1, 5) else 1
			local origin: Save.Origin = state.record.tutorial.origin or "Part3_Stand"
			local act = Progression.actForPart(origin, part) or 1
			state.selectedAct = act
			state.destination = "ActMap"
			state.fight = nil
			state.revision += 1
			return { ok = true, snapshot = snapshot(state) }
		elseif command == "WipeSave" then
			profile = Profile.default()
			profile.appearance = state.record.profile.appearance
			state.selectedAct = 1
			state.destination = "Hub"
			state.fight = nil
		else
			return reject("InvalidRequest", "Unknown admin command.", state)
		end
		local saved, code, newer = transact(userId, state.sessionId, "Write", profile, state.record.writeRevision, nil, identityChange)
		if not saved then
			if newer then replaceRecord(state, newer) end
			return reject(code, "Could not save admin change.", state)
		end
		replaceRecord(state, saved)
		state.revision += 1
		return { ok = true, snapshot = snapshot(state) }
	end

	local function enterFlagLobby(
		userId: number, act: number, nodeId: string, playOptionId: string, lobbyId: string,
		sessionId: string?, expectedRevision: number?
	): Remote.CampaignResponse
		local state = sessions[userId]
		if not state then return reject("NotReady", "Open the campaign first.", nil) end
		if assert(state.record.lease).expiresAt <= clock() then
			sessions[userId] = nil
			return reject("ProfileLocked", "Campaign session expired. Refresh to reconnect.", nil)
		end
		if sessionId and expectedRevision and (state.sessionId ~= sessionId or state.revision ~= expectedRevision) then
			return reject("StaleRevision", "Campaign state changed. Try again.", state)
		end
		if not drain(userId, state) then
			return reject("SaveUnavailable", "Progression is still saving. Try again.", state)
		end
		if currentFight(state) or (state.flagRun and state.flagRun.phase ~= "Complete") then
			return reject("IllegalAction", "Finish your current battle or expedition first.", state)
		end
		local origin = state.record.tutorial.origin
		if not origin or not state.record.profile.appearance or not state.record.tutorial.tutorialCompleted then
			return reject("IllegalAction", "Finish the tutorial before joining a party fight.", state)
		end
		if bridge then
			local life = bridge.life(userId, false)
			if not life then return reject("SaveUnavailable", "Could not open the lineage ledger.", state) end
			if life.settled then return reject("IllegalAction", "This life has ended. Begin the next life at the Hub.", state) end
			local old = state.record.profile
			if old.progression.lifeId ~= life.id then
				local profile = table.clone(old)
				profile.progression = table.clone(old.progression)
				profile.progression.lifeId = life.id
				if old.progression.lifeId then
					profile.actOne = { clears = {}, recruited = false }
					profile.progression.clears = {}
					profile.progression.deferredCastleClear = nil
				end
				local bound, code, newer = transact(userId, state.sessionId, "Write", profile, state.record.writeRevision)
				if not bound then
					if newer then replaceRecord(state, newer) end
					return reject(code, "Could not bind this campaign to the current life.", state)
				end
				replaceRecord(state, bound)
			end
		end
		local profile = state.record.profile
		if not Progression.unlocked(profile.progression, profile.actOne.clears, act, origin) or (not state.fullRoute and act ~= 1) then
			return reject("NodeLocked", "Unlock this Part before joining that party fight.", state)
		end
		local mapScene = routeMap(profile, origin, act)
		local option: Map.PlayOption? = nil
		if mapScene.kind == "ActMap" then
			for _, node in mapScene.map.nodes do
				if node.id == nodeId then
					option = node.playOptions[1]
					break
				end
			end
		end
		if not option or not option.legality.canUse then
			return reject("NodeLocked", "Clear earlier stops before joining this party fight.", state)
		end
		local targetNode = Progression.node(origin, act, nodeId :: Map.NodeId)
		if targetNode.kind ~= "Flag" and not (dungeonSegments and targetNode.kind == "Dungeon") then
			return reject("IllegalAction", "Choose an available Flag for the party run.", state)
		end
		local suffix = ""
		local tormentSuffix, tormentDigits = string.match(playOptionId, "(:torment(%d*))$")
		if tormentSuffix then
			local parsed = if tormentDigits ~= "" then tonumber(tormentDigits) else 1
			if not parsed or parsed < 1 or parsed > ActBattle.MaxTorment or parsed > (profile.tormentUnlocked or 0)
				or targetNode.kind ~= "Flag" then
				return reject("NodeLocked", `Unlock Torment {parsed or 1} first to join this run.`, state)
			end
			suffix = tormentSuffix
		elseif string.sub(playOptionId, -8) == ":extreme" then
			suffix = ":extreme"
		elseif string.sub(playOptionId, -5) == ":hard" then
			suffix = ":hard"
		end
		if profile.actOne.result ~= nil then
			local cleared = table.clone(profile)
			cleared.actOne = table.clone(profile.actOne)
			cleared.actOne.result = nil
			local saved, code, newer = transact(userId, state.sessionId, "Write", cleared, state.record.writeRevision)
			if not saved then
				if newer then replaceRecord(state, newer) end
				return reject(code, "Could not enter the party fight. Try again.", state)
			end
			replaceRecord(state, saved)
		end
		state.selectedAct = act
		state.destination = "ActMap"
		state.retreatUsed = false
		state.flagRun = FlagRun.new(makeId(), act, nodeId :: Map.NodeId, option.id .. suffix, nil, lobbyId, targetNode.kind == "Dungeon")
		state.revision += 1
		return { ok = true, snapshot = snapshot(state) }
	end

	return table.freeze({
		get = get, syncRow = syncRow, submit = submit, enterFlagLobby = enterFlagLobby, renew = renew, close = close,
		claimWorldBoss = function(userId: number, bossId: string): Remote.CampaignResponse
			local state = sessions[userId]
			if not state then return reject("NotReady", "Open the campaign first.", nil) end
			return submit(userId, { kind = "ClaimWorldBoss", bossId = bossId,
				sessionId = state.sessionId, expectedRevision = state.revision })
		end,
		inspect = function(userId: number): Remote.InspectBuild?
			local state = sessions[userId]
			if not state or assert(state.record.lease).expiresAt <= clock()
				or not state.record.profile.appearance or not state.record.tutorial.origin then return nil end
			local record, profile = state.record, state.record.profile
			local gear: { { slot: Inventory.GearSlot, entryId: string, label: string, stats: { string } } } = {}
			local phase = record.phase4
			for _, slot in Inventory.GearSlots do
				local starterId = profile.gear[slot]
				if starterId and Starter.Items[starterId] then
					local item = Starter.Items[starterId]
					local stats: { string } = item.baseStatLines or {}
					table.insert(gear, { slot = slot, entryId = starterId, label = item.display.label, stats = table.clone(stats) })
				end
				if phase then
					for entryId in phase.equippedGear do
						local item = phase.items[entryId]
						if not item or item.slot ~= slot then continue end
						local stats: { string } = {}
						for stat, value in Economy.equippedStats(item) do table.insert(stats, string.format("%+g %s", value, stat)) end
						table.sort(stats)
						local starter = Starter.Items[item.familyId]
						table.insert(gear, { slot = slot, entryId = entryId, label = if starter then starter.display.label else item.familyId, stats = stats })
					end
				end
			end
			return { name = record.name, bloodline = record.bloodline or record.cosmeticBloodline, bloodlineVerified = record.bloodline ~= nil,
				guild = record.guild, race = if phase then phase.race else "Human",
				level = Profile.level(profile), stand = profile.starterStand,
				technique = record.devTechnique or profile.learnedTechnique or (if record.tutorial.origin == "Part1_Hamon" then "Hamon" else nil),
				stats = statsView(record, record.tutorial.origin), equippedGear = gear }
		end,
		guild = function(userId: number): string?
			local state = sessions[userId]
			return if state then state.record.guild else nil
		end,
		possibleDrops = function(userId: number, nodeId: Map.NodeId, tier: number): Remote.PossibleDropsResponse
			local state = sessions[userId]
			if not state then return { ok = false, drops = {}, message = "Open the campaign first." } end
			local current = scene(state)
			if current.kind == "ActMap" then
				local record, profile = state.record, state.record.profile
				local origin = assert(record.tutorial.origin)
				for _, node in current.map.nodes do
					if node.id ~= nodeId or #node.playOptions == 0 then continue end
					local spec = Progression.node(origin, current.map.act, nodeId)
					if tier < 0 or tier % 1 ~= 0 or tier > (profile.tormentUnlocked or 0)
						or (tier > 0 and spec.kind ~= "Flag") then break end
					local firstArrow = origin == "Part3_Stand" and not profile.starterStand and (profile.stock["stand-arrow:3"] or 0) == 0
					return { ok = true, drops = Economy.possibleDrops(current.map.part, spec.kind, node.state ~= "Cleared", tier, firstArrow) }
				end
			end
			return { ok = false, drops = {}, message = "Choose an available node and difficulty." }
		end,
		flagAct = function(userId: number, nodeId: string, optionId: string): number?
			local state = sessions[userId]
			if not state then return nil end
			local current = scene(state)
			if current.kind ~= "ActMap" then return nil end
			local origin = assert(state.record.tutorial.origin)
			for _, node in current.map.nodes do
				local kind = Progression.node(origin, current.map.act, node.id).kind
				if node.id == nodeId and (kind == "Flag" or (dungeonSegments and kind == "Dungeon")) then
					local base = string.gsub(string.gsub(string.gsub(optionId, ":torment%d*$", ""), ":extreme$", ""), ":hard$", "")
					for _, option in node.playOptions do
						if option.id == base and option.legality.canUse then return current.map.act end
					end
				end
			end
			return nil
		end,
		level = function(userId: number): number?
			local state = sessions[userId]
			return if state then Profile.level(state.record.profile) else nil
		end,
		appearance = function(userId: number)
			local state = sessions[userId]
			return if state then state.record.profile.appearance else nil
		end,
		isSafeHub = isSafeHub, onboarding = onboarding,
		battle = battle, nextCheck = nextCheck, expireChecks = expireChecks,
		devAdmin = devAdmin,
	})
end

return table.freeze({ new = new })
