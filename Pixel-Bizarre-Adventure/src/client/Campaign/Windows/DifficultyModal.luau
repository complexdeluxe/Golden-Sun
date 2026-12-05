--!strict
-- Bit Heroes-inspired Difficulty Selector & Possible Items Grid Modal.
-- Shows 3 side-by-side difficulty columns (NORMAL / HARD / EXTREME) with exact
-- stat & loot multipliers, Solo / Party (up to 3) toggle, and a Chest button
-- under each column that opens the 6x4 POSSIBLE ITEMS grid with rarity-colored
-- borders, hover tooltips, AND transparent drop rate percentages.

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
	onPlay: (difficulty: Difficulty, mode: "Solo" | "Party") -> (),
	onClose: () -> (),
}

export type Handle = {
	destroy: () -> (),
}

local function buildLootPool(nodeId: string, part: number, foeName: string, diff: Difficulty): { PossibleItem }
	local isDungeon = string.sub(nodeId, 1, 1) == "D"
	local isCastle = nodeId == "Castle"
	local rateBoost = if diff == "Extreme" then 1.6 elseif diff == "Hard" then 1.25 else 1.0
	local function r(base: number): number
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
		{ id = "charm", name = `Part {part} Bizarre Emblem`, rarity = "Rare", slot = "ACC", ratePct = r(10), desc = "Increases Crit Chance and Speed.", badge = "★" },
	}
	if isDungeon or isCastle then
		table.insert(pool, { id = "blueprint", name = `{foeName} Gear Blueprint`, rarity = "Epic", slot = "SCHEMA", ratePct = r(8), desc = "Forges signature equipment at the Blacksmith.", badge = "📜" })
		table.insert(pool, { id = "ally", name = `{foeName} Recruitment Token`, rarity = "Epic", slot = "ALLY", ratePct = r(12), desc = "Chance to recruit an ally from this district.", badge = "♦" })
		table.insert(pool, { id = "relic", name = `Part {part} Stand Relic`, rarity = "Legendary", slot = "RELIC", ratePct = r(if isCastle then 5 else 2.5), desc = "Ultra-rare drop! Triggers server-wide banner.", badge = "♛" })
		table.insert(pool, { id = "disc", name = `Part {part} Memory Disc`, rarity = "Legendary", slot = "DISC", ratePct = r(if isCastle then 3.5 else 1.5), desc = "Unlocks hidden Stand mastery techniques.", badge = "◎" })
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

	local cols = 6
	local cell = 52
	local gap = 10
	local startX = 14
	local startY = 8
	for i = 1, 18 do
		local col = (i - 1) % cols
		local row = (i - 1) // cols
		local item = items[i]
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

	-- Solo / Party (up to 3) toggle strip at top
	local runMode: "Solo" | "Party" = "Solo"
	WindowKit.label(panel, "ModeLbl", 14, 28, 120, 14, "RUN MODE:", MenuKit.SMALL, Colors.Muted).ZIndex = 58
	local soloBtn = WindowKit.button(panel, "Solo", 92, 26, 78, 18, "SOLO RUN", "Gold", MenuKit.TINY)
	local partyBtn = WindowKit.button(panel, "Party", 176, 26, 108, 18, "PARTY (UP TO 3)", "Normal", MenuKit.TINY)
	soloBtn.frame.ZIndex = 58
	partyBtn.frame.ZIndex = 58
	local isDungeon = string.sub(options.nodeId, 1, 1) == "D"
	local stepCount = if isDungeon then 4 else 3
	WindowKit.label(panel, "StepHint", 292, 28, 174, 14, `{stepCount} EXPEDITION STEPS`, MenuKit.TINY, Colors.GoldHi, Enum.TextXAlignment.Right).ZIndex = 58

	local function refreshMode()
		soloBtn.setStyle(if runMode == "Solo" then "Gold" else "Normal")
		partyBtn.setStyle(if runMode == "Party" then "Gold" else "Normal")
	end
	soloBtn.button.Activated:Connect(function() runMode = "Solo"; refreshMode() end)
	partyBtn.button.Activated:Connect(function() runMode = "Party"; refreshMode() end)

	-- 3 Bit Heroes Difficulty Columns (Normal / Hard / Extreme)
	local cols: { { diff: Difficulty, title: string, accent: Color3, enemyTxt: string, lootTxt: string, yenTxt: string } } = {
		{ diff = "Normal", title = "NORMAL", accent = Color3.fromRGB(88, 214, 120), enemyTxt = "1.0x Enemy Stats", lootTxt = "1.0x Item Drop Rate", yenTxt = "Standard Yen & XP" },
		{ diff = "Hard", title = "HARD", accent = Color3.fromRGB(255, 196, 64), enemyTxt = "1.20x Enemy Stats", lootTxt = "+25% Rare Drop Rate", yenTxt = "+25% Bonus Yen" },
		{ diff = "Extreme", title = "EXTREME", accent = Color3.fromRGB(236, 72, 92), enemyTxt = "1.45x Enemy Stats", lootTxt = "+60% Rare / Epic Rate", yenTxt = "+60% Bonus Yen" },
	}
	for i, c in cols do
		local cx = 14 + (i - 1) * 154
		local card = WindowKit.inset(panel, `Col_{c.diff}`, cx, 52, 144, 206, Color3.fromRGB(22, 16, 38), c.accent)
		card.ZIndex = 57
		local st = card:FindFirstChildOfClass("UIStroke")
		if st then st.Thickness = 2 end

		local hdr = WindowKit.frame(card, "Hdr", 0, 0, 144, 22, c.accent)
		hdr.BackgroundTransparency = 0.78
		hdr.ZIndex = 58
		WindowKit.label(card, "Title", 4, 3, 136, 16, c.title, MenuKit.TEXT, c.accent, Enum.TextXAlignment.Center).ZIndex = 59

		WindowKit.label(card, "S1", 8, 32, 128, 14, `• {c.enemyTxt}`, MenuKit.TINY, Colors.Text).ZIndex = 58
		WindowKit.label(card, "S2", 8, 50, 128, 14, `• {c.lootTxt}`, MenuKit.TINY, Colors.GoldHi).ZIndex = 58
		WindowKit.label(card, "S3", 8, 68, 128, 14, `• {c.yenTxt}`, MenuKit.TINY, Colors.Emerald).ZIndex = 58
		WindowKit.label(card, "S4", 8, 86, 128, 22, `• {stepCount} Choose-Your-Path\n  Encounters`, MenuKit.TINY, Colors.Muted).ZIndex = 58

		-- Bit Heroes Chest Button -> Opens Possible Items Grid!
		local lootBtn = WindowKit.button(card, "LootChest", 12, 124, 120, 26, "📦 POSSIBLE ITEMS", "Normal", MenuKit.TINY)
		lootBtn.frame.ZIndex = 59
		lootBtn.button.Activated:Connect(function()
			local pool = buildLootPool(options.nodeId, options.part, options.foeName, c.diff)
			openPossibleItems(layer, options.nodeLabel, pool, c.diff)
		end)

		local playBtn = WindowKit.button(card, "Play", 12, 160, 120, 34, `START {c.title}`, if c.diff == "Normal" then "Primary" elseif c.diff == "Hard" then "Gold" else "Danger", MenuKit.SMALL)
		playBtn.frame.ZIndex = 59
		playBtn.button.Activated:Connect(function()
			if not alive then return end
			alive = false
			root:Destroy()
			options.onPlay(c.diff, runMode)
		end)
	end

	return {
		destroy = function()
			if alive then
				alive = false
				root:Destroy()
			end
		end,
	}
end

return DifficultyModal
