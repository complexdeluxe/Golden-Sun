--!strict

local Appearance = require("../Contracts/CharacterAppearanceTypes")
local Combat = require("../Contracts/CombatTypes")
local Hub = require("../Contracts/HubTypes")
local Inventory = require("../Contracts/InventoryTypes")
local Map = require("../Contracts/MapTypes")
local Loadout = require("../Contracts/LoadoutTypes")
local Remote = require("../Contracts/RemoteContract")
local Save = require("../Contracts/SaveTypes")
local Starter = require("../Data/CampaignStarter")
local ActBattle = require("./CampaignActBattle")
local Progression = require("./CampaignProgression")
local Stats = require("./CharacterStats")
local Companions = require("../Data/CompanionCatalog")
local Encounters = require("../Data/ActOneEncounters")
local BuildCatalog = require("../Data/BuildCatalogData")
local Economy = require("./Phase4Economy")
local LoadoutValidator = require("./LoadoutValidator")

export type Profile = {
	version: number,
	appearance: Appearance.Appearance?,
	yen: number,
	stock: { [string]: number },
	gear: { [Inventory.GearSlot]: string },
	belt: { [string]: string },
	actOne: ActBattle.Progress,
	progression: Progression.Saved,
	-- Companion ids in party slot order (at most Companions.PartySlots). Nil
	-- until the player first sets the party: the story recruit then fights.
	party: { string }?,
	-- Stat points spent (CharacterStats).
	stats: Stats.Spent,
	equippedLoadout: Loadout.Saved?,
	starterStand: string?,
	ownedStands: { [string]: boolean }?,
	learnedTechnique: string?,
	lastDrops: { string }?,
	trafficClaimedAt: number?,
	worldBossClaimId: string?,
	devLevelOverride: number?,
	tormentUnlocked: number?,
}
export type Destination = "Hub" | "ActMap"

local OK: Combat.ActionLegality = { canUse = true }
local Profile = {}

local function blocked(reason: string): Combat.ActionLegality
	return { canUse = false, disabledReason = reason }
end

local function integer(value: unknown, minimum: number, maximum: number): boolean
	return type(value) == "number" and value >= minimum and value <= maximum and value % 1 == 0
end

local function appearanceOptions(skinToneId: unknown, hairStyleId: unknown): (Appearance.SkinToneOption?, Appearance.HairStyleOption?)
	for _, skin in Starter.Catalog.skinTones do
		if skin.id ~= skinToneId then continue end
		for _, hair in Starter.Catalog.hairStyles do
			if hair.id == hairStyleId and hair.legality.canUse then return skin, hair end
		end
	end
	return nil, nil
end

function Profile.appearance(value: unknown): Appearance.Appearance?
	if type(value) ~= "table" then return nil end
	local fields = value :: { [string]: unknown }
	local skin, hair = appearanceOptions(fields.skinToneId, fields.hairStyleId)
	if not skin or not hair then return nil end
	local model = fields.model
	if model ~= nil and model ~= "CustomR6" and model ~= "RobloxAvatar" then return nil end
	local hex = fields.hairColorHex
	local color = Starter.DefaultHairColor
	if hex ~= nil then
		if type(hex) ~= "string" or #hex ~= 7 then return nil end
		local selected = string.upper(hex)
		local inPalette = false
		for _, swatch in Starter.HairColors do
			if swatch.hex == selected then
				inPalette = true
				break
			end
		end
		if not inPalette then return nil end
		color = selected
	end
	return { skinToneId = skin.id, hairStyleId = hair.id, hairColorHex = color, model = if model == "RobloxAvatar" then "RobloxAvatar" else "CustomR6" }
end

function Profile.appearanceSprites(appearance: Appearance.Appearance?): Appearance.AppearanceSprites?
	if not appearance then return nil end
	local skin, hair = appearanceOptions(appearance.skinToneId, appearance.hairStyleId)
	return {
		bodySpriteKey = if skin then skin.bodySpriteKey else nil,
		overlaySpriteKey = if hair then hair.overlaySpriteKey else nil,
		accentSpriteKey = if hair then hair.accentSpriteKey else nil,
	}
end

