--!strict
-- The title screen, Character Select and Character Creator, shown when the
-- client starts and before the campaign loads.
--
-- Layers, back to front, on 640 x 360 canvases. The art canvas covers the
-- whole screen (cropping a little on screens that aren't 16:9); the logo,
-- menu and pages sit on a second canvas fitted inside the safe area.
--   1. background   bg_gradient.png, full screen
--   2. dots         dot_tile.png 96 x 96, always scrolling upward
--   3. characters   characters.png lineup, full screen
--   4. PIXEL'S      top half of the logo, shown at once
--   5. BIZARRE ADVENTURE, its purple trails and the star: held off screen,
--      then flies in from the right a little low, overshoots upward and
--      settles into place (CONFIG.intro). Once it lands only the star moves,
--      rocking slowly side to side (CONFIG.rock). It rests a little higher
--      than in the art, closer under PIXEL'S (CONFIG.logo.bizarreLift).
--   6. menu         CHARACTER SELECT / SERVER SELECT / SETTINGS image buttons,
--                   growing while hovered
--   7. version text (bottom right, empty until there is one to show)
-- The logo is the full mockup scaled by CONFIG.menuScale (0.75); the menu
-- buttons are CONFIG.buttonScale.
--
-- CHARACTER SELECT opens the save slots (SlotSelect); an empty slot opens the
-- Creator (CharacterCreator). SERVER SELECT opens ServerSelect and SETTINGS
-- opens SettingsScreen. Each page darkens the screen and slides in (see
-- MenuMotion). The dot scroll follows the player's Title BG Scroll setting;
-- Star Spin turns the star's rocking into a full spin. TitleScreen.show(playerGui) yields until a
-- character is picked or created, fades out, removes everything it made and
-- returns that slot.
--
-- Image ids: each layer takes CONFIG.images[layer] when set, otherwise the
-- AssetManifest key named in IMAGE_KEYS, otherwise a local fallback.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local AssetManifest = require(ReplicatedStorage.Shared.Contracts.AssetManifest)
local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local TitleUi = require(script.Parent.TitleUi)
local MenuKit = require(script.Parent.MenuKit)
local SlotStore = require(script.Parent.SlotStore)
local SlotSelect = require(script.Parent.SlotSelect)
local CharacterCreator = require(script.Parent.CharacterCreator)
local ServerSelect = require(script.Parent.ServerSelect)
local SettingsScreen = require(script.Parent.SettingsScreen)
local ClientSettings = require(script.Parent.Parent.Settings.ClientSettings)
local MenuMotion = require(script.Parent.MenuMotion)

local TitleScreen = {}

export type Layer =
	"background"
	| "dots"
	| "characters"
	| "logoPixels"
	| "logoBizarre"
	| "star"
	| "btnCharacterSelect"
	| "btnCharacterSelectHighlighted"
	| "btnServerSelect"
	| "btnServerSelectHighlighted"
	| "btnSettings"
	| "btnSettingsHighlighted"
	| "btnBlank"
	| "btnBlankHighlighted"

export type MenuId = "CharacterSelect" | "ServerSelect" | "Settings"

local UNSET = PixelUi.UNSET_ASSET

TitleScreen.CONFIG = {
	-- Image ids (not Decal ids), owned by the PBA group 245426840. Set one to
	-- UNSET to fall back to the AssetManifest key or the local fallback.
	images = {
		background = "rbxassetid://79611232855164", -- bg_gradient.png 640 x 360
		-- dot_tile_v2.png 96 x 96: the star cut in half at the tile's left edge
		-- now wraps round to the right edge, so the tiling has no half stars.
		dots = "rbxassetid://71056378606108",
		characters = "rbxassetid://88367291269890", -- characters.png 640 x 360
		logoPixels = "rbxassetid://102395087720303", -- logo_pixels.png 220 x 96 (PIXEL'S only)
		logoBizarre = "rbxassetid://126643532593785", -- logo_bizarre.png 220 x 96 (trails + BIZARRE ADVENTURE)
		star = "rbxassetid://132142430030795", -- star.png 72 x 72
		btnCharacterSelect = "rbxassetid://133764721469393", -- 260 x 30
		btnCharacterSelectHighlighted = "rbxassetid://125076533658961",
		btnServerSelect = "rbxassetid://120518521846718",
		btnServerSelectHighlighted = "rbxassetid://74189445584166",
		btnSettings = "rbxassetid://104571258128734",
		btnSettingsHighlighted = "rbxassetid://88386789488161",
		btnBlank = "rbxassetid://134014718230642",
		btnBlankHighlighted = "rbxassetid://81172960681348",
	} :: { [Layer]: string },

	-- The logo at 75% of the full-screen mockup; the menu buttons 25% bigger
	-- than that.
	menuScale = 0.75,
	buttonScale = 0.9375,

	dots = {
		-- Canvas pixels per second. Positive scrolls upward.
		speed = 12,
		tileSize = 96,
		transparency = 0,
	},

	logo = {
		-- Mockup logo scale (2x art pixels) times menuScale.
		scale = 1.5,
		centerX = 320,
		top = 40,
		-- BIZARRE ADVENTURE (with its trails and the star) sits this many
		-- canvas pixels higher than in the art, tucked closer under PIXEL'S.
		bizarreLift = 5,
	},

	-- BIZARRE ADVENTURE, the trails and the star stay off screen to the right
	-- for delaySeconds, then fly in over flySeconds to their exact x. Up and
	-- down they follow one smooth curve over flySeconds + settleSeconds:
	-- starting `lowY` canvas pixels too low, rising to `overshootY` too high
	-- and easing down into place without stopping at the top. In place 3 s
	-- after the title shows.
	intro = {
		delaySeconds = 0.2,
		flySeconds = 1,
		settleSeconds = 0.5,
		fromOffsetX = 560,
		lowY = 25,
		overshootY = -10,
	},

	-- Once landed, the star rocks between +degrees and -degrees; one swing
	-- from one side to the other takes swingSeconds. At 1.2x its old size
	-- the star keeps the trails' ends covered up to about 7 degrees.
	rock = {
		degrees = 7,
		swingSeconds = 5,
	},

	star = {
		visible = true,
		-- The player's Star Spin setting: a full spin instead of the rock.
		spin = false,
		degreesPerSecond = 90,
		-- 0 spins smoothly; 15 turns it in 15 degree steps.
		stepDegrees = 0,
		-- Centre on the trails' left end, in logo art pixels.
		logoAnchorX = 30,
		logoAnchorY = 56,
		-- Drawn this much bigger than the art so the trails' ends stay hidden
		-- under it while it rocks.
		scale = 1.2,
	},

	menu = {
		top = 188,
		-- Clear visible gap between Character Select, Server Select, and Settings + shadows.
		spacing = 54,
	},

	-- Bottom-right text such as the update number. Empty shows nothing.
	versionText = "",

	fadeSeconds = 0.35,
}

-- AssetManifest keys checked when CONFIG.images leaves a layer unset.
local IMAGE_KEYS: { [Layer]: string } = {
	background = "TitleBackground",
	dots = "TitleDotTile",
	characters = "TitleCharacters",
	logoPixels = "TitleLogoPixels",
	logoBizarre = "TitleLogoBizarre",
	star = "TitleStar",
	btnCharacterSelect = "TitleBtnCharacterSelect",
	btnCharacterSelectHighlighted = "TitleBtnCharacterSelectHighlighted",
	btnServerSelect = "TitleBtnServerSelect",
	btnServerSelectHighlighted = "TitleBtnServerSelectHighlighted",
	btnSettings = "TitleBtnSettings",
	btnSettingsHighlighted = "TitleBtnSettingsHighlighted",
	btnBlank = "TitleBtnBlank",
	btnBlankHighlighted = "TitleBtnBlankHighlighted",
}

local MENU: { { id: MenuId, label: string, normal: Layer, highlighted: Layer } } = {
	{ id = "CharacterSelect", label = "CHARACTER SELECT", normal = "btnCharacterSelect", highlighted = "btnCharacterSelectHighlighted" },
	{ id = "ServerSelect", label = "SERVER SELECT", normal = "btnServerSelect", highlighted = "btnServerSelectHighlighted" },
	{ id = "Settings", label = "SETTINGS", normal = "btnSettings", highlighted = "btnSettingsHighlighted" },
}

local CANVAS_WIDTH = PixelUi.HUD_WIDTH
local CANVAS_HEIGHT = PixelUi.HUD_HEIGHT
local LOGO_WIDTH, LOGO_HEIGHT = 220, 96
local STAR_SIZE = 72
local BUTTON_WIDTH, BUTTON_HEIGHT = 260, 30
local TOAST_SECONDS = 3
-- Menu keys are ignored this long after the opening stops covering the title.
local HOLD_GRACE = 0.3
-- How far past the safe area the closing fade reaches, in screen pixels.
local FADE_BLEED = 400

local GRADIENT_EDGE = Color3.fromRGB(22, 6, 51)
local GRADIENT_MIDDLE = Color3.fromRGB(45, 13, 94)
local GOLD = Color3.fromHex("#f6c94a")

local CONFIRM_KEYS: { [Enum.KeyCode]: boolean } = {
	[Enum.KeyCode.Return] = true,
	[Enum.KeyCode.KeypadEnter] = true,
	[Enum.KeyCode.Space] = true,
	[Enum.KeyCode.ButtonA] = true,
	[Enum.KeyCode.ButtonStart] = true,
}
local UP_KEYS: { [Enum.KeyCode]: boolean } = { [Enum.KeyCode.Up] = true, [Enum.KeyCode.W] = true, [Enum.KeyCode.DPadUp] = true }
local DOWN_KEYS: { [Enum.KeyCode]: boolean } = { [Enum.KeyCode.Down] = true, [Enum.KeyCode.S] = true, [Enum.KeyCode.DPadDown] = true }

-- The image id for a layer, or nil when nothing is uploaded yet.
function TitleScreen.imageFor(layer: Layer): string?
	local configured = TitleScreen.CONFIG.images[layer]
	if configured and configured ~= "" and configured ~= UNSET then
		return configured
	end
	local fromManifest = (AssetManifest :: any)[IMAGE_KEYS[layer]]
	if type(fromManifest) == "string" and fromManifest ~= "" and fromManifest ~= UNSET then
		return fromManifest
	end
	return nil
end

-- Every image the title uses, for preloading before it is shown.
function TitleScreen.assetIds(): { string }
	local ids: { string } = {}
	for layer in IMAGE_KEYS do
		local id = TitleScreen.imageFor(layer)
		if id then
			table.insert(ids, id)
		end
	end
	return ids
end

-- Seconds from the title showing until the logo has landed and settled.
function TitleScreen.landedAt(): number
	local intro = TitleScreen.CONFIG.intro
	return intro.delaySeconds + intro.flySeconds + intro.settleSeconds
end

-- Star rotation `elapsed` seconds after the title showed: still until the
-- logo lands, then a slow rock (CONFIG.rock), or a full spin when `spin`
-- (the player's Star Spin setting, default CONFIG.star.spin) is on.
function TitleScreen.starRotation(elapsed: number, spin: boolean?): number
	local star = TitleScreen.CONFIG.star
	local spinning = if spin == nil then star.spin else spin
	local since = elapsed - TitleScreen.landedAt()
	if since <= 0 then
		return 0
	end
	if not spinning then
		local rock = TitleScreen.CONFIG.rock
		return rock.degrees * math.sin(math.pi * since / rock.swingSeconds)
	end
	local angle = (since * star.degreesPerSecond) % 360
	if star.stepDegrees > 0 then
		angle = math.floor(angle / star.stepDegrees) * star.stepDegrees
	end
	return angle
end

-- Upward dot offset after `elapsed` seconds: whole canvas pixels in
-- (-tileSize, 0], so the tiled strip loops without a seam.
function TitleScreen.dotOffset(elapsed: number): number
	local dots = TitleScreen.CONFIG.dots
	local travel = math.floor(elapsed * dots.speed) % dots.tileSize
	return -travel
end

-- The rise-and-settle curve: y(u) = (1 - u)^2 * (lowY + bend * u) for u in
-- 0..1 starts at lowY and lands at 0 with no speed. `bend` is picked so its
-- highest point is exactly overshootY; it passes through that point instead
-- of stopping on it.
local function curvePeak(low: number, bend: number): number
	local peak = math.huge
	for i = 0, 200 do
		local u = i / 200
		peak = math.min(peak, (1 - u) ^ 2 * (low + bend * u))
	end
	return peak
end

local function bendFor(low: number, overshoot: number): number
	-- The peak only gets higher as bend goes more negative: bisect.
	local lo, hi = -2000, 0
	for _ = 1, 40 do
		local mid = (lo + hi) / 2
		if curvePeak(low, mid) < overshoot then
			lo = mid
		else
			hi = mid
		end
	end
	return (lo + hi) / 2
end

local cachedBend: { low: number, overshoot: number, bend: number }? = nil

-- Where BIZARRE ADVENTURE sits relative to its resting place after `elapsed`
-- seconds on the title: hidden (nil) before the delay; flying in from the
-- right along the rise-and-settle curve; then in place, where it stays.
-- Canvas pixels with fractions: the caller places it by Scale so the
-- fractions survive and the flight glides instead of stepping.
function TitleScreen.logoOffset(elapsed: number): (number?, number)
	local intro = TitleScreen.CONFIG.intro
	if elapsed < intro.delaySeconds then
		return nil, 0
	end
	local flying = elapsed - intro.delaySeconds
	local total = intro.flySeconds + intro.settleSeconds
	if flying >= total then
		return 0, 0
	end
	local cached = cachedBend
	local bend: number
	if cached and cached.low == intro.lowY and cached.overshoot == intro.overshootY then
		bend = cached.bend
	else
		bend = bendFor(intro.lowY, intro.overshootY)
		cachedBend = { low = intro.lowY, overshoot = intro.overshootY, bend = bend }
	end
	local x = 0
	if flying < intro.flySeconds then
		local eased = TweenService:GetValue(flying / intro.flySeconds, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
		x = intro.fromOffsetX * (1 - eased)
	end
	local u = flying / total
	return x, (1 - u) ^ 2 * (intro.lowY + bend * u)
end

local function buildBackground(canvas: Frame)
	local id = TitleScreen.imageFor("background")
	if id then
		PixelUi.image(canvas, "Background", 0, 0, CANVAS_WIDTH, CANVAS_HEIGHT, id).ZIndex = 1
		return
	end
	local fill = PixelUi.frame(canvas, "Background", 0, 0, CANVAS_WIDTH, CANVAS_HEIGHT, Color3.new(1, 1, 1))
	fill.ZIndex = 1
	local gradient = Instance.new("UIGradient")
	gradient.Rotation = 90
	gradient.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, GRADIENT_EDGE),
		ColorSequenceKeypoint.new(0.5, GRADIENT_MIDDLE),
		ColorSequenceKeypoint.new(1, GRADIENT_EDGE),
	})
	gradient.Parent = fill
end

-- A tiled strip one tile taller than the canvas, moved up by up to one tile
-- and wrapped: an endless upward scroll.
local function buildDots(canvas: Frame): ImageLabel?
	local id = TitleScreen.imageFor("dots")
	if not id then
		return nil
	end
	local dots = TitleScreen.CONFIG.dots
	local strip = PixelUi.image(canvas, "Dots", 0, 0, CANVAS_WIDTH, CANVAS_HEIGHT + dots.tileSize, id)
	strip.ScaleType = Enum.ScaleType.Tile
	strip.TileSize = UDim2.fromOffset(dots.tileSize, dots.tileSize)
	strip.ImageTransparency = dots.transparency
	strip.ZIndex = 2
	return strip
end

local function outlined(parent: Instance, name: string, x: number, y: number, w: number, h: number, text: string, size: number, color: Color3): TextLabel
	local label = TitleUi.label(parent, name, x, y, w, h, text, size, color, Enum.TextXAlignment.Center)
	label.TextTruncate = Enum.TextTruncate.None
	local stroke = Instance.new("UIStroke")
	stroke.Color = PixelUi.Colors.Ink
	stroke.Thickness = 2
	stroke.LineJoinMode = Enum.LineJoinMode.Miter
	stroke.Parent = label
	return label
end

export type Logo = { holder: Frame, scale: UIScale, pixels: GuiObject, bizarre: Frame, star: ImageLabel?, left: number, top: number }

-- PIXEL'S and the flying group share one rectangle so they line up exactly
-- when the group is at rest. Both sit in `holder`, which is anchored at the
-- logo's middle. `top` is where the flying group rests (lifted by
-- CONFIG.logo.bizarreLift).
local function buildLogo(parent: Frame): Logo
	local logo = TitleScreen.CONFIG.logo
	local width, height = LOGO_WIDTH * logo.scale, LOGO_HEIGHT * logo.scale
	local holder = PixelUi.frame(parent, "Logo", 0, 0, width, height)
	holder.AnchorPoint = Vector2.new(0.5, 0.5)
	holder.Position = UDim2.fromOffset(logo.centerX, logo.top + height / 2)
	holder.ZIndex = 4
	local holderScale = Instance.new("UIScale")
	holderScale.Parent = holder
	parent = holder
	local left = 0
	local top = -logo.bizarreLift

	local pixelsId = TitleScreen.imageFor("logoPixels")
	local pixels: GuiObject
	if pixelsId then
		pixels = PixelUi.image(parent, "LogoPixels", left, 0, width, height, pixelsId)
	else
		pixels = outlined(parent, "LogoPixels", left, 0, width, math.floor(height * 0.36), "PIXEL'S", 40, Color3.fromHex("#f7a8e0"))
	end
	pixels.ZIndex = 4

	local bizarre = PixelUi.frame(parent, "LogoBizarre", left, top, width, height)
	bizarre.ZIndex = 5
	local bizarreId = TitleScreen.imageFor("logoBizarre")
	if bizarreId then
		PixelUi.image(bizarre, "Art", 0, 0, width, height, bizarreId).ZIndex = 5
	else
		outlined(bizarre, "Bizarre", 0, math.floor(height * 0.42), width, math.floor(height * 0.28), "BIZARRE", 28, GOLD).ZIndex = 5
		outlined(bizarre, "Adventure", 0, math.floor(height * 0.7), width, math.floor(height * 0.28), "ADVENTURE", 28, GOLD).ZIndex = 5
	end

	local starConfig = TitleScreen.CONFIG.star
	local starId = TitleScreen.imageFor("star")
	local star: ImageLabel? = nil
	if starConfig.visible and starId then
		local size = STAR_SIZE * logo.scale * starConfig.scale
		local cx, cy = starConfig.logoAnchorX * logo.scale, starConfig.logoAnchorY * logo.scale
		local image = PixelUi.image(bizarre, "Star", math.round(cx - size / 2), math.round(cy - size / 2), size, size, starId)
		image.ZIndex = 6
		star = image
	end
	return { holder = holder, scale = holderScale, pixels = pixels, bizarre = bizarre, star = star, left = left, top = top }
