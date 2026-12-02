--!strict
-- Motion for the title menus: pages that slide and fade in when they open,
-- buttons that grow while hovered, the yellow hover outline, the header
-- star that spins while the title comes out from behind it, and the pixel
-- star itself.
--
-- Everything is a tween on the 640 x 360 title canvas, so it scales with
-- the screen like the rest of the menus. Timings live in CONFIG.

local TweenService = game:GetService("TweenService")

local PixelUi = require(script.Parent.Parent.Battle.PixelUi)

local MenuMotion = {}

MenuMotion.CONFIG = {
	-- The dark veil behind a page fades in over this long.
	veilSeconds = 0.2,
	-- Hovered buttons, cards and arrows grow to this scale.
	hoverScale = 1.08,
	hoverSeconds = 0.12,
	-- Pieces that slide in (slot cards, panels): how long each slide takes,
	-- how far below (or above) its place it starts, and the gap between one
	-- piece starting and the next. Three slot cards land in 0.75 s.
	slideSeconds = 0.35,
	slideDistance = 300,
	slideGap = 0.2,
	-- Things that only fade in (BACK, the arrows, RESET / APPLY).
	fadeSeconds = 0.3,
	-- The banner across the top of a page.
	banner = {
		slideSeconds = 0.3,
		-- The star grows to this while the title comes out from behind it,
		-- spinning, then turns on to its resting angle and settles.
		starGrow = 1.4,
		revealSeconds = 0.45,
		spinDegreesPerSecond = 540,
		settleSeconds = 0.3,
		-- The title starts this small behind the star and grows as it comes out.
		textStartScale = 0.4,
	},
	-- Hover outline: dim yellow while hovered. A chosen button (Gold style)
	-- keeps its brighter gold.
	hoverEdge = Color3.fromRGB(196, 158, 58),
	gold = Color3.fromRGB(244, 202, 76),
}

local function play(instance: Instance, seconds: number, goal: { [string]: any }, style: Enum.EasingStyle?, direction: Enum.EasingDirection?): Tween
	local made = TweenService:Create(instance, TweenInfo.new(seconds, style or Enum.EasingStyle.Cubic, direction or Enum.EasingDirection.Out), goal)
	made:Play()
	return made
end
MenuMotion.play = play

-- Moves `object`'s anchor to its middle without moving it on screen, so a
-- UIScale grows it in place. Returns its UIScale (made once, reused).
function MenuMotion.centre(object: GuiObject): UIScale
	local anchor = object.AnchorPoint
	if anchor ~= Vector2.new(0.5, 0.5) then
		local size, pos = object.Size, object.Position
		local dx, dy = 0.5 - anchor.X, 0.5 - anchor.Y
		object.AnchorPoint = Vector2.new(0.5, 0.5)
		object.Position = UDim2.new(pos.X.Scale + size.X.Scale * dx, pos.X.Offset + size.X.Offset * dx, pos.Y.Scale + size.Y.Scale * dy, pos.Y.Offset + size.Y.Offset * dy)
	end
	local existing = object:FindFirstChild("MotionScale")
	if existing and existing:IsA("UIScale") then
		return existing
	end
	local scale = Instance.new("UIScale")
	scale.Name = "MotionScale"
	scale.Parent = object
	return scale
end

export type HoverOptions = {
	-- What the mouse has to be over (defaults to `object`).
	trigger: GuiObject?,
	scale: number?,
	-- The scale it rests at when not hovered (default 1).
	rest: number?,
	-- Called with true / false as the hover starts and ends (outlines).
	changed: ((hovered: boolean) -> ())?,
}

