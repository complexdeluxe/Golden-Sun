--!strict
-- Combat HUD v2 (compact layout): shared battle screen on the 320 x 180 native grid
-- (world sprites at 1x, crisp overlay chrome at Hud.scale = 2x).
-- Displays server BattleHudSnapshot state and reports player actions through callbacks.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local TextService = game:GetService("TextService")
local TweenService = game:GetService("TweenService")
local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local CombatTypes = require(ReplicatedStorage.Shared.Contracts.CombatTypes)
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
local Hud = PixelUi.grid(PixelUi.HUD_SCALE, PixelUi.HUD_TEXT_SIZE)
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
	standBusy: boolean,
	avatar: PresetAvatar.View?,
	avatarLayer: Frame?,
	avatarAnimation: number,
	aura: Frame,
	flash: Frame,
	marker: Frame,
	plateOutline: Frame,
	minibossTag: Frame?,
	aimTag: Frame?,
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
type MenuEntry = "Attack" | "Skills" | "Guard" | "Belt"
type MenuView = { fill: Frame, label: TextLabel, extra: TextLabel, button: TextButton }
type Tile = { box: Frame, fill: Frame, icon: ImageLabel, code: TextLabel, stock: TextLabel, button: TextButton }
type FoeRowView = { box: Frame, fill: Frame, name: TextLabel, hp: TextLabel, setHp: (number) -> (), button: TextButton, actorId: string? }
type PartyView = { name: TextLabel, hp: TextLabel, setHp: (number) -> () }
type TacticView = { fill: Frame, label: TextLabel, button: TextButton }
type CheckBox = { outline: Frame, fill: Frame, label: TextLabel }
type ChoiceButton = { box: Frame, fill: Frame, label: TextLabel, button: TextButton }

local ARENA_H = 126
local GROUND_Y = 108
local DOCK_Y = 127
local DOCK_H = PixelUi.NATIVE_HEIGHT - DOCK_Y
local FEET_Y = 116
local PLATE_W = 50
local MINIBOSS_PLATE_W = 58
local PARTY_SLOTS: { { number } } = { { 72, 0 }, { 24, 4 }, { -10, 0 } }
local ENEMY_SLOTS: { [number]: { { number } } } = {
	[1] = { { 160, 0 } },
	[2] = { { 148, 0 }, { 206, 4 } },
	[3] = { { 134, 0 }, { 184, 4 }, { 230, 0 } },
	[4] = { { 126, 0 }, { 164, 4 }, { 202, 0 }, { 236, 4 } },
}
local FULL_LOG_LINES = 11
local TURN_BAR_X, TURN_BAR_Y, TURN_BAR_W, TURN_BAR_H = 84, 2, 152, 11
local BOSS_BAR_X, BOSS_BAR_Y, BOSS_BAR_W, BOSS_BAR_H = 14, 14, 292, 18
local RETREAT_X, RETREAT_Y, RETREAT_W, RETREAT_H = 278, 14, 40, 10
local INTENT_X, INTENT_Y, INTENT_W, INTENT_H = 82, 15, 156, 19
local INTENT_BOSS_Y = 33
local TURN_BEAT_SECONDS = 0.68
local CALLOUT_Y = FighterSprite.FEET_ROW + 1
local CALLOUT_H = 7
local CALLOUT_GAP = 2
local QTE_CHOICES: { QteInput } = { "Left", "Center", "Right" }
local HIT_DELAY = 0.15
local RING_TARGET = 20
local RING_START = 60
local RING_MIN = 4
local MENU_W = 66
local CENTER_X = 67
local CENTER_W = 160
local RIGHT_X = 228
local RIGHT_W = 92
local SKILL_ROWS = 8
local TARGET_ROWS = 3
local MENU_ORDER: { MenuEntry } = { "Attack", "Skills", "Guard", "Belt" }
local SPEED_STEPS = { 1, 2, 4 }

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
	AutoGood = "AUTO",
	UntimedCue = "CUE",
}
local QTE_MODE_ORDER: { QteMode } = { "Manual", "AutoGood", "UntimedCue" }
local TACTICS: { TacticMode } = { "Aggressive", "Defensive", "Support" }
local TACTIC_SHORT: { [string]: string } = { Aggressive = "AGG", Defensive = "DEF", Support = "SUP" }
local UV_TOOLTIP = "Guaranteed Shadow Cancel Only. Does NOT apply Exposure."

local CombatHudV2 = {}

-- Module-scoped pure helpers (keeps CombatHudV2.new well below the 200-register limit) --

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

local function isRangedMove(moveId: string?, label: string?): boolean
	local text = string.lower((moveId or "") .. " " .. (label or ""))
	for _, token in { "hurricane", "splash", "shot", "geb", "stingy", "fire", "beam", "bind" } do
		if string.find(text, token, 1, true) then
			return true
		end
	end
	return false
end

local function spawnProjectile(effectLayer: Frame, fromPos: Vector2, toPos: Vector2, color: Color3, duration: number)
	if not effectLayer.Parent then return end
	local proj = PixelUi.frame(effectLayer, "Projectile", math.round(fromPos.X) - 3, math.round(fromPos.Y) - 3, 6, 6, color)
	proj.ZIndex = 4
	local core = PixelUi.frame(proj, "Core", 1, 1, 4, 4, Color3.new(1, 1, 1))
	core.ZIndex = 5
	if GuiService.ReducedMotionEnabled or duration <= 0 then
		proj:Destroy()
		return
	end
	local tween = TweenService:Create(proj, TweenInfo.new(duration, Enum.EasingStyle.Linear), {
		Position = UDim2.fromOffset(math.round(toPos.X) - 3, math.round(toPos.Y) - 3),
	})
	tween.Completed:Once(function()
		if proj.Parent then proj:Destroy() end
	end)
	tween:Play()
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
	label.TextSize = PixelUi.HUD_TITLE_SIZE
	return label
end

local function drawPlaceholderNight(parent: Frame, night: boolean): Frame
	local sky = if night then Night.Sky else Colors.Sky
	local stage = PixelUi.frame(parent, "Stage", 0, 0, PixelUi.NATIVE_WIDTH, PixelUi.NATIVE_HEIGHT, sky)
	PixelUi.frame(stage, "SkyLow", 0, 56, PixelUi.NATIVE_WIDTH, FEET_Y - 56, if night then Night.SkyLow else Colors.SkyLow)
	if night then
		PixelUi.frame(stage, "Moon", 276, 30, 12, 12, Night.Moon)
		PixelUi.frame(stage, "MoonBite", 280, 28, 10, 10, sky)
	end
	local skyline = {
		{ 0, 66, 30 }, { 32, 80, 22 }, { 56, 60, 26 }, { 86, 76, 20 }, { 108, 70, 34 }, { 144, 84, 18 },
		{ 164, 64, 28 }, { 194, 78, 24 }, { 220, 68, 30 }, { 252, 82, 20 }, { 274, 62, 26 }, { 302, 74, 18 },
	}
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
	if id == nil then return "?" end
	if id == snapshot.playerActorId then return "YOU" end
	for _, actor in snapshot.actors do
		if actor.id == id then
			local name = string.upper(actor.displayName)
			return string.match(name, "(%S+)$") or name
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

local function grabState(snapshot: Snapshot): (boolean, boolean)
	local step = snapshot.blackSabbathStep
	local grabStep = step == "ShadowGrabWindup" or step == "ShadowGrabLanding"
	local grabLive = false
	for _, intent in snapshot.enemyIntents do
		if intent.moveId == "ShadowGrab" then grabLive = true end
	end
	return grabStep, grabLive
end

local function intentTexts(snapshot: Snapshot, intent: Intent): (string, string)
	local when = if intent.landingTurn <= snapshot.turn then "NOW" else `T{intent.landingTurn}`
	local verb = if intent.stage == "Windup" then "LANDS" elseif intent.stage == "Landing" then "LANDING" else "HITS"
	local line1 = `INTENT: {string.upper(intent.label)} ({verb} {when})`
	if #line1 > 33 then line1 = `{string.upper(intent.label)} ({verb} {when})` end
	local parts: { string } = {}
	if intent.targetId == intent.actorId then
		table.insert(parts, "Self")
	else
		local who = if intent.targeting == "Party" then "PARTY" else shortName(snapshot, intent.targetId)
		table.insert(parts, `Target: {who}`)
	end
	if intent.estimatedPower > 0 then table.insert(parts, `PWR {math.round(intent.estimatedPower)}`) end
	if intent.uvCancelable then table.insert(parts, "UV") end
	if intent.offensiveInterruptible then table.insert(parts, "INT") end
	return line1, table.concat(parts, " - ")
end

local function grabWarning(snapshot: Snapshot): string
	local intent = snapshot.enemyIntents[1]
	if not intent or snapshot.outcome ~= "InProgress" then return "" end
	if intent.offensiveInterruptible or intent.uvCancelable then return "WINDUP: GUARD / INT / UV!" end
	if intent.stage == "Landing" then return `{string.upper(intent.label)} LANDS NOW!` end
	return ""
end

local function oddsText(option: PrimaryOption): string
	local parts: { string } = {}
	local target = option.targets[1]
	if target then
		table.insert(parts, `HIT {target.hitIfExecutedPercent}%`)
		if target.interruptIfExecutedPercent then table.insert(parts, `INT {target.interruptIfExecutedPercent}%`) end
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

local function slotTag(option: PrimaryOption): string
	local slot = if option.slot == "BonusPrimary" then "BONUS" else "PRI"
	return `{slot} {option.staminaCost}STA ENDS TURN`
end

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

-- Module-scoped UI Builders (split out of CombatHudV2.new) --

local function buildTopBar(hud: Frame)
	local stageBox, stageFill, stageLabel = chip(hud, "StageTag", 2, 2, 68, 11, "NIGHT - TURN 1", Night.Tag)
	local speedBox, speedFill, speedLabel = chip(hud, "SpeedToggle", 71, 2, 12, 11, "1X", Night.Select, Night.GoldHi)
	local speedButton = Hud.button(speedBox, "Press", 0, 0, 12, 11, "")
	local stepBox, stepFill, stepLabel = chip(hud, "SabbathStep", 2, 14, 72, 10, "", Colors.Panel)
	local mockBadge = chip(hud, "ServerBadge", 250, 2, 34, 11, "MOCK", Colors.Mock, Colors.Ink)
	mockBadge.Visible = false
	local logBox = chip(hud, "LogButton", 286, 2, 32, 11, "LOG", Colors.Panel)
	local logButton = Hud.button(logBox, "Press", 0, 0, 32, 11, "")
	local retreatBox, retreatFill, retreatLabel = chip(hud, "Retreat", RETREAT_X, RETREAT_Y, RETREAT_W, RETREAT_H, "RETREAT", Colors.Panel)
	local retreatButton = Hud.button(retreatBox, "Press", 0, 0, RETREAT_W, RETREAT_H, "")
	retreatBox.Visible = false
	local turnBar, turnBarFill = Hud.box(hud, "TurnQueue", TURN_BAR_X, TURN_BAR_Y, TURN_BAR_W, TURN_BAR_H, Night.Dock)
	turnBar.BackgroundColor3 = Night.Gold
	turnBar.ZIndex = 3
	return {
		stageBox = stageBox, stageFill = stageFill, stageLabel = stageLabel,
		speedBox = speedBox, speedFill = speedFill, speedLabel = speedLabel, speedButton = speedButton,
		stepBox = stepBox, stepFill = stepFill, stepLabel = stepLabel,
		mockBadge = mockBadge, logButton = logButton,
		retreatBox = retreatBox, retreatFill = retreatFill, retreatLabel = retreatLabel, retreatButton = retreatButton,
		turnBar = turnBar, turnBarFill = turnBarFill, turnChips = {} :: { Frame },
	}
