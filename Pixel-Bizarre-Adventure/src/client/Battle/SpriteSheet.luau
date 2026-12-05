--!strict
-- Plays a horizontal or 2D-grid fighter sheet from AssetManifest on a 96 x 96 canvas.
--
-- Each cell is 96 x 96 grounded on row 88. Stand-only sheets uploaded as 2D grids
-- (multiple clip rows of up to 10 frames) index col/row via GRID_SHEETS.
-- Static enemy battle idles mapped in SHEET_FOR_STATIC keep using their legacy sheets.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AssetManifest = require(ReplicatedStorage.Shared.Contracts.AssetManifest)

export type Clip = "idle" | "guard" | "hit" | "basic" | "skill" | "heavy" | "finisher"

export type Sheet = {
	key: AssetManifest.AssetKey,
	assetId: string,
	frames: number,
	cols: number?,
	clips: { [Clip]: { number } },
}

export type Player = {
	play: (self: Player, clip: Clip, finished: (() -> ())?) -> (),
	current: (self: Player) -> (Clip, number),
	destroy: (self: Player) -> (),
}

local FRAME = 96
local UNSET = "rbxassetid://0"

-- Legacy 1D horizontal enemy/mixed sheets (960 x 96).
local FRAME_COUNTS: { [string]: number } = {
	HierophantGreenSheet = 10,
	MagiciansRedSheet = 10,
	StarPlatinumSheet = 10,
	TheWorldSheet = 10,
	EmperorSheet = 10,
	AnubisSheet = 10,
}

-- Static battle idles whose character has a sheet.
local SHEET_FOR_STATIC: { [string]: string } = {
	KakyoinIdle = "HierophantGreenSheet",
	AvdolIdle = "MagiciansRedSheet",
	BlackSabbathIdle = "BlackSabbathStandSheet",
}

-- 1-based frame numbers per state for legacy 1D sheets.
local TEN_FRAME_CLIPS: { [Clip]: { number } } = {
	idle = { 1, 2 },
	guard = { 3 },
	hit = { 4 },
	basic = { 5, 6 },
	skill = { 7 },
	heavy = { 8, 9 },
	finisher = { 10 },
}

local CLIPS_FOR_KEY: { [string]: { [Clip]: { number } } } = {}

