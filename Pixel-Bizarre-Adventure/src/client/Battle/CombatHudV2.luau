--!strict
-- Combat HUD v2: JoJo purple/gold comic layout on the 320 x 180 native grid
-- (world sprites/R6 rig at 1x; HUD chrome on 640 x 360 overlay at Hud.scale = 2x).
-- Pop-up Skill Drawer + Dedicated Bottom Description Box + Unified Server QTE.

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
local AssetManifest = require(ReplicatedStorage.Shared.Contracts.AssetManifest)
local AppearanceTypes = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)
local PixelUi = require(script.Parent.PixelUi)
local FighterSprite = require(script.Parent.FighterSprite)
local BattleRigAnimator = require(script.Parent.BattleRigAnimator)
local BattleGround = require(script.Parent.BattleGround)
local BattleVfx = require(script.Parent.BattleVfx)
local SpriteSheet = require(script.Parent.SpriteSheet)
local Audio = require(script.Parent.Parent.Audio.Audio)
local ClientSettings = require(script.Parent.Parent.Settings.ClientSettings)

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
	StandTier = Color3.fromHex("#b580ff"),
	HamonTier = Color3.fromHex("#ffd24d"),
	FinisherTier = Color3.fromHex("#ff7a1f"),
	LockedTier = Color3.fromHex("#8c6d82"),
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
	onRestart: () -> (),
	onRetreat: (() -> ())?,
	playerAppearance: AppearanceTypes.Appearance?,
	playerSprites: AppearanceTypes.AppearanceSprites?,
}

export type CombatHudV2 = {
	render: (self: CombatHudV2, snapshot: Snapshot) -> (),
	setBusy: (self: CombatHudV2, busy: boolean) -> (),
	toast: (self: CombatHudV2, message: string) -> (),
	setMock: (self: CombatHudV2, isMock: boolean) -> (),
	setOutcomeNote: (self: CombatHudV2, line: string?, button: string?) -> (),
	hideChrome: (self: CombatHudV2, animated: boolean?) -> (),
	introduceChrome: (self: CombatHudV2) -> (),
	destroy: (self: CombatHudV2) -> (),
}

type FighterView = {
	root: Frame,
	hudRoot: Frame,
	shadow: Frame,
	sprite: Frame,
	stand: Frame?,
	standHome: UDim2,
	standDirection: number,
	standAnimation: number,
	rigAnimator: BattleRigAnimator.View?,
	avatarLayer: Frame?,
	aura: Frame,
	standAura: Frame?,
	flash: Frame,
	marker: Frame,
	reticle: Frame?,
	plateOutline: Frame,
	minibossTag: Frame?,
	nameLabel: TextLabel,
	setHp: (number) -> (),
	hpText: TextLabel,
	setResolve: (number) -> (),
	resolveOuter: Frame,
	statusRow: Frame,
	callouts: Frame,
	tier: CombatTypes.EnemyTier?,
	silhouette: boolean?,
	baseSlotX: number,
	baseSlotY: number,
}

type Row = { box: Frame, fill: Frame, cells: { TextLabel }, button: TextButton }
type MenuEntry = "Attack" | "Skills" | "Guard" | "Belt"
type MenuView = { outline: Frame, fill: Frame, label: TextLabel, extra: TextLabel, button: TextButton }
type Tile = { box: Frame, fill: Frame, icon: ImageLabel, code: TextLabel, stock: TextLabel, button: TextButton }
type FoeRowView = { box: Frame, fill: Frame, name: TextLabel, hp: TextLabel, setHp: (number) -> (), button: TextButton, actorId: string? }
type PartyView = { name: TextLabel, hp: TextLabel, setHp: (number) -> () }
type TacticView = { fill: Frame, label: TextLabel, button: TextButton }
type CheckBox = { outline: Frame, fill: Frame, label: TextLabel }
type ChoiceButton = { box: Frame, fill: Frame, label: TextLabel, button: TextButton }

-- Arena (~68%) and Bottom Dock (~32%: 58 / 180 = 32.2%) so descriptions never clip.
local ARENA_H = 121
local GROUND_Y = 100
local DOCK_Y = 122
local DOCK_H = PixelUi.NATIVE_HEIGHT - DOCK_Y
local FEET_Y = 113
local FIGHTER_SCALE = 0.76
local PLATE_W = 54
local MINIBOSS_PLATE_W = 60
local PARTY_SLOTS: { { number } } = { { 76, 0 }, { 34, 4 }, { 0, 0 } }
local ENEMY_SLOTS: { [number]: { { number } } } = {
	[1] = { { 172, 0 } },
	[2] = { { 154, 0 }, { 206, 4 } },
	[3] = { { 142, 0 }, { 184, 4 }, { 228, 0 } },
	[4] = { { 134, 0 }, { 168, 4 }, { 202, 0 }, { 236, 4 } },
}
local FULL_LOG_LINES = 11
local BOSS_BAR_W, BOSS_BAR_H = 276, 14
local TURN_BEAT_SECONDS = 0.78
local HIT_DELAY = 0.18
local CALLOUT_Y = math.round(FighterSprite.FEET_ROW * FIGHTER_SCALE) + 1
local CALLOUT_H = 6
local CALLOUT_GAP = 2
local QTE_CHOICES: { QteInput } = { "Left", "Center", "Right" }
local RING_TARGET = 20
local RING_START = 60
local RING_MIN = 4
local MENU_W = 68
local CENTER_X = 69
local CENTER_W = 158
local RIGHT_X = 228
local RIGHT_W = 92
local SKILL_ROWS = 8
local TARGET_ROWS = 3
local MENU_ORDER: { MenuEntry } = { "Attack", "Skills", "Guard", "Belt" }

local COMPANION_STAND_KEYS: { [string]: AssetManifest.AssetKey } = {
	AvdolIdle = "MagiciansRedStandIdle",
	KakyoinIdle = "HierophantGreenStandSheet",
}

local MOVE_NAME: { [string]: string } = {
	BasicStrike = "QUICK STRIKE",
	HeavyStrike = "HEAVY STRIKE",
	HighRiskHeavy = "HIGH-RISK HEAVY",
	Defend = "GUARD",
	HamonInterrupt = "HAMON INTERRUPT",
	Finisher = "FINISHER",
}
local MOVE_BLURB: { [string]: string } = {
	BasicStrike = "Quick Stand or martial arts hit. Builds Resolve and ends your turn.",
	HeavyStrike = "1.5x heavy hit with a timing check.",
	HighRiskHeavy = "3-check high-risk attack. 3/3 timing lands devastating damage.",
	Defend = "Brace until your next turn: cut incoming damage & gain 1 Stamina.",
	HamonInterrupt = "Breaks an enemy windup and leaves them Exposed.",
	Finisher = "Spend On Fire for a massive burst. Requires 100 Resolve.",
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
	AntiRegen = "NHR",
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
	UntimedCue = "RELAXED",
	AutoGood = "AUTO",
}
local QTE_MODE_ORDER: { QteMode } = { "Manual", "UntimedCue", "AutoGood" }
local TACTICS: { TacticMode } = { "Aggressive", "Defensive", "Support" }
local TACTIC_SHORT: { [string]: string } = { Aggressive = "AGG", Defensive = "DEF", Support = "SUP" }
local UV_TOOLTIP = "Guaranteed Shadow Cancel Only. Does NOT apply Exposure."

local CombatHudV2 = {}

-- Module-scoped helpers (keeps CombatHudV2.new cleanly under 200 registers) --

local function computeTopSafeY(): number
	local ok, tl = pcall(function()
		return GuiService:GetGuiInset()
	end)
	local insetPx = if ok and typeof(tl) == "Vector2" then tl.Y else 44
	return math.clamp(math.ceil(insetPx / 3) + 2, 14, 22)
end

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

local function reasonOf(legality: Legality): string
	if legality.canUse then return "" end
	return legality.disabledReason
end

local function chip(parent: Instance, name: string, x: number, y: number, w: number, h: number, text: string, color: Color3, textColor: Color3?)
	local outline, fill = Hud.box(parent, name, x, y, w, h, color)
	local label = Hud.label(fill, "Text", 0, 0, w, h, text, textColor or Colors.Text, Enum.TextXAlignment.Center)
	label.Size = UDim2.fromScale(1, 1)
	return outline, fill, label
end

local function title(label: TextLabel): TextLabel
	label.TextSize = HUD_TITLE
	return label
end

local function makeRow(parent: Instance, name: string, y: number, widths: { number }, rowWidth: number?): Row
	local rw = rowWidth or (CENTER_W - 4)
	local box, fill = Hud.box(parent, name, 1, y, rw, 10, Night.Dock)
	box.BackgroundColor3 = Night.Dock
	local cells: { TextLabel } = {}
	local x = 2
	for i, w in widths do
		table.insert(cells, Hud.label(fill, `Cell{i}`, x, 0, w, 8, "", Colors.Text))
		x += w
	end
	local button = Hud.button(box, "Press", 0, 0, rw, 10, "")
	return { box = box, fill = fill, cells = cells, button = button }
end

local function drawPlaceholderNight(parent: Frame, night: boolean): Frame
	local sky = if night then Night.Sky else Colors.Sky
	local stage = PixelUi.frame(parent, "Stage", 0, 0, PixelUi.NATIVE_WIDTH, PixelUi.NATIVE_HEIGHT, sky)
	PixelUi.frame(stage, "SkyLow", 0, 48, PixelUi.NATIVE_WIDTH, GROUND_Y - 48, if night then Night.SkyLow else Colors.SkyLow)
	if night then
		PixelUi.frame(stage, "Moon", 274, 24, 12, 12, Night.Moon)
		PixelUi.frame(stage, "MoonBite", 278, 22, 10, 10, sky)
	end
	local skyline = {
		{ 0, 58, 30 }, { 32, 72, 22 }, { 56, 52, 26 }, { 86, 68, 20 }, { 108, 62, 34 }, { 144, 76, 18 },
		{ 164, 56, 28 }, { 194, 70, 24 }, { 220, 60, 30 }, { 252, 74, 20 }, { 274, 54, 26 }, { 302, 66, 18 },
	}
	for index, block in skyline do
		local x, top, w = block[1], block[2], block[3]
		PixelUi.frame(stage, `Building{index}`, x, top, w, GROUND_Y - top, Night.Building)
		if night and index % 2 == 1 then
			PixelUi.frame(stage, `Window{index}`, x + 4, top + 6, 2, 3, Night.Window)
		end
	end
	PixelUi.frame(stage, "FloorEdge", 0, GROUND_Y, PixelUi.NATIVE_WIDTH, 2, Night.FloorEdge)
	PixelUi.frame(stage, "Floor", 0, GROUND_Y + 2, PixelUi.NATIVE_WIDTH, ARENA_H - GROUND_Y - 2, Night.Floor)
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
	if id == nil then return "?" end
	if id == snapshot.playerActorId then return "YOU" end
	for _, actor in snapshot.actors do
		if actor.id == id then
			local raw = string.gsub(actor.displayName, "%s*%b[]", "")
			local last = string.match(raw, "(%S+)$") or raw
			local clean = string.gsub(last, "^[%W]+", "")
			return string.upper(if clean ~= "" then clean else last)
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

local function canSkip(snapshot: Snapshot): boolean
	if not snapshot.endTurnLegality.canUse then return false end
	for _, option in snapshot.primaryOptions do
		if option.legality.canUse then return false end
	end
	return true
end

local function isAoeOption(option: PrimaryOption): boolean
	local anyOpt: any = option
	if anyOpt.targeting == "AllFoes" or anyOpt.targeting == "Party" then
		return true
	end
	local move = MoveCatalog.ById[option.moveId]
	local blob = string.lower((option.label or "") .. " " .. ((move and move.description) or ""))
	for _, kw in { "all foes", "every foe", "all enemies", "volley", "splash", "party" } do
		if string.find(blob, kw, 1, true) then
			return true
		end
	end
	return false
end

local function moveTierInfo(option: PrimaryOption): (string, Color3)
	if not option.legality.canUse then
		return "LOCKED", Night.LockedTier
	end
	local move = MoveCatalog.ById[option.moveId]
	if move then
		if move.trait == "Finisher" then return "FINISHER", Night.FinisherTier end
		if move.source == "Hamon" then return "HAMON", Night.HamonTier end
		if move.presentationActor == "Stand" then return "STAND", Night.StandTier end
	end
	return "COMBAT", Colors.Active
end

local function moveDescription(option: PrimaryOption): string
	local move = MoveCatalog.ById[option.moveId]
	if move and move.description and move.description ~= "" then
		return move.description
	end
	return MOVE_BLURB[option.moveId] or option.label
end

local function slotTag(option: PrimaryOption): string
	local slot = if option.slot == "BonusPrimary" then "BONUS" else "PRI"
	return `{slot} {option.staminaCost}STA ENDS TURN`
end

local function oddsText(option: PrimaryOption): string
	local parts: { string } = {}
	local target = option.targets[1]
	if target then
		table.insert(parts, `HIT {target.hitIfExecutedPercent}%`)
		local dMin, dMax = (target :: any).damageMin, (target :: any).damageMax
		if type(dMin) == "number" and type(dMax) == "number" then
			table.insert(parts, if dMin == dMax then `DMG {dMin}` else `DMG {dMin}-{dMax}`)
		end
		if target.interruptIfExecutedPercent then table.insert(parts, `INT {target.interruptIfExecutedPercent}%`) end
	end
	if option.qte == "HighRiskThreeCheck" then table.insert(parts, "3 CHECKS")
	elseif option.qte == "Standard" then table.insert(parts, "1 CHECK") end
	return table.concat(parts, "  ")
end

local function grabWarning(snapshot: Snapshot): string
	local intent = snapshot.enemyIntents[1]
	if not intent or snapshot.outcome ~= "InProgress" then return "" end
	if intent.offensiveInterruptible or intent.uvCancelable then return "WINDUP: GUARD / INT / UV!" end
	if intent.stage == "Landing" then return `{string.upper(intent.label)} LANDS NOW!` end
	return ""
end

local function grabState(snapshot: Snapshot): (boolean, boolean)
	local step = snapshot.blackSabbathStep
	local grabStep = step == "ShadowGrabWindup" or step == "ShadowGrabLanding"
	local grabLive = false
	for _, intent in snapshot.enemyIntents do
		if intent.moveId == "ShadowGrab" then grabLive = true end
	end
	return grabStep, grabLive
end

local function buildReticleCorners(parent: Instance, w: number, h: number): Frame
	local reticle = Hud.frame(parent, "TargetReticle", 12, 18, w, h)
	reticle.ZIndex = 4
	reticle.Visible = false
	local c = Night.GoldHi
	-- Four crisp JoJo corner brackets
	local corners = {
		{ 0, 0, 7, 2 }, { 0, 0, 2, 7 },
		{ w - 7, 0, 7, 2 }, { w - 2, 0, 2, 7 },
		{ 0, h - 2, 7, 2 }, { 0, h - 7, 2, 7 },
		{ w - 7, h - 2, 7, 2 }, { w - 2, h - 7, 2, 7 },
	}
	for i, seg in corners do
		local f = Hud.frame(reticle, `C{i}`, seg[1], seg[2], seg[3], seg[4], c)
		f.ZIndex = 4
	end
	return reticle
end

-- Module-scoped UI Builders --

