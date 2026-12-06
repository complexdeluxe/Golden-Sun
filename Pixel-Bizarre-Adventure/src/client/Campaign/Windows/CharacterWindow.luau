--!strict
-- The Bag window: five tabs over one 85% window.
--
--   BAG        the player in front of the place they're headed, gear slots
--              round them, the belt underneath, and every item on the right
--              with a rarity border
--   STATS      spend the points each level gives
--   SKILLS     the moves the player fights with
--   BUILD      who the player is and every number and power they carry
--   JOJOPEDIA  every foe in each Part, filled in as the player beats them
--
-- Every change goes to the server through actions.submit; the window only
-- draws the snapshot it's given.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local CombatTypes = require(ReplicatedStorage.Shared.Contracts.CombatTypes)
local HubTypes = require(ReplicatedStorage.Shared.Contracts.HubTypes)
local InventoryTypes = require(ReplicatedStorage.Shared.Contracts.InventoryTypes)
local LoadoutTypes = require(ReplicatedStorage.Shared.Contracts.LoadoutTypes)
local CampaignParts = require(ReplicatedStorage.Shared.Data.CampaignPartsData)
local Encounter = require(ReplicatedStorage.Shared.Data.BlackSabbathEncounter)
local MoveCatalog = require(ReplicatedStorage.Shared.Data.MoveCatalogData)
local BuildCatalog = require(ReplicatedStorage.Shared.Data.BuildCatalogData)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local OriginSelect = require(script.Parent.Parent.Parent.Battle.OriginSelect)
local Screen = require(script.Parent.Parent.Screen)
local WindowKit = require(script.Parent.WindowKit)
local LevelFrame = require(script.Parent.LevelFrame)
local PartArt = require(script.Parent.PartArt)

type Snapshot = HubTypes.CampaignSnapshot
type Inventory = InventoryTypes.InventoryView
type Entry = InventoryTypes.InventoryEntry
type Selection = { kind: "Entry", entryId: string } | { kind: "Gear", slot: InventoryTypes.GearSlot } | { kind: "Belt", index: number }

local Colors = WindowKit.Colors
local Limits = CombatTypes.Phase2Limits

export type Tab = "Bag" | "Stats" | "Skills" | "Build" | "JoJopedia"
local TABS: { Tab } = { "Bag", "Stats", "Skills", "Build", "JoJopedia" }

export type Identity = { name: string?, bloodline: string?, gender: string? }

export type Options = {
	actions: Screen.Actions,
	identity: Identity?,
	tab: Tab?,
	onClose: () -> (),
}

export type Window = {
	render: (snapshot: Snapshot) -> (),
	setBusy: (busy: boolean) -> (),
	setTab: (tab: Tab) -> (),
	destroy: () -> (),
}

local SLOT_NAMES: { [string]: string } = { Weapon = "WEAPON", Head = "HEAD", Body = "BODY", Accessory = "ACC." }
local BAG_COLUMNS, BAG_ROWS = 3, 2
local BAG_PAGE = BAG_COLUMNS * BAG_ROWS
local TILE = 68

local STAT_TEXT: { [HubTypes.StatId]: { title: string, line: string, color: Color3 } } = {
	Power = { title = "POWER", line = "Every hit and Stand move lands harder.", color = Color3.fromRGB(240, 106, 86) },
	Vitality = { title = "VITALITY", line = "More Max HP.", color = Color3.fromRGB(88, 214, 120) },
	Defense = { title = "DEFENSE", line = "Less damage from every hit.", color = Color3.fromRGB(72, 160, 255) },
	Speed = { title = "SPEED", line = "Move sooner in the turn order. +1 for every 5 points.", color = Color3.fromRGB(244, 202, 76) },
}
local STAT_ORDER: { HubTypes.StatId } = { "Power", "Vitality", "Defense", "Speed" }

local SKILL_TEXT: { [string]: { kind: string, detail: string } } = {
	BasicStrike = { kind = "BASIC ATTACK", detail = "A quick hit with your best stat. Free, and it builds Resolve." },
	HeavyStrike = { kind = "HEAVY", detail = "A committed hit for 1.5x Physical damage. Land the timing check for full power." },
	HighRiskHeavy = { kind = "HEAVY", detail = "Three timing checks in a row. Land them all for a huge hit; miss and it falls flat." },
	Defend = { kind = "GUARD", detail = "Brace until your next turn and take 35% less damage." },
	HamonInterrupt = { kind = "INTERRUPT", detail = "A fast Special jab that can break an enemy's windup." },
	Finisher = { kind = "FINISHER", detail = "Ready when Resolve is full. Double damage." },
}

local CharacterWindow = {}

local backdropBySession: { [Screen.Actions]: { asset: string, place: string } } = setmetatable({}, { __mode = "k" })

