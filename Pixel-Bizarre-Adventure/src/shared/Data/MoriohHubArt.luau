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
	local entry: Sprite = { x = x, y = y, w = w, h = h, sheetX = sheetX, sheetY = sheetY }
	return table.freeze(entry)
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
		SheetDay = "rbxassetid://122388755107998", -- hub_sprites_day_v2.png 1024 x 214
		SheetNight = "rbxassetid://130919317007467", -- hub_sprites_night_v2.png 1024 x 214
		-- Yellow hover outlines (hub_outline.png 1024 x 172): each is the
		-- sprite's silhouette grown by OutlinePad on every side.
		Outline = "rbxassetid://129008950306956",
	}),
	-- The back row sits behind the street; everything else is sorted by its base.
	BackRow = table.freeze({ "hall", "guild_hall", "station", "darby", "black_market" }),
	Plaza = table.freeze({ "clinic", "blacksmith", "bazaar", "expeditions", "raid_gem", "statue", "alchemist", "catacombs" }),
	-- Under construction: drawn washed out in the sheets, with no hover or click.
	Construction = table.freeze({ guild_hall = true, black_market = true, raid_gem = true, alchemist = true, catacombs = true }) :: { [string]: boolean },
	-- Not open yet but not under construction: drawn as is, with no hover or click.
	Inactive = table.freeze({ statue = true }) :: { [string]: boolean },
	OutlinePad = 3,
	Outlines = table.freeze({
		station = table.freeze({ x = 0, y = 0 }),
		darby = table.freeze({ x = 162, y = 0 }),
		hall = table.freeze({ x = 272, y = 0 }),
		bazaar = table.freeze({ x = 386, y = 0 }),
		blacksmith = table.freeze({ x = 564, y = 0 }),
		expeditions = table.freeze({ x = 652, y = 0 }),
		clinic = table.freeze({ x = 754, y = 0 }),
	}) :: { [string]: { x: number, y: number } },
	-- Name boxes, centred on these map points (marked by Complex).
	NameBoxes = table.freeze({
		hall = table.freeze({ x = 84, y = 118 }),
		darby = table.freeze({ x = 480, y = 116 }),
		station = table.freeze({ x = 328, y = 186 }),
		clinic = table.freeze({ x = 62, y = 216 }),
		blacksmith = table.freeze({ x = 177, y = 214 }),
		bazaar = table.freeze({ x = 500, y = 224 }),
		expeditions = table.freeze({ x = 100, y = 302 }),
	}) :: { [string]: { x: number, y: number } },
	-- Hub music. Day and night each rotate their three tracks; a player's
	-- first daytime ever always opens with Morioh Cho Radio (Day[1]).
	Music = table.freeze({
		Day = table.freeze({
			"rbxassetid://83983360552979", -- Morioh Cho Radio
			"rbxassetid://98421906111429", -- The Stardust Man Appears
			"rbxassetid://105260397580707", -- Peaceful Street Corner
		}),
		Night = table.freeze({
			"rbxassetid://138620765175753", -- The Hand
			"rbxassetid://137858601124217", -- Diamond is Unbreakable (Stand Activated)
			"rbxassetid://118287454745660", -- Diamond is Unbreakable ~Main Theme~
		}),
	}),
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
		clinic = station(18, 222, 88, 44, 240, 168, "Clinic", "Cyberware Clinic"),
		darby = station(428, 120, 104, 72, 300, 0, "Parlor", "D'Arby's Parlor"),
		expeditions = station(52, 308, 96, 46, 0, 168, "Activities", "Expedition Board"),
		guild_hall = station(152, 128, 86, 66, 406, 0, "Closed", "Guild Hall"),
		hall = station(30, 128, 108, 62, 494, 0, "Hall", "Hall of Ancestors"),
		raid_gem = station(189, 303, 48, 55, 862, 0, "Closed", "Raid Gem"),
		station = station(250, 34, 156, 166, 0, 0, "SetOut", "Morioh Station"),
		statue = station(302, 216, 50, 92, 248, 0, "Closed", "Rankings"),
		statue_aura = sprite(283, 198, 88, 122, 158, 0),
		train = sprite(4, 106, 176, 26, 820, 168),
	}) :: { [string]: Sprite },
})