local function buildTopBar(hud: Frame, topY: number)
	local stageBox, stageFill, stageLabel = chip(hud, "StageTag", 4, topY, 64, 9, "NEUTRAL - T1", Night.Tag)
	local stepBox, stepFill, stepLabel = chip(hud, "SabbathStep", 4, topY + 10, 64, 8, "", Colors.Panel)
	stepBox.Visible = false

	-- Turn queue centered cleanly inside the safe area
	local turnBar, turnBarFill = Hud.box(hud, "TurnQueue", 92, topY, 136, 9, Night.Dock)
	turnBar.BackgroundColor3 = Night.Gold
	turnBar.ZIndex = 3

	-- Top-right stays clear of profiler/CoreGui edge
	local mockBadge = chip(hud, "ServerBadge", 226, topY, 26, 9, "MOCK", Colors.Mock, Colors.Ink)
	mockBadge.Visible = false
	local speedBox, speedFill, speedLabel = chip(hud, "SpeedToggle", 254, topY, 24, 9, "1X", Night.Select, Night.GoldHi)
	local speedButton = Hud.button(speedBox, "Press", 0, 0, 24, 9, "")
	local logBox, logFill = chip(hud, "LogButton", 280, topY, 32, 9, "LOG", Colors.Panel)
	local logButton = Hud.button(logBox, "Press", 0, 0, 32, 9, "")

	-- JOESTAR SECRET TECHNIQUE button (only shown when retreatLegality.canUse is true)
	local secretBox, secretFill, secretLabel = chip(hud, "JoestarSecret", 216, topY + 11, 96, 10, "JOESTAR SECRET", Night.Banner, Night.GoldHi)
	secretBox.BackgroundColor3 = Night.Gold
	secretBox.ZIndex = 4
	secretBox.Visible = false
	local secretButton = Hud.button(secretBox, "Press", 0, 0, 96, 10, "")

	return {
		topY = topY,
		stageBox = stageBox, stageFill = stageFill, stageLabel = stageLabel,
		stepBox = stepBox, stepFill = stepFill, stepLabel = stepLabel,
		turnBar = turnBar, turnBarFill = turnBarFill, turnChips = {} :: { Frame },
		mockBadge = mockBadge,
		speedBox = speedBox, speedFill = speedFill, speedLabel = speedLabel, speedButton = speedButton,
		logBox = logBox, logFill = logFill, logButton = logButton,
		secretBox = secretBox, secretFill = secretFill, secretLabel = secretLabel, secretButton = secretButton,
	}
end

local function buildBossBar(hud: Frame, topY: number)
	local bar, barFill = Hud.box(hud, "BossBar", 22, topY + 11, BOSS_BAR_W, BOSS_BAR_H, Night.Dock)
	bar.BackgroundColor3 = Night.Gold
	bar.ZIndex = 3
	bar.Visible = false
	local portrait, portraitFill = Hud.box(barFill, "Portrait", 1, 1, 12, 10, Night.Banner)
	portrait.BackgroundColor3 = Night.Gold
	local iconLabel = Hud.label(portraitFill, "Icon", 0, 0, 10, 8, "B", Night.GoldHi, Enum.TextXAlignment.Center)
	local phaseLabel = Hud.label(barFill, "Phase", 15, 0, 40, 6, "PHASE 1/2", Night.Gold)
	local nameLabel = Hud.label(barFill, "Name", 54, 0, 164, 6, "", Night.GoldHi, Enum.TextXAlignment.Center)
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
	local fadeBox, _ff, fadeLabel = chip(hud, "FadeBadge", 124, topY + 27, 72, 8, "", Night.Shadow)
	fadeBox.Visible = false
	return {
		bar = bar, iconLabel = iconLabel, phaseLabel = phaseLabel,
		nameLabel = nameLabel, hpLabel = hpLabel, setHp = setHp, phaseNotch = phaseNotch,
		fadeBox = fadeBox, fadeLabel = fadeLabel,
	}
end

local function buildDock(hud: Frame)
	local dock = Hud.frame(hud, "Dock", 0, DOCK_Y - 1, PixelUi.NATIVE_WIDTH, DOCK_H + 1, Night.DockEdge)
	local menuPanel, menuFill = Hud.box(dock, "Menu", 0, 1, MENU_W, DOCK_H, Night.Dock)
	local centerPanel, centerFill = Hud.box(dock, "Center", CENTER_X, 1, CENTER_W, DOCK_H, Night.Dock)
	local rightPanel, rightFill = Hud.box(dock, "Side", RIGHT_X, 1, RIGHT_W, DOCK_H, Night.Dock)
	menuPanel.BackgroundColor3 = Night.Gold
	centerPanel.BackgroundColor3 = Night.Gold
	rightPanel.BackgroundColor3 = Night.Gold

	-- Left Menu + QTE Mode toggle
	local actorLabel = Hud.label(menuFill, "Actor", 2, 0, 44, 9, "", Colors.Active)
	local staLabel = Hud.label(menuFill, "Stamina", 46, 0, 18, 9, "", Colors.Guard, Enum.TextXAlignment.Right)
	local menuViews: { [MenuEntry]: MenuView } = {}
	for i, entry in MENU_ORDER do
		local outline, fill = Hud.box(menuFill, entry, 1, 9 + (i - 1) * 9, MENU_W - 4, 9, Night.Dock)
		outline.BackgroundColor3 = Night.Dock
		local label = Hud.label(fill, "Text", 1, 0, 44, 7, "", Colors.Text)
		local extra = Hud.label(fill, "Extra", 44, 0, 18, 7, "", Colors.TextDim, Enum.TextXAlignment.Right)
		local button = Hud.button(outline, "Press", 0, 0, MENU_W - 4, 9, "")
		menuViews[entry] = { outline = outline, fill = fill, label = label, extra = extra, button = button }
	end
	local qteModeBox, qteModeFill, qteModeLabel = chip(menuFill, "QteMode", 1, 46, MENU_W - 4, 9, "QTE: MANUAL", Night.Select, Night.GoldHi)
	local qteModeButton = Hud.button(qteModeBox, "Press", 0, 0, MENU_W - 4, 9, "")

	-- Center: Dedicated Bottom Description Box + Belt + Target rows (Skills now use pop-up Drawer!)
	local centerTitle = title(Hud.label(centerFill, "Title", 2, 0, 88, 9, "", Colors.Victory))
	local centerTag = Hud.label(centerFill, "Tag", 90, 0, 64, 9, "", Colors.Active, Enum.TextXAlignment.Right)

	local detailBody = Hud.frame(centerFill, "Detail", 0, 9, CENTER_W - 2, DOCK_H - 11)
	local tierBadgeBox, tierBadgeFill, tierBadgeLabel = chip(detailBody, "TierBadge", 2, 0, 42, 8, "COMBAT", Night.Select, Night.GoldHi)
	local scopeBadgeBox, scopeBadgeFill, scopeBadgeLabel = chip(detailBody, "ScopeBadge", 46, 0, 38, 8, "SINGLE", Night.PanelLight, Colors.Text)
	local detailOdds = Hud.label(detailBody, "Odds", 86, 0, CENTER_W - 90, 8, "", Colors.TextDim, Enum.TextXAlignment.Right)
	local detailText = Hud.label(detailBody, "Text", 2, 9, CENTER_W - 6, 22, "", Colors.Text)
	detailText.TextWrapped = true
	detailText.TextYAlignment = Enum.TextYAlignment.Top
	detailText.TextTruncate = Enum.TextTruncate.None
	local warnBox, _wf, warnLabel = chip(detailBody, "Warning", 1, 34, 102, 10, "", Night.Banner, Colors.Heavy)
	warnBox.BackgroundColor3 = Colors.Heavy
	local useBox, useFill, useLabel = chip(detailBody, "Use", 106, 34, 48, 10, "USE >", Colors.Button)
	local useButton = Hud.button(useBox, "Press", 0, 0, 48, 10, "")

	local beltBody = Hud.frame(centerFill, "Belt", 0, 9, CENTER_W - 2, DOCK_H - 11)
	local beltTiles: { Tile } = {}
	for i = 1, 8 do
		local col, row = (i - 1) % 4, (i - 1) // 4
		local box, fill = Hud.box(beltBody, `Item{i}`, 1 + col * 39, row * 21, 38, 20, Colors.PanelLight)
		local icon = Hud.image(fill, "Icon", 1, 2, 15, 15, PixelUi.UNSET_ASSET)
		local code = Hud.label(fill, "Code", 0, 0, 36, 9, "", Colors.Text, Enum.TextXAlignment.Center)
		local stock = Hud.label(fill, "Stock", 0, 9, 36, 9, "", Colors.Stamina, Enum.TextXAlignment.Center)
		local button = Hud.button(box, "Press", 0, 0, 38, 20, "")
		beltTiles[i] = { box = box, fill = fill, icon = icon, code = code, stock = stock, button = button }
	end

	local targetBody = Hud.frame(centerFill, "Targets", 0, 9, CENTER_W - 2, DOCK_H - 11)
	local targetTip = Hud.label(targetBody, "Tip", 2, 0, CENTER_W - 6, 9, "", Colors.Victory)
	local targetRows: { Row } = {}
	for i = 1, TARGET_ROWS do
		table.insert(targetRows, makeRow(targetBody, `Target{i}`, 10 + (i - 1) * 11, { 100, 52 }))
	end
	local backBox = chip(targetBody, "Back", CENTER_W - 36, -9, 32, 9, "BACK", Colors.PanelLight)
	local backButton = Hud.button(backBox, "Press", 0, 0, 32, 9, "")

	-- Right: PARTY / FOES tabs
	local partyTabBox, partyTabFill, partyTabLabel = chip(rightFill, "PartyTab", 1, 1, 44, 9, "PARTY", Colors.PanelLight)
	local foesTabBox, foesTabFill, foesTabLabel = chip(rightFill, "FoesTab", 45, 1, 44, 9, "FOES", Colors.PanelLight)
	local partyTabButton = Hud.button(partyTabBox, "Press", 0, 0, 44, 9, "")
	local foesTabButton = Hud.button(foesTabBox, "Press", 0, 0, 44, 9, "")

	local foesBody = Hud.frame(rightFill, "Foes", 0, 11, RIGHT_W - 2, DOCK_H - 13)
	local singleFoeBody = Hud.frame(foesBody, "SingleFoe", 0, 0, RIGHT_W - 2, DOCK_H - 13)
	local foeName = Hud.label(singleFoeBody, "Name", 2, 0, 60, 8, "", Colors.Text)
	local foeLevel = Hud.label(singleFoeBody, "Level", 62, 0, 26, 8, "", Colors.TextDim, Enum.TextXAlignment.Right)
	local _, setFoeHp = Hud.bar(singleFoeBody, "Hp", 2, 8, 86, 4, Colors.Hp, Colors.HpBack)
	local foeHpText = Hud.label(singleFoeBody, "HpText", 2, 13, 86, 8, "", Colors.Text, Enum.TextXAlignment.Right)
	local foeStatus = Hud.label(singleFoeBody, "Status", 2, 13, 56, 8, "", Colors.TextDim)
	local nextBox, nextFill = Hud.box(singleFoeBody, "Next", 1, 23, 88, 20, Night.Banner)
	nextBox.BackgroundColor3 = Colors.Heavy
	local nextLine1 = Hud.label(nextFill, "Line1", 1, 0, 84, 9, "", Colors.Heavy)
	local nextLine2 = Hud.label(nextFill, "Line2", 1, 9, 84, 9, "", Colors.Text)

	local multiFoeBody = Hud.frame(foesBody, "MultiFoe", 0, 0, RIGHT_W - 2, DOCK_H - 13)
	multiFoeBody.Visible = false
	local foeRows: { FoeRowView } = {}
	for i = 1, 3 do
		local y = (i - 1) * 14
		local box, fill = Hud.box(multiFoeBody, `FoeRow{i}`, 1, y, 88, 13, Night.Dock)
		local name = Hud.label(fill, "Name", 2, 0, 56, 7, "", Colors.Text)
		local hp = Hud.label(fill, "Hp", 56, 0, 28, 7, "", Colors.TextDim, Enum.TextXAlignment.Right)
		local _bar, setHp = Hud.bar(fill, "HpBar", 2, 8, 82, 3, Colors.Hp, Colors.HpBack)
		local button = Hud.button(box, "Press", 0, 0, 88, 13, "")
		table.insert(foeRows, { box = box, fill = fill, name = name, hp = hp, setHp = setHp, button = button, actorId = nil })
	end

	local partyBody = Hud.frame(rightFill, "Party", 0, 11, RIGHT_W - 2, DOCK_H - 13)
	local partyViews: { PartyView } = {}
	for i = 1, 2 do
		local y = (i - 1) * 12
		local name = Hud.label(partyBody, `Name{i}`, 2, y, 60, 8, "", Colors.Text)
		local hp = Hud.label(partyBody, `Hp{i}`, 60, y, 28, 8, "", Colors.TextDim, Enum.TextXAlignment.Right)
		local _outer, setHp = Hud.bar(partyBody, `HpBar{i}`, 2, y + 8, 86, 3, Colors.Active, Colors.HpBack)
		table.insert(partyViews, { name = name, hp = hp, setHp = setHp })
	end
	local tacticButtons: { [TacticMode]: TacticView } = {}
	for i, mode in TACTICS do
		local box, fill, label = chip(partyBody, mode, 1 + (i - 1) * 30, 24, 29, 9, TACTIC_SHORT[mode], Colors.PanelLight)
		local button = Hud.button(box, "Press", 0, 0, 29, 9, "")
		tacticButtons[mode] = { fill = fill, label = label, button = button }
	end
	local redirectBox, redirectFill, redirectLabel = chip(partyBody, "Redirect", 1, 34, 58, 9, "REDIR -", Night.Select)
	local redirectButton = Hud.button(redirectBox, "Press", 0, 0, 58, 9, "")
	local swapBox, swapFill, swapLabel = chip(partyBody, "Swap", 60, 34, 29, 9, "SWAP", Night.Select, Night.GoldHi)
	local swapButton = Hud.button(swapBox, "Press", 0, 0, 29, 9, "")

	return {
		dock = dock, actorLabel = actorLabel, staLabel = staLabel, menuViews = menuViews,
		qteModeFill = qteModeFill, qteModeLabel = qteModeLabel, qteModeButton = qteModeButton,
		centerTitle = centerTitle, centerTag = centerTag,
		detailBody = detailBody, tierBadgeBox = tierBadgeBox, tierBadgeFill = tierBadgeFill, tierBadgeLabel = tierBadgeLabel,
		scopeBadgeBox = scopeBadgeBox, scopeBadgeFill = scopeBadgeFill, scopeBadgeLabel = scopeBadgeLabel,
		detailText = detailText, detailOdds = detailOdds,
		warnBox = warnBox, warnLabel = warnLabel, useBox = useBox, useFill = useFill, useLabel = useLabel, useButton = useButton,
		beltBody = beltBody, beltTiles = beltTiles,
		targetBody = targetBody, targetTip = targetTip, targetRows = targetRows, backButton = backButton,
		partyTabFill = partyTabFill, partyTabLabel = partyTabLabel, partyTabButton = partyTabButton,
		foesTabFill = foesTabFill, foesTabLabel = foesTabLabel, foesTabButton = foesTabButton,
		foesBody = foesBody, singleFoeBody = singleFoeBody, multiFoeBody = multiFoeBody,
		foeName = foeName, foeLevel = foeLevel, setFoeHp = setFoeHp, foeHpText = foeHpText, foeStatus = foeStatus,
		nextBox = nextBox, nextLine1 = nextLine1, nextLine2 = nextLine2, foeRows = foeRows,
		partyBody = partyBody, partyViews = partyViews, tacticButtons = tacticButtons,
		redirectFill = redirectFill, redirectLabel = redirectLabel, redirectButton = redirectButton,
		swapFill = swapFill, swapLabel = swapLabel, swapButton = swapButton,
	}
