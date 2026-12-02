--!strict
-- The royal purple and gold menu style from the menu concept builder
-- (build_menu_ui_concepts.py), as Roblox UI on the 640 x 360 title canvas.
--
-- Panels: ink outline, violet (or gold) border, dark fill, gold corner
-- brackets and an optional purple header strip with a gold underline.
-- Buttons come in four styles: Normal (violet), Gold (chosen tab or toggle),
-- Primary (filled gold main action) and Muted (unavailable).
-- Screens put a top banner across the top with a gold pixel star, a title
-- and a muted subtitle. Buttons get a dim yellow edge while hovered; the
-- page motion (slides, fades, hover growth) is in MenuMotion.

local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local MenuMotion = require(script.Parent.MenuMotion)

local MenuKit = {}

MenuKit.Colors = {
	Ink = Color3.fromRGB(14, 16, 26),
	PanelDark = Color3.fromRGB(21, 12, 38),
	PanelMid = Color3.fromRGB(36, 20, 66),
	Header = Color3.fromRGB(66, 31, 114),
	Border = Color3.fromRGB(132, 74, 214),
	Lavender = Color3.fromRGB(176, 108, 255),
	Gold = Color3.fromRGB(244, 202, 76),
	GoldHi = Color3.fromRGB(255, 235, 148),
	Pink = Color3.fromRGB(232, 67, 200),
	Crimson = Color3.fromRGB(204, 34, 86),
	Emerald = Color3.fromRGB(56, 217, 124),
	Cyan = Color3.fromRGB(56, 212, 255),
	Text = Color3.fromRGB(247, 244, 255),
	Muted = Color3.fromRGB(182, 166, 214),
	Disabled = Color3.fromRGB(110, 96, 142),
	Divider = Color3.fromRGB(76, 46, 128),
	Row = Color3.fromRGB(28, 16, 52),
	RowEdge = Color3.fromRGB(68, 42, 118),
	Input = Color3.fromRGB(18, 10, 34),
	Banner = Color3.fromRGB(18, 9, 34),
	Veil = Color3.fromRGB(14, 6, 28),
	MutedEdge = Color3.fromRGB(74, 58, 106),
	MutedFill = Color3.fromRGB(28, 18, 48),
	Track = Color3.fromRGB(40, 24, 72),
	-- Wiping: a red edge and fill, and the tint laid over slots to wipe.
	Danger = Color3.fromRGB(232, 52, 72),
	DangerFill = Color3.fromRGB(92, 16, 40),
}

local Colors = MenuKit.Colors

MenuKit.TEXT = 12
MenuKit.SMALL = 10
MenuKit.TINY = 8
MenuKit.TITLE = 16
MenuKit.HEADER_H = 18

