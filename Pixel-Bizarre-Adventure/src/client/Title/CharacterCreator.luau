--!strict
-- Character Creator for a save slot, laid out like the Character Creation
-- concept (build_menu_ui_concepts.py, screen 3) on the 640 x 360 canvas.
--
-- Left, IDENTITY & BLOODLINE: name, gender, age, the bloodline ROLL with its
-- rolls left, the rolled result, and every bloodline's chance in a
-- scrolling list grouped by tier (Common is one line: ordinary surnames
-- with no buffs).
-- Centre: the full name, the character on a pedestal with IDLE / WALK /
-- GUARD previews, a summary, BACK and CREATE.
-- Right, ORIGIN & APPEARANCE: starting origin, character model, skin tone,
-- hairstyle and hair colour, with RANDOM.
--
-- CREATE asks the server to check the name (rules plus Roblox's text
-- filter) before saving the slot. There is no female sprite yet, so Female
-- keeps the current body and says so.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.MenuKit)
local Bloodlines = require(script.Parent.Bloodlines)
local RarityFx = require(script.Parent.RarityFx)
local SlotStore = require(script.Parent.SlotStore)
local Looks = require(script.Parent.Looks)
local TitleConnection = require(script.Parent.TitleConnection)
local MenuMotion = require(script.Parent.MenuMotion)
local PresetAvatar = require(script.Parent.PresetAvatar)
local HubAvatar = require(script.Parent.Parent.Campaign.HubAvatar)
local CharacterName = require(ReplicatedStorage.Shared.Core.CharacterName)
local DevAuth = require(ReplicatedStorage.Shared.Core.DevAuth)

local Colors = MenuKit.Colors

local DEFAULT_AGE = 17
-- Free rolls for one new character (cached per slot across < BACK).
local ROLLS = 10
local ROW_H = 15
local TIER_H = 18
local slotRollsCache: { [number]: { rollsLeft: number, bloodlineId: string? } } = {}

local function isDevUser(): boolean
	local lp = Players.LocalPlayer
	return DevAuth.isAllowed(if lp then lp.UserId else 0, RunService:IsStudio())
end

local ORIGIN_TEXT: { [SlotStore.Origin]: string } = { Part1_Hamon = "PART 1 HAMON", Part3_Stand = "PART 3 STAND" }

export type Callbacks = {
	create: (index: number, character: SlotStore.Character) -> (),
	onRoll: ((index: number, isEditing: boolean) -> (string?, number?, string?))?,
	back: () -> (),
	toast: (message: string) -> (),
}

export type Page = {
	root: Frame,
	destroy: () -> (),
}

local CharacterCreator = {}