end

local function buildSkillDrawer(hud: Frame)
	-- Pop-up Skill Drawer floating above the bottom dock (y = 38..120)
	local box, fill = Hud.box(hud, "SkillDrawer", 4, 38, 222, 82, Night.Dock)
	box.BackgroundColor3 = Night.Gold
	box.ZIndex = 7
	box.Visible = false
	local hdr = title(Hud.label(fill, "Title", 3, 1, 180, 9, "SKILLS  (HOVER DETAILS  |  CLICK TO USE)", Night.GoldHi))
	local closeBox, _cf, _cl = chip(fill, "Close", 204, 1, 14, 9, "X", Night.Banner, Colors.Heavy)
	local closeBtn = Hud.button(closeBox, "Press", 0, 0, 14, 9, "")

	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = "Moves"
	scroll.Position = Hud.offset(1, 11)
	scroll.Size = Hud.offset(218, 68)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.ScrollBarThickness = 3
	scroll.Parent = fill

	local rows: { Row } = {}
	for i = 1, SKILL_ROWS do
		-- tier | name | target/cost | note
		table.insert(rows, makeRow(scroll, `Skill{i}`, (i - 1) * 11, { 34, 88, 38, 48 }, 214))
	end

	return { box = box, header = hdr, closeBtn = closeBtn, scroll = scroll, rows = rows }
end

local function makeCircle(parent: Instance, name: string, color: Color3): (Frame, UIStroke)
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

local function buildQte(hud: Frame)
	-- Unified single server-backed QTE system (no duplicate client-only bar)
	local qtePanel, qteFill = Hud.box(hud, "Qte", 60, 26, 200, 84, Colors.Panel)
	qtePanel.BackgroundColor3 = Night.Gold
	qtePanel.ZIndex = 10
	qtePanel.Visible = false
	local qteTitle = title(Hud.label(qteFill, "Title", 4, 1, 190, 9, "", Colors.Victory, Enum.TextXAlignment.Center))
	local qteModeHint = Hud.label(qteFill, "Mode", 4, 10, 190, 9, "", Colors.TextDim, Enum.TextXAlignment.Center)
	local qteChecks: { CheckBox } = {}
	for i = 1, 3 do
		local outline, fill, label = chip(qteFill, `Check{i}`, 0, 21, 38, 13, `{i}`, Colors.PanelLight)
		table.insert(qteChecks, { outline = outline, fill = fill, label = label })
	end
	local qtePromptLabel = Hud.label(qteFill, "Prompt", 4, 37, 190, 10, "", Colors.Text, Enum.TextXAlignment.Center)
	local qteChoiceButtons: { ChoiceButton } = {}
	for i, input in QTE_CHOICES do
		local box, fill, label = chip(qteFill, input, 6 + (i - 1) * 63, 58, 60, 18, string.upper(input), Colors.Button)
		local button = Hud.button(box, "Press", 0, 0, 60, 18, "")
		table.insert(qteChoiceButtons, { box = box, fill = fill, label = label, button = button })
	end

	local ringArea = Hud.frame(qteFill, "Ring", 59, 19, 80, 62)
	ringArea.ClipsDescendants = true
	local ringTarget, ringTargetStroke = makeCircle(ringArea, "Target", Colors.Text)
	ringTarget.Position = Hud.offset(40, 31)
	local ringApproach, ringApproachStroke = makeCircle(ringArea, "Approach", Colors.Victory)
	ringApproach.Position = Hud.offset(40, 31)
	ringTargetStroke.Thickness = Hud.scale
	ringApproachStroke.Thickness = 2 * Hud.scale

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

	local ringCount = Hud.label(qteFill, "RingCount", 142, 30, 54, 9, "", Colors.Text)
	local ringHint = Hud.label(qteFill, "RingHint", 142, 44, 54, 9, "", Colors.TextDim)

	-- Full-stage click/tap catcher >= 20 ZIndex above all UI/drawers during active Manual QTEs.
	local confirmCatcher = Hud.button(hud, "QteConfirm", 0, 0, PixelUi.NATIVE_WIDTH, PixelUi.NATIVE_HEIGHT, "")
	confirmCatcher.ZIndex = 25
	confirmCatcher.Visible = false

	return {
		qtePanel = qtePanel, qteTitle = qteTitle, qteModeHint = qteModeHint,
		qteChecks = qteChecks, qtePromptLabel = qtePromptLabel, qteChoiceButtons = qteChoiceButtons,
		ringArea = ringArea, ringTarget = ringTarget, ringTargetStroke = ringTargetStroke,
		ringApproach = ringApproach, ringCount = ringCount, ringHint = ringHint,
		confirmCatcher = confirmCatcher,
	}
end

local function buildOverlays(hud: Frame)
	local popupLayer = Hud.frame(hud, "PopupLayer", 0, 0, PixelUi.NATIVE_WIDTH, ARENA_H)
	popupLayer.ZIndex = 11

	local fullLog = Hud.box(hud, "FullLog", 20, 22, 280, 96, Colors.Panel)
	fullLog.ZIndex = 16
	fullLog.Visible = false
	title(Hud.label(fullLog, "Title", 6, 2, 200, 9, "COMBAT LOG  (TAP TO CLOSE)", Colors.Victory))
	local fullLogLines: { TextLabel } = {}
	for i = 1, FULL_LOG_LINES do
		table.insert(fullLogLines, Hud.label(fullLog, `Line{i}`, 6, 11 + (i - 1) * 7, 268, 7, "", Colors.Text))
	end
	local closeLog = Hud.button(fullLog, "Close", 0, 0, 280, 96, "")

	local nightBanner = Hud.box(hud, "NightBanner", 60, 42, 200, 28, Night.Tag)
	nightBanner.ZIndex = 5
	nightBanner.Visible = false
	title(Hud.label(nightBanner, "Title", 0, 2, 200, 12, "NIGHT", Night.Moon, Enum.TextXAlignment.Center))
	local nightSub = Hud.label(nightBanner, "Sub", 0, 15, 200, 10, "Black Sabbath hunts in the shadows.", Colors.Text, Enum.TextXAlignment.Center)

	local waveBanner = Hud.box(hud, "WaveBanner", 80, 42, 160, 28, Colors.Panel)
	waveBanner.ZIndex = 6
	waveBanner.Visible = false
	local waveTitle = title(Hud.label(waveBanner, "Title", 0, 2, 160, 12, "", Night.Gold, Enum.TextXAlignment.Center))
	local waveSub = Hud.label(waveBanner, "Sub", 0, 15, 160, 10, "", Colors.Text, Enum.TextXAlignment.Center)

	local secretBanner = Hud.box(hud, "NigerundayoBanner", 64, 42, 192, 26, Night.Banner)
	secretBanner.BackgroundColor3 = Night.GoldHi
	secretBanner.ZIndex = 15
	secretBanner.Visible = false
	title(Hud.label(secretBanner, "Title", 0, 2, 192, 12, "NIGERUNDAYO!!", Night.GoldHi, Enum.TextXAlignment.Center))
	Hud.label(secretBanner, "Sub", 0, 14, 192, 9, "JOESTAR SECRET TECHNIQUE!", Colors.Text, Enum.TextXAlignment.Center)

	local pop, popFill, popLabel = chip(hud, "Feedback", 80, 96, 160, 13, "", Colors.Ink)
	pop.ZIndex = 5
	pop.Visible = false

	local banner = Hud.box(hud, "OutcomeBanner", 70, 32, 180, 60, Colors.Panel)
	banner.ZIndex = 18
	banner.Visible = false
	local bannerTitle = title(Hud.label(banner, "Title", 0, 6, 180, 12, "", Colors.Victory, Enum.TextXAlignment.Center))
	local bannerSub = Hud.label(banner, "Subtitle", 6, 20, 168, 10, "", Colors.TextDim, Enum.TextXAlignment.Center)
	local bannerButtonBox, _bf, bannerButtonLabel = chip(banner, "ButtonBox", 40, 36, 100, 16, "FIGHT AGAIN", Colors.Button)
	local bannerButton = Hud.button(bannerButtonBox, "Button", 0, 0, 100, 16, "")

	local toastBox = Hud.box(hud, "Toast", 40, 30, 240, 13, Colors.PanelLight)
	toastBox.ZIndex = 19
	toastBox.Visible = false
	local toastLabel = Hud.label(toastBox, "Text", 4, 1, 232, 11, "", Colors.Text, Enum.TextXAlignment.Center)

	local standBanner = Hud.box(hud, "StandBanner", 40, 32, 240, 26, Night.Banner)
	standBanner.BackgroundColor3 = Night.Gold
	standBanner.ZIndex = 7
	standBanner.Visible = false
	local standTitle = title(Hud.label(standBanner, "Title", 0, 2, 240, 11, "ENEMY STAND USER ENCOUNTERED!", Night.GoldHi, Enum.TextXAlignment.Center))
	local standSub = Hud.label(standBanner, "Sub", 0, 14, 240, 10, "", Colors.Heavy, Enum.TextXAlignment.Center)

	local tipBox, _tf, tipLabel = chip(hud, "HoverTip", 60, 110, 200, 11, "", Night.Dock, Night.GoldHi)
	tipBox.BackgroundColor3 = Night.Gold
	tipBox.ZIndex = 15
	tipBox.Visible = false

	-- Compact Unit Inspect Modal (164 x 74)
	local inspectBox, inspectFill = Hud.box(hud, "InspectBox", 78, 28, 164, 74, Night.Dock)
	inspectBox.BackgroundColor3 = Night.Gold
	inspectBox.ZIndex = 16
	inspectBox.Visible = false
	local inspectTitle = Hud.label(inspectFill, "Title", 3, 1, 142, 9, "", Night.GoldHi)
	local inspectCloseBox = chip(inspectFill, "Close", 149, 1, 12, 9, "X", Night.Banner, Colors.Heavy)
	local inspectCloseBtn = Hud.button(inspectCloseBox, "Press", 0, 0, 12, 9, "")
	local inspectPort, inspectPortFill = Hud.box(inspectFill, "Port", 3, 12, 36, 36, Night.Select)
	inspectPort.BackgroundColor3 = Night.Gold
	inspectPortFill.ClipsDescendants = true
	local inspectStats = Hud.label(inspectFill, "Stats", 43, 12, 116, 36, "", Colors.Text)
	inspectStats.TextWrapped = true
	inspectStats.TextYAlignment = Enum.TextYAlignment.Top
	local inspectStatus = Hud.label(inspectFill, "Status", 3, 52, 156, 18, "", Colors.TextDim)
	inspectStatus.TextWrapped = true
	inspectStatus.TextYAlignment = Enum.TextYAlignment.Top

	return {
		popupLayer = popupLayer,
		fullLog = fullLog, fullLogLines = fullLogLines, closeLog = closeLog,
		nightBanner = nightBanner, nightSub = nightSub,
		waveBanner = waveBanner, waveTitle = waveTitle, waveSub = waveSub,
		secretBanner = secretBanner,
		pop = pop, popFill = popFill, popLabel = popLabel,
		banner = banner, bannerTitle = bannerTitle, bannerSub = bannerSub,
		bannerButtonBox = bannerButtonBox, bannerButtonLabel = bannerButtonLabel, bannerButton = bannerButton,
		toastBox = toastBox, toastLabel = toastLabel,
		standBanner = standBanner, standTitle = standTitle, standSub = standSub,
		tipBox = tipBox, tipLabel = tipLabel,
		inspectBox = inspectBox, inspectTitle = inspectTitle, inspectCloseBtn = inspectCloseBtn,
		inspectPortFill = inspectPortFill, inspectStats = inspectStats, inspectStatus = inspectStatus,
	}
end