function Profile.decode(value: unknown): Profile?
	if value == nil then
		return {
			version = 1, yen = Starter.StartingYen, stock = { ["training-wraps"] = 1, ["tonio-water"] = 2, ["med-kit"] = 1 },
			gear = {}, belt = {}, actOne = { clears = {}, recruited = false }, progression = { clears = {} },
			party = nil, stats = Stats.empty(),
		}
	end
	if type(value) ~= "table" then return nil end
	local raw = value :: { [string]: unknown }
	if raw.version ~= 1 or not integer(raw.yen, 0, 2 ^ 53 - 1) or type(raw.stock) ~= "table"
		or type(raw.gear) ~= "table" or type(raw.belt) ~= "table" then return nil end

	local appearance = Profile.appearance(raw.appearance)
	if raw.appearance ~= nil and not appearance then return nil end
	if appearance and (raw.appearance :: { [string]: unknown }).model == nil then appearance.model = nil end
	local actOne = ActBattle.decode(raw.actOne, raw.f1)
	local progression = Progression.decode(raw.progression)
	if not actOne or not progression then return nil end
	local stock: { [string]: number } = {}
	for id, quantity in raw.stock :: { [string]: unknown } do
		local item = Starter.Items[id]
		if (not item and not Economy.dropDisplay(id)) or not integer(quantity, 0, if item and item.gearSlot then 1 else 2 ^ 53 - 1) then return nil end
		stock[id] = quantity :: number
	end

	local gear: { [Inventory.GearSlot]: string } = {}
	for slot, id in raw.gear :: { [string]: unknown } do
		if type(id) ~= "string" then return nil end
		local item = Starter.Items[id]
		if not item or item.gearSlot ~= slot or (stock[id] or 0) == 0 then return nil end
		gear[slot :: Inventory.GearSlot] = id
	end

	local belt: { [string]: string } = {}
	local equipped: { [string]: boolean } = {}
	for slot, id in raw.belt :: { [string]: unknown } do
		local index = tonumber(slot)
		if type(id) ~= "string" or not index or tostring(index) ~= slot or not integer(index, 1, Starter.BeltSlots) then return nil end
		local item = Starter.Items[id]
		if not item or not item.beltItemId or stock[id] == nil or equipped[id] then return nil end
		belt[slot] = id
		equipped[id] = true
	end

	local party: { string }? = nil
	if raw.party ~= nil then
		party = {}
		if type(raw.party) ~= "table" then return nil end
		for index, id in raw.party :: { [unknown]: unknown } do
			if type(index) ~= "number" or type(id) ~= "string" or not Companions.ById[id] or table.find(party :: { string }, id) then return nil end
			(party :: { string })[index] = id
		end
		local count = #(party :: { string })
		if count > Companions.PartySlots then return nil end
		for index in party :: { string } do if index > count then return nil end end
	end
	local stats = Stats.decode(raw.stats)
	if not stats then return nil end

	local lastDrops: { string }? = nil
	if type(raw.lastDrops) == "table" then
		local items: { string } = {}
		for _, id in raw.lastDrops :: { unknown } do
			if type(id) == "string" and Economy.dropDisplay(id) then table.insert(items, id) end
		end
		lastDrops = items
	end
	local ownedStands: { [string]: boolean } = {}
	if type(raw.ownedStands) == "table" then
		for id, owned in raw.ownedStands :: { [string]: unknown } do
			if owned == true and BuildCatalog.StandsById[id] then ownedStands[id] = true end
		end
	end
	local equippedStand = if type(raw.starterStand) == "string" and BuildCatalog.StandsById[raw.starterStand] then raw.starterStand else nil
	if equippedStand then ownedStands[equippedStand] = true end
	local devLv = if type(raw.devLevelOverride) == "number" and raw.devLevelOverride >= 1
		then math.clamp(math.floor(raw.devLevelOverride), 1, 100) else nil
	if raw.tormentUnlocked ~= nil and not integer(raw.tormentUnlocked, 0, ActBattle.MaxTorment) then return nil end
	local decoded: Profile = {
		version = 1, appearance = appearance, yen = raw.yen :: number, stock = stock, gear = gear, belt = belt, actOne = actOne,
		progression = progression, party = party, stats = stats,
		equippedLoadout = LoadoutValidator.shape(raw.equippedLoadout),
		starterStand = equippedStand, ownedStands = ownedStands,
		devLevelOverride = devLv, lastDrops = lastDrops,
		learnedTechnique = if raw.learnedTechnique == "Hamon" then "Hamon" else nil,
		worldBossClaimId = if type(raw.worldBossClaimId) == "string" and #raw.worldBossClaimId <= 64 then raw.worldBossClaimId else nil,
		trafficClaimedAt = if integer(raw.trafficClaimedAt, 0, 2 ^ 53 - 1) then raw.trafficClaimedAt :: number else nil,
		tormentUnlocked = if raw.tormentUnlocked ~= nil then raw.tormentUnlocked :: number else nil,
	}
	decoded.stats = Stats.withinBudget(Profile.level(decoded), decoded.stats)
	return decoded
end

function Profile.default(): Profile
	return assert(Profile.decode(nil))
end

