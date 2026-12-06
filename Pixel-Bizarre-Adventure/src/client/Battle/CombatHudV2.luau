--!strict
-- Combat HUD v2 (compact layout): the Phase 2 Black Sabbath sandbox screen on
-- the 320 x 180 grid, following the compact "big arena + bottom dock" concept.
--
-- Like the tutorial screen, it only shows what the server's SandboxSnapshot
-- says and reports presses through callbacks. It never decides damage, odds,
-- legality or turn order itself.
--
-- Two layers share one screen rectangle (PixelUi.layeredRoot):
--   world   320 x 180, integer-scaled and pixelated: the stage and the 96 x 96
--           fighter sprites (with the fire aura and hit flash).
--   overlay 640 x 360 at half the world's scale: every plate, banner, chip,
--           dock pane, tooltip and the log, with 1 px borders and 14-16 px text.
-- Layout numbers below are in world pixels; the Hud grid doubles them.
--
-- Layout (native pixels):
--   arena (y 0-126)  stage, fighters on 96 x 96 canvases (feet at y 118) with
--                    small plates over the head (name, HP, Stamina, Resolve,
--                    statuses) and a callout row under the feet (TARGETED,
--                    BOOSTED HIT, EXPOSED, ON FIRE, FINISHER, GUARD).
--                    Top-left: stage + turn and the Black Sabbath step.
--                    Top-centre: one intent banner (plus Fade). Top-right: MOCK
--                    badge and LOG, with RETREAT under LOG in Act fights. The
--                    QTE (contracting ring or untimed cue) renders in the
--                    middle of the arena.
--   dock (y 127-180) left: ATTACK / SKILLS / GUARD / BELT and the QTE mode.
--                    centre: detail for the chosen entry, the skill list, the
--                    belt or Guard Redirect targets. No pop-ups.
--                    right: PARTY / FOES tabs (tactics and Redirect on PARTY).
--
-- There is no End Turn button: a Primary (ATTACK, a SKILL or GUARD) ends the
-- turn. Belt items and the companion's Secondary come first. A fighter with no
-- usable Primary (for example Stunned) gets SKIP TURN in place of GUARD.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local CombatTypes = require(ReplicatedStorage.Shared.Contracts.CombatTypes)
local BuildCatalog = require(ReplicatedStorage.Shared.Data.BuildCatalogData)
local MoveCatalog = require(ReplicatedStorage.Shared.Data.MoveCatalogData)
local PresetAvatar = require(script.Parent.Parent.Title.PresetAvatar)
local AssetManifest = require(ReplicatedStorage.Shared.Contracts.AssetManifest)
local PixelUi = require(script.Parent.PixelUi)
local FighterSprite = require(script.Parent.FighterSprite)
local BattleGround = require(script.Parent.BattleGround)
local BattleVfx = require(script.Parent.BattleVfx)
local SpriteSheet = require(script.Parent.SpriteSheet)
local Audio = require(script.Parent.Parent.Audio.Audio)
local ClientSettings = require(script.Parent.Parent.Settings.ClientSettings)
local AppearanceTypes = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)

-- The HUD draws the shared battle fields. The sandbox adds the Black Sabbath
-- step; an Act battle adds the stage art, the wave count and Retreat.
type Snapshot = CombatTypes.BattleHudSnapshot & {
	stageTag: string?,
	blackSabbathStep: string?,
	outcome: string,
	stageAssetKey: string?,
	waveIndex: number?,
	waveCount: number?,
	retreatLegality: Legality?,
}
type Actor = CombatTypes.SandboxActorState
type Intent = CombatTypes.SandboxIntent
type PrimaryOption = CombatTypes.PrimaryOption
type BeltItemView = CombatTypes.BeltItemView
type QtePrompt = CombatTypes.QtePrompt
type QteInput = CombatTypes.QteInput
type QteSubmissionInput = CombatTypes.QteSubmissionInput
type QteMode = CombatTypes.QteMode
type TacticMode = CombatTypes.TacticMode
type Legality = CombatTypes.ActionLegality

local Colors = PixelUi.Colors
-- Text and chrome go on the 640 x 360 HUD overlay at crisp compact sizes.
local HUD_TEXT = 10
local HUD_TITLE = 11
local Hud = PixelUi.grid(PixelUi.HUD_SCALE, HUD_TEXT)
local Night = {
	Sky = Color3.fromHex("#10132a"),
	SkyLow = Color3.fromHex("#1b2142"),
	Moon = Color3.fromHex("#e8e4c9"),
	Building = Color3.fromHex("#0b0d1c"),
	Window = Color3.fromHex("#c9a94a"),
	Floor = Color3.fromHex("#2b2630"),
	FloorEdge = Color3.fromHex("#3d3644"),
	Tag = Color3.fromHex("#5b3f9e"),
	Shadow = Color3.fromHex("#7a4fd6"),
	Fire = Color3.fromHex("#ff7a1f"),
	Resolve = Color3.fromHex("#e0559e"),
	ResolveBack = Color3.fromHex("#40182e"),
	Removable = Color3.fromHex("#7fe08a"),
	Miss = Color3.fromHex("#e0463c"),
	Dock = Color3.fromHex("#18112e"),
	DockEdge = Color3.fromHex("#d9a441"),
	Select = Color3.fromHex("#3c2870"),
	Banner = Color3.fromHex("#2a1426"),
	Gold = Color3.fromHex("#d9a441"),
	GoldHi = Color3.fromHex("#ffd640"),
	BossHp = Color3.fromHex("#d9323c"),
	BossHpBack = Color3.fromHex("#38121c"),
	Miniboss = Color3.fromHex("#4a1c36"),
}

export type Callbacks = {
	onPrimary: (option: PrimaryOption, targetId: string?) -> (),
	onBeltItem: (itemId: CombatTypes.BeltItemId, targetId: string) -> (),
	onTactic: (mode: TacticMode) -> (),
	onRedirect: (intentId: string, recipientId: string) -> (),
	onEndTurn: () -> (),
	onQteMode: (mode: QteMode) -> (),
	onQteInput: (challengeId: string, checkIndex: number, input: QteSubmissionInput) -> (),
	-- The outcome banner's button: FIGHT AGAIN in the sandbox, RETRY in an Act fight.
	onRestart: () -> (),
	-- Act fights only: shows RETREAT in the top bar.
	onRetreat: (() -> ())?,
	-- Drawn on the PlayerIdle fighter (the look saved in the Creator).
	playerAppearance: AppearanceTypes.Appearance?,
	-- The campaign's modular body / hair / accent layers for that look.
	playerSprites: AppearanceTypes.AppearanceSprites?,
}

export type CombatHudV2 = {
	render: (self: CombatHudV2, snapshot: Snapshot) -> (),
	setBusy: (self: CombatHudV2, busy: boolean) -> (),
	toast: (self: CombatHudV2, message: string) -> (),
	setMock: (self: CombatHudV2, isMock: boolean) -> (),
	-- Act fights: replace the outcome banner's line and button. A nil button hides it.
	setOutcomeNote: (self: CombatHudV2, line: string?, button: string?) -> (),
	-- Cutscenes (the tutorial): hide every plate, banner and the dock so only
	-- the stage and fighters show, then bring them back in. introduceChrome
	-- slides the dock up, drops the fighter plates in and slides the top
	-- corners down, one after another like the title's slot cards, and returns
	-- once they have landed. hideChrome(true) slides them back out first.
	hideChrome: (self: CombatHudV2, animated: boolean?) -> (),
	introduceChrome: (self: CombatHudV2) -> (),
	destroy: (self: CombatHudV2) -> (),
}

type FighterView = {
	-- World holder (shadow, sprite, aura, hit flash) and its HUD twin (plate,
	-- statuses, marker, callouts, tap target). Both move together.
	root: Frame,
	hudRoot: Frame,
	shadow: Frame,
	sprite: Frame,
	stand: Frame?,
	standHome: UDim2,
	standDirection: number,
	standAnimation: number,
	avatar: PresetAvatar.View?,
	avatarLayer: Frame?,
	avatarAnimation: number,
	aura: Frame,
	standAura: Frame?,
	flash: Frame,
	marker: Frame,
	plateOutline: Frame,
	minibossTag: Frame?,
	nameLabel: TextLabel,
	setHp: (number) -> (),
	hpText: TextLabel,
	pipRow: Frame,
	pips: { Frame },
	setResolve: (number) -> (),
	resolveOuter: Frame,
	statusRow: Frame,
	callouts: Frame,
	tier: CombatTypes.EnemyTier?,
	silhouette: boolean?,
}

type Row = { box: Frame, fill: Frame, cells: { TextLabel }, button: TextButton }

-- Arena and dock (compact proportions so 4 enemies + 3 party fit cleanly).
local ARENA_H = 132
local GROUND_Y = 108
local DOCK_Y = 133
local DOCK_H = PixelUi.NATIVE_HEIGHT - DOCK_Y
local FEET_Y = 122
local FIGHTER_SCALE = 0.84
local PLATE_W = 42
local MINIBOSS_PLATE_W = 48
-- Player 1 stands center-left; Companion 1 and 2 stand behind with subtle depth stagger.
local PARTY_SLOTS: { { number } } = { { 74, 0 }, { 34, 4 }, { -2, 0 } }
-- Enemy canvases by how many foes the wave has (center-right outward, staggered).
local ENEMY_SLOTS: { [number]: { { number } } } = {
	[1] = { { 166, 0 } },
	[2] = { { 150, 0 }, { 198, 4 } },
	[3] = { { 138, 0 }, { 180, 4 }, { 222, 0 } },
	[4] = { { 130, 0 }, { 164, 4 }, { 198, 0 }, { 232, 4 } },
}
local FULL_LOG_LINES = 11
-- Top bar: compact Turn list top-centre; Boss bar below it for Castles.
local TURN_BAR_X, TURN_BAR_Y, TURN_BAR_W, TURN_BAR_H = 92, 2, 136, 9
local BOSS_BAR_X, BOSS_BAR_Y, BOSS_BAR_W, BOSS_BAR_H = 22, 13, 276, 15
local RETREAT_X, RETREAT_Y, RETREAT_W, RETREAT_H = 282, 12, 36, 9
local INTENT_X, INTENT_Y, INTENT_W, INTENT_H = 90, 13, 140, 15
local INTENT_BOSS_Y = 29
-- Pacing between distinct actors' animations/flashes in one snapshot.
local TURN_BEAT_SECONDS = 0.95
-- Callouts (GUARD, EXPOSED...) run in one compact row under the feet.
local CALLOUT_Y = FighterSprite.FEET_ROW + 1
local CALLOUT_H = 6
local CALLOUT_GAP = 2 -- overlay px between chips and between neighbours' rows
local QTE_CHOICES: { QteInput } = { "Left", "Center", "Right" }

-- Fallback companion Stand sprites so Avdol/Kakyoin always fight alongside their Stand.
local COMPANION_STAND_KEYS: { [string]: AssetManifest.AssetKey } = {
	AvdolIdle = "MagiciansRedStandIdle",
	KakyoinIdle = "HierophantGreenStandSheet",
}

-- When a sheet target shows its hit frame, after the attacker starts.
local HIT_DELAY = 0.24

-- Which sheet clip a logged move plays. Unknown moves play the basic attack.
local function attackClip(moveId: string?): SpriteSheet.Clip
	if moveId == nil then
		return "basic"
	elseif moveId == "Finisher" then
		return "finisher"
	elseif moveId == "HamonInterrupt" or string.find(moveId, "Grab", 1, true) then
		return "skill"
	elseif string.find(moveId, "Heavy", 1, true) then
		return "heavy"
	end
	return "basic"
end

-- Manual ring, in native pixels. The approach ring shrinks from RING_START to
-- RING_TARGET between approachStartsAtServerTime and overlapAtServerTime.
local RING_TARGET = 20
local RING_START = 60
local RING_MIN = 4

-- Dock panes.
local MENU_W = 66
local CENTER_X = 67
local CENTER_W = 160
local RIGHT_X = 228
local RIGHT_W = 92
local SKILL_ROWS = 8
local TARGET_ROWS = 3

type MenuEntry = "Attack" | "Skills" | "Guard" | "Belt"
local MENU_ORDER: { MenuEntry } = { "Attack", "Skills", "Guard", "Belt" }

local MOVE_NAME: { [string]: string } = {
	BasicStrike = "QUICK STRIKE",
	HeavyStrike = "HEAVY STRIKE",
	HighRiskHeavy = "HIGH-RISK HEAVY",
	Defend = "GUARD",
	HamonInterrupt = "HAMON INTERRUPT",
	Finisher = "FINISHER",
}

local MOVE_BLURB: { [string]: string } = {
	BasicStrike = "A quick hit with your Stand or martial arts. Taking a Primary ends your turn.",
	HeavyStrike = "1.5x heavy hit with a timing check.",
	HighRiskHeavy = "3-check timing attack. 3/3 hits hardest.",
	Defend = "Brace until your next turn: take less damage, regain 1 Stamina. Ends your turn.",
	HamonInterrupt = "Breaks a Shadow Grab windup and Exposes Black Sabbath.",
	Finisher = "Spend Fire for a huge hit. Needs 100 Resolve.",
}

local TAG_SHORT: { [string]: string } = {
	Physical = "[PHY]",
	Special = "[SPC]",
	Hybrid = "[HYB]",
	AutoBest = "[AUTO]",
}

local STATUS_SHORT: { [string]: string } = {
	Bleed = "BLD",
	Burn = "BRN",
	Slow = "SLW",
	FogWound = "FOG",
	AgeDown = "AGE",
	CoinBomb = "BMB",
	Stun = "STN",
	Exposed = "EXP",
	Fade = "FAD",
}

local ITEM_SHORT: { [string]: string } = {
	MineralWater = "WTR",
	CapreseSalad = "SAL",
	MedKit = "KIT",
	CoffeeGum = "GUM",
	BloodVial = "VIL",
	UVFlash = "UV",
	SmellingSalts = "SLT",
	SmokePellet = "SMK",
	PassioneEspresso = "ESP",
	SpikedWhetstone = "WHT",
}

local STAGE_TEXT: { [string]: string } = {
	Night = "NIGHT",
	Neutral = "NEUTRAL",
	WaterRain = "RAIN",
	Sunlit = "SUNLIT",
}

local STEP_TEXT: { [string]: string } = {
	LighterStrike = "LIGHTER",
	ShadowGrabWindup = "GRAB WINDUP",
	ShadowGrabLanding = "GRAB LANDING",
	FadeIntoShadow = "FADE",
}

local QTE_MODE_TEXT: { [string]: string } = {
	Manual = "MANUAL",
	AutoGood = "AUTO",
	UntimedCue = "CUE",
}
local QTE_MODE_ORDER: { QteMode } = { "Manual", "AutoGood", "UntimedCue" }
local TACTICS: { TacticMode } = { "Aggressive", "Defensive", "Support" }
local TACTIC_SHORT: { [string]: string } = { Aggressive = "AGG", Defensive = "DEF", Support = "SUP" }

local UV_TOOLTIP = "Guaranteed Shadow Cancel Only. Does NOT apply Exposure."

local CombatHudV2 = {}

local function reasonOf(legality: Legality): string
	if legality.canUse then
		return ""
	end
	return legality.disabledReason
end

local function chip(parent: Instance, name: string, x: number, y: number, w: number, h: number, text: string, color: Color3, textColor: Color3?)
	local outline, fill = Hud.box(parent, name, x, y, w, h, color)
	local label = Hud.label(fill, "Text", 0, 0, w, h, text, textColor or Colors.Text, Enum.TextXAlignment.Center)
	-- Fill the whole 1 px-inset fill so short chips keep every glyph.
	label.Size = UDim2.fromScale(1, 1)
	return outline, fill, label
end

local function title(label: TextLabel): TextLabel
	label.TextSize = HUD_TITLE
	return label
end

local function drawPlaceholderNight(parent: Frame, night: boolean)
	local sky = if night then Night.Sky else Colors.Sky
	local stage = PixelUi.frame(parent, "Stage", 0, 0, PixelUi.NATIVE_WIDTH, PixelUi.NATIVE_HEIGHT, sky)
	PixelUi.frame(stage, "SkyLow", 0, 56, PixelUi.NATIVE_WIDTH, FEET_Y - 56, if night then Night.SkyLow else Colors.SkyLow)
	if night then
		PixelUi.frame(stage, "Moon", 276, 30, 12, 12, Night.Moon)
		PixelUi.frame(stage, "MoonBite", 280, 28, 10, 10, sky)
	end
	-- Fixed skyline so the placeholder stays pixel-stable.
	local skyline = { { 0, 66, 30 }, { 32, 80, 22 }, { 56, 60, 26 }, { 86, 76, 20 }, { 108, 70, 34 }, { 144, 84, 18 },
		{ 164, 64, 28 }, { 194, 78, 24 }, { 220, 68, 30 }, { 252, 82, 20 }, { 274, 62, 26 }, { 302, 74, 18 } }
	for index, block in skyline do
		local x, top, w = block[1], block[2], block[3]
		PixelUi.frame(stage, `Building{index}`, x, top, w, FEET_Y - top, Night.Building)
		if night and index % 2 == 1 then
			PixelUi.frame(stage, `Window{index}`, x + 4, top + 6, 2, 3, Night.Window)
		end
	end
	PixelUi.frame(stage, "FloorEdge", 0, FEET_Y, PixelUi.NATIVE_WIDTH, 2, Night.FloorEdge)
	PixelUi.frame(stage, "Floor", 0, FEET_Y + 2, PixelUi.NATIVE_WIDTH, ARENA_H - FEET_Y - 2, Night.Floor)
	return stage
end

local function actorMap(snapshot: Snapshot): { [string]: Actor }
	local map: { [string]: Actor } = {}
	for _, actor in snapshot.actors do
		map[actor.id] = actor
	end
	return map
end

local function shortName(snapshot: Snapshot, id: string?): string
	if id == nil then
		return "?"
	end
	if id == snapshot.playerActorId then
		return "YOU"
	end
	for _, actor in snapshot.actors do
		if actor.id == id then
			local clean = string.gsub(actor.displayName, "%s*,.*$", "")
			clean = string.gsub(clean, "%s*/.*$", "")
			return string.upper(clean)
		end
	end
	return string.upper(id)
