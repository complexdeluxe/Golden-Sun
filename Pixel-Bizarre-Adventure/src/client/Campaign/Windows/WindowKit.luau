--!strict
-- Pop-up windows for the campaign (Bag, Party, Part select, campaign map).
--
-- Windows draw on a 640 x 360 layer laid over the 320 x 180 campaign root
-- (a UIScale of 0.5), so text and borders get twice the resolution while a
-- 64 px tile is still exactly one 32 px icon at the root's whole-number
-- scale. A window covers 85% of the screen: 544 x 306 at (48, 27). The rest
-- shows the Hub (or the Part art) through a dark veil.
--
-- The look is the purple and gold MenuKit style. Buttons grow a little and
-- take a gold outline while hovered.

local TweenService = game:GetService("TweenService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local AssetManifest = require(ReplicatedStorage.Shared.Contracts.AssetManifest)
local PixelUi = require(script.Parent.Parent.Parent.Battle.PixelUi)
local MenuKit = require(script.Parent.Parent.Parent.Title.MenuKit)
local FighterSprite = require(script.Parent.Parent.Parent.Battle.FighterSprite)
local CampaignUi = require(script.Parent.Parent.CampaignUi)
local AppearanceTypes = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)

local Colors = MenuKit.Colors

local WindowKit = {}

WindowKit.Colors = Colors
WindowKit.W = 640
WindowKit.H = 360
WindowKit.WINDOW_X = 48
WindowKit.WINDOW_Y = 27
WindowKit.WINDOW_W = 544
WindowKit.WINDOW_H = 306
-- The window's body, below the header strip, in window coordinates.
WindowKit.BODY_Y = 24

WindowKit.Rarity = {
	Common = Color3.fromRGB(170, 170, 186),
	Uncommon = Color3.fromRGB(88, 214, 120),
	Rare = Color3.fromRGB(72, 160, 255),
	Epic = Color3.fromRGB(196, 96, 255),
	Legendary = Color3.fromRGB(255, 196, 64),
}

local HOVER_SCALE = 1.06
local HOVER_TWEEN = TweenInfo.new(0.09, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)

-- The shared 640 x 360 layer on the campaign root, made on first use.
function WindowKit.layer(root: Instance): Frame
	local existing = root:FindFirstChild("Windows")
	if existing and existing:IsA("Frame") then
		return existing
	end
	local layer = PixelUi.frame(root, "Windows", 0, 0, WindowKit.W, WindowKit.H)
	layer.ZIndex = 20
	local scale = Instance.new("UIScale")
	scale.Scale = 0.5
	scale.Parent = layer
	return layer
end

function WindowKit.label(
	parent: Instance, name: string, x: number, y: number, w: number, h: number, text: string,
	size: number?, color: Color3?, align: Enum.TextXAlignment?
): TextLabel
	return MenuKit.label(parent, name, x, y, w, h, text, size, color, align)
end

-- Wrapping text, top aligned.
function WindowKit.paragraph(
	parent: Instance, name: string, x: number, y: number, w: number, h: number, text: string, size: number?, color: Color3?
): TextLabel
	local label = MenuKit.label(parent, name, x, y, w, h, text, size or MenuKit.TINY, color or Colors.Muted)
	label.TextWrapped = true
	label.TextTruncate = Enum.TextTruncate.None
	label.TextYAlignment = Enum.TextYAlignment.Top
	return label
end

function WindowKit.frame(parent: Instance, name: string, x: number, y: number, w: number, h: number, color: Color3?): Frame
	return PixelUi.frame(parent, name, x, y, w, h, color)
end

-- A 1 px ink outline round a filled box.
function WindowKit.inset(parent: Instance, name: string, x: number, y: number, w: number, h: number, fill: Color3?, edge: Color3?): Frame
	local frame = PixelUi.frame(parent, name, x, y, w, h, fill or Colors.Row)
	local stroke = Instance.new("UIStroke")
	stroke.Color = edge or Colors.RowEdge
	stroke.Thickness = 1
	stroke.LineJoinMode = Enum.LineJoinMode.Miter
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = frame
	return frame
end

function WindowKit.image(parent: Instance, name: string, x: number, y: number, w: number, h: number, assetId: string?): ImageLabel
	return PixelUi.image(parent, name, x, y, w, h, assetId or "")
end

function WindowKit.asset(key: string?): string?
	if not key then
		return nil
	end
	local id = (AssetManifest :: any)[key]
	if type(id) ~= "string" or id == PixelUi.UNSET_ASSET then
		return nil
	end
	return id
end