-- Companion ids this profile owns, in catalog order.
function Profile.ownedCompanions(profile: Profile, tutorial: Save.Profile): { string }
	local owned: { string } = {}
	local recruit = if tutorial.origin then Encounters.Routes[tutorial.origin].recruit.companionId else nil
	for _, companion in Companions.List do
		local has = (companion.source == "Test" and Companions.GrantTestCompanions)
			or (companion.source == "Tutorial" and tutorial.tutorialCompleted)
			or (companion.source == "Story" and profile.actOne.recruited and companion.id == recruit)
		if has then table.insert(owned, companion.id) end
	end
	return owned
end

-- The party in slot order, keeping only companions the profile still owns.
function Profile.partyMembers(profile: Profile, tutorial: Save.Profile): { string }
	local owned = Profile.ownedCompanions(profile, tutorial)
	local members: { string } = {}
	local chosen = profile.party
	if chosen == nil then
		local recruit = if tutorial.origin and profile.actOne.recruited then Encounters.Routes[tutorial.origin].recruit.companionId else nil
		chosen = if recruit then { recruit } else {}
	end
	for _, id in chosen :: { string } do
		if table.find(owned, id) then table.insert(members, id) end
	end
	return members
end

function Profile.level(profile: Profile): number
	if type(profile.devLevelOverride) == "number" and profile.devLevelOverride >= 1 then
		return math.clamp(math.floor(profile.devLevelOverride), 1, 100)
	end
	local level = 1
	for id in profile.actOne.clears do if id ~= "Castle" then level += 1 end end
	for _, clears in profile.progression.clears do
		for id in clears do if id ~= "Castle" then level += 1 end end
	end
	return math.min(100, level)
end

local function shop(profile: Profile): { Hub.ShopOffer }
	local offers: { Hub.ShopOffer } = {}
	for _, id in Starter.ItemOrder do
		local item = Starter.Items[id]
		local offer = item.offer
		if not offer then continue end
		local room = math.max(0, offer.cap - (profile.stock[id] or 0))
		local maxQuantity = math.min(room, math.floor(profile.yen / offer.price))
		local view: Hub.ShopOffer = {
			id = id, item = item.display, kind = if item.gearSlot then "Gear" else "BeltSupply",
			unitPriceYen = offer.price, maxQuantity = maxQuantity,
			legality = if room == 0 then blocked("Stock limit reached.")
				elseif maxQuantity == 0 then blocked("Not enough Yen.") else OK,
		}
		table.insert(offers, view)
	end
	return offers
end

local function inventory(profile: Profile): Inventory.InventoryView
	local entries: { Inventory.InventoryEntry } = {}
	for _, id in Starter.ItemOrder do
		local quantity = profile.stock[id]
		if quantity == nil then continue end
		local item = Starter.Items[id]
		if item.gearSlot and quantity > 0 then
			table.insert(entries, {
				kind = "Gear" :: "Gear", entryId = id, item = item.display, slot = item.gearSlot, tier = 1,
				rarity = "Common" :: "Common", baseStatLines = item.baseStatLines or {}, equipLegality = OK,
			})
		elseif item.beltItemId then
			table.insert(entries, {
				kind = "Stack" :: "Stack", entryId = id, item = item.display, quantity = quantity, beltItemId = item.beltItemId,
				beltLegality = if quantity > 0 then OK else blocked("Restock this item first."),
			})
		end
	end
	local drops: { string } = {}
	for id, quantity in profile.stock do
		if quantity > 0 and not Starter.Items[id] and Economy.dropDisplay(id) then table.insert(drops, id) end
	end
	table.sort(drops)
	for _, id in drops do
		table.insert(entries, {
			kind = "Stack" :: "Stack", entryId = id, item = assert(Economy.dropDisplay(id)), quantity = profile.stock[id],
			beltLegality = blocked("This item cannot be put on the battle belt."),
		})
	end
	local gear: { Inventory.GearSlotView } = {}
	for _, slot in Inventory.GearSlots do
		table.insert(gear, { slot = slot, entryId = profile.gear[slot], legality = OK })
	end
	local belt: { Inventory.BeltSlotView } = {}
	for index = 1, Starter.BeltSlots do
		table.insert(belt, { index = index, entryId = profile.belt[tostring(index)], legality = OK })
	end
	return { entries = entries, gear = gear, belt = belt }
end

