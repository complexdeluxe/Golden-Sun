--!strict
-- Character Creator for a save slot.
--
-- The character stands in the middle of the screen. Left panel: name, gender,
-- age, the free bloodline roll and the bloodline odds list. Right panel: all
-- appearance choices together (skin tone, hairstyle, hair colour) with a
-- RANDOM button. CREATE saves the slot; BACK returns to Character Select.
--
-- There is no female sprite yet, so Female keeps the current body and says so.

local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local CampaignUi = require(script.Parent.Parent.Campaign.CampaignUi)
local TitleUi = require(script.Parent.TitleUi)
local Bloodlines = require(script.Parent.Bloodlines)
local SlotStore = require(script.Parent.SlotStore)
local Looks = require(script.Parent.Looks)

local Colors = TitleUi.Colors

local PANEL_W = 204
local PANEL_H = 344
local PANEL_TOP = 8
local DEFAULT_AGE = 17

local AGE_NOTE = "Younger characters age more slowly. Some things stay locked for non-adults."

export type Callbacks = {
	create: (index: number, character: SlotStore.Character) -> (),
	back: () -> (),
	toast: (message: string) -> (),
}

export type Page = {
	root: Frame,
	destroy: () -> (),
}

local CharacterCreator = {}

function CharacterCreator.new(canvas: Frame, slotIndex: number, callbacks: Callbacks): Page
	local root = PixelUi.frame(canvas, "Creator", 0, 0, 640, 360)
	root.ZIndex = 10

	local look = Looks.default()
	local gender: SlotStore.Gender = "Male"
	local age = DEFAULT_AGE
	local bloodlineId: string? = nil
	local typedName = ""

	-- Centre: the character, header and summary.
	local centreX = PANEL_W + 16
	local centreW = 640 - 2 * centreX
	TitleUi.label(root, "Title", centreX, 10, centreW, 18, `CREATE CHARACTER - SLOT {slotIndex}`, TitleUi.TEXT, Colors.Gold, Enum.TextXAlignment.Center)
	local fullName = TitleUi.label(root, "FullName", centreX, 30, centreW, 18, "", TitleUi.TITLE, Colors.Text, Enum.TextXAlignment.Center)
	local stage = PixelUi.frame(root, "Stage", 320 - 96, 56, 192, 192)
	PixelUi.frame(root, "Shadow", 320 - 56, 238, 112, 8, Color3.fromHex("#0b0716")).BackgroundTransparency = 0.4
	local figure = PixelUi.frame(stage, "Figure", 0, 0, 96, 96)
	local scale = Instance.new("UIScale")
	scale.Scale = 2
	scale.Parent = figure
	local preview = CampaignUi.preview(figure, "Preview", 0, 0)
	local summary = TitleUi.label(root, "Summary", centreX, 254, centreW, 14, "", TitleUi.SMALL, Colors.Text, Enum.TextXAlignment.Center)
	local lookLine = TitleUi.label(root, "Look", centreX, 270, centreW, 14, "", TitleUi.SMALL, Colors.Dim, Enum.TextXAlignment.Center)
	local hint = TitleUi.label(root, "Hint", centreX, 290, centreW, 14, "", TitleUi.SMALL, Colors.Gold, Enum.TextXAlignment.Center)
	local back = TitleUi.button(root, "Back", centreX + 10, 322, 84, 26, "BACK", TitleUi.TEXT)
	local create = TitleUi.button(root, "Create", 640 - centreX - 94, 322, 84, 26, "CREATE", TitleUi.TEXT)

	-- Left: who they are.
	local leftPanel = TitleUi.panel(root, "Character", 8, PANEL_TOP, PANEL_W, PANEL_H)
	local function rowLabel(parent: Frame, name: string, y: number, text: string): TextLabel
		return TitleUi.label(parent, name, 10, y, 80, 20, text, TitleUi.SMALL, Colors.Text)
	end
	local function divider(parent: Frame, y: number)
		PixelUi.frame(parent, `Divider{y}`, 6, y, PANEL_W - 12, 1, Colors.Divider)
	end

	rowLabel(leftPanel, "NameLabel", 8, "NAME")
	local nameBox = Instance.new("TextBox")
	nameBox.Name = "NameBox"
	nameBox.Position = UDim2.fromOffset(62, 6)
	nameBox.Size = UDim2.fromOffset(PANEL_W - 70, 24)
	nameBox.BackgroundColor3 = Colors.Row
	nameBox.BorderSizePixel = 0
	nameBox.FontFace = PixelUi.FONT
	nameBox.TextSize = TitleUi.TEXT
	nameBox.TextColor3 = Colors.Text
	nameBox.PlaceholderText = "TYPE A NAME"
	nameBox.PlaceholderColor3 = Colors.Dim
	nameBox.ClearTextOnFocus = false
	nameBox.Text = ""
	nameBox.TextXAlignment = Enum.TextXAlignment.Center
	nameBox.Parent = leftPanel
	local nameStroke = Instance.new("UIStroke")
	nameStroke.Color = Colors.RowEdge
	nameStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	nameStroke.Parent = nameBox
	divider(leftPanel, 36)

	rowLabel(leftPanel, "GenderLabel", 42, "GENDER")
	local male = TitleUi.button(leftPanel, "Male", 62, 42, 64, 22, "MALE")
	local female = TitleUi.button(leftPanel, "Female", 132, 42, 64, 22, "FEMALE")
	divider(leftPanel, 70)

	rowLabel(leftPanel, "AgeLabel", 76, "AGE")
	local ageDown = TitleUi.button(leftPanel, "AgeDown", 62, 76, 26, 22, "<")
	local ageValue = TitleUi.label(leftPanel, "AgeValue", 90, 76, 78, 22, "", TitleUi.TEXT, Colors.Text, Enum.TextXAlignment.Center)
	local ageUp = TitleUi.button(leftPanel, "AgeUp", 170, 76, 26, 22, ">")
	local ageNote = TitleUi.label(leftPanel, "AgeNote", 10, 100, PANEL_W - 20, 36, `{SlotStore.MIN_AGE} TO {SlotStore.MAX_AGE}. {AGE_NOTE}`, 10, Colors.Dim)
	ageNote.TextWrapped = true
	ageNote.TextYAlignment = Enum.TextYAlignment.Top
	divider(leftPanel, 140)

	rowLabel(leftPanel, "BloodlineLabel", 146, "BLOODLINE")
	local roll = TitleUi.button(leftPanel, "Roll", 120, 146, 76, 22, "ROLL")
	local rolled = TitleUi.label(leftPanel, "Rolled", 10, 172, PANEL_W - 20, 18, "NOT ROLLED", TitleUi.TEXT, Colors.Dim, Enum.TextXAlignment.Center)
	divider(leftPanel, 196)

	TitleUi.label(leftPanel, "ListTitle", 10, 200, PANEL_W - 20, 16, "BLOODLINES", TitleUi.TEXT, Colors.Gold)
	TitleUi.label(leftPanel, "ListSub", 10, 216, PANEL_W - 20, 12, "CHANCE PER ROLL (FREE)", 10, Colors.Dim)
	local rows: { [string]: Frame } = {}
	for i, line in Bloodlines.LIST do
		local style = Bloodlines.RARITY[line.rarity]
		local y = 232 + (i - 1) * 22
		local row = TitleUi.panel(leftPanel, `Row{line.id}`, 6, y, PANEL_W - 12, 20, Colors.Row, Colors.RowEdge)
		PixelUi.frame(row, "Chip", 6, 6, 8, 8, style.color)
		local name = TitleUi.label(row, "Name", 20, 0, 80, 20, string.upper(line.name), TitleUi.SMALL, style.color)
		TitleUi.paintRarity(name, style.color, style.gradient)
		TitleUi.label(row, "Rarity", 92, 0, 60, 20, style.label, 10, style.color)
		local chance = Bloodlines.chance(line)
		local whole = math.round(chance)
		local text = if math.abs(chance - whole) < 1e-6 then `{whole}%` else string.format("%.1f%%", chance)
		TitleUi.label(row, "Chance", PANEL_W - 64, 0, 46, 20, text, TitleUi.SMALL, style.color, Enum.TextXAlignment.Right)
		rows[line.id] = row
	end

	-- Right: how they look.
	local rightPanel = TitleUi.panel(root, "Appearance", 640 - 8 - PANEL_W, PANEL_TOP, PANEL_W, PANEL_H)
	rowLabel(rightPanel, "AppearanceLabel", 8, "APPEARANCE")
	local random = TitleUi.button(rightPanel, "Random", 112, 6, 84, 24, "RANDOM")
	random.setState("Selected")
	divider(rightPanel, 36)

	rowLabel(rightPanel, "SkinLabel", 42, "SKIN")
	local skins: { TitleUi.Swatch } = {}
	for i, tone in Looks.catalog.skinTones do
		skins[i] = TitleUi.swatch(rightPanel, `Skin{tone.id}`, 10 + (i - 1) * 46, 64, 42, 28, Color3.fromHex(tone.swatchHex))
	end
	local skinName = TitleUi.label(rightPanel, "SkinName", 10, 94, PANEL_W - 20, 14, "", TitleUi.SMALL, Colors.Dim, Enum.TextXAlignment.Center)
	divider(rightPanel, 114)

	rowLabel(rightPanel, "HairLabel", 120, "HAIR")
	local hairPrev = TitleUi.button(rightPanel, "HairPrev", 10, 142, 30, 26, "<")
	local hairName = TitleUi.label(rightPanel, "HairName", 42, 142, PANEL_W - 84, 26, "", TitleUi.TEXT, Colors.Text, Enum.TextXAlignment.Center)
	local hairNext = TitleUi.button(rightPanel, "HairNext", PANEL_W - 40, 142, 30, 26, ">")
	divider(rightPanel, 176)

	rowLabel(rightPanel, "ColorLabel", 182, "HAIR COLOR")
	local colorSwatches: { TitleUi.Swatch } = {}
	for i, color in Looks.catalog.hairColors or {} do
		local column = (i - 1) % 4
		local row = (i - 1) // 4
		colorSwatches[i] = TitleUi.swatch(rightPanel, `Color{color.id}`, 10 + column * 46, 204 + row * 34, 42, 30, Color3.fromHex(color.hex))
	end
	local colorName = TitleUi.label(rightPanel, "ColorName", 10, 276, PANEL_W - 20, 14, "", TitleUi.SMALL, Colors.Dim, Enum.TextXAlignment.Center)
	local genderNote = TitleUi.label(rightPanel, "GenderNote", 10, 300, PANEL_W - 20, 36, "", 10, Colors.Dim, Enum.TextXAlignment.Center)
	genderNote.TextWrapped = true

	local hintText = ""

	local function currentName(): (string?, string?)
		return SlotStore.cleanName(typedName)
	end

	local function refresh()
		local line = Bloodlines.byId(bloodlineId)
		local first = currentName()
		local surname = if line then line.name else "???"
		fullName.Text = string.upper(`{first or "???"} {surname}`)
		if line then
			local style = Bloodlines.RARITY[line.rarity]
			TitleUi.paintRarity(fullName, style.color, style.gradient)
			rolled.Text = `{string.upper(line.name)} ({style.label})`
			TitleUi.paintRarity(rolled, style.color, style.gradient)
		else
			TitleUi.paintRarity(fullName, Colors.Text, nil)
			rolled.Text = "NOT ROLLED"
			TitleUi.paintRarity(rolled, Colors.Dim, nil)
		end
		for id, row in rows do
			local stroke = row:FindFirstChildOfClass("UIStroke") :: UIStroke
			stroke.Color = if id == bloodlineId then Colors.Gold else Colors.RowEdge
		end

		preview.set(look, Looks.swatchHex(look.skinToneId), Looks.spritesFor(look))
		summary.Text = `{string.upper(gender)}  /  AGE {age}  /  HUMAN`
		lookLine.Text = string.upper(`{look.skinToneId} / {Looks.hairLabel(look.hairStyleId)} / {Looks.hairColorLabel(look.hairColorHex)}`)

		male.setState(if gender == "Male" then "Gold" else "Normal")
		female.setState(if gender == "Female" then "Gold" else "Normal")
		genderNote.Text = if gender == "Female" then "NO FEMALE SPRITE YET. THE CURRENT BODY IS SHOWN." else ""
		ageValue.Text = tostring(age)
		ageDown.setState(if age > SlotStore.MIN_AGE then "Normal" else "Disabled")
		ageUp.setState(if age < SlotStore.MAX_AGE then "Normal" else "Disabled")

		for i, tone in Looks.catalog.skinTones do
			skins[i].setChosen(tone.id == look.skinToneId)
		end
		skinName.Text = string.upper(look.skinToneId)
		hairName.Text = string.upper(Looks.hairLabel(look.hairStyleId))
		for i, color in Looks.catalog.hairColors or {} do
			colorSwatches[i].setChosen(look.hairColorHex ~= nil and string.upper(color.hex) == string.upper(look.hairColorHex))
		end
		colorName.Text = string.upper(Looks.hairColorLabel(look.hairColorHex))

		local _, nameError = currentName()
		local ready = nameError == nil and line ~= nil
		create.setState(if ready then "Gold" else "Disabled")
		hint.Text = if hintText ~= "" then hintText elseif nameError and typedName ~= "" then nameError else ""
	end

	nameBox:GetPropertyChangedSignal("Text"):Connect(function()
		if #nameBox.Text > SlotStore.NAME_MAX then
			nameBox.Text = string.sub(nameBox.Text, 1, SlotStore.NAME_MAX)
			return
		end
		typedName = nameBox.Text
		hintText = ""
		refresh()
	end)
	male.button.Activated:Connect(function()
		gender = "Male"
		refresh()
	end)
	female.button.Activated:Connect(function()
		gender = "Female"
		refresh()
	end)
	ageDown.button.Activated:Connect(function()
		age = math.max(SlotStore.MIN_AGE, age - 1)
		refresh()
	end)
	ageUp.button.Activated:Connect(function()
		age = math.min(SlotStore.MAX_AGE, age + 1)
		refresh()
	end)
	roll.button.Activated:Connect(function()
		bloodlineId = Bloodlines.roll().id
		hintText = ""
		refresh()
	end)
	random.button.Activated:Connect(function()
		look = Looks.random()
		refresh()
	end)
	for i, tone in Looks.catalog.skinTones do
		skins[i].button.Activated:Connect(function()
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
	hairPrev.button.Activated:Connect(function()
		stepHair(-1)
	end)
	hairNext.button.Activated:Connect(function()
		stepHair(1)
	end)
	for i, color in Looks.catalog.hairColors or {} do
		colorSwatches[i].button.Activated:Connect(function()
			look.hairColorHex = color.hex
			refresh()
		end)
	end
	back.button.Activated:Connect(callbacks.back)
	create.button.Activated:Connect(function()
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
		callbacks.create(slotIndex, {
			firstName = name,
			gender = gender,
			age = age,
			bloodlineId = bloodlineId :: string,
			race = "Human",
			primary = nil,
			level = 1,
			appearance = table.clone(look),
		})
	end)

	refresh()

	return {
		root = root,
		destroy = function()
			root:Destroy()
		end,
	}
end

return CharacterCreator