-- 2D-grid Stand-only sprite sheets packed per clip row.
local GRID_SHEETS: { [string]: { cols: number, frames: number, clips: { [Clip]: { number } } } } = {
	SilverChariotSheet = { cols = 4, frames = 16, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 5, 6, 7 }, skill = { 9, 10 }, heavy = { 9, 10 }, finisher = { 13, 14, 15, 16 } } },
	EchoesStandSheet = { cols = 5, frames = 10, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 1 }, skill = { 6, 7, 8, 9, 10 }, heavy = { 6, 7, 8, 9, 10 }, finisher = { 6, 7, 8, 9, 10 } } },
	BlackSabbathStandSheet = { cols = 4, frames = 12, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 5, 6, 7, 8 }, skill = { 9, 10, 11, 12 }, heavy = { 9, 10, 11, 12 }, finisher = { 9, 10, 11, 12 } } },
	HierophantGreenStandSheet = { cols = 6, frames = 30, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 7, 8, 9, 10, 11, 12 }, skill = { 13, 14, 15, 16, 17 }, heavy = { 13, 14, 15, 16, 17 }, finisher = { 25, 26, 27, 28, 29 } } },
	TheFoolStandSheet = { cols = 3, frames = 6, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 4, 5, 6 }, skill = { 4, 5, 6 }, heavy = { 4, 5, 6 }, finisher = { 4, 5, 6 } } },
	StarPlatinumStandSheet = { cols = 8, frames = 48, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 9, 10, 11, 12, 13, 14 }, skill = { 17, 18, 19, 20, 21, 22 }, heavy = { 25, 26, 27, 28, 29 }, finisher = { 41, 42, 43, 44, 45, 46, 47 } } },
	TheWorldStandSheet = { cols = 9, frames = 54, clips = { idle = { 1, 2, 3, 4 }, guard = { 1 }, hit = { 1 }, basic = { 10, 11, 12, 13, 14, 15 }, skill = { 19, 20, 21, 22, 23, 24, 25, 26 }, heavy = { 28, 29, 30, 31, 32, 33 }, finisher = { 46, 47, 48, 49, 50, 51, 52, 53, 54 } } },
	ShadowTheWorldStandSheet = { cols = 6, frames = 36, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 7, 8, 9, 10, 11, 12 }, skill = { 13, 14, 15, 16 }, heavy = { 19, 20, 21, 22, 23, 24 }, finisher = { 31, 32, 33, 34 } } },
	CreamStandSheet = { cols = 10, frames = 60, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13, 14, 15, 16 }, skill = { 21, 22, 23, 24 }, heavy = { 31, 32, 33, 34, 35 }, finisher = { 51, 52, 53, 54, 55, 56, 57 } } },
	CrazyDiamondStandSheet = { cols = 10, frames = 60, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13, 14, 15, 16 }, skill = { 21, 22, 23, 24, 25, 26 }, heavy = { 31, 32, 33, 34, 35, 36, 37 }, finisher = { 51, 52, 53, 54, 55, 56, 57 } } },
	TheHandStandSheet = { cols = 5, frames = 10, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 6, 7, 8, 9, 10 }, skill = { 6, 7, 8, 9, 10 }, heavy = { 6, 7, 8, 9, 10 }, finisher = { 6, 7, 8, 9, 10 } } },
	HeavensDoorStandSheet = { cols = 5, frames = 10, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 6, 7, 8, 9, 10 }, skill = { 6, 7, 8, 9, 10 }, heavy = { 6, 7, 8, 9, 10 }, finisher = { 6, 7, 8, 9, 10 } } },
	RedHotChiliPepperStandSheet = { cols = 5, frames = 20, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 6, 7, 8 }, skill = { 11, 12, 13 }, heavy = { 11, 12, 13 }, finisher = { 16, 17, 18, 19, 20 } } },
	KillerQueenStandSheet = { cols = 10, frames = 60, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13, 14, 15, 16, 17 }, skill = { 21, 22, 23, 24, 25, 26, 27 }, heavy = { 31, 32, 33, 34, 35, 36, 37, 38 }, finisher = { 51, 52, 53, 54, 55, 56, 57, 58 } } },
	HighwayStarStandSheet = { cols = 4, frames = 12, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 5, 6, 7 }, skill = { 9, 10, 11, 12 }, heavy = { 9, 10, 11, 12 }, finisher = { 9, 10, 11, 12 } } },
	GoldExperienceStandSheet = { cols = 10, frames = 60, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13, 14, 15, 16 }, skill = { 21, 22, 23, 24, 25, 26, 27 }, heavy = { 31, 32, 33, 34, 35, 36 }, finisher = { 51, 52, 53, 54, 55, 56, 57, 58, 59, 60 } } },
	StickyFingersStandSheet = { cols = 5, frames = 15, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 6, 7, 8, 9 }, skill = { 11, 12, 13, 14, 15 }, heavy = { 11, 12, 13, 14, 15 }, finisher = { 11, 12, 13, 14, 15 } } },
	SpiceGirlStandSheet = { cols = 10, frames = 50, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13, 14, 15, 16 }, skill = { 21, 22, 23, 24, 25 }, heavy = { 21, 22, 23, 24, 25 }, finisher = { 41, 42, 43, 44 } } },
	KingCrimsonStandSheet = { cols = 10, frames = 60, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13, 14, 15, 16 }, skill = { 21, 22, 23, 24, 25, 26 }, heavy = { 31, 32, 33, 34, 35, 36 }, finisher = { 51, 52, 53, 54, 55, 56, 57, 58, 59 } } },
	GoldExperienceRequiemStandSheet = { cols = 1, frames = 1, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 1 }, skill = { 1 }, heavy = { 1 }, finisher = { 1 } } },
	MoodyBluesStandSheet = { cols = 10, frames = 60, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13, 14, 15, 16 }, skill = { 21, 22, 23 }, heavy = { 31, 32, 33, 34, 35 }, finisher = { 51 } } },
	TheGratefulDeadStandSheet = { cols = 10, frames = 30, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 1 }, skill = { 11, 12, 13, 14, 15, 16, 17, 18, 19, 20 }, heavy = { 11, 12, 13, 14, 15, 16, 17, 18, 19, 20 }, finisher = { 21, 22, 23, 24, 25, 26, 27, 28 } } },
	GreenDayStandSheet = { cols = 10, frames = 50, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13, 14, 15, 16 }, skill = { 21, 22, 23, 24, 25 }, heavy = { 21, 22, 23, 24, 25 }, finisher = { 41, 42, 43, 44, 45, 46, 47, 48 } } },
	D4cStandSheet = { cols = 9, frames = 54, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 10, 11, 12, 13, 14 }, skill = { 19, 20, 21, 22, 23 }, heavy = { 28, 29, 30, 31, 32, 33 }, finisher = { 46, 47, 48, 49 } } },
	DiverDownStandSheet = { cols = 5, frames = 20, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 6, 7, 8 }, skill = { 11, 12 }, heavy = { 11, 12 }, finisher = { 16, 17, 18, 19, 20 } } },
	KillerQueenP8StandSheet = { cols = 7, frames = 28, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 8, 9, 10, 11, 12, 13 }, skill = { 15, 16, 17, 18, 19, 20, 21 }, heavy = { 15, 16, 17, 18, 19, 20, 21 }, finisher = { 22, 23, 24, 25, 26, 27, 28 } } },
	KingCrimsonRequiemStandSheet = { cols = 10, frames = 60, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13, 14, 15, 16 }, skill = { 21, 22, 23, 24, 25, 26 }, heavy = { 31, 32, 33, 34, 35, 36 }, finisher = { 51, 52, 53, 54, 55, 56, 57, 58, 59 } } },
	KissStandSheet = { cols = 4, frames = 16, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 5, 6, 7 }, skill = { 9, 10 }, heavy = { 9, 10 }, finisher = { 13, 14, 15, 16 } } },
	ScaryMonstersStandSheet = { cols = 7, frames = 28, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 8, 9, 10 }, skill = { 15, 16 }, heavy = { 15, 16 }, finisher = { 22, 23, 24, 25, 26, 27, 28 } } },
	SoftAndWetStandSheet = { cols = 8, frames = 40, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 9, 10, 11, 12, 13, 14 }, skill = { 17, 18, 19, 20, 21 }, heavy = { 17, 18, 19, 20, 21 }, finisher = { 33, 34, 35, 36, 37, 38, 39, 40 } } },
	StarPlatinumTheWorldStandSheet = { cols = 10, frames = 60, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13, 14, 15, 16 }, skill = { 21, 22, 23, 24 }, heavy = { 31, 32, 33, 34, 35 }, finisher = { 51, 52, 53, 54, 55, 56, 57 } } },
	StoneFreeStandSheet = { cols = 7, frames = 14, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 1 }, skill = { 8, 9, 10, 11, 12, 13, 14 }, heavy = { 8, 9, 10, 11, 12, 13, 14 }, finisher = { 8, 9, 10, 11, 12, 13, 14 } } },
	TheWorldAuStandSheet = { cols = 10, frames = 60, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13 }, skill = { 21, 22, 23, 24, 25 }, heavy = { 31, 32, 33, 34, 35, 36, 37, 38, 39, 40 }, finisher = { 51, 52, 53, 54, 55 } } },
	TuskAct4StandSheet = { cols = 10, frames = 50, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13, 14, 15 }, skill = { 21, 22, 23, 24, 25, 26, 27 }, heavy = { 21, 22, 23, 24, 25, 26, 27 }, finisher = { 41, 42, 43, 44, 45 } } },
	WeatherReportStandSheet = { cols = 10, frames = 50, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13, 14, 15, 16 }, skill = { 21, 22, 23, 24, 25 }, heavy = { 21, 22, 23, 24, 25 }, finisher = { 41, 42, 43, 44, 45, 46, 47 } } },
	WhitesnakeStandSheet = { cols = 7, frames = 28, clips = { idle = { 1 }, guard = { 1 }, hit = { 1 }, basic = { 8, 9, 10, 11 }, skill = { 15, 16, 17, 18, 19, 20, 21 }, heavy = { 15, 16, 17, 18, 19, 20, 21 }, finisher = { 22, 23, 24 } } },
	WonderOfUStandSheet = { cols = 10, frames = 60, clips = { idle = { 1, 2, 3, 4, 5, 6, 7 }, guard = { 1 }, hit = { 1 }, basic = { 11, 12, 13, 14, 15, 16 }, skill = { 21, 22, 23, 24, 25, 26, 27, 28, 29 }, heavy = { 31, 32, 33, 34, 35, 36, 37, 38 }, finisher = { 51, 52, 53, 54, 55, 56, 57, 58, 59 } } },
}