-- Text in the game's pixel font with a thin ink outline for readability.
function MenuKit.label(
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
	label.TextSize = size or MenuKit.TEXT
	local stroke = Instance.new("UIStroke")
	stroke.Color = Colors.Ink
	stroke.Thickness = 1
	stroke.Transparency = 0.25
	stroke.Parent = label
	return label
end

function MenuKit.divider(parent: Instance, x: number, y: number, w: number)
	PixelUi.frame(parent, `Divider{y}`, x, y, w, 1, Colors.Divider)
end

local function corners(frame: Frame, w: number, h: number, color: Color3)
	local arm, thick = 6, 2
	for _, c in { { 0, 0, 1, 1 }, { w, 0, -1, 1 }, { 0, h, 1, -1 }, { w, h, -1, -1 } } do
		local x, y, dx, dy = c[1], c[2], c[3], c[4]
		local hx = if dx > 0 then x else x - arm
		local vy = if dy > 0 then y else y - arm
		local hy = if dy > 0 then y else y - thick
		local vx = if dx > 0 then x else x - thick
		local across = PixelUi.frame(frame, "Corner", hx, hy, arm, thick, color)
		across.ZIndex = 3
		local down = PixelUi.frame(frame, "Corner", vx, vy, thick, arm, color)
		down.ZIndex = 3
	end
end

export type Panel = { frame: Frame, title: TextLabel? }

-- A panel. Children go straight into `frame`, in its own coordinates; the
-- header strip takes the top HEADER_H pixels when a title is given.
function MenuKit.panel(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	w: number,
	h: number,
	title: string?,
	border: Color3?,
	fill: Color3?
): Panel
	local outer = PixelUi.frame(parent, name, x, y, w, h, border or Colors.Border)
	local ink = Instance.new("UIStroke")
	ink.Color = Colors.Ink
	ink.Thickness = 1
	ink.LineJoinMode = Enum.LineJoinMode.Miter
	ink.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	ink.Parent = outer
	local inner = PixelUi.frame(outer, "Fill", 2, 2, w - 4, h - 4, fill or Colors.PanelDark)
	inner.BackgroundTransparency = 0.04
	inner.ZIndex = 0
	local titleLabel: TextLabel? = nil
	if title then
		PixelUi.frame(outer, "Header", 2, 2, w - 4, MenuKit.HEADER_H, Colors.Header)
		PixelUi.frame(outer, "HeaderLine", 2, 2 + MenuKit.HEADER_H, w - 4, 1, Colors.Gold)
		titleLabel = MenuKit.label(outer, "Title", 9, 2, w - 18, MenuKit.HEADER_H, title, MenuKit.SMALL, Colors.GoldHi)
	end
	corners(outer, w, h, Colors.Gold)
	return { frame = outer, title = titleLabel }
end

export type ButtonStyle = "Normal" | "Gold" | "Primary" | "Muted" | "Danger"

export type Button = {
	frame: Frame,
	button: TextButton,
	setText: (text: string) -> (),
	setStyle: (style: ButtonStyle) -> (),
	style: () -> ButtonStyle,
	-- The edge colour while hovered (dim yellow unless changed).
	setHoverEdge: (color: Color3) -> (),
}

local STYLES: { [ButtonStyle]: { border: Color3, fill: Color3, text: Color3 } } = {
	Normal = { border = Colors.Border, fill = Colors.PanelMid, text = Colors.Text },
	Gold = { border = Colors.Gold, fill = Colors.Header, text = Colors.GoldHi },
	Primary = { border = Colors.GoldHi, fill = Colors.Gold, text = Colors.Ink },
	Muted = { border = Colors.MutedEdge, fill = Colors.MutedFill, text = Colors.Disabled },
	Danger = { border = Colors.Danger, fill = Colors.DangerFill, text = Colors.Text },
}

-- A bordered button. `star` adds the gold star cursor on its left.
function MenuKit.button(
	parent: Instance,
	name: string,
	x: number,
	y: number,
	w: number,
	h: number,
	text: string,
	style: ButtonStyle?,
	size: number?,
	star: boolean?
): Button
	local outer = PixelUi.frame(parent, name, x, y, w, h, Colors.Border)
	local ink = Instance.new("UIStroke")
	ink.Color = Colors.Ink
	ink.Thickness = 1
	ink.LineJoinMode = Enum.LineJoinMode.Miter
	ink.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	ink.Parent = outer
	local fill = PixelUi.frame(outer, "Fill", 2, 2, w - 4, h - 4, Colors.PanelMid)
	local starLabel: TextLabel? = nil
	if star then
		starLabel = PixelUi.label(outer, "Star", 4, 0, 14, h, "★", Colors.GoldHi, Enum.TextXAlignment.Center)
		;(starLabel :: TextLabel).FontFace = Font.fromEnum(Enum.Font.SourceSansBold)
		;(starLabel :: TextLabel).TextSize = math.min(h, 16)
	end
	local press = PixelUi.button(outer, "Press", if star then 10 else 0, 0, if star then w - 10 else w, h, text)
	press.TextSize = size or MenuKit.SMALL
	press.TextTruncate = Enum.TextTruncate.None
	local current: ButtonStyle = style or "Normal"
	local hovered = false
	local hoverEdge = MenuMotion.CONFIG.hoverEdge
	local function setStyle(next: ButtonStyle)
		current = next
		local look = STYLES[next]
		-- Hovered: a dim yellow edge. A chosen (Gold) or main (Primary)
		-- button already has its brighter gold one.
		local lit = hovered and (next == "Normal" or next == "Muted")
		outer.BackgroundColor3 = if lit then hoverEdge else look.border
		fill.BackgroundColor3 = look.fill
		press.TextColor3 = look.text
		if starLabel then
			starLabel.TextColor3 = if next == "Primary" then Colors.Ink else Colors.GoldHi
		end
	end
	setStyle(current)
	press.MouseEnter:Connect(function()
		hovered = true
		setStyle(current)
	end)
	press.MouseLeave:Connect(function()
		hovered = false
		setStyle(current)
	end)
	return {
		frame = outer,
		button = press,
		setText = function(value: string)
			press.Text = value
		end,
		setStyle = setStyle,
		style = function()
			return current
		end,
		setHoverEdge = function(color: Color3)
			hoverEdge = color
			setStyle(current)
		end,
	}
end

-- The bar across the top of a menu screen: a pixel star, a title and a
-- subtitle. It plays its entrance as it is made: the bar slides in, then
-- the title comes out from behind the spinning star (MenuMotion.bannerIn).
function MenuKit.banner(parent: Instance, title: string, subtitle: string): Frame
	local bar = PixelUi.frame(parent, "Banner", -400, 0, 640 + 800, 34, Colors.Banner)
	bar.BackgroundTransparency = 0.04
	PixelUi.frame(bar, "Gold", 0, 34, 640 + 800, 2, Colors.Gold)
	PixelUi.frame(bar, "Ink", 0, 36, 640 + 800, 1, Colors.Ink)
	local starX, starY = 400 + 22, 17
	-- The text is clipped at the star's middle, so it slides out from behind it.
	local clip = PixelUi.frame(bar, "TextClip", starX, 0, 640 + 800 - starX, 34)
	clip.ClipsDescendants = true
	local titleLabel = MenuKit.label(clip, "Title", 38 - 22, 3, 400, 18, title, MenuKit.TITLE, Colors.GoldHi)
	local subtitleLabel = MenuKit.label(clip, "Subtitle", 38 - 22, 21, 560, 10, subtitle, MenuKit.TINY, Colors.Muted)
	local star = MenuMotion.pixelStar(bar, "Star", starX, starY, 2)
	star.ZIndex = 2
	MenuMotion.bannerIn({ bar = bar, star = star, textClip = clip, texts = { titleLabel, subtitleLabel } })
	return bar
end

export type Slider = { frame: Frame, set: (percent: number) -> () }

-- Ten clickable segments and a percent readout. `onPick` gets 10..100, or 0
-- when the first segment is picked while it is the only one lit.
function MenuKit.slider(parent: Instance, name: string, x: number, y: number, w: number, color: Color3, onPick: (percent: number) -> ()): Slider
	local holder = PixelUi.frame(parent, name, x, y, w + 44, 12)
	local segments = 10
	local segW = (w - (segments - 1) * 2) // segments
	local fills: { Frame } = {}
	local value = 0
	for i = 1, segments do
		local seg = PixelUi.frame(holder, `Seg{i}`, (i - 1) * (segW + 2), 0, segW, 11, Colors.Track)
		local ink = Instance.new("UIStroke")
		ink.Color = Colors.Ink
		ink.Thickness = 1
		ink.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		ink.Parent = seg
		fills[i] = seg
		local press = PixelUi.button(seg, "Press", 0, -3, segW + 2, 17, "")
		press.Activated:Connect(function()
			local picked = i * 10
			if picked == value and i == 1 then
				picked = 0
			end
			onPick(picked)
		end)
	end
	local readout = MenuKit.label(holder, "Value", w + 8, 0, 36, 11, "", MenuKit.SMALL, Colors.GoldHi)
	local function set(percent: number)
		value = percent
		local lit = math.round(percent / 10)
		for i, seg in fills do
			seg.BackgroundColor3 = if i <= lit then color else Colors.Track
		end
		readout.Text = `{percent}%`
	end
	return { frame = holder, set = set }
end

-- A dark veil over the title art, so menu screens read clearly.
-- It fades in as it is made, so opening a page darkens the screen first.
function MenuKit.veil(parent: Instance, transparency: number?): Frame
	local veil = PixelUi.frame(parent, "Veil", -400, -400, 640 + 800, 360 + 800, Colors.Veil)
	veil.BackgroundTransparency = transparency or 0.5
	MenuMotion.veilIn(veil)
	return veil
end

return MenuKit
