--!strict
-- Character Select: three save slot cards per page, with arrows to page.
--
-- Card layout follows the slot template: slot number, full name, level and
-- age, a portrait, then bloodline (rarity coloured), race and primary. An
-- open slot with no character shows "???"; a locked slot shows a padlock and
-- offers the (stubbed) Robux unlock. Every piece is a plain frame or label so
-- the final card art can be dropped in behind them later.
--
-- Opening the page: the cards slide up one after another (all three in
-- 0.75 s), BACK, WIPE and the arrows fade in. Cards, arrows and the buttons
-- grow while hovered and get the yellow outline. Cards rest a little small
-- (CARD_REST) so hovered they are at full size.
--
-- WIPE turns red and switches the page to wiping: every slot with a
-- character gets a red tint and "WIPE?", and picking one asks to confirm
-- before the character is deleted. Empty and locked slots are left alone.
-- Pressing WIPE again (or wiping a slot) switches back.

local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local CampaignUi = require(script.Parent.Parent.Campaign.CampaignUi)
local MenuKit = require(script.Parent.MenuKit)
local Bloodlines = require(script.Parent.Bloodlines)
local RarityFx = require(script.Parent.RarityFx)
local SlotStore = require(script.Parent.SlotStore)
local Looks = require(script.Parent.Looks)
local MenuMotion = require(script.Parent.MenuMotion)
local LevelFrame = require(script.Parent.Parent.Campaign.Windows.LevelFrame)

local RunService = game:GetService("RunService")

local Colors = MenuKit.Colors