end

local function activeParty(snapshot: Snapshot): Actor?
	for _, actor in snapshot.actors do
		if actor.id == snapshot.activeActorId and actor.team == "Player" then
			return actor
		end
	end
	return nil
end

local function optionFor(snapshot: Snapshot, moveId: string): PrimaryOption?
	for _, option in snapshot.primaryOptions do
		if option.moveId == moveId or (moveId == "BasicStrike" and option.isBasic) then
			return option
		end
	end
	return nil
end

local function skillOptions(snapshot: Snapshot): { PrimaryOption }
	local list: { PrimaryOption } = {}
	for _, option in snapshot.primaryOptions do
		if not option.isBasic and option.moveId ~= "BasicStrike" and option.moveId ~= "Defend" then
			table.insert(list, option)
		end
	end
	return list
end

-- A fighter with no usable Primary skips with End Turn; everyone else ends by taking a Primary.
local function canSkip(snapshot: Snapshot): boolean
	if not snapshot.endTurnLegality.canUse then
		return false
	end
	for _, option in snapshot.primaryOptions do
		if option.legality.canUse then
			return false
		end
	end
	return true
end

local function slotTag(option: PrimaryOption): string
	local slot = if option.slot == "BonusPrimary" then "BONUS" else "PRI"
	return `{slot} {option.staminaCost}STA ENDS TURN`
end

