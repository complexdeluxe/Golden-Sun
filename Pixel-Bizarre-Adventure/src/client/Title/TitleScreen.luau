--!strict
-- The animated title screen, shown once when the client starts and before
-- the campaign (Creator, tutorial or Hub) loads.
--
-- Layers, back to front, on a 640 x 360 canvas (the same overlay grid the
-- battle HUD uses, so each canvas pixel lands on whole screen pixels):
--   1. background  bg_gradient.png   640 x 360
--   2. dots        dot_tile.png      96 x 96 tile, scrolls upward in a loop
--   3. characters  characters.png    640 x 360 lineup
--   4. logo        logo.png          220 x 96, drawn at CONFIG.logo.scale
--   5. star        star.png          72 x 72, spins (CONFIG.star.spin)
--   6. the blinking PRESS START prompt
--
-- Image ids: each layer takes CONFIG.images[layer] when it is set, otherwise
-- the AssetManifest key named in IMAGE_KEYS when that exists, otherwise a
-- local fallback (a drawn gradient and a text logo; dots, characters and
-- star are hidden). So the screen works before the art is uploaded.
--
-- TitleScreen.show(playerGui) yields until the player presses start, fades
-- out, and removes everything it made.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

local AssetManifest = require(ReplicatedStorage.Shared.Contracts.AssetManifest)
local PixelUi = require(script.Parent.Parent.Battle.PixelUi)

local TitleScreen = {}

export type Layer = "background" | "dots" | "characters" | "logo" | "star"

local UNSET = PixelUi.UNSET_ASSET

TitleScreen.CONFIG = {
	-- Image ids (not Decal ids), uploaded to the PBA group 245426840 through
	-- Open Cloud on 2026-12-01. Set one to UNSET to use the AssetManifest
	-- IMAGE_KEYS entry or the local fallback instead.
	images = {
		background = "rbxassetid://79611232855164", -- bg_gradient.png 640 x 360
		dots = "rbxassetid://94222642932335", -- dot_tile.png 96 x 96
		characters = "rbxassetid://88367291269890", -- characters.png 640 x 360
		logo = "rbxassetid://95622156529346", -- logo.png 220 x 96, trails trimmed
		star = "rbxassetid://132142430030795", -- star.png 72 x 72
	} :: { [Layer]: string },

	dots = {
		-- Canvas pixels per second. Positive scrolls upward.
		speed = 12,
		tileSize = 96,
		transparency = 0,
	},

	logo = {
		-- Whole-number scale keeps the logo's pixels square and the same size
		-- as the lineup art's.
		scale = 2,
		-- Canvas position of the logo's top centre.
		centerX = 320,
		top = 12,
	},

	star = {
		visible = true,
		spin = true,
		-- Degrees per second. Negative spins counter-clockwise.
		degreesPerSecond = 90,
		-- 0 spins smoothly; 15 turns it in 15 degree steps for a chunkier look.
		stepDegrees = 0,
		-- Same scale as the logo by default; its centre sits on the left end
		-- of the trails, in logo pixels from the logo's top-left corner.
		scale = 2,
		logoAnchorX = 30,
		logoAnchorY = 56,
	},

	prompt = {
		text = "PRESS START",
		touchText = "TAP TO START",
		-- Canvas y of the prompt's centre.
		centerY = 322,
		blinkSeconds = 0.5,
	},

	fadeSeconds = 0.35,
}

-- AssetManifest keys checked when CONFIG.images leaves a layer unset.
local IMAGE_KEYS: { [Layer]: string } = {
	background = "TitleBackground",
	dots = "TitleDotTile",
	characters = "TitleCharacters",
	logo = "TitleLogo",
	star = "TitleStar",
}

local CANVAS_WIDTH = PixelUi.HUD_WIDTH
local CANVAS_HEIGHT = PixelUi.HUD_HEIGHT
local LOGO_WIDTH, LOGO_HEIGHT = 220, 96
local STAR_SIZE = 72

local GRADIENT_EDGE = Color3.fromRGB(22, 6, 51)
local GRADIENT_MIDDLE = Color3.fromRGB(45, 13, 94)
local PROMPT_COLOR = Color3.fromHex("#f6c94a")

local START_KEYS: { [Enum.KeyCode]: boolean } = {
	[Enum.KeyCode.Return] = true,
	[Enum.KeyCode.KeypadEnter] = true,
	[Enum.KeyCode.Space] = true,
	[Enum.KeyCode.ButtonStart] = true,
	[Enum.KeyCode.ButtonA] = true,
}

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

-- Star rotation after `elapsed` seconds, snapped to stepDegrees when set.
function TitleScreen.starRotation(elapsed: number): number
	local star = TitleScreen.CONFIG.star
	if not star.spin then
		return 0
	end
	local angle = (elapsed * star.degreesPerSecond) % 360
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

local function buildBackground(canvas: Frame)
	local id = TitleScreen.imageFor("background")
	if id then
		local image = PixelUi.image(canvas, "Background", 0, 0, CANVAS_WIDTH, CANVAS_HEIGHT, id)
		image.ZIndex = 1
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

-- A tiled strip one tile taller than the canvas. Moving it up by up to one
-- tile and wrapping gives the endless upward scroll.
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

local function buildCharacters(canvas: Frame)
	local id = TitleScreen.imageFor("characters")
	if id then
		local image = PixelUi.image(canvas, "Characters", 0, 0, CANVAS_WIDTH, CANVAS_HEIGHT, id)
		image.ZIndex = 3
	end
