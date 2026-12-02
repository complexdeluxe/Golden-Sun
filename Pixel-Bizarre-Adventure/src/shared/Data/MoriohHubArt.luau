--!strict
-- Art for the single-screen Morioh hub, drawn on a 640 x 360 canvas.
-- Generated from hub_sprites.json (hub-concept/ingame in the project files).
-- Each sprite is a rect on the map plus its offset in the day and night sheets,
-- which share one layout. Stations open when clicked.

local Hub = require("../Contracts/HubTypes")

export type Sprite = {
	read x: number, read y: number, read w: number, read h: number,
	read sheetX: number, read sheetY: number,
	read action: Hub.PublicHubStation?, read label: string?,
}

local function sprite(x: number, y: number, w: number, h: number, sheetX: number, sheetY: number): Sprite
	return table.freeze({ x = x, y = y, w = w, h = h, sheetX = sheetX, sheetY = sheetY })
end

local function station(x: number, y: number, w: number, h: number, sheetX: number, sheetY: number, action: Hub.PublicHubStation, label: string): Sprite
	return table.freeze({ x = x, y = y, w = w, h = h, sheetX = sheetX, sheetY = sheetY, action = action, label = label })
end

return table.freeze({
	Width = 640,
	Height = 360,
	-- Image assets owned by the group.
	Images = table.freeze({
		BackgroundDay = "rbxassetid://137878973390110", -- hub_bg_day.png 640 x 360
		BackgroundNight = "rbxassetid://112279348358425", -- hub_bg_night.png 640 x 360
		SheetDay = "rbxassetid://110089649757653", -- hub_sprites_day.png 1024 x 214
		SheetNight = "rbxassetid://101448564580183", -- hub_sprites_night.png 1024 x 214
	}),
	-- The back row sits behind the street; everything else is sorted by its base.
	BackRow = table.freeze({ "hall", "guild_hall", "station", "darby", "black_market" }),
	Plaza = table.freeze({ "clinic", "blacksmith", "bazaar", "expeditions", "raid_gem", "statue", "alchemist", "catacombs" }),
	CarColors = table.freeze({ "purple", "yellow", "green", "blue", "red" }),
	-- Street lane (y of a car sprite's top) and the plaza edge players stay below.
	StreetTop = 190,
	StreetBottom = 216,
	Sprites = table.freeze({
		alchemist = station(420, 312, 74, 46, 98, 168, "Closed", "Alchemist"),
		bazaar = station(414, 226, 172, 60, 604, 0, "Shop", "Bazaar"),
		black_market = station(568, 146, 64, 44, 174, 168, "Closed", "Black Market"),
		blacksmith = station(136, 218, 82, 58, 778, 0, "Smith", "Blacksmith"),
		car_blue = sprite(299, 190, 47, 28, 477, 168),
		car_blue_left = sprite(294, 190, 47, 28, 722, 168),
		car_green = sprite(299, 190, 47, 28, 428, 168),
		car_green_left = sprite(294, 190, 47, 28, 673, 168),
		car_purple = sprite(299, 190, 47, 28, 330, 168),
		car_purple_left = sprite(294, 190, 47, 28, 575, 168),
		car_red = sprite(299, 190, 47, 28, 526, 168),
		car_red_left = sprite(294, 190, 47, 28, 771, 168),
		car_yellow = sprite(299, 190, 47, 28, 379, 168),
		car_yellow_left = sprite(294, 190, 47, 28, 624, 168),
		catacombs = station(524, 308, 90, 50, 912, 0, "Closed", "The Catacombs"),
		clinic = station(8, 222, 88, 44, 240, 168, "Clinic", "Cyberware Clinic"),
		darby = station(428, 120, 104, 72, 300, 0, "Parlor", "D'Arby's Parlor"),
		expeditions = station(52, 308, 96, 46, 0, 168, "Activities", "Expedition Board"),
		guild_hall = station(162, 128, 86, 66, 406, 0, "Closed", "Guild Hall"),
		hall = station(30, 128, 108, 62, 494, 0, "Hall", "Hall of Ancestors"),
		raid_gem = station(189, 303, 48, 55, 862, 0, "Closed", "Raid Gem"),
		station = station(250, 34, 156, 166, 0, 0, "SetOut", "Morioh Station"),
		statue = station(302, 216, 50, 92, 248, 0, "Closed", "Rankings"),
		statue_aura = sprite(283, 198, 88, 122, 158, 0),
		train = sprite(4, 106, 176, 26, 820, 168),
	}) :: { [string]: Sprite },
})
