--!strict

type Footprint = { read left: number, read top: number, read right: number, read bottom: number }

local function footprint(left: number, top: number, right: number, bottom: number): Footprint
	return table.freeze({ left = left, top = top, right = right, bottom = bottom })
end

-- Buildings are clicked on screen (MoriohHubScene), so the town has no
-- prompts. Players walk the plaza below the street (y >= PlazaTop on the
-- 640x360 art) and are blocked by the base of each plaza building.
local PLAZA_TOP = 222
local footprints = table.freeze({
	footprint(0, 0, 640, PLAZA_TOP), -- the street, the train and the back row
	footprint(12, 244, 92, 264), -- clinic
	footprint(140, 250, 214, 274), -- blacksmith
	footprint(418, 260, 582, 284), -- bazaar
	footprint(56, 331, 144, 352), -- expeditions
	footprint(193, 332, 233, 356), -- raid_gem
	footprint(306, 282, 348, 306), -- statue
	footprint(424, 335, 490, 356), -- alchemist
	footprint(528, 333, 610, 356), -- catacombs
})

return table.freeze({
	Width = 640,
	Height = 360,
	StudsPerPixel = 0.25,
	WorldX = 384,
	WorldY = 12,
	WorldZ = 0,
	PlazaTop = PLAZA_TOP,
	Spawn = table.freeze({ x = 320, y = 334 }),
	Footprints = footprints,
})
