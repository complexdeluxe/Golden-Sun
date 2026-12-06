--!strict
-- After an Act encounter: what this run earned (from ActResults.result) and the
-- new totals (from CampaignSnapshot.character).
-- Includes:
--   - Pixel Lineage Boss Treasure Chest ("CLICK TO OPEN!") on Dungeon/Castle clears
--   - Bit Heroes Post-Battle STATS Damage Breakdown Modal (# / NAME / TEAM / DAMAGE DONE)
--   - Recruit Card shown ONLY when a companion is genuinely offered (never haunting later nodes!)
--   - CONTINUE (straight into the next node), STATS toggle, MAP / HUB, and on
--     clears a 20-second countdown back to the Hub that any button cancels.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local HubTypes = require(ReplicatedStorage.Shared.Contracts.HubTypes)
local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local BattleStatsStore = require(script.Parent.Parent.Battle.BattleStatsStore)
local MenuKit = require(script.Parent.Parent.Title.MenuKit)
local WindowKit = require(script.Parent.Windows.WindowKit)
local RecruitCard = require(script.Parent.RecruitCard)
local CampaignUi = require(script.Parent.CampaignUi)
local Screen = require(script.Parent.Screen)

type Snapshot = HubTypes.CampaignSnapshot

local Colors = PixelUi.Colors
local Palette = CampaignUi.Colors

local ITEM_TILES = 4
local AUTO_HUB_SECONDS = 20
-- Node order is the same in every Part.
local NODE_ORDER = { "F1", "F2", "D1", "F3", "F4", "D2", "F5", "F6", "F7", "D3", "Castle" }

local function nextNode(nodeId: string): string?
	local index = table.find(NODE_ORDER, nodeId)
	return if index then NODE_ORDER[index + 1] else nil
end

local ResultsScreen = {}

function ResultsScreen.new(root: Frame, actions: Screen.Actions): Screen.Screen
	local frame = PixelUi.frame(root, "Results", 0, 0, 320, 180, Palette.Backdrop)
	local snapshot: Snapshot? = nil
	local busy = false
	local recruitedHere = false
	local lastChestEncounter: string? = nil
	local openingChest = false
	local recruitPressed: () -> ()
	local topBar = CampaignUi.topBar(frame)

	local bannerOutline, banner = PixelUi.box(frame, "Banner", 20, 20, 280, 26, Palette.PurpleDark)
	local title = PixelUi.label(banner, "Title", 0, 2, 278, 12, "", Palette.Gold, Enum.TextXAlignment.Center)
	local subtitle = PixelUi.label(banner, "Sub", 0, 14, 278, 9, "", Colors.TextDim, Enum.TextXAlignment.Center)

	-- Rewards (left half when a recruit card shows, centred otherwise).
	local _, rewards = PixelUi.box(frame, "Rewards", 20, 50, 144, 100, Palette.PurpleDark)
	PixelUi.label(rewards, "Title", 4, 2, 136, 9, "BATTLE SUMMARY & LOOT", Palette.Gold)
	local yenLine = PixelUi.label(rewards, "Yen", 4, 14, 136, 9, "", Palette.Yen)
	local levelLine = PixelUi.label(rewards, "Levels", 4, 24, 136, 9, "", Colors.Active)
	local statsLine = PixelUi.label(rewards, "Stats", 4, 34, 136, 9, "", Colors.TextDim)
	local itemsTitle = PixelUi.label(rewards, "ItemsTitle", 4, 45, 136, 9, "DROPPED ITEMS", Palette.Gold)
	local itemTiles: { CampaignUi.Tile } = {}
	for i = 1, ITEM_TILES do
		itemTiles[i] = CampaignUi.tile(rewards, `Item{i}`, 4 + (i - 1) * 34, 55, 32, "")
	end
	local totals = PixelUi.label(rewards, "Totals", 4, 89, 136, 9, "", Colors.Text)

	-- High-res 640x360 overlay layer for RecruitCard, Boss Chest & Bit Heroes STATS modal.
	local hiRes = PixelUi.frame(frame, "RecruitLayer", 0, 0, 640, 360)
	local hiScale = Instance.new("UIScale")
	hiScale.Scale = 0.5
	hiScale.Parent = hiRes
	local recruitCard = RecruitCard.new(hiRes, 332, 100, function()
		recruitPressed()
	end)
	recruitCard.frame.Visible = false

	-- Pixel Lineage Boss Treasure Chest Overlay (shown on Dungeon/Castle clears before loot reveal!)
	local chestLayer = WindowKit.frame(hiRes, "BossChestOverlay", 0, 0, 640, 360, MenuKit.Colors.Veil)
	chestLayer.BackgroundTransparency = 0.18
	chestLayer.Active = true
	chestLayer.ZIndex = 20
	chestLayer.Visible = false
	local chestTitle = WindowKit.label(chestLayer, "Title", 0, 58, 640, 24, "BOSS TREASURE CHEST!", MenuKit.TITLE, MenuKit.Colors.GoldHi, Enum.TextXAlignment.Center)
	chestTitle.ZIndex = 22
	local chestBody = WindowKit.inset(chestLayer, "Chest", 260, 124, 120, 96, Color3.fromRGB(132, 74, 34), MenuKit.Colors.GoldHi)
	chestBody.ZIndex = 22
	local chestStroke = chestBody:FindFirstChildOfClass("UIStroke")
	if chestStroke then chestStroke.Thickness = 3 end
	-- Wooden bands + gold clasp + lock pixel art
	WindowKit.frame(chestBody, "Lid", 0, 0, 120, 36, Color3.fromRGB(158, 92, 42)).ZIndex = 23
	WindowKit.frame(chestBody, "BandH", 0, 34, 120, 8, MenuKit.Colors.Gold).ZIndex = 24
	WindowKit.frame(chestBody, "BandL", 16, 0, 10, 96, MenuKit.Colors.Gold).ZIndex = 23
	WindowKit.frame(chestBody, "BandR", 94, 0, 10, 96, MenuKit.Colors.Gold).ZIndex = 23
	local clasp = WindowKit.inset(chestBody, "Clasp", 50, 28, 20, 24, MenuKit.Colors.GoldHi, MenuKit.Colors.Ink)
	clasp.ZIndex = 25
	WindowKit.frame(clasp, "Hole", 8, 9, 4, 8, MenuKit.Colors.Ink).ZIndex = 26
	local chestPrompt = WindowKit.label(chestLayer, "Prompt", 0, 234, 640, 22, "CLICK TO OPEN!", MenuKit.TITLE, MenuKit.Colors.GoldHi, Enum.TextXAlignment.Center)
	chestPrompt.ZIndex = 22
	local chestClick = PixelUi.button(chestLayer, "OpenChest", 0, 0, 640, 360, "")
	chestClick.ZIndex = 28
	chestClick.Activated:Connect(function()
		if not chestLayer.Visible or openingChest then return end
		openingChest = true
		-- Gold flash burst into Rewards!
		local pop = Instance.new("UIScale")
		pop.Parent = chestBody
		local tw = TweenService:Create(pop, TweenInfo.new(0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1.25 })
		tw.Completed:Once(function()
			chestLayer.Visible = false
			openingChest = false
			pop:Destroy()
		end)
		tw:Play()
	end)

	-- Bit Heroes Post-Battle STATS Damage Breakdown Modal (# / NAME / TEAM / DAMAGE DONE)
	local statsModal = WindowKit.frame(hiRes, "StatsModal", 0, 0, 640, 360, MenuKit.Colors.Veil)
	statsModal.BackgroundTransparency = 0.25
	statsModal.Active = true
	statsModal.ZIndex = 30
	statsModal.Visible = false
	local statsCloseBg = PixelUi.button(statsModal, "CloseBg", 0, 0, 640, 360, "")
	statsCloseBg.ZIndex = 30
	statsCloseBg.Activated:Connect(function() statsModal.Visible = false end)
	local statsPanel = MenuKit.panel(statsModal, "Panel", 104, 52, 432, 256, "BATTLE STATS  ·  DAMAGE DONE").frame
	statsPanel.ZIndex = 31
	local statsSwallow = PixelUi.button(statsPanel, "Swallow", 0, 0, 432, 256, "")
	statsSwallow.ZIndex = 31
	local statsCloseBtn = WindowKit.button(statsPanel, "Close", 404, 3, 22, 16, "X", "Danger", MenuKit.SMALL)
	statsCloseBtn.frame.ZIndex = 35
	statsCloseBtn.button.Activated:Connect(function() statsModal.Visible = false end)
	-- Column headers
	WindowKit.label(statsPanel, "H1", 12, 28, 22, 12, "#", MenuKit.TINY, MenuKit.Colors.Muted).ZIndex = 32
	WindowKit.label(statsPanel, "H2", 36, 28, 130, 12, "NAME", MenuKit.TINY, MenuKit.Colors.Muted).ZIndex = 32
	WindowKit.label(statsPanel, "H3", 170, 28, 70, 12, "TEAM", MenuKit.TINY, MenuKit.Colors.Muted).ZIndex = 32
	WindowKit.label(statsPanel, "H4", 244, 28, 174, 12, "DAMAGE DONE", MenuKit.TINY, MenuKit.Colors.GoldHi).ZIndex = 32
	local statsRows = WindowKit.frame(statsPanel, "Rows", 10, 44, 412, 200)
	statsRows.ZIndex = 32

	local function openStatsModal()
		statsRows:ClearAllChildren()
		local scene = if snapshot then snapshot.scene else nil
		local list = if scene and scene.kind == "ActResults" then BattleStatsStore.list(scene.result.encounterId) else {}
		local maxDmg = 1
		for _, e in list do
			if e.damage > maxDmg then maxDmg = e.damage end
		end
		if #list == 0 then
			WindowKit.label(statsRows, "None", 0, 40, 412, 20, "NO DAMAGE RECORDED FOR THIS ENCOUNTER.", MenuKit.SMALL, MenuKit.Colors.Muted, Enum.TextXAlignment.Center).ZIndex = 33
		else
			for i = 1, math.min(7, #list) do
				local entry = list[i]
				local yy = (i - 1) * 28
				local isAlly = entry.team == "Player"
				local row = WindowKit.inset(statsRows, `Row{i}`, 0, yy, 412, 24, Color3.fromRGB(24, 18, 42), if isAlly then MenuKit.Colors.Emerald else MenuKit.Colors.Crimson)
				row.ZIndex = 33
				WindowKit.label(row, "Rank", 4, 4, 20, 16, tostring(i), MenuKit.SMALL, MenuKit.Colors.GoldHi).ZIndex = 34
				WindowKit.label(row, "Name", 26, 4, 132, 16, entry.name, MenuKit.SMALL, MenuKit.Colors.Text).ZIndex = 34
				WindowKit.label(row, "Team", 160, 4, 70, 16, if isAlly then "MY TEAM" else "FOES", MenuKit.TINY, if isAlly then MenuKit.Colors.Emerald else MenuKit.Colors.Crimson).ZIndex = 34
				local barBack = WindowKit.frame(row, "BarBack", 234, 6, 170, 12, Color3.fromRGB(14, 10, 26))
				barBack.ZIndex = 34
				local barW = math.max(6, math.round(170 * (entry.damage / maxDmg)))
				local barFill = WindowKit.frame(barBack, "BarFill", 0, 0, barW, 12, if isAlly then Color3.fromRGB(72, 206, 114) else Color3.fromRGB(214, 68, 78))
				barFill.ZIndex = 35
				WindowKit.label(barBack, "Val", 4, 0, 162, 12, tostring(entry.damage), MenuKit.TINY, Color3.new(1, 1, 1), Enum.TextXAlignment.Right).ZIndex = 36
			end
		end
		statsModal.Visible = true
	end

	local continueButton = CampaignUi.button(frame, "ContinueButton", 20, 156, 78, 18, "CONTINUE")
	local statsButton = CampaignUi.button(frame, "StatsButton", 104, 156, 60, 18, "STATS")
	local mapButton = CampaignUi.button(frame, "MapButton", 170, 156, 60, 18, "MAP")
	local hubButton = CampaignUi.button(frame, "HubButton", 236, 156, 64, 18, "HUB")
	local countdownLine = PixelUi.label(frame, "AutoHub", 20, 146, 280, 9, "", Colors.TextDim, Enum.TextXAlignment.Center)
	countdownLine.Visible = false

	-- Clears count down to the Hub; any button (or a pending recruit) stops it.
	local countdownToken = 0
	local countdownFor: string? = nil
	local continueTarget: string? = nil
	local function stopCountdown()
		countdownToken += 1
		countdownLine.Visible = false
		hubButton.setText("HUB")
	end
	local function startCountdown()
		countdownToken += 1
		local token = countdownToken
		local remaining = AUTO_HUB_SECONDS
		countdownLine.Visible = true
		local function tick()
			if token ~= countdownToken or not frame.Parent then return end
			countdownLine.Text = `BACK TO THE HUB IN {remaining}s`
			hubButton.setText(`HUB ({remaining})`)
			if remaining <= 0 then
				stopCountdown()
				if not busy then actions.submit({ kind = "Navigate", destination = "Hub" }) end
				return
			end
			remaining -= 1
			task.delay(1, tick)
		end
		tick()
	end

	local function render(current: Snapshot)
		local scene = current.scene
		if scene.kind ~= "ActResults" then
			return
		end
		local result = scene.result
		local character = current.character
		topBar.set("RESULTS", character.level, character.yen, nil)

		-- Show Boss Treasure Chest once on Dungeon or Castle clear!
		local isBossNode = result.outcome == "Clear" and (string.sub(result.nodeId, 1, 1) == "D" or result.nodeId == "Castle")
		if isBossNode and lastChestEncounter ~= result.encounterId then
			lastChestEncounter = result.encounterId
			chestTitle.Text = `{result.nodeId} TREASURE CHEST!`
			chestLayer.Visible = true
		end

		if result.outcome == "Clear" then
			title.Text = `{result.nodeId} CLEARED!`
			title.TextColor3 = Palette.Gold
			bannerOutline.BackgroundColor3 = Palette.Gold
		elseif result.outcome == "Defeat" then
			title.Text = "DEFEATED"
			title.TextColor3 = Colors.Defeat
			bannerOutline.BackgroundColor3 = Colors.Defeat
		else
			title.Text = "RETREATED"
			title.TextColor3 = Colors.TextDim
			bannerOutline.BackgroundColor3 = Colors.Ink
		end
		subtitle.Text = if result.mode == "Replay" then `{result.nodeId} REPLAY` else `{result.nodeId} FIRST CLEAR RUN`

		yenLine.Text = `+{result.rewards.yen} YEN`
		if result.rewards.levels > 0 then
			levelLine.Text = `+{result.rewards.levels} LV`
			levelLine.TextColor3 = Colors.Active
		else
			levelLine.Text = if result.mode == "Replay" then "NO LEVELS ON REPLAY" else "NO LEVELS"
			levelLine.TextColor3 = Colors.TextDim
		end
		local stats = current.stats
		statsLine.Text = if stats
			then `HP {stats.fight.maxHp}  POW {stats.fight.power}  DEF {stats.fight.defense}  SPD {stats.fight.speed}`
			else `ORIGIN: {string.upper(character.origin or "NONE")}`
		local items = result.rewards.items
		itemsTitle.Text = if #items > 0 then `DROPPED ITEMS ({#items})` else "DROPPED ITEMS: NONE"
		for i, tile in itemTiles do
			local reward = items[i]
			tile.outline.Visible = reward ~= nil
			if reward then
				tile.set(reward.item.iconKey, reward.item.label, `x{reward.quantity}`)
			end
		end
		totals.Text = `NOW LV {character.level}  ·  {character.yen} YEN`

		-- ONLY show the Recruit Card when a companion is genuinely Offered here (or just recruited on this screen)!
		-- Fixes Speedwagon haunting every future stage's Results screen once recruited.
		local companion = current.companion
		local offered = companion.state == "Offered"
		local showCard = offered or (recruitedHere and companion.state == "Recruited")
		recruitCard.frame.Visible = showCard
		local rewardsBox = rewards.Parent
		if rewardsBox and rewardsBox:IsA("Frame") then
			rewardsBox.Position = UDim2.fromOffset(if showCard then 20 else 88, 50)
		end
		if showCard then
			recruitCard.set({
				companionId = companion.companionId, label = companion.label,
				description = companion.description, spriteKey = companion.spriteKey,
			}, if offered then "Offered" else "Recruited")
			if offered then
				recruitCard.setEnabled(companion.legality.canUse and not busy)
			end
		end
		statsButton.setState(if busy then "Disabled" elseif statsModal.Visible then "Selected" else "Normal")
		mapButton.setState(if busy then "Disabled" else "Normal")
		hubButton.setState(if busy then "Disabled" else "Normal")

		continueTarget = if result.outcome == "Clear" then nextNode(result.nodeId) else nil
		local flagRun = current.flagRun
		local canContinueFlag = result.outcome == "Clear" and flagRun ~= nil and flagRun.phase == "ChooseNext"
		continueButton.outline.Visible = canContinueFlag or continueTarget ~= nil
		if canContinueFlag then
			continueButton.setText("NEXT FLAG STEP >")
			continueButton.setState(if busy then "Disabled" else "Primary")
		elseif continueTarget then
			continueButton.setText(`CONTINUE > {continueTarget}`)
			continueButton.setState(if busy then "Disabled" else "Primary")
		end
		-- Start the Hub countdown once per clear; hold it while a recruit is on offer.
		if result.outcome ~= "Clear" or offered then
			if countdownFor == result.encounterId then stopCountdown() end
		elseif countdownFor ~= result.encounterId then
			countdownFor = result.encounterId
			startCountdown()
		end
	end

	function recruitPressed()
		local current = snapshot
		if busy or not current or current.companion.state ~= "Offered" then
			return
		end
		local companion = current.companion
		if not companion.legality.canUse then
			actions.toast(CampaignUi.reason(companion.legality))
			return
		end
		recruitedHere = true
		stopCountdown()
		actions.submit({ kind = "RecruitCompanion", offerId = companion.offerId })
	end
	statsButton.button.Activated:Connect(function()
		if busy then return end
		stopCountdown()
		if statsModal.Visible then
			statsModal.Visible = false
		else
			openStatsModal()
		end
		if snapshot then render(snapshot) end
	end)
	statsModal:GetPropertyChangedSignal("Visible"):Connect(function()
		if snapshot then render(snapshot) end
	end)
	mapButton.button.Activated:Connect(function()
		if not busy then
			stopCountdown()
			actions.submit({ kind = "Navigate", destination = "ActMap" })
		end
	end)
	hubButton.button.Activated:Connect(function()
		if not busy then
			stopCountdown()
			actions.submit({ kind = "Navigate", destination = "Hub" })
		end
	end)
	-- Continue into the next step of an active FlagRun, chain into the next Flag,
	-- or advance to the next map node cleanly.
	continueButton.button.Activated:Connect(function()
		local current = snapshot
		local target = continueTarget
		if busy or not current then return end
		stopCountdown()
		local flagRun = current.flagRun
		if flagRun and flagRun.phase == "ChooseNext" then
			task.spawn(function()
				if actions.submit({ kind = "ContinueFlagRun", runId = flagRun.id }) then
					actions.submit({ kind = "Navigate", destination = "ActMap" })
				end
			end)
			return
		end
		if not target then return end
		task.spawn(function()
			if flagRun and flagRun.phase == "Complete" and (flagRun.hp or 0) > 0 and string.sub(target, 1, 1) == "F" then
				if actions.submit({ kind = "ContinueFlagRun", runId = flagRun.id, nodeId = target, playOptionId = target .. ":first" })
					or actions.submit({ kind = "ContinueFlagRun", runId = flagRun.id, nodeId = target, playOptionId = target .. ":replay" }) then
					actions.submit({ kind = "Navigate", destination = "ActMap" })
					return
				end
			end
			if not actions.submit({ kind = "Navigate", destination = "ActMap" }) then return end
			if string.sub(target, 1, 1) == "F" then
				if actions.submit({ kind = "PrepareFlagRun", nodeId = target, playOptionId = target .. ":first" }) then return end
				if actions.submit({ kind = "PrepareFlagRun", nodeId = target, playOptionId = target .. ":replay" }) then return end
			end
			if actions.submit({ kind = "StartNode", nodeId = target, playOptionId = target .. ":first" }) then return end
			if actions.submit({ kind = "StartNode", nodeId = target, playOptionId = target .. ":replay" }) then return end
			actions.toast(`{target} isn't open yet. Pick a node on the map.`)
		end)
	end)

	local self = {} :: Screen.Screen

	function self.render(_self: Screen.Screen, current: Snapshot)
		if current.scene.kind ~= "ActResults" then
			return
		end
		snapshot = current
		render(current)
	end

	function self.setBusy(_self: Screen.Screen, value: boolean)
		busy = value
		local current = snapshot
		if current then
			render(current)
		end
	end

	function self.destroy(_self: Screen.Screen)
		countdownToken += 1
		frame:Destroy()
	end

	return self
end

return ResultsScreen