end

export type MenuButton = { id: MenuId, image: GuiButton, setHighlighted: (on: boolean) -> () }

local function buildMenu(parent: Frame): { MenuButton }
	-- 10% smaller menu buttons with a crisp dark drop shadow underneath each.
	local scale = TitleScreen.CONFIG.buttonScale * 0.90
	local w, h = BUTTON_WIDTH * scale, BUTTON_HEIGHT * scale
	local x = (CANVAS_WIDTH - w) / 2
	local buttons: { MenuButton } = {}
	for i, entry in MENU do
		local y = TitleScreen.CONFIG.menu.top + (i - 1) * TitleScreen.CONFIG.menu.spacing * scale
		local normal, lit = TitleScreen.imageFor(entry.normal), TitleScreen.imageFor(entry.highlighted)
		if normal and lit then
			local button = Instance.new("ImageButton")
			button.Name = entry.id
			button.BackgroundTransparency = 1
			button.BorderSizePixel = 0
			button.AutoButtonColor = false
			button.Position = UDim2.fromOffset(x, y)
			button.Size = UDim2.fromOffset(w, h)
			button.Image = normal
			button.ResampleMode = Enum.ResamplerMode.Pixelated
			button.ZIndex = 7
			button.Parent = parent

			-- Parent shadow inside button so it scales 1:1 with button on hover!
			local shadow = Instance.new("ImageLabel")
			shadow.Name = "DropShadow"
			shadow.BackgroundTransparency = 1
			shadow.BorderSizePixel = 0
			shadow.Position = UDim2.fromOffset(2, 5)
			shadow.Size = UDim2.fromScale(1, 1)
			shadow.Image = normal
			shadow.ImageColor3 = Color3.new(0, 0, 0)
			shadow.ImageTransparency = 0.68
			shadow.ResampleMode = Enum.ResamplerMode.Pixelated
			shadow.ZIndex = 6
			shadow.Parent = button

			-- Keep the lit texture mounted as a child overlay so switching never blinks blank on first hover.
			local litImg = Instance.new("ImageLabel")
			litImg.Name = "LitOverlay"
			litImg.BackgroundTransparency = 1
			litImg.BorderSizePixel = 0
			litImg.Size = UDim2.fromScale(1, 1)
			litImg.Image = lit
			litImg.ResampleMode = Enum.ResamplerMode.Pixelated
			litImg.ZIndex = 8
			litImg.Visible = false
			litImg.Parent = button

			buttons[i] = {
				id = entry.id,
				image = button,
				setHighlighted = function(on: boolean)
					litImg.Visible = on
				end,
			}
		else
			local fallback = TitleUi.button(parent, entry.id, x, y, w, h, entry.label, TitleUi.TEXT)
			fallback.frame.ZIndex = 7
			fallback.button.ZIndex = 7
			buttons[i] = {
				id = entry.id,
				image = fallback.button,
				setHighlighted = function(on: boolean)
					fallback.setState(if on then "Gold" else "Normal")
				end,
			}
		end
	end
	return buttons
