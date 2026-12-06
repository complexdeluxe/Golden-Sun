--!strict

local Appearance = require("./CharacterAppearanceTypes")
local Combat = require("./CombatTypes")
local Inventory = require("./InventoryTypes")
local Loadout = require("./LoadoutTypes")
local Map = require("./MapTypes")
local Save = require("./SaveTypes")
local Assets = require("./AssetManifest")

export type ShopOfferId = string
export type PublicHubStation = "Shop" | "Smith" | "Clinic" | "Parlor" | "Hall" | "Activities" | "SetOut" | "Closed"

export type ShopOffer = {
	id: ShopOfferId,
	item: Inventory.ItemDisplay,
	kind: "Gear" | "BeltSupply",
	unitPriceYen: number,
	maxQuantity: number,
	legality: Combat.ActionLegality,
}

export type HubView = {
	shopOffers: { ShopOffer },
	setOutLegality: Combat.ActionLegality,
}

export type Scene =
	{ kind: "Creator", catalog: Appearance.Catalog }
	| { kind: "Tutorial" }
	| { kind: "OriginSelect" }
	| { kind: "Hub", hub: HubView, inventory: Inventory.InventoryView }
	| { kind: "ActMap", map: Map.ActMapView }
	| { kind: "ActEncounter", encounter: Map.ActiveEncounter }
	| { kind: "ActResults", result: Map.EncounterResult }

-- One story Part in the Part carousel. `act` is the route position that the
-- server uses for this Part's difficulty; it is never shown to the player.
export type PartView = {
	part: number,
	act: number,
	title: string,
	state: "Locked" | "Available" | "Cleared",
	-- Shown on a locked Part, for example "Complete Part 3 Castle".
	requirement: string?,
	clearedNodes: number,
	totalNodes: number,
	castleCleared: boolean,
	stageAssetKey: Assets.AssetKey?,
}

export type StatId = "Power" | "Vitality" | "Defense" | "Speed"

export type StatsView = {
	level: number,
	pointsPerLevel: number,
	cap: number,
	unspent: number,
	spent: { [StatId]: number },
	-- What the spent points add in fights.
	bonus: { power: number, maxHp: number, defense: number, speed: number },
	-- The player's fight numbers on their furthest Part, gear and points included.
	fight: { maxHp: number, power: number, defense: number, speed: number, stamina: number, precision: number },
	spendLegality: Combat.ActionLegality,
	resetLegality: Combat.ActionLegality,
}

export type CompanionAbilityView = { name: string, detail: string, target: "Single" | "AllFoes" | "Self" | "Ally" }

export type CompanionCardView = {
	companionId: string,
	label: string,
	rarity: "Common" | "Uncommon" | "Rare" | "Epic" | "Legendary",
	storyPart: number,
	description: string,
	spriteKey: Assets.AssetKey?,
	abilities: { CompanionAbilityView },
	stats: { maxHp: number, power: number, speed: number },
}

export type PartyView = {
	-- Owned companions, best rarity first.
	roster: { CompanionCardView },
	-- Chosen companion ids in slot order, at most `maxMembers`.
	members: { string },
	maxMembers: number,
	-- How many members fight today. The rest are saved for three-ally fights.
	fightingMembers: number,
	legality: Combat.ActionLegality,
}

export type CampaignSnapshot = {
	flagRun: Map.FlagRunView?,
	traffic: Map.TrafficOffer?,
	-- Revision is monotonic within a server-assigned profile session.
	sessionId: string,
	revision: number,
	character: {
		appearance: Appearance.Appearance?,
		appearanceSprites: Appearance.AppearanceSprites?,
		tutorialCompleted: boolean,
		origin: Save.Origin?,
		level: number,
		yen: number,
	},
	scene: Scene,
	companion: Map.CompanionView,
	-- Optional so an older server or the offline mock still draws.
	parts: { PartView }?,
	-- The Part the player is furthest along in (ties: the last one played).
	focusPart: number?,
	party: PartyView?,
	stats: StatsView?,
	loadout: Loadout.View?,
	tormentUnlocked: number?,
}

return table.freeze({})