function CharacterCreator.new(canvas: Frame, slotIndex: number, callbacks: Callbacks, existing: SlotStore.Character?): Page
	local root = PixelUi.frame(canvas, "Creator", 0, 0, 640, 360)
	root.ZIndex = 10
	local connections: { RBXScriptConnection } = {}
	local stops: { () -> () } = {}
	local closed = false

	local editing = existing ~= nil
	local look = if existing then table.clone(existing.appearance) else Looks.default()
	local gender: SlotStore.Gender = if existing then existing.gender else "Male"
	local age = if existing then math.clamp(existing.age, SlotStore.MIN_AGE, SlotStore.MAX_AGE) else DEFAULT_AGE
	local origin: SlotStore.Origin = (if existing and existing.origin then existing.origin else "Part3_Stand") :: SlotStore.Origin
	local modelMode: "CustomR6" | "RobloxAvatar" = if existing and existing.model == "RobloxAvatar" then "RobloxAvatar" else "CustomR6"
	local cachedRolls = slotRollsCache[slotIndex]
	local isDev = isDevUser()
	local bloodlineId: string? = if cachedRolls and cachedRolls.bloodlineId then cachedRolls.bloodlineId elseif existing and existing.bloodlineId ~= "" then existing.bloodlineId else nil
	local rollsLeft = if cachedRolls then cachedRolls.rollsLeft else ROLLS
	local typedName = if existing then existing.firstName else ""
	local hintText = ""
	local pose: "Idle" | "Walk" | "Guard" = "Idle"
	local checking = false

	MenuKit.veil(root, 0.55)
	MenuKit.banner(root,
		if editing then `CUSTOMIZE CHARACTER - SLOT {slotIndex}` else `CHARACTER CREATION - SLOT {slotIndex}`,
		if editing then "REROLL BLOODLINE OR UPDATE YOUR APPEARANCE" else "IDENTITY, BLOODLINE ROLLS & APPEARANCE SETUP")

	-- Left: identity and bloodline ---------------------------------------------------------
	local left = MenuKit.panel(root, "Identity", 12, 46, 200, 302, "IDENTITY & BLOODLINE").frame
	MenuKit.label(left, "NameLabel", 10, 26, 44, 18, "NAME", MenuKit.SMALL, Colors.Muted)
	local nameFrame = MenuKit.panel(left, "NameField", 54, 24, 136, 20, nil, Colors.Border, Colors.Input).frame
	local nameBox = Instance.new("TextBox")
	nameBox.Name = "NameBox"
	nameBox.Position = UDim2.fromOffset(4, 2)
	nameBox.Size = UDim2.fromOffset(128, 16)
	nameBox.BackgroundTransparency = 1
	nameBox.FontFace = PixelUi.FONT
	nameBox.TextSize = MenuKit.SMALL
	nameBox.TextColor3 = Colors.Text
	nameBox.PlaceholderText = "TYPE A NAME..."
	nameBox.PlaceholderColor3 = Colors.Disabled
	nameBox.ClearTextOnFocus = false
	nameBox.Text = typedName
	nameBox.TextXAlignment = Enum.TextXAlignment.Left
	nameBox.ZIndex = 2
	nameBox.Parent = nameFrame

	MenuKit.label(left, "GenderLabel", 10, 51, 50, 18, "GENDER", MenuKit.SMALL, Colors.Muted)
	local male = MenuKit.button(left, "Male", 60, 49, 62, 19, "MALE")
	local female = MenuKit.button(left, "Female", 128, 49, 62, 19, "FEMALE")

	MenuKit.label(left, "AgeLabel", 10, 76, 50, 18, "AGE", MenuKit.SMALL, Colors.Muted)
	local ageDown = MenuKit.button(left, "AgeDown", 60, 74, 24, 19, "<", nil, MenuKit.TEXT)
	local ageValue = MenuKit.label(left, "AgeValue", 86, 74, 80, 19, "", MenuKit.TEXT, Colors.GoldHi, Enum.TextXAlignment.Center)
	local ageUp = MenuKit.button(left, "AgeUp", 166, 74, 24, 19, ">", nil, MenuKit.TEXT)
	MenuKit.divider(left, 8, 100, 184)

	MenuKit.label(left, "BloodlineLabel", 10, 106, 100, 18, "BLOODLINE", MenuKit.SMALL, Colors.Gold)
	local roll = MenuKit.button(left, "Roll", 108, 104, 82, 21, `ROLL ({rollsLeft})`, "Gold", MenuKit.SMALL, true)
	local badge = MenuKit.panel(left, "Rolled", 10, 129, 180, 20, nil, Colors.Gold, Colors.Header).frame
	local rolled = MenuKit.label(badge, "Text", 4, 0, 172, 20, "", MenuKit.SMALL, Colors.GoldHi, Enum.TextXAlignment.Center)
	rolled.ZIndex = 2
	MenuKit.label(left, "ListTitle", 10, 152, 180, 12,
		if isDev then "CHANCE (DEV: CLICK TO EQUIP):" else "CHANCE PER ROLL:", MenuKit.TINY, Colors.Muted)

	local scroller = Instance.new("ScrollingFrame")
	scroller.Name = "Bloodlines"
	scroller.Position = UDim2.fromOffset(6, 166)
	scroller.Size = UDim2.fromOffset(188, 130)
	scroller.BackgroundColor3 = Colors.Input
	scroller.BackgroundTransparency = 0.2
	scroller.BorderSizePixel = 0
	scroller.ScrollBarThickness = 4
	scroller.ScrollBarImageColor3 = Colors.Lavender
	scroller.ScrollingDirection = Enum.ScrollingDirection.Y
	scroller.VerticalScrollBarInset = Enum.ScrollBarInset.ScrollBar
	scroller.ElasticBehavior = Enum.ElasticBehavior.Never
	scroller.ZIndex = 2
	scroller.Parent = left

	type Row = { frame: Frame, stroke: UIStroke, name: TextLabel, y: number, press: TextButton? }
	local rows: { [string]: Row } = {}
	local y = 2
	local listW = 180
	for _, rarity in Bloodlines.TIERS do
		local style = Bloodlines.RARITY[rarity]
		local lines = Bloodlines.inTier(rarity)
		-- Tier header: swatch, tier name, how many, and the tier's total chance.
		local header = PixelUi.frame(scroller, `Tier{rarity}`, 2, y, listW, TIER_H, Colors.Header)
		header.ZIndex = 2
		local chip = PixelUi.frame(header, "Chip", 4, 5, 8, 8, style.color)
		chip.ZIndex = 3
		RarityFx.paintChip(chip, rarity)
		local tierLabel = MenuKit.label(header, "Tier", 16, 0, 100, TIER_H, style.label, MenuKit.SMALL, style.color)
		tierLabel.ZIndex = 3
		RarityFx.paintText(tierLabel, rarity)
		local countText = if style.listed then `{#lines}` else `{#lines} SURNAMES`
		local count = MenuKit.label(header, "Count", 84, 0, 56, TIER_H, countText, MenuKit.TINY, Colors.Muted, Enum.TextXAlignment.Right)
		count.ZIndex = 3
		local total = MenuKit.label(header, "Chance", listW - 40, 0, 36, TIER_H, Bloodlines.formatChance(style.chance), MenuKit.SMALL, Colors.GoldHi, Enum.TextXAlignment.Right)
		total.ZIndex = 3
		y += TIER_H + 1
		if style.listed then
			for _, line in lines do
				local row = PixelUi.frame(scroller, `Row{line.id}`, 2, y, listW, ROW_H - 1, Colors.Row)
				row.ZIndex = 2
				local stroke = Instance.new("UIStroke")
				stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
				stroke.Color = Colors.Gold
				stroke.Enabled = false
				stroke.Parent = row
				local rowChip = PixelUi.frame(row, "Chip", 5, 4, 6, 6, style.color)
				rowChip.ZIndex = 3
				RarityFx.paintChip(rowChip, rarity)
				local name = MenuKit.label(row, "Name", 16, 0, 110, ROW_H - 1, Bloodlines.upper(line.name), MenuKit.SMALL, style.color)
				name.ZIndex = 3
				RarityFx.paintText(name, rarity)
				local chance = MenuKit.label(row, "Chance", listW - 52, 0, 48, ROW_H - 1, Bloodlines.formatChance(Bloodlines.chance(line)), MenuKit.TINY, Colors.Text, Enum.TextXAlignment.Right)
				chance.ZIndex = 3
				local rowPress: TextButton? = nil
				if isDev then
					local pick = PixelUi.button(row, "DevPick", 0, 0, listW, ROW_H - 1, "")
					pick.ZIndex = 5
					rowPress = pick
				end
				rows[line.id] = { frame = row, stroke = stroke, name = name, y = y, press = rowPress }
				if rarity == "Bizarre" then
					table.insert(stops, RarityFx.emit(name, root, function()
						return true
					end, scroller))
				end
				y += ROW_H
			end
		else
			local note = MenuKit.label(scroller, "CommonNote", 8, y, listW - 8, 12, "ORDINARY SURNAMES. NO BUFFS.", MenuKit.TINY, Colors.Muted)
			note.ZIndex = 2
			y += 14
		end
		y += 3
	end
	scroller.CanvasSize = UDim2.fromOffset(0, y)

	-- Centre: name, pedestal and actions ---------------------------------------------------
	local fullName = MenuKit.label(root, "FullName", 226, 46, 188, 22, "", MenuKit.TITLE, Colors.GoldHi, Enum.TextXAlignment.Center)
	local pedestal = MenuKit.panel(root, "Pedestal", 226, 74, 188, 198, nil, Colors.Gold, Colors.PanelMid).frame
	local viewLabel = MenuKit.label(pedestal, "View", 10, 6, 168, 12, "", MenuKit.TINY, Colors.Cyan)
	viewLabel.ZIndex = 2
	local floor = PixelUi.frame(pedestal, "Floor", 46, 158, 96, 16, Color3.fromRGB(14, 8, 28))
	floor.ZIndex = 1
	local floorCorner = Instance.new("UICorner")
	floorCorner.CornerRadius = UDim.new(0.5, 0)
	floorCorner.Parent = floor
	local floorStroke = Instance.new("UIStroke")
	floorStroke.Color = Colors.Border
	floorStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	floorStroke.Parent = floor
	local figureScale = 1.7
	local figureLeft = math.round(94 - 48 * figureScale)
	local figureTop = 166 - math.round(88 * figureScale)
	local rigLayer = PixelUi.frame(pedestal, "PresetR6Figure", figureLeft, figureTop, 96, 96)
	rigLayer.ZIndex = 2
	local rigScale = Instance.new("UIScale")
	rigScale.Scale = figureScale
	rigScale.Parent = rigLayer
	rigLayer.Visible = false
	local rigReady = false
	local preset = PresetAvatar.mount(rigLayer, look, function()
		rigReady = true
		rigLayer.Visible = modelMode == "CustomR6"
		if modelMode == "CustomR6" then viewLabel.Text = "VIEW: CUSTOM R6" end
	end)
	local rbxLayer = PixelUi.frame(pedestal, "RobloxR6Figure", figureLeft, figureTop, 96, 96)
	rbxLayer.ZIndex = 2
	local rbxScale = Instance.new("UIScale")
	rbxScale.Scale = figureScale
	rbxScale.Parent = rbxLayer
	rbxLayer.Visible = false
	local rbxReady = false
	local rbxAvatar: HubAvatar.Avatar? = if Players.LocalPlayer then HubAvatar.mount(rbxLayer, Players.LocalPlayer, function()
		rbxReady = true
		rbxLayer.Visible = modelMode == "RobloxAvatar"
		if modelMode == "RobloxAvatar" then viewLabel.Text = "VIEW: ROBLOX AVATAR" end
	end) else nil
	local idle = MenuKit.button(pedestal, "Idle", 10, 176, 48, 17, "IDLE", "Gold", MenuKit.TINY)
	local walk = MenuKit.button(pedestal, "Walk", 62, 176, 56, 17, "WALK 8F", nil, MenuKit.TINY)
	local guard = MenuKit.button(pedestal, "Guard", 122, 176, 56, 17, "GUARD", nil, MenuKit.TINY)

	local summary = MenuKit.label(root, "Summary", 216, 276, 208, 12, "", MenuKit.SMALL, Colors.Text, Enum.TextXAlignment.Center)
	local summaryTwo = MenuKit.label(root, "SummaryTwo", 216, 289, 208, 12, "", MenuKit.TINY, Colors.Gold, Enum.TextXAlignment.Center)
	local hint = MenuKit.label(root, "Hint", 216, 301, 208, 12, "", MenuKit.TINY, Colors.Crimson, Enum.TextXAlignment.Center)
	local back = MenuKit.button(root, "Back", 226, 316, 88, 30, "< BACK", nil, MenuKit.TEXT)
	local create = MenuKit.button(root, "Create", 324, 316, 90, 30, "CREATE", "Primary", MenuKit.TEXT)
	table.insert(stops, MenuMotion.hover(back.frame, { trigger = back.button :: GuiObject }))

	-- Right: origin, model and appearance ---------------------------------------------------
	local right = MenuKit.panel(root, "Appearance", 428, 46, 200, 302, "ORIGIN & APPEARANCE").frame
	MenuKit.label(right, "OriginLabel", 10, 24, 180, 14, "STARTING ORIGIN", MenuKit.SMALL, Colors.Gold)
	local hamon = MenuKit.button(right, "Hamon", 10, 40, 88, 22, "P1: HAMON")
	local stand = MenuKit.button(right, "Stand", 102, 40, 88, 22, "P3: STAND")
	MenuKit.label(right, "ModelLabel", 10, 68, 180, 14, "CHARACTER MODEL", MenuKit.SMALL, Colors.Cyan)
	local avatar = MenuKit.button(right, "Avatar", 10, 84, 86, 20, "CUSTOM R6", "Gold", MenuKit.TINY)
	local custom = MenuKit.button(right, "Custom", 100, 84, 90, 20, "ROBLOX R6", nil, MenuKit.TINY)
	local modelNote = MenuKit.label(right, "ModelNote", 10, 107, 180, 10, "Preview your selected skin and hair", MenuKit.TINY, Colors.Muted)
	MenuKit.divider(right, 8, 122, 184)

	MenuKit.label(right, "AppearanceLabel", 10, 130, 100, 16, "APPEARANCE", MenuKit.SMALL, Colors.Text)
	local random = MenuKit.button(right, "Random", 116, 128, 74, 18, "RANDOM", "Gold", MenuKit.TINY)
	MenuKit.label(right, "SkinLabel", 10, 150, 180, 10, "SKIN TONE", MenuKit.TINY, Colors.Muted)
	type Swatch = { outer: Frame, button: TextButton }
	local function swatch(parent: Frame, name: string, x: number, yy: number, w: number, h: number, color: Color3): Swatch
		local outer = PixelUi.frame(parent, name, x, yy, w, h, Colors.Border)
		local ink = Instance.new("UIStroke")
		ink.Color = Colors.Ink
		ink.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		ink.Parent = outer
		PixelUi.frame(outer, "Chip", 2, 2, w - 4, h - 4, color)
		local press = PixelUi.button(outer, "Press", 0, 0, w, h, "")
		return { outer = outer, button = press }
	end
	local skins: { Swatch } = {}
	for i, tone in Looks.catalog.skinTones do
		local column = (i - 1) % 4
		local row = (i - 1) // 4
		skins[i] = swatch(right, `Skin{tone.id}`, 10 + column * 46, 162 + row * 24, 38, 20, Color3.fromHex(tone.swatchHex))
	end
	local skinRows = math.max(1, math.ceil(#Looks.catalog.skinTones / 4))
	local hairTop = 162 + skinRows * 24 + 4
	MenuKit.label(right, "HairLabel", 10, hairTop, 180, 10, "HAIR STYLE", MenuKit.TINY, Colors.Muted)
	local hairPrev = MenuKit.button(right, "HairPrev", 10, hairTop + 12, 22, 18, "<", nil, MenuKit.TEXT)
	local hairName = MenuKit.label(right, "HairName", 34, hairTop + 12, 132, 18, "", MenuKit.SMALL, Colors.Text, Enum.TextXAlignment.Center)
	local hairNext = MenuKit.button(right, "HairNext", 168, hairTop + 12, 22, 18, ">", nil, MenuKit.TEXT)
	local colorTop = hairTop + 36
	MenuKit.label(right, "ColorLabel", 10, colorTop, 180, 10, "HAIR COLOR", MenuKit.TINY, Colors.Muted)
	local colorSwatches: { Swatch } = {}
	for i, color in Looks.catalog.hairColors or {} do
		local column = (i - 1) % 4
		local row = (i - 1) // 4
		colorSwatches[i] = swatch(right, `Color{color.id}`, 10 + column * 46, colorTop + 12 + row * 22, 38, 18, Color3.fromHex(color.hex))
	end

	-- The full name gives off menacing glyphs when it is a Joestar.
	table.insert(stops, RarityFx.emit(fullName, root, function()
		local line = Bloodlines.byId(bloodlineId)
		return line ~= nil and line.rarity == "Bizarre"
	end))

	local function currentName(): (string?, string?)
		return SlotStore.cleanName(typedName)
	end

	local function refresh()
		local line = Bloodlines.byId(bloodlineId)
		local first = currentName()
		local surname = if line then Bloodlines.upper(line.name) else "???"
		fullName.Text = `{string.upper(first or "???")} {surname}`
		if line then
			RarityFx.paintText(fullName, line.rarity)
			rolled.Text = `ROLLED: {Bloodlines.upper(line.name)} ({Bloodlines.RARITY[line.rarity].label})`
			RarityFx.paintText(rolled, line.rarity)
		else
			RarityFx.paintText(fullName, nil, Colors.GoldHi)
			rolled.Text = "NOT ROLLED YET"
			RarityFx.paintText(rolled, nil, Colors.Muted)
		end
		for id, row in rows do
			row.stroke.Enabled = id == bloodlineId
		end
		roll.setText(`ROLL ({rollsLeft})`)
		roll.setStyle(if rollsLeft > 0 then "Gold" else "Muted")

		preset.set(look)
		local isCustom = modelMode == "CustomR6"
		rigLayer.Visible = isCustom and rigReady
		rbxLayer.Visible = (not isCustom) and rbxReady
		viewLabel.Text = if isCustom
			then (if rigReady then "VIEW: CUSTOM R6" else "LOADING CUSTOM R6")
			else (if rbxReady then "VIEW: ROBLOX AVATAR" else "LOADING ROBLOX AVATAR")
		modelNote.Text = if isCustom then "Preview your selected skin and hair" else "Robux unlock: uses your Roblox avatar"
		avatar.setStyle(if isCustom then "Gold" else "Normal")
		custom.setStyle(if isCustom then "Normal" else "Gold")
		idle.setStyle(if pose == "Idle" then "Gold" else "Normal")
		walk.setStyle(if pose == "Walk" then "Gold" else "Normal")
		guard.setStyle(if pose == "Guard" then "Gold" else "Normal")
		summary.Text = `{string.upper(gender)}  ·  AGE {age}  ·  {ORIGIN_TEXT[origin]}`
		local lineText = if line then `{Bloodlines.upper(line.name)} BLOODLINE` else "NO BLOODLINE YET"
		summaryTwo.Text = lineText

		male.setStyle(if gender == "Male" then "Primary" else "Normal")
		female.setStyle(if gender == "Female" then "Primary" else "Normal")
		ageValue.Text = tostring(age)
		ageDown.setStyle(if age > SlotStore.MIN_AGE then "Normal" else "Muted")
		ageUp.setStyle(if age < SlotStore.MAX_AGE then "Normal" else "Muted")
		hamon.setStyle(if origin == "Part1_Hamon" then "Gold" else "Normal")
		stand.setStyle(if origin == "Part3_Stand" then "Gold" else "Normal")

		for i, tone in Looks.catalog.skinTones do
			skins[i].outer.BackgroundColor3 = if tone.id == look.skinToneId then Colors.Gold else Colors.Border
		end
		hairName.Text = string.upper(Looks.hairLabel(look.hairStyleId))
		for i, color in Looks.catalog.hairColors or {} do
			local chosen = look.hairColorHex ~= nil and string.upper(color.hex) == string.upper(look.hairColorHex)
			colorSwatches[i].outer.BackgroundColor3 = if chosen then Colors.Gold else Colors.Border
		end

		local _, nameError = currentName()
		local ready = nameError == nil and line ~= nil and not checking
		create.setStyle(if ready then "Primary" else "Muted")
		create.setText(if checking then "CHECKING..." elseif editing then "SAVE" else "CREATE")
		hint.Text = string.upper(if hintText ~= "" then hintText elseif nameError and typedName ~= "" then nameError else "")
		hint.TextColor3 = if hintText ~= "" or (nameError and typedName ~= "") then Colors.Crimson else Colors.Muted
	end

	local function on(signal: RBXScriptSignal, handler: (...any) -> ())
		table.insert(connections, signal:Connect(handler))
	end

	on(nameBox:GetPropertyChangedSignal("Text"), function()
		if #nameBox.Text > CharacterName.MAX then
			nameBox.Text = string.sub(nameBox.Text, 1, CharacterName.MAX)
			return
		end
		typedName = nameBox.Text
		hintText = ""
		refresh()
	end)
	on(male.button.Activated, function()
		gender = "Male"
		refresh()
	end)
	on(female.button.Activated, function()
		gender = "Female"
		refresh()
	end)
	on(ageDown.button.Activated, function()
		age = math.max(SlotStore.MIN_AGE, age - 1)
		refresh()
	end)
	on(ageUp.button.Activated, function()
		age = math.min(SlotStore.MAX_AGE, age + 1)
		refresh()
	end)
	on(roll.button.Activated, function()
		if checking then return end
		if callbacks.onRoll then
			local rolledId, serverRemaining, errMsg = callbacks.onRoll(slotIndex, editing)
			if errMsg then
				callbacks.toast(errMsg)
				return
			end
			if rolledId then
				bloodlineId = rolledId
				if serverRemaining ~= nil then
					rollsLeft = serverRemaining
				elseif rollsLeft > 0 then
					rollsLeft -= 1
				end
				slotRollsCache[slotIndex] = { rollsLeft = rollsLeft, bloodlineId = bloodlineId }
				hintText = ""
				local pixels = scroller.AbsoluteCanvasSize.Y / math.max(1, y)
				local window = scroller.AbsoluteWindowSize.Y
				local bottom = math.max(0, scroller.AbsoluteCanvasSize.Y - window)
				local row = rows[rolledId]
				if row then
					scroller.CanvasPosition = Vector2.new(0, math.clamp(row.y * pixels - window / 2, 0, bottom))
				else
					scroller.CanvasPosition = Vector2.new(0, bottom)
				end
				refresh()
				return
			end
		end
		if rollsLeft <= 0 and not isDev then
			callbacks.toast("No rolls left for this character.")
			return
		end
		if rollsLeft > 0 then
			rollsLeft -= 1
		end
		local line = Bloodlines.roll()
		bloodlineId = line.id
		slotRollsCache[slotIndex] = { rollsLeft = rollsLeft, bloodlineId = bloodlineId }
		hintText = ""
		-- CanvasPosition is in screen pixels, so scale the row's canvas y.
		local pixels = scroller.AbsoluteCanvasSize.Y / math.max(1, y)
		local window = scroller.AbsoluteWindowSize.Y
		local bottom = math.max(0, scroller.AbsoluteCanvasSize.Y - window)
		local row = rows[line.id]
		if row then
			local target = math.clamp(row.y * pixels - window / 2, 0, bottom)
			scroller.CanvasPosition = Vector2.new(0, target)
		else
			-- Common: show the bottom of the list, where the Common line is.
			scroller.CanvasPosition = Vector2.new(0, bottom)
		end
		refresh()
	end)
	for id, row in rows do
		if row.press then
			on(row.press.Activated, function()
				bloodlineId = id
				slotRollsCache[slotIndex] = { rollsLeft = rollsLeft, bloodlineId = bloodlineId }
				hintText = ""
				refresh()
			end)
		end
	end
	on(hamon.button.Activated, function()
		origin = "Part1_Hamon"
		refresh()
	end)
	on(stand.button.Activated, function()
		origin = "Part3_Stand"
		refresh()
	end)
	on(avatar.button.Activated, function()
		modelMode = "CustomR6"
		refresh()
	end)
	on(custom.button.Activated, function()
		modelMode = "RobloxAvatar"
		refresh()
	end)
	on(idle.button.Activated, function()
		pose = "Idle"
		refresh()
	end)
	on(walk.button.Activated, function()
		pose = "Walk"
		refresh()
	end)
	on(guard.button.Activated, function()
		pose = "Guard"
		refresh()
	end)
	on(random.button.Activated, function()
		look = Looks.random()
		refresh()
	end)
	for i, tone in Looks.catalog.skinTones do
		on(skins[i].button.Activated, function()
			look.skinToneId = tone.id
			refresh()
		end)
	end
	local function stepHair(delta: number)
		local hair = Looks.legalHair()
		if #hair == 0 then
			return
		end
		local at = 1
		for i, style in hair do
			if style.id == look.hairStyleId then
				at = i
			end
		end
		look.hairStyleId = hair[(at - 1 + delta) % #hair + 1].id
		refresh()
	end
	on(hairPrev.button.Activated, function()
		stepHair(-1)
	end)
	on(hairNext.button.Activated, function()
		stepHair(1)
	end)
	for i, color in Looks.catalog.hairColors or {} do
		on(colorSwatches[i].button.Activated, function()
			look.hairColorHex = color.hex
			refresh()
		end)
	end
	on(back.button.Activated, callbacks.back)
	on(create.button.Activated, function()
		if checking then
			return
		end
		local name, nameError = currentName()
		if not name then
			hintText = nameError or "Enter a name."
			refresh()
			return
		end
		if not bloodlineId then
			hintText = "Roll a bloodline first."
			refresh()
			return
		end
		checking = true
		refresh()
		local response = TitleConnection.call(TitleConnection.routes.CheckName.name, name)
		checking = false
		if closed then
			return
		end
		if not response.ok then
			hintText = response.message or "That name isn't allowed."
			refresh()
			return
		end
		slotRollsCache[slotIndex] = nil
		callbacks.create(slotIndex, {
			firstName = response.name or name,
			gender = gender,
			age = age,
			bloodlineId = bloodlineId :: string,
			race = if existing then existing.race else "Human",
			primary = if existing then existing.primary else nil,
			level = if existing then existing.level else 1,
			appearance = table.clone(look),
			origin = origin,
			model = modelMode,
		})
	end)

	-- Pose preview: IDLE breathes, WALK steps, GUARD braces.
	task.spawn(function()
		while not closed do
			local delta = task.wait(0.05)
			if closed then break end
			if modelMode == "CustomR6" and rigReady then
				preset.pose(pose, delta)
			elseif modelMode == "RobloxAvatar" and rbxAvatar and rbxReady then
				rbxAvatar.pose(pose, delta)
			end
		end
	end)

	refresh()

	return {
		root = root,
		destroy = function()
			closed = true
			for _, stop in stops do
				stop()
			end
			for _, connection in connections do
				connection:Disconnect()
			end
			root:Destroy()
		end,
	}
end

return CharacterCreator
