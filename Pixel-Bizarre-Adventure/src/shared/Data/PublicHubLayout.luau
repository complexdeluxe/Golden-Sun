--!strict

local Hub = require("../Contracts/HubTypes")

type Point = { read x: number, read y: number }
type Station = { read id: string, read label: string, read action: Hub.PublicHubStation, read entrance: Point }
type Footprint = { read left: number, read top: number, read right: number, read bottom: number }

local function station(id: string, label: string, action: Hub.PublicHubStation, x: number, y: number): Station
	return table.freeze({ id = id, label = label, action = action, entrance = table.freeze({ x = x, y = y }) })
end

local function footprint(left: number, top: number, right: number, bottom: number): Footprint
	return table.freeze({ left = left, top = top, right = right, bottom = bottom })
end

-- Morioh_Hub_Map_Hotspots.json uses a 640x360 canvas. Prompts are placed
-- just outside their hotspot bounds so they can be used from the street.
local stations = table.freeze({
	station("bazaar", "Bazaar Shop", "Shop", 528, 119),
	station("blacksmith", "Blacksmith", "Smith", 221, 241),
	station("cybersmith", "Cyberware Clinic", "Clinic", 235, 302),
	station("inn", "D'Arby's Parlor", "Parlor", 287, 133),
	station("guild_hall", "Hall of Ancestors", "Hall", 180, 133),
	station("town_square", "Expedition Board", "Activities", 458, 182),
	station("trade_hall", "Trade Hall", "Closed", 389, 106),
	station("black_market", "Black Market Alley", "Closed", 287, 244),
	station("alchemist", "Alchemist", "Closed", 191, 320),
	station("enemy_storage", "Captured Enemy Storages", "Closed", 538, 177),
	station("raid_gem", "Raid Gem", "Closed", 478, 240),
	station("world_boss", "World Boss Board", "Closed", 432, 300),
	station("catacombs", "The Catacombs", "Closed", 557, 329),
	station("venture_west", "Set Out West", "SetOut", 80, 153),
	station("venture_north", "Set Out North", "SetOut", 412, 34),
	station("venture_east", "Set Out East", "SetOut", 577, 153),
	station("venture_south", "Set Out South", "SetOut", 410, 320),
})

-- Rectangles trace solid walls and roofs on the 640x360 art. Doorsteps,
-- sidewalks and the gaps between separate houses stay walkable.
local footprints = table.freeze({
	-- Homes and storefronts north of Main Street.
	footprint(21, 15, 63, 50), footprint(81, 17, 120, 51),
	footprint(165, 32, 203, 65), footprint(220, 32, 259, 65), footprint(276, 32, 314, 67),
	footprint(117, 82, 140, 119), footprint(144, 81, 216, 125),
	footprint(222, 82, 251, 126), footprint(254, 82, 326, 125),
	footprint(336, 33, 381, 121),
	footprint(454, 37, 519, 72), footprint(520, 39, 565, 68), footprint(491, 78, 566, 112),
	-- The four structures framing the road exits.
	footprint(10, 85, 76, 128), footprint(10, 173, 76, 214),
	footprint(330, 3, 381, 28), footprint(443, 3, 493, 28),
	footprint(582, 72, 630, 135), footprint(582, 180, 630, 237),
	footprint(344, 326, 382, 355), footprint(438, 326, 475, 355),
	-- Workshops, houses and venues south of Main Street.
	footprint(117, 182, 144, 207), footprint(116, 211, 144, 238),
	footprint(181, 183, 268, 234),
	footprint(187, 252, 277, 294), footprint(135, 282, 181, 325),
	footprint(330, 181, 382, 227), footprint(329, 266, 368, 290), footprint(331, 294, 369, 318),
	footprint(438, 191, 471, 226), footprint(440, 226, 467, 255),
	footprint(509, 184, 570, 237), footprint(439, 287, 487, 313),
	footprint(525, 255, 595, 321),
	footprint(26, 258, 66, 290), footprint(63, 294, 105, 326),
})

return table.freeze({
	Width = 640,
	Height = 360,
	StudsPerPixel = 0.25,
	WorldX = 384,
	WorldY = 12,
	WorldZ = 0,
	Spawn = table.freeze({ x = 412, y = 209 }),
	Stations = stations,
	Footprints = footprints,
})