end

local function outlinedLabel(parent: Instance, name: string, x: number, y: number, w: number, h: number, text: string, size: number, color: Color3): TextLabel
	local label = PixelUi.label(parent, name, x, y, w, h, text, color, Enum.TextXAlignment.Center)
	label.TextSize = size
	label.TextTruncate = Enum.TextTruncate.None
	local stroke = Instance.new("UIStroke")
	stroke.Color = PixelUi.Colors.Ink
	stroke.Thickness = 2
	stroke.LineJoinMode = Enum.LineJoinMode.Miter
	stroke.Parent = label
	return label
end

-- Returns the logo's canvas top-left corner, which the star hangs off.
local function buildLogo(canvas: Frame): (number, number)
	local logo = TitleScreen.CONFIG.logo
	local width, height = LOGO_WIDTH * logo.scale, LOGO_HEIGHT * logo.scale
	local left = math.round(logo.centerX - width / 2)
	local top = logo.top
	local id = TitleScreen.imageFor("logo")
	if id then
		local image = PixelUi.image(canvas, "Logo", left, top, width, height, id)
		image.ZIndex = 4
	else
		local holder = PixelUi.frame(canvas, "Logo", left, top, width, height)
		holder.ZIndex = 4
		outlinedLabel(holder, "Pixels", 0, 0, width, math.floor(height * 0.4), "PIXEL'S", 40, Color3.fromHex("#f7a8e0")).ZIndex = 4
		outlinedLabel(holder, "Bizarre", 0, math.floor(height * 0.42), width, math.floor(height * 0.28), "BIZARRE", 28, PROMPT_COLOR).ZIndex = 4
		outlinedLabel(holder, "Adventure", 0, math.floor(height * 0.7), width, math.floor(height * 0.28), "ADVENTURE", 28, PROMPT_COLOR).ZIndex = 4
	end
	return left, top
end

local function buildStar(canvas: Frame, logoLeft: number, logoTop: number): ImageLabel?
	local star = TitleScreen.CONFIG.star
	local id = TitleScreen.imageFor("star")
	if not star.visible or not id then
		return nil
	end
	local logoScale = TitleScreen.CONFIG.logo.scale
	local size = STAR_SIZE * star.scale
	local centerX = logoLeft + star.logoAnchorX * logoScale
	local centerY = logoTop + star.logoAnchorY * logoScale
	local image = PixelUi.image(canvas, "Star", centerX - size // 2, centerY - size // 2, size, size, id)
	image.ZIndex = 5
	return image
end

local function isTouchOnly(): boolean
	return UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled and not UserInputService.GamepadEnabled
end

-- Shows the title screen and yields until the player presses start.
function TitleScreen.show(playerGui: Instance)
	local config = TitleScreen.CONFIG

	local screenGui = Instance.new("ScreenGui")
	screenGui.Name = "PixelTitle"
	screenGui.DisplayOrder = 20
	local _, canvas = PixelUi.layeredRoot(screenGui)

	buildBackground(canvas)
	local dots = buildDots(canvas)
	buildCharacters(canvas)
	local logoLeft, logoTop = buildLogo(canvas)
	local star = buildStar(canvas, logoLeft, logoTop)

	local promptText = if isTouchOnly() then config.prompt.touchText else config.prompt.text
	local prompt = outlinedLabel(canvas, "Prompt", 0, config.prompt.centerY - 12, CANVAS_WIDTH, 24, promptText, 16, PROMPT_COLOR)
	prompt.ZIndex = 6

	-- Clicks and taps anywhere start the game.
	local hitArea = PixelUi.button(canvas, "Start", 0, 0, CANVAS_WIDTH, CANVAS_HEIGHT, "")
	hitArea.ZIndex = 7

	local fade = PixelUi.frame(canvas, "Fade", 0, 0, CANVAS_WIDTH, CANVAS_HEIGHT, Color3.new(0, 0, 0))
	fade.BackgroundTransparency = 1
	fade.ZIndex = 8

	screenGui.Parent = playerGui

	local started = false
	local done = Instance.new("BindableEvent")
	local connections: { RBXScriptConnection } = {}

	local function start()
		if started then
			return
		end
		started = true
		prompt.Visible = true
		local tween = TweenService:Create(
			fade,
			TweenInfo.new(config.fadeSeconds, Enum.EasingStyle.Linear),
			{ BackgroundTransparency = 0 }
		)
		tween.Completed:Once(function()
			done:Fire()
		end)
		tween:Play()
	end

	table.insert(connections, hitArea.Activated:Connect(start))
	table.insert(
		connections,
		UserInputService.InputBegan:Connect(function(input: InputObject, processed: boolean)
			if not processed and START_KEYS[input.KeyCode] then
				start()
			end
		end)
	)

	local elapsed = 0
	table.insert(
		connections,
		RunService.RenderStepped:Connect(function(dt: number)
			elapsed += dt
			if dots then
				dots.Position = UDim2.fromOffset(0, TitleScreen.dotOffset(elapsed))
			end
			if star then
				star.Rotation = TitleScreen.starRotation(elapsed)
			end
			if not started then
				prompt.Visible = math.floor(elapsed / config.prompt.blinkSeconds) % 2 == 0
			end
		end)
	)

	done.Event:Wait()

	for _, connection in connections do
		connection:Disconnect()
	end
	done:Destroy()
	screenGui:Destroy()
end

return TitleScreen
