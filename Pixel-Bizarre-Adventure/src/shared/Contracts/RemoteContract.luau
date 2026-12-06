--!strict

local CombatTypes = require("./CombatTypes")
local SaveTypes = require("./SaveTypes")
local Appearance = require("./CharacterAppearanceTypes")
local Hub = require("./HubTypes")
local Inventory = require("./InventoryTypes")
local Map = require("./MapTypes")
local Phase4 = require("./Phase4EconomyTypes")
local Succession = require("./SuccessionTypes")
local Activity = require("./ActivityTypes")

export type StartTutorialRequest = {}
export type SubmitPrimaryActionRequest = CombatTypes.ActionRequest
export type RetryTutorialRequest = {
	battleId: string,
	expectedRevision: number,
}
export type ChooseOriginRequest = {
	origin: SaveTypes.Origin,
}

export type ErrorCode =
	"InvalidRequest"
	| "NotReady"
	| "BattleNotFound"
	| "StaleRevision"
	| "IllegalAction"
	| "RetryUnavailable"
	| "TutorialIncomplete"
	| "OriginAlreadyChosen"
	| "SaveUnavailable"

export type Rejected = {
	ok: false,
	code: ErrorCode,
	message: string,
	-- Present if the server can return a current battle for resync.
	snapshot: CombatTypes.CombatSnapshot?,
}

export type TutorialResponse =
	{ ok: true, snapshot: CombatTypes.CombatSnapshot, profile: SaveTypes.Profile }
	| Rejected

export type ChooseOriginResponse =
	{ ok: true, profile: SaveTypes.Profile }
	| Rejected

local function remoteFunction(name: string): { read name: string, read className: "RemoteFunction" }
	return table.freeze({ name = name, className = "RemoteFunction" :: "RemoteFunction" })
end

export type StartSandboxRequest = {
	-- The server supports fixtures at levels 10 and 50.
	level: number,
	stageTag: "Night" | "Neutral",
	qteMode: CombatTypes.QteMode,
}

export type SandboxBattleRef = { battleId: string }
export type SandboxBattleRevision = { battleId: string, expectedRevision: number }

export type SandboxPrimaryRequest = SandboxBattleRevision & {
	actorId: CombatTypes.ActorId,
	slot: CombatTypes.PrimarySlot,
	moveId: CombatTypes.SandboxMoveId,
	targetId: CombatTypes.ActorId?,
}

export type SandboxSecondaryRequest = SandboxBattleRevision & (
	{ kind: "UseBeltItem", actorId: CombatTypes.ActorId, itemId: CombatTypes.BeltItemId, targetId: CombatTypes.ActorId }
	| { kind: "SetCompanionTactic", actorId: CombatTypes.ActorId, tacticMode: CombatTypes.TacticMode }
	| { kind: "CompanionGuardRedirect", actorId: CombatTypes.ActorId, intentId: string, recipientId: CombatTypes.ActorId }
	| { kind: "EndTurn", actorId: CombatTypes.ActorId }
)

export type SandboxQteModeRequest = SandboxBattleRevision & { qteMode: CombatTypes.QteMode }

-- Manual checks accept Confirm. Untimed cues accept a directional input.
-- One input per check. Server time and the active challenge determine validity.
export type SandboxQteCheckRequest = SandboxBattleRef & {
	challengeId: string,
	checkIndex: CombatTypes.QteCheckIndex,
	input: CombatTypes.QteSubmissionInput,
}

export type SandboxErrorCode = ErrorCode | "ChallengeExpired" | "InvalidCheck" | "QtePending"

export type SandboxResponse =
	{ ok: true, snapshot: CombatTypes.SandboxSnapshot }
	| { ok: false, code: SandboxErrorCode, message: string, snapshot: CombatTypes.SandboxSnapshot? }

export type SandboxSnapshotChanged = CombatTypes.SandboxSnapshot

export type GetCampaignSnapshotRequest = {}

export type CampaignActionRequest = {
	read sessionId: string,
	read expectedRevision: number,
} & (
	{ read kind: "CommitAppearance", read appearance: Appearance.Appearance }
	| { read kind: "Navigate", read destination: "Hub" | "ActMap" }
	-- Opens the campaign map on a story Part picked in the Part carousel.
	| { read kind: "OpenPart", read part: number }
	| { read kind: "PurchaseOffer", read offerId: Hub.ShopOfferId, read quantity: number }
	| { read kind: "SetGearSlot", read slot: Inventory.GearSlot, read entryId: Inventory.EntryId? }
	| { read kind: "SetBeltSlot", read index: number, read entryId: Inventory.EntryId? }
	| { read kind: "SaveLoadout", read loadout: unknown }
	| { read kind: "AwakenStarterStand" }
	| { read kind: "StartNode", read nodeId: Map.NodeId, read playOptionId: Map.PlayOptionId }
	| { read kind: "PrepareFlagRun", read nodeId: Map.NodeId, read playOptionId: Map.PlayOptionId, read lobbyId: string? }
	| { read kind: "ChooseFlagPath", read runId: string, read path: Map.FlagPath, read supply: Map.SupplyChoice? }
	| { read kind: "ContinueFlagRun", read runId: string, read nodeId: Map.NodeId?, read playOptionId: Map.PlayOptionId? }
	| { read kind: "UseObtainment", read itemId: string }
	| { read kind: "EquipStand", read standId: string }
	| { read kind: "ClickTraffic", read offerId: string }
	| { read kind: "ClaimWorldBoss", read bossId: string }
	| { read kind: "RecruitCompanion", read offerId: string }
	| { read kind: "SetParty", read companionIds: { string } }
	| { read kind: "SpendStatPoints", read stat: Hub.StatId, read amount: number }
	| { read kind: "ResetStatPoints" }
	| { read kind: "ClaimBonusYen", read source: "GoldenCar" | "GoldenTrain" | "Expedition", read amount: number }
)