function CombatHudV2.new(screenGui: ScreenGui, callbacks: Callbacks): CombatHudV2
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
	local fighterHud = Hud.frame(hud, "FighterPlates", 0, 0, PixelUi.NATIVE_WIDTH, ARENA_H)
	fighterHud.ClipsDescendants = true
	fighterHud.ZIndex = 0

	local topY = computeTopSafeY()
	local top = buildTopBar(hud, topY)
	local bossUi = buildBossBar(hud, topY)
	local dockUi = buildDock(hud)
	local drawerUi = buildSkillDrawer(hud)
	local qteUi = buildQte(hud)
	local ov = buildOverlays(hud)

	-- Runtime state (compact, well under Luau register cap)
	local fighters: { [string]: FighterView } = {}
	local lastSnapshot: Snapshot? = nil
	local lastLogCount = 0
	local busy = false
	local nightShownFor: string? = nil
	local rareBannerShownFor = ""
	local menu: MenuEntry = "Attack"
	local centerMode: "Menu" | "ItemTargets" | "Redirect" = "Menu"
	local selectedItem: CombatTypes.BeltItemId? = nil
	local hoveredMoveId: string? = nil
	local hoveredMoveAoe = false
	local rightTab: "Party" | "Foes" = "Foes"
	local menuActorKey: string? = nil
	local chosenFoe: string? = nil
	local partySwapped = false
	local retreatRunning = false
	local playbackLockUntil = 0
	local speedTier = 1
	local waveToken, popToken, toastToken = 0, 0, 0
	local rowActions: { [Row]: () -> () } = {}
	local rowAoeFlags: { [Row]: boolean } = {}
	local outcomeNote: { line: string?, button: string? }? = nil

	local function speedMultiplier(): number
		return if speedTier == 1 then 1 elseif speedTier == 2 then 2 else 4
	end

	local function toast(message: string)
		toastToken += 1
		local token = toastToken
		ov.toastLabel.Text = message
		ov.toastBox.Visible = true
		task.delay(2.5, function()
			if toastToken == token then ov.toastBox.Visible = false end
		end)
	end

	local function showPop(text: string, color: Color3)
		if text == "" then return end
		popToken += 1
		local token = popToken
		ov.popLabel.Text = text
		ov.popLabel.TextColor3 = color
		ov.popFill.BackgroundColor3 = Colors.Ink
		ov.pop.BackgroundColor3 = color
		ov.pop.Visible = true
		task.delay(1.5, function()
			if popToken == token then ov.pop.Visible = false end
		end)
	end

	local function qteActive(): boolean
		return lastSnapshot ~= nil and lastSnapshot.qtePrompt ~= nil
	end

	local function inputLocked(): boolean
		return busy or retreatRunning or qteActive() or os.clock() < playbackLockUntil
	end

	local function openInspect(actorId: string)
		local snap = lastSnapshot
		local live = snap and actorMap(snap)[actorId]
		if not snap or not live then return end
		local tierText = if live.enemyTier == "Boss" then " [BOSS]" elseif live.enemyTier == "Miniboss" then " [MINIBOSS]" else ""
		ov.inspectTitle.Text = `{string.upper(live.displayName)}{tierText}`
		ov.inspectStats.Text = `HP {live.hp}/{live.maxHp}\nATK {live.power}  SPD {live.speed}\nDODGE {live.dodgePercent}%  STA {live.stamina}/{live.maxStamina}`
		local stList: { string } = {}
		for _, st in live.statuses do
			local rem = if st.turnsRemaining then `({st.turnsRemaining}t)` else ""
			table.insert(stList, `{st.label}{rem}`)
		end
		ov.inspectStatus.Text = if #stList > 0 then `STATUS: {table.concat(stList, ", ")}`
			elseif live.isDefending then "STATUS: GUARDING"
			else "STATUS: NONE"
		ov.inspectPortFill:ClearAllChildren()
		local isMe = live.id == snap.playerActorId
		local inspectLook: any = if isMe then callbacks.playerAppearance else (live :: any).appearance
		if isMe and inspectLook and not live.silhouette then
			local anim = BattleRigAnimator.mount(ov.inspectPortFill, inspectLook)
			anim.pose("Idle", 0, false)
		else
			local inner = PixelUi.frame(ov.inspectPortFill, "S", 0, 0, FighterSprite.CANVAS, FighterSprite.CANVAS)
			local sc = Instance.new("UIScale")
			sc.Scale = (34 * Hud.scale) / FighterSprite.CANVAS
			sc.Parent = inner
			local k: any = live.spriteKey
			if (live.id == "danny" or string.lower(live.displayName) == "danny") and k == "CompanionIdle" then
				k = "DannyIdle"
			end
			FighterSprite.create(inner, k, live.team == "Enemy", nil, nil, live.silhouette)
		end
		ov.inspectBox.Visible = true
	end
	ov.inspectCloseBtn.Activated:Connect(function() ov.inspectBox.Visible = false end)

	local function pickTarget(option: PrimaryOption): string?
		for _, t in option.targets do
			if t.targetId == chosenFoe and t.legality.canUse then return t.targetId end
		end
		for _, t in option.targets do
			if t.legality.canUse then return t.targetId end
		end
		return if option.targets[1] then option.targets[1].targetId else nil
	end

	local function usePrimary(option: PrimaryOption?)
		if inputLocked() or not option then return end
		if not option.legality.canUse then
			toast(reasonOf(option.legality))
			return
		end
		drawerUi.box.Visible = false
		hoveredMoveId = nil
		hoveredMoveAoe = false
		callbacks.onPrimary(option, pickTarget(option))
	end

	local function renderStage(snapshot: Snapshot)
		local night = snapshot.stageTag == "Night"
		local key = snapshot.stageAssetKey or "BlackSabbathStage"
		local drawnKey = `{key}:{snapshot.stageTag or ""}`
		if stageNight == drawnKey then return end
		stageNight = drawnKey
		stageLayer:ClearAllChildren()
		local id = (AssetManifest :: any)[key]
		if type(id) == "string" and id ~= PixelUi.UNSET_ASSET then
			local img = PixelUi.image(stageLayer, "Stage", 0, 0, PixelUi.NATIVE_WIDTH, ARENA_H, id)
			img.ZIndex = 1
		else
			drawPlaceholderNight(stageLayer, night)
		end
		BattleGround.draw(stageLayer, key, snapshot.stageTag, GROUND_Y)
	end

	local renderFighters: (snapshot: Snapshot, actors: { [string]: Actor }) -> ()

	local function makeFighter(actor: Actor): FighterView
		local facingLeft = actor.team == "Enemy"
		local isBoss = actor.enemyTier == "Boss"
		local isMiniboss = actor.enemyTier == "Miniboss"
		local isPlayerTeam = actor.team == "Player"
		local plateW = if isMiniboss then MINIBOSS_PLATE_W else PLATE_W

		local holder = PixelUi.frame(fighterLayer, actor.id, 0, 0, 96, 96)
		local fighterScale = Instance.new("UIScale")
		fighterScale.Scale = FIGHTER_SCALE
		fighterScale.Parent = holder

		local shadow = BattleGround.shadow(holder, FighterSprite.FEET_ROW, isBoss or isMiniboss)
		local aura = PixelUi.frame(holder, "FireAura", 30, 32, 36, 56, Night.Fire)
		aura.BackgroundTransparency = 0.65
		aura.ZIndex = 0
		aura.Visible = false

		local isMainPlayer = lastSnapshot ~= nil and actor.id == lastSnapshot.playerActorId or actor.id == "player"
		local isPlayerSprite = actor.spriteKey == "PlayerIdle"
		local spriteKey: any = actor.spriteKey
		if (actor.id == "danny" or string.lower(actor.displayName) == "danny") and spriteKey == "CompanionIdle" then
			spriteKey = "DannyIdle"
		end
		local look: any = if isMainPlayer or isPlayerSprite then callbacks.playerAppearance else nil
		local layers = if isPlayerSprite then callbacks.playerSprites else nil
		local actorStandId: string? = (actor :: any).standId
		local standMeta = if actorStandId then BuildCatalog.StandsById[actorStandId] else nil
		local standKey = actor.standSpriteKey
			or (if standMeta then standMeta.sheetKey else nil)
			or (if spriteKey then COMPANION_STAND_KEYS[spriteKey] else nil)
		local stand = if standKey then FighterSprite.create(holder, standKey, facingLeft) else nil
		local standDirection = if facingLeft then -1 else 1
		local standHome = UDim2.fromOffset(-26 * standDirection, -10)
		local standAura = if stand then BattleVfx.mountAura(holder, if isPlayerTeam then Night.Gold else Night.Shadow) else nil
		if stand then
			stand.Position = standHome
			stand.ZIndex = 1
			stand.Visible = actor.hp > 0
		end

		local sprite = FighterSprite.create(holder, spriteKey, facingLeft, look, layers, actor.silhouette)
		sprite.ZIndex = 2
		-- Only Player uses R6 8-pose procedural Motor6D rig; all enemies stay 2D sprites!
		local avatarLayer: Frame? = nil
		local rigAnimator: BattleRigAnimator.View? = nil
		if isMainPlayer and look and not actor.silhouette then
			local layer = PixelUi.frame(holder, "PlayerR6", 0, 0, FighterSprite.CANVAS, FighterSprite.CANVAS)
			layer.ZIndex = 2
			layer.Visible = false
			avatarLayer = layer
			rigAnimator = BattleRigAnimator.mount(layer, look, function()
				layer:SetAttribute("Ready", true)
				layer.Visible = true
				sprite.Visible = false
			end)
			if rigAnimator then
				rigAnimator.setFacing(facingLeft)
			end
		else
			-- Slight entry hop-bounce for 2D tutorial/enemy arrivals
			FighterSprite.playHopWalk(sprite, 0.36)
		end

		local flash = PixelUi.frame(holder, "HitFlash", 32, 26, 32, 62, Color3.new(1, 1, 1))
		flash.BackgroundTransparency = 1
		flash.ZIndex = 4

		local hudHolder = Hud.frame(fighterHud, actor.id, 0, 0, 96, 96)
		-- Slim 1-line HP/Resolve pill floating cleanly right over the scaled fighter's head
		local scaledPlateW = math.round(plateW / FIGHTER_SCALE)
		local plateX = (FighterSprite.CANVAS - scaledPlateW) // 2 - 1
		local plateH = if isPlayerTeam then 14 else 11
		local plateY = math.round(24 - plateH)
		local plateOutline, plate = Hud.box(hudHolder, "Plate", 48 - plateW // 2 - 1, math.round(24 * FIGHTER_SCALE) - plateH - 2, plateW + 2, plateH, Colors.Panel)
		plateOutline.ZIndex = 3
		local inspectBtn = Hud.button(plateOutline, "Inspect", 0, 0, plateW + 2, plateH, "")
		inspectBtn.ZIndex = 5
		local actorIdRef = actor.id
		inspectBtn.Activated:Connect(function()
			openInspect(actorIdRef)
		end)

		local minibossTag: Frame? = nil
		if isMiniboss then
			local tag = chip(hudHolder, "MinibossTag", 48 - 18, math.round(24 * FIGHTER_SCALE) - plateH - 10, 36, 7, "MINI", Night.Miniboss, Night.GoldHi)
			tag.BackgroundColor3 = Night.Gold
			tag.ZIndex = 3
			minibossTag = tag
		end

		local reticle: Frame? = nil
		if not isPlayerTeam then
			reticle = buildReticleCorners(hudHolder, 48, 48)
			if reticle then
				reticle.Position = Hud.offset(24, math.round(24 * FIGHTER_SCALE))
			end
			local pick = Hud.button(hudHolder, "Pick", 20, math.round(22 * FIGHTER_SCALE), 56, 56, "")
			pick.ZIndex = 2
			pick.Activated:Connect(function()
				local snap = lastSnapshot
				if not snap then return end
				local target = actorMap(snap)[actorIdRef]
				if target and target.hp > 0 then
					chosenFoe = actorIdRef
					toast(`Target: {shortName(snap, actorIdRef)}`)
					renderFighters(snap, actorMap(snap))
				end
			end)
		end

		-- Non-overlapping 1-line Name (left) + HP (right) inside slim pill
		local nameW = plateW - 22
		local nameLabel = Hud.label(plate, "Name", 1, 0, nameW, 7, "", Colors.Text, Enum.TextXAlignment.Left)
		nameLabel.TextTruncate = Enum.TextTruncate.AtEnd
		local hpText = Hud.label(plate, "HpText", nameW, 0, 21, 7, "", Colors.Text, Enum.TextXAlignment.Right)
		local _, setHp = Hud.bar(plate, "Hp", 1, 7, plateW - 2, 3, if isMiniboss then Night.BossHp else Colors.Hp, Colors.HpBack)
		local resolveOuter, setResolve = Hud.bar(plate, "Resolve", 1, 10, plateW - 2, 2, Night.Resolve, Night.ResolveBack)
		resolveOuter.Visible = isPlayerTeam

		local statusRow = Hud.frame(hudHolder, "Statuses", 48 - plateW // 2 - 1, math.round(24 * FIGHTER_SCALE) - 2, plateW + 2, 7)
		statusRow.ZIndex = 2
		local marker = Hud.frame(hudHolder, "Marker", 48 - plateW // 2 - 5, math.round(24 * FIGHTER_SCALE) - plateH, 3, 6, Colors.Victory)
		marker.Visible = false
		marker.ZIndex = 3

		local callouts = Hud.frame(hudHolder, "Callouts", 0, CALLOUT_Y, 96, CALLOUT_H)
		callouts.ZIndex = 2
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, CALLOUT_GAP)
		layout.Parent = callouts
		local _ = scaledPlateW
		local _py = plateY
		local _px = plateX

		return {
			root = holder, hudRoot = hudHolder, shadow = shadow, sprite = sprite,
			stand = stand, standHome = standHome, standDirection = standDirection, standAnimation = 0,
			rigAnimator = rigAnimator, avatarLayer = avatarLayer,
			aura = aura, standAura = standAura, flash = flash, marker = marker, reticle = reticle,
			plateOutline = plateOutline, minibossTag = minibossTag,
			nameLabel = nameLabel, setHp = setHp, hpText = hpText,
			setResolve = setResolve, resolveOuter = resolveOuter,
			statusRow = statusRow, callouts = callouts, tier = actor.enemyTier, silhouette = actor.silhouette,
			baseSlotX = 0, baseSlotY = 0,
		}
	end

	local function renderStatuses(view: FighterView, actor: Actor)
		view.statusRow:ClearAllChildren()
		for index, status in actor.statuses do
			if index > 2 then break end
			local code = STATUS_SHORT[status.id] or string.upper(string.sub(status.id, 1, 3))
			local color = if status.id == "Exposed" then Colors.Victory
				elseif status.id == "Fade" then Night.Shadow
				elseif status.id == "Stun" then Colors.Defeat
				else Colors.PanelLight
			local outline, _fill, label = chip(view.statusRow, status.id, (index - 1) * 26, 0, 25, 7, code, color)
			outline.BackgroundColor3 = if status.isRemovable then Night.Removable else Colors.Ink
			label.TextColor3 = if status.id == "Exposed" then Colors.Ink else Colors.Text
			local press = Hud.button(outline, "Press", 0, 0, 25, 7, "")
			local turns = if status.turnsRemaining then `, {status.turnsRemaining}T left` else ""
			local desc = `{status.label}{turns}{if status.isRemovable then " [Removable]" else ""}`
			press.MouseEnter:Connect(function() ov.tipLabel.Text = string.upper(desc); ov.tipBox.Visible = true end)
			press.MouseLeave:Connect(function() ov.tipBox.Visible = false end)
			press.Activated:Connect(function() toast(desc) end)
		end
	end

	local function addCallout(view: FighterView, order: number, text: string, color: Color3, textColor: Color3?)
		local rowW = view.callouts.Size.X.Offset
		local used = 0
		for _, child in view.callouts:GetChildren() do
			if child:IsA("Frame") then used += child.Size.X.Offset + CALLOUT_GAP end
		end
		local h = CALLOUT_H * Hud.scale
		local textW = TextService:GetTextSize(text, HUD_TEXT, Enum.Font.Arcade, Vector2.new(1000, h)).X
		local w = textW + 4
		if used + w > rowW and used > 0 then return end
		w = math.min(w, rowW)
		local outline, fill = PixelUi.box(view.callouts, `Callout{order}`, 0, 0, w, h, color)
		outline.LayoutOrder = order
		local label = PixelUi.label(fill, "Text", 0, 0, w - 2, h - 2, text, textColor or Colors.Text, Enum.TextXAlignment.Center)
		label.TextSize = HUD_TEXT
	end

	function renderFighters(snapshot: Snapshot, actors: { [string]: Actor })
		for id, view in fighters do
			if not actors[id] then
				if view.rigAnimator then view.rigAnimator.destroy() end
				view.root:Destroy()
				view.hudRoot:Destroy()
				fighters[id] = nil
			end
		end

		local exposure = snapshot.exposure
		local partyIndex, enemyCount, livingFoes = 0, 0, 0
		for _, actor in snapshot.actors do
			if actor.team == "Enemy" then
				enemyCount += 1
				if actor.hp > 0 then livingFoes += 1 end
			end
		end
		local enemySlots = ENEMY_SLOTS[math.clamp(enemyCount, 1, 4)]
		local enemyIndex = 0
		if chosenFoe and (actors[chosenFoe] == nil or actors[chosenFoe].hp <= 0) then
			chosenFoe = nil
		end
		if not chosenFoe then
			for _, actor in snapshot.actors do
				if actor.team == "Enemy" and actor.hp > 0 then chosenFoe = actor.id; break end
			end
		end

		local slotX: { [string]: number } = {}
		local slotDy: { [string]: number } = {}
		for _, actor in snapshot.actors do
			if actor.team == "Player" then
				local idx = if actor.id == snapshot.playerActorId then 1 else math.max(2, partyIndex + 1)
				if partySwapped and (idx == 1 or idx == 2) then idx = if idx == 1 then 2 else 1 end
				partyIndex += 1
				local pos = PARTY_SLOTS[math.min(idx, #PARTY_SLOTS)]
				slotX[actor.id], slotDy[actor.id] = pos[1], pos[2]
			else
				enemyIndex += 1
				local pos = enemySlots[math.min(enemyIndex, #enemySlots)]
				slotX[actor.id], slotDy[actor.id] = pos[1], pos[2]
			end
		end

		local scaledFeet = math.round(FighterSprite.FEET_ROW * FIGHTER_SCALE)
		local scaledHalf = math.round((FighterSprite.CANVAS * FIGHTER_SCALE) / 2)
		for _, actor in snapshot.actors do
			local view = fighters[actor.id]
			if not view then
				view = makeFighter(actor)
				fighters[actor.id] = view
			end
			local x = slotX[actor.id]
			local dy = slotDy[actor.id] or 0
			local rootY = FEET_Y + dy - scaledFeet
			view.baseSlotX, view.baseSlotY = x, rootY
			if not retreatRunning or actor.team ~= "Player" then
				view.root.Position = UDim2.fromOffset(x, rootY)
				view.hudRoot.Position = Hud.offset(x, rootY)
			end

			local centre = x + scaledHalf
			local room = math.min(centre, PixelUi.NATIVE_WIDTH - centre) * 2
			for otherId, otherX in slotX do
				if otherId ~= actor.id then room = math.min(room, math.abs(otherX - x)) end
			end
			local rowW = math.max(20, math.min(FighterSprite.CANVAS, room) * Hud.scale - CALLOUT_GAP)
			view.callouts.Size = UDim2.fromOffset(rowW, CALLOUT_H * Hud.scale)
			view.callouts.Position = UDim2.fromOffset((FighterSprite.CANVAS * Hud.scale - rowW) // 2, CALLOUT_Y * Hud.scale)

			local down = actor.hp <= 0
			local isBoss, isMiniboss = actor.enemyTier == "Boss", actor.enemyTier == "Miniboss"
			local onFire = actor.onFireTurnsRemaining > 0
			local active = actor.id == snapshot.activeActorId
			local avatarLayer = view.avatarLayer
			local avatarReady = avatarLayer ~= nil and avatarLayer:GetAttribute("Ready") == true

			view.sprite.Visible = not avatarReady
			view.sprite.Rotation = if down then (if actor.team == "Enemy" then 90 else -90) else 0
			view.sprite.Position = if down then UDim2.fromOffset(0, 26) else UDim2.fromOffset(0, 0)
			if avatarLayer then
				avatarLayer.Visible = avatarReady
				if view.rigAnimator then
					if down then
						view.rigAnimator.setPose("KO")
					elseif snapshot.outcome == "Victory" and actor.team == "Player" then
						view.rigAnimator.setPose("Victory")
					end
				end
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

			view.aura.Visible = onFire and not down
			if view.stand then view.stand.Visible = not down end
			if view.standAura then view.standAura.Visible = not down and not actor.silhouette end
			view.marker.Visible = active and not down and snapshot.outcome == "InProgress" and not isBoss
			if view.marker.Visible then
				view.marker.BackgroundColor3 = if actor.team == "Player" then Night.GoldHi else Colors.Heavy
			end
			view.plateOutline.Visible = not isBoss
			if view.minibossTag then view.minibossTag.Visible = isMiniboss and not down end

			-- On-stage reticle: target enemy OR every enemy when hovering an AoE skill!
			local targeted = not down and actor.team == "Enemy"
				and ((hoveredMoveAoe and livingFoes > 0) or actor.id == chosenFoe)
			if view.reticle then
				view.reticle.Visible = targeted and snapshot.outcome == "InProgress"
			end

			view.nameLabel.Text = if down then `{shortName(snapshot, actor.id)} KO` else shortName(snapshot, actor.id)
			view.nameLabel.TextColor3 = if down then Colors.TextDim
				elseif isMiniboss then Night.GoldHi
				elseif actor.finisherReady then Colors.Victory
				elseif active then Colors.Active
				else Colors.Text
			view.plateOutline.BackgroundColor3 = if onFire then Night.Fire
				elseif targeted then Night.GoldHi
				elseif isMiniboss then Night.Gold
				elseif active then Colors.Active
				else Colors.Ink
			view.setHp(if actor.maxHp > 0 then actor.hp / actor.maxHp else 0)
			view.hpText.Text = `{actor.hp}/{actor.maxHp}`
			view.resolveOuter.Visible = actor.team == "Player"
			view.setResolve(math.clamp(actor.resolve / CombatTypes.Phase2Limits.MaxResolve, 0, 1))
			renderStatuses(view, actor)

			for _, child in view.callouts:GetChildren() do
				if child:IsA("Frame") then child:Destroy() end
			end
			if not down then
				if exposure and exposure.exposedFollowUpActorId == actor.id then addCallout(view, 2, "BOOSTED", Colors.Victory, Colors.Ink) end
				if exposure and exposure.targetId == actor.id then addCallout(view, 2, `EXP -{exposure.mitigationPenaltyPp}`, Colors.Victory, Colors.Ink) end
				if onFire then addCallout(view, 3, `FIRE {actor.onFireTurnsRemaining}T`, Night.Fire, Colors.Ink) end
				if actor.finisherReady then addCallout(view, 4, "FINISHER!", Colors.Victory, Colors.Ink) end
				if actor.isDefending then addCallout(view, 5, "GUARD", Colors.Guard, Colors.Ink) end
			end
		end
	end

	local function renderCorners(snapshot: Snapshot)
		local night = snapshot.stageTag == "Night"
		local tag = snapshot.stageTag or "Neutral"
		top.stageLabel.Text = `{STAGE_TEXT[tag] or string.upper(tag)} - T{snapshot.turn}`
		top.stageFill.BackgroundColor3 = if night then Night.Tag else Colors.PanelLight
		top.speedLabel.Text = `{speedMultiplier()}X`
		top.speedFill.BackgroundColor3 = if speedTier > 1 then Night.GoldHi else Night.Select
		top.speedLabel.TextColor3 = if speedTier > 1 then Colors.Ink else Night.GoldHi

		local step, waves = snapshot.blackSabbathStep, snapshot.waveCount
		local isCastle = snapshot.bossPhaseCount ~= nil and snapshot.bossPhaseCount > 1
		top.stepBox.Visible = step ~= nil or (not isCastle and waves ~= nil and waves > 1)
		if step == nil then
			top.stepLabel.Text = if not isCastle and waves and waves > 1 then `WAVE {snapshot.waveIndex or 1}/{waves}` else ""
			top.stepFill.BackgroundColor3 = Colors.Panel
		else
			local grabStep, grabLive = grabState(snapshot)
			local grabBroken = grabStep and not grabLive
			top.stepLabel.Text = if grabBroken then "GRAB BROKEN" else STEP_TEXT[step] or step
			top.stepFill.BackgroundColor3 = if grabBroken then Colors.Panel
				elseif step == "ShadowGrabWindup" then Night.Shadow
				elseif step == "ShadowGrabLanding" then Colors.Heavy
				else Colors.Panel
		end

		-- Only show JOESTAR SECRET TECHNIQUE when retreatLegality.canUse is strictly true
		local retreat = snapshot.retreatLegality
		local canJoestar = callbacks.onRetreat ~= nil and retreat ~= nil and retreat.canUse and snapshot.outcome == "InProgress"
		top.secretBox.Visible = canJoestar
		top.secretFill.BackgroundColor3 = if canJoestar and not inputLocked() then Night.Banner else Colors.Disabled

		for i, line in ov.fullLogLines do
			local event = snapshot.log[#snapshot.log - FULL_LOG_LINES + i]
			line.Text = if event then `T{event.turn} {event.message}` else ""
		end
	end

	local function renderTurnQueue(snapshot: Snapshot, actors: { [string]: Actor }, activeOverride: string?)
		for _, chipFrame in top.turnChips do chipFrame:Destroy() end
		table.clear(top.turnChips)
		local list: { CombatTypes.TurnOrderEntry } = {}
		for _, entry in snapshot.turnOrder do
			local a = actors[entry.actorId]
			if a == nil or a.hp > 0 then table.insert(list, entry) end
		end
		local activeId = activeOverride or snapshot.activeActorId
		if activeId then
			local activePos: number? = nil
			for i, entry in list do
				if entry.actorId == activeId then activePos = i; break end
			end
			if activePos and activePos > 1 then
				local rotated: { CombatTypes.TurnOrderEntry } = {}
				for i = activePos, #list do table.insert(rotated, list[i]) end
				for i = 1, activePos - 1 do table.insert(rotated, list[i]) end
				list = rotated
			end
		end
		local visibleCount = math.min(#list, 4)
		top.turnBar.Visible = visibleCount > 0 and snapshot.outcome == "InProgress"
		if not top.turnBar.Visible then return end
		local slotW = math.floor((136 - 4 - (visibleCount - 1) * 2) / visibleCount)
		local x = 1
		for index = 1, visibleCount do
			local entry = list[index]
			local actor = actors[entry.actorId]
			local isActive = entry.actorId == activeId
			local isEnemy = actor ~= nil and actor.team == "Enemy"
			local fillCol = if isActive then Night.GoldHi elseif isEnemy then Night.Banner else Night.Select
			local textCol = if isActive then Colors.Ink elseif isEnemy then Colors.Heavy else Colors.Text
			local prefix = if isActive then ">" else ""
			local outline = chip(top.turnBarFill, `Turn{index}`, x, 0, slotW, 7, prefix .. shortName(snapshot, entry.actorId), fillCol, textCol)
			outline.BackgroundColor3 = if isActive then Night.Gold else Night.Dock
			table.insert(top.turnChips, outline)
			x += slotW + 2
		end
	end

	local function renderBossAndFade(snapshot: Snapshot, actors: { [string]: Actor })
		local boss: Actor? = nil
		for _, a in snapshot.actors do
			if a.team == "Enemy" and a.enemyTier == "Boss" then boss = a; break end
		end
		if boss then
			bossUi.bar.Visible = true
			local pNum, pTotal = snapshot.bossPhase or 1, snapshot.bossPhaseCount or 2
			bossUi.phaseLabel.Text = `PHASE {pNum}/{pTotal}`
			bossUi.nameLabel.Text = string.upper(boss.displayName)
			bossUi.hpLabel.Text = `{boss.hp} / {boss.maxHp}`
			bossUi.iconLabel.Text = if boss.silhouette then "?" else "B"
			bossUi.setHp(if boss.maxHp > 0 then boss.hp / boss.maxHp else 0)
			bossUi.phaseNotch.Visible = pTotal > 1 and pNum < pTotal
		else
			bossUi.bar.Visible = false
		end
		local fade: CombatTypes.StatusView? = nil
		for _, a in actors do
			if a.team == "Enemy" then
				for _, st in a.statuses do
					if st.id == "Fade" then fade = st end
				end
			end
		end
		bossUi.fadeBox.Visible = fade ~= nil and snapshot.outcome == "InProgress"
		if fade then
			local t = if fade.turnsRemaining then ` {fade.turnsRemaining}T` else ""
			bossUi.fadeLabel.Text = `FADE +20{t}`
		end
	end

	local function showDockBody(which: Frame)
		dockUi.detailBody.Visible = which == dockUi.detailBody
		dockUi.beltBody.Visible = which == dockUi.beltBody
		dockUi.targetBody.Visible = which == dockUi.targetBody
		dockUi.centerTitle.Size = Hud.offset(if which == dockUi.targetBody then 118 else 88, 9)
	end

	local function renderCenterDescription(snapshot: Snapshot, moveId: string)
		showDockBody(dockUi.detailBody)
		local option = optionFor(snapshot, moveId)
		dockUi.centerTitle.Text = MOVE_NAME[moveId] or (option and string.upper(option.label)) or string.upper(moveId)
		if not option then
			dockUi.centerTag.Text = ""
			dockUi.tierBadgeBox.Visible, dockUi.scopeBadgeBox.Visible = false, false
			dockUi.detailText.Text = "Waiting for your turn."
			dockUi.detailOdds.Text = ""
			dockUi.warnBox.Visible, dockUi.useBox.Visible = false, false
			return
		end
		local tierName, tierColor = moveTierInfo(option)
		local isAoe = isAoeOption(option)
		dockUi.centerTitle.TextColor3 = tierColor
		dockUi.centerTag.Text = slotTag(option)
		dockUi.centerTag.TextColor3 = if option.slot == "BonusPrimary" then Colors.Victory else Colors.Active

		dockUi.tierBadgeBox.Visible, dockUi.scopeBadgeBox.Visible = true, true
		dockUi.tierBadgeBox.BackgroundColor3 = tierColor
		dockUi.tierBadgeFill.BackgroundColor3 = Night.Dock
		dockUi.tierBadgeLabel.Text = tierName
		dockUi.tierBadgeLabel.TextColor3 = tierColor
		dockUi.scopeBadgeLabel.Text = if isAoe then "ALL FOES" else "SINGLE"
		dockUi.scopeBadgeLabel.TextColor3 = if isAoe then Night.GoldHi else Colors.Text

		dockUi.detailText.Text = moveDescription(option)
		if option.legality.canUse then
			dockUi.detailOdds.Text = `{TAG_SHORT[option.scalingTag] or ""} {oddsText(option)}`
			dockUi.detailOdds.TextColor3 = Colors.TextDim
		else
			dockUi.detailOdds.Text = reasonOf(option.legality)
			dockUi.detailOdds.TextColor3 = Colors.Heavy
		end
		local warning = grabWarning(snapshot)
		dockUi.warnBox.Visible = warning ~= ""
		dockUi.warnLabel.Text = warning
		dockUi.useBox.Visible = true
		local locked = inputLocked()
		local usable = option.legality.canUse and not locked
		if drawerUi.box.Visible then
			dockUi.useLabel.Text = "CLOSE"
			dockUi.useFill.BackgroundColor3 = Night.Select
			dockUi.useLabel.TextColor3 = Night.GoldHi
		else
			dockUi.useLabel.Text = "USE >"
			dockUi.useFill.BackgroundColor3 = if usable then Colors.Button else Colors.Disabled
			dockUi.useLabel.TextColor3 = if usable then Colors.Text else Colors.TextDim
		end
	end

	local function renderSkillDrawer(snapshot: Snapshot)
		local list = skillOptions(snapshot)
		drawerUi.scroll.CanvasSize = UDim2.fromOffset(0, 22 * #list)
		local locked = inputLocked()
		for i, row in drawerUi.rows do
			local opt = list[i]
			row.box.Visible = opt ~= nil
			if opt then
				local tierName, tierCol = moveTierInfo(opt)
				local aoe = isAoeOption(opt)
				local usable = opt.legality.canUse and not locked
				row.cells[1].Text = `[{string.sub(tierName, 1, 3)}]`
				row.cells[1].TextColor3 = tierCol
				row.cells[2].Text = MOVE_NAME[opt.moveId] or string.upper(opt.label)
				row.cells[2].TextColor3 = if usable then Colors.Text else Night.LockedTier
				row.cells[3].Text = `{if aoe then "AOE" else "1T"} {opt.staminaCost}ST`
				row.cells[3].TextColor3 = if aoe then Night.GoldHi else Colors.Guard
				row.cells[4].Text = if opt.legality.canUse then "READY" else "LOCKED"
				row.cells[4].TextColor3 = if opt.legality.canUse then Colors.Active else Colors.Heavy
				row.box.BackgroundColor3 = if hoveredMoveId == opt.moveId then Night.GoldHi elseif usable then tierCol else Night.LockedTier
				row.fill.BackgroundColor3 = if hoveredMoveId == opt.moveId then Night.Select else Night.Dock
				rowAoeFlags[row] = aoe
				rowActions[row] = function()
					local current = lastSnapshot
					usePrimary(if current then optionFor(current, opt.moveId) else nil)
				end
			else
				rowActions[row] = nil :: any
				rowAoeFlags[row] = false
			end
		end
	end

	local function renderBelt(snapshot: Snapshot)
		showDockBody(dockUi.beltBody)
		local belt, limits = snapshot.belt, CombatTypes.Phase2Limits
		dockUi.centerTitle.Text, dockUi.centerTitle.TextColor3 = "BELT - SECONDARY", Colors.Victory
		dockUi.centerTag.Text = `CHG {belt.beltChargesRemaining}/{limits.PartyBeltCharges} HEAL {belt.directHealsRemaining}/{limits.DirectHealsPerFight}`
		dockUi.centerTag.TextColor3 = if belt.beltChargesRemaining > 0 then Colors.Active else Colors.Defeat
		local locked = inputLocked()
		for i, tile in dockUi.beltTiles do
			local item = belt.items[i]
			tile.box.Visible = item ~= nil
			if item then
				local usable = item.legality.canUse and not locked
				local assetId = (AssetManifest :: any)[`{item.itemId}Icon`]
				local hasIcon = type(assetId) == "string" and assetId ~= PixelUi.UNSET_ASSET
				tile.icon.Visible = hasIcon
				if hasIcon then tile.icon.Image = assetId end
				tile.code.Text = ITEM_SHORT[item.itemId] or string.upper(string.sub(item.itemId, 1, 3))
				tile.stock.Text = `x{item.stock}`
				tile.fill.BackgroundColor3 = if usable then Colors.Button elseif item.itemId == "UVFlash" and item.stock > 0 then Night.Tag else Colors.Disabled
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
		rowActions[row] = function()
			if legality.canUse then
				centerMode, selectedItem = "Menu", nil
				onUse()
			else
				toast(reasonOf(legality))
			end
		end
	end

	local function renderTargets(snapshot: Snapshot)
		showDockBody(dockUi.targetBody)
		for _, row in dockUi.targetRows do
			row.box.Visible = false
			rowActions[row] = nil :: any
		end
		if centerMode == "ItemTargets" then
			local item: BeltItemView? = nil
			for _, c in snapshot.belt.items do
				if c.itemId == selectedItem then item = c end
			end
			if not item then centerMode = "Menu"; renderBelt(snapshot); return end
			dockUi.centerTitle.Text = `{string.upper(item.label)} x{item.stock}`
			dockUi.centerTag.Text = ""
			dockUi.targetTip.Text = if item.itemId == "UVFlash" then UV_TOOLTIP
				elseif item.legality.canUse then "Pick who gets it:" else reasonOf(item.legality)
			dockUi.targetTip.TextColor3 = if item.legality.canUse or item.itemId == "UVFlash" then Colors.Victory else Colors.Heavy
			for i, p in item.targets do
				local row = dockUi.targetRows[i]
				if not row then break end
				local itemId, targetId = item.itemId, p.targetId
				local txt = if p.summary ~= "" then `{shortName(snapshot, targetId)}: {p.summary}` else shortName(snapshot, targetId)
				setTargetRow(row, txt, p.legality, function() callbacks.onBeltItem(itemId, targetId) end)
			end
		else
			local redirect = snapshot.companion and snapshot.companion.redirect
			if not redirect then centerMode = "Menu"; return end
			local limit = CombatTypes.Phase2Limits.CompanionRedirectsPerFight
			dockUi.centerTitle.Text = `REDIRECT {redirect.usesRemaining}/{limit}`
			dockUi.centerTag.Text = ""
			local intentName = "the attack"
			for _, intent in snapshot.enemyIntents do
				if intent.id == redirect.intentId then intentName = string.upper(intent.label) end
			end
			dockUi.targetTip.Text = if redirect.legality.canUse
				then `{intentName} -> {shortName(snapshot, redirect.originalTargetId)}. Who takes it?`
				else reasonOf(redirect.legality)
			dockUi.targetTip.TextColor3 = if redirect.legality.canUse then Colors.Victory else Colors.Heavy
			local intentId = redirect.intentId
			for i, target in redirect.targets do
				local row = dockUi.targetRows[i]
				if not row then break end
				local rId = target.recipientId
				local guard = if target.recipientIsDefending then "GUARDING" else "NOT GUARDING"
				setTargetRow(row, `{shortName(snapshot, rId)} ({guard})`, target.legality, function()
					callbacks.onRedirect(intentId, rId)
				end)
			end
		end
	end

	local function renderDock(snapshot: Snapshot)
		local actor = activeParty(snapshot)
		local turnKey = if actor then `{snapshot.battleId}:{snapshot.turn}:{actor.id}` else ""
		if turnKey ~= menuActorKey then
			menuActorKey = turnKey
			menu = if actor and canSkip(snapshot) then "Guard" else "Attack"
			centerMode, selectedItem = "Menu", nil
			drawerUi.box.Visible = false
			hoveredMoveId, hoveredMoveAoe = nil, false
		end

		local live = snapshot.outcome == "InProgress"
		local locked = inputLocked()
		if actor then
			dockUi.actorLabel.Text = shortName(snapshot, actor.id)
			dockUi.actorLabel.TextColor3 = Colors.Active
			dockUi.staLabel.Text = `{actor.stamina}/{actor.maxStamina}`
		elseif live then
			dockUi.actorLabel.Text = shortName(snapshot, snapshot.activeActorId)
			dockUi.actorLabel.TextColor3 = Colors.Heavy
			dockUi.staLabel.Text = ""
		else
			dockUi.actorLabel.Text, dockUi.staLabel.Text = "", ""
		end

		local skip = canSkip(snapshot)
		for _, entry in MENU_ORDER do
			local view = dockUi.menuViews[entry]
			local selected = menu == entry and actor ~= nil
			local text = string.upper(entry)
			local extra = ""
			local usable = actor ~= nil and not locked
			if entry == "Attack" then
				local opt = optionFor(snapshot, "BasicStrike")
				usable = usable and opt ~= nil and opt.legality.canUse
			elseif entry == "Skills" then
				local any = false
				for _, opt in skillOptions(snapshot) do any = any or opt.legality.canUse end
				usable = usable and #skillOptions(snapshot) > 0
				extra = if any then `{#skillOptions(snapshot)}` else "-"
			elseif entry == "Guard" then
				if skip then text = "SKIP TURN"
				else local opt = optionFor(snapshot, "Defend"); usable = usable and opt ~= nil and opt.legality.canUse end
			else
				extra = `x{snapshot.belt.beltChargesRemaining}`
			end
			view.label.Text = if selected then `>{text}` else ` {text}`
			view.extra.Text = extra
			view.fill.BackgroundColor3 = if selected then Night.Select else Night.Dock
			view.outline.BackgroundColor3 = if selected then Night.Gold else Night.Dock
			view.label.TextColor3 = if usable then Colors.Text else Colors.TextDim
			view.extra.TextColor3 = if entry == "Belt" and snapshot.belt.beltChargesRemaining <= 0 then Colors.Defeat else Colors.TextDim
		end
		dockUi.qteModeLabel.Text = `QTE: {QTE_MODE_TEXT[snapshot.qteMode] or snapshot.qteMode}`
		local canToggle = not locked and live
		dockUi.qteModeFill.BackgroundColor3 = if canToggle then Night.Select else Night.Dock
		dockUi.qteModeLabel.TextColor3 = if canToggle then Night.GoldHi else Colors.Disabled

		if not live then
			drawerUi.box.Visible = false
			showDockBody(dockUi.detailBody)
			dockUi.centerTitle.Text = if snapshot.outcome == "Victory" then "VICTORY"
				elseif snapshot.outcome == "Retreated" then "RETREATED" else "DEFEAT"
			dockUi.centerTitle.TextColor3 = Colors.Victory
			dockUi.centerTag.Text, dockUi.detailOdds.Text = "", ""
			dockUi.tierBadgeBox.Visible, dockUi.scopeBadgeBox.Visible = false, false
			dockUi.detailText.Text = "The fight is over."
			dockUi.warnBox.Visible, dockUi.useBox.Visible = false, false
		elseif centerMode ~= "Menu" then
			renderTargets(snapshot)
		elseif menu == "Attack" then
			renderCenterDescription(snapshot, "BasicStrike")
		elseif menu == "Guard" then
			if skip then
				showDockBody(dockUi.detailBody)
				dockUi.centerTitle.Text, dockUi.centerTitle.TextColor3 = "SKIP TURN", Colors.Victory
				dockUi.centerTag.Text, dockUi.detailOdds.Text = "", ""
				dockUi.tierBadgeBox.Visible, dockUi.scopeBadgeBox.Visible = false, false
				dockUi.detailText.Text = "No Primary available this turn. Skip to the next fighter."
				dockUi.warnBox.Visible, dockUi.useBox.Visible = false, true
				dockUi.useLabel.Text = "SKIP >"
				dockUi.useFill.BackgroundColor3 = if locked then Colors.Disabled else Colors.Button
				dockUi.useLabel.TextColor3 = if locked then Colors.TextDim else Colors.Text
			else
				renderCenterDescription(snapshot, "Defend")
			end
		elseif menu == "Skills" then
			renderSkillDrawer(snapshot)
			local previewId = hoveredMoveId
			if not previewId then
				local firstSkill = skillOptions(snapshot)[1]
				previewId = if firstSkill then firstSkill.moveId else "BasicStrike"
			end
			renderCenterDescription(snapshot, previewId :: string)
		else
			renderBelt(snapshot)
		end

		-- Right side (PARTY / FOES)
		local partyCount, foeCount = 0, 0
		local foes: { Actor }, party: { Actor } = {}, {}
		for _, a in snapshot.actors do
			if a.team == "Player" then
				if a.hp > 0 then partyCount += 1 end
				table.insert(party, a)
			else
				if a.hp > 0 then foeCount += 1 end
				table.insert(foes, a)
			end
		end
		dockUi.partyTabLabel.Text = `PARTY {partyCount}`
		dockUi.foesTabLabel.Text = `FOES {foeCount}`
		local onParty = rightTab == "Party"
		dockUi.partyTabFill.BackgroundColor3 = if onParty then Night.Gold else Night.Dock
		dockUi.foesTabFill.BackgroundColor3 = if onParty then Night.Dock else Night.Gold
		dockUi.partyTabLabel.TextColor3 = if onParty then Colors.Ink else Colors.TextDim
		dockUi.foesTabLabel.TextColor3 = if onParty then Colors.TextDim else Colors.Ink
		dockUi.partyBody.Visible, dockUi.foesBody.Visible = onParty, not onParty

		local multi = #foes > 1
		dockUi.singleFoeBody.Visible, dockUi.multiFoeBody.Visible = not multi, multi
		if multi then
			for i, row in dockUi.foeRows do
				local enemy = foes[i]
				if enemy then
					row.box.Visible, row.actorId = true, enemy.id
					local down = enemy.hp <= 0
					local aimed = not down and enemy.id == chosenFoe
					row.name.Text = (if aimed then "> " else "") .. string.upper(enemy.displayName)
					row.name.TextColor3 = if down then Colors.TextDim elseif enemy.enemyTier == "Miniboss" then Night.GoldHi else Colors.Text
					row.hp.Text = if down then "KO" else `{enemy.hp}/{enemy.maxHp}`
					row.setHp(if enemy.maxHp > 0 then enemy.hp / enemy.maxHp else 0)
					row.box.BackgroundColor3 = if aimed then Night.GoldHi else Night.Dock
					row.fill.BackgroundColor3 = if aimed then Night.Select else Night.Dock
				else
					row.box.Visible, row.actorId = false, nil
				end
			end
		else
			local foe = foes[1]
			if foe then
				dockUi.foeName.Text = string.upper(foe.displayName)
				dockUi.foeLevel.Text = if foe.enemyTier == "Boss" then "BOSS" elseif foe.enemyTier == "Miniboss" then "MINI" else ""
				dockUi.foeLevel.TextColor3 = Night.GoldHi
				dockUi.setFoeHp(if foe.maxHp > 0 then foe.hp / foe.maxHp else 0)
				dockUi.foeHpText.Text = `{foe.hp}/{foe.maxHp}`
				local codes: { string } = {}
				for _, st in foe.statuses do table.insert(codes, STATUS_SHORT[st.id] or st.id) end
				dockUi.foeStatus.Text = if #codes > 0 then table.concat(codes, " ") elseif snapshot.stageTag == "Night" then "NIGHT" else ""
			end
			local intent = snapshot.enemyIntents[1]
			dockUi.nextBox.Visible = intent ~= nil and live
			if intent then
				local when = if intent.landingTurn <= snapshot.turn then "NOW" else `T{intent.landingTurn}`
				dockUi.nextLine1.Text = `{string.upper(intent.label)} {when}`
				local who = if intent.targetId == intent.actorId then "SELF" else shortName(snapshot, intent.targetId)
				local pwr = math.round(intent.estimatedPower)
				dockUi.nextLine2.Text = if pwr > 0 then `>{who} PWR {pwr}` else `>{who}`
			end
		end

		local companion = snapshot.companion
		for i, view in dockUi.partyViews do
			local m = party[i]
			if m then
				local nm = shortName(snapshot, m.id)
				if companion and m.id == companion.actorId then
					nm = `{nm} [{TACTIC_SHORT[companion.tacticMode] or "?"}]`
				end
				view.name.Text = if m.hp > 0 then nm else `{nm} KO`
				view.name.TextColor3 = if m.id == snapshot.activeActorId then Colors.Active else Colors.Text
				view.hp.Text = `{m.hp}/{m.maxHp}`
				view.setHp(if m.maxHp > 0 then m.hp / m.maxHp else 0)
			else
				view.name.Text, view.hp.Text = "", ""
				view.setHp(0)
			end
		end
		for mode, view in dockUi.tacticButtons do
			local cur = companion ~= nil and companion.tacticMode == mode
			local ok = companion ~= nil and companion.tacticLegality.canUse and not locked
			view.fill.BackgroundColor3 = if cur then Colors.Active elseif ok then Colors.Button else Colors.PanelLight
			view.label.TextColor3 = if cur then Colors.Ink elseif ok then Colors.Text else Colors.TextDim
		end
		local redirect = companion and companion.redirect
		local limit = CombatTypes.Phase2Limits.CompanionRedirectsPerFight
		if redirect then
			local ok = redirect.legality.canUse and not locked
			dockUi.redirectLabel.Text = `REDIR {redirect.usesRemaining}/{limit}`
			dockUi.redirectFill.BackgroundColor3 = if ok then Night.Select else Colors.Disabled
			dockUi.redirectLabel.TextColor3 = if ok then Colors.Victory else Colors.TextDim
		else
			dockUi.redirectLabel.Text = "REDIR -"
			dockUi.redirectFill.BackgroundColor3 = Colors.Disabled
			dockUi.redirectLabel.TextColor3 = Colors.TextDim
		end
	end

	local function rerender()
		if lastSnapshot then renderDock(lastSnapshot) end
	end

	-- Wire Dock & Drawer interactions
	for _, entry in MENU_ORDER do
		local v = dockUi.menuViews[entry]
		v.button.Activated:Connect(function()
			local snap = lastSnapshot
			if inputLocked() or not snap then return end
			if entry == "Guard" and canSkip(snap) then callbacks.onEndTurn(); return end
			if entry == "Skills" then
				if menu == "Skills" and centerMode == "Menu" then
					drawerUi.box.Visible = not drawerUi.box.Visible
				else
					menu, centerMode, selectedItem = "Skills", "Menu", nil
					drawerUi.box.Visible = true
				end
				rerender()
				return
			end
			drawerUi.box.Visible = false
			hoveredMoveId, hoveredMoveAoe = nil, false
			if menu == entry and centerMode == "Menu" and (entry == "Attack" or entry == "Guard") then
				usePrimary(optionFor(snap, if entry == "Attack" then "BasicStrike" else "Defend"))
				return
			end
			menu, centerMode, selectedItem = entry, "Menu", nil
			rerender()
		end)
	end

	drawerUi.closeBtn.Activated:Connect(function()
		drawerUi.box.Visible = false
		hoveredMoveAoe = false
		if lastSnapshot then renderFighters(lastSnapshot, actorMap(lastSnapshot)) end
		rerender()
	end)

	for i, row in drawerUi.rows do
		row.button.Activated:Connect(function()
			local act = rowActions[row]
			if act and not inputLocked() then act() end
		end)
		row.button.MouseEnter:Connect(function()
			local snap = lastSnapshot
			local opt = snap and skillOptions(snap)[i]
			if snap and opt then
				hoveredMoveId = opt.moveId
				hoveredMoveAoe = rowAoeFlags[row] == true
				renderFighters(snap, actorMap(snap))
				renderSkillDrawer(snap)
				renderCenterDescription(snap, opt.moveId)
			end
		end)
		row.button.MouseLeave:Connect(function()
			if hoveredMoveAoe then
				hoveredMoveAoe = false
				if lastSnapshot then renderFighters(lastSnapshot, actorMap(lastSnapshot)) end
			end
		end)
	end

	for _, row in dockUi.targetRows do
		row.button.Activated:Connect(function()
			local act = rowActions[row]
			if act and not inputLocked() then act() end
		end)
	end

	dockUi.useButton.Activated:Connect(function()
		local snap = lastSnapshot
		if inputLocked() or not snap then return end
		if menu == "Skills" then
			drawerUi.box.Visible = not drawerUi.box.Visible
			hoveredMoveAoe = false
			renderFighters(snap, actorMap(snap))
			rerender()
			return
		end
		if menu == "Guard" and canSkip(snap) then callbacks.onEndTurn(); return end
		usePrimary(optionFor(snap, if menu == "Guard" then "Defend" else "BasicStrike"))
	end)

	for i, tile in dockUi.beltTiles do
		tile.button.Activated:Connect(function()
			local item = lastSnapshot and lastSnapshot.belt.items[i]
			if not item or inputLocked() then return end
			drawerUi.box.Visible = false
			centerMode, selectedItem = "ItemTargets", item.itemId
			rerender()
		end)
	end
	dockUi.backButton.Activated:Connect(function()
		centerMode, selectedItem = "Menu", nil
		rerender()
	end)
	for _, row in dockUi.foeRows do
		row.button.Activated:Connect(function()
			local snap, id = lastSnapshot, row.actorId
			if not snap or not id then return end
			local t = actorMap(snap)[id]
			if t and t.hp > 0 then
				chosenFoe = id
				toast(`Target: {shortName(snap, id)}`)
				renderFighters(snap, actorMap(snap))
				rerender()
			end
		end)
	end
	dockUi.partyTabButton.Activated:Connect(function() rightTab = "Party"; rerender() end)
	dockUi.foesTabButton.Activated:Connect(function() rightTab = "Foes"; rerender() end)
	for mode, view in dockUi.tacticButtons do
		view.button.Activated:Connect(function()
			local comp = lastSnapshot and lastSnapshot.companion
			if inputLocked() or not comp or comp.tacticMode == mode then return end
			if not comp.tacticLegality.canUse then toast(reasonOf(comp.tacticLegality)); return end
			callbacks.onTactic(mode)
		end)
	end
	dockUi.swapButton.Activated:Connect(function()
		if not lastSnapshot or not lastSnapshot.companion then toast("Need a companion to swap ranks."); return end
		partySwapped = not partySwapped
		toast(if partySwapped then "Companion moved to front rank!" else "You moved to front rank!")
		renderFighters(lastSnapshot, actorMap(lastSnapshot))
	end)
	dockUi.redirectButton.Activated:Connect(function()
		local comp = lastSnapshot and lastSnapshot.companion
		if inputLocked() or not comp then return end
		if not comp.redirect then toast("No attack to redirect right now."); return end
		centerMode, selectedItem = "Redirect", nil
		rerender()
	end)

	top.speedButton.Activated:Connect(function()
		speedTier = (speedTier % 3) + 1
		if lastSnapshot then renderCorners(lastSnapshot) end
		toast(`Battle Speed: {speedMultiplier()}X`)
	end)
	top.logButton.Activated:Connect(function() ov.fullLog.Visible = true end)
	ov.closeLog.Activated:Connect(function() ov.fullLog.Visible = false end)

	-- JOESTAR SECRET TECHNIQUE ("NIGERUNDAYO!!") Sprint Retreat
	top.secretButton.Activated:Connect(function()
		local snap = lastSnapshot
		local retreat = snap and snap.retreatLegality
		local onRetreat = callbacks.onRetreat
		if inputLocked() or not snap or not retreat or not retreat.canUse or not onRetreat or snap.outcome ~= "InProgress" then
			return
		end
		retreatRunning = true
		top.secretBox.Visible = false
		drawerUi.box.Visible = false
		ov.secretBanner.Visible = true
		Audio.sfx("Sprint")
		for _, a in snap.actors do
			if a.team == "Player" and a.hp > 0 then
				local v = fighters[a.id]
				if v then
					if v.rigAnimator then
						v.rigAnimator.setPose("JoestarSprint", 0.7)
					else
						FighterSprite.playHopWalk(v.sprite, 0.5)
					end
					if not GuiService.ReducedMotionEnabled then
						TweenService:Create(v.root, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
							Position = UDim2.fromOffset(-120, v.baseSlotY),
						}):Play()
						TweenService:Create(v.hudRoot, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
							Position = Hud.offset(-120, v.baseSlotY),
						}):Play()
					end
				end
			end
		end
		task.delay(0.60, function()
			ov.secretBanner.Visible = false
			retreatRunning = false
			onRetreat()
		end)
	end)

	-- Unified Server-Backed QTE System
	local function currentCheck(prompt: QtePrompt): (number?, any)
		local idx = prompt.nextCheckIndex
		if idx == nil then return nil, nil end
		return idx, prompt.checks[idx]
	end
	local function sendChoice(input: QteInput)
		local snap = lastSnapshot
		local prompt = snap and snap.qtePrompt
		if busy or not prompt or prompt.mode == "Manual" then return end
		local idx = currentCheck(prompt)
		if idx == nil then return end
		callbacks.onQteInput(prompt.id, idx, input)
	end
	for i, view in qteUi.qteChoiceButtons do
		view.button.Activated:Connect(function() sendChoice(QTE_CHOICES[i]) end)
	end
	local lastConfirmKey: string? = nil
	local function sendConfirm()
		local snap = lastSnapshot
		local prompt = snap and snap.qtePrompt
		if busy or not prompt or prompt.mode ~= "Manual" then return end
		local idx, check = currentCheck(prompt)
		if idx == nil or check == nil then return end
		if workspace:GetServerTimeNow() < check.approachStartsAtServerTime then return end
		local key = `{prompt.id}#{idx}`
		if lastConfirmKey == key then return end
		lastConfirmKey = key
		callbacks.onQteInput(prompt.id, idx, "Confirm")
	end
	qteUi.confirmCatcher.MouseButton1Down:Connect(sendConfirm)
	qteUi.confirmCatcher.Activated:Connect(sendConfirm)

	local function renderQte(snapshot: Snapshot)
		local prompt = snapshot.qtePrompt
		qteUi.qtePanel.Visible = prompt ~= nil
		local manual = prompt ~= nil and prompt.mode == "Manual"
		qteUi.confirmCatcher.Visible = manual and prompt ~= nil and prompt.nextCheckIndex ~= nil
		if not prompt then return end
		drawerUi.box.Visible = false
		local count = #prompt.checks
		local defense = (prompt :: any).defense
		if defense ~= nil then
			qteUi.qteTitle.Text = if defense.blockOnly
				then `INCOMING (BLOCK ONLY): {string.upper(defense.label or "ATTACK")}`
				else `INCOMING: {string.upper(defense.label or "ATTACK")}`
			qteUi.qteTitle.TextColor3 = Colors.Heavy
			qteUi.qteModeHint.Text = if defense.blockOnly
				then "TAP / CLICK / SPACE WHEN RINGS MEET TO BLOCK"
				else "GOLD = PERFECT DODGE  |  GREEN = BLOCK"
		else
			qteUi.qteTitle.Text = if prompt.kind == "HighRiskThreeCheck" then "HIGH-RISK HEAVY  3 CHECKS" else "HEAVY STRIKE TIMING"
			qteUi.qteTitle.TextColor3 = Colors.Victory
			qteUi.qteModeHint.Text = if manual then "CLICK, TAP OR SPACE WHEN RINGS MEET" else "RELAXED CUE: NO CLOCK, MATCH EACH CUE"
		end
		local hits = 0
		for i, box in qteUi.qteChecks do
			box.outline.Visible = i <= count
			if i <= count then
				box.outline.Position = if manual then Hud.offset(6, 21 + (i - 1) * 18)
					else Hud.offset((198 - (count * 40 - 2)) // 2 + (i - 1) * 40, 21)
				local res = prompt.checkResults[i] or "Pending"
				if res == "Hit" then hits += 1 end
				box.fill.BackgroundColor3 = if res == "Hit" then Colors.Active elseif res == "Miss" then Night.Miss else Colors.PanelLight
				box.label.Text = if res == "Hit" then "HIT" elseif res == "Miss" then "MISS" else `{i}`
				box.label.TextColor3 = if res == "Pending" then Colors.Text else Colors.Ink
				box.outline.BackgroundColor3 = if prompt.nextCheckIndex == i then Colors.Victory else Colors.Ink
			end
		end
		local idx, check = currentCheck(prompt)
		qteUi.ringArea.Visible, qteUi.ringHint.Visible, qteUi.ringCount.Visible = manual, manual, manual
		qteUi.qtePromptLabel.Visible = not manual
		for _, v in qteUi.qteChoiceButtons do v.box.Visible = not manual end
		if manual then
			qteUi.ringCount.Text = if idx then `RING {idx}/{count}` else `{hits}/{count} HIT`
			return
		end
		qteUi.qtePromptLabel.Text = if idx and check then `{check.prompt} ({hits}/{count})` else `{hits}/{count}`
		local usable = not busy and idx ~= nil
		for i, v in qteUi.qteChoiceButtons do
			local offered = check == nil or table.find(check.choices, QTE_CHOICES[i]) ~= nil
			v.fill.BackgroundColor3 = if usable and offered then Colors.Button else Colors.Disabled
			v.label.TextColor3 = if usable and offered then Colors.Text else Colors.TextDim
		end
	end

	-- Single Heartbeat driving R6 8-pose rig, 2D enemy breathing, Stand bob & QTE ring
	table.insert(connections, RunService.Heartbeat:Connect(function(dt: number)
		local nowClock = os.clock()
		local snap = lastSnapshot
		local amap = if snap then actorMap(snap) else {}
		local idx = 0
		for id, view in fighters do
			idx += 1
			local actor = amap[id]
			local hpRatio = if actor and actor.maxHp > 0 then actor.hp / actor.maxHp else 1
			local down = actor ~= nil and actor.hp <= 0
			if view.rigAnimator then
				view.rigAnimator.step(dt, hpRatio)
			elseif actor and actor.team == "Enemy" then
				FighterSprite.applyBreathing(view.sprite, nowClock, idx * 1.15, down)
			end
			if view.stand and view.stand.Visible and view.standAnimation == 0 and not GuiService.ReducedMotionEnabled then
				local bob = math.round(math.sin(nowClock * 2.6 + idx * 1.1) * 2)
				view.stand.Position = view.standHome + UDim2.fromOffset(0, bob)
			end
		end

		local prompt = snap and snap.qtePrompt
		if not prompt or prompt.mode ~= "Manual" then return end
		local index, check = currentCheck(prompt)
		if not index or not check then
			qteUi.ringTarget.Visible, qteUi.ringApproach.Visible = false, false
			qteUi.ringHint.Text = "..."
			return
		end
		local t = workspace:GetServerTimeNow()
		local starts: number, overlap: number = check.approachStartsAtServerTime, check.overlapAtServerTime
		local opens: number, closes: number = check.opensAtServerTime, check.closesAtServerTime
		local defense = (prompt :: any).defense
		if t < starts then
			qteUi.ringTarget.Visible, qteUi.ringApproach.Visible = false, false
			qteUi.ringHint.Text = if defense ~= nil then "! INCOMING !" elseif index == 1 then "GET READY" else "NEXT..."
			qteUi.ringHint.TextColor3 = if defense ~= nil then Colors.Heavy else Colors.TextDim
			return
		end
		qteUi.ringTarget.Visible, qteUi.ringApproach.Visible = true, true
		local progress = (overlap - t) / math.max(0.001, overlap - starts)
		local size = math.max(RING_MIN * Hud.scale, math.round((RING_TARGET + (RING_START - RING_TARGET) * progress) * Hud.scale))
		qteUi.ringApproach.Size = UDim2.fromOffset(size, size)
		local inWindow = t >= opens and t < closes
		if defense ~= nil then
			local win = if defense.dodgeWindows then defense.dodgeWindows[index] else nil
			local dOpen = if win then win.opensAtServerTime else defense.dodgeOpensAtServerTime
			local dClose = if win then win.closesAtServerTime else defense.dodgeClosesAtServerTime
			local inDodge = not defense.blockOnly and dOpen ~= nil and dClose ~= nil and t >= dOpen and t < dClose
			if inDodge then
				qteUi.ringTarget.BackgroundTransparency, qteUi.ringTarget.BackgroundColor3 = 0.25, Night.GoldHi
				qteUi.ringTargetStroke.Color, qteUi.ringHint.Text, qteUi.ringHint.TextColor3 = Night.GoldHi, "DODGE!", Night.GoldHi
			elseif inWindow then
				qteUi.ringTarget.BackgroundTransparency, qteUi.ringTarget.BackgroundColor3 = 0.35, Colors.Active
				qteUi.ringTargetStroke.Color, qteUi.ringHint.Text, qteUi.ringHint.TextColor3 = Colors.Active, "BLOCK!", Colors.Active
			elseif t < opens then
				qteUi.ringTarget.BackgroundTransparency, qteUi.ringTargetStroke.Color = 1, Colors.Text
				qteUi.ringHint.Text, qteUi.ringHint.TextColor3 = "WAIT...", Colors.Text
			else
				qteUi.ringTarget.BackgroundTransparency, qteUi.ringTargetStroke.Color = 1, Colors.Text
				qteUi.ringHint.Text, qteUi.ringHint.TextColor3 = "TOO LATE", Night.Miss
			end
		else
			qteUi.ringTarget.BackgroundTransparency = if inWindow then 0.35 else 1
			qteUi.ringTarget.BackgroundColor3 = Colors.Active
			qteUi.ringTargetStroke.Color = if inWindow then Colors.Active else Colors.Text
			if inWindow then
				qteUi.ringHint.Text, qteUi.ringHint.TextColor3 = "NOW!", Colors.Active
			elseif t < opens then
				qteUi.ringHint.Text, qteUi.ringHint.TextColor3 = "WAIT...", Colors.Text
			else
				qteUi.ringHint.Text, qteUi.ringHint.TextColor3 = "TOO LATE", Night.Miss
			end
		end
	end))

	-- Never drop Space/Mouse1/Touch when `processed == true` during active Manual QTE; only ignore focused text boxes!
	table.insert(connections, UserInputService.InputBegan:Connect(function(input, _processed)
		if UserInputService:GetFocusedTextBox() ~= nil then return end
		local snap = lastSnapshot
		local prompt = snap and snap.qtePrompt
		if not prompt then return end
		local key, ut = input.KeyCode, input.UserInputType
		if prompt.mode == "Manual" then
			if key == Enum.KeyCode.Space or ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
				sendConfirm()
			end
			return
		end
		if key == Enum.KeyCode.A or key == Enum.KeyCode.Left then sendChoice("Left")
		elseif key == Enum.KeyCode.S or key == Enum.KeyCode.Down or key == Enum.KeyCode.Up then sendChoice("Center")
		elseif key == Enum.KeyCode.D or key == Enum.KeyCode.Right then sendChoice("Right") end
	end))

	dockUi.qteModeButton.Activated:Connect(function()
		local snap = lastSnapshot
		if inputLocked() or not snap or snap.outcome ~= "InProgress" then return end
		local idx = table.find(QTE_MODE_ORDER, snap.qteMode) or 0
		callbacks.onQteMode(QTE_MODE_ORDER[idx % #QTE_MODE_ORDER + 1])
	end)

	local function renderOutcome(snapshot: Snapshot)
		local outcome = snapshot.outcome
		if outcome == "Victory" then
			ov.banner.Visible = true
			ov.bannerTitle.Text, ov.bannerTitle.TextColor3 = "VICTORY!", Colors.Victory
			ov.bannerSub.Text = "Black Sabbath is driven off."
		elseif outcome == "Defeat" then
			ov.banner.Visible = true
			ov.bannerTitle.Text, ov.bannerTitle.TextColor3 = "DEFEATED", Colors.Defeat
			ov.bannerSub.Text = "The sandbox is safe to retry."
		elseif outcome == "Retreated" then
			ov.banner.Visible = true
			ov.bannerTitle.Text, ov.bannerTitle.TextColor3 = "NIGERUNDAYO!", Night.GoldHi
			ov.bannerSub.Text = "Tactical Joestar escape!"
		else
			ov.banner.Visible = false
		end
		if outcomeNote then
			ov.bannerSub.Text = outcomeNote.line or ""
			ov.bannerButtonBox.Visible = outcomeNote.button ~= nil
			if outcomeNote.button then ov.bannerButtonLabel.Text = outcomeNote.button end
		else
			ov.bannerButtonBox.Visible = true
		end
	end
	ov.bannerButton.Activated:Connect(function() if not busy then callbacks.onRestart() end end)

	-- Weighty Combat Choreography Pipeline
	local function playEvents(snapshot: Snapshot, actors: { [string]: Actor }, from: number)
		local bestText, bestColor, bestRank = "", Colors.Text, 0
		local speed = speedMultiplier()
		local beatSeconds = TURN_BEAT_SECONDS / speed
		local hitDelay = HIT_DELAY / speed
		local function offer(rank: number, text: string, color: Color3)
			if rank > bestRank then bestText, bestColor, bestRank = text, color, rank end
		end
		local function schedule(delay: number, work: () -> ())
			if delay <= 0 then work() else task.delay(delay, work) end
		end
		local function animateActor(actorId: string?, clip: SpriteSheet.Clip, delay: number, standMove: boolean?)
			local view = if actorId then fighters[actorId] else nil
			if not view then return end
			local moveObj = view.stand
			if standMove and moveObj then
				schedule(delay, function()
					if not moveObj.Parent or not lastSnapshot or lastSnapshot.battleId ~= snapshot.battleId then return end
					if view.rigAnimator then
						view.rigAnimator.setPose("StandPose", 0.45 / speed)
					end
					view.standAnimation += 1
					local token = view.standAnimation
					view.stand.ZIndex = 4
					view.stand.Visible = true
					if not GuiService.ReducedMotionEnabled then
						TweenService:Create(moveObj, TweenInfo.new(0.10 / speed), {
							Position = view.standHome + UDim2.fromOffset(view.standDirection * 28, 0),
						}):Play()
					end
					FighterSprite.play(moveObj, clip, function()
						if not moveObj.Parent or view.standAnimation ~= token then return end
						if not GuiService.ReducedMotionEnabled then
							TweenService:Create(moveObj, TweenInfo.new(0.10 / speed), { Position = view.standHome }):Play()
							task.wait(0.10 / speed)
						end
						if moveObj.Parent and view.standAnimation == token then
							moveObj.Position = view.standHome
							moveObj.ZIndex = 1
							view.standAnimation = 0
						end
					end)
				end)
				return
			end
			schedule(delay, function()
				if view.rigAnimator then
					local pose: BattleRigAnimator.Pose = if clip == "guard" then "Guard"
						elseif clip == "hit" then "Flinch"
						elseif clip == "heavy" or clip == "finisher" then "Barrage"
						else "Strike"
					if pose == "Strike" or pose == "Barrage" then
						view.rigAnimator.setPose("Windup", 0.08 / speed)
						task.delay(0.08 / speed, function()
							if view.rigAnimator then view.rigAnimator.setPose(pose, 0.34 / speed) end
						end)
					else
						view.rigAnimator.setPose(pose, 0.30 / speed)
					end
					return
				end
				if view.sprite.Parent then
					FighterSprite.play(view.sprite, clip)
					if clip ~= "hit" and clip ~= "guard" then
						FighterSprite.playLungeTilt(view.sprite, view.standDirection, clip == "heavy" or clip == "finisher", speed)
					end
				end
			end)
		end

		local beat = 0
		local lastActor: string? = nil
		local acted: { [string]: boolean } = {}
		local targetBurstIdx: { [string]: number } = {}
		local hasEnemyAction = false

		for i = from, #snapshot.log do
			local event = snapshot.log[i]
			if event.actorId and event.actorId ~= lastActor
				and (event.kind == "Action" or event.kind == "Damage" or event.kind == "Guard" or event.kind == "Telegraph" or event.vfxKey ~= nil) then
				if lastActor ~= nil then
					beat += 1
					table.clear(acted)
					table.clear(targetBurstIdx)
				end
				lastActor = event.actorId
				local a = actors[event.actorId]
				if a and a.team == "Enemy" then hasEnemyAction = true end
				local beatId = event.actorId
				schedule(beat * beatSeconds, function()
					if lastSnapshot and lastSnapshot.battleId == snapshot.battleId then
						renderTurnQueue(snapshot, actorMap(snapshot), beatId)
					end
				end)
			end
			local baseDelay = beat * beatSeconds
			local moveInfo = if event.moveId then MoveCatalog.ById[event.moveId] else nil
			local standMove = moveInfo ~= nil and moveInfo.presentationActor == "Stand"

			if event.vfxKey and event.actorId and event.targetId then
				local src, dst, vk = fighters[event.actorId], fighters[event.targetId], event.vfxKey
				if src and dst then
					schedule(baseDelay, function()
						if not effectLayer.Parent or not src.root.Parent or not dst.root.Parent
							or not lastSnapshot or lastSnapshot.battleId ~= snapshot.battleId then return end
						local p1, p2 = src.root.Position, dst.root.Position
						BattleVfx.play(vk, effectLayer, Vector2.new(p1.X.Offset + 36, p1.Y.Offset + 42),
							Vector2.new(p2.X.Offset + 36, p2.Y.Offset + 42), event.kind == "Damage", hitDelay)
					end)
				end
			end

			if event.kind == "Action" and event.actorId and event.moveId ~= "Defend" then
				acted[event.actorId] = true
				animateActor(event.actorId, event.clipKey or attackClip(event.moveId), baseDelay, standMove)
			elseif event.kind == "Guard" then
				animateActor(event.actorId, "guard", baseDelay, false)
				schedule(baseDelay, function() Audio.sfx("Guard") end)
			end

			if event.kind == "Damage" and event.targetId then
				local key = (event.actorId or "?") .. ":" .. tostring(beat)
				local idx = targetBurstIdx[key] or 0
				targetBurstIdx[key] = idx + 1
				local staggerDelay = baseDelay + idx * 0.06 -- 60ms AoE stagger across enemies
				local defGrade = (event :: any).defenseGrade
				local isCrit = (event :: any).critical == true
				local clip = event.clipKey or attackClip(event.moveId)
				local isHeavyHit = isCrit or clip == "heavy" or clip == "finisher"

				if event.actorId and not acted[event.actorId] then
					acted[event.actorId] = true
					animateActor(event.actorId, clip, staggerDelay, standMove)
				end
				animateActor(event.targetId, if defGrade == "Block" then "guard" else "hit", staggerDelay + hitDelay, false)

				local tView = fighters[event.targetId]
				local dmgAmount = event.amount or 0
				schedule(staggerDelay + hitDelay, function()
					if not lastSnapshot or lastSnapshot.battleId ~= snapshot.battleId then return end
					if defGrade == "Dodge" then
						Audio.sfx("Dodge")
					elseif defGrade == "Block" then
						Audio.sfx("Guard")
					elseif isCrit then
						Audio.sfx("Crit")
					elseif isHeavyHit then
						Audio.sfx("HeavyHit")
					else
						Audio.sfx("Hit")
					end

					if defGrade ~= "Dodge" then
						BattleVfx.hitstop(if isHeavyHit then 4 else 3)
						BattleVfx.screenShake(root, if isHeavyHit then 4 else 2, 0.14)
					end
					if tView and tView.root.Parent then
						if defGrade ~= "Dodge" then
							tView.flash.BackgroundTransparency = 0.25
							task.delay(0.11, function()
								if tView.flash.Parent then tView.flash.BackgroundTransparency = 1 end
							end)
						end
						local px = (tView.baseSlotX + 36) * Hud.scale
						local py = (tView.baseSlotY + 18) * Hud.scale
						if defGrade == "Dodge" then
							BattleVfx.floatingText(ov.popupLayer, Vector2.new(px, py), "DODGED!", "Dodge")
						elseif defGrade == "Block" then
							BattleVfx.floatingText(ov.popupLayer, Vector2.new(px, py), `GUARDED -{dmgAmount}`, "Guarded")
						elseif isCrit then
							BattleVfx.floatingText(ov.popupLayer, Vector2.new(px, py), `CRIT! -{dmgAmount}`, "Crit")
						else
							BattleVfx.floatingText(ov.popupLayer, Vector2.new(px, py), `-{dmgAmount}`, "Damage")
						end
					end
				end)
				if isCrit then offer(5, "CRITICAL!", Night.GoldHi)
				elseif defGrade == "Block" then offer(4, "GUARDED!", Colors.Guard) end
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
				offer(5, "PERFECT 3/3!", Colors.Victory)
				schedule(baseDelay, function() Audio.sfx("Perfect") end)
			elseif event.kind == "Action" and event.qteGrade ~= nil then
				offer(2, `{event.qteGrade}/3 CHECKS`, Colors.Attack)
			elseif event.kind == "Assist" and event.amount then
				offer(1, "ASSIST +25%!", Colors.Active)
			end
		end

		if (beat > 0 or hasEnemyAction) and snapshot.outcome == "InProgress" then
			local lockSec = math.min(2.0 / speed, (beat + 0.75) * beatSeconds)
			playbackLockUntil = math.max(playbackLockUntil, os.clock() + lockSec)
			rerender()
			task.delay(lockSec + 0.02, function()
				if lastSnapshot and lastSnapshot.battleId == snapshot.battleId then
					renderTurnQueue(lastSnapshot, actorMap(lastSnapshot))
					rerender()
				end
			end)
		end
		showPop(bestText, bestColor)
	end

	-- Public
	local self = {} :: CombatHudV2

	function self.render(_self: CombatHudV2, snapshot: Snapshot)
		local actors = actorMap(snapshot)
		local previous = lastSnapshot
		local sameBattle = previous ~= nil and previous.battleId == snapshot.battleId
		if not sameBattle then
			lastLogCount = #snapshot.log
			menuActorKey = nil
			rightTab = "Foes"
			playbackLockUntil = 0
			drawerUi.box.Visible = false
			ov.inspectBox.Visible = false
			chosenFoe = nil
		end
		lastSnapshot = snapshot
		if snapshot.outcome ~= "InProgress" then
			playbackLockUntil = 0
		end

		renderStage(snapshot)
		renderCorners(snapshot)
		renderTurnQueue(snapshot, actors)
		renderBossAndFade(snapshot, actors)
		renderFighters(snapshot, actors)
		renderDock(snapshot)
		renderQte(snapshot)
		renderOutcome(snapshot)

		if sameBattle then
			playEvents(snapshot, actors, lastLogCount + 1)
			if previous and previous.outcome == "InProgress" and snapshot.outcome ~= "InProgress" then
				Audio.sfx(if snapshot.outcome == "Victory" then "Victory" else "Defeat")
			end
		end
		lastLogCount = #snapshot.log

		if snapshot.outcome == "InProgress" and rareBannerShownFor ~= snapshot.battleId then
			for _, actor in snapshot.actors do
				if actor.team == "Enemy" and (actor :: any).rare == true then
					rareBannerShownFor = snapshot.battleId
					ov.standSub.Text = string.upper(actor.displayName)
					ov.standBanner.Visible = true
					task.delay(2.0, function() ov.standBanner.Visible = false end)
					break
				end
			end
		end

		local waves, isCastle = snapshot.waveCount, snapshot.bossPhaseCount ~= nil and snapshot.bossPhaseCount > 1
		if isCastle and sameBattle and previous and waves and waves > 1 and (snapshot.waveIndex or 1) > (previous.waveIndex or 1) then
			chosenFoe = nil
			waveToken += 1
			local token = waveToken
			ov.waveTitle.Text = `PHASE {snapshot.bossPhase or snapshot.waveIndex}/{snapshot.bossPhaseCount}`
			local names: { string } = {}
			for _, a in snapshot.actors do
				if a.team == "Enemy" and a.hp > 0 then table.insert(names, string.upper(a.displayName)) end
			end
			ov.waveSub.Text = if #names > 0 then `{names[1]} powers up!` else "Phase 2 begins!"
			ov.waveBanner.Visible = true
			task.delay(1.8, function() if waveToken == token then ov.waveBanner.Visible = false end end)
		end

		ov.nightSub.Text = if snapshot.blackSabbathStep then "Black Sabbath hunts in the shadows." else "This fight takes place at night."
		if snapshot.stageTag == "Night" and nightShownFor ~= snapshot.battleId then
			nightShownFor = snapshot.battleId
			ov.nightBanner.Visible = true
			task.delay(2.0, function() ov.nightBanner.Visible = false end)
		end
	end

	function self.setBusy(_self: CombatHudV2, value: boolean)
		busy = value
		if lastSnapshot then renderDock(lastSnapshot); renderQte(lastSnapshot); renderCorners(lastSnapshot) end
	end
	function self.toast(_self: CombatHudV2, message: string) toast(message) end
	function self.setMock(_self: CombatHudV2, isMock: boolean) top.mockBadge.Visible = isMock end
	function self.setOutcomeNote(_self: CombatHudV2, line: string?, button: string?)
		outcomeNote = { line = line, button = button }
		if lastSnapshot then renderOutcome(lastSnapshot) end
	end

	local CHROME_SLIDE_SECONDS, CHROME_GAP_SECONDS = 0.35, 0.2
	local chromeHome: { [GuiObject]: UDim2 } = {}
	local function chromePieces(): { { piece: GuiObject, dy: number } }
		local pieces: { { piece: GuiObject, dy: number } } = {
			{ piece = dockUi.dock, dy = (DOCK_H + 4) * PixelUi.HUD_SCALE },
			{ piece = fighterHud, dy = -40 * PixelUi.HUD_SCALE },
		}
		for _, child in hud:GetChildren() do
			if child:IsA("GuiObject") and child ~= dockUi.dock and child ~= fighterHud then
				table.insert(pieces, { piece = child, dy = -30 * PixelUi.HUD_SCALE })
			end
		end
		return pieces
	end
	local function home(piece: GuiObject): UDim2
		local saved = chromeHome[piece]
		if not saved then saved = piece.Position; chromeHome[piece] = saved end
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
		for _, entry in pieces do entry.piece.Position = home(entry.piece) + UDim2.fromOffset(0, entry.dy) end
		hud.Visible = true
		local info = TweenInfo.new(CHROME_SLIDE_SECONDS, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out)
		for index, entry in pieces do
			local step = math.min(index, 3) - 1
			task.delay(step * CHROME_GAP_SECONDS, function()
				if entry.piece.Parent then TweenService:Create(entry.piece, info, { Position = home(entry.piece) }):Play() end
			end)
		end
		task.wait(2 * CHROME_GAP_SECONDS + CHROME_SLIDE_SECONDS)
	end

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
		restorePlayerList()
		for _, v in fighters do
			if v.rigAnimator then v.rigAnimator.destroy() end
		end
		for _, connection in connections do connection:Disconnect() end
		screenGui:ClearAllChildren()
	end

	return self
end

return CombatHudV2
