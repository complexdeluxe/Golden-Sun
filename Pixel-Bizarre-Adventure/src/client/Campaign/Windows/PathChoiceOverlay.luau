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
local TweenService = game:GetService("TweenService")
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
	onBattle: (runBonusYen: number, runBuffNote: string?) -> (),
	onClose: () -> (),
	-- Opens the Character / Gear window mid-run. Nil shows a toast-like note.
	onCharacter: (() -> ())?,
	-- Solo vs Multiplayer entry hook: called with the mode the player picks.
	onRunMode: ((mode: "Solo" | "Party") -> ())?,
	-- Runs a real battle for a mid-run fight step. Call done when it ends.
	onStepFight: ((kind: "Grunt" | "Harder", preface: string, done: (won: boolean, yen: number, xp: number, loot: { string }) -> ()) -> ())?,
}

export type Handle = {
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
	local partyHpPct = 100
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
		modeBtn.setText(if runMode == "Solo" then "SOLO  ·  GO MULTI" else "MULTI  ·  GO SOLO")
	end
	refreshMode()
	modeBtn.button.Activated:Connect(function()
		runMode = if runMode == "Solo" then "Party" else "Solo"
		refreshMode()
		if options.onRunMode then options.onRunMode(runMode) end
	end)

	local buffNote = WindowKit.label(sidebar, "BuffNote", 8, 192, 100, 44, "NO RUN BUFFS YET.\nPICK EVENTS FOR BUFFS!", 7, Colors.Muted)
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
	local lootLabel = WindowKit.label(lootPill, "Txt", 4, 4, 102, 14, "LOOT: +0 YEN", 8, Colors.GoldHi, Enum.TextXAlignment.Center)
	lootLabel.ZIndex = 57

	-- CENTER STAGE AREA (swaps cleanly between Path Cards and Interactive Event / Skirmish Box)
	local centerArea = WindowKit.frame(root, "CenterArea", 128, 56, WindowKit.W - 140, WindowKit.H - 68)
	centerArea.ZIndex = 56

	local renderStep: () -> ()
	local runXp = 0
	local runLoot: { string } = {}

	local function flashNote(text: string)
		buffNote.Text = text
		buffNote.TextColor3 = Colors.GoldHi
	end
	charBtn.button.Activated:Connect(function()
		if options.onCharacter then options.onCharacter() else flashNote("CHARACTER & GEAR OPEN FROM THE MAP BETWEEN RUNS.") end
	end)

	-- Compact centred VICTORY! popup after a mid-run fight: XP, Yen and loot,
	-- then CONTINUE back to Choose Your Path.
	local function victoryPopup(yen: number, xp: number, loot: { string })
		centerArea:ClearAllChildren()
		local w, h = 260, 150
		local cx = (centerArea.Size.X.Offset - w) // 2
		local cy = math.max(0, (centerArea.Size.Y.Offset - h) // 2)
		local box = WindowKit.inset(centerArea, "Victory", cx, cy, w, h, Color3.fromRGB(18, 14, 34), Colors.GoldHi)
		box.ZIndex = 61
		local stroke = box:FindFirstChildOfClass("UIStroke")
		if stroke then stroke.Thickness = 3 end
		WindowKit.label(box, "Title", 0, 8, w, 24, "VICTORY!", MenuKit.TITLE, Colors.GoldHi, Enum.TextXAlignment.Center).ZIndex = 62
		WindowKit.label(box, "Xp", 16, 40, w - 32, 14, if xp > 0 then `+{xp} XP` else "RUN YEN BANKED AT THE END", MenuKit.SMALL, Colors.Emerald).ZIndex = 62
		WindowKit.label(box, "Yen", 16, 56, w - 32, 14, `+{yen} YEN`, MenuKit.SMALL, Colors.Gold).ZIndex = 62
		for i = 1, math.min(5, #loot) do
			local tile = WindowKit.inset(box, `Loot{i}`, 16 + (i - 1) * 46, 76, 40, 24, Color3.fromRGB(26, 20, 44), Colors.Gold)
			tile.ZIndex = 62
			WindowKit.label(tile, "Name", 0, 4, 40, 16, string.upper(string.sub(loot[i], 1, 5)), 7, Colors.Text, Enum.TextXAlignment.Center).ZIndex = 63
		end
		if #loot == 0 then
			WindowKit.label(box, "NoLoot", 16, 80, w - 32, 14, "NO DROPS THIS TIME", 7, Colors.Muted).ZIndex = 62
		end
		local cont = WindowKit.button(box, "Continue", (w - 140) // 2, h - 38, 140, 28, "CONTINUE", "Primary", MenuKit.SMALL)
		cont.frame.ZIndex = 63
		cont.button.Activated:Connect(function()
			stepIdx += 1
			renderStep()
		end)
	end

	local function winStep(yen: number, xp: number, loot: { string })
		runYen += yen
		runXp += xp
		for _, item in loot do table.insert(runLoot, item) end
		victoryPopup(yen, xp, loot)
	end

	local function refreshHeader()
		signTitle.Text = `{string.upper(options.nodeLabel)}`
		signStep.Text = `CHOOSE YOUR PATH  ·  STEP {stepIdx} / {totalSteps}`
		lootLabel.Text = `LOOT: +{runYen} YEN`
		hpFill.Size = UDim2.fromOffset(math.max(4, math.round(62 * (partyHpPct / 100))), 6)
		if runBuff then
			buffNote.Text = `ACTIVE BUFF:\n{string.upper(runBuff)}`
			buffNote.TextColor3 = Colors.Emerald
		end
	end

	local function openEventPanel(card: PathOption)
		centerArea:ClearAllChildren()
		local box = WindowKit.inset(centerArea, "EventBox", 16, 26, 464, 210, Color3.fromRGB(18, 14, 34), Colors.Gold)
		box.ZIndex = 58
		WindowKit.label(box, "Title", 16, 12, 432, 18, card.title, MenuKit.TITLE, Colors.GoldHi).ZIndex = 59
		WindowKit.paragraph(box, "Body", 16, 36, 432, 48, card.subtitle, MenuKit.SMALL, Colors.Text).ZIndex = 59

		local resultText = WindowKit.paragraph(box, "Result", 16, 94, 432, 36, "", MenuKit.SMALL, Colors.Emerald)
		resultText.ZIndex = 59

		local choiceHolder = WindowKit.frame(box, "Choices", 16, 96, 432, 100)
		choiceHolder.ZIndex = 59

		local function finishChoice(outcomeMsg: string, yenGain: number, hpDelta: number, buff: string?)
			choiceHolder:ClearAllChildren()
			runYen += yenGain
			partyHpPct = math.clamp(partyHpPct + hpDelta, 25, 100)
			if buff then runBuff = buff end
			refreshHeader()
			resultText.Text = outcomeMsg
			local cont = WindowKit.button(choiceHolder, "Continue", 136, 52, 160, 32, `CONTINUE TO STEP {stepIdx + 1} >`, "Primary", MenuKit.SMALL)
			cont.frame.ZIndex = 60
			cont.button.Activated:Connect(function()
				stepIdx += 1
				renderStep()
			end)
		end

		local choices = {
			{ text = "SALVAGE SUPPLIES  (+25 YEN & +15% HP)", yen = 25, hp = 15, buff = nil, msg = "You cracked open the crate! Found +25 Yen and fresh bandages (+15% HP)." },
			{ text = "FOCUS BREATHING  (+10% RUN ATK BUFF)", yen = 10, hp = 5, buff = "+10% Expedition Attack", msg = "Your stance sharpens! Gained +10% Attack for the rest of this expedition (+10 Yen)." },
			{ text = "SEARCH DEEPER  (HIGH YEN RISK)", yen = 45, hp = -10, buff = "+15% Rare Loot Luck", msg = "A trap grazed you (-10% HP), but you pulled out +45 Yen and a Lucky Charm!" },
		}
		for i, ch in choices do
			local btn = WindowKit.button(choiceHolder, `Ch{i}`, 0, (i - 1) * 32, 432, 26, ch.text, if i == 1 then "Gold" else "Normal", MenuKit.SMALL)
			btn.frame.ZIndex = 60
			btn.button.Activated:Connect(function()
				finishChoice(ch.msg, ch.yen, ch.hp, ch.buff)
			end)
		end
	end

	local function openSkirmishPanel(card: PathOption)
		centerArea:ClearAllChildren()
		local box = WindowKit.inset(centerArea, "SkirmishBox", 16, 20, 464, 224, Color3.fromRGB(20, 14, 34), Colors.Crimson)
		box.ZIndex = 58
		WindowKit.label(box, "Title", 16, 10, 432, 18, card.title, MenuKit.TITLE, Colors.GoldHi).ZIndex = 59
		local log = WindowKit.paragraph(box, "Log", 16, 36, 432, 84, `{card.preface or ""}\nChoose your opening to break their line:`, MenuKit.SMALL, Colors.Text)
		log.ZIndex = 59

		local btns = WindowKit.frame(box, "Actions", 16, 128, 432, 84)
		btns.ZIndex = 59
		local isAmbush = card.kind == "Ambush"
		local baseYen = if isAmbush then 30 else 18
		local diffMult = if options.difficulty == "Extreme" then 1.6 elseif options.difficulty == "Hard" then 1.25 else 1.0

		local function resolveClash(_stanceName: string, dmgTaken: number, bonusYen: number, buff: string?)
			btns:ClearAllChildren()
			local gained = math.round((baseYen + bonusYen) * diffMult)
			partyHpPct = math.clamp(partyHpPct - dmgTaken, 25, 100)
			if buff then runBuff = buff end
			-- The quick clash grants no XP or items: only real fights (onStepFight) report them.
			winStep(gained, 0, {})
			refreshHeader()
		end

		local tactics = {
			{ name = "ALL-OUT BARRAGE", label = "ALL-OUT BARRAGE  (Fast Clear · +10 Bonus Yen · -10% HP)", dmg = 10, bonus = 10, buff = nil, style = "Primary" :: MenuKit.ButtonStyle },
			{ name = "GUARD & COUNTER", label = "GUARD & COUNTER  (Safe Clear · -0% HP · +Resolve)", dmg = 0, bonus = 0, buff = "Guarded Momentum", style = "Gold" :: MenuKit.ButtonStyle },
			{ name = "RUSH FLANK", label = "RUSH FLANK  (High Risk · +22 Bonus Yen · -16% HP)", dmg = 16, bonus = 22, buff = "+10% Crit Focus", style = "Danger" :: MenuKit.ButtonStyle },
		}
		for i, t in tactics do
			local b = WindowKit.button(btns, `Tac{i}`, 0, (i - 1) * 28, 432, 24, t.label, t.style, MenuKit.TINY)
			b.frame.ZIndex = 60
			b.button.Activated:Connect(function()
				resolveClash(t.name, t.dmg, t.bonus, t.buff)
			end)
		end
	end

	-- SUPPLY CACHE PEDDLER: spend run Yen on supplies, then move on.
	local function openPeddlerPanel()
		centerArea:ClearAllChildren()
		local box = WindowKit.inset(centerArea, "Peddler", 16, 20, 464, 224, Color3.fromRGB(18, 30, 28), Colors.Emerald)
		box.ZIndex = 58
		WindowKit.label(box, "Title", 16, 10, 432, 18, "SUPPLY CACHE PEDDLER", MenuKit.TITLE, Colors.GoldHi).ZIndex = 59
		local note = WindowKit.paragraph(box, "Note", 16, 32, 432, 28, `"Supplies for the road, friend. Run Yen only." You have {runYen} run Yen.`, MenuKit.SMALL, Colors.Text)
		note.ZIndex = 59
		type Ware = { name: string, detail: string, cost: number, hp: number?, buff: string? }
		local wares: { Ware } = {
			{ name = "FIELD BANDAGE", detail = "+20% party HP", cost = 15, hp = 20 },
			{ name = "COFFEE GUM", detail = "Start the next fight with more Resolve", cost = 20, buff = "Coffee Gum: +Resolve" },
			{ name = "LUCKY CHARM", detail = "Better drop odds this run", cost = 35, buff = "+15% Rare Loot Luck" },
		}
		for i, ware in wares do
			local btn = WindowKit.button(box, `Ware{i}`, 16, 66 + (i - 1) * 34, 432, 28, `{ware.name}  ·  {ware.detail}  ·  {ware.cost} YEN`, "Normal", MenuKit.SMALL)
			btn.frame.ZIndex = 60
			btn.button.Activated:Connect(function()
				if runYen < ware.cost then
					note.Text = `"Come back with {ware.cost} Yen." You have {runYen}.`
					return
				end
				runYen -= ware.cost
				if ware.hp then partyHpPct = math.clamp(partyHpPct + ware.hp, 25, 100) end
				if ware.buff then runBuff = ware.buff end
				refreshHeader()
				note.Text = `Bought {ware.name}. {runYen} run Yen left.`
			end)
		end
		local leave = WindowKit.button(box, "Leave", 296, 186, 152, 28, `ON TO STEP {stepIdx + 1} >`, "Primary", MenuKit.SMALL)
		leave.frame.ZIndex = 60
		leave.button.Activated:Connect(function()
			stepIdx += 1
			renderStep()
		end)
	end

	-- RARE EVENT: one choice, big swing.
	local function openRarePanel(card: PathOption)
		centerArea:ClearAllChildren()
		local box = WindowKit.inset(centerArea, "Rare", 16, 26, 464, 210, Color3.fromRGB(34, 26, 12), Colors.GoldHi)
		box.ZIndex = 58
		WindowKit.label(box, "Title", 16, 12, 432, 18, card.title, MenuKit.TITLE, Colors.GoldHi).ZIndex = 59
		local body = WindowKit.paragraph(box, "Body", 16, 36, 432, 48, card.subtitle, MenuKit.SMALL, Colors.Text)
		body.ZIndex = 59
		local holder = WindowKit.frame(box, "Choices", 16, 96, 432, 100)
		holder.ZIndex = 59
		local function done(message: string)
			holder:ClearAllChildren()
			body.Text = message
			refreshHeader()
			local cont = WindowKit.button(holder, "Continue", 136, 52, 160, 32, `ON TO STEP {stepIdx + 1} >`, "Primary", MenuKit.SMALL)
			cont.frame.ZIndex = 60
			cont.button.Activated:Connect(function()
				stepIdx += 1
				renderStep()
			end)
		end
		local take = WindowKit.button(holder, "Take", 0, 0, 432, 26, "GRASP THE ARROW  (big buff, or a nasty cut)", "Gold", MenuKit.SMALL)
		take.frame.ZIndex = 60
		take.button.Activated:Connect(function()
			if math.random() < 0.6 then
				runBuff = "Arrow-Touched: +20% Stand Damage"
				done("The Arrow pulses. Your Stand surges (+20% Stand damage this run).")
			else
				partyHpPct = math.clamp(partyHpPct - 20, 25, 100)
				done("The Arrow rejects you and slices your palm (-20% HP).")
			end
		end)
		local leave = WindowKit.button(holder, "Leave", 0, 32, 432, 26, "LEAVE IT  (+30 YEN for the scrap around it)", "Normal", MenuKit.SMALL)
		leave.frame.ZIndex = 60
		leave.button.Activated:Connect(function()
			runYen += 30
			done("You leave the Arrow be and sell the scrap metal around it for 30 Yen.")
		end)
	end

	-- A mid-run fight: the host's real battle when it offers one, else the quick clash.
	local function startStepFight(card: PathOption, openClash: (PathOption) -> ())
		local hook = options.onStepFight
		if not hook then
			openClash(card)
			return
		end
		root.Visible = false
		hook(if card.kind == "Ambush" then "Harder" else "Grunt", card.preface or "", function(won: boolean, yen: number, xp: number, loot: { string })
			if not alive then return end
			root.Visible = true
			if not won then
				alive = false
				root:Destroy()
				options.onClose()
				return
			end
			winStep(yen, xp, loot)
			refreshHeader()
		end)
	end

	function renderStep()
		if not alive then return end
		refreshHeader()
		centerArea:ClearAllChildren()
		local cards = generateStepCards(stepIdx, totalSteps, part, nodeId, options.nodeLabel, options.foeName, isDungeon, options.torment)
		local cardW = 488
		local cardH = if #cards > 3 then 62 else 74
		local gap = if #cards > 3 then 6 else 12
		local totalH = #cards * cardH + (#cards - 1) * gap
		local startY = math.max(10, (centerArea.Size.Y.Offset - totalH) // 2)

		for idx, c in cards do
			local cy = startY + (idx - 1) * (cardH + gap)
			-- Wide Horizontal Pixel Lineage Path Card (NO redundant side panel!)
			local accent = if c.kind == "Boss" or c.kind == "Rare" then Colors.Gold
				elseif c.kind == "Event" or c.kind == "Shop" then Colors.Emerald
				elseif c.kind == "Ambush" then Colors.Crimson
				else Colors.Lavender
			local cardFrame = WindowKit.inset(centerArea, `Card{idx}`, 4, cy, cardW, cardH, Color3.fromRGB(20, 16, 36), accent)
			cardFrame.ZIndex = 57
			local cardStroke = cardFrame:FindFirstChildOfClass("UIStroke")
			if cardStroke then cardStroke.Thickness = 2 end

			-- Mini pixel landscape thumbnail on the left (matching Pixel Lineage!)
			local thumb = WindowKit.inset(cardFrame, "Thumb", 8, 4, 86, cardH - 8, c.skyTint, Colors.Ink)
			thumb.ZIndex = 58
			WindowKit.frame(thumb, "Ground", 0, 34, 86, 22, c.thumbTint).ZIndex = 58
			WindowKit.frame(thumb, "Sun", 62, 6, 12, 12, Colors.GoldHi).ZIndex = 58
			local tagTxt = if c.kind == "Boss" then "BOSS" elseif c.kind == "Event" then "EVENT" elseif c.kind == "Ambush" then "HARD"
				elseif c.kind == "Shop" then "SHOP" elseif c.kind == "Rare" then "RARE" else "FIGHT"
			WindowKit.label(thumb, "Kind", 2, 38, 82, 14, tagTxt, 9, Color3.new(1, 1, 1), Enum.TextXAlignment.Center).ZIndex = 59

			-- Title & full flavor text in the center
			WindowKit.label(cardFrame, "Title", 104, 8, 256, 16, c.title, MenuKit.TEXT, if c.kind == "Boss" then Colors.GoldHi else Colors.Text).ZIndex = 58
			local descText = c.subtitle
			if c.preface then descText = `{c.preface}` end
			WindowKit.paragraph(cardFrame, "Desc", 104, 24, 256, 22, descText, MenuKit.TINY, if c.preface then Colors.Gold else Colors.Muted).ZIndex = 58
			if c.drops and #c.drops > 0 then
				WindowKit.label(cardFrame, "Drops", 104, cardH - 16, 256, 12, `DROPS: {table.concat(c.drops, " · ")}`, 7, Colors.Emerald).ZIndex = 58
			end

			-- Right-hand DANGER & REWARD star ratings (matching Pixel Lineage!)
			WindowKit.label(cardFrame, "DangerLbl", 368, 12, 112, 10, "DANGER", 7, Colors.Crimson, Enum.TextXAlignment.Right).ZIndex = 58
			WindowKit.label(cardFrame, "DangerStars", 368, 22, 112, 12, starBar(c.danger), 10, Colors.Crimson, Enum.TextXAlignment.Right).ZIndex = 58
			WindowKit.label(cardFrame, "RewardLbl", 368, 39, 112, 10, "REWARD", 7, Colors.Gold, Enum.TextXAlignment.Right).ZIndex = 58
			WindowKit.label(cardFrame, "RewardStars", 368, 49, 112, 12, starBar(c.reward), 10, Colors.GoldHi, Enum.TextXAlignment.Right).ZIndex = 58

			-- Hover highlight + immediate commit on click (no backing out!)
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
				if c.kind == "Boss" or stepIdx >= totalSteps then
					alive = false
					root:Destroy()
					options.onBattle(runYen, runBuff)
				elseif c.kind == "Event" then
					openEventPanel(c)
				elseif c.kind == "Shop" then
					openPeddlerPanel()
				elseif c.kind == "Rare" then
					openRarePanel(c)
				else
					startStepFight(c, openSkirmishPanel)
				end
			end)
		end
	end

	renderStep()

	return {
		destroy = function()
			if alive then
				alive = false
				root:Destroy()
			end
		end,
	}
end

return PathChoiceOverlay