export type CampaignErrorCode = "InvalidRequest" | "NotReady" | "SaveUnavailable" | "ProfileLocked"
	| "StaleRevision" | "IllegalAction" | "InsufficientYen" | "OutOfStock" | "NodeLocked"

export type CampaignResponse =
	{ ok: true, snapshot: Hub.CampaignSnapshot }
	| { ok: false, code: CampaignErrorCode, message: string, snapshot: Hub.CampaignSnapshot? }

export type CampaignSnapshotChanged = Hub.CampaignSnapshot
export type InspectBuild = {
	name: string?, bloodline: string?, bloodlineVerified: boolean, guild: string?, race: string, level: number,
	stand: string?, technique: string?, stats: Hub.StatsView, equippedGear: { { slot: Inventory.GearSlot, entryId: string, label: string, stats: { string } } },
}
export type InspectRequest = { targetUserId: number }
export type InspectResponse = { ok: boolean, build: InspectBuild? }
export type PossibleDropsRequest = { nodeId: Map.NodeId, tormentLevel: number? }
export type PossibleDropsResponse = { ok: boolean, drops: { Map.DropPreview }, message: string? }

export type PartyRequest =
	{ kind: "Get" | "Leave" | "Launch" }
	| { kind: "Invite", targetId: number }
	| { kind: "Accept" | "Decline", inviteId: string }
	| { kind: "Host", nodeId: string, playOptionId: string }
	| { kind: "Join", lobbyId: string }

export type PartyInvite = { id: string, hostId: number, expiresAt: number }
export type FlagLobby = { id: string, act: number, nodeId: string, playOptionId: string, members: { number }, launched: boolean }
export type PartySnapshot = { hostId: number?, members: { number }, invites: { PartyInvite }, lobby: FlagLobby? }
export type PartyResponse = { ok: boolean, message: string?, snapshot: PartySnapshot }
export type WorldBossSnapshot = { id: string, hp: number, maxHp: number, damage: number, rewardItemId: string? }


-- StartNode creates the battle. These routes act on its server-issued battle ID.
export type GetActBattleSnapshotRequest = SandboxBattleRef
export type ActBattlePrimaryRequest = SandboxPrimaryRequest
export type ActBattleSecondaryRequest = SandboxSecondaryRequest
	| (SandboxBattleRevision & { kind: "Retreat", actorId: CombatTypes.ActorId })
export type ActBattleQteCheckRequest = SandboxQteCheckRequest
export type ActBattleQteModeRequest = SandboxQteModeRequest

export type ActBattleResponse =
	{ ok: true, snapshot: Map.ActBattleSnapshot, campaignSnapshot: Hub.CampaignSnapshot? }
	| {
		ok: false,
		code: SandboxErrorCode | "ProfileLocked",
		message: string,
		snapshot: Map.ActBattleSnapshot?,
		campaignSnapshot: Hub.CampaignSnapshot?,
	}

export type ActBattleSnapshotChanged = Map.ActBattleSnapshot

-- The tutorial fight on the current combat rules (Core/TutorialFight). Its
-- routes take the Act battle requests; Start returns the open fight or makes
-- one, Restart replaces a lost fight. A reply carries the tutorial profile,
-- whose tutorialCompleted turns true with the final Victory.
export type StartTutorialFightRequest = {}
export type RestartTutorialFightRequest = SandboxBattleRevision
export type TutorialFightResponse =
	{ ok: true, snapshot: Map.ActBattleSnapshot, profile: SaveTypes.Profile }
	| {
		ok: false,
		code: SandboxErrorCode | ErrorCode,
		message: string,
		snapshot: Map.ActBattleSnapshot?,
	}

export type GetPhase4SnapshotRequest = {}
export type Phase4SnapshotResponse = Phase4.SnapshotResponse
export type Phase4ActionRequest = Phase4.ActionRequest
export type Phase4ActionResponse = Phase4.ActionResponse

export type GetLineageSnapshotRequest = {}
export type LineageSnapshotResponse = Succession.SnapshotResponse
export type LineageActionRequest = Succession.ActionRequest
export type LineageActionResponse = Succession.ActionResponse