export type Button = {
	frame: Frame,
	button: TextButton,
	setText: (text: string) -> (),
	setStyle: (style: MenuKit.ButtonStyle) -> (),
	setEnabled: (enabled: boolean) -> (),
}

-- A MenuKit button that grows and takes a gold outline while hovered.
-- Muted buttons don't react.
function WindowKit.button(
	parent: Instance, name: string, x: number, y: number, w: number, h: number, text: string,
	style: MenuKit.ButtonStyle?, size: number?
): Button
	local holder = PixelUi.frame(parent, name, x + w / 2, y + h / 2, w, h)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	local inner = MenuKit.button(holder, "Button", 0, 0, w, h, text, style, size)
	local scale = Instance.new("UIScale")
	scale.Parent = holder
	local base: MenuKit.ButtonStyle = style or "Normal"
	local hovered = false
	local function paint()
		local current: MenuKit.ButtonStyle = base
		if hovered and current == "Normal" then
			inner.setStyle("Normal")
			inner.frame.BackgroundColor3 = Colors.Gold
		else
			inner.setStyle(current)
		end
		local grow = hovered and current ~= "Muted"
		TweenService:Create(scale, HOVER_TWEEN, { Scale = if grow then HOVER_SCALE else 1 }):Play()
	end
	inner.button.MouseEnter:Connect(function()
		hovered = true
		paint()
	end)
	inner.button.MouseLeave:Connect(function()
		hovered = false
		paint()
	end)
	return {
		frame = holder,
		button = inner.button,
		setText = inner.setText,
		setStyle = function(next: MenuKit.ButtonStyle)
			if next ~= base then
				base = next
				paint()
			end
		end,
		setEnabled = function(enabled: boolean)
			local next: MenuKit.ButtonStyle = if enabled then "Normal" else "Muted"
			if next ~= base then
				base = next
				paint()
			end
		end,
	}
end

export type Tabs = { set: (selected: string) -> (), buttons: { [string]: Button } }

