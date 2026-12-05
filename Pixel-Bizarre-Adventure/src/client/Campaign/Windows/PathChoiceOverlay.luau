--!strict
-- Full-Screen 640x360 Pixel Lineage Real-Battle Expedition Screen:
--   * Step 1..N-1: CHOOSE YOUR PATH (Grunt Patrol, Peddler's Wagon / Supply Cache,
--     or High-Risk Fight / Rare Enemy Stand User: N'Doul & Geb!).
--   * Peddler's Wagon / Supply Cache opens an interactive buy/heal/buff modal
--     with "ON TO BATTLE!" launching a REAL server turn-based fight.
--   * Final Step: Launches the Flag/Dungeon Boss on the server (`StartNode`).
--   * Persists live HP ratio, Resolve, and Run Loot across mid-run step fights!

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local HubTypes = require(ReplicatedStorage.Shared.Contracts.HubTypes)
local PixelUi = require(script.Parent.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local WindowKit = require(script.Parent.WindowKit)
local LevelFrame = require(script.Parent.LevelFrame)
local PartArt = require(script.Parent.PartArt)

local Colors = WindowKit.Colors
local PathChoiceOverlay = {}

export type StepKind = "Grunt" | "HardFight" | "RareStand"
export type LaunchRequest = {
	stepKind: StepKind?,
	carryHpRatio: number,
	carryResolve: number,
}

export type RunState = {
	act: number,
	nodeId: string,
	nodeLabel: string,
	part: number,
	playOptionId: string,
	tormentLevel: number,
	step: number,
	totalSteps: number,
	hpRatio: number,
	resolve: number,
	lootYen: number,
	lootItems: number,
	rareStandUsed: boolean,
}

local activeRun: RunState? = nil
local nextFlagCarryResolve: number = 0

function PathChoiceOverlay.hasActiveRun(act: number): boolean
	return activeRun ~= nil and activeRun.act == act
end

function PathChoiceOverlay.advanceFromResult(yenEarned: number, itemsCount: number, hpRatio: number?, resolve: number?)
	local run = activeRun
	if not run then return end
	run.step = math.min(run.totalSteps, run.step + 1)
	if hpRatio then run.hpRatio = math.clamp(hpRatio, 0.1, 1) end
	if resolve then run.resolve = math.clamp(resolve, 0, 100) end
	run.lootYen += yenEarned
	run.lootItems += itemsCount
end

function PathChoiceOverlay.setCarryResolve(resolve: number)
	nextFlagCarryResolve = math.clamp(resolve, 0, 100)
	if activeRun then
		activeRun.resolve = nextFlagCarryResolve
	end
end

function PathChoiceOverlay.clearRun()
	activeRun = nil
end

local function makeThumb(parent: Instance, style: "Grunt" | "Cache" | "Hard" | "Rare" | "Boss"): Frame
	local box = WindowKit.inset(parent, "Thumb", 6, 6, 86, 48, Color3.fromHex("#192238"), Colors.Ink)
	box.ClipsDescendants = true
	if style == "Cache" then
		box.BackgroundColor3 = Color3.fromHex("#25364a")
		WindowKit.frame(box, "Sky", 0, 0, 86, 26, Color3.fromHex("#375a78"))
		WindowKit.frame(box, "Ground", 0, 26, 86, 22, Color3.fromHex("#4a6e3e"))
		WindowKit.frame(box, "Wagon", 24, 18, 38, 16, Color3.fromHex("#8c582b"))
		WindowKit.frame(box, "Top", 22, 12, 42, 7, Colors.Gold)
		WindowKit.frame(box, "W1", 28, 33, 8, 8, Colors.Ink)
		WindowKit.frame(box, "W2", 50, 33, 8, 8, Colors.Ink)
	elseif style == "Rare" then
		box.BackgroundColor3 = Color3.fromHex("#2d1740")
		WindowKit.frame(box, "Sand", 0, 28, 86, 20, Color3.fromHex("#9c7848"))
		WindowKit.frame(box, "Geb", 30, 14, 24, 18, Color3.fromHex("#38b6ff"))
		WindowKit.label(box, "Tag", 0, 2, 86, 12, "! STAND USER !", MenuKit.TINY, Color3.fromHex("#ff6fe0"), Enum.TextXAlignment.Center)
	elseif style == "Hard" or style == "Boss" then
		box.BackgroundColor3 = Color3.fromHex("#381526")
		WindowKit.frame(box, "Ground", 0, 30, 86, 18, Color3.fromHex("#281322"))
		WindowKit.frame(box, "Foe1", 24, 14, 14, 20, Colors.Crimson)
		WindowKit.frame(box, "Foe2", 46, 10, 16, 24, Colors.Gold)
	else
		box.BackgroundColor3 = Color3.fromHex("#222b44")
		WindowKit.frame(box, "Ground", 0, 30, 86, 18, Color3.fromHex("#3b445e"))
		WindowKit.frame(box, "Hero", 16, 16, 12, 18, Colors.Emerald)
		WindowKit.frame(box, "Punk", 54, 16, 12, 18, Colors.Crimson)
	end
	return box
end

export type OpenOptions = {
	snapshot: HubTypes.CampaignSnapshot,
	act: number,
	part: number,
	nodeId: string,
	nodeLabel: string,
	playOptionId: string,
	tormentLevel: number,
	carryResolve: number?,
	onLaunch: (req: LaunchRequest) -> (),
	onInspectBuild: () -> (),
	onCancel: () -> (),
	toast: (msg: string) -> (),
}

function PathChoiceOverlay.open(layer: Frame, opts: OpenOptions): { destroy: () -> () }
	local isDungeon = string.sub(opts.nodeId, 1, 1) == "D"
	local totalSteps = if isDungeon then 4 else 3
	if not activeRun or activeRun.act ~= opts.act or activeRun.nodeId ~= opts.nodeId then
		local carryRes = opts.carryResolve or nextFlagCarryResolve
		nextFlagCarryResolve = 0
		activeRun = {
			act = opts.act, nodeId = opts.nodeId, nodeLabel = opts.nodeLabel, part = opts.part,
			playOptionId = opts.playOptionId, tormentLevel = opts.tormentLevel,
			step = 1, totalSteps = totalSteps,
			hpRatio = 1, resolve = carryRes,
			lootYen = 0, lootItems = 0, rareStandUsed = false,
		}
	end
	local run = assert(activeRun)
	run.playOptionId = opts.playOptionId
	run.tormentLevel = opts.tormentLevel

	local root = WindowKit.frame(layer, "ExpeditionScreen", 0, 0, WindowKit.W, WindowKit.H, Colors.Backdrop)
	root.ZIndex = 40
	root.Active = true

	-- Part backdrop art subtly faded behind full expedition UI
	local bgArt = WindowKit.image(root, "PartBg", 0, 0, WindowKit.W, WindowKit.H, PartArt.thumbnail(opts.part) or "")
	bgArt.ScaleType = Enum.ScaleType.Crop
	bgArt.ImageTransparency = 0.72
	bgArt.ZIndex = 40
	local bgVeil = WindowKit.frame(root, "Veil", 0, 0, WindowKit.W, WindowKit.H, Color3.fromHex("#0d081a"))
	bgVeil.BackgroundTransparency = 0.28
	bgVeil.ZIndex = 41

	-- Top Header
	local header = WindowKit.inset(root, "TopHeader", 8, 6, WindowKit.W - 16, 28, Colors.PanelDark, Colors.Gold)
	header.ZIndex = 42
	WindowKit.label(header, "Sign", 8, 4, 240, 20, string.upper(`{opts.nodeId} · {opts.nodeLabel}`), MenuKit.SMALL, Colors.GoldHi).ZIndex = 43
	local stepLbl = WindowKit.label(header, "Step", 248, 4, 150, 20, `STEP {run.step} / {run.totalSteps}`, MenuKit.TEXT, Colors.Cyan, Enum.TextXAlignment.Center)
	stepLbl.ZIndex = 43
	local tBadge = WindowKit.label(header, "Torment", 402, 4, 150, 20,
		if run.tormentLevel > 0 then `TORMENT {run.tormentLevel}` else "STANDARD",
		MenuKit.TINY, if run.tormentLevel > 0 then Colors.Crimson else Colors.Emerald, Enum.TextXAlignment.Right)
	tBadge.ZIndex = 43
	local retreatBtn = WindowKit.button(header, "BackMap", WindowKit.W - 76, 4, 54, 18, "< MAP", "Danger", MenuKit.TINY)
	retreatBtn.frame.ZIndex = 45
	retreatBtn.button.Activated:Connect(function()
		PathChoiceOverlay.clearRun()
		opts.onCancel()
	end)

	-- Left Sidebar: Clickable Party Character Card, Persistent HP, Resolve, Loot
	local side = MenuKit.panel(root, "PartySidebar", 8, 40, 148, 312, "EXPEDITION PARTY").frame
	side.ZIndex = 42
	local char = opts.snapshot.character
	local portBox = WindowKit.inset(side, "CharBox", 8, 28, 132, 54, Colors.PanelMid, Colors.Gold)
	portBox.ZIndex = 43
	local av = WindowKit.frame(portBox, "Av", 6, 9, 36, 36, Colors.PanelDark)
	av.ZIndex = 44
	LevelFrame.apply(av, char.level, 14)
	local pName = if Players.LocalPlayer then Players.LocalPlayer.DisplayName else "YOU"
	WindowKit.label(portBox, "PName", 48, 6, 78, 14, string.upper(string.sub(pName, 1, 11)), MenuKit.SMALL, Colors.GoldHi).ZIndex = 44
	WindowKit.label(portBox, "PLv", 48, 22, 78, 12, `LV {char.level}`, MenuKit.TINY, Colors.Cyan).ZIndex = 44
	WindowKit.label(portBox, "InspectHint", 48, 35, 78, 12, "CLICK: GEAR", MenuKit.TINY, Colors.Muted).ZIndex = 44
	local charClick = PixelUi.button(portBox, "OpenChar", 0, 0, 132, 54, "")
	charClick.ZIndex = 46
	charClick.Activated:Connect(opts.onInspectBuild)

	-- Persistent HP Bar
	WindowKit.label(side, "HpHdr", 10, 92, 128, 12, `PARTY HP ({math.round(run.hpRatio * 100)}%)`, MenuKit.TINY, Colors.Text).ZIndex = 43
	local hpBack = WindowKit.inset(side, "HpBack", 10, 106, 128, 12, Color3.fromHex("#30101b"), Colors.Ink)
	hpBack.ZIndex = 43
	local hpFill = WindowKit.frame(hpBack, "Fill", 1, 1, math.max(4, math.round(126 * run.hpRatio)), 10, Colors.Emerald)
	hpFill.ZIndex = 44
	-- Persistent Resolve Bar
	WindowKit.label(side, "ResHdr", 10, 126, 128, 12, `RESOLVE ({run.resolve}%)`, MenuKit.TINY, Color3.fromHex("#e88cff")).ZIndex = 43
	local resBack = WindowKit.inset(side, "ResBack", 10, 140, 128, 10, Color3.fromHex("#251238"), Colors.Ink)
	resBack.ZIndex = 43
	local resFill = WindowKit.frame(resBack, "Fill", 1, 1, math.max(2, math.round(126 * (run.resolve / 100))), 8, Color3.fromHex("#e066ff"))
	resFill.ZIndex = 44

	-- Run Loot
	local lootBox = WindowKit.inset(side, "RunLoot", 10, 162, 128, 86, Colors.Row, Colors.RowEdge)
	lootBox.ZIndex = 43
	WindowKit.label(lootBox, "LHdr", 6, 4, 116, 12, "RUN LOOT", MenuKit.TINY, Colors.GoldHi).ZIndex = 44
	WindowKit.label(lootBox, "LYen", 6, 22, 116, 14, `YEN EARNED: +{run.lootYen}`, MenuKit.TINY, Colors.Gold).ZIndex = 44
	WindowKit.label(lootBox, "LItem", 6, 40, 116, 14, `ITEMS FOUND: {run.lootItems}`, MenuKit.TINY, Colors.Cyan).ZIndex = 44
	WindowKit.label(lootBox, "Purse", 6, 62, 116, 14, `WALLET: {char.yen} YEN`, MenuKit.TINY, Colors.Muted).ZIndex = 44

	local function refreshBars()
		local hpTitle = side:FindFirstChild("HpHdr") :: TextLabel?
		if hpTitle then hpTitle.Text = `PARTY HP ({math.round(run.hpRatio * 100)}%)` end
		hpFill.Size = UDim2.fromOffset(math.max(4, math.round(126 * run.hpRatio)), 10)
		local resTitle = side:FindFirstChild("ResHdr") :: TextLabel?
		if resTitle then resTitle.Text = `RESOLVE ({run.resolve}%)` end
		resFill.Size = UDim2.fromOffset(math.max(2, math.round(126 * (run.resolve / 100))), 8)
	end

	-- Main Pane
	local main = MenuKit.panel(root, "PathPane", 164, 40, 468, 312, if run.step >= run.totalSteps then "FINAL CONFRONTATION" else "CHOOSE YOUR PATH").frame
	main.ZIndex = 42

	-- Rare Stand User encounter dramatic alert banner (overlay over main pane)
	local standBanner = WindowKit.inset(root, "RareStandAlert", 100, 112, 440, 136, Color3.fromHex("#1e0a36"), Color3.fromHex("#ff6fe0"))
	standBanner.ZIndex = 55
	standBanner.Visible = false
	WindowKit.label(standBanner, "Tag", 0, 14, 440, 20, "!! RARE STAND USER ENCOUNTERED !!", MenuKit.TITLE, Color3.fromHex("#ff6fe0"), Enum.TextXAlignment.Center).ZIndex = 56
	WindowKit.label(standBanner, "Who", 0, 46, 440, 20, "N'DOUL & GEB BLOCK YOUR PATH!", MenuKit.TEXT, Colors.GoldHi, Enum.TextXAlignment.Center).ZIndex = 56
	WindowKit.label(standBanner, "Sub", 0, 74, 440, 14, "PREPARE FOR REAL-TIME WATER STRIKES...", MenuKit.SMALL, Colors.Text, Enum.TextXAlignment.Center).ZIndex = 56

	-- Peddler's Wagon / Supply Cache Interactive Modal
	local shopModal = WindowKit.inset(root, "WagonModal", 180, 62, 436, 268, Colors.PanelDark, Colors.Gold)
	shopModal.ZIndex = 50
	shopModal.Visible = false
	WindowKit.label(shopModal, "STitle", 12, 10, 412, 20, "PEDDLER'S WAGON  ·  SUPPLY CACHE", MenuKit.TEXT, Colors.GoldHi, Enum.TextXAlignment.Center).ZIndex = 51
	WindowKit.label(shopModal, "SSub", 12, 32, 412, 16, "Patch up or boost Resolve before the next fight!", MenuKit.SMALL, Colors.Muted, Enum.TextXAlignment.Center).ZIndex = 51
	local usedCacheHere = false
	local function cacheChoice(name: string, yy: number, title: string, desc: string, actFn: () -> ())
		local row = WindowKit.inset(shopModal, name, 14, yy, 408, 44, Colors.Row, Colors.RowEdge)
		row.ZIndex = 51
		WindowKit.label(row, "T", 8, 5, 290, 14, title, MenuKit.SMALL, Colors.GoldHi).ZIndex = 52
		WindowKit.label(row, "D", 8, 22, 290, 14, desc, MenuKit.TINY, Colors.Text).ZIndex = 52
		local pick = WindowKit.button(row, "Take", 304, 8, 96, 26, "SELECT", "Primary", MenuKit.TINY)
		pick.frame.ZIndex = 53
		pick.button.Activated:Connect(function()
			if usedCacheHere then
				opts.toast("Already resupplied at this Wagon — press ON TO BATTLE!")
				return
			end
			usedCacheHere = true
			actFn()
			refreshBars()
			pick.setStyle("Gold")
			pick.setText("APPLIED!")
		end)
	end
	cacheChoice("C1", 58, "EMERGENCY FIELD BANDAGE (+35% HP)", "Restores party health for the remainder of this Flag.", function()
		run.hpRatio = math.min(1, run.hpRatio + 0.35)
		opts.toast("Patched up (+35% HP)! Ready for battle.")
	end)
	cacheChoice("C2", 110, "BREATH & STAND FOCUS (+40% RESOLVE)", "Carry +40% Resolve directly into the next clash.", function()
		run.resolve = math.min(100, run.resolve + 40)
		opts.toast("+40% Resolve charged!")
	end)
	cacheChoice("C3", 162, "BALANCED RATIONS (+20% HP & +20% RESOLVE)", "A steady mix of health recovery and Stand momentum.", function()
		run.hpRatio = math.min(1, run.hpRatio + 0.20)
		run.resolve = math.min(100, run.resolve + 20)
		opts.toast("+20% HP & +20% Resolve!")
	end)
	local toBattleBtn = WindowKit.button(shopModal, "OnToBattle", 118, 218, 200, 34, "ON TO BATTLE!", "Gold", MenuKit.TEXT)
	toBattleBtn.frame.ZIndex = 53
	toBattleBtn.button.Activated:Connect(function()
		shopModal.Visible = false
		opts.onLaunch({ stepKind = "Grunt", carryHpRatio = run.hpRatio, carryResolve = run.resolve })
	end)

	local function addPathCard(idx: number, title: string, desc: string, stars: string, rewardText: string, style: "Grunt" | "Cache" | "Hard" | "Rare" | "Boss", onClick: () -> ())
		local y = 28 + (idx - 1) * 90
		local card = WindowKit.inset(main, `PathCard{idx}`, 12, y, 444, 80, Colors.Row, if style == "Rare" or style == "Boss" then Colors.Gold else Colors.RowEdge)
		card.ZIndex = 43
		local thumb = makeThumb(card, style)
		thumb.Position = UDim2.fromOffset(8, 14)
		thumb.ZIndex = 44
		WindowKit.label(card, "Title", 104, 8, 240, 16, title, MenuKit.SMALL, if style == "Rare" then Color3.fromHex("#ff6fe0") elseif style == "Boss" then Colors.GoldHi else Colors.Text).ZIndex = 44
		local dLbl = WindowKit.label(card, "Desc", 104, 26, 240, 30, desc, MenuKit.TINY, Colors.Muted)
		dLbl.TextWrapped = true
		dLbl.ZIndex = 44
		WindowKit.label(card, "Danger", 104, 58, 120, 12, stars, MenuKit.TINY, Colors.Gold).ZIndex = 44
		WindowKit.label(card, "Rew", 224, 58, 130, 12, rewardText, MenuKit.TINY, Colors.Emerald).ZIndex = 44
		local go = WindowKit.button(card, "Go", 352, 22, 82, 34, if style == "Cache" then "OPEN" else "FIGHT!", if style == "Boss" or style == "Rare" then "Gold" else "Primary", MenuKit.SMALL)
		go.frame.ZIndex = 45
		go.button.Activated:Connect(onClick)
	end

	if run.step >= run.totalSteps then
		addPathCard(1, `BOSS STAGE: {string.upper(opts.nodeLabel)}`, "Reach the heart of this stop and claim your clear & item drops!", "★★★ DANGER", "FULL CLEAR + DROPS", "Boss", function()
			opts.onLaunch({ stepKind = nil, carryHpRatio = run.hpRatio, carryResolve = run.resolve })
		end)
	else
		-- Rare Stand User encounter: 100% on Part 1/3 opener steps (F1/F2), rare chance afterwards!
		local forceIntroRare = (opts.act == 1 and (opts.nodeId == "F1" or opts.nodeId == "F2") and not run.rareStandUsed and run.step == 2)
		local rollRare = forceIntroRare or (not run.rareStandUsed and math.random() < 0.22)
		addPathCard(1, "PATROL: STAND-AWAKENED GRUNT", "Engage a street patrol head-on in turn-based combat.", "★☆☆ EASY", "+10 YEN · DROP CHANCE", "Grunt", function()
			opts.onLaunch({ stepKind = "Grunt", carryHpRatio = run.hpRatio, carryResolve = run.resolve })
		end)
		addPathCard(2, "PEDDLER'S WAGON  (SUPPLY & SKIRMISH)", "Heal up or charge Resolve at the wagon, then fight ahead!", "★★☆ CACHE", "HEAL / RESOLVE + FIGHT", "Cache", function()
			usedCacheHere = false
			shopModal.Visible = true
		end)
		if rollRare then
			addPathCard(3, "AMBUSH: ENEMY STAND USER!", "N'Doul & Geb await with sniper water strikes & bonus loot!", "★★★ RARE EVENT", "+24 YEN · RARE DROP!", "Rare", function()
				run.rareStandUsed = true
				standBanner.Visible = true
				task.delay(1.15, function()
					if root.Parent then
						standBanner.Visible = false
						opts.onLaunch({ stepKind = "RareStand", carryHpRatio = run.hpRatio, carryResolve = run.resolve })
					end
				end)
			end)
		else
			addPathCard(3, "HIGH-RISK SQUAD CLASH", "Two Stand-backed enforcers block the shortcut.", "★★★ HARD", "+18 YEN · HIGH DROP", "Hard", function()
				opts.onLaunch({ stepKind = "HardFight", carryHpRatio = run.hpRatio, carryResolve = run.resolve })
			end)
		end
	end

	return {
		destroy = function()
			if root.Parent then root:Destroy() end
		end,
	}
end

return PathChoiceOverlay