export type GetActivitySnapshotRequest = {}
export type ActivitySnapshotResponse = Activity.SnapshotResponse
export type ActivityActionRequest = Activity.ActionRequest
export type ActivityActionResponse = Activity.ActionResponse

local function remoteEvent(name: string): { read name: string, read className: "RemoteEvent" }
	return table.freeze({ name = name, className = "RemoteEvent" :: "RemoteEvent" })
end

return table.freeze({
	FolderName = "TutorialRemotes",
	StartTutorial = remoteFunction("StartTutorial"),
	SubmitPrimaryAction = remoteFunction("SubmitPrimaryAction"),
	RetryTutorial = remoteFunction("RetryTutorial"),
	ChooseOrigin = remoteFunction("ChooseOrigin"),
	-- In the TutorialRemotes folder too.
	TutorialFight = table.freeze({
		StartTutorialFight = remoteFunction("StartTutorialFight"),
		RestartTutorialFight = remoteFunction("RestartTutorialFight"),
		GetTutorialFightSnapshot = remoteFunction("GetTutorialFightSnapshot"),
		SubmitTutorialFightPrimary = remoteFunction("SubmitTutorialFightPrimary"),
		SubmitTutorialFightSecondary = remoteFunction("SubmitTutorialFightSecondary"),
		SubmitTutorialFightQteCheck = remoteFunction("SubmitTutorialFightQteCheck"),
		SetTutorialFightQteMode = remoteFunction("SetTutorialFightQteMode"),
		TutorialFightSnapshotChanged = remoteEvent("TutorialFightSnapshotChanged"),
	}),
	Sandbox = table.freeze({
		FolderName = "BlackSabbathRemotes",
		StartSandbox = remoteFunction("StartSandbox"),
		GetSandboxSnapshot = remoteFunction("GetSandboxSnapshot"),
		SubmitSandboxPrimary = remoteFunction("SubmitSandboxPrimary"),
		SubmitSandboxSecondary = remoteFunction("SubmitSandboxSecondary"),
		SubmitSandboxQteCheck = remoteFunction("SubmitSandboxQteCheck"),
		SetSandboxQteMode = remoteFunction("SetSandboxQteMode"),
		SandboxSnapshotChanged = remoteEvent("SandboxSnapshotChanged"),
	}),
	Campaign = table.freeze({
		FolderName = "CampaignRemotes",
		GetCampaignSnapshot = remoteFunction("GetCampaignSnapshot"),
		InspectPlayer = remoteFunction("InspectPlayer"),
		GetPossibleDrops = remoteFunction("GetPossibleDrops"),
		SubmitCampaignAction = remoteFunction("SubmitCampaignAction"),
		CampaignSnapshotChanged = remoteEvent("CampaignSnapshotChanged"),
		OpenHubStation = remoteEvent("OpenHubStation"),
		ClaimFirstHubDay = remoteFunction("ClaimFirstHubDay"),
	}),
	Party = table.freeze({
		FolderName = "PartyRemotes",
		SubmitPartyAction = remoteFunction("SubmitPartyAction"),
		PartyChanged = remoteEvent("PartyChanged"),
		GetWorldBoss = remoteFunction("GetWorldBoss"),
	}),
	ActBattle = table.freeze({
		FolderName = "ActBattleRemotes",
		GetActBattleSnapshot = remoteFunction("GetActBattleSnapshot"),
		SubmitActBattlePrimary = remoteFunction("SubmitActBattlePrimary"),
		SubmitActBattleSecondary = remoteFunction("SubmitActBattleSecondary"),
		SubmitActBattleQteCheck = remoteFunction("SubmitActBattleQteCheck"),
		SetActBattleQteMode = remoteFunction("SetActBattleQteMode"),
		ActBattleSnapshotChanged = remoteEvent("ActBattleSnapshotChanged"),
	}),
	Phase4 = table.freeze({
		FolderName = "Phase4Remotes",
		GetPhase4Snapshot = remoteFunction("GetPhase4Snapshot"),
		SubmitPhase4Action = remoteFunction("SubmitPhase4Action"),
	}),
	Lineage = table.freeze({
		FolderName = "LineageRemotes",
		GetLineageSnapshot = remoteFunction("GetLineageSnapshot"),
		SubmitLineageAction = remoteFunction("SubmitLineageAction"),
	}),
	Activity = table.freeze({
		FolderName = "ActivityRemotes",
		GetActivitySnapshot = remoteFunction("GetActivitySnapshot"),
		SubmitActivityAction = remoteFunction("SubmitActivityAction"),
	}),
	Title = table.freeze({
		FolderName = "TitleRemotes",
		GetSettings = remoteFunction("GetSettings"),
		SaveSettings = remoteFunction("SaveSettings"),
		CheckName = remoteFunction("CheckName"),
		CharacterSlots = remoteFunction("CharacterSlots"),
		ListServers = remoteFunction("ListServers"),
		JoinServer = remoteFunction("JoinServer"),
		QuickJoin = remoteFunction("QuickJoin"),
		CreatePrivateServer = remoteFunction("CreatePrivateServer"),
		JoinPrivateCode = remoteFunction("JoinPrivateCode"),
	}),
})