-- Seconds per frame, and how long the last frame of a one-shot is held
-- before returning to idle. The manifest gives no timing.
local IDLE_FRAME_SECONDS = 0.45
local ACTION_FRAME_SECONDS = 0.1
local HOLD_SECONDS: { [Clip]: number } = {
	guard = 0.45,
	hit = 0.3,
	basic = 0.2,
	skill = 0.3,
	heavy = 0.3,
	finisher = 0.4,
}

local SpriteSheet = {}

SpriteSheet.FRAME = FRAME

-- The sheet for a server spriteKey, or nil when it has none or it is unset.
function SpriteSheet.forKey(spriteKey: string?): Sheet?
	if spriteKey == nil then
		return nil
	end
	local gridKey = if GRID_SHEETS[spriteKey] then spriteKey elseif SHEET_FOR_STATIC[spriteKey] and GRID_SHEETS[SHEET_FOR_STATIC[spriteKey]] then SHEET_FOR_STATIC[spriteKey] else nil
	if gridKey then
		local id = (AssetManifest :: any)[gridKey]
		if type(id) ~= "string" or id == UNSET then
			return nil
		end
		local g = GRID_SHEETS[gridKey]
		return { key = gridKey :: any, assetId = id, frames = g.frames, cols = g.cols, clips = g.clips }
	end
	local key = if FRAME_COUNTS[spriteKey] then spriteKey else SHEET_FOR_STATIC[spriteKey]
	if key == nil then
		return nil
	end
	local id = (AssetManifest :: any)[key]
	if type(id) ~= "string" or id == UNSET then
		return nil
	end
	return { key = key :: any, assetId = id, frames = FRAME_COUNTS[key], clips = CLIPS_FOR_KEY[key] or TEN_FRAME_CLIPS }
