--!strict
-- The Party window: you plus two companions.
--
-- Left: the three party rows (you first), then every companion you own.
-- Right: the picked companion's picture, numbers and abilities, with a
-- button to add or remove them. Every change is sent straight away as one
-- SetParty with the whole party in slot order.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HubTypes = require(ReplicatedStorage.Shared.Contracts.HubTypes)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local Screen = require(script.Parent.Parent.Screen)
local WindowKit = require(script.Parent.WindowKit)
local PartArt = require(script.Parent.PartArt)

type Snapshot = HubTypes.CampaignSnapshot
type Card = HubTypes.CompanionCardView

local Colors = WindowKit.Colors

export type Options = {
	actions: Screen.Actions,
	playerName: string,
	onClose: () -> (),
}

export type Window = {
	render: (snapshot: Snapshot) -> (),
	setBusy: (busy: boolean) -> (),
	destroy: () -> (),
}

local TARGET_TEXT = { Single = "ONE FOE", AllFoes = "ALL FOES", Self = "SELF" }

local PartyWindow = {}

function PartyWindow.open(layer: Frame, options: Options): Window
	local actions = options.actions
	local window = WindowKit.window(layer, "PartyWindow", "PARTY", options.onClose)
	local body = window.body
	local snapshot: Snapshot? = nil
	local busy = false
	local focused: string? = nil
	-- The slot an ADD was pressed on; the next roster pick fills it.
	local picking: number? = nil

	-- Party rows -----------------------------------------------------------------
	WindowKit.label(body, "HeadName", 76, 2, 120, 12, "NAME", MenuKit.TINY, Colors.Muted)
	WindowKit.label(body, "HeadHp", 196, 2, 34, 12, "HP", MenuKit.TINY, Colors.Muted, Enum.TextXAlignment.Center)
	WindowKit.label(body, "HeadPow", 230, 2, 34, 12, "POW", MenuKit.TINY, Colors.Muted, Enum.TextXAlignment.Center)
	WindowKit.label(body, "HeadSpd", 264, 2, 34, 12, "SPD", MenuKit.TINY, Colors.Muted, Enum.TextXAlignment.Center)
	type Row = {
		frame: Frame, portrait: WindowKit.Portrait, name: TextLabel, tag: TextLabel,
		hp: TextLabel, pow: TextLabel, spd: TextLabel,
		up: WindowKit.Button?, down: WindowKit.Button?, remove: WindowKit.Button?, add: WindowKit.Button?, press: TextButton,
	}
	local rows: { Row } = {}
	for i = 1, 3 do
		local y = 16 + (i - 1) * 44
		local frame = WindowKit.inset(body, `Row{i}`, 8, y, 296, 40, Colors.Row, Colors.RowEdge)
		WindowKit.label(frame, "Index", 0, 0, 22, 40, `{i}`, MenuKit.TITLE, Colors.Text, Enum.TextXAlignment.Center)
		local portrait = WindowKit.portrait(frame, "Face", 24, 2, 36, 36, 128)
		local name = WindowKit.label(frame, "Name", 66, 4, 130, 14, "", MenuKit.SMALL, Colors.Text)
		local tag = WindowKit.label(frame, "Tag", 66, 20, 130, 12, "", MenuKit.TINY, Colors.Muted)
		local hp = WindowKit.label(frame, "Hp", 188, 0, 34, 40, "", MenuKit.SMALL, Colors.Emerald, Enum.TextXAlignment.Center)
		local pow = WindowKit.label(frame, "Pow", 222, 0, 34, 40, "", MenuKit.SMALL, Colors.Emerald, Enum.TextXAlignment.Center)
		local spd = WindowKit.label(frame, "Spd", 256, 0, 34, 40, "", MenuKit.SMALL, Colors.Emerald, Enum.TextXAlignment.Center)
		local press = Instance.new("TextButton")
		press.Name = "Press"
		press.BackgroundTransparency = 1
		press.Text = ""
		press.Size = UDim2.fromOffset(186, 40)
		press.Parent = frame
		local row: Row = { frame = frame, portrait = portrait, name = name, tag = tag, hp = hp, pow = pow, spd = spd, press = press }
		if i > 1 then
			row.add = WindowKit.button(frame, "Add", 196, 8, 92, 24, "ADD", "Primary", MenuKit.SMALL)
		end
		rows[i] = row
	end
	local slotNote = WindowKit.paragraph(body, "SlotNote", 8, 150, 296, 22, "")
	-- A story companion asking to join shows here, with RECRUIT.
	local recruitButton = WindowKit.button(body, "Recruit", 214, 148, 90, 22, "RECRUIT", "Primary", MenuKit.SMALL)
	recruitButton.frame.Visible = false
	recruitButton.button.Activated:Connect(function()
		local current = snapshot
		if busy or not current or current.companion.state ~= "Offered" then return end
		local companion = current.companion
		if not companion.legality.canUse then
			actions.toast(companion.legality.disabledReason or "Not available.")
			return
		end
		actions.submit({ kind = "RecruitCompanion", offerId = companion.offerId })
	end)

	-- Roster ------------------------------------------------------------------------
	local rosterTitle = WindowKit.label(body, "RosterTitle", 8, 172, 200, 12, "YOUR COMPANIONS", MenuKit.TINY, Colors.Gold)
	local roster, setRosterHeight = WindowKit.scroller(body, "Roster", 8, 186, 296, 64)
	local autoButton = WindowKit.button(body, "Auto", 8, 256, 92, 20, "AUTO", "Normal", MenuKit.SMALL)
	local clearButton = WindowKit.button(body, "Clear", 108, 256, 92, 20, "CLEAR", "Normal", MenuKit.SMALL)
	local pickHint = WindowKit.label(body, "PickHint", 206, 256, 98, 20, "", MenuKit.TINY, Colors.GoldHi, Enum.TextXAlignment.Center)

	-- Detail ------------------------------------------------------------------------
	local detail = WindowKit.inset(body, "Detail", 312, 4, 224, 272, Colors.Row, Colors.RowEdge)
	local picture = WindowKit.portrait(detail, "Picture", 6, 6, 212, 100)
	local detailName = WindowKit.label(detail, "Name", 8, 110, 208, 14, "", MenuKit.TEXT, Colors.Text)
	local detailTag = WindowKit.label(detail, "Tag", 8, 126, 208, 12, "", MenuKit.TINY, Colors.Muted)
	local detailStats = WindowKit.label(detail, "Stats", 8, 140, 208, 12, "", MenuKit.TINY, Colors.Emerald)
	local detailText = WindowKit.paragraph(detail, "Text", 8, 154, 208, 24, "", MenuKit.TINY, Colors.Text)
	local abilities, setAbilityHeight = WindowKit.scroller(detail, "Abilities", 4, 180, 216, 64)
	local detailButton = WindowKit.button(detail, "Toggle", 8, 248, 208, 20, "", "Primary", MenuKit.SMALL)

	local function party(): HubTypes.PartyView?
		local current = snapshot
		return if current then current.party else nil
	end
	local function card(id: string?): Card?
		local view = party()
		if not view or not id then return nil end
		for _, entry in view.roster do
			if entry.companionId == id then return entry end
		end
		return nil
	end
	local function send(members: { string })
		if busy then return end
		picking = nil
		actions.submit({ kind = "SetParty", companionIds = members })
	end
	local function canEdit(): boolean
		local view = party()
		if not view then return false end
		if not view.legality.canUse then
			actions.toast(view.legality.disabledReason or "Not available.")
			return false
		end
		return not busy
	end

	local rerender: () -> ()
	local function addToParty(id: string, slot: number?)
		local view = party()
		if not view or not canEdit() then return end
		local members = table.clone(view.members)
		local at = table.find(members, id)
		if at then table.remove(members, at) end
		local index = math.clamp(slot or (#members + 1), 1, #members + 1)
		if #members >= view.maxMembers then
			if slot then
				members[math.min(index, view.maxMembers)] = id
			else
				return actions.toast(`The party is full. Remove someone first.`)
			end
		else
			table.insert(members, index, id)
		end
		send(members)
	end
	local function removeFromParty(id: string)
		local view = party()
		if not view or not canEdit() then return end
		local members = table.clone(view.members)
		local at = table.find(members, id)
		if at then table.remove(members, at) end
		send(members)
	end

	-- Buttons on companion rows (2 and 3).
	for i = 2, 3 do
		local row = rows[i]
		row.up = WindowKit.button(row.frame, "Up", 196, 8, 28, 24, "^", "Normal", MenuKit.SMALL)
		row.down = WindowKit.button(row.frame, "Down", 228, 8, 28, 24, "v", "Normal", MenuKit.SMALL)
		row.remove = WindowKit.button(row.frame, "Remove", 260, 8, 28, 24, "X", "Normal", MenuKit.SMALL)
		local slot = i - 1
		;(row.add :: WindowKit.Button).frame.ZIndex = 2
		;(row.add :: WindowKit.Button).button.Activated:Connect(function()
			picking = slot
			rerender()
		end)
		;(row.up :: WindowKit.Button).button.Activated:Connect(function()
			local view = party()
			if not view or slot <= 1 or not canEdit() then return end
			local members = table.clone(view.members)
			members[slot], members[slot - 1] = members[slot - 1], members[slot]
			send(members)
		end)
		;(row.down :: WindowKit.Button).button.Activated:Connect(function()
			local view = party()
			if not view or slot >= #view.members or not canEdit() then return end
			local members = table.clone(view.members)
			members[slot], members[slot + 1] = members[slot + 1], members[slot]
			send(members)
		end)
		;(row.remove :: WindowKit.Button).button.Activated:Connect(function()
			local view = party()
			local id = if view then view.members[slot] else nil
			if id then removeFromParty(id) end
		end)
		row.press.Activated:Connect(function()
			local view = party()
			local id = if view then view.members[slot] else nil
			if id then
				focused = id
				rerender()
			end
		end)
	end
	autoButton.button.Activated:Connect(function()
		local view = party()
		if not view or not canEdit() then return end
		local members: { string } = {}
		for _, entry in view.roster do
			if #members < view.maxMembers then table.insert(members, entry.companionId) end
		end
		send(members)
	end)
	clearButton.button.Activated:Connect(function()
		if canEdit() then send({}) end
	end)
	detailButton.button.Activated:Connect(function()
		local view = party()
		local id = focused
		if not view or not id then return end
		if table.find(view.members, id) then
			removeFromParty(id)
		else
			addToParty(id, picking)
		end
	end)

	local function renderDetail(view: HubTypes.PartyView)
		local entry = card(focused)
		for _, child in abilities:GetChildren() do
			if child:IsA("GuiObject") then child:Destroy() end
		end
		if not entry then
			picture.setStage(nil)
			picture.setSprite(nil)
			detailName.Text = "PICK A COMPANION"
			detailTag.Text = ""
			detailStats.Text = ""
			detailText.Text = "Pick someone from your companions to see what they can do."
			detailButton.frame.Visible = false
			setAbilityHeight(0)
			return
		end
		picture.setStage(WindowKit.asset(PartArt.style(entry.storyPart).stageKey))
		picture.setSprite(entry.spriteKey or "CompanionIdle")
		detailName.Text = string.upper(entry.label)
		detailName.TextColor3 = (WindowKit.Rarity :: any)[entry.rarity] or Colors.Text
		detailTag.Text = `{string.upper(entry.rarity)}  ·  PART {entry.storyPart}`
		detailStats.Text = `HP {entry.stats.maxHp}   POW {entry.stats.power}   SPD {entry.stats.speed}`
		detailText.Text = entry.description
		local y = 0
		if #entry.abilities == 0 then
			WindowKit.paragraph(abilities, "None", 4, 0, 200, 24, "NO ABILITIES. FIGHTS WITH BASIC ATTACKS.", MenuKit.TINY, Colors.Disabled)
			y = 24
		end
		for i, ability in entry.abilities do
			local box = WindowKit.inset(abilities, `Ability{i}`, 4, y, 200, 44, Colors.PanelDark, Colors.Divider)
			WindowKit.label(box, "Name", 4, 2, 130, 12, string.upper(ability.name), MenuKit.TINY, Colors.GoldHi)
			WindowKit.label(box, "Target", 120, 2, 76, 12, (TARGET_TEXT :: any)[ability.target] or "", MenuKit.TINY, Colors.Muted, Enum.TextXAlignment.Right)
			WindowKit.paragraph(box, "Detail", 4, 15, 192, 28, ability.detail, MenuKit.TINY, Colors.Text)
			y += 48
		end
		setAbilityHeight(y)
		local inParty = table.find(view.members, entry.companionId) ~= nil
		detailButton.frame.Visible = true
		if inParty then
			detailButton.setText("REMOVE FROM PARTY")
			detailButton.setStyle(if busy then "Muted" else "Normal")
		elseif picking then
			detailButton.setText(`PUT IN SLOT {picking + 1}`)
			detailButton.setStyle(if busy then "Muted" else "Primary")
		else
			detailButton.setText("ADD TO PARTY")
			detailButton.setStyle(if busy or #view.members >= view.maxMembers then "Muted" else "Primary")
		end
	end

	local rosterButtons: { [string]: WindowKit.Button } = {}
	function rerender()
		local current = snapshot
		local view = party()
		if not current or not view then
			slotNote.Text = "The party needs the game server."
			return
		end
		-- You.
		local me = rows[1]
		me.portrait.setPlayer(current.character.appearance, current.character.appearanceSprites)
		me.name.Text = string.upper(options.playerName)
		me.name.TextColor3 = Colors.GoldHi
		me.tag.Text = `LV {current.character.level}  ·  YOU`
		local stats = current.stats
		me.hp.Text = if stats then `{stats.fight.maxHp}` else "-"
		me.pow.Text = if stats then `{stats.fight.power}` else "-"
		me.spd.Text = if stats then `{stats.fight.speed}` else "-"
		-- Companions.
		for i = 2, 3 do
			local row = rows[i]
			local slot = i - 1
			local entry = card(view.members[slot])
			local filled = entry ~= nil
			;(row.add :: WindowKit.Button).frame.Visible = not filled
			;(row.add :: WindowKit.Button).setStyle(if picking == slot then "Gold" elseif busy then "Muted" else "Primary")
			;(row.add :: WindowKit.Button).setText(if picking == slot then "PICK BELOW" else "ADD")
			;(row.up :: WindowKit.Button).frame.Visible = filled
			;(row.down :: WindowKit.Button).frame.Visible = filled
			;(row.remove :: WindowKit.Button).frame.Visible = filled
			;(row.up :: WindowKit.Button).setEnabled(slot > 1 and not busy)
			;(row.down :: WindowKit.Button).setEnabled(slot < #view.members and not busy)
			;(row.remove :: WindowKit.Button).setEnabled(not busy)
			row.portrait.frame.Visible = filled
			row.hp.Visible, row.pow.Visible, row.spd.Visible = false, false, false
			if entry then
				row.portrait.setStage(nil)
				row.portrait.setSprite(entry.spriteKey or "CompanionIdle")
				row.name.Text = string.upper(entry.label)
				row.name.TextColor3 = (WindowKit.Rarity :: any)[entry.rarity] or Colors.Text
				row.tag.Text = if slot <= view.fightingMembers then `{string.upper(entry.rarity)}  ·  FIGHTS WITH YOU`
					else `{string.upper(entry.rarity)}  ·  ON STANDBY`
				row.tag.TextColor3 = if slot <= view.fightingMembers then Colors.Emerald else Colors.Muted
				row.frame.BackgroundColor3 = if focused == entry.companionId then Colors.Header else Colors.Row
			else
				row.name.Text = ""
				row.tag.Text = ""
				row.frame.BackgroundColor3 = Colors.Row
			end
		end
		slotNote.Text = if view.fightingMembers < view.maxMembers
			then `Slot 2 fights beside you now. Slot 3 is saved and joins once fights hold three allies.`
			else ""
		local latest = snapshot
		local offer = if latest and latest.companion.state == "Offered" then latest.companion else nil
		recruitButton.frame.Visible = offer ~= nil
		slotNote.Size = UDim2.fromOffset(if offer then 200 else 296, 22)
		if offer then
			slotNote.Text = `{string.upper(offer.label)} WANTS TO JOIN YOU.`
			slotNote.TextColor3 = Colors.GoldHi
			recruitButton.setEnabled(not busy and offer.legality.canUse)
		else
			slotNote.TextColor3 = Colors.Text
		end
		pickHint.Text = if picking then "PICK SOMEONE" else ""
		autoButton.setEnabled(not busy and #view.roster > 0)
		clearButton.setEnabled(not busy and #view.members > 0)

		-- Roster list.
		local seen: { [string]: boolean } = {}
		for index, entry in view.roster do
			seen[entry.companionId] = true
			local existing = rosterButtons[entry.companionId]
			local button: WindowKit.Button
			if existing then
				button = existing
			else
				button = WindowKit.button(roster, entry.companionId, 0, 0, 284, 20, "", "Normal", MenuKit.TINY)
				button.button.TextXAlignment = Enum.TextXAlignment.Left
				rosterButtons[entry.companionId] = button
				local id = entry.companionId
				button.button.Activated:Connect(function()
					local pickSlot = picking
					focused = id
					if pickSlot then
						addToParty(id, pickSlot)
					end
					rerender()
				end)
			end
			button.frame.Position = UDim2.fromOffset(142, 10 + (index - 1) * 22)
			local slot = table.find(view.members, entry.companionId)
			button.setText(`   {string.upper(entry.label)}  ·  {string.upper(entry.rarity)}` .. (if slot then `  ·  SLOT {slot + 1}` else ""))
			button.button.TextColor3 = (WindowKit.Rarity :: any)[entry.rarity] or Colors.Text
			button.setStyle(if focused == entry.companionId then "Gold" else "Normal")
			if focused ~= entry.companionId then
				button.button.TextColor3 = (WindowKit.Rarity :: any)[entry.rarity] or Colors.Text
			end
		end
		for id, button in rosterButtons do
			if not seen[id] then
				button.frame:Destroy()
				rosterButtons[id] = nil
			end
		end
		setRosterHeight(#view.roster * 22)
		rosterTitle.Text = `YOUR COMPANIONS ({#view.roster})`
		if focused == nil and view.roster[1] then
			focused = view.members[1] or view.roster[1].companionId
		end
		renderDetail(view)
	end

	return {
		render = function(current: Snapshot)
			snapshot = current
			rerender()
		end,
		setBusy = function(value: boolean)
			busy = value
			rerender()
		end,
		destroy = function()
			window.destroy()
		end,
	}
end

return PartyWindow