local PER_PAGE = 3
local CARD_W, CARD_H = 148, 204
local CARD_GAP = 24
local CARD_TOP = 90
local PORTRAIT_W, PORTRAIT_H = 128, 114
-- The star pattern in an empty or locked portrait drifts down at this many
-- canvas pixels per second (the title background's dots drift up).
local STAR_FALL_SPEED = 10
local STAR_STEP = 28
-- Cards rest smaller and grow to 1.0x (never overflowing headers or bottom buttons).
local CARD_REST = 0.88

export type Callbacks = {
	-- A filled slot was picked: play that character.
	play: (slot: SlotStore.Slot) -> (),
	-- An empty open slot was picked: open the Creator for it.
	create: (index: number) -> (),
	-- Customize an existing slot (reroll bloodline / edit appearance).
	customize: ((slot: SlotStore.Slot) -> ())?,
	back: () -> (),
	toast: (message: string) -> (),
}

export type Page = {
	root: Frame,
	refresh: () -> (),
	destroy: () -> (),
}

local SlotSelect = {}

SlotSelect.PER_PAGE = PER_PAGE

-- "Rike Kishibe": the typed first name plus the bloodline as surname.
function SlotSelect.fullName(character: SlotStore.Character): string
	local line = Bloodlines.byId(character.bloodlineId)
	return if line then `{character.firstName} {line.name}` else character.firstName
end

local function drawLock(parent: Frame)
	local white = Color3.new(1, 1, 1)
	local lock = PixelUi.frame(parent, "Lock", (PORTRAIT_W - 50) // 2, (PORTRAIT_H - 60) // 2, 50, 60)
	lock.ZIndex = 3
	for _, part in { { "ShackleLeft", 8, 0, 8, 28 }, { "ShackleRight", 34, 0, 8, 28 }, { "ShackleTop", 8, 0, 34, 8 }, { "Body", 0, 26, 50, 34 } } do
		local piece = PixelUi.frame(lock, part[1] :: string, part[2] :: number, part[3] :: number, part[4] :: number, part[5] :: number, white)
		piece.ZIndex = 3
	end
	local keyhole = PixelUi.frame(lock, "Keyhole", 22, 36, 6, 14, Colors.Input)
	keyhole.ZIndex = 4
	return lock
end

-- A label that sizes itself to its text, for the bloodline line.
local function inline(parent: Instance, name: string, text: string, color: Color3, order: number): TextLabel
	local label = MenuKit.label(parent, name, 0, 0, 0, 14, text, MenuKit.SMALL, color)
	label.AutomaticSize = Enum.AutomaticSize.X
	label.TextTruncate = Enum.TextTruncate.None
	label.LayoutOrder = order
	label.ZIndex = 2
	return label
end

function SlotSelect.new(canvas: Frame, store: SlotStore.Store, callbacks: Callbacks): Page
	local root = PixelUi.frame(canvas, "SlotSelect", 0, 0, 640, 360)
	root.ZIndex = 10
	local stops: { () -> () } = {}

	MenuKit.veil(root, 0.45)
	MenuKit.banner(root, "CHARACTER SELECT", "PICK A SAVE SLOT, OR AN EMPTY ONE TO CREATE A CHARACTER")
	local pageTitle = MenuKit.label(root, "PageTitle", 0, 38, 640, 16, "", MenuKit.TITLE, Colors.GoldHi, Enum.TextXAlignment.Center)

	local page = 1
	local pages = math.max(1, math.ceil(SlotStore.MAX_SLOTS / PER_PAGE))
	local left = math.floor((640 - (CARD_W * PER_PAGE + CARD_GAP * (PER_PAGE - 1))) / 2)

	type Card = {
		header: TextLabel,
		frame: Frame,
		name: TextLabel,
		sub: TextLabel,
		portrait: Frame,
		preview: CampaignUi.Preview,
		question: TextLabel,
		lock: Frame,
		pattern: Frame,
		bloodlineName: TextLabel,
		bloodlineRarity: TextLabel,
		race: TextLabel,
		primary: TextLabel,
		press: TextButton,
		customize: MenuKit.Button,
		rarity: Bloodlines.Rarity?,
		hovered: boolean,
		tint: Frame,
	}
	local cards: { Card } = {}

	for i = 1, PER_PAGE do
		local x = left + (i - 1) * (CARD_W + CARD_GAP)
		local header = MenuKit.label(root, `Header{i}`, x, CARD_TOP - 22, CARD_W, 14, "", MenuKit.TEXT, Colors.Text, Enum.TextXAlignment.Center)
		local frame = MenuKit.panel(root, `Card{i}`, x, CARD_TOP, CARD_W, CARD_H).frame
		local name = MenuKit.label(frame, "Name", 6, 6, CARD_W - 12, 18, "", MenuKit.TITLE, Colors.Text, Enum.TextXAlignment.Center)
		local sub = MenuKit.label(frame, "Sub", 6, 24, CARD_W - 12, 12, "", MenuKit.SMALL, Colors.Muted, Enum.TextXAlignment.Center)
		local portrait = PixelUi.frame(frame, "Portrait", (CARD_W - PORTRAIT_W) // 2, 40, PORTRAIT_W, PORTRAIT_H, Colors.Input)
		portrait.ClipsDescendants = false
		local portraitStroke = Instance.new("UIStroke")
		portraitStroke.Color = Colors.RowEdge
		portraitStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		portraitStroke.Parent = portrait
		local portraitClip = PixelUi.frame(portrait, "Clip", 0, 0, PORTRAIT_W, PORTRAIT_H)
		portraitClip.ClipsDescendants = true
		portraitClip.ZIndex = 1
		-- Faint star pattern drifting down behind portraits, padlocks, and "?". Two
		-- extra rows above repeat the pattern so it can loop.
		local pattern = PixelUi.frame(portraitClip, "Pattern", 0, -2 * STAR_STEP, PORTRAIT_W, PORTRAIT_H + 2 * STAR_STEP)
		pattern.ZIndex = 1
		for row = 0, 7 do
			for column = 0, 5 do
				local star = PixelUi.label(pattern, "Star", column * 28 + (row % 2) * 14 - 4, row * 28 - 4, 20, 20, "★", Colors.PanelMid, Enum.TextXAlignment.Center)
				star.FontFace = Font.fromEnum(Enum.Font.SourceSansBold)
				star.TextSize = 16
			end
		end
		local holder = PixelUi.frame(portraitClip, "Figure", (PORTRAIT_W - 120) // 2, PORTRAIT_H - 114, 96, 96)
		holder.ZIndex = 2
		local scale = Instance.new("UIScale")
		scale.Scale = 1.25
		scale.Parent = holder
		local preview = CampaignUi.preview(holder, "Preview", 0, 0)
		local question = MenuKit.label(portraitClip, "Question", 0, 0, PORTRAIT_W, PORTRAIT_H, "?", 72, Colors.Text, Enum.TextXAlignment.Center)
		question.ZIndex = 3
		local lock = drawLock(portraitClip)

		local line = PixelUi.frame(frame, "Bloodline", 4, 158, CARD_W - 8, 14)
		line.ZIndex = 2
		local layout = Instance.new("UIListLayout")
		layout.FillDirection = Enum.FillDirection.Horizontal
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Center
		layout.VerticalAlignment = Enum.VerticalAlignment.Center
		layout.SortOrder = Enum.SortOrder.LayoutOrder
		layout.Padding = UDim.new(0, 4)
		layout.Parent = line
		inline(line, "Prefix", "BLOODLINE:", Colors.Text, 1)
		local bloodlineName = inline(line, "Name", "", Colors.Text, 2)
		local bloodlineRarity = inline(line, "Rarity", "", Colors.Muted, 3)
		local race = MenuKit.label(frame, "Race", 6, 173, CARD_W - 12, 13, "", MenuKit.SMALL, Colors.Text, Enum.TextXAlignment.Center)
		local primary = MenuKit.label(frame, "Primary", 6, 187, CARD_W - 12, 13, "", MenuKit.SMALL, Colors.Text, Enum.TextXAlignment.Center)
		local press = PixelUi.button(frame, "Press", 0, 0, CARD_W, CARD_H, "")
		press.ZIndex = 5
		local customize = MenuKit.button(frame, "Customize", CARD_W - 76, 138, 64, 14, "CUSTOMIZE", "Gold", MenuKit.TINY)
		customize.frame.ZIndex = 7
		customize.button.ZIndex = 8
		customize.frame.Visible = false
		-- Shown over slots with a character while wiping.
		local tint = PixelUi.frame(frame, "WipeTint", 0, 0, CARD_W, CARD_H, Colors.Danger)
		tint.BackgroundTransparency = 0.6
		tint.ZIndex = 4
		tint.Visible = false
		MenuKit.label(tint, "Wipe", 0, 0, CARD_W, CARD_H, "WIPE?", 28, Colors.Text, Enum.TextXAlignment.Center).ZIndex = 4
		local card: Card = {
			header = header,
			frame = frame,
			name = name,
			sub = sub,
			portrait = portrait,
			preview = preview,
			question = question,
			lock = lock,
			pattern = pattern,
			bloodlineName = bloodlineName,
			bloodlineRarity = bloodlineRarity,
			race = race,
			primary = primary,
			press = press,
			customize = customize,
			rarity = nil,
			hovered = false,
			tint = tint,
		}
		table.insert(stops, MenuMotion.hover(frame, {
			trigger = press :: GuiObject,
			rest = CARD_REST,
			changed = function(hovered: boolean)
				card.hovered = hovered
				frame.BackgroundColor3 = if not hovered then Colors.Border elseif tint.Visible then Colors.Danger else Colors.Gold
			end,
		}))
		cards[i] = card
		table.insert(stops, RarityFx.emit(bloodlineName, root, function()
			return card.rarity == "Bizarre" and card.frame.Visible
		end))
	end

	local arrowY = CARD_TOP + CARD_H // 2 - 24
	local function arrow(name: string, x: number, text: string): TextButton
		local button = PixelUi.button(root, name, x, arrowY, 30, 48, text)
		button.FontFace = Font.fromEnum(Enum.Font.SourceSansBold)
		button.TextSize = 40
		button.TextColor3 = Colors.Text
		local stroke = Instance.new("UIStroke")
		stroke.Color = Colors.Ink
		stroke.Thickness = 2
		stroke.Parent = button
		-- Grows and outlines yellow while hovered.
		table.insert(stops, MenuMotion.hover(button, {
			changed = function(hovered: boolean)
				stroke.Color = if hovered then Colors.Gold else Colors.Ink
			end,
		}))
		return button
	end
	local prev = arrow("Prev", left - 40, "◀")
	local nextButton = arrow("Next", 640 - left + 10, "▶")
	local back = MenuKit.button(root, "Back", 16, 326, 96, 24, "< BACK", nil, MenuKit.TEXT)
	table.insert(stops, MenuMotion.hover(back.frame, { trigger = back.button :: GuiObject }))
	local wipe = MenuKit.button(root, "Wipe", 120, 326, 96, 24, "WIPE", nil, MenuKit.TEXT)
	wipe.setHoverEdge(Colors.Danger)
	table.insert(stops, MenuMotion.hover(wipe.frame, { trigger = wipe.button :: GuiObject }))
	local wiping = false

	-- Opening: cards slide up one after another; BACK and the arrows fade in.
	do
		local sliding: { GuiObject } = {}
		for _, card in cards do
			table.insert(sliding, card.frame)
		end
		MenuMotion.slideIn(sliding, MenuMotion.CONFIG.slideDistance, 0.05)
		local headers: { GuiObject } = {}
		for _, card in cards do
			table.insert(headers, card.header)
		end
		MenuMotion.slideIn(headers, MenuMotion.CONFIG.slideDistance, 0.05)
		for _, item in { back.frame, wipe.frame, prev, nextButton, pageTitle } :: { GuiObject } do
			MenuMotion.fadeIn(item, nil, 0.15)
		end
	end

	-- The portrait stars drift down and loop every two rows.
	-- Only moves them when they reach a new whole pixel.
	local fall = 0
	local shown = -1
	local falling = RunService.RenderStepped:Connect(function(dt: number)
		fall = (fall + dt * STAR_FALL_SPEED) % (2 * STAR_STEP)
		local y = math.floor(fall)
		if y == shown then
			return
		end
		shown = y
		for _, card in cards do
			card.pattern.Position = UDim2.fromOffset(0, y - 2 * STAR_STEP)
		end
	end)
	table.insert(stops, function()
		falling:Disconnect()
	end)

	local function slotAt(i: number): SlotStore.Slot?
		return store:get((page - 1) * PER_PAGE + i)
	end

	local function refresh()
		pageTitle.Text = `PAGE {page}`
		for i, card in cards do
			local slot = slotAt(i)
			card.frame.Visible = slot ~= nil
			card.header.Visible = slot ~= nil
			if slot then
				card.header.Text = `SLOT {slot.index}`
				local character = slot.character
				card.question.Visible = false
				card.lock.Visible = slot.locked
				card.pattern.Visible = true
				card.preview.root.Visible = character ~= nil
				card.rarity = nil
				if character then
					local line = Bloodlines.byId(character.bloodlineId)
					card.name.Text = string.upper(SlotSelect.fullName(character))
					card.sub.Text = `LEVEL {character.level} || AGE: {character.age}`
					LevelFrame.apply(card.portrait, character.level, 5)
					card.preview.set(character.appearance, Looks.swatchHex(character.appearance.skinToneId), Looks.spritesFor(character.appearance))
					if line then
						card.rarity = line.rarity
						card.bloodlineName.Text = Bloodlines.upper(line.name)
						RarityFx.paintText(card.bloodlineName, line.rarity)
						card.bloodlineRarity.Text = `({Bloodlines.RARITY[line.rarity].label})`
					else
						card.bloodlineName.Text = "NONE"
						RarityFx.paintText(card.bloodlineName, nil, Colors.Text)
						card.bloodlineRarity.Text = ""
					end
					card.race.Text = `RACE: {string.upper(character.race)}`
					card.primary.Text = `PRIMARY: {string.upper(character.primary or "None")}`
				else
					card.question.Visible = not slot.locked
					card.name.Text = if slot.locked then "LOCKED" else "??? ???"
					card.sub.Text = if slot.locked then "UNLOCK WITH ROBUX" else "LEVEL 0 || AGE: 0"
					LevelFrame.clear(card.portrait)
					local edgeRim = Instance.new("UIStroke")
					edgeRim.Color = Colors.RowEdge
					edgeRim.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
					edgeRim.Parent = card.portrait
					card.bloodlineName.Text = "NONE"
					RarityFx.paintText(card.bloodlineName, nil, Colors.Text)
					card.bloodlineRarity.Text = ""
					card.race.Text = "RACE: NONE"
					card.primary.Text = "PRIMARY: NONE"
				end
			end
		end
		for i, card in cards do
			local slot = slotAt(i)
			card.tint.Visible = wiping and slot ~= nil and slot.character ~= nil
			card.customize.frame.Visible = not wiping and callbacks.customize ~= nil and slot ~= nil and slot.character ~= nil
			if card.hovered then
				card.frame.BackgroundColor3 = if card.tint.Visible then Colors.Danger else Colors.Gold
			end
		end
		wipe.setStyle(if wiping then "Danger" else "Normal")
		prev.Visible = pages > 1
		nextButton.Visible = pages > 1
	end

	local function setWiping(on: boolean)
		wiping = on
		refresh()
	end

	-- "Are you sure?": a red-edged box over the page. Yes wipes the slot.
	local function confirmWipe(slot: SlotStore.Slot)
		local character = slot.character
		if not character then
			return
		end
		local layer = PixelUi.frame(root, "ConfirmWipe", 0, 0, 640, 360)
		layer.ZIndex = 20
		MenuKit.veil(layer, 0.4)
		-- Swallows clicks so the cards behind can't be pressed.
		local blocker = PixelUi.button(layer, "Blocker", -400, -400, 1440, 1160, "")
		blocker.AutoButtonColor = false
		local box = MenuKit.panel(layer, "Box", 180, 128, 280, 104, `WIPE SLOT {slot.index}?`, Colors.Danger).frame
		MenuKit.label(box, "Who", 8, 28, 264, 16, string.upper(SlotSelect.fullName(character)), MenuKit.TEXT, Colors.Text, Enum.TextXAlignment.Center)
		MenuKit.label(box, "Warn", 8, 46, 264, 14, "ARE YOU SURE? THIS CAN'T BE UNDONE.", MenuKit.SMALL, Colors.Muted, Enum.TextXAlignment.Center)
		local yes = MenuKit.button(box, "Yes", 36, 68, 96, 24, "WIPE", "Danger", MenuKit.TEXT)
		local no = MenuKit.button(box, "No", 148, 68, 96, 24, "CANCEL", nil, MenuKit.TEXT)
		local stopYes = MenuMotion.hover(yes.frame, { trigger = yes.button :: GuiObject })
		local stopNo = MenuMotion.hover(no.frame, { trigger = no.button :: GuiObject })
		MenuMotion.fadeIn(box, 0.15)
		local function close()
			stopYes()
			stopNo()
			layer:Destroy()
		end
		yes.button.Activated:Connect(function()
			close()
			if not store:wipe(slot.index) then callbacks.toast("Couldn't wipe that slot. Reopen Character Select.") end
			setWiping(false)
		end)
		no.button.Activated:Connect(close)
	end

	for i, card in cards do
		card.customize.button.Activated:Connect(function()
			local slot = slotAt(i)
			if wiping or not slot or not slot.character or not callbacks.customize then
				return
			end
			callbacks.customize(slot)
		end)
		card.press.Activated:Connect(function()
			local slot = slotAt(i)
			if not slot then
				return
			end
			if wiping then
				if slot.character then
					confirmWipe(slot)
				end
			elseif slot.locked then
				local _, message = store:unlock(slot.index)
				if message then
					callbacks.toast(message)
				end
				refresh()
			elseif slot.character then
				callbacks.play(slot)
			else
				callbacks.create(slot.index)
			end
		end)
	end
	prev.Activated:Connect(function()
		page = if page <= 1 then pages else page - 1
		refresh()
	end)
	nextButton.Activated:Connect(function()
		page = if page >= pages then 1 else page + 1
		refresh()
	end)
	back.button.Activated:Connect(callbacks.back)
	wipe.button.Activated:Connect(function()
		setWiping(not wiping)
	end)

	refresh()

	return {
		root = root,
		refresh = refresh,
		destroy = function()
			for _, stop in stops do
				stop()
			end
			root:Destroy()
		end,
	}
end

return SlotSelect