end

-- The frames a clip plays on this sheet. Idle always has at least frame 1.
function SpriteSheet.framesFor(sheet: Sheet, clip: Clip): { number }
	local frames: { number } = {}
	for _, frame in sheet.clips[clip] do
		if frame <= sheet.frames then
			table.insert(frames, frame)
		end
	end
	if #frames == 0 and clip ~= "idle" then
		return SpriteSheet.framesFor(sheet, "idle")
	end
	if #frames == 0 then
		frames = { 1 }
	end
	return frames
end

-- Shows `frame` (1-based) on the image. Mirrors by flipping the rect.
function SpriteSheet.showFrame(image: ImageLabel, frame: number, facingLeft: boolean, cols: number?)
	if cols and cols > 0 then
		local col = (frame - 1) % cols
		local row = math.floor((frame - 1) / cols)
		if facingLeft then
			image.ImageRectOffset = Vector2.new((col + 1) * FRAME, row * FRAME)
			image.ImageRectSize = Vector2.new(-FRAME, FRAME)
		else
			image.ImageRectOffset = Vector2.new(col * FRAME, row * FRAME)
			image.ImageRectSize = Vector2.new(FRAME, FRAME)
		end
		return
	end
	if facingLeft then
		image.ImageRectOffset = Vector2.new(frame * FRAME, 0)
		image.ImageRectSize = Vector2.new(-FRAME, FRAME)
	else
		image.ImageRectOffset = Vector2.new((frame - 1) * FRAME, 0)
		image.ImageRectSize = Vector2.new(FRAME, FRAME)
	end
end

-- Starts the idle loop on `image`. One-shots return to idle on their own.
-- The loop stops when the image leaves the DataModel or destroy() is called.
function SpriteSheet.player(image: ImageLabel, sheet: Sheet, facingLeft: boolean): Player
	local token = 0
	local clip: Clip = "idle"
	local frame = 1
	local alive = true

	local function show(value: number)
		frame = value
		SpriteSheet.showFrame(image, value, facingLeft, sheet.cols)
	end

	local function running(mine: number): boolean
		return alive and token == mine and image.Parent ~= nil
	end

	local function idle()
		token += 1
		local mine = token
		clip = "idle"
		local frames = SpriteSheet.framesFor(sheet, "idle")
		local index = 1
		show(frames[index])
		if #frames < 2 then
			return
		end
		task.spawn(function()
			while true do
				task.wait(IDLE_FRAME_SECONDS)
				if not running(mine) then
					return
				end
				index = index % #frames + 1
				show(frames[index])
			end
		end)
	end

	local self = {} :: Player

	function self.play(_self: Player, wanted: Clip, finished: (() -> ())?)
		if not alive then
			return
		end
		if wanted == "idle" then
			idle()
			return
		end
		token += 1
		local mine = token
		clip = wanted
		local frames = SpriteSheet.framesFor(sheet, wanted)
		show(frames[1])
		task.spawn(function()
			for i = 2, #frames do
				task.wait(ACTION_FRAME_SECONDS)
				if not running(mine) then
					return
				end
				show(frames[i])
			end
			task.wait(HOLD_SECONDS[wanted] or 0.2)
			if running(mine) then
				if finished then finished() end
				if running(mine) then idle() end
			end
		end)
	end

	function self.current(_self: Player): (Clip, number)
		return clip, frame
	end

	function self.destroy(_self: Player)
		alive = false
		token += 1
	end

	image.Destroying:Once(function()
		alive = false
	end)

	idle()
	return self
end

return SpriteSheet