function CombatHudV2.new(screenGui: ScreenGui, callbacks: Callbacks): CombatHudV2
	-- World (320 x 180, pixelated): stage and fighter sprites only.
	-- Overlay (640 x 360, same screen rectangle): plates, banners, dock, log.
	local root, overlay = PixelUi.layeredRoot(screenGui)
	local connections: { RBXScriptConnection } = {}

	local stageLayer = PixelUi.frame(root, "StageLayer", 0, 0, PixelUi.NATIVE_WIDTH, PixelUi.NATIVE_HEIGHT)
	local stageNight: string? = nil
	local fighterLayer = PixelUi.frame(root, "Fighters", 0, 0, PixelUi.NATIVE_WIDTH, ARENA_H)
	fighterLayer.ClipsDescendants = true
	local effectLayer = PixelUi.frame(root, "Effects", 0, 0, PixelUi.NATIVE_WIDTH, ARENA_H)
	effectLayer.ClipsDescendants = true
	effectLayer.ZIndex = 3
	local hud = Hud.frame(overlay, "Hud", 0, 0, PixelUi.NATIVE_WIDTH, PixelUi.NATIVE_HEIGHT)
	-- Fighter plates, statuses and callouts, clipped to the arena like the sprites.
	local fighterHud = Hud.frame(hud, "FighterPlates", 0, 0, PixelUi.NATIVE_WIDTH, ARENA_H)
	fighterHud.ClipsDescendants = true
	fighterHud.ZIndex = 0 -- under every other HUD element, as the fighter layer was

	-- Arena corners -----------------------------------------------------------------
	local stageBox, stageFill, stageLabel = chip(hud, "StageTag", 2, 2, 62, 9, "NEUTRAL - T1", Night.Tag)
	local stepBox, stepFill, stepLabel = chip(hud, "SabbathStep", 2, 12, 62, 8, "", Colors.Panel)
	local mockBadge = chip(hud, "ServerBadge", 232, 2, 28, 9, "MOCK", Colors.Mock, Colors.Ink)
	mockBadge.Visible = false
	local speedTier = 1 -- 1X -> 2X -> 4X
	local speedBoostBonus = 0
	local function speedMultiplier(): number
		if speedTier == 1 then
			return 1
		elseif speedTier == 2 then
			return 2 + speedBoostBonus
		else
			return (2 + speedBoostBonus) * 2
		end
	end
	local function speedText(): string
		local m = speedMultiplier()
		return if m % 1 == 0 then `{m}X` else string.format("%.1fX", m)
	end
	do
		local speedBox, speedFill, speedLabel = chip(hud, "SpeedToggle", 262, 2, 24, 9, "1X", Night.Select, Night.GoldHi)
		local speedButton = Hud.button(speedBox, "Press", 0, 0, 24, 9, "")
		speedButton.MouseEnter:Connect(function()
			speedFill.BackgroundColor3 = Night.Gold
			speedLabel.TextColor3 = Colors.Ink
		end)
		speedButton.MouseLeave:Connect(function()
			speedFill.BackgroundColor3 = if speedTier > 1 then Night.GoldHi else Night.Select
			speedLabel.TextColor3 = if speedTier > 1 then Colors.Ink else Night.GoldHi
		end)
		speedButton.Activated:Connect(function()
			speedTier = (speedTier % 3) + 1
			speedLabel.Text = speedText()
			speedFill.BackgroundColor3 = if speedTier > 1 then Night.GoldHi else Night.Select
			speedLabel.TextColor3 = if speedTier > 1 then Colors.Ink else Night.GoldHi
		end)
	end
	local logBox, logFill = chip(hud, "LogButton", 288, 2, 30, 9, "LOG", Colors.Panel)
	local logButton = Hud.button(logBox, "Press", 0, 0, 30, 9, "")
	logButton.MouseEnter:Connect(function() logFill.BackgroundColor3 = Night.Select end)
	logButton.MouseLeave:Connect(function() logFill.BackgroundColor3 = Colors.Panel end)
	-- Act fights: Retreat. The first press arms it, the second sends it.
	local retreatBox, retreatFill, retreatLabel = chip(hud, "Retreat", RETREAT_X, RETREAT_Y, RETREAT_W, RETREAT_H, "RETREAT", Colors.Panel)
	local retreatButton = Hud.button(retreatBox, "Press", 0, 0, RETREAT_W, RETREAT_H, "")
	retreatBox.Visible = false
	local retreatArmed = 0
	retreatButton.MouseEnter:Connect(function()
		if retreatBox.Visible then retreatFill.BackgroundColor3 = Night.Select end
	end)
	retreatButton.MouseLeave:Connect(function()
		if retreatBox.Visible then retreatFill.BackgroundColor3 = if retreatArmed > os.clock() then Colors.Heavy else Colors.Panel end
	end)

	-- Compact Unit Inspect Modal (bundled into one table to stay under Luau's register cap)
	local inspectUi = (function()
		local box, fill = Hud.box(hud, "InspectBox", 92, 16, 136, 62, Night.Dock)
		box.BackgroundColor3 = Night.Gold
		box.ZIndex = 14
		box.Visible = false
		local ttl = Hud.label(fill, "Title", 4, 1, 114, 8, "", Night.GoldHi)
		local closeChip = chip(fill, "Close", 121, 1, 12, 8, "X", Colors.Heavy)
		local closeBtn = Hud.button(closeChip, "Press", 0, 0, 12, 8, "")
		local portBox, portFill = Hud.box(fill, "Portrait", 4, 11, 36, 36, Night.Banner)
		portBox.BackgroundColor3 = Night.Gold
		local portSprite = Hud.frame(portFill, "Sprite", 0, 0, 34, 34)
		portSprite.ClipsDescendants = true
		local statStrip = Hud.label(fill, "StatStrip", 4, 48, 38, 12, "", Night.GoldHi)
		statStrip.TextWrapped = true
		local stats = Hud.label(fill, "Stats", 44, 11, 88, 48, "", Colors.Text)
		stats.TextWrapped = true
		stats.TextYAlignment = Enum.TextYAlignment.Top
		closeBtn.Activated:Connect(function() box.Visible = false end)
		return { box = box, title = ttl, portSprite = portSprite, statStrip = statStrip, stats = stats }
	end)()

	-- Hover tooltip strip for status effects ----------------------------------------
	local tipBox, _tipFill, tipLabel = chip(hud, "StatusTip", 60, 122, 200, 9, "", Night.Dock, Night.GoldHi)
	tipBox.BackgroundColor3 = Night.Gold
	tipBox.ZIndex = 9
	tipBox.Visible = false

	-- Defensive Block / Dodge QTE bar (bundled into one table)
	local defendUi = (function()
		local box, fill = Hud.box(hud, "DefendQte", 104, 112, 112, 16, Night.Dock)
		box.BackgroundColor3 = Night.Gold
		box.ZIndex = 12
		box.Visible = false
		local label = Hud.label(fill, "Prompt", 2, 0, 106, 7, "DEFEND! [SPACE / CLICK]", Night.GoldHi, Enum.TextXAlignment.Center)
		local track = Hud.frame(fill, "Track", 4, 8, 102, 5, Colors.HpBack)
		local blockZone = Hud.frame(track, "Block", 30, 0, 42, 5, Colors.Active)
		blockZone.BackgroundTransparency = 0.25
		Hud.frame(track, "Dodge", 45, 0, 12, 5, Night.GoldHi)
		local cursor = Hud.frame(track, "Cursor", 0, -1, 3, 7, Color3.new(1, 1, 1))
		cursor.ZIndex = 3
		local press = Hud.button(box, "Press", 0, 0, 112, 16, "")
		press.ZIndex = 13
		return {
			box = box, label = label, cursor = cursor, press = press,
			active = false, progress = 0, conn = nil :: RBXScriptConnection?,
		}
	end)()

	-- Top-centre turn order bar -----------------------------------------------------
	local turnBar, turnBarFill = Hud.box(hud, "TurnQueue", TURN_BAR_X, TURN_BAR_Y, TURN_BAR_W, TURN_BAR_H, Night.Dock)
	turnBar.BackgroundColor3 = Night.Gold
	turnBar.ZIndex = 3
	local turnChips: { Frame } = {}

	-- Pixel Lineage-style Castle Boss HP bar (bundled into one table)
	local bossUi = (function()
		local bar, barFill = Hud.box(hud, "BossBar", BOSS_BAR_X, BOSS_BAR_Y, BOSS_BAR_W, BOSS_BAR_H, Night.Dock)
		bar.BackgroundColor3 = Night.Gold
		bar.ZIndex = 3
		bar.Visible = false
		local port, portFill = Hud.box(barFill, "Portrait", 1, 1, 12, 11, Night.Banner)
		port.BackgroundColor3 = Night.Gold
		local iconLabel = Hud.label(portFill, "Icon", 0, 0, 10, 9, "!", Night.GoldHi, Enum.TextXAlignment.Center)
		local phaseLabel = Hud.label(barFill, "Phase", 15, 0, 40, 6, "PHASE 1/2", Night.Gold)
		local nameLabel = Hud.label(barFill, "Name", 56, 0, 162, 6, "", Night.GoldHi, Enum.TextXAlignment.Center)
		local hpLabel = Hud.label(barFill, "Hp", 218, 0, 54, 6, "", Colors.Text, Enum.TextXAlignment.Right)
		local hpOuter, setHp = Hud.bar(barFill, "HpBar", 15, 7, 257, 5, Night.BossHp, Night.BossHpBack)
		hpOuter.BackgroundColor3 = Night.Gold
		for seg = 1, 15 do
			local tick = Hud.frame(hpOuter, `Seg{seg}`, math.round(257 * seg / 16), 1, 1, 3, Night.Dock)
			tick.BackgroundTransparency = 0.55
			tick.ZIndex = 2
		end
		local phaseNotch = Hud.frame(hpOuter, "PhaseNotch", math.round(257 * 0.5), 0, 2, 5, Night.GoldHi)
		phaseNotch.ZIndex = 3
		return { bar = bar, iconLabel = iconLabel, phaseLabel = phaseLabel, nameLabel = nameLabel, hpLabel = hpLabel, setHp = setHp, phaseNotch = phaseNotch }
	end)()

	-- Intent banner (hidden per playtest preference) --------------------------------
	local intentBox, intentFill = Hud.box(hud, "SabbathIntent", INTENT_X, INTENT_Y, INTENT_W, INTENT_H, Night.Banner)
	intentBox.BackgroundColor3 = Night.Gold
	chip(intentFill, "Icon", 2, 1, 10, 11, "!", Colors.Heavy)
	local intentLine1 = Hud.label(intentFill, "Move", 14, 0, 122, 7, "", Colors.Victory)
	local intentLine2 = Hud.label(intentFill, "Detail", 14, 6, 122, 7, "", Colors.Text)
	intentBox.Visible = false
	local fadeBox, _fadeFill, fadeLabel = chip(hud, "FadeBadge", 150, 31, 72, 8, "", Night.Shadow)
	fadeBox.Visible = false

	-- Dock -------------------------------------------------------------------------
	local dock = Hud.frame(hud, "Dock", 0, DOCK_Y - 1, PixelUi.NATIVE_WIDTH, DOCK_H + 1, Night.DockEdge)
	local menuPanel, menuFill = Hud.box(dock, "Menu", 0, 1, MENU_W, DOCK_H, Night.Dock)
	local centerPanel, centerFill = Hud.box(dock, "Center", CENTER_X, 1, CENTER_W, DOCK_H, Night.Dock)
	local rightPanel, rightFill = Hud.box(dock, "Side", RIGHT_X, 1, RIGHT_W, DOCK_H, Night.Dock)
	menuPanel.BackgroundColor3 = Night.Gold
	centerPanel.BackgroundColor3 = Night.Gold
	rightPanel.BackgroundColor3 = Night.Gold

	-- Left: who is acting, the four entries, QTE mode.
	local actorLabel = Hud.label(menuFill, "Actor", 2, 0, 46, 9, "", Colors.Active)
	local staLabel = Hud.label(menuFill, "Stamina", 48, 0, 14, 9, "", Colors.Guard, Enum.TextXAlignment.Right)
	type MenuView = { fill: Frame, label: TextLabel, extra: TextLabel, button: TextButton }
	local menuViews: { [MenuEntry]: MenuView } = {}
	for i, entry in MENU_ORDER do
		local outline, fill = Hud.box(menuFill, entry, 1, 9 + (i - 1) * 9, MENU_W - 4, 9, Night.Dock)
		outline.BackgroundColor3 = Night.Dock
		local label = Hud.label(fill, "Text", 1, 0, 58, 7, "", Colors.Text)
		local extra = Hud.label(fill, "Extra", 40, 0, 20, 7, "", Colors.TextDim, Enum.TextXAlignment.Right)
		local button = Hud.button(outline, "Press", 0, 0, MENU_W - 4, 9, "")
		button.MouseEnter:Connect(function()
			if menu ~= entry then
				fill.BackgroundColor3 = Color3.fromHex("#291c4f")
				outline.BackgroundColor3 = Night.Gold
			end
		end)
		button.MouseLeave:Connect(function()
			if menu ~= entry then
				fill.BackgroundColor3 = Night.Dock
				outline.BackgroundColor3 = Night.Dock
			end
		end)
		menuViews[entry] = { fill = fill, label = label, extra = extra, button = button }
	end
	local qteModeLabel = Hud.label(menuFill, "QteMode", 2, 45, 60, 7, "QTE: MANUAL", Colors.TextDim)
	local qteModeButton = Hud.button(menuFill, "QteModePress", 0, 45, MENU_W - 2, 6, "")

	-- Centre: header + body. Body content is one of: detail, skill list, belt grid,
	-- target rows (belt item or Guard Redirect).
	local centerTitle = Hud.label(centerFill, "Title", 2, 0, 70, 9, "", Colors.Victory)
	title(centerTitle)
	local centerTag = Hud.label(centerFill, "Tag", 72, 0, 84, 9, "", Colors.Active, Enum.TextXAlignment.Right)

	local detailBody = Hud.frame(centerFill, "Detail", 0, 9, CENTER_W - 2, DOCK_H - 11)
	local detailText = Hud.label(detailBody, "Text", 2, 0, CENTER_W - 6, 17, "", Colors.Text)
	detailText.TextWrapped = true
	detailText.TextYAlignment = Enum.TextYAlignment.Top
	detailText.TextTruncate = Enum.TextTruncate.None
	local detailOdds = Hud.label(detailBody, "Odds", 2, 18, CENTER_W - 6, 8, "", Colors.TextDim)
	local warnBox, _warnFill, warnLabel = chip(detailBody, "Warning", 1, 30, 108, 10, "", Night.Banner, Colors.Heavy)
	warnBox.BackgroundColor3 = Colors.Heavy
	local useBox, useFill, useLabel = chip(detailBody, "Use", 112, 30, 44, 10, "USE >", Colors.Button)
	local useButton = Hud.button(useBox, "Press", 0, 0, 44, 10, "")

	local function makeRow(parent: Instance, name: string, y: number, widths: { number }): Row
		local box, fill = Hud.box(parent, name, 1, y, CENTER_W - 4, 10, Night.Dock)
		box.BackgroundColor3 = Night.Dock
		local cells: { TextLabel } = {}
		local x = 2
		for i, w in widths do
			table.insert(cells, Hud.label(fill, `Cell{i}`, x, 0, w, 8, "", Colors.Text))
			x += w
		end
		local button = Hud.button(box, "Press", 0, 0, CENTER_W - 4, 10, "")
		return { box = box, fill = fill, cells = cells, button = button }
	end

	local skillsBody = Hud.frame(centerFill, "Skills", 0, 9, CENTER_W - 2, DOCK_H - 11)
	local skillsScroll = Instance.new("ScrollingFrame")
	skillsScroll.Name = "Moves"
	skillsScroll.Size = UDim2.fromScale(1, 1)
	skillsScroll.BackgroundTransparency = 1
	skillsScroll.BorderSizePixel = 0
	skillsScroll.ScrollingDirection = Enum.ScrollingDirection.Y
	skillsScroll.ScrollBarThickness = 3
	skillsScroll.Parent = skillsBody
	local skillRows: { Row } = {}
	for i = 1, SKILL_ROWS do
		-- name | cost | tag | note
		table.insert(skillRows, makeRow(skillsScroll, `Skill{i}`, (i - 1) * 10, { 66, 20, 26, 40 }))
	end

	local beltBody = Hud.frame(centerFill, "Belt", 0, 9, CENTER_W - 2, DOCK_H - 11)
	type Tile = { box: Frame, fill: Frame, icon: ImageLabel, code: TextLabel, stock: TextLabel, button: TextButton }
	local beltTiles: { Tile } = {}
	for i = 1, 8 do
		local col = (i - 1) % 4
		local row = (i - 1) // 4
		local box, fill = Hud.box(beltBody, `Item{i}`, 1 + col * 39, row * 20, 38, 19, Colors.PanelLight)
		local icon = Hud.image(fill, "Icon", 1, 1, 15, 15, PixelUi.UNSET_ASSET)
		local code = Hud.label(fill, "Code", 0, 0, 36, 9, "", Colors.Text, Enum.TextXAlignment.Center)
		local stock = Hud.label(fill, "Stock", 0, 8, 36, 9, "", Colors.Stamina, Enum.TextXAlignment.Center)
		local button = Hud.button(box, "Press", 0, 0, 38, 19, "")
		beltTiles[i] = { box = box, fill = fill, icon = icon, code = code, stock = stock, button = button }
	end

	local targetBody = Hud.frame(centerFill, "Targets", 0, 9, CENTER_W - 2, DOCK_H - 11)
	local targetTip = Hud.label(targetBody, "Tip", 2, 0, CENTER_W - 6, 9, "", Colors.Victory)
	local targetRows: { Row } = {}
	for i = 1, TARGET_ROWS do
		-- who + effect | ready or reason
		table.insert(targetRows, makeRow(targetBody, `Target{i}`, 9 + (i - 1) * 10, { 100, 52 }))
	end
	local backBox = chip(targetBody, "Back", CENTER_W - 36, -9, 32, 9, "BACK", Colors.PanelLight)
	local backButton = Hud.button(backBox, "Press", 0, 0, 32, 9, "")

	-- Right: PARTY / FOES tabs.
	local partyTabBox, partyTabFill, partyTabLabel = chip(rightFill, "PartyTab", 1, 1, 44, 9, "PARTY", Colors.PanelLight)
	local foesTabBox, foesTabFill, foesTabLabel = chip(rightFill, "FoesTab", 45, 1, 44, 9, "FOES", Colors.PanelLight)
	local partyTabButton = Hud.button(partyTabBox, "Press", 0, 0, 44, 9, "")
	local foesTabButton = Hud.button(foesTabBox, "Press", 0, 0, 44, 9, "")

	local foesBody = Hud.frame(rightFill, "Foes", 0, 11, RIGHT_W - 2, DOCK_H - 13)
	local singleFoeBody = Hud.frame(foesBody, "SingleFoe", 0, 0, RIGHT_W - 2, DOCK_H - 13)
	local foeName = Hud.label(singleFoeBody, "Name", 2, 0, 86, 8, "", Colors.Text)
	local foeLevel = Hud.label(singleFoeBody, "Level", 60, 0, 28, 8, "", Colors.TextDim, Enum.TextXAlignment.Right)
	local foeHpOuter, setFoeHp = Hud.bar(singleFoeBody, "Hp", 2, 8, 86, 4, Colors.Hp, Colors.HpBack)
	local foeHpText = Hud.label(singleFoeBody, "HpText", 2, 12, 86, 8, "", Colors.Text, Enum.TextXAlignment.Right)
	local foeStatus = Hud.label(singleFoeBody, "Status", 2, 12, 60, 8, "", Colors.TextDim)
	local nextBox, nextFill = Hud.box(singleFoeBody, "Next", 1, 21, 88, 19, Night.Banner)
	nextBox.BackgroundColor3 = Colors.Heavy
	local nextLine1 = Hud.label(nextFill, "Line1", 1, 0, 84, 9, "", Colors.Heavy)
	local nextLine2 = Hud.label(nextFill, "Line2", 1, 8, 84, 9, "", Colors.Text)
	local _ = foeHpOuter

	-- Multi-foe list (used when 2+ enemies fight together, e.g. Bruford & Tarkus).
	local multiFoeBody = Hud.frame(foesBody, "MultiFoe", 0, 0, RIGHT_W - 2, DOCK_H - 13)
	multiFoeBody.Visible = false
	type FoeRowView = { box: Frame, fill: Frame, name: TextLabel, hp: TextLabel, setHp: (number) -> (), button: TextButton, actorId: string? }
	local foeRows: { FoeRowView } = {}
	for i = 1, 3 do
		local y = (i - 1) * 13
		local box, fill = Hud.box(multiFoeBody, `FoeRow{i}`, 1, y, 88, 12, Night.Dock)
		local name = Hud.label(fill, "Name", 2, 0, 56, 7, "", Colors.Text)
		local hp = Hud.label(fill, "Hp", 56, 0, 28, 7, "", Colors.TextDim, Enum.TextXAlignment.Right)
		local _bar, setHp = Hud.bar(fill, "HpBar", 2, 7, 82, 3, Colors.Hp, Colors.HpBack)
		local button = Hud.button(box, "Press", 0, 0, 88, 12, "")
		table.insert(foeRows, { box = box, fill = fill, name = name, hp = hp, setHp = setHp, button = button, actorId = nil })
	end

	local partyBody = Hud.frame(rightFill, "Party", 0, 11, RIGHT_W - 2, DOCK_H - 13)
	type PartyView = { name: TextLabel, hp: TextLabel, setHp: (number) -> () }
	local partyViews: { PartyView } = {}
	for i = 1, 2 do
		local y = (i - 1) * 12
		local name = Hud.label(partyBody, `Name{i}`, 2, y, 64, 8, "", Colors.Text)
		local hp = Hud.label(partyBody, `Hp{i}`, 62, y, 26, 8, "", Colors.TextDim, Enum.TextXAlignment.Right)
		local _outer, setHp = Hud.bar(partyBody, `HpBar{i}`, 2, y + 8, 86, 3, Colors.Active, Colors.HpBack)
		table.insert(partyViews, { name = name, hp = hp, setHp = setHp })
	end
	type TacticView = { fill: Frame, label: TextLabel, button: TextButton }
	local tacticButtons: { [TacticMode]: TacticView } = {}
	for i, mode in TACTICS do
		local box, fill, label = chip(partyBody, mode, 1 + (i - 1) * 30, 24, 29, 9, TACTIC_SHORT[mode], Colors.PanelLight)
		local button = Hud.button(box, "Press", 0, 0, 29, 9, "")
		tacticButtons[mode] = { fill = fill, label = label, button = button }
	end
	local partySwapped = false
	local redirectBox, redirectFill, redirectLabel = chip(partyBody, "Redirect", 1, 31, 60, 8, "REDIRECT", Night.Select)
	local redirectButton = Hud.button(redirectBox, "Press", 0, 0, 60, 8, "")
	local swapBox = chip(partyBody, "SwapRank", 63, 31, 26, 8, "SWAP", Night.Select, Night.GoldHi)
	local swapButton = Hud.button(swapBox, "Press", 0, 0, 26, 8, "")

	-- QTE, dead centre of the arena -------------------------------------------------
	local qtePanel, qteFill = Hud.box(hud, "Qte", 60, 30, 200, 84, Colors.Panel)
	qtePanel.BackgroundColor3 = Night.Gold
	qtePanel.ZIndex = 6
	qtePanel.Visible = false
	local qteTitle = Hud.label(qteFill, "Title", 4, 1, 190, 9, "", Colors.Victory, Enum.TextXAlignment.Center)
	title(qteTitle)
	local qteModeHint = Hud.label(qteFill, "Mode", 4, 10, 190, 9, "", Colors.TextDim, Enum.TextXAlignment.Center)
	type CheckBox = { outline: Frame, fill: Frame, label: TextLabel }
	local qteChecks: { CheckBox } = {}
	for i = 1, 3 do
		local outline, fill, label = chip(qteFill, `Check{i}`, 0, 21, 38, 13, `{i}`, Colors.PanelLight)
		table.insert(qteChecks, { outline = outline, fill = fill, label = label })
	end
	local qtePromptLabel = Hud.label(qteFill, "Prompt", 4, 37, 190, 10, "", Colors.Text, Enum.TextXAlignment.Center)
	type ChoiceButton = { box: Frame, fill: Frame, label: TextLabel, button: TextButton }
	local qteChoiceButtons: { ChoiceButton } = {}
	for i, input in QTE_CHOICES do
		local box, fill, label = chip(qteFill, input, 6 + (i - 1) * 63, 58, 60, 18, string.upper(input), Colors.Button)
		local button = Hud.button(box, "Press", 0, 0, 60, 18, "")
		table.insert(qteChoiceButtons, { box = box, fill = fill, label = label, button = button })
	end

	-- Manual ring: a fixed target ring and an approach ring that closes on it.
	local function circle(parent: Instance, name: string, color: Color3): (Frame, UIStroke)
		local ring = Hud.frame(parent, name, 0, 0, RING_TARGET, RING_TARGET)
		ring.AnchorPoint = Vector2.new(0.5, 0.5)
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = ring
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 1
		stroke.Color = color
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = ring
		return ring, stroke
	end
	local ringArea = Hud.frame(qteFill, "Ring", 59, 19, 80, 62)
	ringArea.ClipsDescendants = true
	local ringTarget, ringTargetStroke = circle(ringArea, "Target", Colors.Text)
	ringTarget.Position = Hud.offset(40, 31)
	local ringApproach, ringApproachStroke = circle(ringArea, "Approach", Colors.Victory)
	ringApproach.Position = Hud.offset(40, 31)
	ringTargetStroke.Thickness = Hud.scale
	-- Colorblind setting: a white dashed ring just outside the target, so
	-- the overlap reads without telling gold from white.
	do
		local dashFrames: { Frame } = {}
		local DASHES = 12
		for i = 1, DASHES do
			local angle = (i - 1) / DASHES * math.pi * 2
			local dash = Instance.new("Frame")
			dash.Name = `Dash{i}`
			dash.AnchorPoint = Vector2.new(0.5, 0.5)
			dash.Position = UDim2.fromScale(0.5 + 0.66 * math.cos(angle), 0.5 + 0.66 * math.sin(angle))
			dash.Size = UDim2.fromOffset(3 * Hud.scale, Hud.scale)
			dash.Rotation = math.deg(angle) + 90
			dash.BorderSizePixel = 0
			dash.BackgroundColor3 = Color3.new(1, 1, 1)
			dash.ZIndex = ringTarget.ZIndex + 1
			dash.Parent = ringTarget
			table.insert(dashFrames, dash)
		end
		local unwatchDashes = ClientSettings.watch(function(settings)
			for _, dash in dashFrames do
				dash.Visible = settings.colorblindRing
			end
		end)
		ringTarget.Destroying:Once(unwatchDashes)
	end
	ringApproachStroke.Thickness = 2 * Hud.scale
	local ringCount = Hud.label(qteFill, "RingCount", 142, 30, 54, 9, "", Colors.Text)
	local ringHint = Hud.label(qteFill, "RingHint", 142, 44, 54, 9, "", Colors.TextDim)

	-- While a Manual ring is up, this invisible layer takes every click or tap
	-- on the HUD so it counts as one Confirm instead of pressing a button.
	local confirmCatcher = Hud.button(hud, "QteConfirm", 0, 0, PixelUi.NATIVE_WIDTH, PixelUi.NATIVE_HEIGHT, "")
	confirmCatcher.ZIndex = 9
	confirmCatcher.Visible = false

	-- Arena overlays (bundled into one table to stay safely under Luau's 200-register cap)
	local ov = (function()
		local fullLog = Hud.box(hud, "FullLog", 20, 16, 280, 108, Colors.Panel)
		fullLog.ZIndex = 8
		fullLog.Visible = false
		title(Hud.label(fullLog, "Title", 6, 2, 200, 9, "COMBAT LOG  (TAP TO CLOSE)", Colors.Victory))
		local fullLogLines: { TextLabel } = {}
		for i = 1, FULL_LOG_LINES do
			table.insert(fullLogLines, Hud.label(fullLog, `Line{i}`, 6, 11 + (i - 1) * 8, 268, 8, "", Colors.Text))
		end
		local closeLog = Hud.button(fullLog, "Close", 0, 0, 280, 108, "")

		local nightBanner = Hud.box(hud, "NightBanner", 60, 46, 200, 30, Night.Tag)
		nightBanner.ZIndex = 5
		nightBanner.Visible = false
		title(Hud.label(nightBanner, "Title", 0, 3, 200, 12, "NIGHT", Night.Moon, Enum.TextXAlignment.Center))
		local nightSub = Hud.label(nightBanner, "Sub", 0, 16, 200, 10, "Black Sabbath hunts in the shadows.", Colors.Text, Enum.TextXAlignment.Center)

		local waveBanner = Hud.box(hud, "WaveBanner", 80, 46, 160, 30, Colors.Panel)
		waveBanner.ZIndex = 6
		waveBanner.Visible = false
		local waveTitle = Hud.label(waveBanner, "Title", 0, 3, 160, 12, "", Night.Gold, Enum.TextXAlignment.Center)
		title(waveTitle)
		local waveSub = Hud.label(waveBanner, "Sub", 0, 16, 160, 10, "", Colors.Text, Enum.TextXAlignment.Center)

		local pop, popFill, popLabel = chip(hud, "Feedback", 80, 98, 160, 14, "", Colors.Ink)
		pop.ZIndex = 5
		pop.Visible = false

		local banner = Hud.box(hud, "OutcomeBanner", 70, 34, 180, 60, Colors.Panel)
		banner.ZIndex = 9
		banner.Visible = false
		local bannerTitle = Hud.label(banner, "Title", 0, 6, 180, 12, "", Colors.Victory, Enum.TextXAlignment.Center)
		title(bannerTitle)
		local bannerSub = Hud.label(banner, "Subtitle", 6, 20, 168, 10, "", Colors.TextDim, Enum.TextXAlignment.Center)
		local bannerButtonBox, _bf, bannerButtonLabel = chip(banner, "ButtonBox", 40, 36, 100, 16, "FIGHT AGAIN", Colors.Button)
		local bannerButton = Hud.button(bannerButtonBox, "Button", 0, 0, 100, 16, "")

		local toastBox = Hud.box(hud, "Toast", 40, 36, 240, 14, Colors.PanelLight)
		toastBox.ZIndex = 10
		toastBox.Visible = false
		local toastLabel = Hud.label(toastBox, "Text", 4, 1, 232, 12, "", Colors.Text, Enum.TextXAlignment.Center)

		local standBanner = Hud.box(hud, "StandBanner", 40, 34, 240, 26, Night.Banner)
		standBanner.BackgroundColor3 = Night.Gold
		standBanner.ZIndex = 7
		standBanner.Visible = false
		local standTitle = Hud.label(standBanner, "Title", 0, 2, 240, 11, "ENEMY STAND USER ENCOUNTERED!", Night.GoldHi, Enum.TextXAlignment.Center)
		title(standTitle)
		local standSub = Hud.label(standBanner, "Sub", 0, 14, 240, 10, "", Colors.Heavy, Enum.TextXAlignment.Center)

		local telegraphBox = Hud.box(hud, "AttackTelegraph", 66, 98, 188, 12, Night.Banner)
		telegraphBox.BackgroundColor3 = Colors.Heavy
		telegraphBox.ZIndex = 11
		telegraphBox.Visible = false
		Hud.label(telegraphBox, "Label", 2, 1, 184, 9, "! INCOMING - PREPARE TO DEFEND !", Night.GoldHi, Enum.TextXAlignment.Center)

		return {
			fullLog = fullLog, fullLogLines = fullLogLines, closeLog = closeLog,
			nightBanner = nightBanner, nightSub = nightSub,
			waveBanner = waveBanner, waveTitle = waveTitle, waveSub = waveSub, waveToken = 0,
			pop = pop, popFill = popFill, popLabel = popLabel, popToken = 0,
			banner = banner, bannerTitle = bannerTitle, bannerSub = bannerSub,
			bannerButtonBox = bannerButtonBox, bannerButtonLabel = bannerButtonLabel, bannerButton = bannerButton,
			toastBox = toastBox, toastLabel = toastLabel, toastToken = 0,
			standBanner = standBanner, standTitle = standTitle, standSub = standSub, standToken = 0,
			telegraphBox = telegraphBox, telegraphToken = 0,
			playbackLockUntil = 0,
			lastTurnKey = "",
			rareBannerShownFor = "",
			rerenderDock = nil :: (() -> ())?,
		}
	end)()

	-- State ----------------------------------------------------------------------
	local fighters: { [string]: FighterView } = {}
	local lastSnapshot: Snapshot? = nil
	local lastLogCount = 0
	local busy = false
	local nightShownFor: string? = nil
	local menu: MenuEntry = "Attack"
	-- What the centre pane shows on top of the menu entry: a belt item's targets
	-- or the Guard Redirect targets.
	local centerMode: "Menu" | "ItemTargets" | "Redirect" = "Menu"
	local selectedItem: CombatTypes.BeltItemId? = nil
	local rightTab: "Party" | "Foes" = "Foes"
	local menuActorKey: string? = nil
	local hoverNote: string? = nil

	local function endDefendQte(grade: "Dodge" | "Block" | "Miss")
		if not defendUi.active then return end
		defendUi.active = false
		if defendUi.conn then
			defendUi.conn:Disconnect()
			defendUi.conn = nil
		end
		ov.telegraphBox.Visible = false
		if ov.rerenderDock then ov.rerenderDock() end
		if grade == "Dodge" then
			defendUi.label.Text = "PERFECT DODGE!"
			defendUi.label.TextColor3 = Night.GoldHi
			local snap = lastSnapshot
			local pv = if snap then fighters[snap.playerActorId] else nil
			if pv then
				local targetObj = if pv.avatarLayer and pv.avatarLayer:GetAttribute("Ready") == true then pv.avatarLayer else pv.sprite
				if targetObj.Parent then
					local step = TweenService:Create(targetObj, TweenInfo.new(0.08, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = UDim2.fromOffset(-12, 0) })
					step.Completed:Once(function()
						if targetObj.Parent then
							TweenService:Create(targetObj, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = UDim2.fromOffset(0, 0) }):Play()
						end
					end)
					step:Play()
				end
			end
			task.delay(0.45, function() if not defendUi.active then defendUi.box.Visible = false end end)
		elseif grade == "Block" then
			defendUi.label.Text = "BLOCKED!"
			defendUi.label.TextColor3 = Colors.Active
			Audio.sfx("Guard")
			task.delay(0.45, function() if not defendUi.active then defendUi.box.Visible = false end end)
		else
			defendUi.box.Visible = false
		end
	end
	local function triggerDefendInput()
		if not defendUi.active then return end
		if defendUi.progress >= 0.43 and defendUi.progress <= 0.57 then
			endDefendQte("Dodge")
		elseif defendUi.progress >= 0.28 and defendUi.progress <= 0.72 then
			endDefendQte("Block")
		else
			endDefendQte("Miss")
		end
	end
	defendUi.press.Activated:Connect(triggerDefendInput)
	table.insert(connections, UserInputService.InputBegan:Connect(function(input, processed)
		if processed or not defendUi.active then return end
		if input.KeyCode == Enum.KeyCode.Space then
			triggerDefendInput()
		end
	end))
	local function cancelDefendQte()
		defendUi.active = false
		if defendUi.conn then
			defendUi.conn:Disconnect()
			defendUi.conn = nil
		end
		defendUi.box.Visible = false
		ov.telegraphBox.Visible = false
		if ov.rerenderDock then ov.rerenderDock() end
	end
	local function startDefendQte()
		local snap = lastSnapshot
		if defendUi.active or not snap or snap.outcome ~= "InProgress" then return end
		defendUi.active = true
		defendUi.progress = 0
		ov.telegraphBox.Visible = false
		defendUi.label.Text = "DEFEND! [SPACE / CLICK]"
		defendUi.label.TextColor3 = Night.GoldHi
		defendUi.cursor.Position = Hud.offset(0, -1)
		defendUi.box.Visible = true
		if ov.rerenderDock then ov.rerenderDock() end
		local duration = 0.65 / math.min(2, speedMultiplier())
		local t0 = os.clock()
		defendUi.conn = RunService.RenderStepped:Connect(function()
			local liveSnap = lastSnapshot
			if not defendUi.active or not liveSnap or liveSnap.outcome ~= "InProgress" then
				cancelDefendQte()
				return
			end
			defendUi.progress = (os.clock() - t0) / duration
			if defendUi.progress >= 1 then
				endDefendQte("Miss")
				return
			end
			defendUi.cursor.Position = Hud.offset(math.round(defendUi.progress * 99), -1)
		end)
	end

	local function toast(message: string)
		ov.toastToken += 1
		local token = ov.toastToken
		ov.toastLabel.Text = message
		ov.toastBox.Visible = true
		task.delay(2.5, function()
			if ov.toastToken == token then
				ov.toastBox.Visible = false
			end
		end)
	end

	local function showPop(text: string, color: Color3)
		if text == "" then
			return
		end
		ov.popToken += 1
		local token = ov.popToken
		ov.popLabel.Text = text
		ov.popLabel.TextColor3 = color
		ov.popFill.BackgroundColor3 = Colors.Ink
		ov.pop.BackgroundColor3 = color
		ov.pop.Visible = true
		task.delay(1.6, function()
			if ov.popToken == token then
				ov.pop.Visible = false
			end
		end)
	end

	local function flashHit(view: FighterView)
		view.flash.BackgroundTransparency = 0.35
		task.delay(0.12, function()
			view.flash.BackgroundTransparency = 1
		end)
	end

	local function qteActive(): boolean
		local snapshot = lastSnapshot
		return snapshot ~= nil and snapshot.qtePrompt ~= nil
	end

	local function inputLocked(): boolean
		return busy or defendUi.active or qteActive() or os.clock() < ov.playbackLockUntil
	end

	local function inProgress(): boolean
		local snapshot = lastSnapshot
		return snapshot ~= nil and snapshot.outcome == "InProgress"
	end

	-- A foe the player tapped. Used when the move can target it.
	local chosenFoe: string? = nil

	local function pickTarget(option: PrimaryOption): string?
		for _, target in option.targets do
			if target.targetId == chosenFoe and target.legality.canUse then
				return target.targetId
			end
		end
		for _, target in option.targets do
			if target.legality.canUse then
				return target.targetId
			end
		end
		local first = option.targets[1]
		return if first then first.targetId else nil
	end

	local function usePrimary(option: PrimaryOption?)
		if inputLocked() or not option then
			return
		end
		if not option.legality.canUse then
			toast(reasonOf(option.legality))
			return
		end
		callbacks.onPrimary(option, pickTarget(option))
	end

	-- Stage ----------------------------------------------------------------------
	local function renderStage(snapshot: Snapshot)
		local night = snapshot.stageTag == "Night"
		local key = snapshot.stageAssetKey or "BlackSabbathStage"
		local drawnKey = `{key}:{snapshot.stageTag or ""}`
		if stageNight == drawnKey then
			return
		end
		stageNight = drawnKey
		stageLayer:ClearAllChildren()
		local id = (AssetManifest :: any)[key]
		if type(id) == "string" and id ~= PixelUi.UNSET_ASSET then
			local img = PixelUi.image(stageLayer, "Stage", 0, 0, PixelUi.NATIVE_WIDTH, ARENA_H, id)
			img.ZIndex = 1
		else
			drawPlaceholderNight(stageLayer, night)
		end
		-- Location-matched pixel ground stretches all the way to the bottom (y = 180)
		-- so the screen is never a black void below the stage.
		BattleGround.draw(stageLayer, key, snapshot.stageTag, GROUND_Y)
	end

	-- Fighters -------------------------------------------------------------------
	local renderFighters: (snapshot: Snapshot, actors: { [string]: Actor }) -> ()

	local function makeFighter(actor: Actor): FighterView
		local facingLeft = actor.team == "Enemy"
		local isBoss = actor.enemyTier == "Boss"
		local isMiniboss = actor.enemyTier == "Miniboss"
		local plateW = if isMiniboss then MINIBOSS_PLATE_W else PLATE_W
		local holder = PixelUi.frame(fighterLayer, actor.id, 0, FEET_Y - FighterSprite.FEET_ROW, 96, 96)
		local fighterScale = Instance.new("UIScale")
		fighterScale.Scale = FIGHTER_SCALE
		fighterScale.Parent = holder
		local shadow = BattleGround.shadow(holder, FighterSprite.FEET_ROW, isBoss or isMiniboss)
		local aura = PixelUi.frame(holder, "FireAura", 30, 24, 36, 66, Night.Fire)
		aura.BackgroundTransparency = 0.55
		aura.ZIndex = 0
		aura.Visible = false
		local isPlayer = actor.spriteKey == "PlayerIdle"
		local spriteKey: any = actor.spriteKey
		if (actor.id == "danny" or string.lower(actor.displayName) == "danny") and spriteKey == "CompanionIdle" then
			spriteKey = "DannyIdle"
		end
		local look: any = if isPlayer then callbacks.playerAppearance else (actor :: any).appearance
		local layers = if isPlayer then callbacks.playerSprites else nil
		local actorStandId: string? = (actor :: any).standId
		local standMeta = if actorStandId then BuildCatalog.StandsById[actorStandId] else nil
		local standKey = actor.standSpriteKey
			or (if standMeta then standMeta.sheetKey else nil)
			or (if spriteKey then COMPANION_STAND_KEYS[spriteKey] else nil)
		local stand = if standKey then FighterSprite.create(holder, standKey, facingLeft) else nil
		local standDirection = if facingLeft then -1 else 1
		local standHome = UDim2.fromOffset(-26 * standDirection, -10)
		local standAura = if stand then BattleVfx.mountAura(holder, if actor.team == "Player" then Night.Gold else Night.Shadow) else nil
		if stand then
			stand.Position = standHome
			stand.ZIndex = 1
			stand.Visible = actor.hp > 0
		end
		local sprite = FighterSprite.create(holder, spriteKey, facingLeft, look, layers, actor.silhouette)
		sprite.ZIndex = 2
		local avatarLayer: Frame? = nil
		local avatar: PresetAvatar.View? = nil
		if look and not actor.silhouette then
			local layer = PixelUi.frame(holder, if isPlayer then "PlayerR6" else "FighterR6", 0, 0, FighterSprite.CANVAS, FighterSprite.CANVAS)
			layer.ZIndex = 2
			layer.Visible = false
			avatarLayer = layer
			avatar = PresetAvatar.mount(layer, look, function()
				layer:SetAttribute("Ready", true)
				layer.Visible = sprite.Visible
				sprite.Visible = false
			end, PresetAvatar.BattleFraming)
			avatar.pose("Idle", 0, facingLeft)
		end
		local flash = PixelUi.frame(holder, "HitFlash", 34, 28, 28, 60, Colors.Hp)
		flash.BackgroundTransparency = 1

		-- The HUD twin of the 96 x 96 holder on the overlay.
		local hudHolder = Hud.frame(fighterHud, actor.id, 0, FEET_Y - FighterSprite.FEET_ROW, 96, 96)

		-- Small plate over the head: name, HP bar, HP + Stamina pips, Resolve.
		-- Minibosses get a slightly wider plate, gold trim, taller HP bar, and a MINIBOSS tag.
		-- Castle Bosses use the wide top-of-screen boss bar instead of a floating HP plate.
		local isPlayerTeam = actor.team == "Player"
		local plateX = (96 - plateW) // 2 - 1
		local plateH = if isPlayerTeam then 25 elseif isMiniboss then 24 else 21
		local plateY = if isMiniboss then -6 elseif isPlayerTeam then -6 else -3
		local plateOutline, plate = Hud.box(hudHolder, "Plate", plateX, plateY, plateW + 2, plateH, Colors.Panel)
		plateOutline.ZIndex = 2
		-- Click any fighter's plate to open the Unit Inspect modal.
		local inspectBtn = Hud.button(plateOutline, "Inspect", 0, 0, plateW + 2, plateH, "")
		inspectBtn.ZIndex = 4
		local actorIdForInspect = actor.id
		inspectBtn.Activated:Connect(function()
			local snap = lastSnapshot
			local live = snap and actorMap(snap)[actorIdForInspect]
			if not live then return end
			local tierText = if live.enemyTier == "Boss" then " [BOSS]" elseif live.enemyTier == "Miniboss" then " [MINIBOSS]" else ""
			inspectUi.title.Text = string.upper(live.displayName) .. tierText
			inspectUi.statStrip.Text = `HP {live.hp}/{live.maxHp}`
			local statusNames: { string } = {}
			for _, st in live.statuses do
				local rem = if st.turnsRemaining then ` ({st.turnsRemaining}t)` else ""
				table.insert(statusNames, `{st.label}{rem}`)
			end
			local statusLine = if #statusNames > 0 then table.concat(statusNames, ", ") else "None"
			inspectUi.stats.Text = `ATK {live.power}  SPD {live.speed}\nDODGE {live.dodgePercent}%  STA {live.stamina}/{live.maxStamina}\n{statusLine}`
			inspectUi.portSprite:ClearAllChildren()
			local portHolder = PixelUi.frame(inspectUi.portSprite, "F", -14, -18, 96, 96)
			local portScale = Instance.new("UIScale")
			portScale.Scale = 0.62
			portScale.Parent = portHolder
			local isMe = snap ~= nil and live.id == snap.playerActorId
			local inspectLook: any = if isMe then callbacks.playerAppearance else (live :: any).appearance
			if inspectLook and not live.silhouette then
				local pv = PresetAvatar.mount(portHolder, inspectLook, nil, PresetAvatar.BattleFraming)
				pv.pose("Idle", 0, live.team == "Enemy")
			else
				local inspectKey: any = live.spriteKey
				if (live.id == "danny" or string.lower(live.displayName) == "danny") and inspectKey == "CompanionIdle" then
					inspectKey = "DannyIdle"
				end
				FighterSprite.create(portHolder, inspectKey, live.team == "Enemy", nil, nil, live.silhouette)
			end
			inspectUi.box.Visible = true
		end)
		local minibossTag: Frame? = nil
		if isMiniboss then
			local tag = chip(hudHolder, "MinibossTag", plateX + (plateW - 38) // 2 + 1, plateY - 8, 38, 8, "MINIBOSS", Night.Miniboss, Night.GoldHi)
			tag.BackgroundColor3 = Night.Gold
			tag.ZIndex = 3
			minibossTag = tag
		end
		if actor.team == "Enemy" then
			-- Tap a foe to aim at it when a wave has more than one.
			local pick = Hud.button(hudHolder, "Pick", 24, 20, 48, 76, "")
			pick.ZIndex = 1
			local id = actor.id
			pick.Activated:Connect(function()
				local snapshot = lastSnapshot
				if not snapshot then
					return
				end
				local foes = 0
				for _, other in snapshot.actors do
					if other.team == "Enemy" and other.hp > 0 then
						foes += 1
					end
				end
				if foes > 1 then
					chosenFoe = id
					toast(`Target: {shortName(snapshot, id)}`)
					renderFighters(snapshot, actorMap(snapshot))
				end
			end)
		end
		local nameLabel = Hud.label(plate, "Name", 0, 0, plateW, 8, "", Colors.Text, Enum.TextXAlignment.Center)
		local hpBarH = if isMiniboss then 6 else 4
		local _, setHp = Hud.bar(plate, "Hp", 0, 8, plateW, hpBarH, if isMiniboss then Night.BossHp else Colors.Hp, Colors.HpBack)
		local hpTextY = 8 + hpBarH
		local hpText = Hud.label(plate, "HpText", 1, hpTextY, 30, 8, "", Colors.Text)
		local pipRow = Hud.frame(plate, "Stamina", 30, hpTextY + 2, 20, 3)
		local resolveOuter, setResolve = Hud.bar(plate, "Resolve", 1, hpTextY + 8, plateW - 2, 3, Night.Resolve, Night.ResolveBack)
		local statusRow = Hud.frame(hudHolder, "Statuses", plateX, plateY + plateH, plateW + 2, 8)
		statusRow.ZIndex = 2
		-- Active turn uses the gold plate border cleanly instead of a stray yellow side bar.
		local marker = Hud.frame(hudHolder, "Marker", plateX - 4, 0, 3, 7, Colors.Victory)
		marker.Visible = false
		marker.ZIndex = 2

		-- One row under the feet, so the sprite's face and body stay clear.
		-- renderFighters sizes the row to the space between this fighter and its neighbours.
		local callouts = Hud.frame(hudHolder, "Callouts", 0, CALLOUT_Y, 96, CALLOUT_H)
		callouts.ZIndex = 2
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, CALLOUT_GAP)
		layout.Parent = callouts

		return {
			root = holder,
			hudRoot = hudHolder,
			shadow = shadow,
			sprite = sprite,
			stand = stand,
			standHome = standHome,
			standDirection = standDirection,
			standAnimation = 0,
			avatar = avatar,
			avatarLayer = avatarLayer,
			avatarAnimation = 0,
			aura = aura,
			standAura = standAura,
			flash = flash,
			marker = marker,
			plateOutline = plateOutline,
			minibossTag = minibossTag,
			nameLabel = nameLabel,
			setHp = setHp,
			hpText = hpText,
			pipRow = pipRow,
			pips = {},
			setResolve = setResolve,
			resolveOuter = resolveOuter,
			statusRow = statusRow,
			callouts = callouts,
			tier = actor.enemyTier,
			silhouette = actor.silhouette,
		}
	end

	local function renderPips(view: FighterView, actor: Actor)
		local maxPips = math.max(0, actor.maxStamina)
		if #view.pips ~= maxPips then
			for _, pip in view.pips do
				pip:Destroy()
			end
			table.clear(view.pips)
			-- Fit up to 20 px: 3 px pips with a 1 px gap, narrower if needed.
			local step = if maxPips > 0 then math.max(2, math.min(4, (20 + 1) // maxPips)) else 4
			local width = maxPips * step - 1
			view.pipRow.Position = Hud.offset(PLATE_W - width, 14)
			-- No Stamina (Black Sabbath): give the HP text the whole plate.
			view.hpText.Size = Hud.offset(if maxPips > 0 then PLATE_W - width - 2 else PLATE_W - 2, 8)
			for i = 1, maxPips do
				table.insert(view.pips, Hud.frame(view.pipRow, `Pip{i}`, (i - 1) * step, 0, step - 1, 3, Colors.StaminaBack))
			end
		end
		for i, pip in view.pips do
			pip.BackgroundColor3 = if i <= actor.stamina then Colors.Guard else Colors.StaminaBack
		end
	end

	local function renderStatuses(view: FighterView, actor: Actor)
		view.statusRow:ClearAllChildren()
		for index, status in actor.statuses do
			if index > 2 then
				break
			end
			local code = STATUS_SHORT[status.id] or string.upper(string.sub(status.id, 1, 3))
			local color = if status.id == "Exposed" then Colors.Victory
				elseif status.id == "Fade" then Night.Shadow
				elseif status.id == "Stun" then Colors.Defeat
				else Colors.PanelLight
			local outline, _fill, label = chip(view.statusRow, status.id, (index - 1) * 26, 0, 25, 8, code, color)
			-- Removable statuses get a green outline so cures are easy to spot.
			outline.BackgroundColor3 = if status.isRemovable then Night.Removable else Colors.Ink
			label.TextColor3 = if status.id == "Exposed" then Colors.Ink else Colors.Text
			local press = Hud.button(outline, "Press", 0, 0, 25, 8, "")
			local turns = if status.turnsRemaining then `, {status.turnsRemaining}T left` else ""
			local desc = `{status.label}{turns}{if status.isRemovable then " [Removable]" else ""}`
			press.MouseEnter:Connect(function()
				tipLabel.Text = string.upper(desc)
				tipBox.Visible = true
			end)
			press.MouseLeave:Connect(function()
				tipBox.Visible = false
			end)
			press.Activated:Connect(function()
				toast(desc)
			end)
		end
	end

	-- Sized to its text on the overlay grid. Chips are added in priority order
	-- (TARGETED first) while they fit the row whole; one that would not fit is
	-- left out rather than truncated. The plate already shows fire, Finisher
	-- and the active fighter by colour.
	local function addCallout(view: FighterView, order: number, text: string, color: Color3, textColor: Color3?)
		local rowW = view.callouts.Size.X.Offset
		local used = 0
		for _, child in view.callouts:GetChildren() do
			if child:IsA("Frame") then
				used += child.Size.X.Offset + CALLOUT_GAP
			end
		end
		local h = CALLOUT_H * Hud.scale
		local textW = TextService:GetTextSize(text, PixelUi.HUD_TEXT_SIZE, Enum.Font.Arcade, Vector2.new(1000, h)).X
		local w = textW + 4
		if used + w > rowW and used > 0 then
			return
		end
		w = math.min(w, rowW)
		local outline, fill = PixelUi.box(view.callouts, `Callout{order}`, 0, 0, w, h, color)
		outline.LayoutOrder = order
		local label = PixelUi.label(fill, "Text", 0, 0, w - 2, h - 2, text, textColor or Colors.Text, Enum.TextXAlignment.Center)
		label.TextSize = PixelUi.HUD_TEXT_SIZE
	end

	function renderFighters(snapshot: Snapshot, actors: { [string]: Actor })
		for id, view in fighters do
			if not actors[id] then
				view.root:Destroy()
				view.hudRoot:Destroy()
				fighters[id] = nil
			end
		end

		local exposure = snapshot.exposure
		local partyIndex = 0
		local enemyCount, livingFoes = 0, 0
		for _, actor in snapshot.actors do
			if actor.team == "Enemy" then
				enemyCount += 1
				if actor.hp > 0 then
					livingFoes += 1
				end
			end
		end
		local enemySlots = ENEMY_SLOTS[math.clamp(enemyCount, 1, 4)]
		local enemyIndex = 0
		local chosen = chosenFoe
		if chosen and (actors[chosen] == nil or actors[chosen].hp <= 0) then
			chosenFoe = nil
		end
		-- Slots first, so each callout row can take the space up to the halfway
		-- point to its nearest neighbour (and the screen edge) without colliding.
		local slotX: { [string]: number } = {}
		local slotDy: { [string]: number } = {}
		for _, actor in snapshot.actors do
			if actor.team == "Player" then
				-- Player 1 defaults to front slot 1; SWAP flips front/back with Companion 1.
				local idx = if actor.id == snapshot.playerActorId then 1 else math.max(2, partyIndex + 1)
				if partySwapped and (idx == 1 or idx == 2) then
					idx = if idx == 1 then 2 else 1
				end
				partyIndex += 1
				local pos = PARTY_SLOTS[math.min(idx, #PARTY_SLOTS)]
				slotX[actor.id] = pos[1]
				slotDy[actor.id] = pos[2]
			else
				enemyIndex += 1
				local pos = enemySlots[math.min(enemyIndex, #enemySlots)]
				slotX[actor.id] = pos[1]
				slotDy[actor.id] = pos[2]
			end
		end
		local half = FighterSprite.CANVAS // 2
		for _, actor in snapshot.actors do
			local view = fighters[actor.id]
			if not view then
				view = makeFighter(actor)
				fighters[actor.id] = view
			end
			assert(view)
			local x = slotX[actor.id]
			local dy = slotDy[actor.id] or 0
			view.root.Position = UDim2.fromOffset(x, FEET_Y + dy - FighterSprite.FEET_ROW)
			view.hudRoot.Position = Hud.offset(x, FEET_Y + dy - FighterSprite.FEET_ROW)
			local centre = x + half
			local room = math.min(centre, PixelUi.NATIVE_WIDTH - centre) * 2
			for otherId, otherX in slotX do
				if otherId ~= actor.id then
					room = math.min(room, math.abs(otherX - x))
				end
			end
			local rowW = math.min(FighterSprite.CANVAS, room) * Hud.scale - CALLOUT_GAP
			view.callouts.Size = UDim2.fromOffset(rowW, CALLOUT_H * Hud.scale)
			view.callouts.Position = UDim2.fromOffset((FighterSprite.CANVAS * Hud.scale - rowW) // 2, CALLOUT_Y * Hud.scale)

			local down = actor.hp <= 0
			local isBoss = actor.enemyTier == "Boss"
			local isMiniboss = actor.enemyTier == "Miniboss"
			local onFire = actor.onFireTurnsRemaining > 0
			local active = actor.id == snapshot.activeActorId
			local avatarLayer = view.avatarLayer
			local avatarReady = avatarLayer ~= nil and avatarLayer:GetAttribute("Ready") == true
			-- Downed fighters stay on screen, knocked down on the ground (preserving sprite colors).
			view.sprite.Visible = not avatarReady
			view.sprite.Rotation = if down then (if actor.team == "Enemy" then 90 else -90) else 0
			view.sprite.Position = if down then UDim2.fromOffset(0, 28) else UDim2.fromOffset(0, 0)
			if avatarLayer then
				avatarLayer.Visible = avatarReady
				avatarLayer.Rotation = if down then (if actor.team == "Enemy" then 90 else -90) else 0
				avatarLayer.Position = if down then UDim2.fromOffset(0, 28) else UDim2.fromOffset(0, 0)
			end
			for _, desc in view.sprite:GetDescendants() do
				if desc:IsA("ImageLabel") then
					if down then
						if desc:GetAttribute("PbaOrigColor") == nil then
							desc:SetAttribute("PbaOrigColor", desc.ImageColor3)
						end
						desc.ImageColor3 = Color3.fromRGB(95, 92, 108)
						desc.ImageTransparency = 0.25
					elseif not actor.silhouette then
						local orig = desc:GetAttribute("PbaOrigColor")
						if typeof(orig) == "Color3" then
							desc.ImageColor3 = orig
							desc:SetAttribute("PbaOrigColor", nil)
						end
						desc.ImageTransparency = 0
					end
				end
			end
			view.shadow.Visible = true
			if down then
				view.shadow.Size = UDim2.fromOffset(48, 8)
				view.shadow.Position = UDim2.fromOffset(24, FighterSprite.FEET_ROW - 2)
			else
				local sw = if isBoss or isMiniboss then 38 else 30
				view.shadow.Size = UDim2.fromOffset(sw, 6)
				view.shadow.Position = UDim2.fromOffset((96 - sw) // 2, FighterSprite.FEET_ROW - 3)
			end
			view.aura.Visible = onFire and not down
			if view.stand then
				view.stand.Visible = not down
			end
			if view.standAura then
				view.standAura.Visible = not down and not actor.silhouette
			end
			view.marker.Visible = active and not down and snapshot.outcome == "InProgress"
			if view.marker.Visible then
				view.marker.BackgroundColor3 = if actor.team == "Player" then Night.GoldHi else Colors.Heavy
			end
			-- Castle bosses display their HP on the huge top boss bar instead of a floating plate.
			view.plateOutline.Visible = not isBoss
			if view.minibossTag then
				view.minibossTag.Visible = isMiniboss and not down
			end
			view.nameLabel.Text = if down then `{shortName(snapshot, actor.id)} DOWN` else shortName(snapshot, actor.id)
			view.nameLabel.TextColor3 = if isMiniboss then Night.GoldHi elseif actor.finisherReady then Colors.Victory elseif active then Colors.Active else Colors.Text
			local aimed = livingFoes > 1 and actor.id == chosenFoe
			view.plateOutline.BackgroundColor3 = if onFire then Night.Fire
				elseif aimed then Night.GoldHi
				elseif isMiniboss then Night.Gold
				elseif active then Colors.Active
				else Colors.Ink
			view.setHp(if actor.maxHp > 0 then actor.hp / actor.maxHp else 0)
			view.hpText.Text = `{actor.hp}/{actor.maxHp}`
			renderPips(view, actor)
			view.resolveOuter.Visible = actor.team == "Player"
			view.setResolve(math.clamp(actor.resolve / CombatTypes.Phase2Limits.MaxResolve, 0, 1))
			renderStatuses(view, actor)

			for _, child in view.callouts:GetChildren() do
				if child:IsA("Frame") then
					child:Destroy()
				end
			end
			if not down then
				if exposure and exposure.exposedFollowUpActorId == actor.id then
					addCallout(view, 2, "BOOSTED HIT", Colors.Victory, Colors.Ink)
				end
				if exposure and exposure.targetId == actor.id then
					addCallout(view, 2, `EXPOSED -{exposure.mitigationPenaltyPp}`, Colors.Victory, Colors.Ink)
				end
				if onFire then
					addCallout(view, 3, `ON FIRE {actor.onFireTurnsRemaining}T`, Night.Fire, Colors.Ink)
				end
				if actor.finisherReady then
					addCallout(view, 4, "FINISHER!", Colors.Victory, Colors.Ink)
				end
				if actor.isDefending then
					addCallout(view, 5, "GUARD", Colors.Guard, Colors.Ink)
				end
			end
		end
	end

	-- Arena corners + intent banner ---------------------------------------------------
	local function grabState(snapshot: Snapshot): (boolean, boolean)
		local step = snapshot.blackSabbathStep
		local grabStep = step == "ShadowGrabWindup" or step == "ShadowGrabLanding"
		local grabLive = false
		for _, intent in snapshot.enemyIntents do
			if intent.moveId == "ShadowGrab" then
				grabLive = true
			end
		end
		return grabStep, grabLive
	end

	local function renderCorners(snapshot: Snapshot)
		local night = snapshot.stageTag == "Night"
		local tag = snapshot.stageTag or "Neutral"
		stageLabel.Text = `{STAGE_TEXT[tag] or string.upper(tag)} - TURN {snapshot.turn}`
		stageFill.BackgroundColor3 = if night then Night.Tag else Colors.PanelLight
		local step = snapshot.blackSabbathStep
		-- Hide Wave X/Y badge on Act fights; only show Black Sabbath sandbox steps.
		stepBox.Visible = step ~= nil
		if step == nil then
			stepLabel.Text = ""
			stepFill.BackgroundColor3 = Colors.Panel
		end
		local retreat = snapshot.retreatLegality
		retreatBox.Visible = callbacks.onRetreat ~= nil and retreat ~= nil and snapshot.outcome == "InProgress"
		if retreat then
			local armed = retreatArmed > os.clock()
			retreatLabel.Text = if armed then "SURE?" else "RETREAT"
			retreatFill.BackgroundColor3 = if armed then Colors.Heavy elseif retreat.canUse and not busy then Colors.Panel else Colors.Disabled
			retreatLabel.TextColor3 = if retreat.canUse and not busy then Colors.Text else Colors.TextDim
		end
		for i, line in ov.fullLogLines do
			local event = snapshot.log[#snapshot.log - FULL_LOG_LINES + i]
			line.Text = if event then `T{event.turn}  {event.message}` else ""
		end
		if step == nil then
			return
		end
		local grabStep, grabLive = grabState(snapshot)
		-- A UV Flash or Hamon Interrupt removes the grab intent; say so instead of
		-- still warning that it is about to land.
		local grabBroken = grabStep and not grabLive
		stepLabel.Text = if grabBroken then "GRAB BROKEN" else STEP_TEXT[step] or step
		stepFill.BackgroundColor3 = if grabBroken then Colors.Panel
			elseif step == "ShadowGrabWindup" then Night.Shadow
			elseif step == "ShadowGrabLanding" then Colors.Heavy
			else Colors.Panel
	end

	local function intentTexts(snapshot: Snapshot, intent: Intent): (string, string)
		local when = if intent.landingTurn <= snapshot.turn then "NOW" else `T{intent.landingTurn}`
		local verb = if intent.stage == "Windup" then "LANDS" elseif intent.stage == "Landing" then "LANDING" else "HITS"
		local line1 = `INTENT: {string.upper(intent.label)} ({verb} {when})`
		if #line1 > 33 then
			-- Long move names: drop the prefix so the timing stays readable.
			line1 = `{string.upper(intent.label)} ({verb} {when})`
		end
		local parts: { string } = {}
		if intent.targetId == intent.actorId then
			table.insert(parts, "Self")
		else
			local who = if intent.targeting == "Party" then "PARTY" else shortName(snapshot, intent.targetId)
			table.insert(parts, `Target: {who}`)
		end
		if intent.estimatedPower > 0 then
			table.insert(parts, `PWR {math.round(intent.estimatedPower)}`)
		end
		if intent.uvCancelable then
			table.insert(parts, "UV")
		end
		if intent.offensiveInterruptible then
			table.insert(parts, "INT")
		end
		return line1, table.concat(parts, " - ")
	end

	local lastTurnActiveId: string? = nil
	local function renderTurnQueue(snapshot: Snapshot, actors: { [string]: Actor })
		for _, chipFrame in turnChips do
			chipFrame:Destroy()
		end
		table.clear(turnChips)
		if snapshot.outcome ~= "InProgress" then
			turnBar.Visible = false
			return
		end
		-- Build a full rotating queue of ALL living actors (never shrinking to 1 chip mid-round):
		-- active actor first, then remaining turnOrder entries, then already-acted living actors by speed.
		local queueIds: { string } = {}
		local seen: { [string]: boolean } = {}
		if snapshot.activeActorId and actors[snapshot.activeActorId] and actors[snapshot.activeActorId].hp > 0 then
			table.insert(queueIds, snapshot.activeActorId)
			seen[snapshot.activeActorId] = true
		end
		for _, entry in snapshot.turnOrder do
			local a = actors[entry.actorId]
			if a and a.hp > 0 and not seen[a.id] then
				table.insert(queueIds, a.id)
				seen[a.id] = true
			end
		end
		local rest: { Actor } = {}
		for _, a in snapshot.actors do
			if a.hp > 0 and not seen[a.id] then
				table.insert(rest, a)
			end
		end
		table.sort(rest, function(a, b) return a.speed > b.speed end)
		for _, a in rest do
			table.insert(queueIds, a.id)
		end

		local visibleCount = math.min(#queueIds, 4)
		turnBar.Visible = visibleCount > 0
		if not turnBar.Visible then
			return
		end
		local turnKey = `{snapshot.turn}:{tostring(snapshot.activeActorId)}`
		local shifted = ov.lastTurnKey ~= "" and ov.lastTurnKey ~= turnKey
		ov.lastTurnKey = turnKey
		lastTurnActiveId = snapshot.activeActorId
		turnBarFill.ClipsDescendants = true
		local innerW = TURN_BAR_W - 2
		local slotW = math.floor((innerW - 2 - (visibleCount - 1) * 2) / visibleCount)
		local x = 1
		for index = 1, visibleCount do
			local actorId = queueIds[index]
			local actor = actors[actorId]
			local isActive = actorId == snapshot.activeActorId
			local isEnemy = actor ~= nil and actor.team == "Enemy"
			local fillCol = if isActive then Night.GoldHi elseif isEnemy then Night.Banner else Night.Select
			local textCol = if isActive then Colors.Ink elseif isEnemy then Colors.Heavy else Colors.Text
			local startX = if shifted then x + math.min(slotW, 36) else x
			local outline = chip(turnBarFill, `Turn{index}`, startX, 1, slotW, TURN_BAR_H - 4, shortName(snapshot, actorId), fillCol, textCol)
			outline.BackgroundColor3 = if isActive then Night.Gold else Night.Dock
			if shifted then
				TweenService:Create(outline, TweenInfo.new(0.20 / speedMultiplier(), Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Position = Hud.offset(x, 1),
				}):Play()
			end
			table.insert(turnChips, outline)
			x += slotW + 2
		end
	end

	local function renderBossBar(snapshot: Snapshot): boolean
		local boss: Actor? = nil
		for _, actor in snapshot.actors do
			if actor.team == "Enemy" and actor.enemyTier == "Boss" then
				boss = actor
				break
			end
		end
		if not boss then
			bossUi.bar.Visible = false
			return false
		end
		bossUi.bar.Visible = true
		local phaseNum = snapshot.bossPhase or 1
		local phaseTotal = snapshot.bossPhaseCount or 2
		bossUi.phaseLabel.Text = `PHASE {phaseNum}/{phaseTotal}`
		bossUi.nameLabel.Text = string.upper(boss.displayName)
		bossUi.hpLabel.Text = `{boss.hp} / {boss.maxHp}`
		bossUi.iconLabel.Text = if boss.silhouette then "?" else "B"
		bossUi.setHp(if boss.maxHp > 0 then boss.hp / boss.maxHp else 0)
		bossUi.phaseNotch.Visible = phaseTotal > 1 and phaseNum < phaseTotal
		return true
	end

	local function renderIntent(_snapshot: Snapshot, _actors: { [string]: Actor }, _hasBossBar: boolean)
		-- Intent banner hidden in Complex's battle UI.
		intentBox.Visible = false
		return
	end

	local function _unusedRenderIntent(snapshot: Snapshot, actors: { [string]: Actor }, hasBossBar: boolean)
		local intent: Intent? = snapshot.enemyIntents[1]
		if intent and snapshot.outcome == "InProgress" then
			local color = if intent.telegraphKind == "Heavy" then Colors.Heavy
				elseif intent.telegraphKind == "Guard" then Night.Shadow
				else Colors.Attack
			intentBox.Visible = true
			intentBox.Position = Hud.offset(INTENT_X, if hasBossBar then INTENT_BOSS_Y else INTENT_Y)
			local line1, line2 = intentTexts(snapshot, intent)
			intentLine1.Text = line1
			intentLine1.TextColor3 = if intent.telegraphKind == "Heavy" then Colors.Victory else color
			intentLine2.Text = line2
		else
			intentBox.Visible = false
		end

		local fade: CombatTypes.StatusView? = nil
		for _, actor in actors do
			if actor.team == "Enemy" then
				for _, status in actor.statuses do
					if status.id == "Fade" then
						fade = status
					end
				end
			end
		end
		fadeBox.Visible = fade ~= nil and snapshot.outcome == "InProgress"
		if fade then
			local turns = if fade.turnsRemaining then ` {fade.turnsRemaining}T` else ""
			fadeLabel.Text = `FADE +20 DODGE{turns}`
		end
	end

	-- Dock: left menu ---------------------------------------------------------------
	local renderDock: (snapshot: Snapshot) -> ()

	local function rerender()
		local snapshot = lastSnapshot
		if snapshot then
			renderDock(snapshot)
		end
	end

	for _, entry in MENU_ORDER do
		local view = menuViews[entry]
		view.button.Activated:Connect(function()
			local snapshot = lastSnapshot
			if inputLocked() or not snapshot then
				return
			end
			if entry == "Guard" and canSkip(snapshot) then
				callbacks.onEndTurn()
				return
			end
			if menu == entry and centerMode == "Menu" and (entry == "Attack" or entry == "Guard") then
				-- Second press on ATTACK / GUARD confirms, like the USE button.
				usePrimary(optionFor(snapshot, if entry == "Attack" then "BasicStrike" else "Defend"))
				return
			end
			menu = entry
			centerMode = "Menu"
			selectedItem = nil
			rerender()
		end)
	end

	local function renderMenu(snapshot: Snapshot, actor: Actor?)
		local live = snapshot.outcome == "InProgress"
		if actor then
			actorLabel.Text = shortName(snapshot, actor.id)
			actorLabel.TextColor3 = Colors.Active
			staLabel.Text = `{actor.stamina}/{actor.maxStamina}`
		elseif live then
			actorLabel.Text = shortName(snapshot, snapshot.activeActorId)
			actorLabel.TextColor3 = Colors.Heavy
			staLabel.Text = ""
		else
			actorLabel.Text = ""
			staLabel.Text = ""
		end
		local skip = canSkip(snapshot)
		local locked = inputLocked()
		for _, entry in MENU_ORDER do
			local view = menuViews[entry]
			local selected = menu == entry and actor ~= nil
			local text = string.upper(entry)
			local extra = ""
			local usable = actor ~= nil and not locked
			if entry == "Attack" then
				local option = optionFor(snapshot, "BasicStrike")
				usable = usable and option ~= nil and option.legality.canUse
			elseif entry == "Skills" then
				local any = false
				for _, option in skillOptions(snapshot) do
					any = any or option.legality.canUse
				end
				usable = usable and #snapshot.primaryOptions > 0
				extra = if any then "" else "-"
			elseif entry == "Guard" then
				if skip then
					text = "SKIP TURN"
				else
					local option = optionFor(snapshot, "Defend")
					usable = usable and option ~= nil and option.legality.canUse
				end
			else
				extra = `x{snapshot.belt.beltChargesRemaining}`
			end
			view.label.Text = if selected then `> {text}` else `  {text}`
			view.extra.Text = extra
			view.fill.BackgroundColor3 = if selected then Night.Select else Night.Dock
			view.label.TextColor3 = if usable then Colors.Text else Colors.TextDim
			view.extra.TextColor3 = if snapshot.belt.beltChargesRemaining > 0 then Colors.TextDim else Colors.Defeat
		end
		qteModeLabel.Text = `QTE: [{QTE_MODE_TEXT[snapshot.qteMode] or snapshot.qteMode}]`
		local canToggle = not inputLocked() and live
		qteModeLabel.TextColor3 = if canToggle then Colors.TextDim else Colors.Disabled
	end

	-- Dock: centre pane ---------------------------------------------------------------
	local rowActions: { [Row]: () -> () } = {}
	local function bindRow(row: Row, action: (() -> ())?)
		rowActions[row] = action :: any
	end
	for _, row in skillRows do
		row.button.Activated:Connect(function()
			local action = rowActions[row]
			if action and not inputLocked() then
				action()
			end
		end)
	end
	for _, row in targetRows do
		row.button.Activated:Connect(function()
			local action = rowActions[row]
			if action and not inputLocked() then
				action()
			end
		end)
	end

	local function grabWarning(snapshot: Snapshot): string
		local intent = snapshot.enemyIntents[1]
		if not intent or snapshot.outcome ~= "InProgress" then
			return ""
		end
		if intent.offensiveInterruptible or intent.uvCancelable then
			return "WINDUP: GUARD / INT / UV!"
		end
		if intent.stage == "Landing" then
			return `{string.upper(intent.label)} LANDS NOW!`
		end
		return ""
	end

	local function oddsText(option: PrimaryOption): string
		local parts: { string } = {}
		local target = option.targets[1]
		if target then
			table.insert(parts, `HIT {target.hitIfExecutedPercent}%`)
			local dMin = (target :: any).damageMin
			local dMax = (target :: any).damageMax
			if type(dMin) == "number" and type(dMax) == "number" then
				table.insert(parts, if dMin == dMax then `DMG {dMin}` else `DMG {dMin}-{dMax}`)
			end
			if target.interruptIfExecutedPercent then
				table.insert(parts, `INT {target.interruptIfExecutedPercent}%`)
			end
		end
		if option.qte == "HighRiskThreeCheck" then
			table.insert(parts, "3 CHECKS")
		elseif option.qte == "Standard" then
			table.insert(parts, "1 CHECK")
		end
		if option.effectiveQteMode then
			table.insert(parts, `QTE {QTE_MODE_TEXT[option.effectiveQteMode] or option.effectiveQteMode}`)
		end
		return table.concat(parts, "  ")
	end

	local function showBody(which: Frame)
		detailBody.Visible = which == detailBody
		skillsBody.Visible = which == skillsBody
		beltBody.Visible = which == beltBody
		targetBody.Visible = which == targetBody
		-- Target rows put BACK where the tag goes, so the title can run longer.
		centerTitle.Size = Hud.offset(if which == targetBody then 118 else 70, 9)
	end

	local function renderDetail(snapshot: Snapshot, moveId: string)
		showBody(detailBody)
		local option = optionFor(snapshot, moveId)
		centerTitle.Text = MOVE_NAME[moveId] or moveId
		if not option then
			centerTag.Text = ""
			detailText.Text = "Waiting for your turn."
			detailOdds.Text = ""
			warnBox.Visible = false
			useBox.Visible = false
			return
		end
		centerTag.Text = slotTag(option)
		centerTag.TextColor3 = if option.slot == "BonusPrimary" then Colors.Victory else Colors.Active
		detailText.Text = MOVE_BLURB[moveId] or option.label
		if option.legality.canUse then
			detailOdds.Text = `{TAG_SHORT[option.scalingTag] or ""} {oddsText(option)}`
			detailOdds.TextColor3 = Colors.TextDim
		else
			detailOdds.Text = reasonOf(option.legality)
			detailOdds.TextColor3 = Colors.Heavy
		end
		warnBox.Visible = false
		warnLabel.Text = ""
		useBox.Visible = true
		local usable = option.legality.canUse and not inputLocked()
		useFill.BackgroundColor3 = if usable then Colors.Button else Colors.Disabled
		useLabel.TextColor3 = if usable then Colors.Text else Colors.TextDim
	end

	local function renderSkills(snapshot: Snapshot)
		showBody(skillsBody)
		local actor = activeParty(snapshot)
		local _ = actor
		centerTitle.Text = "SKILLS"
		centerTag.Text = hoverNote or "PRI - ENDS TURN"
		centerTag.TextColor3 = if hoverNote then Colors.Heavy else Colors.Active
		local list = skillOptions(snapshot)
		skillsScroll.CanvasSize = UDim2.fromOffset(0, 20 * #list)
		for i, row in skillRows do
			local option = list[i]
			row.box.Visible = option ~= nil
			if option then
				local usable = option.legality.canUse and not inputLocked()
				local move = MoveCatalog.ById[option.moveId]
				local finisher = move ~= nil and move.trait == "Finisher" and option.legality.canUse
				row.cells[1].Text = MOVE_NAME[option.moveId] or option.label
				row.cells[2].Text = if option.staminaCost > 0 then `{option.staminaCost}ST` else "-"
				row.cells[3].Text = TAG_SHORT[option.scalingTag] or ""
				local note = if option.legality.canUse
					then (if option.qte == "HighRiskThreeCheck" then "3 CHECKS"
						elseif option.qte == "Standard" then "1 CHECK"
						else (option.targets[1] and `HIT {option.targets[1].hitIfExecutedPercent}%` or ""))
					else "LOCKED"
				row.cells[4].Text = note
				row.fill.BackgroundColor3 = if finisher then Night.Fire elseif usable then Night.Dock else Night.Dock
				row.box.BackgroundColor3 = if finisher then Colors.Victory elseif usable then Night.Select else Night.Dock
				for c, cell in row.cells do
					cell.TextColor3 = if not usable then Colors.TextDim
						elseif c == 2 then Colors.Guard
						elseif c == 3 then Colors.Victory
						else Colors.Text
				end
				bindRow(row, function()
					local current = lastSnapshot
					usePrimary(if current then optionFor(current, option.moveId) else nil)
				end)
			else
				bindRow(row, nil)
			end
		end
	end

	local function renderBelt(snapshot: Snapshot)
		showBody(beltBody)
		local belt = snapshot.belt
		local limits = CombatTypes.Phase2Limits
		centerTitle.Text = "BELT - SECONDARY"
		centerTag.Text = `CHG {belt.beltChargesRemaining}/{limits.PartyBeltCharges} HEAL {belt.directHealsRemaining}/{limits.DirectHealsPerFight}`
		centerTag.TextColor3 = if belt.beltChargesRemaining > 0 then Colors.Active else Colors.Defeat
		for i, tile in beltTiles do
			local item = belt.items[i]
			tile.box.Visible = item ~= nil
			if item then
				local usable = item.legality.canUse and not inputLocked()
				local assetId = (AssetManifest :: any)[`{item.itemId}Icon`]
				local hasIcon = type(assetId) == "string" and assetId ~= PixelUi.UNSET_ASSET
				tile.icon.Visible = hasIcon
				if hasIcon then
					tile.icon.Image = assetId
				end
				tile.code.Text = ITEM_SHORT[item.itemId] or string.upper(string.sub(item.itemId, 1, 3))
				tile.stock.Text = `x{item.stock}`
				tile.fill.BackgroundColor3 = if usable then Colors.Button
					elseif item.itemId == "UVFlash" and item.stock > 0 then Night.Tag
					else Colors.Disabled
				tile.code.TextColor3 = if usable then Colors.Text else Colors.TextDim
				tile.stock.TextColor3 = if item.stock > 0 then Colors.Stamina else Colors.Defeat
				tile.box.BackgroundColor3 = if item.itemId == "UVFlash" and item.legality.canUse then Colors.Victory else Colors.Ink
			end
		end
	end

	local function setTargetRow(row: Row, text: string, legality: Legality, onUse: () -> ())
		row.box.Visible = true
		local usable = legality.canUse and not inputLocked()
		row.cells[1].Text = text
		row.cells[1].TextColor3 = if usable then Colors.Text else Colors.TextDim
		row.cells[2].Text = if legality.canUse then "> USE" else reasonOf(legality)
		row.cells[2].TextColor3 = if legality.canUse then Colors.Active else Colors.Heavy
		row.box.BackgroundColor3 = if usable then Night.Select else Night.Dock
		bindRow(row, function()
			if legality.canUse then
				centerMode = "Menu"
				selectedItem = nil
				onUse()
			else
				toast(reasonOf(legality))
			end
		end)
	end

	local function renderTargets(snapshot: Snapshot)
		showBody(targetBody)
		for _, row in targetRows do
			row.box.Visible = false
			bindRow(row, nil)
		end
		if centerMode == "ItemTargets" then
			local item: BeltItemView? = nil
			for _, candidate in snapshot.belt.items do
				if candidate.itemId == selectedItem then
					item = candidate
				end
			end
			if not item then
				centerMode = "Menu"
				renderBelt(snapshot)
				return
			end
			centerTitle.Text = `{string.upper(item.label)} x{item.stock}`
			centerTag.Text = "" -- BACK sits here
			centerTag.TextColor3 = Colors.Guard
			targetTip.Text = if item.itemId == "UVFlash" then UV_TOOLTIP
				elseif item.legality.canUse then "Pick who gets it:"
				else reasonOf(item.legality)
			targetTip.TextColor3 = if item.legality.canUse or item.itemId == "UVFlash" then Colors.Victory else Colors.Heavy
			for i, preview in item.targets do
				local row = targetRows[i]
				if not row then
					break
				end
				local itemId = item.itemId
				local targetId = preview.targetId
				local text = if preview.summary ~= "" then `{shortName(snapshot, targetId)}: {preview.summary}` else shortName(snapshot, targetId)
				setTargetRow(row, text, preview.legality, function()
					callbacks.onBeltItem(itemId, targetId)
				end)
			end
		else
			local companion = snapshot.companion
			local redirect = companion and companion.redirect
			if not redirect then
				centerMode = "Menu"
				return
			end
			local limit = CombatTypes.Phase2Limits.CompanionRedirectsPerFight
			centerTitle.Text = `REDIRECT {redirect.usesRemaining}/{limit}`
			centerTag.Text = "" -- BACK sits here
			centerTag.TextColor3 = Colors.Guard
			local intentName = "the attack"
			for _, intent in snapshot.enemyIntents do
				if intent.id == redirect.intentId then
					intentName = string.upper(intent.label)
				end
			end
			targetTip.Text = if redirect.legality.canUse
				then `{intentName} -> {shortName(snapshot, redirect.originalTargetId)}. Who takes it?`
				else reasonOf(redirect.legality)
			targetTip.TextColor3 = if redirect.legality.canUse then Colors.Victory else Colors.Heavy
			local intentId = redirect.intentId
			for i, target in redirect.targets do
				local row = targetRows[i]
				if not row then
					break
				end
				local recipientId = target.recipientId
				local guard = if target.recipientIsDefending then "GUARDING" else "NOT GUARDING"
				setTargetRow(row, `{shortName(snapshot, recipientId)} ({guard})`, target.legality, function()
					callbacks.onRedirect(intentId, recipientId)
				end)
			end
		end
	end

	local function renderCenter(snapshot: Snapshot)
		if snapshot.outcome ~= "InProgress" then
			showBody(detailBody)
			centerTitle.Text = if snapshot.outcome == "Victory" then "VICTORY"
				elseif snapshot.outcome == "Retreated" then "RETREATED"
				else "DEFEAT"
			centerTag.Text = ""
			detailText.Text = "The fight is over."
			detailOdds.Text = ""
			warnBox.Visible = false
			useBox.Visible = false
			return
		end
		if centerMode ~= "Menu" then
			renderTargets(snapshot)
			if centerMode ~= "Menu" then
				return
			end
		end
		if menu == "Attack" then
			renderDetail(snapshot, "BasicStrike")
		elseif menu == "Guard" then
			if canSkip(snapshot) then
				showBody(detailBody)
				centerTitle.Text = "SKIP TURN"
				centerTag.Text = ""
				local actor = activeParty(snapshot)
				local stunned = false
				if actor then
					for _, status in actor.statuses do
						stunned = stunned or status.id == "Stun"
					end
				end
				detailText.Text = if stunned
					then "Stunned: no Primary this turn. Use your Secondary, then skip."
					else "No Primary left this turn. Skip to the next fighter."
				detailOdds.Text = ""
				warnBox.Visible = false
				useBox.Visible = true
				useFill.BackgroundColor3 = if inputLocked() then Colors.Disabled else Colors.Button
				useLabel.TextColor3 = if inputLocked() then Colors.TextDim else Colors.Text
			else
				renderDetail(snapshot, "Defend")
			end
		elseif menu == "Skills" then
			renderSkills(snapshot)
		else
			renderBelt(snapshot)
		end
	end

	useButton.Activated:Connect(function()
		local snapshot = lastSnapshot
		if inputLocked() or not snapshot then
			return
		end
		if menu == "Guard" and canSkip(snapshot) then
			callbacks.onEndTurn()
			return
		end
		usePrimary(optionFor(snapshot, if menu == "Guard" then "Defend" else "BasicStrike"))
	end)

	for i, tile in beltTiles do
		tile.button.Activated:Connect(function()
			local snapshot = lastSnapshot
			local item = snapshot and snapshot.belt.items[i]
			if not item or inputLocked() then
				return
			end
			-- Always open the targets: they show the previews and why an item is locked.
			centerMode = "ItemTargets"
			selectedItem = item.itemId
			rerender()
		end)
	end

	backButton.Activated:Connect(function()
		centerMode = "Menu"
		selectedItem = nil
		rerender()
	end)

	for i, row in skillRows do
		row.button.MouseEnter:Connect(function()
			local snapshot = lastSnapshot
			local option = snapshot and skillOptions(snapshot)[i]
			if snapshot and option and not option.legality.canUse then
				hoverNote = reasonOf(option.legality)
				renderSkills(snapshot)
			end
		end)
		row.button.MouseLeave:Connect(function()
			if hoverNote then
				hoverNote = nil
				rerender()
			end
		end)
	end

	-- Dock: right pane ----------------------------------------------------------------
	for _, row in foeRows do
		row.button.Activated:Connect(function()
			local snapshot = lastSnapshot
			local id = row.actorId
			if not snapshot or not id then return end
			local target = actorMap(snapshot)[id]
			if target and target.hp > 0 then
				chosenFoe = id
				toast(`Target: {shortName(snapshot, id)}`)
				renderFighters(snapshot, actorMap(snapshot))
				rerender()
			end
		end)
	end

	local function renderSide(snapshot: Snapshot, actors: { [string]: Actor })
		local partyCount, foeCount = 0, 0
		local foes: { Actor } = {}
		local party: { Actor } = {}
		for _, actor in snapshot.actors do
			if actor.team == "Player" then
				if actor.hp > 0 then
					partyCount += 1
				end
				table.insert(party, actor)
			else
				if actor.hp > 0 then
					foeCount += 1
				end
				table.insert(foes, actor)
			end
		end
		partyTabLabel.Text = `PARTY {partyCount}`
		foesTabLabel.Text = `FOES {foeCount}`
		local onParty = rightTab == "Party"
		-- Gold active tab (Pixel Lineage style in our purple/gold palette).
		partyTabFill.BackgroundColor3 = if onParty then Night.Gold else Night.Dock
		foesTabFill.BackgroundColor3 = if onParty then Night.Dock else Night.Gold
		partyTabLabel.TextColor3 = if onParty then Colors.Ink else Colors.TextDim
		foesTabLabel.TextColor3 = if onParty then Colors.TextDim else Colors.Ink
		partyBody.Visible = onParty
		foesBody.Visible = not onParty

		-- Foes: show multi-foe list when 2+ enemies share the wave, else rich single-foe view.
		local multi = #foes > 1
		singleFoeBody.Visible = not multi
		multiFoeBody.Visible = multi
		if multi then
			for i, row in foeRows do
				local enemy = foes[i]
				if enemy then
					row.box.Visible = true
					row.actorId = enemy.id
					local down = enemy.hp <= 0
					local aimed = not down and enemy.id == chosenFoe
					local prefix = if aimed then "> " else ""
					row.name.Text = prefix .. string.upper(enemy.displayName)
					row.name.TextColor3 = if down then Colors.TextDim elseif enemy.enemyTier == "Miniboss" then Night.GoldHi else Colors.Text
					row.hp.Text = if down then "DOWN" else `{enemy.hp}/{enemy.maxHp}`
					row.setHp(if enemy.maxHp > 0 then enemy.hp / enemy.maxHp else 0)
					row.box.BackgroundColor3 = if aimed then Night.GoldHi else Night.Dock
					row.fill.BackgroundColor3 = if aimed then Night.Select else Night.Dock
				else
					row.box.Visible = false
					row.actorId = nil
				end
			end
		else
			local foe = foes[1]
			if foe then
				foeName.Text = string.upper(foe.displayName)
				foeLevel.Text = if foe.enemyTier == "Boss" then "BOSS" elseif foe.enemyTier == "Miniboss" then "MINI" else ""
				foeLevel.TextColor3 = Night.GoldHi
				setFoeHp(if foe.maxHp > 0 then foe.hp / foe.maxHp else 0)
				foeHpText.Text = `{foe.hp}/{foe.maxHp}`
				local codes: { string } = {}
				for _, status in foe.statuses do
					table.insert(codes, STATUS_SHORT[status.id] or status.id)
				end
				foeStatus.Text = if #codes > 0 then table.concat(codes, " ")
					elseif snapshot.stageTag == "Night" then "NIGHT"
					else ""
			end
			nextBox.Visible = false
		end

		-- Party.
		local companion = snapshot.companion
		for i, view in partyViews do
			local actor = party[i]
			if actor then
				local name = shortName(snapshot, actor.id)
				if companion and actor.id == companion.actorId then
					name = `{name} [{TACTIC_SHORT[companion.tacticMode] or "?"}]`
				end
				view.name.Text = if actor.hp > 0 then name else `{name} DOWN`
				view.name.TextColor3 = if actor.id == snapshot.activeActorId then Colors.Active else Colors.Text
				view.hp.Text = `{actor.hp}/{actor.maxHp}`
				view.setHp(if actor.maxHp > 0 then actor.hp / actor.maxHp else 0)
			else
				view.name.Text = ""
				view.hp.Text = ""
				view.setHp(0)
			end
		end
		for mode, view in tacticButtons do
			local current = companion ~= nil and companion.tacticMode == mode
			local usable = companion ~= nil and companion.tacticLegality.canUse and not busy
			view.fill.BackgroundColor3 = if current then Colors.Active elseif usable then Colors.Button else Colors.PanelLight
			view.label.TextColor3 = if current then Colors.Ink elseif usable then Colors.Text else Colors.TextDim
		end
		local redirect = companion and companion.redirect
		local limit = CombatTypes.Phase2Limits.CompanionRedirectsPerFight
		if redirect then
			local usable = redirect.legality.canUse and not busy
			redirectLabel.Text = `SEC: REDIRECT {redirect.usesRemaining}/{limit}`
			redirectFill.BackgroundColor3 = if usable then Night.Select else Colors.Disabled
			redirectLabel.TextColor3 = if usable then Colors.Victory else Colors.TextDim
		else
			redirectLabel.Text = "SEC: REDIRECT -"
			redirectFill.BackgroundColor3 = Colors.Disabled
			redirectLabel.TextColor3 = Colors.TextDim
		end
		local _ = actors
	end

	partyTabButton.Activated:Connect(function()
		rightTab = "Party"
		rerender()
	end)
	foesTabButton.Activated:Connect(function()
		rightTab = "Foes"
		rerender()
	end)

	for mode, view in tacticButtons do
		view.button.Activated:Connect(function()
			local snapshot = lastSnapshot
			local companion = snapshot and snapshot.companion
			if busy or not companion or companion.tacticMode == mode then
				return
			end
			if not companion.tacticLegality.canUse then
				toast(reasonOf(companion.tacticLegality))
				return
			end
			callbacks.onTactic(mode)
		end)
	end

	swapButton.Activated:Connect(function()
		local snapshot = lastSnapshot
		if not snapshot or not snapshot.companion then
			toast("Need a companion to swap ranks.")
			return
		end
		partySwapped = not partySwapped
		toast(if partySwapped then "Companion moved to front rank!" else "You moved to front rank!")
		renderFighters(snapshot, actorMap(snapshot))
	end)

	redirectButton.Activated:Connect(function()
		local snapshot = lastSnapshot
		local companion = snapshot and snapshot.companion
		if busy or not companion then
			return
		end
		if not companion.redirect then
			toast("No attack to redirect right now.")
			return
		end
		centerMode = "Redirect"
		selectedItem = nil
		rerender()
	end)

	function renderDock(snapshot: Snapshot)
		local actor = activeParty(snapshot)
		-- A new fighter's turn starts back on ATTACK.
		local key = if actor then `{snapshot.battleId}:{snapshot.turn}:{actor.id}` else nil
		if key ~= menuActorKey then
			menuActorKey = key
			-- A fighter who can only skip (for example Stunned) opens on SKIP TURN.
			menu = if actor and canSkip(snapshot) then "Guard" else "Attack"
			centerMode = "Menu"
			selectedItem = nil
			hoverNote = nil
		end
		renderMenu(snapshot, actor)
		renderCenter(snapshot)
		renderSide(snapshot, actorMap(snapshot))
	end
	ov.rerenderDock = rerender

	-- QTE ------------------------------------------------------------------------------
	local function currentCheck(prompt: QtePrompt): (number?, any)
		local index = prompt.nextCheckIndex
		if index == nil then
			return nil, nil
		end
		return index, prompt.checks[index]
	end

	local function sendChoice(input: QteInput)
		local snapshot = lastSnapshot
		local prompt = snapshot and snapshot.qtePrompt
		if busy or not prompt or prompt.mode == "Manual" then
			return
		end
		local index = currentCheck(prompt)
		if index == nil then
			return
		end
		callbacks.onQteInput(prompt.id, index, input)
	end

	for i, view in qteChoiceButtons do
		view.button.Activated:Connect(function()
			sendChoice(QTE_CHOICES[i])
		end)
	end

	-- One Confirm per gesture, and at most one per ring. Presses before the
	-- current ring appears (the reset gap) are ignored here; the server scores a
	-- press during the approach but before the window as a miss.
	local lastConfirmKey: string? = nil
	local function sendConfirm()
		local snapshot = lastSnapshot
		local prompt = snapshot and snapshot.qtePrompt
		if busy or not prompt or prompt.mode ~= "Manual" then
			return
		end
		local index, check = currentCheck(prompt)
		if index == nil or check == nil then
			return
		end
		if workspace:GetServerTimeNow() < check.approachStartsAtServerTime then
			return
		end
		local key = `{prompt.id}#{index}`
		if lastConfirmKey == key then
			return
		end
		lastConfirmKey = key
		callbacks.onQteInput(prompt.id, index, "Confirm")
	end
	confirmCatcher.Activated:Connect(sendConfirm)

	local function renderQte(snapshot: Snapshot)
		local prompt = snapshot.qtePrompt
		qtePanel.Visible = prompt ~= nil
		local manual = prompt ~= nil and prompt.mode == "Manual"
		confirmCatcher.Visible = manual and prompt ~= nil and prompt.nextCheckIndex ~= nil
		if not prompt then
			return
		end
		local count = #prompt.checks
		local defense = (prompt :: any).defense
		if defense ~= nil then
			qteTitle.Text = if defense.blockOnly
				then `INCOMING (BLOCK ONLY): {string.upper(defense.label or "ATTACK")}`
				else `INCOMING: {string.upper(defense.label or "ATTACK")}`
			qteTitle.TextColor3 = Colors.Heavy
			qteModeHint.Text = if defense.blockOnly
				then "CLICK, TAP OR SPACE WHEN RINGS MEET TO BLOCK"
				else "GOLD = PERFECT DODGE  |  GREEN = BLOCK"
		else
			qteTitle.Text = if prompt.kind == "HighRiskThreeCheck" then "HIGH-RISK HEAVY  3 CHECKS" else "HEAVY STRIKE TIMING"
			qteTitle.TextColor3 = Colors.Victory
			qteModeHint.Text = if manual
				then "CLICK, TAP OR SPACE WHEN THE RINGS MEET"
				else "UNTIMED CUE: NO CLOCK, MATCH EACH CUE"
		end
		local hits = 0
		for i, box in qteChecks do
			box.outline.Visible = i <= count
			if i <= count then
				-- Manual stacks the check boxes on the left of the ring.
				if manual then
					box.outline.Position = Hud.offset(6, 21 + (i - 1) * 18)
				else
					box.outline.Position = Hud.offset((198 - (count * 40 - 2)) // 2 + (i - 1) * 40, 21)
				end
				local result = prompt.checkResults[i] or "Pending"
				local isNext = prompt.nextCheckIndex == i
				if result == "Hit" then
					hits += 1
				end
				box.fill.BackgroundColor3 = if result == "Hit" then Colors.Active
					elseif result == "Miss" then Night.Miss
					else Colors.PanelLight
				box.label.Text = if result == "Hit" then "HIT" elseif result == "Miss" then "MISS" else `{i}`
				box.label.TextColor3 = if result == "Pending" then Colors.Text else Colors.Ink
				box.outline.BackgroundColor3 = if isNext then Colors.Victory else Colors.Ink
			end
		end
		local index, check = currentCheck(prompt)
		ringArea.Visible = manual
		ringHint.Visible = manual
		ringCount.Visible = manual
		qtePromptLabel.Visible = not manual
		for _, view in qteChoiceButtons do
			view.box.Visible = not manual
		end
		if manual then
			ringCount.Text = if index then `RING {index}/{count}` else `{hits}/{count} HIT`
			return
		end
		if index and check then
			qtePromptLabel.Text = `{check.prompt}   ({hits}/{count} so far)`
		else
			qtePromptLabel.Text = `{hits}/{count}`
		end
		local usable = not busy and index ~= nil
		for i, view in qteChoiceButtons do
			local input = QTE_CHOICES[i]
			local offered = check == nil or table.find(check.choices, input) ~= nil
			view.fill.BackgroundColor3 = if usable and offered then Colors.Button else Colors.Disabled
			view.label.TextColor3 = if usable and offered then Colors.Text else Colors.TextDim
		end
	end

	-- The ring animates on the server clock (workspace:GetServerTimeNow()) so it
	-- matches the timestamps the server scores against.
	table.insert(connections, RunService.Heartbeat:Connect(function()
		if not GuiService.ReducedMotionEnabled then
			local nowBob = os.clock()
			local idx = 0
			for _, view in fighters do
				idx += 1
				if view.stand and view.stand.Visible and view.standAnimation == 0 then
					local bob = math.round(math.sin(nowBob * 2.6 + idx * 1.1) * 2)
					view.stand.Position = view.standHome + UDim2.fromOffset(0, bob)
				end
			end
		end
		local snapshot = lastSnapshot
		local prompt = snapshot and snapshot.qtePrompt
		if not prompt or prompt.mode ~= "Manual" then
			return
		end
		local index, check = currentCheck(prompt)
		if not index or not check then
			ringTarget.Visible = false
			ringApproach.Visible = false
			ringHint.Text = "..."
			return
		end
		local t = workspace:GetServerTimeNow()
		local starts: number = check.approachStartsAtServerTime
		local overlap: number = check.overlapAtServerTime
		local opens: number = check.opensAtServerTime
		local closes: number = check.closesAtServerTime
		local defense = (prompt :: any).defense
		if t < starts then
			-- Reset gap: earlier results stay on the check boxes.
			ringTarget.Visible = false
			ringApproach.Visible = false
			ringHint.Text = if defense ~= nil then "! INCOMING !" elseif index == 1 then "GET READY" else "NEXT..."
			ringHint.TextColor3 = if defense ~= nil then Colors.Heavy else Colors.TextDim
			return
		end
		ringTarget.Visible = true
		ringApproach.Visible = true
		local progress = (overlap - t) / math.max(0.001, overlap - starts)
		-- Sized on the overlay grid, so the ring closes in half-pixel steps.
		local size = math.max(RING_MIN * Hud.scale, math.round((RING_TARGET + (RING_START - RING_TARGET) * progress) * Hud.scale))
		ringApproach.Size = UDim2.fromOffset(size, size)
		-- Open from opensAt (inclusive) to closesAt (exclusive), like the server.
		local inWindow = t >= opens and t < closes
		if defense ~= nil then
			local win = if defense.dodgeWindows then defense.dodgeWindows[index] else nil
			local dOpen = if win then win.opensAtServerTime else defense.dodgeOpensAtServerTime
			local dClose = if win then win.closesAtServerTime else defense.dodgeClosesAtServerTime
			local inDodge = not defense.blockOnly and dOpen ~= nil and dClose ~= nil and t >= dOpen and t < dClose
			if inDodge then
				ringTarget.BackgroundTransparency = 0.25
				ringTarget.BackgroundColor3 = Night.GoldHi
				ringTargetStroke.Color = Night.GoldHi
				ringHint.Text = "DODGE!"
				ringHint.TextColor3 = Night.GoldHi
			elseif inWindow then
				ringTarget.BackgroundTransparency = 0.35
				ringTarget.BackgroundColor3 = Colors.Active
				ringTargetStroke.Color = Colors.Active
				ringHint.Text = "BLOCK!"
				ringHint.TextColor3 = Colors.Active
			elseif t < opens then
				ringTarget.BackgroundTransparency = 1
				ringTarget.BackgroundColor3 = Colors.Active
				ringTargetStroke.Color = Colors.Text
				ringHint.Text = "WAIT..."
				ringHint.TextColor3 = Colors.Text
			else
				ringTarget.BackgroundTransparency = 1
				ringTarget.BackgroundColor3 = Colors.Active
				ringTargetStroke.Color = Colors.Text
				ringHint.Text = "TOO LATE"
				ringHint.TextColor3 = Night.Miss
			end
		else
			ringTarget.BackgroundTransparency = if inWindow then 0.35 else 1
			ringTarget.BackgroundColor3 = Colors.Active
			ringTargetStroke.Color = if inWindow then Colors.Active else Colors.Text
			if inWindow then
				ringHint.Text = "NOW!"
				ringHint.TextColor3 = Colors.Active
			elseif t < opens then
				ringHint.Text = "WAIT..."
				ringHint.TextColor3 = Colors.Text
			else
				ringHint.Text = "TOO LATE"
				ringHint.TextColor3 = Night.Miss
			end
		end
	end))

	table.insert(connections, UserInputService.InputBegan:Connect(function(input, processed)
		local snapshot = lastSnapshot
		local prompt = snapshot and snapshot.qtePrompt
		if not prompt then
			return
		end
		local key = input.KeyCode
		if prompt.mode == "Manual" then
			-- Space is the keyboard Confirm. A focused HUD button can mark it as
			-- processed, so only a focused text box blocks it.
			if key == Enum.KeyCode.Space and UserInputService:GetFocusedTextBox() == nil then
				sendConfirm()
			end
			return
		end
		if processed then
			return
		end
		if key == Enum.KeyCode.A or key == Enum.KeyCode.Left then
			sendChoice("Left")
		elseif key == Enum.KeyCode.S or key == Enum.KeyCode.Down or key == Enum.KeyCode.Up then
			sendChoice("Center")
		elseif key == Enum.KeyCode.D or key == Enum.KeyCode.Right then
			sendChoice("Right")
		end
	end))

	-- QTE mode toggle ----------------------------------------------------------------
	qteModeButton.Activated:Connect(function()
		local snapshot = lastSnapshot
		if inputLocked() or not snapshot or snapshot.outcome ~= "InProgress" then
			return
		end
		local index = table.find(QTE_MODE_ORDER, snapshot.qteMode) or 0
		callbacks.onQteMode(QTE_MODE_ORDER[index % #QTE_MODE_ORDER + 1])
	end)

	-- Outcome ------------------------------------------------------------------------
	-- Set by an Act fight (for example "SAVING RESULTS..." and RETRY).
	local outcomeNote: { line: string?, button: string? }? = nil

	local function renderOutcome(snapshot: Snapshot)
		local outcome = snapshot.outcome
		if outcome == "Victory" then
			ov.banner.Visible = true
			ov.bannerTitle.Text = "VICTORY!"
			ov.bannerTitle.TextColor3 = Colors.Victory
			ov.bannerSub.Text = "Black Sabbath is driven off."
		elseif outcome == "Defeat" then
			ov.banner.Visible = true
			ov.bannerTitle.Text = "DEFEATED"
			ov.bannerTitle.TextColor3 = Colors.Defeat
			ov.bannerSub.Text = "The sandbox is safe to retry."
		elseif outcome == "Retreated" then
			ov.banner.Visible = true
			ov.bannerTitle.Text = "RETREATED"
			ov.bannerTitle.TextColor3 = Colors.TextDim
			ov.bannerSub.Text = ""
		else
			ov.banner.Visible = false
		end
		local note = outcomeNote
		if note then
			ov.bannerSub.Text = note.line or ""
			ov.bannerButtonBox.Visible = note.button ~= nil
			if note.button then
				ov.bannerButtonLabel.Text = note.button
			end
		else
			ov.bannerButtonBox.Visible = true
		end
	end

	retreatButton.Activated:Connect(function()
		local snapshot = lastSnapshot
		local retreat = snapshot and snapshot.retreatLegality
		local onRetreat = callbacks.onRetreat
		if inputLocked() or not snapshot or not retreat or not onRetreat or snapshot.outcome ~= "InProgress" then
			return
		end
		if not retreat.canUse then
			toast(reasonOf(retreat))
			return
		end
		if retreatArmed < os.clock() then
			retreatArmed = os.clock() + 2
			toast("Press RETREAT again to leave the fight. No clear rewards.")
			renderCorners(snapshot)
			task.delay(2.05, function()
				local latest = lastSnapshot
				if latest then
					renderCorners(latest)
				end
			end)
			return
		end
		retreatArmed = 0
		onRetreat()
	end)

	ov.bannerButton.Activated:Connect(function()
		if not busy then
			callbacks.onRestart()
		end
	end)
	logButton.Activated:Connect(function()
		ov.fullLog.Visible = true
	end)
	ov.closeLog.Activated:Connect(function()
		ov.fullLog.Visible = false
	end)

	-- Feedback from new log events ---------------------------------------------------
	-- One pop per update: the most important event wins. Distinct actor turns in
	-- one snapshot are spaced by TURN_BEAT_SECONDS so player swings and enemy
	-- counter-attacks read cleanly instead of flashing on the same frame.
	local function playEvents(snapshot: Snapshot, from: number)
		local bestText, bestColor, bestRank = "", Colors.Text, 0
		local function offer(rank: number, text: string, color: Color3)
			if rank > bestRank then
				bestText, bestColor, bestRank = text, color, rank
			end
		end
		local function schedule(delay: number, work: () -> ())
			if delay <= 0 then
				work()
			else
				task.delay(delay, work)
			end
		end
		local function animate(actorId: string?, clip: SpriteSheet.Clip, delay: number, standMove: boolean?)
			local view = if actorId then fighters[actorId] else nil
			if not view then
				return
			end
			local stand = if standMove then view.stand else nil
			if stand then
				schedule(delay, function()
					if not stand.Parent or not lastSnapshot or lastSnapshot.battleId ~= snapshot.battleId then return end
					view.standAnimation += 1
					local token = view.standAnimation
					stand.Visible = true
					stand.ZIndex = 4
					local moving = not GuiService.ReducedMotionEnabled
					local function current(): boolean
						return stand.Parent ~= nil and view.standAnimation == token
					end
					if moving then
						TweenService:Create(stand, TweenInfo.new(0.10 / speedMultiplier()), {
							Position = view.standHome + UDim2.fromOffset(view.standDirection * 30, 0),
						}):Play()
					end
					FighterSprite.play(stand, clip, function()
						if not current() then return end
						if moving then
							local ret = 0.10 / speedMultiplier()
							TweenService:Create(stand, TweenInfo.new(ret), { Position = view.standHome }):Play()
							task.wait(ret)
						end
						if not current() then return end
						stand.Position = view.standHome
						stand.ZIndex = 1
						view.standAnimation = 0
					end)
				end)
				return
			end
			local sprite = view.sprite
			schedule(delay, function()
				local avatar = view.avatar
				if avatar and view.avatarLayer and view.avatarLayer.Visible then
					view.avatarAnimation += 1
					local token = view.avatarAnimation
					local facing = view.standDirection < 0
					avatar.pose(if clip == "guard" then "Guard" elseif clip == "hit" then "Hit" else "Strike", 0, facing)
					task.delay(0.22, function()
						if view.avatarAnimation == token and sprite.Parent then avatar.pose("Idle", 0, facing) end
					end)
					return
				end
				if sprite.Parent then
					FighterSprite.play(sprite, clip)
				end
			end)
		end

		local function lunge(actorId: string?, delay: number)
			local view = if actorId then fighters[actorId] else nil
			if not view then return end
			local actor = actorMap(snapshot)[actorId :: string]
			if not actor or actor.hp <= 0 then return end
			local dx = if actor.team == "Enemy" then -14 else 14
			schedule(delay, function()
				local targetObj: Frame = if view.avatarLayer and view.avatarLayer:GetAttribute("Ready") == true then view.avatarLayer :: Frame else view.sprite
				if not targetObj.Parent then return end
				local step = 0.10 / speedMultiplier()
				local fwd = TweenService:Create(targetObj, TweenInfo.new(step, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Position = UDim2.fromOffset(dx, 0) })
				fwd.Completed:Once(function()
					if targetObj.Parent then
						TweenService:Create(targetObj, TweenInfo.new(step * 1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Position = UDim2.fromOffset(0, 0) }):Play()
					end
				end)
				fwd:Play()
			end)
		end

		local beatSeconds = TURN_BEAT_SECONDS / speedMultiplier()
		local beat = 0
		local lastActor: string? = nil
		local acted: { [string]: boolean } = {}
		local actorsById = actorMap(snapshot)
		local hasEnemyAction = false
		for i = from, #snapshot.log do
			local event = snapshot.log[i]
			if event.actorId and event.actorId ~= lastActor
				and (event.kind == "Action" or event.kind == "Damage" or event.kind == "Guard" or event.vfxKey ~= nil) then
				if lastActor ~= nil then
					beat += 1
					table.clear(acted)
				end
				lastActor = event.actorId
			end
			local baseDelay = beat * beatSeconds
			local actorInfo = if event.actorId then actorsById[event.actorId] else nil
			if actorInfo and actorInfo.team == "Enemy" and (event.kind == "Action" or event.kind == "Damage" or event.kind == "Guard") then
				hasEnemyAction = true
			end
			local moveInfo = if event.moveId then MoveCatalog.ById[event.moveId] else nil
			local actorView = if event.actorId then fighters[event.actorId] else nil
			local companionStand = actorView ~= nil and actorView.stand ~= nil and actorInfo ~= nil and COMPANION_STAND_KEYS[actorInfo.spriteKey or ""] ~= nil
			local standMove = (moveInfo ~= nil and moveInfo.presentationActor == "Stand") or companionStand
			local vfxKey = event.vfxKey
			if vfxKey then
				local source = event.actorId and fighters[event.actorId]
				local target = event.targetId and fighters[event.targetId]
				if source and target then
					schedule(baseDelay, function()
						if not effectLayer.Parent or not source.root.Parent or not target.root.Parent
							or not lastSnapshot or lastSnapshot.battleId ~= snapshot.battleId then return end
						local fromPos, toPos = source.root.Position, target.root.Position
						BattleVfx.play(vfxKey, effectLayer, Vector2.new(fromPos.X.Offset + 48, fromPos.Y.Offset + 53),
							Vector2.new(toPos.X.Offset + 48, toPos.Y.Offset + 53), event.kind == "Damage", HIT_DELAY / speedMultiplier())
					end)
				end
			end
			if event.kind == "Action" and event.actorId and event.moveId ~= "Defend" then
				acted[event.actorId] = true
				animate(event.actorId, event.clipKey or attackClip(event.moveId), baseDelay, standMove)
				lunge(event.actorId, baseDelay)
			elseif event.kind == "Guard" then
				animate(event.actorId, "guard", baseDelay)
				schedule(baseDelay, function() Audio.sfx("Guard") end)
			end
			if (event.kind :: any) == "Telegraph" then
				schedule(baseDelay, function()
					if lastSnapshot and lastSnapshot.battleId == snapshot.battleId and lastSnapshot.outcome == "InProgress" then
						ov.telegraphToken += 1
						local tok = ov.telegraphToken
						ov.telegraphBox.Visible = true
						task.delay(0.55, function()
							if ov.telegraphToken == tok then ov.telegraphBox.Visible = false end
						end)
					end
				end)
			end
			if event.kind == "Damage" and event.targetId then
				local defGrade = (event :: any).defenseGrade
				if defGrade == "Dodge" then
					offer(6, "PERFECT DODGE!", Night.GoldHi)
					schedule(baseDelay, function() Audio.sfx("Dodge") end)
				elseif defGrade == "Block" then
					offer(5, "BLOCKED!", Colors.Active)
					schedule(baseDelay, function() Audio.sfx("Guard") end)
				elseif (event :: any).critical == true then
					offer(5, "CRITICAL!", Night.GoldHi)
				end
				if defGrade == nil and snapshot.qtePrompt == nil and event.targetId == snapshot.playerActorId and event.actorId ~= snapshot.playerActorId and snapshot.outcome == "InProgress" then
					local warnDelay = math.max(0, baseDelay - 0.45 / speedMultiplier())
					schedule(warnDelay, function()
						if not defendUi.active and lastSnapshot and lastSnapshot.battleId == snapshot.battleId and lastSnapshot.outcome == "InProgress" then
							ov.telegraphToken += 1
							local tok = ov.telegraphToken
							ov.telegraphBox.Visible = true
							task.delay(0.42, function()
								if ov.telegraphToken == tok then ov.telegraphBox.Visible = false end
							end)
						end
					end)
					schedule(math.max(0, baseDelay - 0.12 / speedMultiplier()), startDefendQte)
				end
				if event.actorId and not acted[event.actorId] then
					acted[event.actorId] = true
					animate(event.actorId, event.clipKey or attackClip(event.moveId), baseDelay, standMove)
					lunge(event.actorId, baseDelay)
				end
				animate(event.targetId, "hit", baseDelay + HIT_DELAY / speedMultiplier())
				local clip = event.clipKey or attackClip(event.moveId)
				local targetView = fighters[event.targetId]
				schedule(baseDelay + HIT_DELAY / speedMultiplier(), function()
					Audio.sfx(if clip == "heavy" or clip == "finisher" then "HeavyHit" else "Hit")
					if targetView and targetView.root.Parent then
						flashHit(targetView)
					end
				end)
			elseif event.kind == "Dodged" then
				offer(6, "DODGED!", Colors.Guard)
				schedule(baseDelay, function() Audio.sfx("Dodge") end)
			elseif event.kind == "FailedQTE_0of3" then
				offer(7, "0/3 MISSED TIMING!", Night.Miss)
				schedule(baseDelay, function() Audio.sfx("QteMiss") end)
			elseif event.kind == "Interrupt" then
				offer(5, "INTERRUPTED!", Colors.Active)
			elseif event.kind == "UVCancel" then
				offer(5, "SHADOW CANCELLED!", Colors.Victory)
			elseif event.kind == "Redirect" then
				offer(4, "GUARD REDIRECT!", Colors.Guard)
			elseif event.kind == "Action" and event.qteGrade == 3 then
				offer(3, "PERFECT 3/3!", Colors.Victory)
			elseif event.kind == "Action" and event.qteGrade ~= nil then
				offer(2, `{event.qteGrade}/3 CHECKS`, Colors.Attack)
			elseif event.kind == "Assist" and event.amount then
				offer(1, "ASSIST +25%!", Colors.Active)
			end
		end
		if (beat > 0 or hasEnemyAction) and snapshot.outcome == "InProgress" then
			local lockSec = math.min(2.2 / speedMultiplier(), (beat + 0.85) * beatSeconds)
			ov.playbackLockUntil = math.max(ov.playbackLockUntil, os.clock() + lockSec)
			if ov.rerenderDock then ov.rerenderDock() end
			task.delay(lockSec + 0.02, function()
				if ov.rerenderDock then ov.rerenderDock() end
			end)
		end
		showPop(bestText, bestColor)
	end

	-- Public ---------------------------------------------------------------------------
	local self = {} :: CombatHudV2

	function self.render(_self: CombatHudV2, snapshot: Snapshot)
		local actors = actorMap(snapshot)
		local previous = lastSnapshot
		local sameBattle = previous ~= nil and previous.battleId == snapshot.battleId
		if not sameBattle then
			lastLogCount = #snapshot.log
			menuActorKey = nil
			rightTab = "Foes"
			ov.playbackLockUntil = 0
			ov.lastTurnKey = ""
			ov.telegraphBox.Visible = false
		end
		lastSnapshot = snapshot
		if snapshot.outcome ~= "InProgress" then
			ov.playbackLockUntil = 0
			cancelDefendQte()
		end

		renderStage(snapshot)
		renderCorners(snapshot)
		renderTurnQueue(snapshot, actors)
		local hasBossBar = renderBossBar(snapshot)
		renderFighters(snapshot, actors)
		renderIntent(snapshot, actors, hasBossBar)
		renderDock(snapshot)
		renderQte(snapshot)
		renderOutcome(snapshot)

		if sameBattle then
			playEvents(snapshot, lastLogCount + 1)
			if previous and previous.outcome == "InProgress" and snapshot.outcome ~= "InProgress" then
				Audio.sfx(if snapshot.outcome == "Victory" then "Victory" else "Defeat")
			end
		end
		lastLogCount = #snapshot.log

		-- Castle Boss Phase 2 transition banner (non-Castle waves are hidden).
		local waves = snapshot.waveCount
		local isCastle = snapshot.bossPhaseCount ~= nil and snapshot.bossPhaseCount > 1
		if isCastle and sameBattle and previous and waves and waves > 1 and (snapshot.waveIndex or 1) > (previous.waveIndex or 1) then
			chosenFoe = nil
			ov.waveToken += 1
			local token = ov.waveToken
			ov.waveTitle.Text = `PHASE {snapshot.bossPhase or snapshot.waveIndex}/{snapshot.bossPhaseCount}`
			local names: { string } = {}
			for _, actor in snapshot.actors do
				if actor.team == "Enemy" and actor.hp > 0 then
					table.insert(names, string.upper(actor.displayName))
				end
			end
			ov.waveSub.Text = if #names > 0 then `{names[1]} powers up!` else "Phase 2 begins!"
			ov.waveBanner.Visible = true
			task.delay(1.8, function()
				if ov.waveToken == token then
					ov.waveBanner.Visible = false
				end
			end)
		end

		-- Prominent Night banner once per battle.
		ov.nightSub.Text = if snapshot.blackSabbathStep then "Black Sabbath hunts in the shadows." else "This fight takes place at night."
		if snapshot.stageTag == "Night" and nightShownFor ~= snapshot.battleId then
			nightShownFor = snapshot.battleId
			ov.nightBanner.Visible = true
			task.delay(2.2, function()
				ov.nightBanner.Visible = false
			end)
		end

		-- Rare Enemy Stand User / Miniboss / Boss intro banner (once per battle).
		if ov.rareBannerShownFor ~= snapshot.battleId and snapshot.outcome == "InProgress" then
			local standFoe: string? = nil
			for _, actor in snapshot.actors do
				if actor.team == "Enemy" and actor.hp > 0 and (actor.standSpriteKey ~= nil or (actor :: any).rare == true or actor.enemyTier == "Miniboss" or actor.enemyTier == "Boss" or (snapshot :: any).isRareStandUser == true) then
					standFoe = string.upper(actor.displayName)
					break
				end
			end
			ov.rareBannerShownFor = snapshot.battleId
			if standFoe then
				ov.standToken += 1
				local tok = ov.standToken
				ov.standSub.Text = `{standFoe} BLOCKS YOUR PATH!`
				ov.standBanner.Position = Hud.offset(40, -30)
				ov.standBanner.Visible = true
				TweenService:Create(ov.standBanner, TweenInfo.new(0.24, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
					Position = Hud.offset(40, 34),
				}):Play()
				task.delay(2.4, function()
					if ov.standToken == tok then
						ov.standBanner.Visible = false
					end
				end)
			end
		end
	end

	function self.setBusy(_self: CombatHudV2, value: boolean)
		busy = value
		local snapshot = lastSnapshot
		if snapshot then
			renderDock(snapshot)
			renderQte(snapshot)
		end
	end

	function self.toast(_self: CombatHudV2, message: string)
		toast(message)
	end

	function self.setMock(_self: CombatHudV2, isMock: boolean)
		mockBadge.Visible = isMock
	end

	function self.setOutcomeNote(_self: CombatHudV2, line: string?, button: string?)
		outcomeNote = { line = line, button = button }
		local snapshot = lastSnapshot
		if snapshot then
			renderOutcome(snapshot)
		end
	end

	-- Chrome in and out (cutscenes) ----------------------------------------------------
	-- Each piece slides from this many overlay pixels away, in this order, like
	-- the title's slot cards (Cubic out, staggered).
	local CHROME_SLIDE_SECONDS = 0.35
	local CHROME_GAP_SECONDS = 0.2
	local chromeHome: { [GuiObject]: UDim2 } = {}
	local function chromePieces(): { { piece: GuiObject, dy: number } }
		local pieces: { { piece: GuiObject, dy: number } } = {
			{ piece = dock, dy = (DOCK_H + 4) * PixelUi.HUD_SCALE },
			{ piece = fighterHud, dy = -40 * PixelUi.HUD_SCALE },
		}
		for _, child in hud:GetChildren() do
			if child:IsA("GuiObject") and child ~= dock and child ~= fighterHud then
				table.insert(pieces, { piece = child, dy = -30 * PixelUi.HUD_SCALE })
			end
		end
		return pieces
	end
	local function home(piece: GuiObject): UDim2
		local saved = chromeHome[piece]
		if not saved then
			saved = piece.Position
			chromeHome[piece] = saved
		end
		return saved :: UDim2
	end

	function self.hideChrome(_self: CombatHudV2, animated: boolean?)
		if animated and hud.Visible then
			local info = TweenInfo.new(CHROME_SLIDE_SECONDS, Enum.EasingStyle.Cubic, Enum.EasingDirection.In)
			for _, entry in chromePieces() do
				TweenService:Create(entry.piece, info, { Position = home(entry.piece) + UDim2.fromOffset(0, entry.dy) }):Play()
			end
			task.wait(CHROME_SLIDE_SECONDS)
		end
		hud.Visible = false
	end

	function self.introduceChrome(_self: CombatHudV2)
		local pieces = chromePieces()
		for _, entry in pieces do
			entry.piece.Position = home(entry.piece) + UDim2.fromOffset(0, entry.dy)
		end
		hud.Visible = true
		local info = TweenInfo.new(CHROME_SLIDE_SECONDS, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out)
		-- Dock, then the plates, then the top corners together.
		for index, entry in pieces do
			local step = math.min(index, 3) - 1
			task.delay(step * CHROME_GAP_SECONDS, function()
				if entry.piece.Parent then
					TweenService:Create(entry.piece, info, { Position = home(entry.piece) }):Play()
				end
			end)
		end
		task.wait(2 * CHROME_GAP_SECONDS + CHROME_SLIDE_SECONDS)
	end

	-- Roblox's player list can cover the top-right combat controls.
	local playerList = Enum.CoreGuiType.PlayerList
	local playerListWasEnabled = StarterGui:GetCoreGuiEnabled(playerList)
	local playerListRestored = false
	StarterGui:SetCoreGuiEnabled(playerList, false)
	local function restorePlayerList()
		if playerListRestored then return end
		playerListRestored = true
		StarterGui:SetCoreGuiEnabled(playerList, playerListWasEnabled)
	end
	root.Destroying:Once(restorePlayerList)

	function self.destroy(_self: CombatHudV2)
		cancelDefendQte()
		restorePlayerList()
		for _, connection in connections do
			connection:Disconnect()
		end
		screenGui:ClearAllChildren()
	end

	return self
end

return CombatHudV2
