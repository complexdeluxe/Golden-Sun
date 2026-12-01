--!strict
-- Character Select: three save slot cards per page, with arrows to page.
--
-- Card layout follows the slot template: slot number, full name, level and
-- age, a portrait, then bloodline (rarity coloured), race and primary. An
-- open slot with no character shows "???"; a locked slot shows a padlock and
-- offers the (stubbed) Robux unlock. Every piece is a plain frame or label so
-- the final card art can be dropped in behind them later.

local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local CampaignUi = require(script.Parent.Parent.Campaign.CampaignUi)
local TitleUi = require(script.Parent.TitleUi)
local Bloodlines = require(script.Parent.Bloodlines)
local SlotStore = require(script.Parent.SlotStore)
local Looks = require(script.Parent.Looks)

local Colors = TitleUi.Colors

local PER_PAGE = 3
local CARD_W, CARD_H = 176, 262
local CARD_GAP = 12
local CARD_TOP = 48
local PORTRAIT = 156

export type Callbacks = {
	-- A filled slot was picked: play that character.
	play: (slot: SlotStore.Slot) -> (),
	-- An empty open slot was picked: open the Creator for it.
	create: (index: number) -> (),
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
	local lock = PixelUi.frame(parent, "Lock", 34, 30, 88, 96)
	PixelUi.frame(lock, "ShackleLeft", 16, 0, 12, 44, white)
	PixelUi.frame(lock, "ShackleRight", 60, 0, 12, 44, white)
	PixelUi.frame(lock, "ShackleTop", 16, 0, 56, 12, white)
	PixelUi.frame(lock, "Body", 0, 40, 88, 56, white)
	PixelUi.frame(lock, "Keyhole", 40, 56, 8, 22, Colors.Portrait)
	return lock
end

function SlotSelect.new(canvas: Frame, store: SlotStore.Store, callbacks: Callbacks): Page
	local root = PixelUi.frame(canvas, "SlotSelect", 0, 0, 640, 360)
	root.ZIndex = 10

	TitleUi.label(root, "Title", 0, 10, 640, 20, "CHARACTER SELECT", TitleUi.TITLE, Colors.Gold, Enum.TextXAlignment.Center)

	local page = 1
	local pages = math.max(1, math.ceil(SlotStore.MAX_SLOTS / PER_PAGE))
	local left = math.floor((640 - (CARD_W * PER_PAGE + CARD_GAP * (PER_PAGE - 1))) / 2)

	type Card = {
		header: TextLabel,
		frame: Frame,
		stroke: UIStroke,
		name: TextLabel,
		sub: TextLabel,
		portrait: Frame,
		preview: CampaignUi.Preview,
		question: TextLabel,
		lock: Frame,
		bloodline: TextLabel,
		race: TextLabel,
		primary: TextLabel,
		press: TextButton,
	}
	local cards: { Card } = {}

	for i = 1, PER_PAGE do
		local x = left + (i - 1) * (CARD_W + CARD_GAP)
		local header = TitleUi.label(root, `Header{i}`, x, CARD_TOP - 18, CARD_W, 16, "", TitleUi.TEXT, Colors.Text, Enum.TextXAlignment.Center)
		local frame = TitleUi.panel(root, `Card{i}`, x, CARD_TOP, CARD_W, CARD_H, Colors.Card, Colors.CardEdge)
		local name = TitleUi.label(frame, "Name", 4, 6, CARD_W - 8, 18, "", TitleUi.TITLE, Colors.Text, Enum.TextXAlignment.Center)
		local sub = TitleUi.label(frame, "Sub", 4, 24, CARD_W - 8, 14, "", TitleUi.SMALL, Colors.Dim, Enum.TextXAlignment.Center)
		local portrait = TitleUi.panel(frame, "Portrait", (CARD_W - PORTRAIT) // 2, 42, PORTRAIT, PORTRAIT, Colors.Portrait, Colors.RowEdge)
		portrait.ClipsDescendants = true
		local holder = PixelUi.frame(portrait, "Figure", 6, 6, 96, 96)
		local scale = Instance.new("UIScale")
		scale.Scale = 1.5
		scale.Parent = holder
		local preview = CampaignUi.preview(holder, "Preview", 0, 0)
		local question = TitleUi.label(portrait, "Question", 0, 0, PORTRAIT, PORTRAIT, "?", 96, Colors.Text, Enum.TextXAlignment.Center)
		local lock = drawLock(portrait)
		local bloodline = TitleUi.label(frame, "Bloodline", 4, 204, CARD_W - 8, 16, "", TitleUi.TEXT, Colors.Text, Enum.TextXAlignment.Center)
		local race = TitleUi.label(frame, "Race", 4, 222, CARD_W - 8, 14, "", TitleUi.SMALL, Colors.Text, Enum.TextXAlignment.Center)
		local primary = TitleUi.label(frame, "Primary", 4, 240, CARD_W - 8, 14, "", TitleUi.SMALL, Colors.Text, Enum.TextXAlignment.Center)
		local press = PixelUi.button(frame, "Press", 0, 0, CARD_W, CARD_H, "")
		press.ZIndex = 3
		press.MouseEnter:Connect(function()
			cards[i].stroke.Color = Colors.Gold
		end)
		press.MouseLeave:Connect(function()
			cards[i].stroke.Color = Colors.CardEdge
		end)
		cards[i] = {
			header = header,
			frame = frame,
			stroke = frame:FindFirstChildOfClass("UIStroke") :: UIStroke,
			name = name,
			sub = sub,
			portrait = portrait,
			preview = preview,
			question = question,
			lock = lock,
			bloodline = bloodline,
			race = race,
			primary = primary,
			press = press,
		}
	end

	local arrowY = CARD_TOP + CARD_H // 2 - 24
	local prev = TitleUi.button(root, "Prev", left - 40, arrowY, 30, 48, "<", TitleUi.TITLE)
	local nextButton = TitleUi.button(root, "Next", 640 - left + 10, arrowY, 30, 48, ">", TitleUi.TITLE)
	local pageLabel = TitleUi.label(root, "Page", 0, CARD_TOP + CARD_H + 8, 640, 14, "", TitleUi.SMALL, Colors.Dim, Enum.TextXAlignment.Center)
	local back = TitleUi.button(root, "Back", 16, 326, 88, 24, "BACK", TitleUi.TEXT)

	local function slotAt(i: number): SlotStore.Slot?
		return store:get((page - 1) * PER_PAGE + i)
	end

	local function refresh()
		for i, card in cards do
			local slot = slotAt(i)
			card.frame.Visible = slot ~= nil
			card.header.Visible = slot ~= nil
			if slot then
				card.header.Text = `SLOT {slot.index}`
				local character = slot.character
				card.question.Visible = not slot.locked and character == nil
				card.lock.Visible = slot.locked
				card.preview.root.Visible = character ~= nil
				TitleUi.paintRarity(card.bloodline, Colors.Text, nil)
				if character then
					local line = Bloodlines.byId(character.bloodlineId)
					card.name.Text = SlotSelect.fullName(character)
					card.sub.Text = `LEVEL {character.level} || AGE {character.age}`
					card.preview.set(character.appearance, Looks.swatchHex(character.appearance.skinToneId), Looks.spritesFor(character.appearance))
					if line then
						local style = Bloodlines.RARITY[line.rarity]
						card.bloodline.Text = `{string.upper(line.name)} ({style.label})`
						TitleUi.paintRarity(card.bloodline, style.color, style.gradient)
					else
						card.bloodline.Text = "NONE"
					end
					card.race.Text = `RACE: {string.upper(character.race)}`
					card.primary.Text = `PRIMARY: {string.upper(character.primary or "None")}`
				else
					card.name.Text = if slot.locked then "LOCKED" else "??? ???"
					card.sub.Text = if slot.locked then "BUY WITH ROBUX" else "LEVEL 0 || AGE 0"
					card.bloodline.Text = "BLOODLINE: NONE"
					card.race.Text = "RACE: NONE"
					card.primary.Text = "PRIMARY: NONE"
				end
			end
		end
		pageLabel.Text = `PAGE {page} / {pages}`
		prev.setState(if pages > 1 then "Normal" else "Disabled")
		nextButton.setState(if pages > 1 then "Normal" else "Disabled")
	end

	for i, card in cards do
		card.press.Activated:Connect(function()
			local slot = slotAt(i)
			if not slot then
				return
			end
			if slot.locked then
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
	prev.button.Activated:Connect(function()
		page = if page <= 1 then pages else page - 1
		refresh()
	end)
	nextButton.button.Activated:Connect(function()
		page = if page >= pages then 1 else page + 1
		refresh()
	end)
	back.button.Activated:Connect(callbacks.back)

	refresh()

	return {
		root = root,
		refresh = refresh,
		destroy = function()
			root:Destroy()
		end,
	}
end

return SlotSelect