end

-- A 640 x 360 canvas centred in `screenGui`, kept scaled to the screen.
-- "Cover" fills the whole screen and crops what spills over (the art);
-- "Contain" fits inside the safe area so no control is cut off (the UI).
local function canvasIn(screenGui: ScreenGui, mode: "Cover" | "Contain"): (Frame, () -> ())
	local canvas = Instance.new("Frame")
	canvas.Name = "Canvas"
	canvas.AnchorPoint = Vector2.new(0.5, 0.5)
	canvas.Position = UDim2.fromScale(0.5, 0.5)
	canvas.Size = UDim2.fromOffset(CANVAS_WIDTH, CANVAS_HEIGHT)
	canvas.BackgroundTransparency = 1
	canvas.BorderSizePixel = 0
	canvas.ClipsDescendants = false
	canvas.Parent = screenGui
	local scale = Instance.new("UIScale")
	scale.Parent = canvas
	local function refit()
		local size = screenGui.AbsoluteSize
		if size.X <= 0 or size.Y <= 0 then
			return
		end
		local x, y = size.X / CANVAS_WIDTH, size.Y / CANVAS_HEIGHT
		scale.Scale = if mode == "Cover" then math.max(x, y) else math.min(x, y)
	end
	local connection = screenGui:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit)
	refit()
	return canvas, function()
		connection:Disconnect()
	end
