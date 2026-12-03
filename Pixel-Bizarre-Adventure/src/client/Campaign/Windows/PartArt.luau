--!strict
-- Art and words for each story Part: the carousel thumbnail, the campaign
-- map backdrop, the landmark drawn for each Dungeon and Castle, and the
-- stage shown behind the player in the Bag.
--
-- Keys name entries in AssetManifest. An unset key falls back to the Part's
-- stage art, then to a flat colour, so nothing here blocks a screen.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CampaignParts = require(ReplicatedStorage.Shared.Data.CampaignPartsData)
local WindowKit = require(script.Parent.WindowKit)

export type PartStyle = {
	part: number,
	title: string,
	short: string,
	-- The Part's main colour (carousel frame, map ink).
	color: Color3,
	-- A stage that is always uploaded, used when nothing better is set.
	stageKey: string,
	thumbnailKey: string,
	mapKey: string,
}

local PartArt = {}

-- Uploaded art for the carousel and maps. Fill these in as images are uploaded.
-- Each value is a rbxassetid string; "" means not uploaded yet.
-- Source PNGs and the script that draws them: art/parts, art/tools/part_art.py.
PartArt.Uploaded = {
	Thumbnail = {
		"rbxassetid://129627659029332", "rbxassetid://87155681750697", "rbxassetid://78073189662035",
		"rbxassetid://124235147897404", "rbxassetid://103460759150839",
	} :: { string },
	Map = {
		"rbxassetid://127432820240407", "rbxassetid://74590717870752", "rbxassetid://103519231774334",
		"rbxassetid://117099614354855", "rbxassetid://100679055091374",
	} :: { string },
	-- Landmark icons, keyed "<part>:<nodeId>", for example "3:Castle".
	-- "<part>:D" covers every Dungeon of that Part.
	Landmark = {
		["1:D"] = "rbxassetid://139062116842992", ["1:Castle"] = "rbxassetid://97815651828399",
		["2:D"] = "rbxassetid://114248261651321", ["2:Castle"] = "rbxassetid://104358379323964",
		["3:D"] = "rbxassetid://79322635525878", ["3:Castle"] = "rbxassetid://117721055684796",
		["4:D"] = "rbxassetid://137472420232634", ["4:Castle"] = "rbxassetid://91673927543585",
		["5:D"] = "rbxassetid://96008178156191", ["5:Castle"] = "rbxassetid://132042335655343",
	} :: { [string]: string },
	-- Every Dungeon has its own landmark on one sheet (landmarks_dungeons.png,
	-- 288 x 480): row = Part, column = D1..D3, 96 x 96 each.
	DungeonSheet = "rbxassetid://133713522523298",
	Flag = "",
	FlagCleared = "",
}

local STYLES: { PartStyle } = {
	{ part = 1, title = "Phantom Blood", short = "PART 1", color = Color3.fromRGB(196, 58, 72),
		stageKey = "DioCastleStage", thumbnailKey = "", mapKey = "" },
	{ part = 2, title = "Battle Tendency", short = "PART 2", color = Color3.fromRGB(226, 128, 52),
		stageKey = "SkeletonHeelStoneStage", thumbnailKey = "", mapKey = "" },
	{ part = 3, title = "Stardust Crusaders", short = "PART 3", color = Color3.fromRGB(150, 92, 230),
		stageKey = "CairoBridgeStage", thumbnailKey = "", mapKey = "" },
	{ part = 4, title = "Diamond Is Unbreakable", short = "PART 4", color = Color3.fromRGB(66, 156, 236),
		stageKey = "MoriohTownStage", thumbnailKey = "", mapKey = "" },
	{ part = 5, title = "Golden Wind", short = "PART 5", color = Color3.fromRGB(242, 196, 64),
		stageKey = "RomanColosseumStage", thumbnailKey = "", mapKey = "" },
}

function PartArt.style(part: number): PartStyle
	return STYLES[math.clamp(part, 1, #STYLES)]
end

function PartArt.data(part: number): CampaignParts.Part
	return CampaignParts.Parts[math.clamp(part, 1, #CampaignParts.Parts)]
end

local function uploaded(id: string?): string?
	return if id and id ~= "" then id else nil
end

-- The Part's thumbnail for the carousel, or its stage art until one is uploaded.
function PartArt.thumbnail(part: number): string?
	return uploaded(PartArt.Uploaded.Thumbnail[part]) or WindowKit.asset(PartArt.style(part).stageKey)
end

function PartArt.map(part: number): string?
	return uploaded(PartArt.Uploaded.Map[part])
end

PartArt.LANDMARK_CELL = 96

-- The landmark's image and, for a Dungeon on the shared sheet, the top-left
-- of its 96 x 96 cell.
function PartArt.landmark(part: number, nodeId: string): (string?, Vector2?)
	local landmarks = PartArt.Uploaded.Landmark
	local own = uploaded(landmarks[`{part}:{nodeId}`])
	if own then return own, nil end
	local column = tonumber(string.match(nodeId, "^D(%d)$"))
	local sheet = uploaded(PartArt.Uploaded.DungeonSheet)
	if sheet and column and column >= 1 and column <= 3 and part >= 1 and part <= 5 then
		return sheet, Vector2.new((column - 1) * PartArt.LANDMARK_CELL, (part - 1) * PartArt.LANDMARK_CELL)
	end
	return if string.sub(nodeId, 1, 1) == "D" then uploaded(landmarks[`{part}:D`]) else nil, nil
end

-- The node the player is up to in a Part, given how many are cleared.
function PartArt.nextNode(part: number, cleared: number): CampaignParts.Node
	local nodes = PartArt.data(part).nodes
	return nodes[math.clamp(cleared + 1, 1, #nodes)]
end

-- The stage behind the player in the Bag: where they are headed next in
-- their focus Part, or the Part's own stage.
function PartArt.backdrop(part: number, cleared: number): (string?, string)
	local node = PartArt.nextNode(part, cleared)
	local id = WindowKit.asset(node.stageAssetKey) or WindowKit.asset(PartArt.style(part).stageKey)
	return id, node.location
end

return PartArt
