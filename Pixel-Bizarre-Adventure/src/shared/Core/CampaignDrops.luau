--!strict
-- Real server-side item drop tables & Possible Drops previews for Campaign Flags,
-- Dungeons, Castles, and Shared Torment levels.
-- Every item ID maps directly to CampaignStarter.Items so drops persist cleanly.

local Map = require("../Contracts/MapTypes")
local Starter = require("../Data/CampaignStarter")

export type DropEntry = {
	read entryId: string,
	read rarity: "Common" | "Uncommon" | "Rare" | "Epic" | "Bizarre",
	read basePct: number,
	read minNodeKind: "Flag" | "Dungeon" | "Castle",
}

export type DropPreview = {
	read entryId: string,
	read label: string,
	read rarity: "Common" | "Uncommon" | "Rare" | "Epic" | "Bizarre",
	read chancePct: number,
	read iconKey: string?,
}

local TABLE: { DropEntry } = {
	{ entryId = "tonio-water", rarity = "Common", basePct = 28, minNodeKind = "Dungeon" },
	{ entryId = "med-kit", rarity = "Common", basePct = 42, minNodeKind = "Flag" },
	{ entryId = "brimmed-cap", rarity = "Rare", basePct = 8, minNodeKind = "Dungeon" },
	{ entryId = "training-wraps", rarity = "Common", basePct = 14, minNodeKind = "Flag" },
}

local CampaignDrops = {}

local function nodeKindFor(nodeId: string): "Flag" | "Dungeon" | "Castle"
	if nodeId == "Castle" then return "Castle" end
	if string.sub(nodeId, 1, 1) == "D" then return "Dungeon" end
	return "Flag"
end

local function qualifies(entryKind: "Flag" | "Dungeon" | "Castle", nodeKind: "Flag" | "Dungeon" | "Castle"): boolean
	if entryKind == "Flag" then return true end
	if entryKind == "Dungeon" then return nodeKind == "Dungeon" or nodeKind == "Castle" end
	return nodeKind == "Castle"
end

function CampaignDrops.possibleFor(act: number, nodeId: string, tormentLevel: number?): { DropPreview }
	local kind = nodeKindFor(nodeId)
	local torment = math.max(0, tormentLevel or 0)
	local mult = 1 + torment * 0.15 + math.max(0, act - 1) * 0.05
	local out: { DropPreview } = {}
	for _, row in TABLE do
		if not qualifies(row.minNodeKind, kind) then continue end
		local def = Starter.Items[row.entryId]
		if not def then continue end
		table.insert(out, {
			entryId = row.entryId,
			label = def.display.label,
			rarity = if torment >= 4 and row.entryId == "brimmed-cap" then "Bizarre" elseif torment >= 2 and row.entryId == "med-kit" then "Epic" else row.rarity,
			chancePct = math.min(95, math.round(row.basePct * mult)),
			iconKey = def.display.iconKey,
		})
	end
	return out
end

export type RolledDrop = {
	read entryId: string,
	read reward: Map.ItemReward,
}

function CampaignDrops.rollRewards(act: number, nodeId: string, tormentLevel: number?, rng: () -> number): { RolledDrop }
	local previews = CampaignDrops.possibleFor(act, nodeId, tormentLevel)
	local drops: { RolledDrop } = {}
	for _, preview in previews do
		if rng() * 100 <= preview.chancePct then
			local def = Starter.Items[preview.entryId]
			if def then
				table.insert(drops, {
					entryId = preview.entryId,
					reward = { item = def.display, quantity = 1 },
				})
				if #drops >= 3 then break end
			end
		end
	end
	-- Guarantee at least one supply drop on Dungeon/Castle clear or first clear Flag so drops never feel dead.
	if #drops == 0 and (nodeKindFor(nodeId) ~= "Flag" or rng() < 0.72) then
		local fallback = Starter.Items["med-kit"]
		if fallback then
			table.insert(drops, {
				entryId = "med-kit",
				reward = { item = fallback.display, quantity = 1 },
			})
		end
	end
	return drops
end

return table.freeze(CampaignDrops)
