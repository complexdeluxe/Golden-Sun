--!strict
-- Full-Screen Pixel Lineage Multi-Step Expedition Screen!
-- Replaces the old cramped 2-column popup with a true full-viewport expedition:
--   - Left Sidebar: Party members + HP bars, Character/Gear inspect, Return Home
--   - Top Strip: Location sign banner, STEP X / 3 (Flags) or STEP X / 4 (Dungeons), Difficulty pill, Run Loot
--   - Center: 3 wide horizontal Pixel Lineage Path Cards with mini scene thumbnail,
--     flavor text, and Danger / Reward stars. Clicking a card commits IMMEDIATELY
--     (no redundant side preview, no backing out!):
--       * GRUNT FIGHT / HARDER FIGHT: a fight with a preface banner that changes
--         it, and a Possible Drops line on Flags. With onStepFight the host runs
--         the real battle; otherwise a quick tactical clash resolves it. Either
--         way a compact VICTORY! popup (XP, Yen, loot) leads back here.
--       * SUPPLY CACHE PEDDLER: an interactive shop that spends run Yen
--       * RARE EVENT (sometimes): a one-off choice with a big payoff
--       * Final Step launches the real server battle (Boss on Dungeons!)
--   - Sidebar: CHARACTER / GEAR mid-run and the Solo / Multiplayer entry hook.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local MapTypes = require(ReplicatedStorage.Shared.Contracts.MapTypes)
local PixelUi = require(script.Parent.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local WindowKit = require(script.Parent.WindowKit)
local LevelFrame = require(script.Parent.LevelFrame)
local DifficultyModal = require(script.Parent.DifficultyModal)

local Colors = MenuKit.Colors

local PathChoiceOverlay = {}

export type Difficulty = "Normal" | "Hard" | "Extreme"

export type PathOption = {
	id: string,
	kind: "Battle" | "Event" | "Ambush" | "Treasure" | "Boss" | "Shop" | "Rare",
	title: string,
	subtitle: string,
	-- Banner that changes the fight (fight cards only).
	preface: string?,
	-- Possible Drops preview (Flags).
	drops: { string }?,
	serverPath: MapTypes.FlagPath?,
	danger: number,
	reward: number,
	thumbTint: Color3,
	skyTint: Color3,
}

export type Options = {
	nodeId: string?,
	nodeLabel: string,
	foeName: string,
	part: number?,
	playerName: string?,
	playerLevel: number?,
	partyLabels: { string }?,
	stageAsset: string?,
	difficulty: Difficulty,
	runMode: ("Solo" | "Party")?,
	pathCount: number?,
	torment: number?,
	-- Server-backed FlagRun state + actions:
	flagRun: MapTypes.FlagRunView?,
	onChooseFlagPath: ((path: MapTypes.FlagPath, supply: MapTypes.SupplyChoice?) -> ())?,
	onContinueNext: (() -> ())?,
	onHostLobby: (() -> ())?,
	onBattle: ((runBonusYen: number, runBuffNote: string?) -> ())?,
	onClose: () -> (),
	onCharacter: (() -> ())?,
	onRunMode: ((mode: "Solo" | "Party") -> ())?,
}

export type Handle = {
	updateRun: (run: MapTypes.FlagRunView) -> (),
	destroy: () -> (),
}

local function starBar(count: number): string
	local n = math.clamp(count, 1, 5)
	return string.rep("★", n) .. string.rep("☆", 5 - n)
end

-- Stage-themed enemy pool pulling earlier flag enemies into dungeons!
local function skirmishFoeFor(part: number, nodeId: string, foeName: string): string
	if part == 1 then
		if nodeId == "D1" then
			local pool = { "Street Thug", "Ogre Street Lookout", "Tattoo", "Rare: Jack the Ripper" }
			return pool[math.random(1, #pool)]
		elseif nodeId == "F2" then
			local pool = { "Street Thug", "Night Alley Knifeman", "Rare: Jack the Ripper & Tattoo" }
			return pool[math.random(1, #pool)]
		elseif nodeId == "F3" or nodeId == "F4" then
			local pool = { "Police Officer", "Imposter Police", "Organized Crime Member", "Weak Zombie" }
			return pool[math.random(1, #pool)]
		elseif nodeId == "D2" then
			local pool = { "Weak Zombie", "Undead Police Officer", "Ceiling Zombie", "Estate Straggler" }
			return pool[math.random(1, #pool)]
		end
	end
	return foeName ~= "" and foeName or "District Patrol"
end

-- Banners that change a mid-run fight.
local PREFACES = {
	"AMBUSH! The foes strike first this fight.",
	"THICK FOG: defence rings are a little tighter.",
	"HIGH GROUND: you deal +10% damage this fight.",
	"NIGHTFALL: Stand users hit harder after dark.",
	"CROWDED STREET: an extra grunt joins the squad.",
	"WINDED: you start this fight at 85% HP.",
}

local function dropNames(nodeId: string, part: number, foeName: string, harder: boolean, torment: number?): { string }
	local pool = DifficultyModal.possibleItems(nodeId, part, foeName, if harder then "Hard" else "Normal", torment)
	local names: { string } = {}
	local from = if harder then math.max(2, #pool - 3) else 2
	for i = from, math.min(#pool, from + 2) do
		table.insert(names, `{pool[i].name} {pool[i].ratePct}%`)
	end
	return names
end

local function generateStepCards(stepIdx: number, totalSteps: number, part: number, nodeId: string, nodeLabel: string, foeName: string, isDungeon: boolean, torment: number?): { PathOption }
	-- Final step: Boss / District Guardian commitment!
	if stepIdx >= totalSteps then
		local bossLabel = if foeName ~= "" then foeName else "District Guardian"
		return {
			{
				id = "final_direct",
				kind = "Boss",
				title = if isDungeon then `BOSS: {string.upper(bossLabel)}` else `FINAL CLASH: {string.upper(bossLabel)}`,
				subtitle = `Confront {bossLabel} head-on at {nodeLabel}. Full loot & clear reward await.`,
				danger = if isDungeon then 5 else 4,
				reward = if isDungeon then 5 else 4,
				thumbTint = Color3.fromRGB(148, 36, 56),
				skyTint = Color3.fromRGB(48, 18, 42),
			},
			{
				id = "final_flank",
				kind = "Boss",
				title = `AMBUSH {string.upper(bossLabel)}`,
				subtitle = `Circle around the rooftops of {nodeLabel} to catch {bossLabel}'s squad off-guard.`,
				danger = 4,
				reward = 5,
				thumbTint = Color3.fromRGB(168, 92, 34),
				skyTint = Color3.fromRGB(36, 22, 52),
			},
		}
	end

	local foeA = skirmishFoeFor(part, nodeId, foeName)
	local foeB = skirmishFoeFor(part, nodeId, foeName)
	local isFlag = not isDungeon
	local cards: { PathOption } = {
		{
			id = `grunt_{stepIdx}`,
			kind = "Battle",
			title = `GRUNT FIGHT: {string.upper(foeA)}`,
			subtitle = `A squad patrols {nodeLabel}. A fair fight for Yen and XP.`,
			preface = PREFACES[math.random(1, #PREFACES)],
			drops = if isFlag then dropNames(nodeId, part, foeName, false, torment) else nil,
			danger = math.min(5, 1 + stepIdx),
			reward = math.min(5, 2 + stepIdx),
			thumbTint = Color3.fromRGB(82, 54, 118),
			skyTint = Color3.fromRGB(32, 24, 62),
		},
		{
			id = `harder_{stepIdx}`,
			kind = "Ambush",
			title = `HARDER FIGHT: {string.upper(foeB)}`,
			subtitle = `Tougher foes guard a shortcut through {nodeLabel}. More Yen and better drop odds.`,
			preface = PREFACES[math.random(1, #PREFACES)],
			drops = if isFlag then dropNames(nodeId, part, foeName, true, torment) else nil,
			danger = math.min(5, 3 + stepIdx),
			reward = math.min(5, 4 + (stepIdx // 2)),
			thumbTint = Color3.fromRGB(134, 48, 42),
			skyTint = Color3.fromRGB(46, 20, 34),
		},
		{
			id = `peddler_{stepIdx}`,
			kind = "Shop",
			title = "SUPPLY CACHE PEDDLER",
			subtitle = `A Speedwagon Foundation peddler sets up shop beside {nodeLabel}. Spend run Yen on supplies.`,
			danger = 1,
			reward = 2,
			thumbTint = Color3.fromRGB(44, 112, 92),
			skyTint = Color3.fromRGB(22, 46, 54),
		},
	}
	-- Rare Events only turn up sometimes.
	if math.random() < 0.3 then
		local rareCard: PathOption = {
			id = `rare_{stepIdx}`,
			kind = "Rare",
			title = "RARE EVENT: A STAND ARROW",
			subtitle = "Something glints in the rubble. An Arrow, still sharp. Fortune favours the bold.",
			danger = 2,
			reward = 5,
			thumbTint = Color3.fromRGB(168, 120, 34),
			skyTint = Color3.fromRGB(52, 36, 18),
		}
		table.insert(cards, rareCard)
	end
	return cards
end

function PathChoiceOverlay.open(layer: Frame, options: Options): Handle
	local nodeId = options.nodeId or "F1"
	local part = options.part or 1
	local isDungeon = string.sub(nodeId, 1, 1) == "D"
	local totalSteps = if isDungeon then 4 else 3
	local stepIdx = 1
	local runYen = 0
	local runBuff: string? = nil
	local activeRun: MapTypes.FlagRunView? = options.flagRun
	local alive = true

	-- Full-viewport landscape Pixel Lineage container (640 x 360 full screen, ZERO purple side pillarboxes!)
	local root = WindowKit.frame(layer, "ExpeditionFullScreen", 0, 0, WindowKit.W, WindowKit.H, Color3.fromRGB(22, 18, 38))
	root.Active = true
	root.ZIndex = 50

	-- Scenic landscape backdrop (stage art if uploaded, else sunset sky + grass path like Pixel Lineage)
	local sky = WindowKit.frame(root, "Sky", 0, 0, WindowKit.W, 210, Color3.fromRGB(48, 36, 78))
	sky.ZIndex = 50
	local skyGrad = Instance.new("UIGradient")
	skyGrad.Rotation = 90
	skyGrad.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.fromRGB(24, 18, 48)),
		ColorSequenceKeypoint.new(0.65, Color3.fromRGB(88, 52, 102)),
		ColorSequenceKeypoint.new(1, Color3.fromRGB(186, 114, 92)),
	})
	skyGrad.Parent = sky
	local ground = WindowKit.frame(root, "Ground", 0, 210, WindowKit.W, 150, Color3.fromRGB(42, 56, 44))
	ground.ZIndex = 50
	local pathRoad = WindowKit.frame(root, "Road", 310, 210, 88, 150, Color3.fromRGB(98, 82, 66))
	pathRoad.ZIndex = 51
	if options.stageAsset and options.stageAsset ~= "" then
		local bgImg = WindowKit.image(root, "StageArt", 0, 0, WindowKit.W, WindowKit.H, options.stageAsset)
		bgImg.ScaleType = Enum.ScaleType.Crop
		bgImg.ImageColor3 = Color3.fromRGB(165, 154, 186)
		bgImg.ZIndex = 51
	end
	local dim = WindowKit.frame(root, "Dim", 0, 0, WindowKit.W, WindowKit.H, Color3.fromRGB(14, 10, 24))
	dim.BackgroundTransparency = 0.42
	dim.ZIndex = 52

	-- LEFT SIDEBAR (Pixel Lineage Expedition Sidebar: Party + HP + Character + Return Home)
	local sidebar = WindowKit.inset(root, "Sidebar", 0, 0, 116, WindowKit.H, Color3.fromRGB(16, 12, 28), Colors.Border)
	sidebar.ZIndex = 55
	WindowKit.label(sidebar, "SideHead", 8, 8, 100, 12, `PARTY  ·  {string.upper(options.runMode or "SOLO")}`, 8, Colors.GoldHi).ZIndex = 56

	local pBox = WindowKit.inset(sidebar, "PlayerRow", 6, 26, 104, 42, Color3.fromRGB(26, 20, 44), Colors.Gold)
	pBox.ZIndex = 56
	local pAvatar = WindowKit.frame(pBox, "Av", 4, 6, 28, 28, Colors.Input)
	pAvatar.ZIndex = 57
	local pAvImg = Instance.new("ImageLabel")
	pAvImg.BackgroundTransparency = 1
	pAvImg.Size = UDim2.fromScale(1, 1)
	pAvImg.ZIndex = 57
	pAvImg.Parent = pAvatar
	task.spawn(function()
		local ok, thumb = pcall(function()
			return Players:GetUserThumbnailAsync(Players.LocalPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
		end)
		if ok and thumb and pAvImg.Parent then pAvImg.Image = thumb end
	end)
	LevelFrame.apply(pAvatar, options.playerLevel or 1, 59)
	WindowKit.label(pBox, "PName", 36, 4, 64, 12, string.upper(options.playerName or Players.LocalPlayer.DisplayName), 8, Colors.Text).ZIndex = 57
	WindowKit.label(pBox, "PLv", 36, 15, 64, 10, `LV {options.playerLevel or 1}`, 7, Colors.Gold).ZIndex = 57
	local hpBack = WindowKit.frame(pBox, "HpBack", 36, 28, 62, 6, Color3.fromRGB(48, 18, 28))
	hpBack.ZIndex = 57
	local hpFill = WindowKit.frame(hpBack, "HpFill", 0, 0, 62, 6, Color3.fromRGB(82, 214, 114))
	hpFill.ZIndex = 58

	local companions = options.partyLabels or {}
	for i = 1, math.min(2, #companions) do
		local cRow = WindowKit.inset(sidebar, `Comp{i}`, 6, 74 + (i - 1) * 32, 104, 28, Color3.fromRGB(24, 18, 40), Colors.RowEdge)
		cRow.ZIndex = 56
		WindowKit.label(cRow, "CName", 6, 3, 92, 11, string.upper(companions[i]), 8, Colors.Text).ZIndex = 57
		local chp = WindowKit.frame(cRow, "Hp", 6, 17, 92, 5, Color3.fromRGB(82, 214, 114))
		chp.ZIndex = 57
	end

	-- Mid-run Character / Gear, and the Solo / Multiplayer entry hook.
	local charBtn = WindowKit.button(sidebar, "Character", 8, 142, 100, 20, "CHARACTER / GEAR", "Normal", 7)
	charBtn.frame.ZIndex = 58
	local runMode: "Solo" | "Party" = options.runMode or "Solo"
	local modeBtn = WindowKit.button(sidebar, "RunMode", 8, 166, 100, 20, "", "Normal", 7)
	modeBtn.frame.ZIndex = 58
	local function refreshMode()
		modeBtn.setText(if runMode == "Solo" then "SOLO  ·  GO MULTI" else "PARTY LOBBY")
	end
	refreshMode()
	modeBtn.button.Activated:Connect(function()
		runMode = if runMode == "Solo" then "Party" else "Solo"
		refreshMode()
		if options.onRunMode then options.onRunMode(runMode) end
		if options.onHostLobby then options.onHostLobby() end
	end)

	local buffNote = WindowKit.label(sidebar, "BuffNote", 8, 192, 100, 44, "REAL SERVER BATTLES!\nHP & RESOLVE CARRY OVER.", 7, Colors.Muted)
	buffNote.TextWrapped = true
	buffNote.ZIndex = 56

	local returnBtn = WindowKit.button(sidebar, "ReturnHome", 8, WindowKit.H - 34, 100, 24, "< RETURN MAP", "Danger", 8)
	returnBtn.frame.ZIndex = 58
	returnBtn.button.Activated:Connect(function()
		if not alive then return end
		alive = false
		root:Destroy()
		options.onClose()
	end)

	-- TOP BAR (Location Wooden Sign + Step Counter + Difficulty Badge + Run Loot)
	local topStrip = WindowKit.frame(root, "TopStrip", 116, 0, WindowKit.W - 116, 44, Color3.fromRGB(16, 12, 28))
	topStrip.BackgroundTransparency = 0.22
	topStrip.ZIndex = 55
	local signBoard = WindowKit.inset(topStrip, "SignBoard", 132, 6, 260, 30, Color3.fromRGB(72, 48, 30), Color3.fromRGB(196, 148, 86))
	signBoard.ZIndex = 56
	local signTitle = WindowKit.label(signBoard, "Title", 6, 2, 248, 14, "", 10, Colors.GoldHi, Enum.TextXAlignment.Center)
	signTitle.ZIndex = 57
	local signStep = WindowKit.label(signBoard, "Step", 6, 16, 248, 12, "", 8, Colors.Text, Enum.TextXAlignment.Center)
	signStep.ZIndex = 57

	local diffColor = if options.difficulty == "Extreme" then Colors.Crimson elseif options.difficulty == "Hard" then Colors.Gold else Colors.Emerald
	local diffPill = WindowKit.inset(topStrip, "DiffPill", 10, 10, 108, 22, Color3.fromRGB(24, 16, 40), diffColor)
	diffPill.ZIndex = 56
	WindowKit.label(diffPill, "Txt", 4, 4, 100, 14, string.upper(options.difficulty), 8, diffColor, Enum.TextXAlignment.Center).ZIndex = 57

	local lootPill = WindowKit.inset(topStrip, "LootPill", 404, 10, 110, 22, Color3.fromRGB(24, 16, 40), Colors.Gold)
	lootPill.ZIndex = 56
	local lootLabel = WindowKit.label(lootPill, "Txt", 4, 4, 102, 14, "RESOLVE: 0", 8, Colors.GoldHi, Enum.TextXAlignment.Center)
	lootLabel.ZIndex = 57

	-- CENTER STAGE AREA (swaps cleanly between server FlagRun Path Cards & Supply Cache choice)
	local centerArea = WindowKit.frame(root, "CenterArea", 128, 56, WindowKit.W - 140, WindowKit.H - 68)
	centerArea.ZIndex = 56

	local renderStep: () -> ()

	local function flashNote(text: string)
		buffNote.Text = text
		buffNote.TextColor3 = Colors.GoldHi
	end
	charBtn.button.Activated:Connect(function()
		if options.onCharacter then options.onCharacter() else flashNote("CHARACTER & GEAR OPEN FROM THE MAP BETWEEN RUNS.") end
	end)

	local function refreshHeader()
		signTitle.Text = `{string.upper(options.nodeLabel)}`
		local run = activeRun
		if run then
			local anyRun = run :: any
			if type(anyRun.progress) == "number" and type(anyRun.targetProgress) == "number" then
				signStep.Text = `PROGRESS {anyRun.progress} / {anyRun.targetProgress}`
			else
				signStep.Text = `CHOOSE YOUR PATH  ·  STEP {run.step} / 2`
			end
			lootLabel.Text = `RESOLVE: {run.resolve}`
			local hpFrac = if run.hp and run.hp > 0 then math.clamp(run.hp / math.max(run.hp, 100), 0.2, 1) else 1
			hpFill.Size = UDim2.fromOffset(math.max(4, math.round(62 * hpFrac)), 6)
			buffNote.Text = if run.hp then `CARRY HP: {run.hp}\nRESOLVE: {run.resolve}` else `RESOLVE: {run.resolve}\nHP CARRIES OVER`
			buffNote.TextColor3 = Colors.Emerald
		else
			signStep.Text = `CHOOSE YOUR PATH  ·  STEP {stepIdx} / {totalSteps}`
			lootLabel.Text = `LOOT: +{runYen} YEN`
			hpFill.Size = UDim2.fromOffset(62, 6)
		end
	end

	-- Supply Cache modal: choose Shop (12 Yen), Heal (+25% HP), or Buff (+4 Power),
	-- then enter the real server battle for that path.
	local function openSupplyPanel()
		centerArea:ClearAllChildren()
		local box = WindowKit.inset(centerArea, "SupplyCache", 16, 20, 464, 224, Color3.fromRGB(18, 30, 28), Colors.Emerald)
		box.ZIndex = 58
		WindowKit.label(box, "Title", 16, 10, 432, 18, "SUPPLY CACHE PEDDLER", MenuKit.TITLE, Colors.GoldHi).ZIndex = 59
		local note = WindowKit.paragraph(box, "Note", 16, 32, 432, 28,
			"Pick a Speedwagon field preparation before engaging the patrol (enters real combat):", MenuKit.SMALL, Colors.Text)
		note.ZIndex = 59
		local choices: { { key: MapTypes.SupplyChoice, text: string, style: MenuKit.ButtonStyle } } = {
			{ key = "Shop", text = "SPEEDWAGON SHOP  (12 YEN -> +40% HP, +2 PWR & TONIO WATER)", style = "Gold" :: MenuKit.ButtonStyle },
			{ key = "Heal", text = "FIELD FIRST-AID  (+25% HP RECOVERED BEFORE FIGHT)", style = "Primary" :: MenuKit.ButtonStyle },
			{ key = "Buff", text = "BREATHING BRIEFING  (+4 POWER BUFF FOR THIS FIGHT)", style = "Normal" :: MenuKit.ButtonStyle },
		}
		for i, item in choices do
			local btn = WindowKit.button(box, `Supply{item.key}`, 16, 68 + (i - 1) * 36, 432, 28, item.text, item.style, MenuKit.TINY)
			btn.frame.ZIndex = 60
			btn.button.Activated:Connect(function()
				if not alive then return end
				if options.onChooseFlagPath then
					options.onChooseFlagPath("SupplyCache", item.key)
				end
			end)
		end
		local backBtn = WindowKit.button(box, "Back", 16, 186, 120, 28, "< BACK TO PATHS", "Normal", MenuKit.TINY)
		backBtn.frame.ZIndex = 60
		backBtn.button.Activated:Connect(function()
			renderStep()
		end)
	end

	local function buildServerCards(run: MapTypes.FlagRunView): { PathOption }
		local cards: { PathOption } = {}
		local foeLabel = if options.foeName ~= "" then string.upper(options.foeName) else "PATROL"
		for _, path in run.paths do
			if path == "GruntFight" then
				table.insert(cards, {
					id = "srv_grunt",
					serverPath = "GruntFight",
					kind = "Battle",
					title = `GRUNT FIGHT: {foeLabel}`,
					subtitle = `Standard patrol encounter at {options.nodeLabel} (0.85x scale · +1.0 progress).`,
					drops = dropNames(nodeId, part, options.foeName, false, options.torment),
					danger = 2,
					reward = 3,
					thumbTint = Color3.fromRGB(82, 54, 118),
					skyTint = Color3.fromRGB(32, 24, 62),
				})
			elseif path == "HarderFight" then
				table.insert(cards, {
					id = "srv_harder",
					serverPath = "HarderFight",
					kind = "Ambush",
					title = `HARDER FIGHT: {foeLabel}`,
					subtitle = `Elite squad ambush at {options.nodeLabel} (1.30x scale · +2 PWR · fastest progress & drops).`,
					drops = dropNames(nodeId, part, options.foeName, true, options.torment),
					danger = 5,
					reward = 5,
					thumbTint = Color3.fromRGB(134, 48, 42),
					skyTint = Color3.fromRGB(46, 20, 34),
				})
			elseif path == "SupplyCache" then
				table.insert(cards, {
					id = "srv_supply",
					serverPath = "SupplyCache",
					kind = "Shop",
					title = "SUPPLY CACHE PEDDLER",
					subtitle = "Pick Shop (12 Yen), Field Heal, or +4 Power buff, then engage a patrol.",
					danger = 1,
					reward = 3,
					thumbTint = Color3.fromRGB(44, 112, 92),
					skyTint = Color3.fromRGB(22, 46, 54),
				})
			elseif path == "RareEvent" then
				table.insert(cards, {
					id = "srv_rare",
					serverPath = "RareEvent",
					kind = "Rare",
					title = "RARE EVENT: ANOMALY",
					subtitle = "Unpredictable Stand encounter: either +4 Power or lighter enemy + 15% HP heal.",
					danger = 3,
					reward = 5,
					thumbTint = Color3.fromRGB(168, 120, 34),
					skyTint = Color3.fromRGB(52, 36, 18),
				})
			end
		end
		return cards
	end

	function renderStep()
		if not alive then return end
		refreshHeader()
		centerArea:ClearAllChildren()
		local run = activeRun
		if run and run.phase == "ChooseNext" then
			local box = WindowKit.inset(centerArea, "NextStep", 48, 60, 400, 140, Color3.fromRGB(20, 16, 36), Colors.GoldHi)
			box.ZIndex = 58
			WindowKit.label(box, "Title", 16, 16, 368, 22, "STEP CLEARED!", MenuKit.TITLE, Colors.GoldHi, Enum.TextXAlignment.Center).ZIndex = 59
			WindowKit.paragraph(box, "Msg", 16, 46, 368, 36,
				`HP: {run.hp or 100}  ·  RESOLVE: {run.resolve}\nAdvance to the next step of {string.upper(options.nodeLabel)}.`,
				MenuKit.SMALL, Colors.Text).ZIndex = 59
			local cont = WindowKit.button(box, "Continue", 110, 92, 180, 30, "CONTINUE TO NEXT STEP >", "Primary", MenuKit.SMALL)
			cont.frame.ZIndex = 60
			cont.button.Activated:Connect(function()
				if options.onContinueNext then options.onContinueNext() end
			end)
			return
		end

		local cards = if run then buildServerCards(run) else generateStepCards(stepIdx, totalSteps, part, nodeId, options.nodeLabel, options.foeName, isDungeon, options.torment)
		local cardW = 488
		local cardH = if #cards > 3 then 58 else 74
		local gap = if #cards > 3 then 6 else 12
		local totalH = #cards * cardH + (#cards - 1) * gap
		local startY = math.max(8, (centerArea.Size.Y.Offset - totalH) // 2)

		for idx, c in cards do
			local cy = startY + (idx - 1) * (cardH + gap)
			local accent = if c.kind == "Boss" or c.kind == "Rare" then Colors.Gold
				elseif c.kind == "Event" or c.kind == "Shop" then Colors.Emerald
				elseif c.kind == "Ambush" then Colors.Crimson
				else Colors.Lavender
			local cardFrame = WindowKit.inset(centerArea, `Card{idx}`, 4, cy, cardW, cardH, Color3.fromRGB(20, 16, 36), accent)
			cardFrame.ZIndex = 57
			local cardStroke = cardFrame:FindFirstChildOfClass("UIStroke")
			if cardStroke then cardStroke.Thickness = 2 end

			local thumb = WindowKit.inset(cardFrame, "Thumb", 8, 4, 86, cardH - 8, c.skyTint, Colors.Ink)
			thumb.ZIndex = 58
			WindowKit.frame(thumb, "Ground", 0, math.max(24, cardH - 26), 86, 18, c.thumbTint).ZIndex = 58
			WindowKit.frame(thumb, "Sun", 62, 6, 12, 12, Colors.GoldHi).ZIndex = 58
			local tagTxt = if c.kind == "Boss" then "BOSS" elseif c.kind == "Event" then "EVENT" elseif c.kind == "Ambush" then "HARD"
				elseif c.kind == "Shop" then "SHOP" elseif c.kind == "Rare" then "RARE" else "FIGHT"
			WindowKit.label(thumb, "Kind", 2, math.max(24, cardH - 24), 82, 14, tagTxt, 9, Color3.new(1, 1, 1), Enum.TextXAlignment.Center).ZIndex = 59

			WindowKit.label(cardFrame, "Title", 104, 6, 256, 16, c.title, MenuKit.TEXT, if c.kind == "Boss" then Colors.GoldHi else Colors.Text).ZIndex = 58
			local descText = if c.preface then `{c.preface}` else c.subtitle
			WindowKit.paragraph(cardFrame, "Desc", 104, 22, 256, 22, descText, MenuKit.TINY, if c.preface then Colors.Gold else Colors.Muted).ZIndex = 58
			if c.drops and #c.drops > 0 then
				WindowKit.label(cardFrame, "Drops", 104, cardH - 15, 256, 12, `DROPS: {table.concat(c.drops, " · ")}`, 7, Colors.Emerald).ZIndex = 58
			end

			WindowKit.label(cardFrame, "DangerLbl", 368, 8, 112, 10, "DANGER", 7, Colors.Crimson, Enum.TextXAlignment.Right).ZIndex = 58
			WindowKit.label(cardFrame, "DangerStars", 368, 18, 112, 12, starBar(c.danger), 10, Colors.Crimson, Enum.TextXAlignment.Right).ZIndex = 58
			WindowKit.label(cardFrame, "RewardLbl", 368, 33, 112, 10, "REWARD", 7, Colors.Gold, Enum.TextXAlignment.Right).ZIndex = 58
			WindowKit.label(cardFrame, "RewardStars", 368, 43, 112, 12, starBar(c.reward), 10, Colors.GoldHi, Enum.TextXAlignment.Right).ZIndex = 58

			local btn = PixelUi.button(cardFrame, "Commit", 0, 0, cardW, cardH, "")
			btn.ZIndex = 60
			btn.MouseEnter:Connect(function()
				cardFrame.BackgroundColor3 = Color3.fromRGB(34, 26, 60)
				if cardStroke then cardStroke.Color = Colors.GoldHi end
			end)
			btn.MouseLeave:Connect(function()
				cardFrame.BackgroundColor3 = Color3.fromRGB(20, 16, 36)
				if cardStroke then cardStroke.Color = accent end
			end)
			btn.Activated:Connect(function()
				if not alive then return end
				local serverPath = c.serverPath
				if serverPath then
					if serverPath == "SupplyCache" then
						openSupplyPanel()
					elseif options.onChooseFlagPath then
						options.onChooseFlagPath(serverPath, nil)
					end
					return
				end
				if options.onBattle then
					alive = false
					root:Destroy()
					options.onBattle(runYen, runBuff)
				end
			end)
		end
	end

	renderStep()

	return {
		updateRun = function(nextRun: MapTypes.FlagRunView)
			activeRun = nextRun
			if alive then
				renderStep()
			end
		end,
		destroy = function()
			if alive then
				alive = false
				root:Destroy()
			end
		end,
	}
end

return PathChoiceOverlay
