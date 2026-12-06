--!strict
-- The single Public Hub. Shop (restock and gear), Bag (inventory, gear and
-- belt loadout), Party (recruit when offered), the three Phase 4 stations
-- (Blacksmith, Cyberware Clinic and D'Arby's Parlor, each drawn over the Hub,
-- see Phase4/), the Hall of Ancestors (Lineage/), and Set Out to the Act Map.
--
-- Layout (native px):
--   top bar       0..14    title, level, Yen
--   left column   0..100   player preview, origin, station buttons, Set Out
--   content       104..316 the open station

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local ServerDirectory = require(ReplicatedStorage.Shared.Core.ServerDirectory)
local DevAuth = require(ReplicatedStorage.Shared.Core.DevAuth)
local CombatTypes = require(ReplicatedStorage.Shared.Contracts.CombatTypes)
local HubTypes = require(ReplicatedStorage.Shared.Contracts.HubTypes)
local CampaignParts = require(ReplicatedStorage.Shared.Data.CampaignPartsData)
local InventoryTypes = require(ReplicatedStorage.Shared.Contracts.InventoryTypes)
local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local FighterSprite = require(script.Parent.Parent.Battle.FighterSprite)
local OriginSelect = require(script.Parent.Parent.Battle.OriginSelect)
local CampaignUi = require(script.Parent.CampaignUi)
local MenuKit = require(script.Parent.Parent.Title.MenuKit)
local Screen = require(script.Parent.Screen)
local Remote = require(ReplicatedStorage.Shared.Contracts.RemoteContract)
local PublicHubView = require(script.Parent.PublicHubView)
local MoriohHubScene = require(script.Parent.MoriohHubScene)
local BlacksmithScreen = require(script.Parent.Parent.Phase4.BlacksmithScreen)
local ClinicScreen = require(script.Parent.Parent.Phase4.ClinicScreen)
local ParlorScreen = require(script.Parent.Parent.Phase4.ParlorScreen)
local HallScreen = require(script.Parent.Parent.Lineage.HallScreen)
local ActivitiesScreen = require(script.Parent.Parent.Activities.ActivitiesScreen)
local WindowKit = require(script.Parent.Windows.WindowKit)
local CharacterWindow = require(script.Parent.Windows.CharacterWindow)
local BazaarWindow = require(script.Parent.Windows.BazaarWindow)
local PartyWindow = require(script.Parent.Windows.PartyWindow)
local PartSelect = require(script.Parent.Windows.PartSelect)
local StationWindow = require(script.Parent.Windows.StationWindow)
local LevelFrame = require(script.Parent.Windows.LevelFrame)
local HolyWarPlayerList = require(script.Parent.Windows.HolyWarPlayerList)
local PlayerInspectModal = require(script.Parent.Windows.PlayerInspectModal)
local PartyHud = require(script.Parent.Windows.PartyHud)
local MapTypes = require(ReplicatedStorage.Shared.Contracts.MapTypes)
local SettingsScreen = require(script.Parent.Parent.Title.SettingsScreen)
local PlayerAttributes = require(ReplicatedStorage.Shared.Contracts.PlayerAttributes)

type Snapshot = HubTypes.CampaignSnapshot
type ShopOffer = HubTypes.ShopOffer
type Inventory = InventoryTypes.InventoryView
type Entry = InventoryTypes.InventoryEntry

local Colors = PixelUi.Colors
local Palette = CampaignUi.Colors
local Limits = CombatTypes.Phase2Limits

local CONTENT_X = 104
local SHOP_ROWS = 6
local BAG_COLUMNS = 3
local BAG_ROWS = 3
local BAG_PAGE = BAG_COLUMNS * BAG_ROWS
local BELT_TILES = 3
local SLOT_SHORT: { [string]: string } = { Weapon = "WPN", Head = "HEAD", Body = "BODY", Accessory = "ACC" }

type Station = "Shop" | "Bag" | "Party"
type Phase4Station = "Smith" | "Clinic" | "Parlor"
-- An open Phase 4 station overlay.
type Overlay = { destroy: (self: any) -> () }
-- An open Bag or Party window (Windows/), drawn over the town at 85% size.
type Popup = { render: (snapshot: Snapshot) -> (), setBusy: (busy: boolean) -> (), destroy: () -> () }
type Selection = { kind: "Entry", entryId: string } | { kind: "Gear", slot: InventoryTypes.GearSlot } | { kind: "Belt", index: number }

local HubScreen = {}