function CharacterWindow.open(layer: Frame, options: Options): Window
	local actions = options.actions
	local window = WindowKit.window(layer, "CharacterWindow", "CHARACTER", options.onClose)
	local body = window.body
	local snapshot: Snapshot? = nil
	local busy = false
	local tab: Tab = options.tab or "Bag"
	local lineage: any = nil
	local alive = true

	local pages: { [Tab]: Frame } = {}
	for _, name in TABS do
		pages[name] = WindowKit.frame(body, name, 0, 22, WindowKit.WINDOW_W, WindowKit.WINDOW_H - WindowKit.BODY_Y - 22)
	end
	local rerender: () -> ()
	local tabs = WindowKit.tabs(body, 8, 2, WindowKit.WINDOW_W - 16, 18, TABS :: { string }, function(name)
		tab = name :: Tab
		rerender()
	end)
	tabs.buttons.JoJopedia.setText("JOJOPEDIA")

	local function displayName(): string
		local identity = options.identity
		if identity and identity.name and identity.name ~= "" then
			return string.upper(identity.name)
		end
		return string.upper(Players.LocalPlayer.DisplayName)
	end

	local function partCleared(current: Snapshot, part: number): number
		for _, view in current.parts or {} do
			if view.part == part then return view.clearedNodes end
		end
		return 0
	end

	local function age(): number?
		local view = lineage
		return if view then view.age.currentAge else nil
	end

	-- Player-chosen cosmetic backdrop stage asset key (nil = auto follow current Part).
	local customBackdrop = backdropBySession[actions]
	local function activeBackdrop(current: Snapshot): (string?, string)
		if customBackdrop then
			return customBackdrop.asset, customBackdrop.place
		end
		local part = current.focusPart or 1
		return PartArt.backdrop(part, partCleared(current, part))
	end

	-- A small hero card shared by Stats, Skills and Build (left column).
	type Card = { portrait: WindowKit.Portrait, name: TextLabel, line: TextLabel, note: TextLabel }
	local function heroCard(parent: Frame, note: string): Card
		local portrait = WindowKit.portrait(parent, "Hero", 8, 4, 168, 140)
		portrait.setScrolling(true)
		local name = WindowKit.label(parent, "Name", 8, 150, 168, 14, "", MenuKit.SMALL, Colors.GoldHi)
		local line = WindowKit.label(parent, "Line", 8, 166, 168, 12, "", MenuKit.TINY, Colors.Text)
		local text = WindowKit.paragraph(parent, "Note", 8, 184, 168, 60, note)
		return { portrait = portrait, name = name, line = line, note = text }
	end
	local cards: { Card } = {}
	local function drawCards(current: Snapshot)
		local stage = activeBackdrop(current)
		local origin = current.character.origin
		for _, card in cards do
			card.portrait.setStage(stage)
			card.portrait.setPlayer(current.character.appearance, current.character.appearanceSprites)
			card.name.Text = displayName()
			local years = age()
			card.line.Text = `LV {current.character.level}` .. (if years then `  AGE {years}` else "")
				.. (if origin then `  {string.upper(OriginSelect.displayName(origin))}` else "")
		end
	end

	-- BAG ----------------------------------------------------------------------
	local bag = pages.Bag
	WindowKit.inset(bag, "HeroPanel", 8, 2, 300, 254, Colors.PanelMid, Colors.Divider)
	local gearTiles: { [string]: WindowKit.Tile } = {}
	local gearSpots: { [string]: Vector2 } = {
		Weapon = Vector2.new(14, 8), Head = Vector2.new(14, 84), Body = Vector2.new(234, 8), Accessory = Vector2.new(234, 84),
	}
	for slot, spot in gearSpots do
		gearTiles[slot] = WindowKit.tile(bag, `Gear{slot}`, spot.X, spot.Y, TILE, SLOT_NAMES[slot])
		-- Small [C] cosmetic button at the bottom-center of each gear slot.
		local cBtn = WindowKit.button(bag, `Cosmetic{slot}`, spot.X + (TILE - 16) // 2, spot.Y + TILE - 7, 16, 13, "C", "Gold", MenuKit.TINY)
		cBtn.frame.ZIndex = 6
		cBtn.setEnabled(false)
		cBtn.button.Text = "C"
	end
	local bagPortrait = WindowKit.portrait(bag, "Portrait", 86, 8, 144, 144)
	bagPortrait.setScrolling(true)
	local bagPlace = WindowKit.label(bagPortrait.frame, "Place", 4, 110, 136, 12, "", MenuKit.TINY, Colors.Text, Enum.TextXAlignment.Center)
	bagPlace.ZIndex = 3
	-- Small [C] cosmetic backdrop button right under the player portrait.
	local bgCosmeticBtn = WindowKit.button(bag, "CosmeticBg", 86 + (144 - 18) // 2, 8 + 144 - 7, 18, 13, "C", "Gold", MenuKit.TINY)
	bgCosmeticBtn.frame.ZIndex = 6
	local bgPicker = WindowKit.inset(bag, "BgPicker", 68, 12, 180, 140, Colors.PanelDark, Colors.Gold)
	bgPicker.ZIndex = 12
	bgPicker.Visible = false
	WindowKit.label(bgPicker, "Title", 6, 4, 144, 12, "UNLOCKED BACKDROPS", MenuKit.TINY, Colors.GoldHi)
	local bgClose = WindowKit.button(bgPicker, "Close", 156, 2, 20, 14, "X", "Normal", MenuKit.TINY)
	bgClose.frame.ZIndex = 13
	bgClose.button.Activated:Connect(function() bgPicker.Visible = false end)
	local bgScroll, setBgHeight = WindowKit.scroller(bgPicker, "List", 4, 18, 172, 118)
	bgScroll.ZIndex = 13
	local function rebuildBgList(current: Snapshot)
		for _, child in bgScroll:GetChildren() do
			if child:IsA("GuiObject") then child:Destroy() end
		end
		local y = 2
		-- Auto option
		local autoBtn = WindowKit.button(bgScroll, "BgAuto", 2, y, 160, 18, "AUTO (CURRENT PART)", if customBackdrop == nil then "Gold" else "Normal", MenuKit.TINY)
		autoBtn.frame.ZIndex = 14
		autoBtn.button.Activated:Connect(function()
			customBackdrop = nil
			backdropBySession[actions] = nil
			bgPicker.Visible = false
			actions.toast("Backdrop set to Auto.")
			rerender()
		end)
		y += 21
		-- List unlocked / cleared stages by Part & Node location name (never locked Parts!)
		for _, partView in current.parts or {} do
			if partView.state == "Locked" then continue end
			local pData = PartArt.data(partView.part)
			local maxIdx = math.max(1, math.min(#pData.nodes, partView.clearedNodes + 1))
			for idx = 1, maxIdx do
				local node = pData.nodes[idx]
				local stageAsset = WindowKit.asset(node.stageAssetKey) or WindowKit.asset(PartArt.style(partView.part).stageKey)
				if not stageAsset then continue end
				local label = `P{partView.part} {node.id} · {string.upper(node.location)}`
				local btn = WindowKit.button(bgScroll, `Bg_{partView.part}_{node.id}`, 2, y, 160, 18, label, if customBackdrop and customBackdrop.asset == stageAsset then "Gold" else "Normal", MenuKit.TINY)
				btn.frame.ZIndex = 14
				btn.button.TextXAlignment = Enum.TextXAlignment.Left
				btn.button.TextTruncate = Enum.TextTruncate.AtEnd
				btn.button.Activated:Connect(function()
					local backdrop = { asset = stageAsset, place = node.location }
					customBackdrop = backdrop
					backdropBySession[actions] = backdrop
					bgPicker.Visible = false
					actions.toast(`Backdrop: {label}`)
					rerender()
				end)
				y += 21
			end
		end
		setBgHeight(y + 4)
	end
	bgCosmeticBtn.button.Activated:Connect(function()
		bgPicker.Visible = not bgPicker.Visible
		if bgPicker.Visible and snapshot then
			rebuildBgList(snapshot)
		end
	end)
	local bagLevel = WindowKit.label(bagPortrait.frame, "Level", 6, 4, 132, 14, "", MenuKit.TEXT, Colors.Text, Enum.TextXAlignment.Center)
	bagLevel.ZIndex = 3
	local bagStats = WindowKit.label(bagPortrait.frame, "Stats", 4, 124, 136, 14, "", MenuKit.TINY, Colors.GoldHi, Enum.TextXAlignment.Center)
	bagStats.ZIndex = 3
	local bagName = WindowKit.label(bag, "Name", 14, 158, 288, 14, "", MenuKit.SMALL, Colors.GoldHi, Enum.TextXAlignment.Center)
	WindowKit.label(bag, "BeltTitle", 14, 176, 60, 12, "BELT", MenuKit.TINY, Colors.Gold)
	local beltTiles: { WindowKit.Tile } = {}
	for i = 1, 3 do
		beltTiles[i] = WindowKit.tile(bag, `Belt{i}`, 86 + (i - 1) * 74, 178, TILE, `SLOT {i}`)
	end
	WindowKit.paragraph(bag, "BeltRules", 14, 192, 68, 60,
		`{Limits.PartyBeltCharges} USES, {Limits.DirectHealsPerFight} HEAL AND {Limits.MedKitsPerFight} KIT A FIGHT`)

	local filter: "All" | "Gear" | "Supplies" = "All"
	local filterTabs = WindowKit.tabs(bag, 316, 2, 220, 16, { "All", "Gear", "Supplies" }, function(name)
		filter = name :: any
		rerender()
	end)
	local itemTiles: { WindowKit.Tile } = {}
	for i = 1, BAG_PAGE do
		local column = (i - 1) % BAG_COLUMNS
		local row = (i - 1) // BAG_COLUMNS
		itemTiles[i] = WindowKit.tile(bag, `Item{i}`, 318 + column * 74, 22 + row * 74, TILE, "")
	end
	local prevPage = WindowKit.button(bag, "Prev", 318, 170, 30, 14, "<", "Normal", MenuKit.TINY)
	local pageLabel = WindowKit.label(bag, "Page", 352, 170, 120, 14, "", MenuKit.TINY, Colors.Muted, Enum.TextXAlignment.Center)
	local nextPage = WindowKit.button(bag, "Next", 476, 170, 30, 14, ">", "Normal", MenuKit.TINY)
	local detail = WindowKit.inset(bag, "Detail", 316, 188, 220, 68, Colors.Row, Colors.RowEdge)
	local detailTitle = WindowKit.label(detail, "Title", 6, 3, 208, 12, "", MenuKit.TINY, Colors.Text)
	local detailLine = WindowKit.paragraph(detail, "Line", 6, 16, 208, 22, "")
	local detailReason = WindowKit.label(detail, "Reason", 6, 36, 208, 10, "", MenuKit.TINY, Colors.Crimson)
	local actionButton = WindowKit.button(detail, "Action", 6, 48, 100, 16, "", "Primary", MenuKit.TINY)
	local clearButton = WindowKit.button(detail, "Clear", 112, 48, 100, 16, "REMOVE", "Normal", MenuKit.TINY)
	local bagPage = 1
	local selection: Selection? = nil

	local function hubInventory(): Inventory?
		local current = snapshot
		if current and current.scene.kind == "Hub" then
			return current.scene.inventory
		end
		return nil
	end
	local function findEntry(inventory: Inventory, entryId: string?): Entry?
		if not entryId then return nil end
		for _, entry in inventory.entries do
			if entry.entryId == entryId then return entry end
		end
		return nil
	end
	local function isEquipped(inventory: Inventory, entryId: string): boolean
		for _, slot in inventory.gear do if slot.entryId == entryId then return true end end
		for _, slot in inventory.belt do if slot.entryId == entryId then return true end end
		return false
	end
	local function filtered(inventory: Inventory): { Entry }
		local list: { Entry } = {}
		for _, entry in inventory.entries do
			if filter == "All" or (filter == "Gear" and entry.kind == "Gear") or (filter == "Supplies" and entry.kind == "Stack") then
				table.insert(list, entry)
			end
		end
		return list
	end
	local function rarityOf(entry: Entry?): string?
		if entry and entry.kind == "Gear" then return entry.rarity end
		return if entry then "Common" else nil
	end

	type Plan = { label: string, fields: { [string]: any }?, reason: string }
	local function actionPlan(inventory: Inventory): Plan?
		local sel = selection
		if not sel or sel.kind ~= "Entry" then return nil end
		local entry = findEntry(inventory, sel.entryId)
		if not entry then return nil end
		if entry.kind == "Gear" then
			for _, slot in inventory.gear do
				if slot.slot == entry.slot and slot.entryId == entry.entryId then
					return { label = "EQUIPPED", fields = nil, reason = "" }
				end
			end
			return {
				label = "EQUIP",
				fields = if entry.equipLegality.canUse then { kind = "SetGearSlot", slot = entry.slot, entryId = entry.entryId } else nil,
				reason = if entry.equipLegality.canUse then "" else entry.equipLegality.disabledReason or "Not available.",
			}
		end
		if entry.beltItemId == nil then
			local isObtainment = entry.entryId == "hamon-catalyst" or string.match(entry.entryId, "^stand%-%a+:[345]$") ~= nil
			if isObtainment then
				return {
					label = "USE ITEM",
					fields = if entry.quantity >= 1 then { kind = "UseObtainment", itemId = entry.entryId } else nil,
					reason = if entry.quantity >= 1 then "Uses 1 to unlock a Stand or technique." else "None left.",
				}
			end
			return { label = "NO BELT", fields = nil, reason = entry.beltLegality.disabledReason or "" }
		end
		for _, slot in inventory.belt do
			if slot.entryId == entry.entryId then return { label = "ON BELT", fields = nil, reason = "" } end
		end
		if not entry.beltLegality.canUse then
			return { label = "TO BELT", fields = nil, reason = entry.beltLegality.disabledReason or "Not available." }
		end
		for _, slot in inventory.belt do
			if slot.entryId == nil and slot.legality.canUse then
				return { label = "TO BELT", fields = { kind = "SetBeltSlot", index = slot.index, entryId = entry.entryId }, reason = "" }
			end
		end
		return { label = "TO BELT", fields = nil, reason = "Belt is full. Pick a belt slot to swap." }
	end

	-- Tiered pixel-art Level Frame around the Bag/Character portrait (Lv 1 borderless -> Lv 100 Joestar Star).
	local function applyLevelBorder(frame: Frame, lv: number)
		LevelFrame.apply(frame, lv, 5)
	end

	local function renderBag(current: Snapshot)
		local inventory = hubInventory()
		local stage, place = activeBackdrop(current)
		bagPortrait.setStage(stage)
		bagPlace.Text = string.upper(place)
		applyLevelBorder(bagPortrait.frame, current.character.level)
		bagPortrait.setPlayer(current.character.appearance, current.character.appearanceSprites)
		bagLevel.Text = `LEVEL {current.character.level}` .. (if age() then `   AGE {age()}` else "")
		bagName.Text = displayName()
		local stats = current.stats
		bagStats.Text = if stats then `HP {stats.fight.maxHp}   POW {stats.fight.power}   SPD {stats.fight.speed}` else ""
		filterTabs.set(filter)
		if not inventory then
			for _, tile in itemTiles do tile.set(nil, nil, nil) end
			detailTitle.Text = "The bag opens at the Hub."
			detailLine.Text = ""
			detailReason.Text = ""
			actionButton.frame.Visible = false
			clearButton.frame.Visible = false
			return
		end
		local list = filtered(inventory)
		local pages = math.max(1, math.ceil(#list / BAG_PAGE))
		bagPage = math.clamp(bagPage, 1, pages)
		pageLabel.Text = `PAGE {bagPage} / {pages}`
		prevPage.setEnabled(bagPage > 1)
		nextPage.setEnabled(bagPage < pages)
		local sel = selection
		for _, slotView in inventory.gear do
			local tile = gearTiles[slotView.slot]
			local entry = findEntry(inventory, slotView.entryId)
			tile.set(if entry then entry.item.iconKey else nil, if entry then entry.item.label else nil, nil, rarityOf(entry))
			tile.setSelected(sel ~= nil and sel.kind == "Gear" and sel.slot == slotView.slot)
		end
		for i, tile in beltTiles do
			local slotView = inventory.belt[i]
			tile.frame.Visible = slotView ~= nil
			if slotView then
				local entry = findEntry(inventory, slotView.entryId)
				local quantity = if entry and entry.kind == "Stack" then entry.quantity else nil
				tile.set(if entry then entry.item.iconKey else nil, if entry then entry.item.label else nil,
					if quantity then `x{quantity}` else nil, rarityOf(entry))
				tile.setSelected(sel ~= nil and sel.kind == "Belt" and sel.index == slotView.index)
			end
		end
		local first = (bagPage - 1) * BAG_PAGE
		for i, tile in itemTiles do
			local entry = list[first + i]
			if entry then
				local badge = if entry.kind == "Stack" then `x{entry.quantity}` elseif isEquipped(inventory, entry.entryId) then "E" else nil
				tile.set(entry.item.iconKey, entry.item.label, badge, rarityOf(entry))
				tile.setSelected(sel ~= nil and sel.kind == "Entry" and sel.entryId == entry.entryId)
			else
				tile.set(nil, nil, nil, nil)
				tile.setSelected(false)
			end
		end

		actionButton.frame.Visible = false
		clearButton.frame.Visible = false
		detailReason.Text = ""
		if sel and sel.kind == "Entry" then
			local entry = findEntry(inventory, sel.entryId)
			if entry then
				if entry.kind == "Gear" then
					detailTitle.Text = `{string.upper(entry.item.label)}  {string.upper(entry.rarity)}`
					detailLine.Text = `{SLOT_NAMES[entry.slot]}: {table.concat(entry.baseStatLines, "  ")}`
				else
					detailTitle.Text = `{string.upper(entry.item.label)}  x{entry.quantity}`
					detailLine.Text = entry.item.description
				end
				local plan = actionPlan(inventory)
				if plan then
					actionButton.frame.Visible = true
					actionButton.setText(plan.label)
					actionButton.setStyle(if plan.fields and not busy then "Primary" else "Muted")
					detailReason.Text = plan.reason
				end
			end
		elseif sel and sel.kind == "Gear" then
			local slotView: InventoryTypes.GearSlotView? = nil
			for _, candidate in inventory.gear do
				if candidate.slot == sel.slot then slotView = candidate end
			end
			local entry = if slotView then findEntry(inventory, slotView.entryId) else nil
			detailTitle.Text = `{SLOT_NAMES[sel.slot]} SLOT`
			detailLine.Text = if entry then string.upper(entry.item.label) else "Empty. Pick gear from the bag."
			clearButton.frame.Visible = entry ~= nil
			clearButton.setEnabled(not busy and slotView ~= nil and slotView.legality.canUse)
		elseif sel and sel.kind == "Belt" then
			local slotView = inventory.belt[sel.index]
			local entry = if slotView then findEntry(inventory, slotView.entryId) else nil
			detailTitle.Text = `BELT SLOT {sel.index}`
			detailLine.Text = if entry then string.upper(entry.item.label) else "Empty. Pick a supply from the bag."
			clearButton.frame.Visible = entry ~= nil
			clearButton.setEnabled(not busy and slotView ~= nil and slotView.legality.canUse)
		else
			detailTitle.Text = "PICK AN ITEM"
			detailLine.Text = "Then pick a slot, or press EQUIP."
		end
	end

	local function submit(fields: { [string]: any })
		if busy then return end
		selection = nil
		actions.submit(fields)
	end
	local function toast(reason: string?)
		actions.toast(reason or "Not available.")
	end
	for slot, tile in gearTiles do
		tile.button.Activated:Connect(function()
			local inventory = hubInventory()
			if busy or not inventory then return end
			local sel = selection
			if sel and sel.kind == "Entry" then
				local entry = findEntry(inventory, sel.entryId)
				if entry and entry.kind == "Gear" and entry.slot == slot then
					if entry.equipLegality.canUse then
						submit({ kind = "SetGearSlot", slot = slot, entryId = entry.entryId })
					else
						toast(entry.equipLegality.disabledReason)
					end
					return
				end
			end
			selection = { kind = "Gear", slot = slot :: InventoryTypes.GearSlot }
			rerender()
		end)
	end
	for index, tile in beltTiles do
		tile.button.Activated:Connect(function()
			local inventory = hubInventory()
			if busy or not inventory then return end
			local sel = selection
			if sel and sel.kind == "Entry" then
				local entry = findEntry(inventory, sel.entryId)
				if entry and entry.kind == "Stack" and entry.beltItemId ~= nil then
					if entry.beltLegality.canUse then
						submit({ kind = "SetBeltSlot", index = index, entryId = entry.entryId })
					else
						toast(entry.beltLegality.disabledReason)
					end
					return
				end
			end
			selection = { kind = "Belt", index = index }
			rerender()
		end)
	end
	for i, tile in itemTiles do
		tile.button.Activated:Connect(function()
			local inventory = hubInventory()
			if busy or not inventory then return end
			local entry = filtered(inventory)[(bagPage - 1) * BAG_PAGE + i]
			if not entry then return end
			local sel = selection
			if sel and sel.kind == "Gear" and entry.kind == "Gear" and entry.slot == sel.slot and entry.equipLegality.canUse then
				submit({ kind = "SetGearSlot", slot = sel.slot, entryId = entry.entryId })
				return
			elseif sel and sel.kind == "Belt" and entry.kind == "Stack" and entry.beltItemId ~= nil and entry.beltLegality.canUse then
				submit({ kind = "SetBeltSlot", index = sel.index, entryId = entry.entryId })
				return
			end
			selection = { kind = "Entry", entryId = entry.entryId }
			rerender()
		end)
	end
	actionButton.button.Activated:Connect(function()
		local inventory = hubInventory()
		if busy or not inventory then return end
		local plan = actionPlan(inventory)
		if plan and plan.fields then
			submit(plan.fields)
		elseif plan and plan.reason ~= "" then
			toast(plan.reason)
		end
	end)
	clearButton.button.Activated:Connect(function()
		local sel = selection
		if busy or not sel then return end
		if sel.kind == "Gear" then
			submit({ kind = "SetGearSlot", slot = sel.slot })
		elseif sel.kind == "Belt" then
			submit({ kind = "SetBeltSlot", index = sel.index })
		end
	end)
	prevPage.button.Activated:Connect(function()
		bagPage -= 1
		rerender()
	end)
	nextPage.button.Activated:Connect(function()
		bagPage += 1
		rerender()
	end)

	-- STATS --------------------------------------------------------------------
	local statsPage = pages.Stats
	table.insert(cards, heroCard(statsPage, "Every level gives 3 points. Put them where your fighting style needs them. BUILD shows every number they add up to."))
	local pointsBox = WindowKit.inset(statsPage, "Points", 184, 2, 352, 30, Colors.Row, Colors.RowEdge)
	WindowKit.label(pointsBox, "Star", 6, 0, 18, 30, "★", MenuKit.TEXT, Colors.Gold)
	local pointsTitle = WindowKit.label(pointsBox, "Title", 26, 3, 220, 13, "", MenuKit.SMALL, Colors.Text)
	WindowKit.label(pointsBox, "Hint", 26, 16, 220, 10, "Each + spends one point. Points come back free.", MenuKit.TINY, Colors.Muted)
	local resetButton = WindowKit.button(pointsBox, "Reset", 270, 6, 76, 18, "RESET", "Normal", MenuKit.TINY)
	type StatRow = { amount: TextLabel, bar: (number) -> (), bonus: TextLabel, plus: WindowKit.Button, plusFive: WindowKit.Button }
	local statRows: { [HubTypes.StatId]: StatRow } = {}
	for i, id in STAT_ORDER do
		local text = STAT_TEXT[id]
		local row = WindowKit.inset(statsPage, id, 184, 38 + (i - 1) * 54, 352, 50, Colors.Row, Colors.RowEdge)
		WindowKit.label(row, "Title", 8, 3, 160, 13, text.title, MenuKit.SMALL, text.color)
		WindowKit.label(row, "Line", 8, 16, 250, 10, text.line, MenuKit.TINY, Colors.Muted)
		local bar = WindowKit.bar(row, "Bar", 8, 30, 170, 8, text.color)
		local amount = WindowKit.label(row, "Amount", 184, 27, 70, 14, "", MenuKit.TINY, Colors.Text)
		local bonus = WindowKit.label(row, "Bonus", 8, 38, 250, 12, "", MenuKit.TINY, Colors.GoldHi)
		local plus = WindowKit.button(row, "Plus", 262, 8, 38, 34, "+", "Normal", MenuKit.TITLE)
		local plusFive = WindowKit.button(row, "PlusFive", 304, 8, 42, 34, "+5", "Normal", MenuKit.SMALL)
		statRows[id] = { amount = amount, bar = bar, bonus = bonus, plus = plus, plusFive = plusFive }
		plus.button.Activated:Connect(function()
			local stats = if snapshot then snapshot.stats else nil
			if busy or not stats then return end
			if not stats.spendLegality.canUse then return toast(stats.spendLegality.disabledReason) end
			submit({ kind = "SpendStatPoints", stat = id, amount = 1 })
		end)
		plusFive.button.Activated:Connect(function()
			local stats = if snapshot then snapshot.stats else nil
			if busy or not stats then return end
			if not stats.spendLegality.canUse then return toast(stats.spendLegality.disabledReason) end
			local room = stats.cap - (stats.spent[id] or 0)
			local amount = math.min(5, stats.unspent, room)
			if amount < 1 then return toast(`{STAT_TEXT[id].title} is maxed.`) end
			submit({ kind = "SpendStatPoints", stat = id, amount = amount })
		end)
	end
	resetButton.button.Activated:Connect(function()
		local stats = if snapshot then snapshot.stats else nil
		if busy or not stats then return end
		if not stats.resetLegality.canUse then return toast(stats.resetLegality.disabledReason) end
		submit({ kind = "ResetStatPoints" })
	end)
	local function bonusText(id: HubTypes.StatId, stats: HubTypes.StatsView): string
		local spent = stats.spent[id] or 0
		if id == "Power" then return `+{stats.bonus.power} POWER` end
		if id == "Vitality" then return `+{stats.bonus.maxHp} MAX HP` end
		if id == "Defense" then return `+{stats.bonus.defense} DEFENSE` end
		return `+{stats.bonus.speed} SPEED  ({5 - spent % 5} MORE FOR THE NEXT)`
	end
	local function renderStats(current: Snapshot)
		local stats = current.stats
		if not stats then
			pointsTitle.Text = "STATS NEED THE GAME SERVER"
			return
		end
		pointsTitle.Text = if stats.unspent > 0 then `{stats.unspent} POINTS TO SPEND` else "NO POINTS LEFT"
		pointsTitle.TextColor3 = if stats.unspent > 0 then Colors.GoldHi else Colors.Text
		resetButton.setEnabled(stats.resetLegality.canUse and not busy)
		for id, row in statRows do
			local spent = stats.spent[id] or 0
			row.amount.Text = `{spent} / {stats.cap}`
			row.bar(spent / stats.cap)
			row.bonus.Text = if spent > 0 then bonusText(id, stats) else "NO POINTS YET"
			local can = stats.spendLegality.canUse and spent < stats.cap and not busy
			row.plus.setEnabled(can)
			row.plusFive.setEnabled(can)
		end
	end

	-- SKILLS (Two-Box Layout: EQUIPPED <-> UNEQUIPPED + centered button anchors) -
	local skillsPage = pages.Skills
	table.insert(cards, heroCard(skillsPage, "Equip or unequip unlocked combat moves. Keep a basic attack. Defend is always ready."))
	local eqBox = WindowKit.inset(skillsPage, "EquippedBox", 184, 2, 172, 166, Colors.Row, Colors.Gold)
	local unBox = WindowKit.inset(skillsPage, "UnequippedBox", 360, 2, 176, 166, Colors.Row, Colors.RowEdge)
	local eqHeader = WindowKit.label(eqBox, "Title", 6, 4, 160, 12, "EQUIPPED", MenuKit.TINY, Colors.GoldHi)
	WindowKit.label(unBox, "Title", 6, 4, 164, 12, "UNEQUIPPED / AVAILABLE", MenuKit.TINY, Colors.Cyan)
	local eqScroll, setEqHeight = WindowKit.scroller(eqBox, "EqScroll", 2, 18, 168, 144)
	local slotsDivider = WindowKit.label(eqScroll, "SlotsDivider", 4, 0, 154, 12, "-- SKILL SLOTS --", MenuKit.TINY, Colors.Gold, Enum.TextXAlignment.Center)
	slotsDivider.Visible = false
	local unScroll, setUnHeight = WindowKit.scroller(unBox, "UnScroll", 2, 18, 172, 144)

	local skillDetail = WindowKit.inset(skillsPage, "Detail", 184, 172, 352, 84, Colors.PanelDark, Colors.RowEdge)
	local skillName = WindowKit.label(skillDetail, "Name", 8, 6, 196, 14, "", MenuKit.SMALL, Colors.GoldHi)
	local skillKind = WindowKit.label(skillDetail, "Kind", 8, 22, 196, 10, "", MenuKit.TINY, Colors.Muted)
	local skillCost = WindowKit.label(skillDetail, "Cost", 8, 34, 98, 12, "", MenuKit.TINY, Colors.Text)
	local skillPower = WindowKit.label(skillDetail, "Power", 108, 34, 98, 12, "", MenuKit.TINY, Colors.Text)
	local skillText = WindowKit.paragraph(skillDetail, "Text", 8, 48, 220, 32, "", MenuKit.TINY, Colors.Text)
	local skillStatus = WindowKit.label(skillDetail, "Status", 232, 6, 112, 14, "", MenuKit.TINY, Colors.Gold, Enum.TextXAlignment.Right)
	local skillToggle = WindowKit.button(skillDetail, "ToggleMove", 234, 24, 110, 24, "EQUIP", "Normal", MenuKit.TINY)
	local awaken = WindowKit.button(skillDetail, "AwakenStand", 234, 54, 110, 22, "AWAKEN STAND", "Gold", MenuKit.TINY)
	awaken.button.Activated:Connect(function() submit({ kind = "AwakenStarterStand" }) end)

	local chosenSkill: CombatTypes.SandboxMoveId = "BasicStrike"
	local moveW, moveH = 154, 22
	type SkillRow = { button: WindowKit.Button }
	local eqRows: { [CombatTypes.SandboxMoveId]: SkillRow } = {}
	local unRows: { [CombatTypes.SandboxMoveId]: SkillRow } = {}
	for _, move in MoveCatalog.Moves do
		local bEq = WindowKit.button(eqScroll, move.id, 4, 0, moveW, moveH, string.upper(move.label), "Normal", MenuKit.TINY)
		eqRows[move.id] = { button = bEq }
		bEq.button.Activated:Connect(function()
			chosenSkill = move.id
			rerender()
		end)
		local bUn = WindowKit.button(unScroll, move.id, 4, 0, moveW, moveH, string.upper(move.label), "Normal", MenuKit.TINY)
		unRows[move.id] = { button = bUn }
		bUn.button.Activated:Connect(function()
			chosenSkill = move.id
			rerender()
		end)
	end
	local function equipped(loadout: LoadoutTypes.View, id: CombatTypes.SandboxMoveId): boolean
		return id == "Defend" or id == loadout.equipped.finisherMoveId or table.find(loadout.equipped.slotMoveIds, id) ~= nil
	end
	local function available(loadout: LoadoutTypes.View, id: CombatTypes.SandboxMoveId): boolean
		for _, entry in loadout.available do
			if entry.id == id then return true end
		end
		return false
	end
	skillToggle.button.Activated:Connect(function()
		local loadout = if snapshot then snapshot.loadout else nil
		local id = chosenSkill
		if busy or not loadout or id == "Defend" or not available(loadout, id) then return end
		local nextSlots = table.clone(loadout.equipped.slotMoveIds)
		local finisher = loadout.equipped.finisherMoveId
		if MoveCatalog.ById[id].trait == "Finisher" then
			finisher = if finisher == id then nil else id
		elseif MoveCatalog.isBasic(id) then
			for index, other in nextSlots do
				if MoveCatalog.isBasic(other) then nextSlots[index] = id; break end
			end
		else
			local index = table.find(nextSlots, id)
			if index then
				table.remove(nextSlots, index)
			elseif #nextSlots >= loadout.slotLimit then
				toast("Unequip a move to make room.")
				return
			else
				nextSlots[#nextSlots + 1] = id
			end
		end
		submit({ kind = "SaveLoadout", loadout = { slotMoveIds = nextSlots, finisherMoveId = finisher } })
	end)
	local function renderSkills(current: Snapshot)
		local loadout = current.loadout
		local unCount = 0
		if loadout and chosenSkill ~= "Defend" and not available(loadout, chosenSkill) then chosenSkill = "BasicStrike" end
		local builtinIds: { CombatTypes.SandboxMoveId } = {}
		local slotIds: { CombatTypes.SandboxMoveId } = {}
		for _, move in MoveCatalog.Moves do
			local unlocked = if loadout then (move.id == "Defend" or available(loadout, move.id))
				else table.find(Encounter.Moves, move) ~= nil
			local isEq = unlocked and (not loadout or equipped(loadout, move.id))
			local rEq = eqRows[move.id]
			local rUn = unRows[move.id]
			rEq.button.frame.Visible = unlocked and isEq
			rUn.button.frame.Visible = unlocked and not isEq
			if unlocked and isEq then
				if move.id == "Defend" or MoveCatalog.isBasic(move.id) then
					table.insert(builtinIds, move.id)
				else
					table.insert(slotIds, move.id)
				end
			elseif unlocked and not isEq then
				rUn.button.frame.Position = UDim2.fromOffset(4 + moveW / 2, 4 + moveH / 2 + unCount * 26)
				unCount += 1
				rUn.button.setStyle(if move.id == chosenSkill then "Gold" else "Normal")
				rUn.button.setText(string.upper(move.label))
			end
		end
		local yCursor = 4
		for _, id in builtinIds do
			local move = MoveCatalog.ById[id]
			local rEq = eqRows[id]
			rEq.button.frame.Position = UDim2.fromOffset(4 + moveW / 2, yCursor + moveH / 2)
			rEq.button.setStyle(if id == chosenSkill then "Gold" else "Normal")
			rEq.button.setText((if id == "Defend" then "[FIXED] " else "[BASIC] ") .. string.upper(move.label))
			yCursor += 26
		end
		if #slotIds > 0 then
			slotsDivider.Visible = true
			slotsDivider.Position = UDim2.fromOffset(4, yCursor)
			yCursor += 14
			for _, id in slotIds do
				local move = MoveCatalog.ById[id]
				local rEq = eqRows[id]
				rEq.button.frame.Position = UDim2.fromOffset(4 + moveW / 2, yCursor + moveH / 2)
				rEq.button.setStyle(if id == chosenSkill then "Gold" else "Normal")
				rEq.button.setText("[E] " .. string.upper(move.label))
				yCursor += 26
			end
		else
			slotsDivider.Visible = false
		end
		setEqHeight(yCursor + 6)
		setUnHeight(unCount * 26 + 8)
		awaken.frame.Visible = loadout ~= nil and loadout.starterStandReady == true
		awaken.setEnabled(not busy)
		local move = MoveCatalog.ById[chosenSkill]
		local text = SKILL_TEXT[move.id] or { kind = if move.trait == "Finisher" then "FINISHER" else "MOVE", detail = "" }
		skillName.Text = string.upper(move.label)
		skillKind.Text = `{text.kind}  ·  SCALES WITH {string.upper(move.tag)}`
		skillCost.Text = if move.cost > 0 then `COST: {move.cost} STA` else "COST: FREE"
		skillPower.Text = if move.multiplier > 0 then `PWR: {move.multiplier}x` else "PWR: -"
		skillText.Text = move.description or text.detail
		eqHeader.Text = if loadout then `SKILL SLOTS ({#loadout.equipped.slotMoveIds}/{loadout.slotLimit})` else "SKILL SLOTS"
		local always = move.id == "Defend"
		local allowed = loadout ~= nil and available(loadout, move.id)
		local active = loadout ~= nil and equipped(loadout, move.id)
		skillStatus.Text = if not loadout then "" elseif always then "ALWAYS READY" elseif not allowed then "LOCKED"
			elseif active then "EQUIPPED" else "UNEQUIPPED"
		skillToggle.frame.Visible = not always and allowed and not (active and MoveCatalog.isBasic(move.id))
		skillToggle.setText(if MoveCatalog.isBasic(move.id) then "SET BASIC" elseif active then "UNEQUIP ->" else "<- EQUIP")
		skillToggle.setEnabled(not busy and allowed and not always)
	end

	-- BUILD --------------------------------------------------------------------
	local buildPage = pages.Build
	table.insert(cards, heroCard(buildPage, "Who you are, and every number and power you carry into a fight."))
	local buildScroll, setBuildHeight = WindowKit.scroller(buildPage, "Sheet", 184, 2, 352, 254)
	local function renderBuild(current: Snapshot)
		for _, child in buildScroll:GetChildren() do
			if child:IsA("GuiObject") then child:Destroy() end
		end
		local y = 4
		local function section(title: string)
			WindowKit.label(buildScroll, `S{y}`, 6, y, 330, 14, title, MenuKit.SMALL, Colors.Gold)
			WindowKit.frame(buildScroll, `L{y}`, 6, y + 15, 330, 1, Colors.Divider)
			y += 20
		end
		local function row(left: string, right: string, color: Color3?)
			WindowKit.label(buildScroll, `A{y}`, 10, y, 170, 12, left, MenuKit.TINY, Colors.Text)
			WindowKit.label(buildScroll, `B{y}`, 150, y, 184, 12, right, MenuKit.TINY, color or Colors.GoldHi, Enum.TextXAlignment.Right)
			y += 14
		end
		local function note(text: string, color: Color3?)
			local label = WindowKit.paragraph(buildScroll, `N{y}`, 10, y, 324, 24, text, MenuKit.TINY, color or Colors.Muted)
			label.Size = UDim2.fromOffset(324, 24)
			y += 26
		end
		local character = current.character
		local identity = options.identity
		section("IDENTITY")
		row("NAME", displayName())
		if identity and identity.bloodline then row("BLOODLINE", string.upper(identity.bloodline)) end
		if identity and identity.gender then row("GENDER", string.upper(identity.gender)) end
		row("ORIGIN", if character.origin then string.upper(OriginSelect.displayName(character.origin)) else "NOT CHOSEN")
		section("PROGRESS")
		row("LEVEL", `{character.level}`)
		if lineage then
			row("AGE", `{lineage.age.currentAge}`)
			row("GENERATION", `{lineage.generation}`)
			row("RECOVERIES", `{lineage.recoveryLedger.recoveriesRemaining} / {lineage.recoveryLedger.maxRecoveries}`)
		end
		row("YEN", `{character.yen}`)
		for _, part in current.parts or {} do
			if part.state ~= "Locked" then
				row(`PART {part.part}`, `{part.clearedNodes} / {part.totalNodes} CLEARED`, if part.castleCleared then Colors.Emerald else nil)
			end
		end
		local stats = current.stats
		if stats then
			section("FIGHT NUMBERS")
			row("MAX HP", `{stats.fight.maxHp}`)
			row("POWER", `{stats.fight.power}`)
			row("DEFENSE", `{stats.fight.defense}  ({math.floor(math.min(51, stats.fight.defense * 0.2))}% LESS DAMAGE)`)
			row("SPEED", `{stats.fight.speed}`)
			row("STAMINA", `{stats.fight.stamina}`)
			row("PRECISION", `+{stats.fight.precision}%`)
			row("STAT POINTS", `{stats.unspent} TO SPEND`)
		end
		section("LOADOUT")
		local inventory = hubInventory()
		if inventory then
			for _, slotView in inventory.gear do
				local entry = findEntry(inventory, slotView.entryId)
				row(SLOT_NAMES[slotView.slot], if entry then string.upper(entry.item.label) else "-", if entry then nil else Colors.Disabled)
				if entry and entry.kind == "Gear" and #entry.baseStatLines > 0 then
					note(table.concat(entry.baseStatLines, "  "), Colors.Emerald)
				end
			end
		else
			note("Open the Bag at the Hub to see your gear.")
		end
		section("POWERS")
		local any = false
		if stats and stats.bonus.power + stats.bonus.maxHp + stats.bonus.defense + stats.bonus.speed > 0 then
			any = true
			note(`STAT POINTS: +{stats.bonus.power} POWER, +{stats.bonus.maxHp} MAX HP, +{stats.bonus.defense} DEFENSE, +{stats.bonus.speed} SPEED`, Colors.Emerald)
		end
		if lineage then
			for _, branch in lineage.bloodlineTree.branches do
				for _, node in branch.nodes do
					if node.rank > 0 then
						any = true
						note(`{string.upper(node.label)} {node.rank}/{node.maxRank}: {node.description}`, Colors.Text)
					end
				end
			end
			local heirlooms = lineage.heirlooms
			for _, id in heirlooms.carriedIds do
				for _, entry in heirlooms.catalog do
					if entry.id == id then
						any = true
						local attuned = if heirlooms.attunedId == id then " (ATTUNED)" else ""
						note(`{string.upper(entry.label)}{attuned}: {entry.description}`, Colors.GoldHi)
					end
				end
			end
		end
		if not any then note("No powers yet. Bloodline upgrades, heirlooms and stat points show up here.") end
		local ownedStands = if current.loadout then current.loadout.ownedStands else nil
		local equippedStand = if current.loadout then current.loadout.equippedStand else nil
		if ownedStands and #ownedStands > 0 then
			section("OWNED STANDS")
			for _, standId in ownedStands do
				local entry = BuildCatalog.StandsById[standId]
				local labelText = if entry then string.upper(entry.name) else string.upper(standId)
				local isEq = standId == equippedStand
				local btn = WindowKit.button(buildScroll, `Stand_{standId}`, 10, y, 324, 20,
					if isEq then `✓ {labelText} (EQUIPPED)` else `EQUIP {labelText}`,
					if isEq then "Gold" else "Normal", MenuKit.TINY)
				btn.setEnabled(not busy and not isEq)
				btn.button.Activated:Connect(function()
					submit({ kind = "EquipStand", standId = standId })
				end)
				y += 24
			end
		end
		setBuildHeight(y + 8)
	end

	-- JOJOPEDIA ----------------------------------------------------------------
	local pedia = pages.JoJopedia
	local found = WindowKit.label(pedia, "Found", 8, 0, 300, 12, "", MenuKit.TINY, Colors.Text)
	local foundBar = WindowKit.bar(pedia, "FoundBar", 8, 13, 528, 5, Colors.Emerald)
	local pediaPart = 1
	local partNames: { string } = {}
	for _, part in CampaignParts.Parts do table.insert(partNames, `Part {part.storyPart}`) end
	local partTabs = WindowKit.tabs(pedia, 8, 22, 528, 16, partNames, function(name)
		pediaPart = tonumber(string.match(name, "%d+")) or 1
		rerender()
	end)
	local pediaScroll, setPediaHeight = WindowKit.scroller(pedia, "List", 8, 42, 180, 214)
	local pediaDetail = WindowKit.inset(pedia, "Detail", 194, 42, 342, 214, Colors.Row, Colors.RowEdge)
	local pediaImage = WindowKit.portrait(pediaDetail, "Picture", 8, 8, 120, 100)
	local pediaName = WindowKit.paragraph(pediaDetail, "Name", 136, 8, 200, 28, "", MenuKit.SMALL, Colors.Text)
	local pediaKind = WindowKit.label(pediaDetail, "Kind", 136, 38, 200, 12, "", MenuKit.TINY, Colors.Gold)
	local pediaState = WindowKit.label(pediaDetail, "State", 136, 52, 200, 12, "", MenuKit.TINY, Colors.Emerald)
	local pediaHook = WindowKit.paragraph(pediaDetail, "Hook", 136, 66, 200, 44, "", MenuKit.TINY, Colors.Text)
	local pediaMore = WindowKit.paragraph(pediaDetail, "More", 8, 114, 326, 96, "", MenuKit.TINY, Colors.Muted)
	local pediaChosen: { [number]: number } = {}

	local function renderPedia(current: Snapshot)
		local total, seen = 0, 0
		for _, part in CampaignParts.Parts do
			total += #part.nodes
			seen += partCleared(current, part.storyPart)
		end
		found.Text = `{seen} / {total} FOES DEFEATED`
		foundBar(if total > 0 then seen / total else 0)
		partTabs.set(`Part {pediaPart}`)
		local part = PartArt.data(pediaPart)
		local cleared = partCleared(current, pediaPart)
		local chosen = pediaChosen[pediaPart] or 1
		for _, child in pediaScroll:GetChildren() do
			if child:IsA("GuiObject") then child:Destroy() end
		end
		local y = 2
		local lastKind = ""
		for index, node in part.nodes do
			local kind = if node.kind == "Flag" then "FLAGS" elseif node.kind == "Dungeon" then "DUNGEONS" else "CASTLE"
			if kind ~= lastKind and kind == "CASTLE" then
				WindowKit.label(pediaScroll, `H{index}`, 4, y, 160, 12, kind, MenuKit.TINY, Colors.Gold)
				y += 14
			end
			lastKind = kind
			local known = index <= cleared
			local nextUp = index == cleared + 1
			local text = if known or nextUp then string.upper(node.opponent) else "???"
			local button = WindowKit.button(pediaScroll, `Node{index}`, 2, y, 164, 20, text, if index == chosen then "Gold" else "Normal", MenuKit.TINY)
			button.button.TextXAlignment = Enum.TextXAlignment.Left
			button.button.TextTruncate = Enum.TextTruncate.AtEnd
			local mark = if node.kind == "Flag" then "F" elseif node.kind == "Dungeon" then "D" else "C"
			button.setText(`  {mark}  {text}`)
			button.button.Activated:Connect(function()
				pediaChosen[pediaPart] = index
				rerender()
			end)
			y += 23
		end
		setPediaHeight(y + 4)

		local node = part.nodes[chosen]
		local known = chosen <= cleared
		local nextUp = chosen == cleared + 1
		pediaImage.setStage(WindowKit.asset(node.stageAssetKey) or WindowKit.asset(PartArt.style(pediaPart).stageKey))
		pediaName.Text = if known or nextUp then string.upper(node.opponent) else "???"
		local kind = if node.kind == "Flag" then "FLAG" elseif node.kind == "Dungeon" then "DUNGEON" else "BOSS"
		pediaKind.Text = `{kind} / {string.upper(node.location)}`
		pediaState.Text = if known then "DEFEATED" elseif nextUp then "UP NEXT" else "NOT MET YET"
		pediaState.TextColor3 = if known then Colors.Emerald elseif nextUp then Colors.GoldHi else Colors.Disabled
		if not (known or nextUp) then
			pediaHook.Text = "Beat the fights before this one to learn about it."
			pediaMore.Text = ""
			return
		end
		pediaHook.Text = node.hook
		local lines: { string } = {}
		if node.kind == "Dungeon" then
			local waves: { string } = {}
			for _, approach in node.approaches do table.insert(waves, `{string.upper(approach.opponent)}: {approach.hook}`) end
			table.insert(lines, "FIRST WAVE, ONE OF:  " .. table.concat(waves, "   "))
		elseif node.kind == "Castle" then
			for index, phase in node.phases do
				local moves: { string } = {}
				for _, move in phase.moves do table.insert(moves, `{string.upper(move.name)} - {move.detail}`) end
				table.insert(lines, `PHASE {index}:  ` .. table.concat(moves, "   "))
			end
		end
		table.insert(lines, "REWARDS:  YEN EVERY WIN.  +1 LEVEL ON THE FIRST CLEAR" .. (if node.kind == "Castle" then ", AND A SHOT AT THE BOSS SET." else "."))
		pediaMore.Text = table.concat(lines, "\n")
	end

	-- Shared -------------------------------------------------------------------
	function rerender()
		local current = snapshot
		tabs.set(tab)
		for name, page in pages do
			page.Visible = name == tab
		end
		if not current then return end
		drawCards(current)
		if tab == "Bag" then
			renderBag(current)
		elseif tab == "Stats" then
			renderStats(current)
		elseif tab == "Skills" then
			renderSkills(current)
		elseif tab == "Build" then
			renderBuild(current)
		else
			renderPedia(current)
		end
	end

	-- Age, generation and powers come from the lineage server.
	task.spawn(function()
		local client = if actions.isMock then nil else actions.lineage()
		if not client or not alive then return end
		local result = client:refresh()
		if result.ok and alive then
			lineage = client:snapshot()
			rerender()
		end
	end)

	return {
		render = function(current: Snapshot)
			local firstDraw = snapshot == nil
			if firstDraw and current.focusPart then
				pediaPart = current.focusPart
			end
			snapshot = current
			local inventory = hubInventory()
			local sel = selection
			if inventory and sel and sel.kind == "Entry" and not findEntry(inventory, sel.entryId) then
				selection = nil
			end
			rerender()
		end,
		setBusy = function(value: boolean)
			busy = value
			rerender()
		end,
		setTab = function(next: Tab)
			tab = next
			rerender()
		end,
		destroy = function()
			alive = false
			window.destroy()
		end,
	}
end

return CharacterWindow
