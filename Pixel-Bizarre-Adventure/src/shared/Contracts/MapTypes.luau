--!strict

local AssetManifest = require("./AssetManifest")
local Combat = require("./CombatTypes")
local Inventory = require("./InventoryTypes")

export type ActOneNodeId = "F1" | "F2" | "D1"
export type NodeId = ActOneNodeId | "F3" | "F4" | "F5" | "F6" | "F7" | "D2" | "D3" | "Castle"
export type NodeState = "Locked" | "Available" | "Cleared"
export type RunMode = "FirstClear" | "Replay"
export type StageTag = "Neutral" | "Night" | "WaterRain" | "Sunlit"
export type PlayOptionId = string
export type EncounterId = string
export type CompanionId = string

export type PlayOption = {
	id: PlayOptionId,
	label: string,
	mode: RunMode,
	tier: number,
	levelsOnClear: number,
	-- The server can expose a discovered variant as its own option on replay.
	variantLabel: string?,
	legality: Combat.ActionLegality,
}

export type NodeView = {
	id: NodeId,
	label: string,
	prerequisites: { NodeId },
	state: NodeState,
	stageTag: StageTag,
	stageAssetKey: AssetManifest.AssetKey?,
	playOptions: { PlayOption },
}

export type ActMapView = {
	act: number,
	part: number,
	nodes: { NodeView },
}

export type ActiveEncounter = {
	encounterId: EncounterId,
	battleId: string,
	nodeId: NodeId,
	mode: RunMode,
	stageTag: StageTag,
}

export type ActBattleSnapshot = Combat.BattleHudSnapshot & {
	encounterId: EncounterId,
	stageTag: StageTag,
	stageAssetKey: AssetManifest.AssetKey?,
	waveIndex: number,
	waveCount: number,
	retreatLegality: Combat.ActionLegality,
	-- InProgress covers intermediate waves. These other outcomes end the encounter.
	outcome: Combat.CombatOutcome | "Retreated",
}

export type FlagPath = "GruntFight" | "HarderFight" | "SupplyCache" | "RareEvent"
export type SupplyChoice = "Shop" | "Heal" | "Buff"
export type FlagRunView = {
	id: string,
	act: number,
	nodeId: NodeId,
	phase: "ChoosePath" | "Fighting" | "ChooseNext" | "Complete",
	lobbyId: string?,
	progress: number,
	targetProgress: number,
	supplyCaches: number,
	bossActive: boolean?,
	step: number,
	hp: number?,
	resolve: number,
	paths: { FlagPath },
}
export type TrafficSource = "GoldenCar" | "GoldenTrain" | "DiamondCar" | "DiamondTrain"
export type TrafficOffer = { id: string, source: TrafficSource, expiresAt: number, clicks: number, requiredClicks: number }

export type DropPreview = { item: Inventory.ItemDisplay, chancePct: number }
export type ItemReward = {
	item: Inventory.ItemDisplay,
	quantity: number,
}

export type EncounterResult = {
	act: number?,
	encounterId: EncounterId,
	nodeId: NodeId,
	mode: RunMode,
	outcome: "Clear" | "Defeat" | "Retreat",
	rewards: { yen: number, levels: number, items: { ItemReward } },
}

type CompanionDisplay = {
	companionId: CompanionId,
	label: string,
	description: string,
	spriteKey: AssetManifest.AssetKey?,
}

export type CompanionView =
	{ state: "Locked" }
	| (CompanionDisplay & { state: "Offered", offerId: string, legality: Combat.ActionLegality })
	| (CompanionDisplay & { state: "Recruited" })

local nodeOrder: { ActOneNodeId } = { "F1", "F2", "D1" }

return table.freeze({ NodeOrder = table.freeze(nodeOrder) })