end

local function buildBossAndIntent(hud: Frame)
	local bossBar, bossBarFill = Hud.box(hud, "BossBar", BOSS_BAR_X, BOSS_BAR_Y, BOSS_BAR_W, BOSS_BAR_H, Night.Dock)
	bossBar.BackgroundColor3 = Night.Gold
	bossBar.ZIndex = 3
	bossBar.Visible = false
	local bossPortrait, bossPortraitFill = Hud.box(bossBarFill, "Portrait", 1, 1, 14, 14, Night.Banner)
	bossPortrait.BackgroundColor3 = Night.Gold
	local bossIconLabel = Hud.label(bossPortraitFill, "Icon", 0, 0, 12, 12, "!", Night.GoldHi, Enum.TextXAlignment.Center)
	local bossPhaseLabel = Hud.label(bossBarFill, "Phase", 17, 0, 42, 7, "PHASE 1/2", Night.Gold)
	local bossNameLabel = Hud.label(bossBarFill, "Name", 58, 0, 174, 7, "", Night.GoldHi, Enum.TextXAlignment.Center)
	local bossHpLabel = Hud.label(bossBarFill, "Hp", 232, 0, 56, 7, "", Colors.Text, Enum.TextXAlignment.Right)
	local bossHpOuter, setBossHp = Hud.bar(bossBarFill, "HpBar", 17, 8, 271, 7, Night.BossHp, Night.BossHpBack)
	bossHpOuter.BackgroundColor3 = Night.Gold
	for seg = 1, 15 do
		local tick = Hud.frame(bossHpOuter, `Seg{seg}`, math.round(271 * seg / 16), 1, 1, 5, Night.Dock)
		tick.BackgroundTransparency = 0.55
		tick.ZIndex = 2
	end
	local bossPhaseNotch = Hud.frame(bossHpOuter, "PhaseNotch", math.round(271 * 0.5), 0, 2, 7, Night.GoldHi)
	bossPhaseNotch.ZIndex = 3

	local intentBox, intentFill = Hud.box(hud, "SabbathIntent", INTENT_X, INTENT_Y, INTENT_W, INTENT_H, Night.Banner)
	intentBox.BackgroundColor3 = Night.Gold
	local _icon = chip(intentFill, "Icon", 2, 2, 13, 13, "!", Colors.Heavy)
	local intentLine1 = Hud.label(intentFill, "Move", 17, 0, 136, 9, "", Colors.Victory)
	local intentLine2 = Hud.label(intentFill, "Detail", 17, 8, 136, 9, "", Colors.Text)
	intentBox.Visible = false
	local fadeBox, _fadeFill, fadeLabel = chip(hud, "FadeBadge", 150, 35, 76, 10, "", Night.Shadow)
	fadeBox.Visible = false
	return {
		bossBar = bossBar, bossIconLabel = bossIconLabel, bossPhaseLabel = bossPhaseLabel,
		bossNameLabel = bossNameLabel, bossHpLabel = bossHpLabel, setBossHp = setBossHp, bossPhaseNotch = bossPhaseNotch,
		intentBox = intentBox, intentLine1 = intentLine1, intentLine2 = intentLine2,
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

	local actorLabel = Hud.label(menuFill, "Actor", 2, 0, 46, 9, "", Colors.Active)
	local staLabel = Hud.label(menuFill, "Stamina", 48, 0, 14, 9, "", Colors.Guard, Enum.TextXAlignment.Right)
	local menuViews: { [MenuEntry]: MenuView } = {}
	for i, entry in MENU_ORDER do
		local outline, fill = Hud.box(menuFill, entry, 1, 9 + (i - 1) * 9, MENU_W - 4, 9, Night.Dock)
		outline.BackgroundColor3 = Night.Dock
		local label = Hud.label(fill, "Text", 1, 0, 58, 7, "", Colors.Text)
		local extra = Hud.label(fill, "Extra", 40, 0, 20, 7, "", Colors.TextDim, Enum.TextXAlignment.Right)
		local button = Hud.button(outline, "Press", 0, 0, MENU_W - 4, 9, "")
		menuViews[entry] = { fill = fill, label = label, extra = extra, button = button }
	end
	local qteModeLabel = Hud.label(menuFill, "QteMode", 2, 45, 60, 7, "QTE: MANUAL", Colors.TextDim)
	local qteModeButton = Hud.button(menuFill, "QteModePress", 0, 45, MENU_W - 2, 6, "")

	local centerTitle = title(Hud.label(centerFill, "Title", 2, 0, 70, 9, "", Colors.Victory))
	local centerTag = Hud.label(centerFill, "Tag", 72, 0, 84, 9, "", Colors.Active, Enum.TextXAlignment.Right)

	local detailBody = Hud.frame(centerFill, "Detail", 0, 9, CENTER_W - 2, DOCK_H - 11)
	local detailText = Hud.label(detailBody, "Text", 2, 0, CENTER_W - 6, 17, "", Colors.Text)
	detailText.TextWrapped = true
	detailText.TextYAlignment = Enum.TextYAlignment.Top
	detailText.TextTruncate = Enum.TextTruncate.None
	local detailOdds = Hud.label(detailBody, "Odds", 2, 18, CENTER_W - 6, 8, "", Colors.TextDim)
	local warnBox, _wf, warnLabel = chip(detailBody, "Warning", 1, 30, 108, 10, "", Night.Banner, Colors.Heavy)
	warnBox.BackgroundColor3 = Colors.Heavy
	local useBox, useFill, useLabel = chip(detailBody, "Use", 112, 30, 44, 10, "USE >", Colors.Button)
	local useButton = Hud.button(useBox, "Press", 0, 0, 44, 10, "")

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
		table.insert(skillRows, makeRow(skillsScroll, `Skill{i}`, (i - 1) * 10, { 66, 20, 26, 40 }))
	end

	local beltBody = Hud.frame(centerFill, "Belt", 0, 9, CENTER_W - 2, DOCK_H - 11)
	local beltTiles: { Tile } = {}
	for i = 1, 8 do
		local col, row = (i - 1) % 4, (i - 1) // 4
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
		table.insert(targetRows, makeRow(targetBody, `Target{i}`, 9 + (i - 1) * 10, { 100, 52 }))
	end
	local backBox = chip(targetBody, "Back", CENTER_W - 36, -9, 32, 9, "BACK", Colors.PanelLight)
	local backButton = Hud.button(backBox, "Press", 0, 0, 32, 9, "")

	local partyTabBox, partyTabFill, partyTabLabel = chip(rightFill, "PartyTab", 1, 1, 44, 9, "PARTY", Colors.PanelLight)
	local foesTabBox, foesTabFill, foesTabLabel = chip(rightFill, "FoesTab", 45, 1, 44, 9, "FOES", Colors.PanelLight)
	local partyTabButton = Hud.button(partyTabBox, "Press", 0, 0, 44, 9, "")
	local foesTabButton = Hud.button(foesTabBox, "Press", 0, 0, 44, 9, "")

	local foesBody = Hud.frame(rightFill, "Foes", 0, 11, RIGHT_W - 2, DOCK_H - 13)
	local singleFoeBody = Hud.frame(foesBody, "SingleFoe", 0, 0, RIGHT_W - 2, DOCK_H - 13)
	local foeName = Hud.label(singleFoeBody, "Name", 2, 0, 86, 8, "", Colors.Text)
	local foeLevel = Hud.label(singleFoeBody, "Level", 60, 0, 28, 8, "", Colors.TextDim, Enum.TextXAlignment.Right)
	local _, setFoeHp = Hud.bar(singleFoeBody, "Hp", 2, 8, 86, 4, Colors.Hp, Colors.HpBack)
	local foeHpText = Hud.label(singleFoeBody, "HpText", 2, 12, 86, 8, "", Colors.Text, Enum.TextXAlignment.Right)
	local foeStatus = Hud.label(singleFoeBody, "Status", 2, 12, 60, 8, "", Colors.TextDim)
	local nextBox, nextFill = Hud.box(singleFoeBody, "Next", 1, 21, 88, 19, Night.Banner)
	nextBox.BackgroundColor3 = Colors.Heavy
	local nextLine1 = Hud.label(nextFill, "Line1", 1, 0, 84, 9, "", Colors.Heavy)
	local nextLine2 = Hud.label(nextFill, "Line2", 1, 8, 84, 9, "", Colors.Text)

	local multiFoeBody = Hud.frame(foesBody, "MultiFoe", 0, 0, RIGHT_W - 2, DOCK_H - 13)
	multiFoeBody.Visible = false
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
	local partyViews: { PartyView } = {}
	for i = 1, 2 do
		local y = (i - 1) * 12
		local name = Hud.label(partyBody, `Name{i}`, 2, y, 64, 8, "", Colors.Text)
		local hp = Hud.label(partyBody, `Hp{i}`, 62, y, 26, 8, "", Colors.TextDim, Enum.TextXAlignment.Right)
		local _outer, setHp = Hud.bar(partyBody, `HpBar{i}`, 2, y + 8, 86, 3, Colors.Active, Colors.HpBack)
		table.insert(partyViews, { name = name, hp = hp, setHp = setHp })
	end
	local tacticButtons: { [TacticMode]: TacticView } = {}
	for i, mode in TACTICS do
		local box, fill, label = chip(partyBody, mode, 1 + (i - 1) * 30, 24, 29, 9, TACTIC_SHORT[mode], Colors.PanelLight)
		local button = Hud.button(box, "Press", 0, 0, 29, 9, "")
		tacticButtons[mode] = { fill = fill, label = label, button = button }
	end
	local redirectBox, redirectFill, redirectLabel = chip(partyBody, "Redirect", 1, 33, 56, 9, "REDIR 1/1", Night.Select)
	local redirectButton = Hud.button(redirectBox, "Press", 0, 0, 56, 9, "")
	local autoBox, autoFill, autoLabel = chip(partyBody, "AutoToggle", 58, 33, 31, 9, "AUTO", Colors.PanelLight, Colors.TextDim)
	local autoButton = Hud.button(autoBox, "Press", 0, 0, 31, 9, "")

	return {
		dock = dock, actorLabel = actorLabel, staLabel = staLabel, menuViews = menuViews,
		qteModeLabel = qteModeLabel, qteModeButton = qteModeButton,
		centerTitle = centerTitle, centerTag = centerTag,
		detailBody = detailBody, detailText = detailText, detailOdds = detailOdds,
		warnBox = warnBox, warnLabel = warnLabel, useBox = useBox, useFill = useFill, useLabel = useLabel, useButton = useButton,
		skillsBody = skillsBody, skillsScroll = skillsScroll, skillRows = skillRows,
		beltBody = beltBody, beltTiles = beltTiles,
		targetBody = targetBody, targetTip = targetTip, targetRows = targetRows, backButton = backButton,
		partyTabFill = partyTabFill, partyTabLabel = partyTabLabel, partyTabButton = partyTabButton,
		foesTabFill = foesTabFill, foesTabLabel = foesTabLabel, foesTabButton = foesTabButton,
		foesBody = foesBody, singleFoeBody = singleFoeBody, multiFoeBody = multiFoeBody,
		foeName = foeName, foeLevel = foeLevel, setFoeHp = setFoeHp, foeHpText = foeHpText, foeStatus = foeStatus,
		nextBox = nextBox, nextLine1 = nextLine1, nextLine2 = nextLine2, foeRows = foeRows,
		partyBody = partyBody, partyViews = partyViews, tacticButtons = tacticButtons,
		redirectFill = redirectFill, redirectLabel = redirectLabel, redirectButton = redirectButton,
		autoBox = autoBox, autoFill = autoFill, autoLabel = autoLabel, autoButton = autoButton,
	}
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
	local qtePanel, qteFill = Hud.box(hud, "Qte", 60, 30, 200, 84, Colors.Panel)
	qtePanel.BackgroundColor3 = Night.Gold
	qtePanel.ZIndex = 6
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

	local confirmCatcher = Hud.button(hud, "QteConfirm", 0, 0, PixelUi.NATIVE_WIDTH, PixelUi.NATIVE_HEIGHT, "")
	confirmCatcher.ZIndex = 9
	confirmCatcher.Visible = false

	-- Enemy attack telegraph cue ("DEFEND! [SPACE]") during enemy combat beats
	local defendBox, defendFill, defendLabel = chip(hud, "DefendCue", 96, 94, 128, 14, "DEFEND! [SPACE]", Night.Banner, Night.GoldHi)
	defendBox.BackgroundColor3 = Night.GoldHi
	defendBox.ZIndex = 7
	defendBox.Visible = false
	local defendButton = Hud.button(defendBox, "Press", 0, 0, 128, 14, "")

	return {
		qtePanel = qtePanel, qteTitle = qteTitle, qteModeHint = qteModeHint,
		qteChecks = qteChecks, qtePromptLabel = qtePromptLabel, qteChoiceButtons = qteChoiceButtons,
		ringArea = ringArea, ringTarget = ringTarget, ringTargetStroke = ringTargetStroke,
		ringApproach = ringApproach, ringCount = ringCount, ringHint = ringHint,
		confirmCatcher = confirmCatcher,
		defendBox = defendBox, defendFill = defendFill, defendLabel = defendLabel, defendButton = defendButton,
	}
end

local function buildOverlays(hud: Frame)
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
	local waveTitle = title(Hud.label(waveBanner, "Title", 0, 3, 160, 12, "", Night.Gold, Enum.TextXAlignment.Center))
	local waveSub = Hud.label(waveBanner, "Sub", 0, 16, 160, 10, "", Colors.Text, Enum.TextXAlignment.Center)

	local pop, popFill, popLabel = chip(hud, "Feedback", 80, 98, 160, 14, "", Colors.Ink)
	pop.ZIndex = 5
	pop.Visible = false

	local banner = Hud.box(hud, "OutcomeBanner", 70, 34, 180, 60, Colors.Panel)
	banner.ZIndex = 9
	banner.Visible = false
	local bannerTitle = title(Hud.label(banner, "Title", 0, 6, 180, 12, "", Colors.Victory, Enum.TextXAlignment.Center))
	local bannerSub = Hud.label(banner, "Subtitle", 6, 20, 168, 10, "", Colors.TextDim, Enum.TextXAlignment.Center)
	local bannerButtonBox, _bbf, bannerButtonLabel = chip(banner, "ButtonBox", 40, 36, 100, 16, "FIGHT AGAIN", Colors.Button)
	local bannerButton = Hud.button(bannerButtonBox, "Button", 0, 0, 100, 16, "")

	local toastBox = Hud.box(hud, "Toast", 40, 36, 240, 14, Colors.PanelLight)
	toastBox.ZIndex = 10
	toastBox.Visible = false
	local toastLabel = Hud.label(toastBox, "Text", 4, 1, 232, 12, "", Colors.Text, Enum.TextXAlignment.Center)

	-- Compact 164 x 74 floating Unit Inspect card
	local inspectBox, inspectFill = Hud.box(hud, "UnitInspect", 78, 28, 164, 74, Night.Dock)
	inspectBox.BackgroundColor3 = Night.Gold
	inspectBox.ZIndex = 8
	inspectBox.Visible = false
	local inspectPortraitBox, inspectPortraitFill = Hud.box(inspectFill, "Portrait", 4, 14, 38, 38, Night.Select)
	inspectPortraitBox.BackgroundColor3 = Night.Gold
	inspectPortraitFill.ClipsDescendants = true
	local inspectTitle = Hud.label(inspectFill, "Title", 4, 2, 142, 10, "UNIT", Night.GoldHi)
	local inspectStats = Hud.label(inspectFill, "Stats", 46, 14, 112, 36, "", Colors.Text)
	inspectStats.TextWrapped = true
	inspectStats.TextYAlignment = Enum.TextYAlignment.Top
	local inspectStatus = Hud.label(inspectFill, "Status", 4, 54, 154, 16, "", Colors.TextDim)
	inspectStatus.TextWrapped = true
	inspectStatus.TextYAlignment = Enum.TextYAlignment.Top
	local inspectCloseBox = chip(inspectFill, "CloseBox", 148, 2, 12, 10, "X", Night.Banner, Colors.Heavy)
	local inspectCloseBtn = Hud.button(inspectCloseBox, "Press", 0, 0, 12, 10, "")

	return {
		fullLog = fullLog, fullLogLines = fullLogLines, closeLog = closeLog,
		nightBanner = nightBanner, nightSub = nightSub,
		waveBanner = waveBanner, waveTitle = waveTitle, waveSub = waveSub,
		pop = pop, popFill = popFill, popLabel = popLabel,
		banner = banner, bannerTitle = bannerTitle, bannerSub = bannerSub,
		bannerButtonBox = bannerButtonBox, bannerButtonLabel = bannerButtonLabel, bannerButton = bannerButton,
		toastBox = toastBox, toastLabel = toastLabel,
		inspectBox = inspectBox, inspectPortraitFill = inspectPortraitFill,
		inspectTitle = inspectTitle, inspectStats = inspectStats, inspectStatus = inspectStatus,
		inspectCloseBtn = inspectCloseBtn,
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

	local top = buildTopBar(hud)
	local bossUi = buildBossAndIntent(hud)
	local dockUi = buildDock(hud)
	local qteUi = buildQte(hud)
	local ov = buildOverlays(hud)

	-- Runtime State
	local fighters: { [string]: FighterView } = {}
	local lastSnapshot: Snapshot? = nil
	local lastLogCount = 0
	local busy = false
	local nightShownFor: string? = nil
	local menu: MenuEntry = "Attack"
	local centerMode: "Menu" | "ItemTargets" | "Redirect" = "Menu"
	local selectedItem: CombatTypes.BeltItemId? = nil
	local rightTab: "Party" | "Foes" = "Foes"
	local menuActorKey: string? = nil
	local hoverNote: string? = nil
	local chosenFoe: string? = nil
	local retreatArmed = 0
	local waveToken, popToken, toastToken, defendToken = 0, 0, 0, 0
	local speedIndex = 1
	local battleSpeed = SPEED_STEPS[speedIndex]
	local autoCompanion = false
	local autoTurnKey: string? = nil
	local outcomeNote: { line: string?, button: string? }? = nil
	local rowActions: { [Row]: () -> () } = {}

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
		task.delay(1.6, function()
			if popToken == token then ov.pop.Visible = false end
		end)
	end

	local function openInspect(actorId: string)
		local snapshot = lastSnapshot
		if not snapshot then return end
		local actor = actorMap(snapshot)[actorId]
		if not actor then return end
		ov.inspectPortraitFill:ClearAllChildren()
		local isPlayer = actor.id == snapshot.playerActorId
		local look = if isPlayer then callbacks.playerAppearance else nil
		local layers = if isPlayer then callbacks.playerSprites else nil
		if isPlayer and look then
			PresetAvatar.mount(ov.inspectPortraitFill, look, function() end, PresetAvatar.BattleFraming)
		else
			local inner = PixelUi.frame(ov.inspectPortraitFill, "SpriteInner", 0, 0, FighterSprite.CANVAS, FighterSprite.CANVAS)
			local scale = Instance.new("UIScale")
			scale.Scale = (36 * Hud.scale) / FighterSprite.CANVAS
			scale.Parent = inner
			FighterSprite.create(inner, actor.spriteKey, actor.team == "Enemy", look, layers, actor.silhouette)
		end
		ov.inspectTitle.Text = `{string.upper(actor.displayName)} [{string.upper(actor.team)}]`
		ov.inspectStats.Text = `HP: {actor.hp}/{actor.maxHp}\nSTA: {actor.stamina}/{actor.maxStamina}\nPWR: {actor.power}  SPD: {actor.speed}\nRES: {actor.resolve}`
		local stNames: { string } = {}
		for _, st in actor.statuses do
			table.insert(stNames, STATUS_SHORT[st.id] or string.upper(st.id))
		end
		ov.inspectStatus.Text = if #stNames > 0 then `STATUS: {table.concat(stNames, ", ")}`
			elseif actor.isDefending then "STATUS: GUARDING"
			else "STATUS: NONE"
		ov.inspectBox.Visible = true
	end

	ov.inspectCloseBtn.Activated:Connect(function()
		ov.inspectBox.Visible = false
	end)

	local function qteActive(): boolean
		return lastSnapshot ~= nil and lastSnapshot.qtePrompt ~= nil
	end

	local function pickTarget(option: PrimaryOption): string?
		for _, target in option.targets do
			if target.targetId == chosenFoe and target.legality.canUse then return target.targetId end
		end
		for _, target in option.targets do
			if target.legality.canUse then return target.targetId end
		end
		local first = option.targets[1]
		return if first then first.targetId else nil
	end

	local function usePrimary(option: PrimaryOption?)
		if busy or not option then return end
		if not option.legality.canUse then
			toast(reasonOf(option.legality))
			return
		end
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
		local plateW = if isMiniboss then MINIBOSS_PLATE_W else PLATE_W
		local holder = PixelUi.frame(fighterLayer, actor.id, 0, FEET_Y - FighterSprite.FEET_ROW, 96, 96)
		local shadow = BattleGround.shadow(holder, FighterSprite.FEET_ROW, isBoss or isMiniboss)
		local aura = PixelUi.frame(holder, "FireAura", 30, 24, 36, 66, Night.Fire)
		aura.BackgroundTransparency = 0.55
		aura.ZIndex = 0
		aura.Visible = false
		local isPlayer = actor.spriteKey == "PlayerIdle"
		local look = if isPlayer then callbacks.playerAppearance else nil
		local layers = if isPlayer then callbacks.playerSprites else nil
		local stand = if actor.standSpriteKey then FighterSprite.create(holder, actor.standSpriteKey, facingLeft) else nil
		local standDirection = if facingLeft then -1 else 1
		local standHome = UDim2.fromOffset(-24 * standDirection, -10)
		if stand then
			stand.Position = standHome
			stand.ZIndex = 0
			stand.Visible = true
		end
		local sprite = FighterSprite.create(holder, actor.spriteKey, facingLeft, look, layers, actor.silhouette)
		sprite.ZIndex = 1
		local avatarLayer: Frame? = nil
		local avatar: PresetAvatar.View? = nil
		if isPlayer and look then
			local layer = PixelUi.frame(holder, "PlayerR6", 0, 0, FighterSprite.CANVAS, FighterSprite.CANVAS)
			layer.ZIndex = 1
			layer.Visible = false
			avatarLayer = layer
			avatar = PresetAvatar.mount(layer, look, function()
				layer:SetAttribute("Ready", true)
				layer.Visible = sprite.Visible
				sprite.Visible = false
			end, PresetAvatar.BattleFraming)
			avatar.pose("Idle", 0)
		end
		local flash = PixelUi.frame(holder, "HitFlash", 34, 28, 28, 60, Colors.Hp)
		flash.BackgroundTransparency = 1
		flash.ZIndex = 3

		local hudHolder = Hud.frame(fighterHud, actor.id, 0, FEET_Y - FighterSprite.FEET_ROW, 96, 96)
		local plateX = (96 - plateW) // 2 - 1
		local plateH = if isMiniboss then 28 else 25
		local plateY = if isMiniboss then -9 else -6
		local plateOutline, plate = Hud.box(hudHolder, "Plate", plateX, plateY, plateW + 2, plateH, Colors.Panel)
		plateOutline.ZIndex = 2

		local inspectBtn = Hud.button(plateOutline, "InspectPlate", 0, 0, plateW + 2, plateH, "")
		inspectBtn.ZIndex = 4
		local actorIdRef = actor.id
		inspectBtn.Activated:Connect(function()
			openInspect(actorIdRef)
		end)

		local minibossTag: Frame? = nil
		if isMiniboss then
			local tag = chip(hudHolder, "MinibossTag", plateX + (plateW - 38) // 2 + 1, plateY - 8, 38, 8, "MINIBOSS", Night.Miniboss, Night.GoldHi)
			tag.BackgroundColor3 = Night.Gold
			tag.ZIndex = 3
			minibossTag = tag
		end

		local aimTag: Frame? = nil
		if actor.team == "Enemy" then
			local reticle = chip(hudHolder, "AimReticle", plateX + (plateW - 26) // 2 + 1, plateY - 8, 26, 7, "AIM", Night.Select, Night.GoldHi)
			reticle.BackgroundColor3 = Night.GoldHi
			reticle.ZIndex = 4
			reticle.Visible = false
			aimTag = reticle

			local pick = Hud.button(hudHolder, "Pick", 24, 20, 48, 76, "")
			pick.ZIndex = 1
			pick.Activated:Connect(function()
				local snapshot = lastSnapshot
				if not snapshot then return end
				local target = actorMap(snapshot)[actorIdRef]
				if target and target.hp > 0 then
					chosenFoe = actorIdRef
					toast(`Target: {shortName(snapshot, actorIdRef)}`)
					renderFighters(snapshot, actorMap(snapshot))
				end
			end)
		else
			local pickAlly = Hud.button(hudHolder, "InspectBody", 24, 20, 48, 76, "")
			pickAlly.ZIndex = 1
			pickAlly.Activated:Connect(function()
				openInspect(actorIdRef)
			end)
		end

		local nameLabel = Hud.label(plate, "Name", 0, 0, plateW, 8, "", Colors.Text, Enum.TextXAlignment.Center)
		local hpBarH = if isMiniboss then 6 else 4
		local _, setHp = Hud.bar(plate, "Hp", 0, 8, plateW, hpBarH, if isMiniboss then Night.BossHp else Colors.Hp, Colors.HpBack)
		local hpTextY = 8 + hpBarH
		local hpText = Hud.label(plate, "HpText", 1, hpTextY, 30, 8, "", Colors.Text)
		local pipRow = Hud.frame(plate, "Stamina", 30, hpTextY + 2, 20, 3)
		local resolveOuter, setResolve = Hud.bar(plate, "Resolve", 0, hpTextY + 8, plateW, 3, Night.Resolve, Night.ResolveBack)
		local statusRow = Hud.frame(hudHolder, "Statuses", plateX, plateY + plateH, plateW + 2, 8)
		statusRow.ZIndex = 2
		local marker = Hud.frame(hudHolder, "Marker", plateX - 4, 0, 3, 7, Colors.Victory)
		marker.ZIndex = 2

		local callouts = Hud.frame(hudHolder, "Callouts", 0, CALLOUT_Y, 96, CALLOUT_H)
		callouts.ZIndex = 2
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, CALLOUT_GAP)
		layout.Parent = callouts

		return {
			root = holder, hudRoot = hudHolder, shadow = shadow, sprite = sprite,
			stand = stand, standHome = standHome, standDirection = standDirection, standAnimation = 0, standBusy = false,
			avatar = avatar, avatarLayer = avatarLayer, avatarAnimation = 0,
			aura = aura, flash = flash, marker = marker, plateOutline = plateOutline,
			minibossTag = minibossTag, aimTag = aimTag, nameLabel = nameLabel, setHp = setHp, hpText = hpText,
			pipRow = pipRow, pips = {}, setResolve = setResolve, resolveOuter = resolveOuter,
			statusRow = statusRow, callouts = callouts, tier = actor.enemyTier, silhouette = actor.silhouette,
		}
	end

	local function renderPips(view: FighterView, actor: Actor)
		local maxPips = math.max(0, actor.maxStamina)
		if #view.pips ~= maxPips then
			for _, pip in view.pips do pip:Destroy() end
			table.clear(view.pips)
			local step = if maxPips > 0 then math.max(2, math.min(4, (20 + 1) // maxPips)) else 4
			local width = maxPips * step - 1
			view.pipRow.Position = Hud.offset(PLATE_W - width, 14)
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
			if index > 2 then break end
			local code = STATUS_SHORT[status.id] or string.upper(string.sub(status.id, 1, 3))
			local color = if status.id == "Exposed" then Colors.Victory
				elseif status.id == "Fade" then Night.Shadow
				elseif status.id == "Stun" then Colors.Defeat
				else Colors.PanelLight
			local outline, _fill, label = chip(view.statusRow, status.id, (index - 1) * 26, 0, 25, 8, code, color)
			outline.BackgroundColor3 = if status.isRemovable then Night.Removable else Colors.Ink
			label.TextColor3 = if status.id == "Exposed" then Colors.Ink else Colors.Text
			local press = Hud.button(outline, "Press", 0, 0, 25, 8, "")
			press.Activated:Connect(function()
				local turns = if status.turnsRemaining then `, {status.turnsRemaining} turn(s) left` else ""
				toast(`{status.label}{turns}{if status.isRemovable then " [Removable]" else ""}`)
			end)
		end
	end

	local function addCallout(view: FighterView, order: number, text: string, color: Color3, textColor: Color3?)
		local rowW = view.callouts.Size.X.Offset
		local used = 0
		for _, child in view.callouts:GetChildren() do
			if child:IsA("Frame") then used += child.Size.X.Offset + CALLOUT_GAP end
		end
		local h = CALLOUT_H * Hud.scale
		local textW = TextService:GetTextSize(text, PixelUi.HUD_TEXT_SIZE, Enum.Font.Arcade, Vector2.new(1000, h)).X
		local w = textW + 4
		if used + w > rowW and used > 0 then return end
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

		local intent = snapshot.enemyIntents[1]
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
		local slotX: { [string]: number } = {}
		local slotDy: { [string]: number } = {}
		for _, actor in snapshot.actors do
			if actor.team == "Player" then
				local idx = if actor.id == snapshot.playerActorId then 1 else math.max(2, partyIndex + 1)
				partyIndex += 1
				local pos = PARTY_SLOTS[math.min(idx, #PARTY_SLOTS)]
				slotX[actor.id], slotDy[actor.id] = pos[1], pos[2]
			else
				enemyIndex += 1
				local pos = enemySlots[math.min(enemyIndex, #enemySlots)]
				slotX[actor.id], slotDy[actor.id] = pos[1], pos[2]
			end
		end

		local half = FighterSprite.CANVAS // 2
		for _, actor in snapshot.actors do
			local view = fighters[actor.id]
			if not view then
				view = makeFighter(actor)
				fighters[actor.id] = view
			end
			local x, dy = slotX[actor.id], slotDy[actor.id] or 0
			view.root.Position = UDim2.fromOffset(x, FEET_Y + dy - FighterSprite.FEET_ROW)
			view.hudRoot.Position = Hud.offset(x, FEET_Y + dy - FighterSprite.FEET_ROW)
			local centre = x + half
			local room = math.min(centre, PixelUi.NATIVE_WIDTH - centre) * 2
			for otherId, otherX in slotX do
				if otherId ~= actor.id then room = math.min(room, math.abs(otherX - x)) end
			end
			local rowW = math.min(FighterSprite.CANVAS, room) * Hud.scale - CALLOUT_GAP
			view.callouts.Size = UDim2.fromOffset(rowW, CALLOUT_H * Hud.scale)
			view.callouts.Position = UDim2.fromOffset((FighterSprite.CANVAS * Hud.scale - rowW) // 2, CALLOUT_Y * Hud.scale)

			local down = actor.hp <= 0
			local isBoss, isMiniboss = actor.enemyTier == "Boss", actor.enemyTier == "Miniboss"
			local onFire = actor.onFireTurnsRemaining > 0
			local active = actor.id == snapshot.activeActorId
			local avatarLayer = view.avatarLayer
			local avatarReady = avatarLayer ~= nil and avatarLayer:GetAttribute("Ready") == true
			view.sprite.Visible = not down and not avatarReady
			if avatarLayer then avatarLayer.Visible = not down and avatarReady end
			if view.stand then view.stand.Visible = not down end
			view.shadow.Visible = not down
			view.aura.Visible = onFire and not down
			view.marker.Visible = active and snapshot.outcome == "InProgress" and not isBoss
			view.plateOutline.Visible = not isBoss
			local aimed = not down and actor.id == chosenFoe and livingFoes >= 1
			if view.aimTag then
				view.aimTag.Visible = aimed and livingFoes > 1
			end
			if view.minibossTag then
				view.minibossTag.Visible = isMiniboss and not down and not (aimed and livingFoes > 1)
			end
			view.nameLabel.Text = if down then `{shortName(snapshot, actor.id)} DOWN` else shortName(snapshot, actor.id)
			view.nameLabel.TextColor3 = if aimed then Night.GoldHi elseif isMiniboss then Night.GoldHi elseif actor.finisherReady then Colors.Victory elseif active then Colors.Active else Colors.Text
			view.plateOutline.BackgroundColor3 = if aimed then Night.GoldHi
				elseif onFire then Night.Fire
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
				if child:IsA("Frame") then child:Destroy() end
			end
			if not down then
				if intent and intent.targetId == actor.id and actor.team == "Player" then addCallout(view, 1, "TARGETED", Colors.Heavy) end
				if exposure and exposure.exposedFollowUpActorId == actor.id then addCallout(view, 2, "BOOSTED HIT", Colors.Victory, Colors.Ink) end
				if exposure and exposure.targetId == actor.id then addCallout(view, 2, `EXPOSED -{exposure.mitigationPenaltyPp}`, Colors.Victory, Colors.Ink) end
				if onFire then addCallout(view, 3, `ON FIRE {actor.onFireTurnsRemaining}T`, Night.Fire, Colors.Ink) end
				if actor.finisherReady then addCallout(view, 4, "FINISHER!", Colors.Victory, Colors.Ink) end
				if actor.isDefending then addCallout(view, 5, "GUARD", Colors.Guard, Colors.Ink) end
			end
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
			for idx, entry in list do
				if entry.actorId == activeId then activePos = idx; break end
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
		local slotW = math.floor((TURN_BAR_W - 4 - (visibleCount - 1) * 2) / visibleCount)
		local x = 1
		for index = 1, visibleCount do
			local entry = list[index]
			local actor = actors[entry.actorId]
			local isActive = entry.actorId == activeId
			local isEnemy = actor ~= nil and actor.team == "Enemy"
			local fillCol = if isActive then Night.GoldHi elseif isEnemy then Night.Banner else Night.Select
			local textCol = if isActive then Colors.Ink elseif isEnemy then Colors.Heavy else Colors.Text
			local labelText = (if isActive then "> " else "") .. shortName(snapshot, entry.actorId)
			local outline = chip(top.turnBarFill, `Turn{index}`, x, 1, slotW, TURN_BAR_H - 4, labelText, fillCol, textCol)
			outline.BackgroundColor3 = if isActive then Night.Gold else Night.Dock
			table.insert(top.turnChips, outline)
			x += slotW + 2
		end
	end

	local function renderCorners(snapshot: Snapshot)
		local night = snapshot.stageTag == "Night"
		local tag = snapshot.stageTag or "Neutral"
		top.stageLabel.Text = `{STAGE_TEXT[tag] or string.upper(tag)} - T{snapshot.turn}`
		top.stageFill.BackgroundColor3 = if night then Night.Tag else Colors.PanelLight
		top.speedLabel.Text = `{battleSpeed}X`
		top.speedFill.BackgroundColor3 = if battleSpeed > 1 then Night.Gold else Night.Select
		top.speedLabel.TextColor3 = if battleSpeed > 1 then Colors.Ink else Night.GoldHi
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
		local retreat = snapshot.retreatLegality
		top.retreatBox.Visible = callbacks.onRetreat ~= nil and retreat ~= nil and snapshot.outcome == "InProgress"
		if retreat then
			local armed = retreatArmed > os.clock()
			top.retreatLabel.Text = if armed then "SURE?" else "RETREAT"
			top.retreatFill.BackgroundColor3 = if armed then Colors.Heavy elseif retreat.canUse and not busy then Colors.Panel else Colors.Disabled
			top.retreatLabel.TextColor3 = if retreat.canUse and not busy then Colors.Text else Colors.TextDim
		end
		for i, line in ov.fullLogLines do
			local event = snapshot.log[#snapshot.log - FULL_LOG_LINES + i]
			line.Text = if event then `T{event.turn}  {event.message}` else ""
		end
	end

	local function renderBossAndIntent(snapshot: Snapshot, actors: { [string]: Actor })
		local boss: Actor? = nil
		for _, actor in snapshot.actors do
			if actor.team == "Enemy" and actor.enemyTier == "Boss" then boss = actor; break end
		end
		local hasBossBar = boss ~= nil
		bossUi.bossBar.Visible = hasBossBar
		if boss then
			local phaseNum, phaseTotal = snapshot.bossPhase or 1, snapshot.bossPhaseCount or 2
			bossUi.bossPhaseLabel.Text = `PHASE {phaseNum}/{phaseTotal}`
			bossUi.bossNameLabel.Text = string.upper(boss.displayName)
			bossUi.bossHpLabel.Text = `{boss.hp} / {boss.maxHp}`
			bossUi.bossIconLabel.Text = if boss.silhouette then "?" else "B"
			bossUi.setBossHp(if boss.maxHp > 0 then boss.hp / boss.maxHp else 0)
			bossUi.bossPhaseNotch.Visible = phaseTotal > 1 and phaseNum < phaseTotal
		end
		local intent: Intent? = snapshot.enemyIntents[1]
		if intent and snapshot.outcome == "InProgress" then
			local color = if intent.telegraphKind == "Heavy" then Colors.Heavy
				elseif intent.telegraphKind == "Guard" then Night.Shadow
				else Colors.Attack
			bossUi.intentBox.Visible = true
			bossUi.intentBox.Position = Hud.offset(INTENT_X, if hasBossBar then INTENT_BOSS_Y else INTENT_Y)
			local line1, line2 = intentTexts(snapshot, intent)
			bossUi.intentLine1.Text = line1
			bossUi.intentLine1.TextColor3 = if intent.telegraphKind == "Heavy" then Colors.Victory else color
			bossUi.intentLine2.Text = line2
		else
			bossUi.intentBox.Visible = false
		end
		local fade: CombatTypes.StatusView? = nil
		for _, actor in actors do
			if actor.team == "Enemy" then
				for _, status in actor.statuses do
					if status.id == "Fade" then fade = status end
				end
			end
		end
		bossUi.fadeBox.Visible = fade ~= nil and snapshot.outcome == "InProgress"
		if fade then
			local turns = if fade.turnsRemaining then ` {fade.turnsRemaining}T` else ""
			bossUi.fadeLabel.Text = `FADE +20 DODGE{turns}`
		end
	end

	local function showDockBody(which: Frame)
		dockUi.detailBody.Visible = which == dockUi.detailBody
		dockUi.skillsBody.Visible = which == dockUi.skillsBody
		dockUi.beltBody.Visible = which == dockUi.beltBody
		dockUi.targetBody.Visible = which == dockUi.targetBody
		dockUi.centerTitle.Size = Hud.offset(if which == dockUi.targetBody then 118 else 70, 9)
	end

	local function renderCenterDetail(snapshot: Snapshot, moveId: string)
		showDockBody(dockUi.detailBody)
		local option = optionFor(snapshot, moveId)
		dockUi.centerTitle.Text = MOVE_NAME[moveId] or moveId
		if not option then
			dockUi.centerTag.Text = ""
			dockUi.detailText.Text = "Waiting for your turn."
			dockUi.detailOdds.Text = ""
			dockUi.warnBox.Visible = false
			dockUi.useBox.Visible = false
			return
		end
		dockUi.centerTag.Text = slotTag(option)
		dockUi.centerTag.TextColor3 = if option.slot == "BonusPrimary" then Colors.Victory else Colors.Active
		dockUi.detailText.Text = MOVE_BLURB[moveId] or option.label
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
		local usable = option.legality.canUse and not busy
		dockUi.useFill.BackgroundColor3 = if usable then Colors.Button else Colors.Disabled
		dockUi.useLabel.TextColor3 = if usable then Colors.Text else Colors.TextDim
	end

	local function renderSkillsList(snapshot: Snapshot)
		showDockBody(dockUi.skillsBody)
		dockUi.centerTitle.Text = "SKILLS"
		dockUi.centerTag.Text = hoverNote or "PRI - ENDS TURN"
		dockUi.centerTag.TextColor3 = if hoverNote then Colors.Heavy else Colors.Active
		local list = skillOptions(snapshot)
		dockUi.skillsScroll.CanvasSize = UDim2.fromOffset(0, 20 * #list)
		for i, row in dockUi.skillRows do
			local option = list[i]
			row.box.Visible = option ~= nil
			if option then
				local usable = option.legality.canUse and not busy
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
				row.fill.BackgroundColor3 = if finisher then Night.Fire else Night.Dock
				row.box.BackgroundColor3 = if finisher then Colors.Victory elseif usable then Night.Select else Night.Dock
				for c, cell in row.cells do
					cell.TextColor3 = if not usable then Colors.TextDim
						elseif c == 2 then Colors.Guard
						elseif c == 3 then Colors.Victory
						else Colors.Text
				end
				rowActions[row] = function()
					local current = lastSnapshot
					usePrimary(if current then optionFor(current, option.moveId) else nil)
				end
			else
				rowActions[row] = nil :: any
			end
		end
	end

	local function renderBeltGrid(snapshot: Snapshot)
		showDockBody(dockUi.beltBody)
		local belt, limits = snapshot.belt, CombatTypes.Phase2Limits
		dockUi.centerTitle.Text = "BELT - SECONDARY"
		dockUi.centerTag.Text = `CHG {belt.beltChargesRemaining}/{limits.PartyBeltCharges} HEAL {belt.directHealsRemaining}/{limits.DirectHealsPerFight}`
		dockUi.centerTag.TextColor3 = if belt.beltChargesRemaining > 0 then Colors.Active else Colors.Defeat
		for i, tile in dockUi.beltTiles do
			local item = belt.items[i]
			tile.box.Visible = item ~= nil
			if item then
				local usable = item.legality.canUse and not busy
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
		local usable = legality.canUse and not busy
		row.cells[1].Text = text
		row.cells[1].TextColor3 = if usable then Colors.Text else Colors.TextDim
		row.cells[2].Text = if legality.canUse then "> USE" else reasonOf(legality)
		row.cells[2].TextColor3 = if legality.canUse then Colors.Active else Colors.Heavy
		row.box.BackgroundColor3 = if usable then Night.Select else Night.Dock
		rowActions[row] = function()
			if legality.canUse then
				centerMode = "Menu"
				selectedItem = nil
				onUse()
			else
				toast(reasonOf(legality))
			end
		end
	end

	local function renderTargetPicker(snapshot: Snapshot)
		showDockBody(dockUi.targetBody)
		for _, row in dockUi.targetRows do
			row.box.Visible = false
			rowActions[row] = nil :: any
		end
		if centerMode == "ItemTargets" then
			local item: BeltItemView? = nil
			for _, candidate in snapshot.belt.items do
				if candidate.itemId == selectedItem then item = candidate end
			end
			if not item then
				centerMode = "Menu"
				renderBeltGrid(snapshot)
				return
			end
			dockUi.centerTitle.Text = `{string.upper(item.label)} x{item.stock}`
			dockUi.centerTag.Text = ""
			dockUi.centerTag.TextColor3 = Colors.Guard
			dockUi.targetTip.Text = if item.itemId == "UVFlash" then UV_TOOLTIP
				elseif item.legality.canUse then "Pick who gets it:"
				else reasonOf(item.legality)
			dockUi.targetTip.TextColor3 = if item.legality.canUse or item.itemId == "UVFlash" then Colors.Victory else Colors.Heavy
			for i, preview in item.targets do
				local row = dockUi.targetRows[i]
				if not row then break end
				local itemId, targetId = item.itemId, preview.targetId
				local text = if preview.summary ~= "" then `{shortName(snapshot, targetId)}: {preview.summary}` else shortName(snapshot, targetId)
				setTargetRow(row, text, preview.legality, function()
					callbacks.onBeltItem(itemId, targetId)
				end)
			end
		else
			local redirect = snapshot.companion and snapshot.companion.redirect
			if not redirect then
				centerMode = "Menu"
				return
			end
			local limit = CombatTypes.Phase2Limits.CompanionRedirectsPerFight
			dockUi.centerTitle.Text = `REDIRECT {redirect.usesRemaining}/{limit}`
			dockUi.centerTag.Text = ""
			dockUi.centerTag.TextColor3 = Colors.Guard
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
				local recipientId = target.recipientId
				local guard = if target.recipientIsDefending then "GUARDING" else "NOT GUARDING"
				setTargetRow(row, `{shortName(snapshot, recipientId)} ({guard})`, target.legality, function()
					callbacks.onRedirect(intentId, recipientId)
				end)
			end
		end
	end

	local function renderDock(snapshot: Snapshot)
		local actor = activeParty(snapshot)
		local key = if actor then `{snapshot.battleId}:{snapshot.turn}:{actor.id}` else nil
		if key ~= menuActorKey then
			menuActorKey = key
			menu = if actor and canSkip(snapshot) then "Guard" else "Attack"
			centerMode = "Menu"
			selectedItem = nil
			hoverNote = nil
		end

		-- Left menu
		local live = snapshot.outcome == "InProgress"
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
			local usable = actor ~= nil and not busy
			if entry == "Attack" then
				local opt = optionFor(snapshot, "BasicStrike")
				usable = usable and opt ~= nil and opt.legality.canUse
			elseif entry == "Skills" then
				local any = false
				for _, opt in skillOptions(snapshot) do any = any or opt.legality.canUse end
				usable = usable and #snapshot.primaryOptions > 0
				extra = if any then "" else "-"
			elseif entry == "Guard" then
				if skip then text = "SKIP TURN"
				else local opt = optionFor(snapshot, "Defend"); usable = usable and opt ~= nil and opt.legality.canUse end
			else
				extra = `x{snapshot.belt.beltChargesRemaining}`
			end
			view.label.Text = if selected then `> {text}` else `  {text}`
			view.extra.Text = extra
			view.fill.BackgroundColor3 = if selected then Night.Select else Night.Dock
			view.label.TextColor3 = if usable then Colors.Text else Colors.TextDim
			view.extra.TextColor3 = if snapshot.belt.beltChargesRemaining > 0 then Colors.TextDim else Colors.Defeat
		end
		dockUi.qteModeLabel.Text = `QTE: [{QTE_MODE_TEXT[snapshot.qteMode] or snapshot.qteMode}]`
		dockUi.qteModeLabel.TextColor3 = if not busy and not qteActive() and live then Colors.TextDim else Colors.Disabled

		-- Center pane
		if not live then
			showDockBody(dockUi.detailBody)
			dockUi.centerTitle.Text = if snapshot.outcome == "Victory" then "VICTORY"
				elseif snapshot.outcome == "Retreated" then "RETREATED" else "DEFEAT"
			dockUi.centerTag.Text, dockUi.detailOdds.Text = "", ""
			dockUi.detailText.Text = "The fight is over."
			dockUi.warnBox.Visible, dockUi.useBox.Visible = false, false
		elseif centerMode ~= "Menu" then
			renderTargetPicker(snapshot)
		elseif menu == "Attack" then
			renderCenterDetail(snapshot, "BasicStrike")
		elseif menu == "Guard" then
			if skip then
				showDockBody(dockUi.detailBody)
				dockUi.centerTitle.Text, dockUi.centerTag.Text, dockUi.detailOdds.Text = "SKIP TURN", "", ""
				local stunned = false
				if actor then
					for _, st in actor.statuses do stunned = stunned or st.id == "Stun" end
				end
				dockUi.detailText.Text = if stunned
					then "Stunned: no Primary this turn. Use your Secondary, then skip."
					else "No Primary left this turn. Skip to the next fighter."
				dockUi.warnBox.Visible, dockUi.useBox.Visible = false, true
				dockUi.useFill.BackgroundColor3 = if busy then Colors.Disabled else Colors.Button
				dockUi.useLabel.TextColor3 = if busy then Colors.TextDim else Colors.Text
			else
				renderCenterDetail(snapshot, "Defend")
			end
		elseif menu == "Skills" then
			renderSkillsList(snapshot)
		else
			renderBeltGrid(snapshot)
		end

		-- Right pane
		local partyCount, foeCount = 0, 0
		local foes: { Actor }, party: { Actor } = {}, {}
		for _, candidate in snapshot.actors do
			if candidate.team == "Player" then
				if candidate.hp > 0 then partyCount += 1 end
				table.insert(party, candidate)
			else
				if candidate.hp > 0 then foeCount += 1 end
				table.insert(foes, candidate)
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
					row.hp.Text = if down then "DOWN" else `{enemy.hp}/{enemy.maxHp}`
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
				dockUi.foeStatus.Text = if #codes > 0 then table.concat(codes, " ")
					elseif snapshot.stageTag == "Night" then "NIGHT" else ""
			end
			local intent = snapshot.enemyIntents[1]
			dockUi.nextBox.Visible = intent ~= nil and live
			if intent then
				local when = if intent.landingTurn <= snapshot.turn then "NOW" else `T{intent.landingTurn}`
				dockUi.nextLine1.Text = `{string.upper(intent.label)} {when}`
				local who = if intent.targetId == intent.actorId then "SELF" else shortName(snapshot, intent.targetId)
				local power = math.round(intent.estimatedPower)
				dockUi.nextLine2.Text = if power > 0 then `NEXT > {who} PWR {power}` else `NEXT > {who}`
			end
		end

		local companion = snapshot.companion
		for i, view in dockUi.partyViews do
			local member = party[i]
			if member then
				local name = shortName(snapshot, member.id)
				if companion and member.id == companion.actorId then
					name = `{name} [{TACTIC_SHORT[companion.tacticMode] or "?"}]`
				end
				view.name.Text = if member.hp > 0 then name else `{name} DOWN`
				view.name.TextColor3 = if member.id == snapshot.activeActorId then Colors.Active else Colors.Text
				view.hp.Text = `{member.hp}/{member.maxHp}`
				view.setHp(if member.maxHp > 0 then member.hp / member.maxHp else 0)
			else
				view.name.Text, view.hp.Text = "", ""
				view.setHp(0)
			end
		end
		for m, view in dockUi.tacticButtons do
			local current = companion ~= nil and companion.tacticMode == m
			local usable = companion ~= nil and companion.tacticLegality.canUse and not busy
			view.fill.BackgroundColor3 = if current then Colors.Active elseif usable then Colors.Button else Colors.PanelLight
			view.label.TextColor3 = if current then Colors.Ink elseif usable then Colors.Text else Colors.TextDim
		end
		local redirect = companion and companion.redirect
		local limit = CombatTypes.Phase2Limits.CompanionRedirectsPerFight
		if redirect then
			local usable = redirect.legality.canUse and not busy
			dockUi.redirectLabel.Text = `REDIR {redirect.usesRemaining}/{limit}`
			dockUi.redirectFill.BackgroundColor3 = if usable then Night.Select else Colors.Disabled
			dockUi.redirectLabel.TextColor3 = if usable then Colors.Victory else Colors.TextDim
		else
			dockUi.redirectLabel.Text = "REDIR -"
			dockUi.redirectFill.BackgroundColor3 = Colors.Disabled
			dockUi.redirectLabel.TextColor3 = Colors.TextDim
		end
		dockUi.autoBox.Visible = companion ~= nil
		dockUi.autoFill.BackgroundColor3 = if autoCompanion then Colors.Active else Colors.PanelLight
		dockUi.autoLabel.Text = if autoCompanion then "AUTO*" else "AUTO"
		dockUi.autoLabel.TextColor3 = if autoCompanion then Colors.Ink else Colors.TextDim
	end

	local function rerender()
		if lastSnapshot then renderDock(lastSnapshot) end
	end

	-- Wire Dock Events
	for _, entry in MENU_ORDER do
		dockUi.menuViews[entry].button.Activated:Connect(function()
			local snapshot = lastSnapshot
			if busy or not snapshot then return end
			if entry == "Guard" and canSkip(snapshot) then callbacks.onEndTurn(); return end
			if menu == entry and centerMode == "Menu" and (entry == "Attack" or entry == "Guard") then
				usePrimary(optionFor(snapshot, if entry == "Attack" then "BasicStrike" else "Defend"))
				return
			end
			menu, centerMode, selectedItem = entry, "Menu", nil
			rerender()
		end)
	end

	for _, row in dockUi.skillRows do
		row.button.Activated:Connect(function()
			local action = rowActions[row]
			if action and not busy then action() end
		end)
	end
	for _, row in dockUi.targetRows do
		row.button.Activated:Connect(function()
			local action = rowActions[row]
			if action and not busy then action() end
		end)
	end
	dockUi.useButton.Activated:Connect(function()
		local snapshot = lastSnapshot
		if busy or not snapshot then return end
		if menu == "Guard" and canSkip(snapshot) then callbacks.onEndTurn(); return end
		usePrimary(optionFor(snapshot, if menu == "Guard" then "Defend" else "BasicStrike"))
	end)
	for i, tile in dockUi.beltTiles do
		tile.button.Activated:Connect(function()
			local snapshot = lastSnapshot
			local item = snapshot and snapshot.belt.items[i]
			if not item or busy then return end
			centerMode, selectedItem = "ItemTargets", item.itemId
			rerender()
		end)
	end
	dockUi.backButton.Activated:Connect(function()
		centerMode, selectedItem = "Menu", nil
		rerender()
	end)
	for i, row in dockUi.skillRows do
		row.button.MouseEnter:Connect(function()
			local snapshot = lastSnapshot
			local option = snapshot and skillOptions(snapshot)[i]
			if snapshot and option and not option.legality.canUse then
				hoverNote = reasonOf(option.legality)
				renderSkillsList(snapshot)
			end
		end)
		row.button.MouseLeave:Connect(function()
			if hoverNote then hoverNote = nil; rerender() end
		end)
	end
	for _, row in dockUi.foeRows do
		row.button.Activated:Connect(function()
			local snapshot, id = lastSnapshot, row.actorId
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
	dockUi.partyTabButton.Activated:Connect(function() rightTab = "Party"; rerender() end)
	dockUi.foesTabButton.Activated:Connect(function() rightTab = "Foes"; rerender() end)
	for mode, view in dockUi.tacticButtons do
		view.button.Activated:Connect(function()
			local companion = lastSnapshot and lastSnapshot.companion
			if busy or not companion or companion.tacticMode == mode then return end
			if not companion.tacticLegality.canUse then toast(reasonOf(companion.tacticLegality)); return end
			callbacks.onTactic(mode)
		end)
	end
	dockUi.redirectButton.Activated:Connect(function()
		local companion = lastSnapshot and lastSnapshot.companion
		if busy or not companion then return end
		if not companion.redirect then toast("No attack to redirect right now."); return end
		centerMode, selectedItem = "Redirect", nil
		rerender()
	end)
	dockUi.autoButton.Activated:Connect(function()
		autoCompanion = not autoCompanion
		toast(if autoCompanion then "Companion Auto-Turn: ON" else "Companion Auto-Turn: OFF")
		rerender()
	end)
	top.speedButton.Activated:Connect(function()
		speedIndex = (speedIndex % #SPEED_STEPS) + 1
		battleSpeed = SPEED_STEPS[speedIndex]
		if lastSnapshot then renderCorners(lastSnapshot) end
		toast(`Battle Speed: {battleSpeed}X`)
	end)

	-- QTE & Defend Cue
	local function currentCheck(prompt: QtePrompt): (number?, any)
		local index = prompt.nextCheckIndex
		if index == nil then return nil, nil end
		return index, prompt.checks[index]
	end
	local function sendChoice(input: QteInput)
		local snapshot = lastSnapshot
		local prompt = snapshot and snapshot.qtePrompt
		if busy or not prompt or prompt.mode == "Manual" then return end
		local index = currentCheck(prompt)
		if index == nil then return end
		callbacks.onQteInput(prompt.id, index, input)
	end
	for i, view in qteUi.qteChoiceButtons do
		view.button.Activated:Connect(function() sendChoice(QTE_CHOICES[i]) end)
	end
	local lastConfirmKey: string? = nil
	local function sendConfirm()
		local snapshot = lastSnapshot
		local prompt = snapshot and snapshot.qtePrompt
		if busy or not prompt or prompt.mode ~= "Manual" then return end
		local index, check = currentCheck(prompt)
		if index == nil or check == nil then return end
		if workspace:GetServerTimeNow() < check.approachStartsAtServerTime then return end
		local key = `{prompt.id}#{index}`
		if lastConfirmKey == key then return end
		lastConfirmKey = key
		callbacks.onQteInput(prompt.id, index, "Confirm")
	end
	qteUi.confirmCatcher.Activated:Connect(sendConfirm)

	local function triggerDefendCue()
		if not qteUi.defendBox.Visible then return end
		defendToken += 1
		local token = defendToken
		qteUi.defendLabel.Text = "BLOCKED!"
		qteUi.defendFill.BackgroundColor3 = Colors.Guard
		qteUi.defendLabel.TextColor3 = Colors.Ink
		Audio.sfx("Guard")
		task.delay(0.25, function()
			if defendToken == token then qteUi.defendBox.Visible = false end
		end)
	end
	qteUi.defendButton.Activated:Connect(triggerDefendCue)

	local function renderQte(snapshot: Snapshot)
		local prompt = snapshot.qtePrompt
		qteUi.qtePanel.Visible = prompt ~= nil
		local manual = prompt ~= nil and prompt.mode == "Manual"
		qteUi.confirmCatcher.Visible = manual and prompt ~= nil and prompt.nextCheckIndex ~= nil
		if not prompt then return end
		local count = #prompt.checks
		qteUi.qteTitle.Text = if prompt.kind == "HighRiskThreeCheck" then "HIGH-RISK HEAVY  3 CHECKS" else "HEAVY STRIKE TIMING"
		qteUi.qteModeHint.Text = if manual then "CLICK, TAP OR SPACE WHEN THE RINGS MEET" else "UNTIMED CUE: NO CLOCK, MATCH EACH CUE"
		local hits = 0
		for i, box in qteUi.qteChecks do
			box.outline.Visible = i <= count
			if i <= count then
				box.outline.Position = if manual then Hud.offset(6, 21 + (i - 1) * 18)
					else Hud.offset((198 - (count * 40 - 2)) // 2 + (i - 1) * 40, 21)
				local result = prompt.checkResults[i] or "Pending"
				if result == "Hit" then hits += 1 end
				box.fill.BackgroundColor3 = if result == "Hit" then Colors.Active elseif result == "Miss" then Night.Miss else Colors.PanelLight
				box.label.Text = if result == "Hit" then "HIT" elseif result == "Miss" then "MISS" else `{i}`
				box.label.TextColor3 = if result == "Pending" then Colors.Text else Colors.Ink
				box.outline.BackgroundColor3 = if prompt.nextCheckIndex == i then Colors.Victory else Colors.Ink
			end
		end
		local index, check = currentCheck(prompt)
		qteUi.ringArea.Visible, qteUi.ringHint.Visible, qteUi.ringCount.Visible = manual, manual, manual
		qteUi.qtePromptLabel.Visible = not manual
		for _, view in qteUi.qteChoiceButtons do view.box.Visible = not manual end
		if manual then
			qteUi.ringCount.Text = if index then `RING {index}/{count}` else `{hits}/{count} HIT`
			return
		end
		qteUi.qtePromptLabel.Text = if index and check then `{check.prompt}   ({hits}/{count} so far)` else `{hits}/{count}`
		local usable = not busy and index ~= nil
		for i, view in qteUi.qteChoiceButtons do
			local offered = check == nil or table.find(check.choices, QTE_CHOICES[i]) ~= nil
			view.fill.BackgroundColor3 = if usable and offered then Colors.Button else Colors.Disabled
			view.label.TextColor3 = if usable and offered then Colors.Text else Colors.TextDim
		end
	end

	table.insert(connections, RunService.Heartbeat:Connect(function()
		-- Subtle idle bob for standing floating Stands
		local bob = math.round(math.sin(os.clock() * 3.2) * 2)
		for _, view in fighters do
			if view.stand and view.stand.Visible and not view.standBusy then
				view.stand.Position = view.standHome + UDim2.fromOffset(0, bob)
			end
		end
		local snapshot = lastSnapshot
		local prompt = snapshot and snapshot.qtePrompt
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
		if t < starts then
			qteUi.ringTarget.Visible, qteUi.ringApproach.Visible = false, false
			qteUi.ringHint.Text = if index == 1 then "GET READY" else "NEXT..."
			qteUi.ringHint.TextColor3 = Colors.TextDim
			return
		end
		qteUi.ringTarget.Visible, qteUi.ringApproach.Visible = true, true
		local progress = (overlap - t) / math.max(0.001, overlap - starts)
		local size = math.max(RING_MIN * Hud.scale, math.round((RING_TARGET + (RING_START - RING_TARGET) * progress) * Hud.scale))
		qteUi.ringApproach.Size = UDim2.fromOffset(size, size)
		local inWindow = t >= opens and t < closes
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
	end))

	table.insert(connections, UserInputService.InputBegan:Connect(function(input, processed)
		local key = input.KeyCode
		local snapshot = lastSnapshot
		local prompt = snapshot and snapshot.qtePrompt
		if not prompt then
			if key == Enum.KeyCode.Space and UserInputService:GetFocusedTextBox() == nil and qteUi.defendBox.Visible then
				triggerDefendCue()
			end
			return
		end
		if prompt.mode == "Manual" then
			if key == Enum.KeyCode.Space and UserInputService:GetFocusedTextBox() == nil then sendConfirm() end
			return
		end
		if processed then return end
		if key == Enum.KeyCode.A or key == Enum.KeyCode.Left then sendChoice("Left")
		elseif key == Enum.KeyCode.S or key == Enum.KeyCode.Down or key == Enum.KeyCode.Up then sendChoice("Center")
		elseif key == Enum.KeyCode.D or key == Enum.KeyCode.Right then sendChoice("Right") end
	end))

	dockUi.qteModeButton.Activated:Connect(function()
		local snapshot = lastSnapshot
		if busy or not snapshot or snapshot.qtePrompt or snapshot.outcome ~= "InProgress" then return end
		local index = table.find(QTE_MODE_ORDER, snapshot.qteMode) or 0
		callbacks.onQteMode(QTE_MODE_ORDER[index % #QTE_MODE_ORDER + 1])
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
			ov.bannerTitle.Text, ov.bannerTitle.TextColor3 = "RETREATED", Colors.TextDim
			ov.bannerSub.Text = ""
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

	top.retreatButton.Activated:Connect(function()
		local snapshot = lastSnapshot
		local retreat = snapshot and snapshot.retreatLegality
		local onRetreat = callbacks.onRetreat
		if busy or not snapshot or not retreat or not onRetreat or snapshot.outcome ~= "InProgress" then return end
		if not retreat.canUse then toast(reasonOf(retreat)); return end
		if retreatArmed < os.clock() then
			retreatArmed = os.clock() + 2
			toast("Press RETREAT again to leave the fight. No clear rewards.")
			renderCorners(snapshot)
			task.delay(2.05, function()
				if lastSnapshot then renderCorners(lastSnapshot) end
			end)
			return
		end
		retreatArmed = 0
		onRetreat()
	end)
	ov.bannerButton.Activated:Connect(function() if not busy then callbacks.onRestart() end end)
	top.logButton.Activated:Connect(function() ov.fullLog.Visible = true end)
	ov.closeLog.Activated:Connect(function() ov.fullLog.Visible = false end)

	local function playEvents(snapshot: Snapshot, actors: { [string]: Actor }, from: number)
		local bestText, bestColor, bestRank = "", Colors.Text, 0
		local speed = math.max(1, battleSpeed)
		local function offer(rank: number, text: string, color: Color3)
			if rank > bestRank then bestText, bestColor, bestRank = text, color, rank end
		end
		local function schedule(delay: number, work: () -> ())
			if delay <= 0 then work() else task.delay(delay, work) end
		end
		local function animate(actorId: string?, clip: SpriteSheet.Clip, delay: number, standMove: boolean?)
			local view = if actorId then fighters[actorId] else nil
			if not view then return end
			local stand = if standMove then view.stand else nil
			if stand then
				schedule(delay, function()
					if not stand.Parent or not lastSnapshot or lastSnapshot.battleId ~= snapshot.battleId then return end
					view.standAnimation += 1
					local token = view.standAnimation
					view.standBusy = true
					stand.Visible = true
					local moving = not GuiService.ReducedMotionEnabled
					local tweenTime = 0.08 / speed
					if moving then
						TweenService:Create(stand, TweenInfo.new(tweenTime), {
							Position = view.standHome + UDim2.fromOffset(view.standDirection * 22, 0),
						}):Play()
					end
					FighterSprite.play(stand, clip, function()
						if not stand.Parent or view.standAnimation ~= token then return end
						if moving then
							TweenService:Create(stand, TweenInfo.new(tweenTime), { Position = view.standHome }):Play()
							task.wait(tweenTime)
						end
						if not stand.Parent or view.standAnimation ~= token then return end
						stand.Position = view.standHome
						stand.Visible = true
						view.standBusy = false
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
					avatar.pose(if clip == "guard" then "Guard" elseif clip == "hit" then "Hit" else "Strike", 0)
					task.delay(0.22 / speed, function()
						if view.avatarAnimation == token and sprite.Parent then avatar.pose("Idle", 0) end
					end)
					return
				end
				if sprite.Parent then FighterSprite.play(sprite, clip) end
			end)
		end

		local beat = 0
		local lastActor: string? = nil
		local acted: { [string]: boolean } = {}
		local beatStep = TURN_BEAT_SECONDS / speed
		local hitDelay = HIT_DELAY / speed

		for i = from, #snapshot.log do
			local event = snapshot.log[i]
			if event.actorId and event.actorId ~= lastActor
				and (event.kind == "Action" or event.kind == "Damage" or event.kind == "Guard" or event.vfxKey ~= nil) then
				if lastActor ~= nil then
					beat += 1
					table.clear(acted)
				end
				lastActor = event.actorId
				local beatActorId = event.actorId
				schedule(beat * beatStep, function()
					if lastSnapshot and lastSnapshot.battleId == snapshot.battleId then
						renderTurnQueue(snapshot, actors, beatActorId)
					end
				end)
			end
			local baseDelay = beat * beatStep
			local moveInfo = if event.moveId then MoveCatalog.ById[event.moveId] else nil
			local standMove = moveInfo ~= nil and moveInfo.presentationActor == "Stand"
			local sourceView = event.actorId and fighters[event.actorId]
			local targetView = event.targetId and fighters[event.targetId]
			if event.vfxKey and sourceView and targetView then
				local vfxKey = event.vfxKey
				schedule(baseDelay, function()
					if not effectLayer.Parent or not sourceView.root.Parent or not targetView.root.Parent
						or not lastSnapshot or lastSnapshot.battleId ~= snapshot.battleId then return end
					local p1, p2 = sourceView.root.Position, targetView.root.Position
					BattleVfx.play(vfxKey, effectLayer, Vector2.new(p1.X.Offset + 48, p1.Y.Offset + 53),
						Vector2.new(p2.X.Offset + 48, p2.Y.Offset + 53), event.kind == "Damage", hitDelay)
				end)
			elseif (event.kind == "Action" or event.kind == "Damage") and sourceView and targetView and isRangedMove(event.moveId, event.message) then
				schedule(baseDelay, function()
					if not effectLayer.Parent or not sourceView.root.Parent or not targetView.root.Parent then return end
					local p1, p2 = sourceView.root.Position, targetView.root.Position
					spawnProjectile(effectLayer, Vector2.new(p1.X.Offset + 48, p1.Y.Offset + 50),
						Vector2.new(p2.X.Offset + 48, p2.Y.Offset + 50), Night.GoldHi, 0.22 / speed)
				end)
			end
			if event.kind == "Action" and event.actorId and event.moveId ~= "Defend" then
				acted[event.actorId] = true
				animate(event.actorId, event.clipKey or attackClip(event.moveId), baseDelay, standMove)
			elseif event.kind == "Guard" then
				animate(event.actorId, "guard", baseDelay)
				schedule(baseDelay, function() Audio.sfx("Guard") end)
			end
			if event.kind == "Damage" and event.targetId then
				if event.actorId and not acted[event.actorId] then
					acted[event.actorId] = true
					animate(event.actorId, event.clipKey or attackClip(event.moveId), baseDelay, standMove)
				end
				-- Enemy incoming attack telegraph cue on delayed beats
				local sourceActor = if event.actorId then actors[event.actorId] else nil
				if sourceActor and sourceActor.team == "Enemy" and baseDelay > 0.1 then
					local cueAt = math.max(0, baseDelay - 0.50 / speed)
					schedule(cueAt, function()
						if not lastSnapshot or lastSnapshot.battleId ~= snapshot.battleId or lastSnapshot.qtePrompt then return end
						defendToken += 1
						local token = defendToken
						qteUi.defendLabel.Text = "DEFEND! [SPACE]"
						qteUi.defendFill.BackgroundColor3 = Night.Banner
						qteUi.defendLabel.TextColor3 = Night.GoldHi
						qteUi.defendBox.Visible = true
						task.delay(0.55 / speed, function()
							if defendToken == token then qteUi.defendBox.Visible = false end
						end)
					end)
				end
				animate(event.targetId, "hit", baseDelay + hitDelay)
				local clip = event.clipKey or attackClip(event.moveId)
				schedule(baseDelay + hitDelay, function()
					Audio.sfx(if clip == "heavy" or clip == "finisher" then "HeavyHit" else "Hit")
					if targetView and targetView.root.Parent then
						targetView.flash.BackgroundTransparency = 0.35
						task.delay(0.12, function() targetView.flash.BackgroundTransparency = 1 end)
					end
				end)
			elseif event.kind == "Dodged" then
				offer(6, "DODGED!", Colors.Guard); schedule(baseDelay, function() Audio.sfx("Dodge") end)
			elseif event.kind == "FailedQTE_0of3" then
				offer(7, "0/3 MISSED TIMING!", Night.Miss); schedule(baseDelay, function() Audio.sfx("QteMiss") end)
			elseif event.kind == "Interrupt" then offer(5, "INTERRUPTED!", Colors.Active)
			elseif event.kind == "UVCancel" then offer(5, "SHADOW CANCELLED!", Colors.Victory)
			elseif event.kind == "Redirect" then offer(4, "GUARD REDIRECT!", Colors.Guard)
			elseif event.kind == "Action" and event.qteGrade == 3 then offer(3, "PERFECT 3/3!", Colors.Victory)
			elseif event.kind == "Action" and event.qteGrade ~= nil then offer(2, `{event.qteGrade}/3 CHECKS`, Colors.Attack)
			elseif event.kind == "Assist" and event.amount then offer(1, "ASSIST +25%!", Colors.Active) end
		end
		showPop(bestText, bestColor)
		schedule(beat * beatStep + 0.15, function()
			if lastSnapshot and lastSnapshot.battleId == snapshot.battleId then
				renderTurnQueue(lastSnapshot, actorMap(lastSnapshot))
			end
		end)
	end

	local function tryCompanionAuto(snapshot: Snapshot, actors: { [string]: Actor })
		if not autoCompanion or busy or snapshot.outcome ~= "InProgress" or snapshot.qtePrompt then return end
		local active = activeParty(snapshot)
		if not active or active.id == snapshot.playerActorId then return end
		local turnKey = `{snapshot.battleId}:{snapshot.turn}:{active.id}`
		if autoTurnKey == turnKey then return end
		autoTurnKey = turnKey
		task.delay(0.35 / math.max(1, battleSpeed), function()
			local current = lastSnapshot
			if not autoCompanion or busy or current ~= snapshot or current.outcome ~= "InProgress" or current.qtePrompt then return end
			if active.hp / math.max(1, active.maxHp) < 0.30 then
				local def = optionFor(current, "Defend")
				if def and def.legality.canUse then callbacks.onPrimary(def, nil); return end
			end
			local chosenOpt: PrimaryOption? = nil
			for _, opt in skillOptions(current) do
				if opt.legality.canUse then chosenOpt = opt; break end
			end
			if not chosenOpt then chosenOpt = optionFor(current, "BasicStrike") end
			if not chosenOpt or not chosenOpt.legality.canUse then
				if canSkip(current) then callbacks.onEndTurn() end
				return
			end
			local bestTarget: string? = nil
			local bestHp = math.huge
			for _, t in chosenOpt.targets do
				local foe = actors[t.targetId]
				if t.legality.canUse and foe and foe.hp > 0 and foe.hp < bestHp then
					bestHp = foe.hp
					bestTarget = t.targetId
				end
			end
			callbacks.onPrimary(chosenOpt, bestTarget or pickTarget(chosenOpt))
		end)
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
			autoTurnKey = nil
			rightTab = "Foes"
			ov.inspectBox.Visible = false
		end
		lastSnapshot = snapshot

		renderStage(snapshot)
		renderCorners(snapshot)
		renderTurnQueue(snapshot, actors)
		renderBossAndIntent(snapshot, actors)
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

		tryCompanionAuto(snapshot, actors)

		local waves = snapshot.waveCount
		if sameBattle and previous and waves and waves > 1 and (snapshot.waveIndex or 1) > (previous.waveIndex or 1) then
			chosenFoe = nil
			waveToken += 1
			local token = waveToken
			local isCastle = snapshot.bossPhaseCount ~= nil and snapshot.bossPhaseCount > 1
			ov.waveTitle.Text = if isCastle then `PHASE {snapshot.bossPhase or snapshot.waveIndex}/{snapshot.bossPhaseCount}`
				else `WAVE {snapshot.waveIndex}/{waves}`
			local names: { string } = {}
			for _, a in snapshot.actors do
				if a.team == "Enemy" and a.hp > 0 then
					table.insert(names, if isCastle then string.upper(a.displayName) else shortName(snapshot, a.id))
				end
			end
			ov.waveSub.Text = if isCastle then (if #names > 0 then `{names[1]} powers up!` else "Phase 2 begins!")
				elseif #names > 0 then table.concat(names, ", ") .. " step in." else ""
			ov.waveBanner.Visible = true
			task.delay(1.8, function()
				if waveToken == token then ov.waveBanner.Visible = false end
			end)
		end

		ov.nightSub.Text = if snapshot.blackSabbathStep then "Black Sabbath hunts in the shadows." else "This fight takes place at night."
		if snapshot.stageTag == "Night" and nightShownFor ~= snapshot.battleId then
			nightShownFor = snapshot.battleId
			ov.nightBanner.Visible = true
			task.delay(2.2, function() ov.nightBanner.Visible = false end)
		end
	end

	function self.setBusy(_self: CombatHudV2, value: boolean)
		busy = value
		if lastSnapshot then renderDock(lastSnapshot); renderQte(lastSnapshot) end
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
		for _, connection in connections do connection:Disconnect() end
		screenGui:ClearAllChildren()
	end

	return self
end

return CombatHudV2