function Profile.scene(profile: Profile, tutorial: Save.Profile, destination: Destination): Hub.Scene
	if not profile.appearance then return { kind = "Creator", catalog = Starter.Catalog } end
	if not tutorial.tutorialCompleted then return { kind = "Tutorial" } end
	local origin = tutorial.origin
	if not origin then return { kind = "OriginSelect" } end
	if profile.actOne.result then
		local result = ActBattle.resultView(profile.actOne.result)
		for _, id in profile.lastDrops or {} do
			local item = Economy.dropDisplay(id)
			if item then table.insert(result.rewards.items, { item = item, quantity = 1 }) end
		end
		return { kind = "ActResults", result = result }
	end
	if destination == "ActMap" then
		local route = Starter.ActOneRoutes[origin]
		local nodes: { Map.NodeView } = {}
		for index, nodeId in Map.NodeOrder do
			local stage = route.stages[nodeId]
			local previous = Map.NodeOrder[index - 1]
			local allowed = not previous or profile.actOne.clears[previous] == true
			local cleared = profile.actOne.clears[nodeId] == true
			local node: Map.NodeView = {
				id = nodeId, label = stage.label, stageTag = stage.tag, stageAssetKey = stage.assetKey,
				prerequisites = if previous then { previous } else {},
				state = if cleared then "Cleared" elseif allowed then "Available" else "Locked",
				playOptions = if allowed then { ActBattle.option(nodeId, cleared) } else {},
			}
			table.insert(nodes, node)
		end
		return { kind = "ActMap", map = { act = 1, part = route.part, nodes = nodes } }
	end
	return { kind = "Hub", hub = { shopOffers = shop(profile), setOutLegality = OK }, inventory = inventory(profile) }
end

function Profile.update(
	profile: Profile, request: Remote.CampaignActionRequest, tutorial: Save.Profile?
): (Profile?, Remote.CampaignErrorCode?, string?)
	local updated = table.clone(profile)
	if request.kind == "CommitAppearance" then
		local appearance = Profile.appearance(request.appearance)
		if not appearance then return nil, "IllegalAction", "Choose an available appearance." end
		updated.appearance = appearance
	elseif request.kind == "PurchaseOffer" then
		local item = Starter.Items[request.offerId]
		local offer = if item then item.offer else nil
		local amount = request.quantity
		if not offer or not integer(amount, 1, 100) then return nil, "InvalidRequest", "Choose a valid offer and amount." end
		local stock = profile.stock[request.offerId] or 0
		if stock + amount > offer.cap then return nil, "OutOfStock", "Stock limit reached." end
		local total = offer.price * amount
		if total > profile.yen then return nil, "InsufficientYen", "Not enough Yen." end
		updated.yen -= total
		updated.stock = table.clone(profile.stock)
		updated.stock[request.offerId] = stock + amount
	elseif request.kind == "SetGearSlot" then
		local slot, id = request.slot, request.entryId
		if id then
			local item = Starter.Items[id]
			if not item or item.gearSlot ~= slot or (profile.stock[id] or 0) == 0 then
				return nil, "IllegalAction", "Choose owned gear for that slot."
			end
		end
		updated.gear = table.clone(profile.gear)
		updated.gear[slot] = id
	elseif request.kind == "SetBeltSlot" then
		local index, id = request.index, request.entryId
		if not integer(index, 1, Starter.BeltSlots) then return nil, "InvalidRequest", "Choose a valid belt slot." end
		local slot = tostring(index)
		if id then
			local item = Starter.Items[id]
			if not item or not item.beltItemId or (profile.stock[id] or 0) == 0 then
				return nil, "IllegalAction", "Choose an owned belt item."
			end
			for other, equipped in profile.belt do
				if equipped == id and other ~= slot then return nil, "IllegalAction", "That item is already on the belt." end
			end
		end
		updated.belt = table.clone(profile.belt)
		updated.belt[slot] = id
	elseif request.kind == "SetParty" then
		local ids = request.companionIds
		if type(ids) ~= "table" or #ids > Companions.PartySlots then
			return nil, "InvalidRequest", `Pick up to {Companions.PartySlots} companions.`
		end
		local owned = if tutorial then Profile.ownedCompanions(profile, tutorial) else {}
		local party: { string } = {}
		for _, id in ids do
			if type(id) ~= "string" or not table.find(owned, id) then return nil, "IllegalAction", "Pick companions you have." end
			if table.find(party, id) then return nil, "IllegalAction", "A companion can only take one slot." end
			table.insert(party, id)
		end
		updated.party = party
	elseif request.kind == "SpendStatPoints" then
		local stat, amount = request.stat, request.amount
		if not Stats.isStat(stat) or not integer(amount, 1, Stats.Cap) then return nil, "InvalidRequest", "Pick a stat and an amount." end
		if amount > Stats.unspent(Profile.level(profile), profile.stats) then return nil, "IllegalAction", "Not enough stat points." end
		if (profile.stats[stat] or 0) + amount > Stats.Cap then return nil, "IllegalAction", `{stat} is capped at {Stats.Cap}.` end
		updated.stats = table.clone(profile.stats)
		updated.stats[stat] = (profile.stats[stat] or 0) + amount
	elseif request.kind == "ResetStatPoints" then
		if Stats.total(profile.stats) == 0 then return nil, "IllegalAction", "No points to take back." end
		updated.stats = Stats.empty()
	else
		return nil, "IllegalAction", "This action does not update the profile."
	end
	return updated, nil, nil
end

return table.freeze(Profile)
