--!strict
-- Building blocks for the title, Character Select and Creator pages. All
-- sizes are canvas pixels on the 640 x 360 overlay grid. The look follows
-- the panel references: dark navy panels with a thin steel border, gold for
-- the current choice, and the game's pixel font everywhere, typed names too.

local PixelUi = require(script.Parent.Parent.Battle.PixelUi)

local TitleUi = {}

TitleUi.Colors = {
	Panel = Color3.fromHex("#141b2c"),
	PanelEdge = Color3.fromHex("#5a6f8f"),
	Row = Color3.fromHex("#0f1524"),
	RowEdge = Color3.fromHex("#33425e"),
	Divider = Color3.fromHex("#2a3550"),
	Gold = Color3.fromHex("#efc65a"),
	GoldInk = Color3.fromHex("#2a1f08"),
	Text = Color3.fromHex("#f4efe1"),
	Dim = Color3.fromHex("#8c93a8"),
	Disabled = Color3.fromHex("#4b4f62"),
	Card = Color3.fromHex("#1a1230"),
	CardEdge = Color3.fromHex("#8f5bd9"),
	Portrait = Color3.fromHex("#0d0918"),
	Ink = PixelUi.Colors.Ink,
}

local Colors = TitleUi.Colors

TitleUi.TEXT = 14
TitleUi.SMALL = 12
TitleUi.TITLE = 16

function TitleUi.label(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	w: number,
	h: number,
	text: string,
	size: number?,
	color: Color3?,
	align: Enum.TextXAlignment?
): TextLabel
	local label = PixelUi.label(parent, name, x, y, w, h, text, color or Colors.Text, align)
	label.TextSize = size or TitleUi.TEXT
	return label
end

-- A filled rectangle with a 1 px border. Returns the outer frame.
function TitleUi.panel(parent: Instance, name: string, x: number, y: number, w: number, h: number, fill: Color3?, edge: Color3?): Frame
	local frame = PixelUi.frame(parent, name, x, y, w, h, fill or Colors.Panel)
	local stroke = Instance.new("UIStroke")
	stroke.Color = edge or Colors.PanelEdge
	stroke.Thickness = 1
	stroke.LineJoinMode = Enum.LineJoinMode.Miter
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = frame
	return frame
end

export type ButtonState = "Normal" | "Selected" | "Disabled" | "Gold"

export type Button = {
	frame: Frame,
	button: TextButton,
	setText: (text: string) -> (),
	setState: (state: ButtonState) -> (),
}

-- A bordered text button. Selected has a gold border and gold text; Gold is
-- the filled gold of a chosen toggle (MALE / FEMALE) or the main action.
function TitleUi.button(parent: Instance, name: string, x: number, y: number, w: number, h: number, text: string, size: number?): Button
	local frame = TitleUi.panel(parent, name, x, y, w, h, Colors.Row, Colors.RowEdge)
	local stroke = frame:FindFirstChildOfClass("UIStroke") :: UIStroke
	local button = PixelUi.button(frame, "Press", 0, 0, w, h, text)
	button.TextSize = size or TitleUi.SMALL
	local function setState(state: ButtonState)
		if state == "Disabled" then
			frame.BackgroundColor3 = Colors.Row
			stroke.Color = Colors.RowEdge
			button.TextColor3 = Colors.Disabled
		elseif state == "Selected" then
			frame.BackgroundColor3 = Colors.Row
			stroke.Color = Colors.Gold
			button.TextColor3 = Colors.Gold
		elseif state == "Gold" then
			frame.BackgroundColor3 = Colors.Gold
			stroke.Color = Colors.Gold
			button.TextColor3 = Colors.GoldInk
		else
			frame.BackgroundColor3 = Colors.Row
			stroke.Color = Colors.RowEdge
			button.TextColor3 = Colors.Text
		end
	end
	setState("Normal")
	return {
		frame = frame,
		button = button,
		setText = function(value: string)
			button.Text = value
		end,
		setState = setState,
	}
end

-- A colour chip that can be picked. The border turns gold when chosen.
export type Swatch = { frame: Frame, button: TextButton, setChosen: (chosen: boolean) -> () }

function TitleUi.swatch(parent: Instance, name: string, x: number, y: number, w: number, h: number, color: Color3): Swatch
	local frame = TitleUi.panel(parent, name, x, y, w, h, Colors.Row, Colors.RowEdge)
	local stroke = frame:FindFirstChildOfClass("UIStroke") :: UIStroke
	PixelUi.frame(frame, "Chip", 4, 4, w - 8, h - 8, color)
	local button = PixelUi.button(frame, "Press", 0, 0, w, h, "")
	return {
		frame = frame,
		button = button,
		setChosen = function(chosen: boolean)
			stroke.Color = if chosen then Colors.Gold else Colors.RowEdge
			stroke.Thickness = if chosen then 2 else 1
		end,
	}
end

-- Colours a label for a rarity: a gradient for Bizarre, a flat colour otherwise.
function TitleUi.paintRarity(label: TextLabel, color: Color3, gradient: { Color3 }?)
	local old = label:FindFirstChildOfClass("UIGradient")
	if old then
		old:Destroy()
	end
	if gradient then
		label.TextColor3 = Color3.new(1, 1, 1)
		local paint = Instance.new("UIGradient")
		paint.Color = ColorSequence.new(gradient[1], gradient[2])
		paint.Parent = label
	else
		label.TextColor3 = color
	end
end

return TitleUi