-- A row of tab buttons. The chosen tab is gold.
function WindowKit.tabs(parent: Instance, x: number, y: number, w: number, h: number, names: { string }, onPick: (name: string) -> ()): Tabs
	local gap = 4
	local each = (w - gap * (#names - 1)) // #names
	local buttons: { [string]: Button } = {}
	for i, name in names do
		local button = WindowKit.button(parent, `Tab{name}`, x + (i - 1) * (each + gap), y, each, h, string.upper(name), "Normal", MenuKit.SMALL)
		buttons[name] = button
		button.button.Activated:Connect(function()
			onPick(name)
		end)
	end
	return {
		buttons = buttons,
		set = function(selected: string)
			for name, button in buttons do
				button.setStyle(if name == selected then "Gold" else "Normal")
			end
		end,
	}
end

export type Window = {
	veil: Frame,
	panel: Frame,
	body: Frame,
	title: TextLabel,
	close: Button,
	setBackdrop: (assetId: string?) -> (),
	destroy: (instant: boolean?) -> (),
}

-- An 85% window with a header and a close button. `onClose` runs when the
-- close button or the veil outside the window is pressed.
function WindowKit.window(layer: Frame, name: string, title: string, onClose: () -> ()): Window
	local veil = PixelUi.frame(layer, name, 0, 0, WindowKit.W, WindowKit.H, Colors.Veil)
	veil.BackgroundTransparency = 1
	veil.Active = true
	TweenService:Create(veil, TweenInfo.new(0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 0.68 }):Play()
	local outside = PixelUi.button(veil, "Outside", 0, 0, WindowKit.W, WindowKit.H, "")
	outside.Activated:Connect(onClose)

	local holder = PixelUi.frame(veil, "Holder", WindowKit.WINDOW_X + WindowKit.WINDOW_W / 2, WindowKit.WINDOW_Y + WindowKit.WINDOW_H / 2,
		WindowKit.WINDOW_W, WindowKit.WINDOW_H)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Active = true
	local pop = Instance.new("UIScale")
	pop.Scale = 0.62
	pop.Parent = holder
	TweenService:Create(pop, TweenInfo.new(0.36, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()

	local panel = MenuKit.panel(holder, "Panel", 0, 0, WindowKit.WINDOW_W, WindowKit.WINDOW_H, title)
	-- Keep purple interior solid opaque; render station backdrop ON TOP at high transparency (subtle pixel watermark).
	local panelFill = panel.frame:FindFirstChild("Fill")
	if panelFill and panelFill:IsA("Frame") then
		panelFill.BackgroundTransparency = 0
	end
	local stationBg = Instance.new("ImageLabel")
	stationBg.Name = "StationBackdrop"
	stationBg.BackgroundTransparency = 1
	stationBg.BorderSizePixel = 0
	stationBg.Position = UDim2.fromOffset(2, WindowKit.BODY_Y)
	stationBg.Size = UDim2.fromOffset(WindowKit.WINDOW_W - 4, WindowKit.WINDOW_H - WindowKit.BODY_Y - 2)
	stationBg.ScaleType = Enum.ScaleType.Crop
	stationBg.ResampleMode = Enum.ResamplerMode.Pixelated
	stationBg.ImageColor3 = Color3.fromRGB(160, 138, 204)
	stationBg.ImageTransparency = 0.84
	stationBg.ZIndex = 1
	stationBg.Visible = false
	stationBg.Parent = panel.frame
	local stationTint = PixelUi.frame(panel.frame, "StationTint", 2, WindowKit.BODY_Y, WindowKit.WINDOW_W - 4, WindowKit.WINDOW_H - WindowKit.BODY_Y - 2, Colors.PanelDark)
	stationTint.BackgroundTransparency = 1
	stationTint.ZIndex = 1
	stationTint.Visible = false
	-- Clicks inside the window must not reach the veil behind it.
	local swallow = PixelUi.button(panel.frame, "Swallow", 0, 0, WindowKit.WINDOW_W, WindowKit.WINDOW_H, "")
	swallow.ZIndex = 0
	local titleLabel = assert(panel.title)
	titleLabel.TextSize = MenuKit.TEXT
	local body = PixelUi.frame(panel.frame, "Body", 0, WindowKit.BODY_Y, WindowKit.WINDOW_W, WindowKit.WINDOW_H - WindowKit.BODY_Y)
	body.ZIndex = 2
	local close = WindowKit.button(panel.frame, "Close", WindowKit.WINDOW_W - 26, 3, 22, 16, "X", "Normal", MenuKit.SMALL)
	close.frame.ZIndex = 4
	close.button.Activated:Connect(onClose)
	local closing = false
	return {
		veil = veil,
		panel = panel.frame,
		body = body,
		title = titleLabel,
		close = close,
		setBackdrop = function(assetId: string?)
			local has = assetId ~= nil and assetId ~= ""
			stationBg.Image = assetId or ""
			stationBg.Visible = has
			stationTint.Visible = false
			-- Keep purple interior fully opaque; station art sits subtly on top at high transparency.
			if panelFill and panelFill:IsA("Frame") then
				panelFill.BackgroundTransparency = 0
			end
		end,
		destroy = function(instant: boolean?)
			if closing or not veil.Parent then return end
			closing = true
			outside.Active = false
			if instant then
				veil:Destroy()
				return
			end
			local shrink = TweenService:Create(pop, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Scale = 0.84 })
			local fade = TweenService:Create(veil, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { BackgroundTransparency = 1 })
			shrink:Play()
			fade:Play()
			shrink.Completed:Once(function()
				if veil.Parent then veil:Destroy() end
			end)
		end,
	}
end

export type Tile = {
	frame: Frame,
	button: TextButton,
	set: (iconKey: string?, label: string?, badge: string?, rarity: string?) -> (),
	setSelected: (selected: boolean) -> (),
}

-- An item tile: a 2 px rarity border round a dark well with the icon. `size`
-- is the outer size; a 68 px tile holds a 64 px (one 32 px icon) image.
function WindowKit.tile(parent: Instance, name: string, x: number, y: number, size: number, emptyText: string): Tile
	local frame = PixelUi.frame(parent, name, x, y, size, size, Colors.RowEdge)
	local ink = Instance.new("UIStroke")
	ink.Color = Colors.Ink
	ink.Thickness = 1
	ink.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	ink.Parent = frame
	local well = PixelUi.frame(frame, "Well", 2, 2, size - 4, size - 4, Colors.Input)
	local image = PixelUi.image(well, "Icon", 0, 0, size - 4, size - 4, "")
	image.Visible = false
	local code = MenuKit.label(well, "Code", 0, 0, size - 4, size - 4, emptyText, MenuKit.TINY, Colors.Disabled, Enum.TextXAlignment.Center)
	code.TextWrapped = true
	local badge = MenuKit.label(well, "Badge", 2, size - 18, size - 8, 12, "", MenuKit.TINY, Colors.Text, Enum.TextXAlignment.Right)
	badge.ZIndex = 2
	local press = PixelUi.button(frame, "Press", 0, 0, size, size, "")
	press.ZIndex = 3
	local rarityColor: Color3 = Colors.RowEdge
	local selected = false
	local function paint()
		frame.BackgroundColor3 = if selected then Colors.GoldHi else rarityColor
		ink.Color = if selected then Colors.Gold else Colors.Ink
		ink.Thickness = if selected then 2 else 1
	end
	press.MouseEnter:Connect(function()
		if not selected then
			frame.BackgroundColor3 = Colors.Gold
		end
	end)
	press.MouseLeave:Connect(paint)
	return {
		frame = frame,
		button = press,
		set = function(iconKey: string?, label: string?, badgeText: string?, rarity: string?)
			rarityColor = if rarity and (WindowKit.Rarity :: any)[rarity] then (WindowKit.Rarity :: any)[rarity] else Colors.RowEdge
			local id = WindowKit.asset(iconKey)
			if label == nil then
				image.Visible = false
				code.Visible = true
				code.Text = emptyText
				code.TextColor3 = Colors.Disabled
				well.BackgroundColor3 = Colors.Input
			elseif id then
				image.Image = id
				image.Visible = true
				code.Visible = false
				well.BackgroundColor3 = Colors.Row
			else
				image.Visible = false
				code.Visible = true
				code.Text = string.upper(label)
				code.TextColor3 = Colors.Text
				well.BackgroundColor3 = Colors.Row
			end
			badge.Text = badgeText or ""
			paint()
		end,
		setSelected = function(value: boolean)
			selected = value
			paint()
		end,
	}
end

-- A vertical scroll list. Put rows in `canvas`, then call `setHeight`.
function WindowKit.scroller(parent: Instance, name: string, x: number, y: number, w: number, h: number): (ScrollingFrame, (height: number) -> ())
	local scroll = Instance.new("ScrollingFrame")
	scroll.Name = name
	scroll.Position = UDim2.fromOffset(x, y)
	scroll.Size = UDim2.fromOffset(w, h)
	scroll.BackgroundTransparency = 1
	scroll.BorderSizePixel = 0
	scroll.ScrollBarThickness = 6
	scroll.ScrollBarImageColor3 = Colors.Border
	scroll.ScrollingDirection = Enum.ScrollingDirection.Y
	scroll.CanvasSize = UDim2.fromOffset(w, h)
	scroll.Parent = parent
	return scroll, function(height: number)
		scroll.CanvasSize = UDim2.fromOffset(w - 8, math.max(h, height))
	end
end

-- A labelled progress bar, for stats.
function WindowKit.bar(parent: Instance, name: string, x: number, y: number, w: number, h: number, color: Color3): (fraction: number) -> ()
	local track = PixelUi.frame(parent, name, x, y, w, h, Colors.Track)
	local stroke = Instance.new("UIStroke")
	stroke.Color = Colors.Ink
	stroke.Thickness = 1
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = track
	local fill = PixelUi.frame(track, "Fill", 0, 0, 0, h, color)
	return function(fraction: number)
		fill.Size = UDim2.fromOffset(math.clamp(math.round(w * fraction), 0, w), h)
	end
end

export type Portrait = {
	frame: Frame,
	-- A 320 x 180 stage image; the frame shows a 1:1 crop of its lower middle.
	setStage: (assetId: string?) -> (),
	setScrolling: (enabled: boolean) -> (),
	setPlayer: (appearance: AppearanceTypes.Appearance?, sprites: AppearanceTypes.AppearanceSprites?) -> (),
	setSprite: (spriteKey: string?) -> (),
}

-- A framed picture of a fighter standing in front of a stage. Sprites are
-- drawn at the root's own pixel size (2 layer pixels per art pixel), feet on
-- the frame's floor line, cropped by the frame.
function WindowKit.portrait(parent: Instance, name: string, x: number, y: number, w: number, h: number, floor: number?): Portrait
	local frame = PixelUi.frame(parent, name, x, y, w, h, Colors.Input)
	frame.ClipsDescendants = true
	local stroke = Instance.new("UIStroke")
	stroke.Color = Colors.Ink
	stroke.Thickness = 2
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = frame
	-- Three alternating (normal -> mirrored -> normal) stage strips for a 100% seamless infinite scroll
	-- with zero visible vertical edge seams, slightly dimmed so the fighter pops cleanly.
	local tileW = math.max(w, math.round(h * (320 / 180)))
	local cycleW = tileW * 2
	local stageA = PixelUi.image(frame, "StageA", 0, 0, tileW, h, "")
	stageA.Visible = false
	stageA.ScaleType = Enum.ScaleType.Stretch
	stageA.ImageColor3 = Color3.fromRGB(178, 172, 196)
	local stageB = PixelUi.image(frame, "StageB", tileW, 0, tileW, h, "")
	stageB.Visible = false
	stageB.ScaleType = Enum.ScaleType.Stretch
	stageB.ImageColor3 = Color3.fromRGB(178, 172, 196)
	local stageC = PixelUi.image(frame, "StageC", tileW * 2, 0, tileW, h, "")
	stageC.Visible = false
	stageC.ScaleType = Enum.ScaleType.Stretch
	stageC.ImageColor3 = Color3.fromRGB(178, 172, 196)
	local scrolling = false
	local scrollConn: RBXScriptConnection? = nil
	local scrollX = 0
	local function stopScroll()
		if scrollConn then
			scrollConn:Disconnect()
			scrollConn = nil
		end
	end
	local function applyStaticLayout()
		stageA.Size = UDim2.fromOffset(w, h)
		stageA.Position = UDim2.fromOffset(0, 0)
		stageA.ImageRectSize = Vector2.new(w // 2, h // 2)
		stageA.ImageRectOffset = Vector2.new(160 - w // 4, math.max(0, 180 - h // 2 - 8))
		stageB.Visible = false
		stageC.Visible = false
	end
	local function applyScrollLayout()
		stageA.Size = UDim2.fromOffset(tileW, h)
		stageA.ImageRectSize = Vector2.new(320, 180)
		stageA.ImageRectOffset = Vector2.new(0, 0)
		-- Horizontally mirrored copy so its left edge matches StageA's right edge seamlessly.
		stageB.Size = UDim2.fromOffset(tileW, h)
		stageB.ImageRectSize = Vector2.new(-320, 180)
		stageB.ImageRectOffset = Vector2.new(320, 0)
		stageC.Size = UDim2.fromOffset(tileW, h)
		stageC.ImageRectSize = Vector2.new(320, 180)
		stageC.ImageRectOffset = Vector2.new(0, 0)
		local ox = math.floor(-scrollX)
		stageA.Position = UDim2.fromOffset(ox, 0)
		stageB.Position = UDim2.fromOffset(ox + tileW, 0)
		stageC.Position = UDim2.fromOffset(ox + tileW * 2, 0)
	end
	applyStaticLayout()
	frame.Destroying:Connect(stopScroll)
	local shade = PixelUi.frame(frame, "Shade", 0, h - 34, w, 34, Colors.Ink)
	shade.BackgroundTransparency = 0.65
	-- 96 x 96 art canvas at 2x, feet (row 88) on the floor line.
	local floorY = floor or (h - 10)
	local holder = PixelUi.frame(frame, "Fighter", (w - 192) // 2, floorY - 176, 96, 96)
	holder.ZIndex = 2
	local scale = Instance.new("UIScale")
	scale.Scale = 2
	scale.Parent = holder
	local art = PixelUi.frame(holder, "Art", 0, 0, 96, 96)
	local playerPreview: CampaignUi.Preview? = nil
	local function clear()
		playerPreview = nil
		art:ClearAllChildren()
	end
	return {
		frame = frame,
		setStage = function(assetId: string?)
			local id = assetId or ""
			stageA.Image = id
			stageB.Image = id
			stageC.Image = id
			local has = assetId ~= nil and id ~= ""
			stageA.Visible = has
			stageB.Visible = has and scrolling
			stageC.Visible = has and scrolling
		end,
		setScrolling = function(enabled: boolean)
			if scrolling == enabled then return end
			scrolling = enabled
			stopScroll()
			if enabled then
				applyScrollLayout()
				stageB.Visible = stageA.Visible
				stageC.Visible = stageA.Visible
				scrollConn = game:GetService("RunService").RenderStepped:Connect(function(dt: number)
					scrollX = (scrollX + dt * 16) % cycleW
					local ox = math.floor(-scrollX)
					stageA.Position = UDim2.fromOffset(ox, 0)
					stageB.Position = UDim2.fromOffset(ox + tileW, 0)
					stageC.Position = UDim2.fromOffset(ox + tileW * 2, 0)
				end)
			else
				scrollX = 0
				applyStaticLayout()
			end
		end,
		setPlayer = function(appearance: AppearanceTypes.Appearance?, sprites: AppearanceTypes.AppearanceSprites?)
			local preview = playerPreview
			if not preview then
				clear()
				preview = CampaignUi.preview(art, "Player", 0, 0)
				playerPreview = preview
			end
			preview.set(appearance, nil, sprites)
		end,
		setSprite = function(spriteKey: string?)
			clear()
			FighterSprite.create(art, spriteKey :: any, false)
		end,
	}
end

return WindowKit
