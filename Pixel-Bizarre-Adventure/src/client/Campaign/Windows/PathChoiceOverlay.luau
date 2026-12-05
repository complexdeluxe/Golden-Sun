--!strict
-- Full-Screen Pixel Lineage Multi-Step Expedition Screen!
-- Replaces the old cramped 2-column popup with a true full-viewport expedition:
--   - Left Sidebar: Party members + HP bars, Character/Gear inspect, Return Home
--   - Top Strip: Location sign banner, STEP X / 3 (Flags) or STEP X / 4 (Dungeons), Difficulty pill, Run Loot
--   - Center: 3 wide horizontal Pixel Lineage Path Cards with mini scene thumbnail,
--     flavor text, and Danger / Reward stars. Clicking a card commits IMMEDIATELY
--     (no redundant side preview, no backing out!):
--       * Events / Shrines / Supplies run an interactive narrative choice box
--       * Intermediate Skirmishes / Ambushes run an interactive tactical clash
--       * Final Step launches the real server battle (Boss on Dungeons!)

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local PixelUi = require(script.Parent.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local WindowKit = require(script.Parent.WindowKit)
local LevelFrame = require(script.Parent.LevelFrame)

local Colors = MenuKit.Colors

local PathChoiceOverlay = {}

export type Difficulty = "Normal" | "Hard" | "Extreme"

export type PathOption = {
	id: string,
	kind: "Battle" | "Event" | "Ambush" | "Treasure" | "Boss",
	title: string,
	subtitle: string,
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
	onBattle: (runBonusYen: number, runBuffNote: string?) -> (),
	onClose: () -> (),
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

local function generateStepCards(stepIdx: number, totalSteps: number, part: number, nodeId: string, nodeLabel: string, foeName: string, isDungeon: boolean): { PathOption }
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
	local cards: { PathOption } = {
		{
			id = `battle_{stepIdx}`,
			kind = "Battle",
			title = `PATROL: {string.upper(foeA)}`,
			subtitle = `Hostiles spotted patrolling {nodeLabel}. Break through for Yen and momentum.`,
			danger = math.min(5, 2 + stepIdx),
			reward = math.min(5, 2 + stepIdx),
			thumbTint = Color3.fromRGB(82, 54, 118),
			skyTint = Color3.fromRGB(32, 24, 62),
		},
		{
			id = `event_{stepIdx}`,
			kind = "Event",
			title = if stepIdx % 2 == 1 then "SPEEDWAGON SUPPLY CACHE" else "STRANGE STAND ECHOES",
			subtitle = if stepIdx % 2 == 1
				then `A weathered Speedwagon Foundation crate rests beside {nodeLabel}. Investigate or salvage.`
				else `Faint golden sparks shimmer down a quiet alley. Meditate for Resolve or search for hidden Yen.`,
			danger = 1,
			reward = 3,
			thumbTint = Color3.fromRGB(44, 112, 92),
			skyTint = Color3.fromRGB(22, 46, 54),
		},
		{
			id = `ambush_{stepIdx}`,
			kind = "Ambush",
			title = `HIGH-RISK: {string.upper(foeB)}`,
			subtitle = `A dangerous shortcut through {nodeLabel} guarded by tougher foes — higher Yen & rare drop odds!`,
			danger = math.min(5, 3 + stepIdx),
			reward = math.min(5, 4 + (stepIdx // 2)),
			thumbTint = Color3.fromRGB(134, 48, 42),
			skyTint = Color3.fromRGB(46, 20, 34),
		},
	}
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

	local buffNote = WindowKit.label(sidebar, "BuffNote", 8, 154, 100, 44, "NO RUN BUFFS YET.\nPICK EVENTS FOR BUFFS!", 7, Colors.Muted)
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
		WindowKit.label(box, "Title", 16, 10, 432, 18, `STEP {stepIdx} CLASH  ·  {card.title}`, MenuKit.TITLE, Colors.GoldHi).ZIndex = 59
		local log = WindowKit.paragraph(box, "Log", 16, 36, 432, 84, `You engaged foes along {options.nodeLabel}!\nChoose your tactical opening to break their line:`, MenuKit.SMALL, Colors.Text)
		log.ZIndex = 59

		local btns = WindowKit.frame(box, "Actions", 16, 128, 432, 84)
		btns.ZIndex = 59
		local isAmbush = card.kind == "Ambush"
		local baseYen = if isAmbush then 30 else 18
		local diffMult = if options.difficulty == "Extreme" then 1.6 elseif options.difficulty == "Hard" then 1.25 else 1.0

		local function resolveClash(stanceName: string, dmgTaken: number, bonusYen: number, buff: string?)
			btns:ClearAllChildren()
			local gained = math.round((baseYen + bonusYen) * diffMult)
			runYen += gained
			partyHpPct = math.clamp(partyHpPct - dmgTaken, 25, 100)
			if buff then runBuff = buff end
			refreshHeader()
			log.Text = `[{stanceName}] — You broke through {card.title}!\n• Victory! Collected +{gained} Run Yen.\n• Party Integrity: {partyHpPct}% HP`
			log.TextColor3 = Colors.GoldHi
			local nextBtn = WindowKit.button(btns, "Next", 120, 30, 192, 34, `ADVANCE TO STEP {stepIdx + 1} / {totalSteps} >`, "Primary", MenuKit.SMALL)
			nextBtn.frame.ZIndex = 60
			nextBtn.button.Activated:Connect(function()
				stepIdx += 1
				renderStep()
			end)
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

	function renderStep()
		if not alive then return end
		refreshHeader()
		centerArea:ClearAllChildren()
		local cards = generateStepCards(stepIdx, totalSteps, part, nodeId, options.nodeLabel, options.foeName, isDungeon)
		local cardW = 488
		local cardH = 74
		local gap = 12
		local totalH = #cards * cardH + (#cards - 1) * gap
		local startY = math.max(10, (centerArea.Size.Y.Offset - totalH) // 2)

		for idx, c in cards do
			local cy = startY + (idx - 1) * (cardH + gap)
			-- Wide Horizontal Pixel Lineage Path Card (NO redundant side panel!)
			local accent = if c.kind == "Boss" then Colors.Gold
				elseif c.kind == "Event" then Colors.Emerald
				elseif c.kind == "Ambush" then Colors.Crimson
				else Colors.Lavender
			local cardFrame = WindowKit.inset(centerArea, `Card{idx}`, 4, cy, cardW, cardH, Color3.fromRGB(20, 16, 36), accent)
			cardFrame.ZIndex = 57
			local cardStroke = cardFrame:FindFirstChildOfClass("UIStroke")
			if cardStroke then cardStroke.Thickness = 2 end

			-- Mini pixel landscape thumbnail on the left (matching Pixel Lineage!)
			local thumb = WindowKit.inset(cardFrame, "Thumb", 8, 9, 86, 56, c.skyTint, Colors.Ink)
			thumb.ZIndex = 58
			WindowKit.frame(thumb, "Ground", 0, 34, 86, 22, c.thumbTint).ZIndex = 58
			WindowKit.frame(thumb, "Sun", 62, 6, 12, 12, Colors.GoldHi).ZIndex = 58
			local tagTxt = if c.kind == "Boss" then "BOSS" elseif c.kind == "Event" then "EVENT" elseif c.kind == "Ambush" then "RISK" else "CLASH"
			WindowKit.label(thumb, "Kind", 2, 38, 82, 14, tagTxt, 9, Color3.new(1, 1, 1), Enum.TextXAlignment.Center).ZIndex = 59

			-- Title & full flavor text in the center
			WindowKit.label(cardFrame, "Title", 104, 8, 256, 16, c.title, MenuKit.TEXT, if c.kind == "Boss" then Colors.GoldHi else Colors.Text).ZIndex = 58
			WindowKit.paragraph(cardFrame, "Desc", 104, 28, 256, 40, c.subtitle, MenuKit.TINY, Colors.Muted).ZIndex = 58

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
				else
					openSkirmishPanel(c)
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