function HubScreen.new(root: Frame, actions: Screen.Actions): Screen.Screen
	local frame = PixelUi.frame(root, "Hub", 0, 0, 320, 180, Palette.Backdrop)
	local topBar = CampaignUi.topBar(frame)
	local campaignRemotes = ReplicatedStorage.Shared:FindFirstChild(Remote.Campaign.FolderName)
	local stationRemote = if campaignRemotes then campaignRemotes:FindFirstChild(Remote.Campaign.OpenHubStation.name) else nil
	local town = if not actions.isMock and stationRemote and stationRemote:IsA("RemoteEvent") then PublicHubView.start(root) else nil

	-- Left column.
	local stage = PixelUi.box(frame, "Stage", 2, 16, 98, 78, Palette.PurpleDark)
	PixelUi.frame(stage, "Floor", 1, 64, 96, 13, Colors.Floor)
	local preview = CampaignUi.preview(stage, "Preview", 0, -24)
	local originLabel = PixelUi.label(frame, "Origin", 2, 95, 98, 9, "", Colors.TextDim, Enum.TextXAlignment.Center)
	local stationButtons: { [Station]: CampaignUi.Button } = {
		Shop = CampaignUi.button(frame, "ShopTab", 4, 105, 46, 11, "SHOP"),
		Bag = CampaignUi.button(frame, "BagTab", 52, 105, 46, 11, "BAG"),
		Party = CampaignUi.button(frame, "PartyTab", 4, 117, 46, 11, "PARTY"),
	}
	-- Phase 4 stations open over the Hub.
	local phase4Buttons: { [Phase4Station]: CampaignUi.Button } = {
		Smith = CampaignUi.button(frame, "SmithTab", 4, 129, 46, 11, "SMITH"),
		Clinic = CampaignUi.button(frame, "ClinicTab", 52, 129, 46, 11, "CLINIC"),
		Parlor = CampaignUi.button(frame, "ParlorTab", 4, 141, 94, 11, "D'ARBY'S PARLOR"),
	}
	-- The Hall of Ancestors (Lineage) also opens over the Hub.
	local hallButton = CampaignUi.button(frame, "HallTab", 4, 153, 94, 11, "HALL OF ANCESTORS")
	-- Activities (Auto-Battle and Expeditions) open over the Hub too.
	local activityButton = CampaignUi.button(frame, "ActivityTab", 52, 117, 46, 11, "ACTIVITY")
	local PHASE4_NAME: { [Phase4Station]: string } = {
		Smith = "The Blacksmith",
		Clinic = "The Clinic",
		Parlor = "D'Arby's Parlor",
	}
	local setOut = CampaignUi.button(frame, "SetOut", 4, 165, 94, 13, "SET OUT >")
	local townControls = PixelUi.frame(root, "TownControls", 0, 0, 320, 180)
	-- Drawn on the window layer's 640x360 grid, so the buttons match the windows.
	local townButtons = WindowKit.frame(townControls, "Buttons", 0, 0, WindowKit.W, WindowKit.H)
	local townScale = Instance.new("UIScale")
	townScale.Scale = 0.5
	townScale.Parent = townButtons
	townButtons.ZIndex = 2
	-- Pixel Lineage-scaled Top-Left Player Card (Avatar + LevelFrame + Name/Title/XP; action bar lives at bottom center)
	local function formatCompact(value: number): string
		local whole = math.floor(value)
		if whole >= 1000000 then
			return string.format("%.1fM", whole / 1000000)
		elseif whole >= 10000 then
			return string.format("%.1fK", whole / 1000)
		end
		return tostring(whole)
	end
	local hudBar = MenuKit.panel(townButtons, "PlayerCard", 6, 5, 276, 36, nil, MenuKit.Colors.Border, Color3.fromRGB(20, 14, 34)).frame
	local hudAvatarBox = WindowKit.frame(hudBar, "AvatarBox", 4, 4, 28, 28, MenuKit.Colors.Input)
	hudAvatarBox.ZIndex = 3
	local hudAvatarImg = Instance.new("ImageLabel")
	hudAvatarImg.Name = "Thumb"
	hudAvatarImg.BackgroundTransparency = 1
	hudAvatarImg.Size = UDim2.fromScale(1, 1)
	hudAvatarImg.ZIndex = 3
	hudAvatarImg.Parent = hudAvatarBox
	task.spawn(function()
		local ok, thumb = pcall(function()
			return Players:GetUserThumbnailAsync(Players.LocalPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
		end)
		if ok and thumb and hudAvatarImg.Parent then
			hudAvatarImg.Image = thumb
		end
	end)
	LevelFrame.apply(hudAvatarBox, 1, 5)
	local isDevUser = DevAuth.isAllowed(Players.LocalPlayer.UserId, RunService:IsStudio())
	local hudName = WindowKit.label(hudBar, "Name", 38, 2, 108, 12, string.upper(Players.LocalPlayer.DisplayName), 9, MenuKit.Colors.GoldHi)
	local hudTitle = WindowKit.label(hudBar, "Title", 38, 13, 108, 10, if isDevUser then "<DEVELOPER>" else "<STAND USER>", 7, Color3.fromRGB(196, 152, 255))
	local hudXpOuter = WindowKit.frame(hudBar, "XpTrack", 38, 25, 232, 6, Color3.fromRGB(12, 8, 22))
	local hudXpFill = WindowKit.frame(hudXpOuter, "Fill", 0, 0, 40, 6, Color3.fromRGB(126, 86, 232))
	local hudLvYen = WindowKit.label(hudBar, "LvYen", 148, 2, 122, 12, "LV 1  ·  0 Y", 8, MenuKit.Colors.Text, Enum.TextXAlignment.Right)
	hudLvYen.TextTruncate = Enum.TextTruncate.None

	-- Bottom-center Town Action Dock so BAG, PARTY, CHARACTER & SET OUT are always obvious.
	local dockBg = MenuKit.panel(townButtons, "BottomDock", (WindowKit.W - 388) // 2, WindowKit.H - 34, 388, 30, nil, MenuKit.Colors.Border, Color3.fromRGB(18, 12, 32)).frame
	dockBg.ZIndex = 4
	local townBag = WindowKit.button(dockBg, "Bag", 8, 4, 72, 22, "BAG", "Normal", 9)
	local townParty = WindowKit.button(dockBg, "Party", 86, 4, 80, 22, "PARTY", "Normal", 9)
	local townCharacter = WindowKit.button(dockBg, "Character", 172, 4, 98, 22, "CHARACTER", "Normal", 9)
	local townSetOut = WindowKit.button(dockBg, "SetOut", 276, 4, 104, 22, "SET OUT >", "Primary", 9)
	-- Set below, once the station handlers exist.
	local townScene: MoriohHubScene.Scene? = nil
	-- Compact Top-Right: Server Name + SERVER AGE + compact SETTINGS & MENU pills.
	local serverBox = WindowKit.frame(townButtons, "ServerInfo", 332, 5, 166, 26)
	local serverName = if game.JobId ~= "" then ServerDirectory.nameFor(game.JobId) else "MORIOH STUDIO"
	local serverTitle = WindowKit.label(serverBox, "Name", 0, 1, 166, 12, string.upper(serverName), 8, MenuKit.Colors.GoldHi, Enum.TextXAlignment.Right)
	serverTitle.TextStrokeTransparency = 0.2
	local clockLabel = WindowKit.label(serverBox, "Clock", 0, 13, 166, 12, "", 8, MenuKit.Colors.Text, Enum.TextXAlignment.Right)
	clockLabel.TextStrokeTransparency = 0.25
	local function formatServerAge(totalSeconds: number): string
		local sec = math.max(0, math.floor(totalSeconds))
		local hours = sec // 3600
		local mins = (sec % 3600) // 60
		local rem = sec % 60
		if hours > 0 then
			return string.format("SERVER AGE %dh %02dm", hours, mins)
		end
		return string.format("SERVER AGE %02d:%02d", mins, rem)
	end
	local function tickClock()
		clockLabel.Text = formatServerAge(workspace.DistributedGameTime)
	end
	tickClock()
	local clockAlive = true
	task.spawn(function()
		while clockAlive do
			task.wait(1)
			if clockAlive then tickClock() end
		end
	end)
	-- Compact SETTINGS + MENU pills on far top-right; MENU first press asks, second confirms.
	local townSettings = WindowKit.button(townButtons, "Settings", 502, 8, 58, 22, "SETTINGS", "Normal", 7)
	local townMenu = WindowKit.button(townButtons, "MainMenu", 564, 8, 70, 22, "MENU", "Normal", 8)
	local menuArmedAt = -math.huge
	townMenu.button.Activated:Connect(function()
		local now = os.clock()
		if now - menuArmedAt > 3 then
			menuArmedAt = now
			townMenu.setText("REJOIN?")
			task.delay(3, function()
				if os.clock() - menuArmedAt >= 3 then townMenu.setText("MENU") end
			end)
			return
		end
		menuArmedAt = -math.huge
		townMenu.setText("LEAVING...")
		if RunService:IsStudio() then
			actions.toast("Main menu rejoins the game; that only works in a live server.")
			townMenu.setText("MENU")
			return
		end
		local ok = pcall(function()
			TeleportService:Teleport(game.PlaceId, Players.LocalPlayer)
		end)
		if not ok then
			actions.toast("Couldn't reach the main menu. Try again.")
			townMenu.setText("MENU")
		end
	end)
	local windowLayer = WindowKit.layer(root)
	local inspectOverlay: PlayerInspectModal.Handle? = nil
	local function closeInspect()
		local open = inspectOverlay
		inspectOverlay = nil
		if open then open.destroy() end
	end
	local function openInspect(plr: Player)
		closeInspect()
		inspectOverlay = PlayerInspectModal.open(windowLayer, {
			player = plr,
			snapshot = snapshot,
			identity = actions.identity :: any,
			toast = actions.toast,
			onClose = function()
				inspectOverlay = nil
			end,
		})
	end

	-- Mount Holy War X custom player list (affiliation is strictly Gang/Guild, never clan/bloodline).
	local currentLevelRef = 1
	local function computeTopSafeY(): number
		local insetTop = GuiService:GetGuiInset().Y
		local rootH = root.AbsoluteSize.Y
		local screenPerHudPx = if rootH > 0 then (rootH / WindowKit.H) else 2
		return math.clamp(math.ceil(insetTop / math.max(1, screenPerHudPx)) + 8, 32, 48)
	end
	local initialTopY = computeTopSafeY()
	local playerList = HolyWarPlayerList.mount(townControls, {
		getLocalLevel = function() return currentLevelRef end,
		getLocalClan = function()
			local g = Players.LocalPlayer:GetAttribute(PlayerAttributes.Guild)
			return if type(g) == "string" and g ~= "" then g else nil
		end,
		topY = initialTopY + 28,
		toast = actions.toast,
		onInspect = openInspect,
	})
	local partyHud = PartyHud.mount(townControls, {
		topY = initialTopY + 2,
		toast = actions.toast,
		onLaunchFlagLobby = function(lobby: PartyHud.Lobby)
			if not busy then
				actions.submit({
					kind = "PrepareFlagRun",
					nodeId = lobby.nodeId,
					playOptionId = lobby.playOptionId,
					lobbyId = lobby.id,
				})
			end
		end,
	})
	local function applyTopSafeLayout()
		local topY = computeTopSafeY()
		hudBar.Position = UDim2.fromOffset(6, topY)
		serverBox.Position = UDim2.fromOffset(332, topY)
		townSettings.frame.Position = UDim2.fromOffset(502, topY + 2)
		townMenu.frame.Position = UDim2.fromOffset(564, topY + 2)
		playerList.setTopY(topY + 28)
		partyHud.setTopY(topY + 2)
	end
	applyTopSafeLayout()
	local safeSizeConn = root:GetPropertyChangedSignal("AbsoluteSize"):Connect(applyTopSafeLayout)
	local settingsOverlay: SettingsScreen.Page? = nil
	townSettings.button.Activated:Connect(function()
		if settingsOverlay then
			settingsOverlay.destroy()
			settingsOverlay = nil
			return
		end
		settingsOverlay = SettingsScreen.new(windowLayer, {
			back = function()
				if settingsOverlay then
					settingsOverlay.destroy()
					settingsOverlay = nil
				end
			end,
			toast = actions.toast,
		})
	end)
	local backToTown = CampaignUi.button(frame, "BackToTown", 4, 155, 94, 23, "BACK TO TOWN")
	local townConnection: RBXScriptConnection? = nil
	-- The Bazaar is the Hub's own Shop page, shown in an 85% window over the town.
	local shopWindow: StationWindow.Host? = nil
	local function closeShop()
		local window = shopWindow
		if not window then return end
		shopWindow = nil
		frame.Parent = root
		frame.Visible = false
		window.destroy()
	end
	local function showTown(visible: boolean)
		if not town then return end
		if visible then closeShop() end
		town.showTown(visible)
		townControls.Visible = visible
		if townScene then townScene.setVisible(visible) end
		frame.Visible = not visible
	end
	townControls.Visible = false
	backToTown.outline.Visible = town ~= nil
	if town then
		stationButtons.Shop.outline.Visible = false
		for _, button in phase4Buttons do button.outline.Visible = false end
		hallButton.outline.Visible = false
		activityButton.outline.Visible = false
		setOut.outline.Visible = false
		showTown(true)
	end

	local content = PixelUi.frame(frame, "Content", CONTENT_X, 16, 214, 162)

	-- Shop -------------------------------------------------------------------
	local shop = PixelUi.frame(content, "Shop", 0, 0, 214, 162)
	PixelUi.label(shop, "Title", 2, 0, 120, 9, "SHOP", Palette.Gold)
	PixelUi.label(shop, "Note", 90, 0, 122, 9, "RESTOCK THE PARTY BELT", Colors.TextDim, Enum.TextXAlignment.Right)
	type ShopRow = {
		root: Frame,
		tile: CampaignUi.Tile,
		name: TextLabel,
		price: TextLabel,
		minus: CampaignUi.Button,
		qty: TextLabel,
		plus: CampaignUi.Button,
		buy: CampaignUi.Button,
	}
	local shopRows: { ShopRow } = {}
	for i = 1, SHOP_ROWS do
		local row = PixelUi.frame(shop, `Offer{i}`, 0, 10 + (i - 1) * 20, 214, 19)
		local tile = CampaignUi.tile(row, "Icon", 2, 0, 16, "")
		shopRows[i] = {
			root = row,
			tile = tile,
			name = PixelUi.label(row, "Name", 22, 0, 98, 9, "", Colors.Text),
			price = PixelUi.label(row, "Price", 22, 9, 98, 9, "", Palette.Yen),
			minus = CampaignUi.button(row, "Minus", 122, 3, 12, 12, "-"),
			qty = PixelUi.label(row, "Qty", 134, 3, 16, 12, "1", Colors.Text, Enum.TextXAlignment.Center),
			plus = CampaignUi.button(row, "Plus", 150, 3, 12, 12, "+"),
			buy = CampaignUi.button(row, "Buy", 166, 2, 46, 14, "BUY"),
		}
	end
	local shopHint = PixelUi.label(shop, "Hint", 2, 134, 210, 9, "", Colors.TextDim)
	local shopHint2 = PixelUi.label(shop, "Hint2", 2, 144, 210, 9, "", Colors.TextDim)

	-- Bag --------------------------------------------------------------------
	local bag = PixelUi.frame(content, "Bag", 0, 0, 214, 162)
	PixelUi.label(bag, "GearTitle", 2, 0, 100, 9, "GEAR", Palette.Gold)
	local gearTiles: { [string]: CampaignUi.Tile } = {}
	for i, slot in InventoryTypes.GearSlots do
		local column = (i - 1) % 2
		local row = (i - 1) // 2
		gearTiles[slot] = CampaignUi.tile(bag, `Gear{slot}`, 2 + column * 36, 10 + row * 36, 32, SLOT_SHORT[slot])
	end
	PixelUi.label(bag, "BeltTitle", 2, 82, 104, 9, "BELT", Palette.Gold)
	local beltTiles: { CampaignUi.Tile } = {}
	for i = 1, BELT_TILES do
		beltTiles[i] = CampaignUi.tile(bag, `Belt{i}`, 2 + (i - 1) * 36, 92, 32, `{i}`)
	end
	PixelUi.label(bag, "BagTitle", 112, 0, 60, 9, "ITEMS", Palette.Gold)
	local pageLabel = PixelUi.label(bag, "Page", 150, 0, 40, 9, "", Colors.TextDim, Enum.TextXAlignment.Center)
	local prevPage = CampaignUi.button(bag, "PrevPage", 140, 0, 12, 9, "<")
	local nextPage = CampaignUi.button(bag, "NextPage", 190, 0, 12, 9, ">")
	local bagTiles: { CampaignUi.Tile } = {}
	for i = 1, BAG_PAGE do
		local column = (i - 1) % BAG_COLUMNS
		local row = (i - 1) // BAG_COLUMNS
		bagTiles[i] = CampaignUi.tile(bag, `Item{i}`, 112 + column * 34, 10 + row * 34, 32, "")
	end
	local detailTitle = PixelUi.label(bag, "DetailTitle", 2, 130, 150, 9, "", Colors.Text)
	local detailLine = PixelUi.label(bag, "DetailLine", 2, 140, 150, 9, "", Colors.TextDim)
	local detailReason = PixelUi.label(bag, "DetailReason", 2, 150, 150, 9, "", Colors.TextDim)
	local actionButton = CampaignUi.button(bag, "Action", 154, 132, 58, 14, "")
	local clearButton = CampaignUi.button(bag, "Clear", 154, 147, 58, 14, "REMOVE")

	-- Party ------------------------------------------------------------------
	local party = PixelUi.frame(content, "Party", 0, 0, 214, 162)
	PixelUi.label(party, "Title", 2, 0, 120, 9, "PARTY", Palette.Gold)
	local companionStage = PixelUi.box(party, "Stage", 2, 12, 98, 98, Palette.PurpleDark)
	PixelUi.frame(companionStage, "Floor", 1, 84, 96, 13, Colors.Floor)
	local companionHolder = PixelUi.frame(companionStage, "Holder", 0, -4, 96, 96)
	local companionName = PixelUi.label(party, "Name", 106, 14, 106, 10, "", Colors.Text)
	local companionState = PixelUi.label(party, "State", 106, 25, 106, 9, "", Colors.TextDim)
	local companionText = PixelUi.label(party, "Description", 106, 38, 106, 50, "", Colors.Text)
	companionText.TextWrapped = true
	companionText.TextYAlignment = Enum.TextYAlignment.Top
	local recruitButton = CampaignUi.button(party, "Recruit", 106, 94, 106, 16, "RECRUIT")
	local partyHint = PixelUi.label(party, "Hint", 2, 116, 210, 9, "", Colors.TextDim)

	local self = {} :: Screen.Screen
	local station: Station = "Shop"
	local snapshot: Snapshot? = nil
	local busy = false
	local quantities: { [string]: number } = {}
	local selection: Selection? = nil
	local bagPage = 1
	local spriteKey: string? = nil
	local overlay: Overlay? = nil
	local popup: Popup? = nil
	local picker: PartSelect.Picker? = nil
	local openingStation = false

	local function hubPayload(): (HubTypes.HubView?, Inventory?)
		local current = snapshot
		if current and current.scene.kind == "Hub" then
			return current.scene.hub, current.scene.inventory
		end
		return nil, nil
	end

	local function findEntry(inventory: Inventory, entryId: string?): Entry?
		if entryId == nil then
			return nil
		end
		for _, entry in inventory.entries do
			if entry.entryId == entryId then
				return entry
			end
		end
		return nil
	end

	local function ownedCount(inventory: Inventory, itemId: string): number
		local count = 0
		for _, entry in inventory.entries do
			if entry.item.itemId == itemId then
				count += if entry.kind == "Stack" then entry.quantity else 1
			end
		end
		return count
	end

	local function isEquipped(inventory: Inventory, entryId: string): boolean
		for _, slot in inventory.gear do
			if slot.entryId == entryId then
				return true
			end
		end
		for _, slot in inventory.belt do
			if slot.entryId == entryId then
				return true
			end
		end
		return false
	end

	-- Shop ---------------------------------------------------------------------

	local function renderShop(hub: HubTypes.HubView, inventory: Inventory)
		local yen = if snapshot then snapshot.character.yen else 0
		for i, row in shopRows do
			local offer = hub.shopOffers[i]
			row.root.Visible = offer ~= nil
			if offer then
				local quantity = math.clamp(quantities[offer.id] or 1, 1, math.max(1, offer.maxQuantity))
				quantities[offer.id] = quantity
				row.tile.set(offer.item.iconKey, offer.item.label, nil)
				local owned = ownedCount(inventory, offer.item.itemId)
				row.name.Text = string.upper(offer.item.label)
				row.price.Text = `{offer.unitPriceYen} YEN  OWN {owned}`
				row.qty.Text = `{quantity}`
				local stepper = offer.kind == "BeltSupply" and offer.maxQuantity > 1
				row.minus.outline.Visible = stepper
				row.plus.outline.Visible = stepper
				row.qty.Visible = stepper
				row.minus.setState(if busy or quantity <= 1 then "Disabled" else "Normal")
				local affordMore = (quantity + 1) * offer.unitPriceYen <= yen
				row.plus.setState(if busy or quantity >= offer.maxQuantity or not affordMore then "Disabled" else "Normal")
				local canBuy = offer.legality.canUse and not busy and quantity * offer.unitPriceYen <= yen
				row.buy.setState(if canBuy then "Primary" else "Disabled")
				row.buy.setText(if offer.legality.canUse then `{quantity * offer.unitPriceYen} Y` else "BUY")
			end
		end
	end

	for i, row in shopRows do
		local function offer(): ShopOffer?
			local hub = hubPayload()
			return if hub then hub.shopOffers[i] else nil
		end
		local function describe()
			local current = offer()
			if current then
				shopHint.Text = current.item.description
				shopHint2.Text = CampaignUi.reason(current.legality)
			end
		end
		row.minus.button.Activated:Connect(function()
			local current = offer()
			if busy or not current then
				return
			end
			quantities[current.id] = math.max(1, (quantities[current.id] or 1) - 1)
			describe()
			local hub, inventory = hubPayload()
			if hub and inventory then
				renderShop(hub, inventory)
			end
		end)
		row.plus.button.Activated:Connect(function()
			local current = offer()
			if busy or not current then
				return
			end
			quantities[current.id] = math.min(current.maxQuantity, (quantities[current.id] or 1) + 1)
			describe()
			local hub, inventory = hubPayload()
			if hub and inventory then
				renderShop(hub, inventory)
			end
		end)
		row.tile.button.Activated:Connect(describe)
		row.buy.button.Activated:Connect(function()
			local current = offer()
			if busy or not current then
				return
			end
			describe()
			if not current.legality.canUse then
				actions.toast(CampaignUi.reason(current.legality))
				return
			end
			actions.submit({ kind = "PurchaseOffer", offerId = current.id, quantity = quantities[current.id] or 1 })
		end)
	end

	-- Bag ----------------------------------------------------------------------

	local function pageEntries(inventory: Inventory): { Entry }
		local list: { Entry } = {}
		local first = (bagPage - 1) * BAG_PAGE
		for i = first + 1, math.min(#inventory.entries, first + BAG_PAGE) do
			table.insert(list, inventory.entries[i])
		end
		return list
	end

	local function emptyBeltIndex(inventory: Inventory): number?
		for _, slot in inventory.belt do
			if slot.entryId == nil and slot.legality.canUse then
				return slot.index
			end
		end
		return nil
	end

	local function beltRules(): string
		return `PER FIGHT: {Limits.PartyBeltCharges} USE, {Limits.DirectHealsPerFight} HEAL, {Limits.MedKitsPerFight} KIT`
	end

	-- What the action button does for the current selection, if anything.
	type Plan = { label: string, fields: { [string]: any }?, reason: string }
	local function actionPlan(inventory: Inventory): Plan?
		local sel = selection
		if not sel or sel.kind ~= "Entry" then
			return nil
		end
		local entry = findEntry(inventory, sel.entryId)
		if not entry then
			return nil
		end
		if entry.kind == "Gear" then
			for _, slot in inventory.gear do
				if slot.slot == entry.slot and slot.entryId == entry.entryId then
					return { label = "EQUIPPED", fields = nil, reason = "" }
				end
			end
			local reason = CampaignUi.reason(entry.equipLegality)
			return {
				label = "EQUIP",
				fields = if entry.equipLegality.canUse then { kind = "SetGearSlot", slot = entry.slot, entryId = entry.entryId } else nil,
				reason = reason,
			}
		end
		if entry.beltItemId == nil then
			return { label = "NO BELT", fields = nil, reason = CampaignUi.reason(entry.beltLegality) }
		end
		for _, slot in inventory.belt do
			if slot.entryId == entry.entryId then
				return { label = "ON BELT", fields = nil, reason = "" }
			end
		end
		if not entry.beltLegality.canUse then
			return { label = "TO BELT", fields = nil, reason = CampaignUi.reason(entry.beltLegality) }
		end
		local index = emptyBeltIndex(inventory)
		if not index then
			return { label = "TO BELT", fields = nil, reason = "Belt is full. Pick a belt slot to swap." }
		end
		return { label = "TO BELT", fields = { kind = "SetBeltSlot", index = index, entryId = entry.entryId }, reason = "" }
	end

	local function renderBag(inventory: Inventory)
		local pages = math.max(1, math.ceil(#inventory.entries / BAG_PAGE))
		bagPage = math.clamp(bagPage, 1, pages)
		pageLabel.Text = if pages > 1 then `{bagPage}/{pages}` else ""
		prevPage.outline.Visible = pages > 1
		nextPage.outline.Visible = pages > 1
		prevPage.setState(if bagPage > 1 then "Normal" else "Disabled")
		nextPage.setState(if bagPage < pages then "Normal" else "Disabled")

		local sel = selection
		for _, slotView in inventory.gear do
			local tile = gearTiles[slotView.slot]
			local entry = findEntry(inventory, slotView.entryId)
			tile.set(if entry then entry.item.iconKey else nil, if entry then entry.item.label else nil, nil)
			tile.setHighlight(if sel and sel.kind == "Gear" and sel.slot == slotView.slot then Palette.Gold else nil)
		end
		for i, tile in beltTiles do
			local slotView = inventory.belt[i]
			tile.outline.Visible = slotView ~= nil
			if slotView then
				local entry = findEntry(inventory, slotView.entryId)
				local quantity = if entry and entry.kind == "Stack" then entry.quantity else nil
				tile.set(if entry then entry.item.iconKey else nil, if entry then entry.item.label else nil, if quantity then `x{quantity}` else nil)
				local color = if sel and sel.kind == "Belt" and sel.index == slotView.index then Palette.Gold
					elseif quantity == 0 then Colors.Hp
					else nil
				tile.setHighlight(color)
			end
		end
		local entries = pageEntries(inventory)
		for i, tile in bagTiles do
			local entry = entries[i]
			tile.outline.Visible = entry ~= nil
			if entry then
				local badge = if entry.kind == "Stack" then `x{entry.quantity}` elseif isEquipped(inventory, entry.entryId) then "E" else nil
				tile.set(entry.item.iconKey, entry.item.label, badge)
				tile.setHighlight(if sel and sel.kind == "Entry" and sel.entryId == entry.entryId then Palette.Gold else nil)
			end
		end

		-- Detail bar.
		clearButton.outline.Visible = false
		actionButton.outline.Visible = false
		detailReason.TextColor3 = Colors.TextDim
		if sel and sel.kind == "Entry" then
			local entry = findEntry(inventory, sel.entryId)
			if entry then
				if entry.kind == "Gear" then
					detailTitle.Text = `{string.upper(entry.item.label)}  T{entry.tier} {string.upper(entry.rarity)}`
					detailLine.Text = `{string.upper(entry.slot)}: {table.concat(entry.baseStatLines, "  ")}`
				else
					detailTitle.Text = `{string.upper(entry.item.label)}  x{entry.quantity}`
					detailLine.Text = entry.item.description
				end
				local plan = actionPlan(inventory)
				if plan then
					actionButton.outline.Visible = true
					actionButton.setText(plan.label)
					actionButton.setState(if plan.fields and not busy then "Primary" else "Disabled")
					detailReason.Text = plan.reason
					detailReason.TextColor3 = if plan.reason ~= "" then Colors.Hp else Colors.TextDim
				end
			end
		elseif sel and sel.kind == "Gear" then
			local slotView: InventoryTypes.GearSlotView? = nil
			for _, candidate in inventory.gear do
				if candidate.slot == sel.slot then
					slotView = candidate
				end
			end
			local entry = if slotView then findEntry(inventory, slotView.entryId) else nil
			detailTitle.Text = `{string.upper(sel.slot)} SLOT`
			detailLine.Text = if entry then string.upper(entry.item.label) else "Empty. Pick gear for this slot."
			detailReason.Text = if slotView then CampaignUi.reason(slotView.legality) else ""
			clearButton.outline.Visible = entry ~= nil
			clearButton.setState(if busy or not (slotView and slotView.legality.canUse) then "Disabled" else "Normal")
		elseif sel and sel.kind == "Belt" then
			local slotView = inventory.belt[sel.index]
			local entry = if slotView then findEntry(inventory, slotView.entryId) else nil
			detailTitle.Text = `BELT SLOT {sel.index}`
			detailLine.Text = if entry then string.upper(entry.item.label) else "Empty. Pick a belt item."
			detailReason.Text = beltRules()
			clearButton.outline.Visible = entry ~= nil
			clearButton.setState(if busy or not (slotView and slotView.legality.canUse) then "Disabled" else "Normal")
		else
			detailTitle.Text = "Pick an item, then a slot."
			detailLine.Text = beltRules()
			detailReason.Text = ""
		end
	end

	local function rerender()
		local current = snapshot
		if current then
			self:render(current)
		end
	end

	local function submitAndClear(fields: { [string]: any })
		selection = nil
		actions.submit(fields)
	end

	for slot, tile in gearTiles do
		tile.button.Activated:Connect(function()
			local _, inventory = hubPayload()
			if busy or not inventory then
				return
			end
			local sel = selection
			if sel and sel.kind == "Entry" then
				local entry = findEntry(inventory, sel.entryId)
				if entry and entry.kind == "Gear" and entry.slot == slot then
					if entry.equipLegality.canUse then
						submitAndClear({ kind = "SetGearSlot", slot = slot, entryId = entry.entryId })
					else
						actions.toast(CampaignUi.reason(entry.equipLegality))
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
			local _, inventory = hubPayload()
			if busy or not inventory then
				return
			end
			local sel = selection
			if sel and sel.kind == "Entry" then
				local entry = findEntry(inventory, sel.entryId)
				if entry and entry.kind == "Stack" and entry.beltItemId ~= nil then
					if entry.beltLegality.canUse then
						submitAndClear({ kind = "SetBeltSlot", index = index, entryId = entry.entryId })
					else
						actions.toast(CampaignUi.reason(entry.beltLegality))
					end
					return
				end
			end
			selection = { kind = "Belt", index = index }
			rerender()
		end)
	end
	for i, tile in bagTiles do
		tile.button.Activated:Connect(function()
			local _, inventory = hubPayload()
			if busy or not inventory then
				return
			end
			local entry = pageEntries(inventory)[i]
			if not entry then
				return
			end
			local sel = selection
			-- A slot picked first: put this item straight into it.
			if sel and sel.kind == "Gear" and entry.kind == "Gear" and entry.slot == sel.slot and entry.equipLegality.canUse then
				submitAndClear({ kind = "SetGearSlot", slot = sel.slot, entryId = entry.entryId })
				return
			elseif sel and sel.kind == "Belt" and entry.kind == "Stack" and entry.beltItemId ~= nil and entry.beltLegality.canUse then
				submitAndClear({ kind = "SetBeltSlot", index = sel.index, entryId = entry.entryId })
				return
			end
			selection = { kind = "Entry", entryId = entry.entryId }
			rerender()
		end)
	end
	actionButton.button.Activated:Connect(function()
		local _, inventory = hubPayload()
		if busy or not inventory then
			return
		end
		local plan = actionPlan(inventory)
		if plan and plan.fields then
			submitAndClear(plan.fields)
		elseif plan and plan.reason ~= "" then
			actions.toast(plan.reason)
		end
	end)
	clearButton.button.Activated:Connect(function()
		local sel = selection
		if busy or not sel then
			return
		end
		if sel.kind == "Gear" then
			submitAndClear({ kind = "SetGearSlot", slot = sel.slot })
		elseif sel.kind == "Belt" then
			submitAndClear({ kind = "SetBeltSlot", index = sel.index })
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

	-- Party --------------------------------------------------------------------

	local function renderParty(current: Snapshot)
		local companion = current.companion
		local key: string? = nil
		-- Before the Dungeon 1 recruit, show who is already in the party
		-- (Danny joins after the tutorial), so this agrees with the Party window.
		local partyView = current.party
		local member: HubTypes.CompanionCardView? = nil
		if companion.state == "Locked" and partyView and partyView.members[1] then
			for _, card in partyView.roster do
				if card.companionId == partyView.members[1] then member = card end
			end
		end
		if member then
			key = member.spriteKey or "CompanionIdle"
			companionName.Text = string.upper(member.label)
			companionText.Text = member.description
			companionState.Text = "IN YOUR PARTY"
			companionState.TextColor3 = Colors.Active
			recruitButton.outline.Visible = false
			partyHint.Text = ""
		elseif companion.state == "Locked" then
			companionName.Text = "NO COMPANION YET"
			companionState.Text = "Clear Dungeon 1 on the campaign map."
			companionText.Text = "Someone you meet on the road may want to join you."
			recruitButton.outline.Visible = false
			partyHint.Text = ""
		else
			key = companion.spriteKey or "CompanionIdle"
			companionName.Text = string.upper(companion.label)
			companionText.Text = companion.description
			if companion.state == "Offered" then
				companionState.Text = "WANTS TO JOIN YOU"
				companionState.TextColor3 = Palette.Gold
				recruitButton.outline.Visible = true
				recruitButton.setState(if companion.legality.canUse and not busy then "Primary" else "Disabled")
				partyHint.Text = CampaignUi.reason(companion.legality)
			else
				companionState.Text = "IN YOUR PARTY"
				companionState.TextColor3 = Colors.Active
				recruitButton.outline.Visible = false
				partyHint.Text = ""
			end
		end
		if key ~= spriteKey then
			spriteKey = key
			companionHolder:ClearAllChildren()
			if key then
				FighterSprite.create(companionHolder, key :: any, false)
			end
		end
	end

	recruitButton.button.Activated:Connect(function()
		local current = snapshot
		if busy or not current or current.companion.state ~= "Offered" then
			return
		end
		local companion = current.companion
		if not companion.legality.canUse then
			actions.toast(CampaignUi.reason(companion.legality))
			return
		end
		actions.submit({ kind = "RecruitCompanion", offerId = companion.offerId })
	end)

	-- Stations -----------------------------------------------------------------

	local function renderStations(current: Snapshot)
		shop.Visible = station == "Shop"
		bag.Visible = station == "Bag"
		party.Visible = station == "Party"
		for name, button in stationButtons do
			button.setState(if name == station then "Selected" else "Normal")
		end
		local offered = current.companion.state == "Offered"
		stationButtons.Party.setText(if offered then "PARTY  NEW!" else "PARTY")
		if offered and station ~= "Party" then
			stationButtons.Party.setState("Primary")
		end
	end

	-- Bag and Party ------------------------------------------------------------

	local function closePopup()
		local open = popup
		popup = nil
		if open then open.destroy() end
	end
	local function closePicker()
		local open = picker
		picker = nil
		if open then open.destroy() end
	end
	local function openPopup(kind: "Bag" | "Party" | "Shop", tab: CharacterWindow.Tab?)
		if busy or overlay or openingStation or popup or picker then return end
		local current = snapshot
		if not current then return end
		if kind == "Bag" then
			popup = CharacterWindow.open(windowLayer, { actions = actions, identity = actions.identity, tab = tab, onClose = closePopup })
		elseif kind == "Shop" then
			popup = BazaarWindow.open(windowLayer, { actions = actions, onClose = closePopup })
		else
			local identity = actions.identity
			popup = PartyWindow.open(windowLayer, {
				actions = actions,
				playerName = if identity and identity.name then identity.name else "You",
				onClose = closePopup,
			})
		end
		local open = popup
		if open then
			open.render(current)
			open.setBusy(busy)
		end
	end

	for name, button in stationButtons do
		button.button.Activated:Connect(function()
			if name == "Bag" or name == "Party" then
				openPopup(name)
				return
			end
			station = name
			selection = nil
			rerender()
		end)
	end

	-- Blacksmith ----------------------------------------------------------------

	local function equippedEntry(uuid: string): boolean
		local _, inventory = hubPayload()
		if not inventory then
			return false
		end
		for _, slot in inventory.gear do
			if slot.entryId == uuid then
				return true
			end
		end
		return false
	end

	-- Stations open in an 85% window over the town, like Bag and Party.
	-- hostedClose tidies up after the open one (its own BACK or the window's X).
	local hostedClose: (() -> ())? = nil
	local hostedWindow: StationWindow.Host? = nil
	local function closeHosted()
		local open, done = overlay, hostedClose
		hostedClose = nil
		if open then open:destroy() end
		if done then done() end
	end
	local function host(name: string, title: string, after: () -> ()): (StationWindow.Host, () -> ())
		local window = StationWindow.open(windowLayer, name, string.upper(title), closeHosted)
		hostedWindow = window
		local function onClose()
			hostedClose, hostedWindow = nil, nil
			window.destroy()
			overlay = nil
			showTown(true)
			rerender()
			after()
		end
		hostedClose = onClose
		return window, onClose
	end

	local function openStation(kind: Phase4Station)
		if busy or overlay or openingStation then
			return
		end
		if actions.isMock then
			actions.toast(`{PHASE4_NAME[kind]} needs the game server.`)
			return
		end
		openingStation = true
		rerender()
		local client = actions.phase4()
		openingStation = false
		if not frame.Parent then
			return
		end
		rerender()
		if not client then
			actions.toast(`{PHASE4_NAME[kind]} is closed. Try again soon.`)
			return
		end
		-- Every station spends the shared Yen wallet. Show the current balance.
		local window, onClose = host("Station", PHASE4_NAME[kind], actions.refreshCampaign)
		if kind == "Smith" then
			overlay = BlacksmithScreen.open(window.holder, {
				client = client,
				toast = actions.toast,
				isEquipped = equippedEntry,
				onClose = onClose,
			})
		elseif kind == "Clinic" then
			overlay = ClinicScreen.open(window.holder, { client = client, toast = actions.toast, onClose = onClose })
		else
			overlay = ParlorScreen.open(window.holder, { client = client, toast = actions.toast, onClose = onClose })
		end
		window.theme()
	end

	for kind, button in phase4Buttons do
		button.button.Activated:Connect(function()
			openStation(kind)
		end)
	end

	local function openHall()
		if busy or overlay or openingStation then
			return
		end
		if actions.isMock then
			actions.toast("The Hall of Ancestors needs the game server.")
			return
		end
		openingStation = true
		rerender()
		local client = actions.lineage()
		openingStation = false
		if not frame.Parent then
			return
		end
		rerender()
		if not client then
			actions.toast("The Hall of Ancestors is closed. Try again soon.")
			return
		end
		-- Pass the Torch resets the campaign, and Echo bonuses can change it.
		local window, onClose = host("Hall", "Hall of Ancestors", actions.refreshCampaign)
		overlay = HallScreen.open(window.holder, {
			client = client,
			toast = actions.toast,
			onClose = onClose,
			onLifeChanged = function()
				actions.refreshCampaign()
			end,
		})
		window.theme()
	end
	hallButton.button.Activated:Connect(function()
		openHall()
	end)

	local function openActivities()
		if busy or overlay or openingStation then
			return
		end
		if actions.isMock then
			actions.toast("Activities need the game server.")
			return
		end
		openingStation = true
		rerender()
		local client = actions.activity()
		openingStation = false
		if not frame.Parent then
			return
		end
		rerender()
		if not client then
			actions.toast("Activities are closed. Try again soon.")
			return
		end
		local origin = if snapshot then snapshot.character.origin else nil
		local route: { number }? = nil
		if origin then
			route = {}
			for _, entry in CampaignParts.OriginRoutes[origin] do
				table.insert(route, entry.storyPart)
			end
		end
		-- Payouts change the Yen balance.
		local window, onClose = host("Activities", "Expedition Board", actions.refreshCampaign)
		overlay = ActivitiesScreen.open(window.holder, {
			client = client,
			toast = actions.toast,
			route = route,
			onClose = onClose,
		})
		window.theme()
	end
	activityButton.button.Activated:Connect(function()
		openActivities()
	end)

	local function venture()
		local hub = hubPayload()
		if busy or not hub then
			return
		end
		if not hub.setOutLegality.canUse then
			actions.toast(CampaignUi.reason(hub.setOutLegality))
			return
		end
		local current = snapshot
		if popup or picker then return end
		if not current or not current.parts then
			-- An older server without Parts: straight to the map.
			actions.submit({ kind = "Navigate", destination = "ActMap" })
			return
		end
		picker = PartSelect.open(windowLayer, {
			parts = current.parts,
			start = current.focusPart,
			toast = actions.toast,
			onClose = closePicker,
			onPick = function(part: number)
				actions.submit({ kind = "OpenPart", part = part })
				-- Still here means the server said no: drop the flash.
				if picker then
					PartSelect.takeReveal()
					closePicker()
				end
			end,
		})
	end
	setOut.button.Activated:Connect(venture)

	local function openTab(tab: Station)
		if tab == "Bag" or tab == "Party" or (town and tab == "Shop") then
			openPopup(tab)
			return
		end
		if busy or overlay or openingStation or popup or picker or shopWindow then return end
		station, selection = tab, nil
		showTown(false)
		rerender()
	end
	townBag.button.Activated:Connect(function() openPopup("Bag", "Bag") end)
	townParty.button.Activated:Connect(function() openPopup("Party") end)
	townCharacter.button.Activated:Connect(function() openPopup("Bag", "Stats") end)
	townSetOut.button.Activated:Connect(venture)
	backToTown.button.Activated:Connect(function()
		if not busy and not overlay and not openingStation then showTown(true) end
	end)
	-- A building in the town was clicked, or the server opened a station.
	local function visitStation(stationId: HubTypes.PublicHubStation, label: string)
		if not townControls.Visible or busy or overlay or openingStation or popup or picker or shopWindow then return end
		if stationId == "SetOut" then venture()
		elseif stationId == "Closed" then actions.toast(label .. " is coming soon.")
		elseif stationId == "Shop" then openTab("Shop")
		elseif stationId == "Hall" then openHall()
		elseif stationId == "Activities" then openActivities()
		elseif stationId == "Smith" or stationId == "Clinic" or stationId == "Parlor" then openStation(stationId)
		end
	end
	if town and stationRemote and stationRemote:IsA("RemoteEvent") then
		townConnection = stationRemote.OnClientEvent:Connect(visitStation)
		local firstDay = campaignRemotes and campaignRemotes:FindFirstChild(Remote.Campaign.ClaimFirstHubDay.name)
		local claimFirstDay = if firstDay and firstDay:IsA("RemoteFunction")
			then function(): boolean return firstDay:InvokeServer() == true end
			else nil
		townScene = MoriohHubScene.new(townControls, visitStation, claimFirstDay, {
			onClickTraffic = function(offerId: string, source: MapTypes.TrafficSource, _cx: number, _cy: number): boolean
				local beforeSnap = snapshot
				local beforeYen = if beforeSnap then beforeSnap.character.yen else 0
				local ok = actions.submit({ kind = "ClickTraffic", offerId = offerId })
				if ok then
					local afterSnap = snapshot
					local delta = if afterSnap then math.max(0, afterSnap.character.yen - beforeYen) else 0
					if delta > 0 then
						actions.toast(`★ {source}! +{formatCompact(delta)} YEN!`)
					end
				end
				return ok
			end,
			onInspectPlayer = openInspect,
		})
	end

	function self.render(_self: Screen.Screen, current: Snapshot)
		local scene = current.scene
		if scene.kind ~= "Hub" then
			return
		end
		snapshot = current
		local character = current.character
		currentLevelRef = character.level
		hudName.Text = string.upper(if actions.identity and actions.identity.name then actions.identity.name else Players.LocalPlayer.DisplayName)
		hudLvYen.Text = `LV {character.level}  ·  {formatCompact(character.yen)} Y`
		local xpFrac = if character.level >= 100 then 1 else ((character.level % 10) / 10)
		hudXpFill.Size = UDim2.fromOffset(math.max(12, math.round(232 * math.max(0.15, xpFrac))), 6)
		LevelFrame.apply(hudAvatarBox, character.level, 5)
		playerList.refresh()
		if townScene then
			townScene.setTraffic(current.traffic)
		end
		local extra = if current.companion.state == "Recruited" then `+ {string.upper(current.companion.label)}` else nil
		topBar.set("PUBLIC HUB", character.level, character.yen, extra)
		preview.set(character.appearance, nil, character.appearanceSprites)
		originLabel.Text = if character.origin then OriginSelect.displayName(character.origin) else ""
		-- Forget a selection whose item is gone.
		local sel = selection
		if sel and sel.kind == "Entry" and not findEntry(scene.inventory, sel.entryId) then
			selection = nil
		end
		renderStations(current)
		renderShop(scene.hub, scene.inventory)
		renderBag(scene.inventory)
		renderParty(current)
		setOut.setState(if scene.hub.setOutLegality.canUse and not busy then "Primary" else "Disabled")
		for _, button in phase4Buttons do
			button.setState(if busy or openingStation or actions.isMock then "Disabled" else "Normal")
		end
		hallButton.setState(if busy or openingStation or actions.isMock then "Disabled" else "Normal")
		activityButton.setState(if busy or openingStation or actions.isMock then "Disabled" else "Normal")
		local offered = current.companion.state == "Offered"
		townParty.setText(if offered then "PARTY!" else "PARTY")
		townParty.setStyle(if offered then "Gold" else "Normal")
		townSetOut.setEnabled(scene.hub.setOutLegality.canUse and not busy)
		local open = popup
		if open then open.render(current) end
		local carousel = picker
		if carousel and current.parts then carousel.setParts(current.parts) end
	end

	function self.setBusy(_self: Screen.Screen, value: boolean)
		busy = value
		rerender()
		local open = popup
		if open then open.setBusy(value) end
	end

	function self.destroy(_self: Screen.Screen)
		safeSizeConn:Disconnect()
		if townConnection then townConnection:Disconnect() end
		closePopup()
		closePicker()
		closeShop()
		clockAlive = false
		if settingsOverlay then
			settingsOverlay.destroy()
			settingsOverlay = nil
		end
		closeInspect()
		playerList.destroy()
		partyHud.destroy()
		if townScene then townScene.destroy() end
		if town then town.close() end
		local open = overlay
		overlay = nil
		if open then
			open:destroy()
		end
		local window = hostedWindow
		hostedClose, hostedWindow = nil, nil
		if window then window.destroy() end
		frame:Destroy()
		townControls:Destroy()
	end

	return self
end

return HubScreen
