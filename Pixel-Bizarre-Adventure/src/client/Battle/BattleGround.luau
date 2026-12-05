--!strict
-- Location-matched pixel ground (stretching to the bottom of the 320 x 180
-- screen) and crisp pixel drop shadows under fighters.
--
-- Shared by CombatHudV2 and TutorialScene so the battlefield ground never cuts
-- off into a black void when the combat dock slides in or out.

local PixelUi = require(script.Parent.PixelUi)

export type GroundTheme = "Grass" | "Sand" | "SnowRock" | "Street" | "Stone" | "WetMud"

type Palette = {
	edge: Color3,
	top: Color3,
	mid: Color3,
	deep: Color3,
	accentA: Color3,
	accentB: Color3,
	speck: Color3,
	style: "Tufts" | "Ripples" | "Rocks" | "Slabs" | "Puddles",
}

local PALETTES: { [GroundTheme]: Palette } = {
	Grass = {
		edge = Color3.fromHex("#364d2b"),
		top = Color3.fromHex("#5c7a42"),
		mid = Color3.fromHex("#4f6b38"),
		deep = Color3.fromHex("#425a2f"),
		accentA = Color3.fromHex("#3b5229"),
		accentB = Color3.fromHex("#708f50"),
		speck = Color3.fromHex("#d8c98a"),
		style = "Tufts",
	},
	Sand = {
		edge = Color3.fromHex("#9c7848"),
		top = Color3.fromHex("#d4b172"),
		mid = Color3.fromHex("#c49e5f"),
		deep = Color3.fromHex("#ad874c"),
		accentA = Color3.fromHex("#9e7942"),
		accentB = Color3.fromHex("#e3c58a"),
		speck = Color3.fromHex("#8a6639"),
		style = "Ripples",
	},
	SnowRock = {
		edge = Color3.fromHex("#526175"),
		top = Color3.fromHex("#8b99ab"),
		mid = Color3.fromHex("#728094"),
		deep = Color3.fromHex("#5c687a"),
		accentA = Color3.fromHex("#485263"),
		accentB = Color3.fromHex("#cdd8e6"),
		speck = Color3.fromHex("#e6eef7"),
		style = "Rocks",
	},
	Street = {
		edge = Color3.fromHex("#2c2a38"),
		top = Color3.fromHex("#484654"),
		mid = Color3.fromHex("#3d3b47"),
		deep = Color3.fromHex("#32303b"),
		accentA = Color3.fromHex("#282630"),
		accentB = Color3.fromHex("#5b5969"),
		speck = Color3.fromHex("#6c6a7a"),
		style = "Slabs",
	},
	Stone = {
		edge = Color3.fromHex("#252130"),
		top = Color3.fromHex("#403a4f"),
		mid = Color3.fromHex("#353042"),
		deep = Color3.fromHex("#2a2636"),
		accentA = Color3.fromHex("#1f1b29"),
		accentB = Color3.fromHex("#524b63"),
		speck = Color3.fromHex("#69617a"),
		style = "Slabs",
	},
	WetMud = {
		edge = Color3.fromHex("#1e202b"),
		top = Color3.fromHex("#333540"),
		mid = Color3.fromHex("#2a2c36"),
		deep = Color3.fromHex("#21232b"),
		accentA = Color3.fromHex("#191b22"),
		accentB = Color3.fromHex("#48526b"),
		speck = Color3.fromHex("#607094"),
		style = "Puddles",
	},
}

local STAGE_THEME: { [string]: GroundTheme } = {
	TutorialStage = "WetMud",
	OgreStreetStage = "Street",
	NightAlleyStage = "Street",
	BlackSabbathStage = "Street",
	TokyoJailStage = "Stone",
	TokyoSchoolyardStage = "Grass",
	TigerBalmGardenStage = "Grass",
	OgreHideoutStage = "Stone",
	DioCastleStage = "Stone",
	RomeCatacombsStage = "Stone",
	SkeletonHeelStoneStage = "SnowRock",
	CalcuttaStage = "Sand",
	DesertedTownStage = "Sand",
	CairoRoadStage = "Sand",
	CairoAlleyStage = "Sand",
	CairoBridgeStage = "Sand",
	DioMansionGatesStage = "Stone",
	DioMansionHallStage = "Stone",
	MoriohTownStage = "Street",
	NijimuraHouseStage = "Stone",
	BoyoyoingCapeStage = "Grass",
	TailorDistrictStage = "Street",
	KiraEstateStage = "Stone",
	ChaosInMoriohStage = "Street",
	NaplesTrainStationStage = "Street",
	VeniceCanalsStage = "Stone",
	RomeStreetsStage = "Street",
	RomeOutskirtsStage = "Grass",
	RomanColosseumStage = "Stone",
	RomeSanctumStage = "Stone",
}

local BattleGround = {}

function BattleGround.themeFor(stageAssetKey: string?, stageTag: string?): GroundTheme
	if stageAssetKey and STAGE_THEME[stageAssetKey] then
		return STAGE_THEME[stageAssetKey]
	end
	if stageTag == "WaterRain" then
		return "WetMud"
	elseif stageTag == "Night" then
		return "Street"
	end
	return "Grass"
end

