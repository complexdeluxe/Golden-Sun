--!strict
-- Difficulty Selector & Possible Items Grid Modal.
-- Flags: one NORMAL column (the old Hard numbers) and a TORMENT column whose
-- level is shared across every map and unlocks after a clear.
-- Dungeons / Castle (Raid bosses): EASY / MEDIUM / HARD, with 1 / 2 / 3
-- defence rings on boss heavies.
-- Every column has a Chest button for the POSSIBLE ITEMS grid, and the strip
-- on top toggles Solo / Party (up to 3).

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CampaignActBattle = require(ReplicatedStorage.Shared.Core.CampaignActBattle)
local Remote = require(ReplicatedStorage.Shared.Contracts.RemoteContract)
local PixelUi = require(script.Parent.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local WindowKit = require(script.Parent.WindowKit)

local Colors = MenuKit.Colors

local DifficultyModal = {}

export type Difficulty = "Normal" | "Hard" | "Extreme"

export type PossibleItem = {
	id: string,
	name: string,
	rarity: "Common" | "Uncommon" | "Rare" | "Epic" | "Legendary",
	slot: string,
	ratePct: number,
	desc: string,
	badge: string,
}

export type Options = {
	nodeId: string,
	nodeLabel: string,
	part: number,
	foeName: string,
	-- Highest Torment level the player has unlocked (shared across maps). Nil or 0: locked.
	tormentUnlocked: number?,
	-- Live multiplayer party context (shown only on Flags).
	partyMembers: number?,
	isPartyHost: boolean?,
	-- torment is set when the player starts a Torment run (Flags only).
	onPlay: (difficulty: Difficulty, mode: "Solo" | "Party", torment: number?) -> (),
	onClose: () -> (),
}

export type Handle = {
	destroy: () -> (),
}

local function buildLootPool(nodeId: string, part: number, foeName: string, diff: Difficulty, torment: number?): { PossibleItem }
	local isDungeon = string.sub(nodeId, 1, 1) == "D"
	local isCastle = nodeId == "Castle"
	local rateBoost = if diff == "Extreme" then 1.6 elseif diff == "Hard" then 1.25 else 1.0
	local function r(base: number, bizarre: boolean?): number
		if torment and torment > 0 then
			return math.min(95, math.round(CampaignActBattle.tormentDropChance(base, torment, bizarre) * 10) / 10)
		end
		return math.min(95, math.round(base * rateBoost * 10) / 10)
	end
	local pool: { PossibleItem } = {
		{ id = "yen", name = `Part {part} Yen Pouch`, rarity = "Common", slot = "CURRENCY", ratePct = 100, desc = "Guaranteed Yen payout for Bazaar & Blacksmith.", badge = "¥" },
		{ id = "bandage", name = "Field Bandage", rarity = "Common", slot = "BELT", ratePct = r(35), desc = "Restores HP mid-fight from your belt.", badge = "+" },
		{ id = "wraps", name = `Part {part} Brawler Wraps`, rarity = "Common", slot = "WEAPON", ratePct = r(22), desc = "Lightweight combat wraps (+POW).", badge = "W" },
		{ id = "tonic", name = "Resolve Tonic", rarity = "Uncommon", slot = "BELT", ratePct = r(18), desc = "Restores Focus and Resolve in battle.", badge = "T" },
		{ id = "coat", name = `Part {part} Trench Coat`, rarity = "Uncommon", slot = "BODY", ratePct = r(15), desc = "Reinforced street armor (+HP / +DEF).", badge = "B" },
		{ id = "cap", name = "Brimmed Street Cap", rarity = "Uncommon", slot = "HEAD", ratePct = r(14), desc = "Sharpens Focus ceiling (+2 Max Focus).", badge = "H" },
		{ id = "shard", name = "Salvage Shards", rarity = "Rare", slot = "MAT", ratePct = r(16), desc = "Used at the Blacksmith & Cyberware Clinic.", badge = "◆" },
		{ id = "charm", name = `Part {part} Bizarre Emblem`, rarity = "Rare", slot = "ACC", ratePct = r(10, true), desc = "Increases Crit Chance and Speed.", badge = "★" },
	}
	if isDungeon or isCastle then
		table.insert(pool, { id = "blueprint", name = `{foeName} Gear Blueprint`, rarity = "Epic", slot = "SCHEMA", ratePct = r(8), desc = "Forges signature equipment at the Blacksmith.", badge = "📜" })
		table.insert(pool, { id = "ally", name = `{foeName} Recruitment Token`, rarity = "Epic", slot = "ALLY", ratePct = r(12), desc = "Chance to recruit an ally from this district.", badge = "♦" })
		table.insert(pool, { id = "relic", name = `Part {part} Stand Relic`, rarity = "Legendary", slot = "RELIC", ratePct = r(if isCastle then 5 else 2.5, true), desc = "Ultra-rare drop! Triggers server-wide banner.", badge = "♛" })
		table.insert(pool, { id = "disc", name = `Part {part} Memory Disc`, rarity = "Legendary", slot = "DISC", ratePct = r(if isCastle then 3.5 else 1.5, true), desc = "Unlocks hidden Stand mastery techniques.", badge = "◎" })
	end
	return pool
end

local function openPossibleItems(layer: Frame, nodeLabel: string, items: { PossibleItem }, diff: Difficulty)
	local modal = WindowKit.frame(layer, "PossibleItemsModal", 0, 0, WindowKit.W, WindowKit.H, Colors.Veil)
	modal.BackgroundTransparency = 0.25
	modal.Active = true
	modal.ZIndex = 65

	local blocker = PixelUi.button(modal, "Blocker", 0, 0, WindowKit.W, WindowKit.H, "")
	blocker.ZIndex = 65
	blocker.Activated:Connect(function() modal:Destroy() end)

	local panel = MenuKit.panel(modal, "Box", 112, 42, 416, 276, `POSSIBLE ITEMS  ·  {string.upper(diff)}`).frame
	panel.ZIndex = 66
	local swallow = PixelUi.button(panel, "Swallow", 0, 0, 416, 276, "")
	swallow.ZIndex = 66

	local closeBtn = WindowKit.button(panel, "Close", 388, 3, 22, 16, "X", "Danger", MenuKit.SMALL)
	closeBtn.frame.ZIndex = 70
	closeBtn.button.Activated:Connect(function() modal:Destroy() end)

	WindowKit.label(panel, "Sub", 12, 26, 392, 12, `{string.upper(nodeLabel)}  ·  HOVER ANY SLOT TO VIEW DROP RATE & STATS`, MenuKit.TINY, Colors.Muted).ZIndex = 68

	-- 6 x 3 Bit Heroes rarity-bordered item grid
	local grid = WindowKit.inset(panel, "Grid", 12, 42, 392, 166, Color3.fromRGB(16, 12, 28), Colors.Border)
	grid.ZIndex = 67

	-- Hover tooltip / inspector bar along bottom of modal
	local tipBox = WindowKit.inset(panel, "TipBox", 12, 214, 392, 52, Colors.Header, Colors.Gold)
	tipBox.ZIndex = 68
	local tipName = WindowKit.label(tipBox, "Name", 8, 4, 260, 14, "HOVER AN ITEM FOR DETAILS & DROP RATE", MenuKit.SMALL, Colors.GoldHi)
	tipName.ZIndex = 69
	local tipRate = WindowKit.label(tipBox, "Rate", 270, 4, 114, 14, "", MenuKit.SMALL, Colors.Emerald, Enum.TextXAlignment.Right)
	tipRate.ZIndex = 69
	local tipDesc = WindowKit.paragraph(tipBox, "Desc", 8, 22, 376, 26, "Rarity border: Gray Common · Green Uncommon · Blue Rare · Purple Epic · Gold Legendary.", MenuKit.TINY, Colors.Text)
	tipDesc.ZIndex = 69

	local function renderCells(activeItems: { PossibleItem })
		for _, child in grid:GetChildren() do
			child:Destroy()
		end
		local cols = 6
		local cell = 52
		local gap = 10
		local startX = 14
		local startY = 8
		for i = 1, 18 do
			local col = (i - 1) % cols
			local row = (i - 1) // cols
			local item = activeItems[i]
			local rColor = if item then (WindowKit.Rarity[item.rarity] or Colors.Border) else Color3.fromRGB(46, 38, 66)
			local slot = WindowKit.inset(grid, `Slot{i}`, startX + col * (cell + gap), startY + row * (cell + 4), cell, cell - 4, Color3.fromRGB(24, 18, 40), rColor)
			slot.ZIndex = 68
			local stroke = slot:FindFirstChildOfClass("UIStroke")
			if stroke then stroke.Thickness = if item then 2 else 1 end
			if item then
				WindowKit.label(slot, "Badge", 0, 4, cell, 20, item.badge, 16, rColor, Enum.TextXAlignment.Center).ZIndex = 69
				WindowKit.label(slot, "Rate", 2, 24, cell - 4, 10, `{item.ratePct}%`, 8, Colors.Text, Enum.TextXAlignment.Center).ZIndex = 69
				WindowKit.label(slot, "SlotTag", 2, 35, cell - 4, 10, item.slot, 7, Colors.Muted, Enum.TextXAlignment.Center).ZIndex = 69
				local btn = PixelUi.button(slot, "Hit", 0, 0, cell, cell - 4, "")
				btn.ZIndex = 70
				btn.MouseEnter:Connect(function()
					tipName.Text = `{string.upper(item.name)}  ({string.upper(item.rarity)})`
					tipName.TextColor3 = rColor
					tipRate.Text = `DROP RATE: {item.ratePct}%`
					tipDesc.Text = item.desc
				end)
				btn.Activated:Connect(function()
					tipName.Text = `{string.upper(item.name)}  ({string.upper(item.rarity)})`
					tipName.TextColor3 = rColor
					tipRate.Text = `DROP RATE: {item.ratePct}%`
					tipDesc.Text = item.desc
				end)
			else
				WindowKit.label(slot, "Empty", 0, 12, cell, 20, "?", 14, Color3.fromRGB(58, 48, 82), Enum.TextXAlignment.Center).ZIndex = 69
			end
		end
	end
	renderCells(items)
	return function(updatedItems: { PossibleItem })
		if modal.Parent then
			renderCells(updatedItems)
		end
	end
end

local function fetchServerDrops(nodeId: string, tormentLevel: number): { PossibleItem }?
	local shared = ReplicatedStorage:FindFirstChild("Shared")
	local folder = if shared then shared:FindFirstChild(Remote.Campaign.FolderName) else nil
	local rf = if folder then folder:FindFirstChild(Remote.Campaign.GetPossibleDrops.name) else nil
	if not rf or not rf:IsA("RemoteFunction") then
		return nil
	end
	local ok, res = pcall(function()
		return rf:InvokeServer({ nodeId = nodeId, tormentLevel = tormentLevel })
	end)
	if not ok or type(res) ~= "table" or not (res :: Remote.PossibleDropsResponse).ok then
		return nil
	end
	local mapped: { PossibleItem } = {}
	for _, entry in (res :: Remote.PossibleDropsResponse).drops do
		table.insert(mapped, {
			id = entry.item.itemId,
			name = entry.item.label,
			rarity = "Rare",
			slot = "DROP",
			ratePct = math.round(entry.chancePct * 10) / 10,
			desc = entry.item.description,
			badge = string.upper(string.sub(entry.item.label, 1, 1)),
		})
	end
	return if #mapped > 0 then mapped else nil
end

function DifficultyModal.open(layer: Frame, options: Options): Handle
	local root = WindowKit.frame(layer, "DifficultyModal", 0, 0, WindowKit.W, WindowKit.H, Colors.Veil)
	root.BackgroundTransparency = 0.28
	root.Active = true
	root.ZIndex = 55

	local alive = true
	local function close()
		if not alive then return end
		alive = false
		root:Destroy()
		options.onClose()
	end

	local blocker = PixelUi.button(root, "Blocker", 0, 0, WindowKit.W, WindowKit.H, "")
	blocker.ZIndex = 55
	blocker.Activated:Connect(close)

	local panel = MenuKit.panel(root, "Box", 80, 44, 480, 272, `EXPEDITION SETUP  ·  {string.upper(options.nodeLabel)}`).frame
	panel.ZIndex = 56
	local swallow = PixelUi.button(panel, "Swallow", 0, 0, 480, 272, "")
	swallow.ZIndex = 56

	local closeBtn = WindowKit.button(panel, "Close", 452, 3, 22, 16, "X", "Danger", MenuKit.SMALL)
	closeBtn.frame.ZIndex = 60
	closeBtn.button.Activated:Connect(close)

	-- Solo / Party toggle strip at top (Flags only; Dungeons are solo)
	local isFlag = string.sub(options.nodeId, 1, 1) == "F"
	local partyCount = options.partyMembers or 1
	local inParty = partyCount >= 2
	local canHostParty = isFlag and inParty and options.isPartyHost == true
	local runMode: "Solo" | "Party" = if canHostParty then "Party" else "Solo"
	WindowKit.label(panel, "ModeLbl", 14, 28, 120, 14, "RUN MODE:", MenuKit.SMALL, Colors.Muted).ZIndex = 58
	local soloBtn = WindowKit.button(panel, "Solo", 92, 26, 78, 18, "SOLO RUN", "Gold", MenuKit.TINY)
	local partyText = if inParty then `PARTY ({partyCount}/4)` else "PARTY (+P FIRST)"
	local partyBtn = WindowKit.button(panel, "Party", 176, 26, 114, 18, partyText, "Normal", MenuKit.TINY)
	soloBtn.frame.ZIndex = 58
	partyBtn.frame.ZIndex = 58
	partyBtn.frame.Visible = isFlag
	local isDungeon = string.sub(options.nodeId, 1, 1) == "D"
	local stepCount = if isDungeon then 4 else 3
	local stepHint = WindowKit.label(panel, "StepHint", 296, 28, 170, 14, `{stepCount} EXPEDITION STEPS`, MenuKit.TINY, Colors.GoldHi, Enum.TextXAlignment.Right)
	stepHint.ZIndex = 58

	local function refreshMode()
		soloBtn.setStyle(if runMode == "Solo" then "Gold" else "Normal")
		partyBtn.setStyle(if runMode == "Party" then "Gold" else "Normal")
	end
	refreshMode()
	soloBtn.button.Activated:Connect(function()
		runMode = "Solo"
		stepHint.Text = `{stepCount} EXPEDITION STEPS`
		stepHint.TextColor3 = Colors.GoldHi
		refreshMode()
	end)
	partyBtn.button.Activated:Connect(function()
		if not canHostParty then
			runMode = "Solo"
			stepHint.Text = if not inParty then "INVITE +P IN PLAYERS LIST" else "ONLY PARTY HOST CAN HOST"
			stepHint.TextColor3 = Colors.Crimson
			refreshMode()
			return
		end
		runMode = "Party"
		stepHint.Text = "HOST OPENS LOBBY FOR MEMBERS"
		stepHint.TextColor3 = Colors.Emerald
		refreshMode()
	end)

	local function start(diff: Difficulty, torment: number?)
		if not alive then return end
		alive = false
		root:Destroy()
		options.onPlay(diff, runMode, torment)
	end

	type Column = {
		diff: Difficulty, title: string, accent: Color3, lines: { string }, style: MenuKit.ButtonStyle,
		torment: boolean?,
	}
	local cols: { Column }
	if isFlag then
		-- Easy / Medium are gone on Flags: the old Hard is the Normal baseline.
		cols = {
			{ diff = "Normal", title = "NORMAL", accent = Color3.fromRGB(88, 214, 120), style = "Primary",
				lines = { "1.2x Enemy Stats", "Standard Drop Rates", "Standard Yen & XP" } },
			{ diff = "Normal", title = "TORMENT", accent = Color3.fromRGB(236, 72, 92), style = "Danger", torment = true, lines = {} },
		}
	else
		-- Raid bosses keep three settings; harder ones ask for more defence rings.
		cols = {
			{ diff = "Normal", title = "EASY", accent = Color3.fromRGB(88, 214, 120), style = "Primary",
				lines = { "1.0x Boss Stats", "1 Ring on Boss Heavies", "Standard Drops" } },
			{ diff = "Hard", title = "MEDIUM", accent = Color3.fromRGB(255, 196, 64), style = "Gold",
				lines = { "1.2x Boss Stats", "2 Rings on Boss Heavies", "+25% Rare Drop Rate" } },
			{ diff = "Extreme", title = "HARD", accent = Color3.fromRGB(236, 72, 92), style = "Danger",
				lines = { "1.45x Boss Stats", "3 Rings, Block-Only Heavies", "+60% Rare / Epic Rate" } },
		}
	end
	local width = if #cols == 2 then 220 else 144
	local unlocked = math.clamp(math.floor(options.tormentUnlocked or 0), 0, CampaignActBattle.MaxTorment)
	for i, c in cols do
		local cx = 14 + (i - 1) * (width + 10)
		local card = WindowKit.inset(panel, `Col_{c.title}`, cx, 52, width, 206, Color3.fromRGB(22, 16, 38), c.accent)
		card.ZIndex = 57
		local st = card:FindFirstChildOfClass("UIStroke")
		if st then st.Thickness = 2 end

		local hdr = WindowKit.frame(card, "Hdr", 0, 0, width, 22, c.accent)
		hdr.BackgroundTransparency = 0.78
		hdr.ZIndex = 58
		local titleLabel = WindowKit.label(card, "Title", 4, 3, width - 8, 16, c.title, MenuKit.TEXT, c.accent, Enum.TextXAlignment.Center)
		titleLabel.ZIndex = 59

		local lineLabels: { TextLabel } = {}
		for li = 1, 3 do
			local color = if li == 1 then Colors.Text elseif li == 2 then Colors.GoldHi else Colors.Emerald
			local label = WindowKit.label(card, `S{li}`, 8, 32 + (li - 1) * 18, width - 16, 14, "", MenuKit.TINY, color)
			label.ZIndex = 58
			lineLabels[li] = label
		end
		WindowKit.label(card, "S4", 8, 86, width - 16, 22, `• {stepCount} Choose-Your-Path\n  Encounters`, MenuKit.TINY, Colors.Muted).ZIndex = 58

		local level = math.max(1, unlocked)
		local function refreshLines()
			if c.torment then
				local torment = CampaignActBattle.torment(level)
				titleLabel.Text = if unlocked > 0 then `TORMENT {level}` else "TORMENT (LOCKED)"
				lineLabels[1].Text = string.format("• %.2fx Enemy Stats, tighter rings", 1.2 * torment.statScale)
				lineLabels[2].Text = string.format("• +%d%% Rare, +%.1f%% Bizarre", math.round((torment.dropChanceScale - 1) * 100), torment.bizarreBonusPp)
				lineLabels[3].Text = "• Heavies can only be blocked"
			else
				for li, text in c.lines do lineLabels[li].Text = `• {text}` end
			end
		end

		local lootBtn = WindowKit.button(card, "LootChest", 12, 124, width - 24, 26, "📦 POSSIBLE ITEMS", "Normal", MenuKit.TINY)
		lootBtn.frame.ZIndex = 59
		lootBtn.button.Activated:Connect(function()
			local torment = if c.torment and unlocked > 0 then level else nil
			local pool = buildLootPool(options.nodeId, options.part, options.foeName, c.diff, torment)
			local updateModal = openPossibleItems(layer, options.nodeLabel, pool, c.diff)
			task.spawn(function()
				local serverPool = fetchServerDrops(options.nodeId, torment or 0)
				if serverPool and alive then
					updateModal(serverPool)
				end
			end)
		end)

		if c.torment then
			-- Level stepper; Torment is shared across maps and unlocks after a clear.
			local down = WindowKit.button(card, "Down", 12, 104, 24, 16, "<", "Normal", MenuKit.TINY)
			local up = WindowKit.button(card, "Up", width - 36, 104, 24, 16, ">", "Normal", MenuKit.TINY)
			down.frame.ZIndex = 59
			up.frame.ZIndex = 59
			down.button.Activated:Connect(function()
				level = math.max(1, level - 1)
				refreshLines()
			end)
			up.button.Activated:Connect(function()
				level = math.min(math.max(1, unlocked), level + 1)
				refreshLines()
			end)
		end
		refreshLines()

		local locked = c.torment and unlocked == 0
		local playText = if locked then "CLEAR TO UNLOCK" else `START {c.title}`
		local playBtn = WindowKit.button(card, "Play", 12, 160, width - 24, 34, playText, if locked then "Normal" else c.style, MenuKit.SMALL)
		playBtn.frame.ZIndex = 59
		playBtn.button.Activated:Connect(function()
			if locked then return end
			if c.torment then
				playBtn.setText(`START TORMENT {level}`)
				start(c.diff, level)
			else
				start(c.diff, nil)
			end
		end)
	end

	-- Choose Your Path reuses this pool for its Possible Drops preview.
	return {
		destroy = function()
			if alive then
				alive = false
				root:Destroy()
			end
		end,
	}
end

function DifficultyModal.possibleItems(nodeId: string, part: number, foeName: string, diff: Difficulty, torment: number?): { PossibleItem }
	return buildLootPool(nodeId, part, foeName, diff, torment)
end

return DifficultyModal