end

export type ShowOptions = {
	-- While this returns true (the opening still covers the screen) the
	-- logo's intro waits and menu keys are ignored.
	held: (() -> boolean)?,
}

-- Shows the title and yields until a character is picked or created.
-- Returns the chosen slot.
function TitleScreen.show(playerGui: Instance, store: SlotStore.Store?, showOptions: ShowOptions?): SlotStore.Slot
	local config = TitleScreen.CONFIG
	local held = showOptions and showOptions.held
	local function isHeld(): boolean
		return held ~= nil and held()
	end
	-- When the opening last covered the title (os.clock()).
	local lastHeld = if isHeld() then os.clock() else -math.huge
	local slots = store or SlotStore.new()

	-- The art fills the whole screen, under the top bar and notch too.
	local backdropGui = Instance.new("ScreenGui")
	backdropGui.Name = "PixelTitleBackdrop"
	backdropGui.DisplayOrder = 19
	backdropGui.IgnoreGuiInset = true
	backdropGui.ScreenInsets = Enum.ScreenInsets.None
	backdropGui.ResetOnSpawn = false
	backdropGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	local art, stopArt = canvasIn(backdropGui, "Cover")

	buildBackground(art)
	local dots = buildDots(art)
	local characters = TitleScreen.imageFor("characters")
	if characters then
		PixelUi.image(art, "Characters", 0, 0, CANVAS_WIDTH, CANVAS_HEIGHT, characters).ZIndex = 3
	end

	-- Logo, menu and pages fit inside the safe area.
	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "PixelTitle"
	screenGui.DisplayOrder = 20
	screenGui.ScreenInsets = Enum.ScreenInsets.DeviceSafeInsets
	screenGui.ResetOnSpawn = false
	screenGui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling
	local canvas, stopCanvas = canvasIn(screenGui, "Contain")

	-- Darkens the art behind Character Select and the Creator.
	local shade = PixelUi.frame(art, "Shade", 0, 0, CANVAS_WIDTH, CANVAS_HEIGHT, Color3.fromHex("#07040f"))
	shade.BackgroundTransparency = 1
	shade.ZIndex = 8
	shade.Visible = false
	-- Opening a page darkens the art first; the page's own veil follows.
	local function setShade(on: boolean)
		if on then
			if not shade.Visible then
				shade.Visible = true
				shade.BackgroundTransparency = 1
				MenuMotion.play(shade, MenuMotion.CONFIG.veilSeconds, { BackgroundTransparency = 0.35 }, Enum.EasingStyle.Linear)
			end
		else
			shade.Visible = false
		end
	end

	local menuLayer = PixelUi.frame(canvas, "Menu", CANVAS_WIDTH / 2, CANVAS_HEIGHT / 2, CANVAS_WIDTH, CANVAS_HEIGHT)
	menuLayer.AnchorPoint = Vector2.new(0.5, 0.5)
	menuLayer.ZIndex = 4
	local logo = buildLogo(menuLayer)
	logo.bizarre.Visible = false
	local menuButtons = buildMenu(menuLayer)
	local hoverStops: { () -> () } = {}
	-- Menu buttons grow while hovered (the highlight swap is below).
	for _, button in menuButtons do
		table.insert(hoverStops, MenuMotion.hover(button.image))
	end

	local version = TitleUi.label(canvas, "Version", CANVAS_WIDTH - 210, CANVAS_HEIGHT - 18, 200, 14, config.versionText, TitleUi.SMALL, TitleUi.Colors.Dim, Enum.TextXAlignment.Right)
	version.ZIndex = 7

	-- Collapsible Top-Right Update Log & Codes panel (visible on Menu)
	local connections: { RBXScriptConnection } = {}
	local updateBox = MenuKit.panel(menuLayer, "UpdateLog", CANVAS_WIDTH - 176, 10, 166, 98, "UPDATE LOG").frame
	updateBox.ZIndex = 7
	local logExpanded = true
	local logToggle = MenuKit.button(updateBox, "Toggle", 142, 3, 20, 14, "-", nil, MenuKit.TINY)
	local logBody = MenuKit.label(updateBox, "Lines", 6, 22, 154, 72,
		"PBA UPDATE LIVE!\n- DEFENSE RINGS & TORMENT\n- GOLD & DIAMOND VEHICLES\n- TWO-BOX SKILLS & STANDS\nCODES: RELEASE SOON!",
		MenuKit.TINY, MenuKit.Colors.Text)
	logBody.TextWrapped = true
	logBody.TextYAlignment = Enum.TextYAlignment.Top
	logBody.TextTruncate = Enum.TextTruncate.None
	table.insert(connections, logToggle.button.Activated:Connect(function()
		logExpanded = not logExpanded
		logBody.Visible = logExpanded
		logToggle.setText(if logExpanded then "-" else "+")
		updateBox.Size = UDim2.fromOffset(166, if logExpanded then 98 else 20)
	end))

	-- Near the bottom, on a dark strip so it reads over any page.
	local toastLabel = TitleUi.label(canvas, "Toast", 100, CANVAS_HEIGHT - 62, CANVAS_WIDTH - 200, 18, "", TitleUi.SMALL, GOLD, Enum.TextXAlignment.Center)
	toastLabel.ZIndex = 20
	toastLabel.BackgroundColor3 = Color3.fromRGB(14, 6, 28)
	toastLabel.TextWrapped = true
	local toastStroke = Instance.new("UIStroke")
	toastStroke.Color = PixelUi.Colors.Ink
	toastStroke.Thickness = 2
	toastStroke.Parent = toastLabel
	local toastToken = 0
	local function toast(message: string)
		toastToken += 1
		local token = toastToken
		toastLabel.Text = string.upper(message)
		toastLabel.BackgroundTransparency = 0.15
		task.delay(TOAST_SECONDS, function()
			if toastToken == token then
				toastLabel.Text = ""
				toastLabel.BackgroundTransparency = 1
			end
		end)
	end

	-- Covers both guis edge to edge on the way out.
	local fade = Instance.new("Frame")
	fade.Name = "Fade"
	fade.BackgroundColor3 = Color3.new(0, 0, 0)
	fade.BackgroundTransparency = 1
	fade.BorderSizePixel = 0
	fade.Position = UDim2.fromOffset(-FADE_BLEED, -FADE_BLEED)
	fade.Size = UDim2.new(1, 2 * FADE_BLEED, 1, 2 * FADE_BLEED)
	fade.ZIndex = 30
	fade.Parent = screenGui

	backdropGui.Parent = playerGui
	screenGui.Parent = playerGui

	local done = Instance.new("BindableEvent")
	local chosen: SlotStore.Slot? = nil
	local leaving = false
	local pageKind: "Menu" | "Slots" | "Creator" | "Servers" | "Settings" = "Menu"
	local page: { destroy: () -> () }? = nil
	local selected = 1

	local function highlight(index: number)
		selected = index
		for i, button in menuButtons do
			button.setHighlighted(i == selected)
		end
	end
	highlight(1)

	local selecting = false
	local function finish(slot: SlotStore.Slot)
		if leaving or selecting then
			return
		end
		selecting = true
		local ok, message = slots:select(slot)
		selecting = false
		if not ok then
			toast(message or "Couldn't open that character.")
			return
		end
		leaving = true
		chosen = slot
		local tween = TweenService:Create(fade, TweenInfo.new(config.fadeSeconds, Enum.EasingStyle.Linear), { BackgroundTransparency = 0 })
		tween.Completed:Once(function()
			done:Fire()
		end)
		tween:Play()
	end

	local menuScale = Instance.new("UIScale")
	menuScale.Name = "MenuScale"
	menuScale.Parent = menuLayer
	local menuFadeToken = 0
	local function setMenuVisible(visible: boolean)
		menuFadeToken += 1
		local token = menuFadeToken
		local info = TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		if visible then
			menuLayer.Visible = true
			menuScale.Scale = 0.92
			TweenService:Create(menuScale, info, { Scale = 1 }):Play()
			for _, desc in menuLayer:GetDescendants() do
				if desc:IsA("ImageLabel") or desc:IsA("ImageButton") then
					local targetAlpha = if desc.Name == "DropShadow" then 0.68 else 0
					TweenService:Create(desc, info, { ImageTransparency = targetAlpha }):Play()
				elseif desc:IsA("TextLabel") or desc:IsA("TextButton") then
					TweenService:Create(desc, info, { TextTransparency = 0 }):Play()
				end
			end
		else
			TweenService:Create(menuScale, info, { Scale = 0.92 }):Play()
			for _, desc in menuLayer:GetDescendants() do
				if desc:IsA("ImageLabel") or desc:IsA("ImageButton") then
					TweenService:Create(desc, info, { ImageTransparency = 1 }):Play()
				elseif desc:IsA("TextLabel") or desc:IsA("TextButton") then
					TweenService:Create(desc, info, { TextTransparency = 1 }):Play()
				end
			end
			task.delay(0.21, function()
				if menuFadeToken == token then
					menuLayer.Visible = false
				end
			end)
		end
	end

	local openSlots: () -> ()
	local function openMenu()
		local old = page
		if old then
			old.destroy()
		end
		page = nil
		pageKind = "Menu"
		setShade(false)
		setMenuVisible(true)
		highlight(selected)
	end

	local function openCreator(index: number, existing: SlotStore.Character?)
		local old = page
		if old then
			old.destroy()
		end
		pageKind = "Creator"
		page = CharacterCreator.new(canvas, index, {
			create = function(slotIndex: number, character: SlotStore.Character)
				if existing then
					local ok, message = slots:update(slotIndex, character)
					if not ok then
						toast(message or "Couldn't update that character.")
						return
					end
					toast(message or "Character customized!")
					openSlots()
					return
				end
				local ok, message = slots:save(slotIndex, character)
				if not ok then
					toast(message or "Couldn't save that character.")
					return
				end
				local slot = slots:get(slotIndex)
				if slot then
					finish(slot)
				end
			end,
			onRoll = function(slotIdx: number, isEditing: boolean): (string?, number?, string?)
				if isEditing then
					local rolledId, errMsg = slots:rerollBloodline(slotIdx)
					return rolledId, nil, errMsg
				else
					return slots:rollDraft(slotIdx)
				end
			end,
			back = function()
				openSlots()
			end,
			toast = toast,
		}, existing)
	end

	function openSlots()
		local loaded, message = slots:refresh()
		if not loaded then
			toast(message or "Character saves unavailable.")
			return
		end
		local old = page
		if old then
			old.destroy()
		end
		pageKind = "Slots"
		setShade(true)
		setMenuVisible(false)
		page = SlotSelect.new(canvas, slots, {
			play = finish,
			create = function(index: number)
				openCreator(index, nil)
			end,
			customize = function(slot: SlotStore.Slot)
				openCreator(slot.index, slot.character)
			end,
			back = openMenu,
			toast = toast,
		})
	end

	local function openServers()
		local old = page
		if old then
			old.destroy()
		end
		pageKind = "Servers"
		setShade(true)
		setMenuVisible(false)
		page = ServerSelect.new(canvas, { back = openMenu, toast = toast })
	end

	local function openSettings()
		local old = page
		if old then
			old.destroy()
		end
		pageKind = "Settings"
		setShade(true)
		setMenuVisible(false)
		page = SettingsScreen.new(canvas, { back = openMenu, toast = toast })
	end

	local function activate(index: number)
		if leaving or pageKind ~= "Menu" then
			return
		end
		highlight(index)
		local id = menuButtons[index].id
		if id == "CharacterSelect" then
			openSlots()
		elseif id == "ServerSelect" then
			openServers()
		elseif id == "Settings" then
			openSettings()
		end
	end

	for i, button in menuButtons do
		table.insert(connections, button.image.MouseEnter:Connect(function()
			if pageKind == "Menu" then
				highlight(i)
			end
		end))
		table.insert(connections, button.image.Activated:Connect(function()
			activate(i)
		end))
	end

	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			-- Also ignore the key that skipped the opening: it ends the hold in
			-- this same input, so a Space skip must not open Character Select.
			if processed or pageKind ~= "Menu" or isHeld() or os.clock() - lastHeld < HOLD_GRACE then
				return
			end
			if UP_KEYS[input.KeyCode] then
				highlight(if selected <= 1 then #menuButtons else selected - 1)
			elseif DOWN_KEYS[input.KeyCode] then
				highlight(if selected >= #menuButtons then 1 else selected + 1)
			elseif CONFIRM_KEYS[input.KeyCode] then
				activate(selected)
			end
		end)
	)

	local scrollOn, spinOn = true, config.star.spin
	local scrollTime = 0
	local unwatchSettings = ClientSettings.watch(function(settings)
		scrollOn = settings.titleScroll
		spinOn = settings.titleSpin
	end)

	local logoMoving = false
	local elapsed = 0
	table.insert(
		connections,
		RunService.RenderStepped:Connect(function(dt: number)
			if isHeld() then
				lastHeld = os.clock()
				return
			end
			-- Capped so a dropped frame (the opening clearing away) pauses the
			-- logo for a moment instead of making it jump ahead.
			elapsed += math.min(dt, 1 / 30)
			if scrollOn then
				scrollTime += dt
			end
			if dots then
				dots.Position = UDim2.fromOffset(0, TitleScreen.dotOffset(scrollTime))
			end
			local x, y = TitleScreen.logoOffset(elapsed)
			logo.bizarre.Visible = x ~= nil
			-- Keep Pixelated resampling at all times (never blur to Default during flight).
			if x then
				if x == 0 and y == 0 then
					logo.bizarre.Position = UDim2.fromOffset(logo.left, logo.top)
				else
					local holder = logo.holder.Size
					logo.bizarre.Position = UDim2.fromScale((logo.left + x) / holder.X.Offset, (logo.top + y) / holder.Y.Offset)
				end
			end
			local star = logo.star
			if star then
				star.Rotation = TitleScreen.starRotation(elapsed, spinOn)
			end
		end)
	)

	done.Event:Wait()

	for _, connection in connections do
		connection:Disconnect()
	end
	for _, stop in hoverStops do
		stop()
	end
	unwatchSettings()
	local open = page
	if open then
		open.destroy()
	end
	done:Destroy()
	stopArt()
	stopCanvas()
	screenGui:Destroy()
	backdropGui:Destroy()
	return chosen :: SlotStore.Slot
end

return TitleScreen