-- Draws a full-width pixel ground from `horizonY` down to NATIVE_HEIGHT (180).
function BattleGround.draw(parent: Frame, stageAssetKey: string?, stageTag: string?, horizonY: number): Frame
	local theme = BattleGround.themeFor(stageAssetKey, stageTag)
	local p = PALETTES[theme]
	local w = PixelUi.NATIVE_WIDTH
	local h = PixelUi.NATIVE_HEIGHT - horizonY
	local ground = PixelUi.frame(parent, "Ground", 0, horizonY, w, h, p.mid)
	ground.ZIndex = 2

	-- Soft multi-step blend strip above the ground so it merges smoothly into any stage backdrop.
	for step = 1, 3 do
		local blend = PixelUi.frame(parent, `GroundBlend{step}`, 0, horizonY - step * 3, w, 3, p.edge)
		blend.BackgroundTransparency = 0.25 + step * 0.22
		blend.ZIndex = 2
	end

	-- Horizon seam + subtle 3-band depth shading (lighter near horizon, deeper at bottom).
	PixelUi.frame(ground, "Edge", 0, 0, w, 2, p.edge)
	PixelUi.frame(ground, "TopBand", 0, 2, w, math.max(12, math.floor(h * 0.34)), p.top)
	local deepY = math.floor(h * 0.68)
	PixelUi.frame(ground, "DeepBand", 0, deepY, w, h - deepY, p.deep)

	-- Deterministic pixel texture so the ground never flickers across rerenders.
	if p.style == "Tufts" then
		for i = 0, 35 do
			local x = (i * 43 + 9) % (w - 6) + 2
			local y = 5 + ((i * 29 + 7) % (h - 9))
			PixelUi.frame(ground, `TuftA{i}`, x, y, 1, 3, p.accentA)
			PixelUi.frame(ground, `TuftB{i}`, x + 2, y + 1, 1, 2, p.accentB)
			if i % 5 == 0 then
				PixelUi.frame(ground, `Flower{i}`, x + 4, y + 1, 1, 1, p.speck)
			end
		end
	elseif p.style == "Ripples" then
		for i = 0, 25 do
			local x = (i * 53 + 11) % (w - 14) + 2
			local y = 5 + ((i * 23 + 5) % (h - 8))
			PixelUi.frame(ground, `RipA{i}`, x, y, 8 + (i % 6), 1, p.accentB)
			PixelUi.frame(ground, `RipB{i}`, x + 2, y + 1, 6 + (i % 5), 1, p.accentA)
			if i % 4 == 0 then
				PixelUi.frame(ground, `Peb{i}`, x + 1, y + 3, 2, 1, p.speck)
			end
		end
	elseif p.style == "Rocks" then
		for i = 0, 27 do
			local x = (i * 47 + 13) % (w - 12) + 2
			local y = 5 + ((i * 31 + 3) % (h - 9))
			PixelUi.frame(ground, `Rock{i}`, x, y, 5 + (i % 5), 2, p.accentA)
			PixelUi.frame(ground, `Snow{i}`, x + 1, y - 1, 4 + (i % 4), 1, p.accentB)
			if i % 3 == 0 then
				PixelUi.frame(ground, `Frost{i}`, x + 6, y + 2, 2, 1, p.speck)
			end
		end
	elseif p.style == "Slabs" then
		-- Horizontal paving seams and staggered vertical joints.
		local rows = { 14, 28, 44, 62 }
		for r, ry in rows do
			if ry < h - 2 then
				PixelUi.frame(ground, `SeamH{r}`, 0, ry, w, 1, p.accentA)
				PixelUi.frame(ground, `HiH{r}`, 0, ry + 1, w, 1, p.accentB)
				local step = 32 + (r - 1) * 6
				local offset = (r % 2) * 16
				local nextY = rows[r + 1] or h
				for x = offset, w - 4, step do
					PixelUi.frame(ground, `SeamV{r}_{x}`, x, ry, 1, math.min(nextY - ry, h - ry), p.accentA)
				end
			end
		end
		for i = 0, 17 do
			local x = (i * 61 + 7) % (w - 8) + 2
			local y = 6 + ((i * 19 + 4) % (h - 10))
			PixelUi.frame(ground, `Crack{i}`, x, y, 3, 1, p.speck)
		end
	elseif p.style == "Puddles" then
		for i = 0, 21 do
			local x = (i * 59 + 13) % (w - 18) + 3
			local y = 6 + ((i * 27 + 5) % (h - 10))
			local pw = 8 + (i % 7)
			PixelUi.frame(ground, `Mud{i}`, x, y, pw, 2, p.accentA)
			if i % 2 == 0 then
				PixelUi.frame(ground, `Pud{i}`, x + 1, y, pw - 2, 1, p.accentB)
				PixelUi.frame(ground, `Glint{i}`, x + 2, y, 2, 1, p.speck)
			end
		end
	end

	return ground
end

-- Crisp 3-row pixel oval drop shadow placed under a 96 x 96 fighter's feet.
function BattleGround.shadow(parent: Frame, feetRow: number, wide: boolean?): Frame
	local w = if wide then 36 else 26
	local h = 6
	local shadow = PixelUi.frame(parent, "Shadow", (96 - w) // 2, feetRow - 3, w, h)
	shadow.ZIndex = 0
	local dark = Color3.fromHex("#0c0914")
	local top = PixelUi.frame(shadow, "Top", 3, 0, w - 6, 1, dark)
	top.BackgroundTransparency = 0.52
	local mid = PixelUi.frame(shadow, "Mid", 1, 1, w - 2, 3, dark)
	mid.BackgroundTransparency = 0.42
	local bot = PixelUi.frame(shadow, "Bot", 3, 4, w - 6, 1, dark)
	bot.BackgroundTransparency = 0.56
	return shadow
end

return BattleGround