-- Grows `object` while the mouse is over it and shrinks it back after.
-- Returns a function that disconnects it.
function MenuMotion.hover(object: GuiObject, options: HoverOptions?): () -> ()
	local config = MenuMotion.CONFIG
	local trigger = (options and options.trigger) or object
	local target = (options and options.scale) or config.hoverScale
	local changed = options and options.changed
	local rest = (options and options.rest) or 1
	local scale = MenuMotion.centre(object)
	scale.Scale = rest
	local info = TweenInfo.new(config.hoverSeconds, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	local enter = trigger.MouseEnter:Connect(function()
		TweenService:Create(scale, info, { Scale = target }):Play()
		if changed then
			changed(true)
		end
	end)
	local leave = trigger.MouseLeave:Connect(function()
		TweenService:Create(scale, info, { Scale = rest }):Play()
		if changed then
			changed(false)
		end
	end)
	return function()
		enter:Disconnect()
		leave:Disconnect()
	end
end

-- Tweens a veil (made at its final darkness) in from clear.
function MenuMotion.veilIn(veil: GuiObject)
	local target = veil.BackgroundTransparency
	veil.BackgroundTransparency = 1
	play(veil, MenuMotion.CONFIG.veilSeconds, { BackgroundTransparency = target }, Enum.EasingStyle.Linear)
end

-- Slides `objects` (offset positioned) to where they are now from `dy`
-- canvas pixels below (positive) or above (negative), one after another.
-- `delay` is when the first one starts.
function MenuMotion.slideIn(objects: { GuiObject }, dy: number, delay: number?, gap: number?)
	local config = MenuMotion.CONFIG
	for i, object in objects do
		local final = object.Position
		object.Position = final + UDim2.fromOffset(0, dy)
		local wait = (delay or 0) + (i - 1) * (gap or config.slideGap)
		task.delay(wait, function()
			if object.Parent then
				play(object, config.slideSeconds, { Position = final }, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out)
			end
		end)
	end
end

-- The transparency properties that make up how an instance shows.
local FADE_PROPS: { [string]: { string } } = {
	Frame = { "BackgroundTransparency" },
	TextLabel = { "BackgroundTransparency", "TextTransparency" },
	TextButton = { "BackgroundTransparency", "TextTransparency" },
	TextBox = { "BackgroundTransparency", "TextTransparency" },
	ImageLabel = { "BackgroundTransparency", "ImageTransparency" },
	ImageButton = { "BackgroundTransparency", "ImageTransparency" },
	UIStroke = { "Transparency" },
}

-- Fades `root` and everything in it in from clear to how it looks now.
function MenuMotion.fadeIn(root: GuiObject, seconds: number?, delay: number?)
	local duration = seconds or MenuMotion.CONFIG.fadeSeconds
	local items: { Instance } = root:GetDescendants()
	table.insert(items, root)
	local goals: { { instance: Instance, goal: { [string]: number } } } = {}
	for _, item in items do
		local props = FADE_PROPS[item.ClassName]
		if props then
			local goal: { [string]: number } = {}
			for _, prop in props do
				local value = (item :: any)[prop] :: number
				if value < 1 then
					goal[prop] = value;
					(item :: any)[prop] = 1
				end
			end
			if next(goal) then
				table.insert(goals, { instance = item, goal = goal })
			end
		end
	end
	task.delay(delay or 0, function()
		for _, entry in goals do
			if entry.instance.Parent then
				play(entry.instance, duration, entry.goal, Enum.EasingStyle.Linear)
			end
		end
	end)
end

------------------------------------------------------------------------------
-- The pixel star: a 17 x 17 star in the logo star's golds with an ink
-- outline, built from one frame per run of colour inside a CanvasGroup so it
-- can spin. `#` ink, `g` gold, `h` highlight, `d` shade.

local STAR_ROWS = {
	".................",
	"........#........",
	".......#g#.......",
	".......#g#.......",
	"......#ggg#......",
	".....##ghg##.....",
	"..###ggghggg###..",
	".#gggghhhhhgggg#.",
	"..#gghhhhhhhgg#..",
	"...##ghhhhhg##...",
	"....#ghhhhhd#....",
	"....#ghhghhd#....",
	"....#ggggddd#....",
	"...#ggg###ddd#...",
	"...#g##...##d#...",
	"....#.......#....",
	".................",
}
local STAR_COLORS: { [string]: Color3 } = {
	["#"] = Color3.fromRGB(14, 16, 26),
	g = Color3.fromRGB(244, 202, 76),
	h = Color3.fromRGB(255, 242, 176),
	d = Color3.fromRGB(214, 142, 24),
}
MenuMotion.STAR_SIZE = #STAR_ROWS

-- A pixel star `pixel` canvas pixels per star pixel, centred on (cx, cy).
function MenuMotion.pixelStar(parent: Instance, name: string, cx: number, cy: number, pixel: number): CanvasGroup
	local size = #STAR_ROWS * pixel
	local group = Instance.new("CanvasGroup")
	group.Name = name
	group.AnchorPoint = Vector2.new(0.5, 0.5)
	group.Position = UDim2.fromOffset(cx, cy)
	group.Size = UDim2.fromOffset(size, size)
	group.BackgroundTransparency = 1
	group.BorderSizePixel = 0
	for row, line in STAR_ROWS do
		local column = 1
		while column <= #line do
			local key = string.sub(line, column, column)
			local run = 1
			while column + run <= #line and string.sub(line, column + run, column + run) == key do
				run += 1
			end
			local color = STAR_COLORS[key]
			if color then
				PixelUi.frame(group, "Px", (column - 1) * pixel, (row - 1) * pixel, run * pixel, pixel, color)
			end
			column += run
		end
	end
	group.Parent = parent
	return group
end

------------------------------------------------------------------------------
-- The banner's entrance: the bar slides in from the left, then the star
-- grows and spins while the title and subtitle come out from behind it,
-- and once they are out the star turns on to its resting angle and settles.

export type BannerParts = {
	bar: Frame,
	star: CanvasGroup,
	-- Holds the title and subtitle; clips them at the star's middle.
	textClip: Frame,
	texts: { TextLabel },
}

function MenuMotion.bannerIn(parts: BannerParts)
	local config = MenuMotion.CONFIG.banner
	local bar, star = parts.bar, parts.star
	local finalBar = bar.Position
	bar.Position = finalBar - UDim2.fromOffset(bar.Size.X.Offset, 0)
	play(bar, config.slideSeconds, { Position = finalBar }, Enum.EasingStyle.Cubic, Enum.EasingDirection.Out)

	local starScale = MenuMotion.centre(star)
	starScale.Scale = 0
	local texts: { { label: TextLabel, final: UDim2, scale: UIScale } } = {}
	for _, label in parts.texts do
		local final = label.Position
		local scale = Instance.new("UIScale")
		scale.Scale = config.textStartScale
		scale.Parent = label
		-- Tucked away to the left, inside the clip: behind the star.
		label.Position = final - UDim2.fromOffset(label.Size.X.Offset + 8, 0)
		table.insert(texts, { label = label, final = final, scale = scale })
	end

	task.delay(config.slideSeconds * 0.6, function()
		if not star.Parent then
			return
		end
		play(starScale, config.revealSeconds * 0.5, { Scale = config.starGrow }, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		for i, entry in texts do
			task.delay((i - 1) * 0.08, function()
				if entry.label.Parent then
					play(entry.label, config.revealSeconds, { Position = entry.final }, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
					play(entry.scale, config.revealSeconds, { Scale = 1 }, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
				end
			end)
		end
		-- Spin while the text comes out, then finish the turn and settle.
		local spinning = config.revealSeconds + (#texts - 1) * 0.08
		local turned = config.spinDegreesPerSecond * spinning
		local rest = math.ceil(turned / 360) * 360
		play(star, spinning, { Rotation = turned }, Enum.EasingStyle.Linear)
		task.delay(spinning, function()
			if star.Parent then
				play(star, config.settleSeconds, { Rotation = rest }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
				play(starScale, config.settleSeconds, { Scale = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			end
		end)
	end)
end

return MenuMotion
