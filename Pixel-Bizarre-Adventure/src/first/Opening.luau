--!strict
-- The opening: what a player sees from the moment they join until the title
-- screen is revealed.
--
--   1. Black screen. CONFIG.sun.appearDelay later a white pixel sun fades in
--      and spins while the game and the title art load.
--   2. Loaded: the sun keeps spinning but greys out, blurs (crossfade to a
--      pre-blurred copy) and shrinks back. "THE GOLDEN SUN PRESENTS" fades in
--      on top and slowly grows to CONFIG.presents.growTo.
--   3. One villain is picked at random. Their quote plays as the text fades
--      in; when it ends their transition breaks the black card apart and
--      reveals the title screen underneath, and their theme starts.
--
-- Villains and their transitions (Transitions below):
--   DioPart1  "I reject my humanity"   Freeze: screen ices over, then shatters
--   Kars      "the pinnacle"           Slice: slashes cut it into strips that fall
--   DioPart3  "Stand power"            TimeStop: colours invert, time stops, skip
--   Diavolo   "I am the Emperor"       TimeErase: crimson, afterimages, erased
--   Kira      "I did it"               Explosion: flash, blast, pieces blown out
--
-- Boot.client.luau (ReplicatedFirst) calls Opening.start() as early as the
-- client can run, so the black screen replaces Roblox's default loading
-- screen. The client entry (Main.client.luau) then hands over the asset ids
-- the title needs with handle.preload(), builds the title underneath, and
-- asks handle.covering() to hold the title's intro until it is revealed.
--
-- Everything here lives in ReplicatedFirst, which arrives before the rest of
-- the game, so this module must not require anything outside its folder.
--
-- Unset sounds (rbxassetid://0) are skipped: a missing quote waits
-- CONFIG.presents.holdSeconds instead; a missing effect or theme is silent.

local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")

export type VillainId = "DioPart1" | "Kars" | "DioPart3" | "Diavolo" | "Kira"
export type Effect = "Freeze" | "Slice" | "TimeStop" | "TimeErase" | "Explosion"
export type SfxId = "Freeze" | "Shatter" | "Slash" | "TimeStop" | "TimeErase" | "Explosion"

export type Villain = {
	-- Voice line, played as the title text fades in.
	quote: string,
	-- Title music started when the transition hits. Loops from themeStart.
	theme: string,
	-- Seconds into the theme to start (and loop back to).
	themeStart: number,
	effect: Effect,
}

local UNSET = "rbxassetid://0"

local Opening = {}

Opening.CONFIG = {
	-- Image ids owned by the PBA group 245426840.
	images = {
		sun = "rbxassetid://134865305905849", -- opening_sun.png 96 x 96, white on transparent
		sunBlur = "rbxassetid://104920644707650", -- opening_sun_blur.png 160 x 160, pre-blurred copy
	},

	sun = {
		-- Seconds of plain black before the sun fades in.
		appearDelay = 0.5,
		fadeSeconds = 0.4,
		-- Size on the 640 x 360 canvas.
		size = 144,
		degreesPerSecond = 45,
		-- The sun spins for at least this long, even when loading is instant.
		minSeconds = 1.5,
		-- Give up waiting on slow assets after this long and carry on.
		maxSeconds = 25,
	},

	-- Once loaded, the sun moves into the background.
	recede = {
		seconds = 1.2,
		-- Grey it is tinted to, its final transparency and scale.
		tint = Color3.fromRGB(120, 120, 128),
		transparency = 0.6,
		scale = 0.8,
	},

	presents = {
		text = "THE GOLDEN SUN PRESENTS",
		textSize = 24,
		-- Starts this long after the sun begins to recede.
		delay = 0.4,
		fadeSeconds = 1.0,
		-- Grows slowly from 1 to growTo, like a title card coming toward you.
		growTo = 1.3,
		growSeconds = 6,
		-- Wait before the transition when there is no quote to play.
		holdSeconds = 3,
		-- Pause between the end of the quote and the transition.
		afterQuote = 0.15,
	},

	-- Volume of quotes and effects, and of the theme.
	voiceVolume = 0.9,
	sfxVolume = 0.7,
	themeVolume = 0.4,

	villains = {
		DioPart1 = { quote = "rbxassetid://107767120961295", theme = UNSET, themeStart = 0, effect = "Freeze" },
		Kars = { quote = "rbxassetid://95409587566702", theme = UNSET, themeStart = 0, effect = "Slice" },
		DioPart3 = { quote = "rbxassetid://125317518049723", theme = UNSET, themeStart = 0, effect = "TimeStop" },
		Diavolo = { quote = "rbxassetid://73379723649169", theme = UNSET, themeStart = 0, effect = "TimeErase" },
		Kira = { quote = "rbxassetid://107568123014613", theme = UNSET, themeStart = 0, effect = "Explosion" },
	} :: { [VillainId]: Villain },

	-- Transition sound effects. Placeholders until the final clips arrive.
	sfx = {
		Freeze = UNSET, -- ice creeping over the screen
		Shatter = UNSET, -- glass breaking
		Slash = UNSET, -- blade slice
		TimeStop = UNSET, -- the world stops
		TimeErase = UNSET, -- time is erased
		Explosion = UNSET, -- bomb
	} :: { [SfxId]: string },

	-- Click, tap or a confirm key after loading skips to the title.
	skippable = true,
	skipFadeSeconds = 0.3,
}

Opening.VILLAINS = { "DioPart1", "Kars", "DioPart3", "Diavolo", "Kira" } :: { VillainId }

local CANVAS_WIDTH, CANVAS_HEIGHT = 640, 360
local FONT = Font.fromEnum(Enum.Font.Arcade)
local WHITE = Color3.new(1, 1, 1)
local BLACK = Color3.new(0, 0, 0)

local SKIP_KEYS: { [Enum.KeyCode]: boolean } = {
	[Enum.KeyCode.Return] = true,
	[Enum.KeyCode.KeypadEnter] = true,
	[Enum.KeyCode.Space] = true,
	[Enum.KeyCode.Escape] = true,
	[Enum.KeyCode.ButtonA] = true,
	[Enum.KeyCode.ButtonStart] = true,
}

local function isSet(id: string?): boolean
	return id ~= nil and id ~= "" and id ~= UNSET
end

-- The asset ids the opening itself needs before it can run.
function Opening.ownAssets(villain: VillainId?): { string }
	local config = Opening.CONFIG
	local ids: { string } = {}
	local function add(id: string?)
		if isSet(id) then
			table.insert(ids, id :: string)
		end
	end
	add(config.images.sun)
	add(config.images.sunBlur)
	if villain then
		local entry = config.villains[villain]
		add(entry.quote)
		add(entry.theme)
	end
	for _, id in config.sfx do
		add(id)
	end
	return ids
end

-- Picks a villain at random, using `random` when given (tests).
function Opening.pick(random: Random?): VillainId
	local rng = random or Random.new()
	return Opening.VILLAINS[rng:NextInteger(1, #Opening.VILLAINS)]
end

------------------------------------------------------------------------------
-- Small helpers

local function tween(instance: Instance, seconds: number, goal: { [string]: any }, style: Enum.EasingStyle?, direction: Enum.EasingDirection?): Tween
	local made = TweenService:Create(instance, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out), goal)
	made:Play()
	return made
end

local function fill(parent: Instance, name: string, color: Color3, transparency: number, z: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = transparency
	frame.BorderSizePixel = 0
	frame.Size = UDim2.fromScale(1, 1)
	frame.ZIndex = z
	frame.Parent = parent
	return frame
end

local function newSound(name: string, id: string, volume: number, parent: Instance): Sound?
	if not isSet(id) then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = id
	sound.Volume = volume
	sound.Parent = parent
	return sound
end

------------------------------------------------------------------------------
-- Transitions
--
-- Each one gets the card (a full-screen black frame holding the sun and the
-- text, drawn above the title), the gui it sits in, and a context to play
-- sounds and to say when the title should start showing through. It yields
-- until it has finished; the card is destroyed afterwards either way.

export type Context = {
	gui: ScreenGui,
	card: TextButton,
	-- Plays a transition sound effect (no-op when unset).
	sfx: (id: SfxId) -> (),
	-- The moment the title shows through: starts the theme, ends `covering`.
	impact: () -> (),
	-- Screen size in pixels.
	size: Vector2,
	random: Random,
}

-- Copies of the card cut into rectangles. Each piece is a CanvasGroup so it
-- clips its copy and can still rotate and fade.
local function cutCard(ctx: Context, rects: { Rect }, z: number): { CanvasGroup }
	local pieces: { CanvasGroup } = {}
	local snapshot = ctx.card:Clone()
	snapshot.Position = UDim2.fromOffset(0, 0)
	for _, rect in rects do
		local w, h = rect.Width, rect.Height
		local group = Instance.new("CanvasGroup")
		group.Name = "Piece"
		group.BackgroundTransparency = 1
		group.BorderSizePixel = 0
		group.AnchorPoint = Vector2.new(0.5, 0.5)
		group.Position = UDim2.fromOffset(rect.Min.X + w / 2, rect.Min.Y + h / 2)
		group.Size = UDim2.fromOffset(w, h)
		group.ZIndex = z
		local copy = snapshot:Clone()
		copy.Size = UDim2.fromOffset(ctx.size.X, ctx.size.Y)
		copy.Position = UDim2.fromOffset(-rect.Min.X, -rect.Min.Y)
		copy.Parent = group
		group.Parent = ctx.gui
		table.insert(pieces, group)
	end
	snapshot:Destroy()
	return pieces
end

local function grid(size: Vector2, columns: number, rows: number): { Rect }
	local rects: { Rect } = {}
	local w, h = math.ceil(size.X / columns), math.ceil(size.Y / rows)
	for row = 0, rows - 1 do
		for column = 0, columns - 1 do
			table.insert(rects, Rect.new(column * w, row * h, (column + 1) * w, (row + 1) * h))
		end
	end
	return rects
end

-- Sends each piece flying from `origin` with gravity, spin and a fade.
local function scatter(ctx: Context, pieces: { CanvasGroup }, origin: Vector2, speed: number, seconds: number)
	local rng = ctx.random
	local motion = {}
	for _, piece in pieces do
		local at = Vector2.new(piece.Position.X.Offset, piece.Position.Y.Offset)
		local away = at - origin
		local direction = if away.Magnitude > 1 then away.Unit else Vector2.new(rng:NextNumber(-1, 1), -1).Unit
		local push = speed * rng:NextNumber(0.6, 1.3)
		table.insert(motion, {
			piece = piece,
			at = at,
			velocity = direction * push + Vector2.new(rng:NextNumber(-60, 60), rng:NextNumber(-220, -40)),
			spin = rng:NextNumber(-260, 260),
		})
	end
	local gravity = ctx.size.Y * 2.4
	local elapsed = 0
	while elapsed < seconds do
		local dt = RunService.RenderStepped:Wait()
		elapsed += dt
		local fade = math.clamp((elapsed / seconds - 0.4) / 0.6, 0, 1)
		for _, m in motion do
			m.velocity += Vector2.new(0, gravity * dt)
			m.at += m.velocity * dt
			m.piece.Position = UDim2.fromOffset(m.at.X, m.at.Y)
			m.piece.Rotation += m.spin * dt
			m.piece.GroupTransparency = fade
		end
	end
end

local function cleanup(pieces: { Instance })
	for _, piece in pieces do
		piece:Destroy()
	end
end

local Transitions: { [Effect]: (ctx: Context) -> () } = {}

-- Part 1 Dio: the screen turns blue and frosts over, then shatters.
Transitions.Freeze = function(ctx: Context)
	local card = ctx.card
	ctx.sfx("Freeze")
	local ice = fill(card, "Ice", Color3.fromRGB(120, 190, 255), 1, 40)
	local frost = fill(card, "Frost", WHITE, 1, 41)
	local gradient = Instance.new("UIGradient")
	gradient.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.2),
		NumberSequenceKeypoint.new(0.35, 0.85),
		NumberSequenceKeypoint.new(0.65, 0.85),
		NumberSequenceKeypoint.new(1, 0.2),
	})
	gradient.Rotation = 35
	gradient.Parent = frost
	tween(ice, 1.1, { BackgroundTransparency = 0.45 }, Enum.EasingStyle.Sine)
	tween(frost, 1.1, { BackgroundTransparency = 0.55 }, Enum.EasingStyle.Sine)
	-- Cracks: jagged white lines spreading out from the middle, each drawn
	-- as a few segments that grow one after another.
	local rng = ctx.random
	local centre = ctx.size / 2
	local reach = ctx.size.Magnitude
	for i = 1, 14 do
		local heading = math.rad((i / 14) * 360 + rng:NextNumber(-12, 12))
		local from = centre
		task.spawn(function()
			for _ = 1, 3 do
				heading += math.rad(rng:NextNumber(-25, 25))
				local length = reach * rng:NextNumber(0.08, 0.2)
				local to = from + Vector2.new(math.cos(heading), math.sin(heading)) * length
				local crack = fill(card, "Crack", WHITE, 0, 42)
				-- GUI rotation turns around the centre, so grow from the
				-- start point by moving the centre along with the length.
				crack.AnchorPoint = Vector2.new(0.5, 0.5)
				crack.Rotation = math.deg(heading)
				crack.Position = UDim2.fromOffset(from.X, from.Y)
				crack.Size = UDim2.fromOffset(0, 2)
				local middle = (from + to) / 2
				tween(crack, 0.25, { Size = UDim2.fromOffset(length, 2), Position = UDim2.fromOffset(middle.X, middle.Y) }, Enum.EasingStyle.Linear)
				task.wait(0.25)
				from = to
			end
		end)
		task.wait(0.05)
	end
	task.wait(0.8)
	ctx.sfx("Shatter")
	local pieces = cutCard(ctx, grid(ctx.size, 7, 4), 60)
	card.Visible = false
	ctx.impact()
	scatter(ctx, pieces, centre, ctx.size.Y * 0.9, 1.3)
	cleanup(pieces)
end

-- Kars: blade flashes cut the screen into strips that slide apart and fall.
Transitions.Slice = function(ctx: Context)
	local rows = 4
	local h = math.ceil(ctx.size.Y / rows)
	for i = 1, rows - 1 do
		ctx.sfx("Slash")
		local y = i * h
		local flash = fill(ctx.gui, "Slash", WHITE, 0, 70)
		flash.AnchorPoint = Vector2.new(0, 0.5)
		flash.Size = UDim2.fromOffset(0, 6)
		local fromLeft = i % 2 == 1
		flash.Position = UDim2.fromOffset(if fromLeft then 0 else ctx.size.X, y)
		flash.AnchorPoint = Vector2.new(if fromLeft then 0 else 1, 0.5)
		tween(flash, 0.12, { Size = UDim2.fromOffset(ctx.size.X, 6) }, Enum.EasingStyle.Linear)
		task.delay(0.18, function()
			tween(flash, 0.25, { BackgroundTransparency = 1, Size = UDim2.fromOffset(ctx.size.X, 1) })
			task.delay(0.3, function()
				flash:Destroy()
			end)
		end)
		task.wait(0.2)
	end
	task.wait(0.25)
	local rects: { Rect } = {}
	for i = 0, rows - 1 do
		table.insert(rects, Rect.new(0, i * h, ctx.size.X, (i + 1) * h))
	end
	local pieces = cutCard(ctx, rects, 60)
	ctx.card.Visible = false
	ctx.impact()
	-- Each strip slides sideways along its cut, then drops.
	for i, piece in pieces do
		local side = if i % 2 == 1 then 1 else -1
		local start = piece.Position
		tween(piece, 0.35, { Position = start + UDim2.fromOffset(side * ctx.size.X * 0.06, 0) }, Enum.EasingStyle.Quad)
	end
	task.wait(0.35)
	for i, piece in pieces do
		local side = if i % 2 == 1 then 1 else -1
		task.delay((i - 1) * 0.05, function()
			tween(piece, 0.8, {
				Position = piece.Position + UDim2.fromOffset(side * ctx.size.X * 0.15, ctx.size.Y * 1.2),
				Rotation = side * 12,
				GroupTransparency = 0.6,
			}, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		end)
	end
	task.wait(1.05)
	cleanup(pieces)
end

-- Part 3 Dio: a ring of inverted colour spreads out and time stops, then
-- the stopped moment is skipped and the title is simply there.
Transitions.TimeStop = function(ctx: Context)
	local card = ctx.card
	ctx.sfx("TimeStop")
	local diameter = ctx.size.Magnitude * 1.1
	local ring = fill(card, "Ring", Color3.fromRGB(230, 240, 200), 0, 50)
	ring.AnchorPoint = Vector2.new(0.5, 0.5)
	ring.Position = UDim2.fromScale(0.5, 0.5)
	ring.Size = UDim2.fromOffset(0, 0)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = ring
	tween(ring, 0.7, { Size = UDim2.fromOffset(diameter, diameter) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	task.wait(0.7)
	-- Inverted: the card goes pale and the text and sun go dark.
	ring:Destroy()
	card.BackgroundColor3 = Color3.fromRGB(220, 230, 190)
	for _, item in card:GetDescendants() do
		if item:IsA("TextLabel") then
			item.TextColor3 = Color3.fromRGB(40, 10, 60)
		elseif item:IsA("ImageLabel") then
			item.ImageColor3 = Color3.fromRGB(70, 30, 90)
		end
	end
	local tint = fill(card, "Tint", Color3.fromRGB(90, 40, 140), 0.5, 49)
	tint.ZIndex = 1
	-- Stopped: hold still in silence.
	task.wait(0.9)
	-- Skip: a hard cut, one white frame, and the title is there.
	local flash = fill(ctx.gui, "Flash", WHITE, 0, 80)
	card.Visible = false
	ctx.impact()
	task.wait(0.06)
	tween(flash, 0.35, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
	task.wait(0.4)
	flash:Destroy()
end

-- Diavolo: the screen goes crimson, afterimages smear, then it is erased in
-- strips and the title is there.
Transitions.TimeErase = function(ctx: Context)
	local card = ctx.card
	ctx.sfx("TimeErase")
	local crimson = fill(card, "Crimson", Color3.fromRGB(150, 0, 30), 1, 40)
	tween(crimson, 0.3, { BackgroundTransparency = 0.35 }, Enum.EasingStyle.Quad)
	-- Afterimages: copies of the card's contents drifting off to the side.
	local ghosts: { Instance } = {}
	for i = 1, 3 do
		local ghost = cutCard(ctx, { Rect.new(0, 0, ctx.size.X, ctx.size.Y) }, 45 + i)[1]
		ghost.GroupTransparency = 0.55 + i * 0.1
		ghost.GroupColor3 = Color3.fromRGB(255, 80, 110)
		local start = ghost.Position
		tween(ghost, 0.9, { Position = start + UDim2.fromOffset(i * 18, -i * 6) }, Enum.EasingStyle.Sine)
		table.insert(ghosts, ghost)
	end
	-- Flicker.
	for _ = 1, 4 do
		crimson.BackgroundTransparency = 0.15
		task.wait(0.07)
		crimson.BackgroundTransparency = 0.45
		task.wait(0.13)
	end
	task.wait(0.15)
	cleanup(ghosts)
	local columns = 10
	local w = math.ceil(ctx.size.X / columns)
	local rects: { Rect } = {}
	for i = 0, columns - 1 do
		table.insert(rects, Rect.new(i * w, 0, (i + 1) * w, ctx.size.Y))
	end
	local pieces = cutCard(ctx, rects, 60)
	card.Visible = false
	ctx.impact()
	-- Erased in a random order, each strip snapping away.
	local order = table.clone(pieces)
	for i = #order, 2, -1 do
		local j = ctx.random:NextInteger(1, i)
		order[i], order[j] = order[j], order[i]
	end
	for _, piece in order do
		tween(piece, 0.12, { GroupTransparency = 1, Size = UDim2.fromOffset(0, ctx.size.Y) }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		task.wait(0.04)
	end
	task.wait(0.15)
	cleanup(pieces)
end

-- Kira: a white flash, a fireball from the middle, the screen blown apart.
Transitions.Explosion = function(ctx: Context)
	local card = ctx.card
	local centre = ctx.size / 2
	-- Wind-up shake.
	local origin = card.Position
	for i = 1, 6 do
		card.Position = origin + UDim2.fromOffset(ctx.random:NextInteger(-4, 4) * i / 3, ctx.random:NextInteger(-4, 4) * i / 3)
		task.wait(0.04)
	end
	card.Position = origin
	ctx.sfx("Explosion")
	local pieces = cutCard(ctx, grid(ctx.size, 6, 4), 60)
	card.Visible = false
	local flash = fill(ctx.gui, "Flash", WHITE, 0, 80)
	local ball = fill(ctx.gui, "Fireball", Color3.fromRGB(255, 170, 40), 0, 75)
	ball.AnchorPoint = Vector2.new(0.5, 0.5)
	ball.Position = UDim2.fromScale(0.5, 0.5)
	ball.Size = UDim2.fromOffset(20, 20)
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = ball
	local core = fill(ball, "Core", Color3.fromRGB(255, 245, 200), 0, 76)
	core.AnchorPoint = Vector2.new(0.5, 0.5)
	core.Position = UDim2.fromScale(0.5, 0.5)
	core.Size = UDim2.fromScale(0.55, 0.55)
	corner:Clone().Parent = core
	ctx.impact()
	tween(flash, 0.25, { BackgroundTransparency = 1 })
	local big = ctx.size.Magnitude * 0.9
	tween(ball, 0.55, { Size = UDim2.fromOffset(big, big), BackgroundTransparency = 1 }, Enum.EasingStyle.Quart)
	tween(core, 0.45, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
	scatter(ctx, pieces, centre, ctx.size.Y * 1.6, 1.1)
	cleanup(pieces)
	flash:Destroy()
	ball:Destroy()
end

Opening.Transitions = Transitions

------------------------------------------------------------------------------
-- The running opening

export type Handle = {
	-- Asset ids to finish loading before the reveal (the title art). Call once.
	preload: (ids: { string }) -> (),
	-- True until the title is revealed. The title holds its intro while true.
	covering: () -> boolean,
	-- Yields until the opening has fully finished and removed itself.
	wait: () -> (),
	-- Removes the opening at once (test hooks, skip-title).
	cancel: () -> (),
	-- Fades the villain theme out over `seconds` and removes it.
	stopTheme: (seconds: number?) -> (),
	villain: VillainId,
}

local current: Handle? = nil

-- The opening started by Boot, if any.
function Opening.current(): Handle?
	return current
end

-- Shows the black screen at once and runs the opening in the background.
-- Calling it again returns the opening already running.
function Opening.start(playerGui: Instance?, villain: VillainId?): Handle
	local existing = current
	if existing then
		return existing
	end
	local config = Opening.CONFIG
	local random = Random.new()
	local chosen: VillainId = villain or Opening.pick(random)
	local entry = config.villains[chosen]
	local parentGui = playerGui or Players.LocalPlayer:WaitForChild("PlayerGui")

	local gui = Instance.new("ScreenGui")
	gui.Name = "PBA_Opening"
	gui.DisplayOrder = 1000
	gui.IgnoreGuiInset = true
	gui.ScreenInsets = Enum.ScreenInsets.None
	gui.ResetOnSpawn = false
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	-- Full-screen black card; a button so clicks don't reach the title below.
	local card = Instance.new("TextButton")
	card.Name = "Card"
	card.Text = ""
	card.AutoButtonColor = false
	card.BackgroundColor3 = BLACK
	card.BorderSizePixel = 0
	card.Size = UDim2.fromScale(1, 1)
	card.ZIndex = 1
	card.Parent = gui

	-- 640 x 360 canvas fitted inside the screen.
	local canvas = Instance.new("Frame")
	canvas.Name = "Canvas"
	canvas.AnchorPoint = Vector2.new(0.5, 0.5)
	canvas.Position = UDim2.fromScale(0.5, 0.5)
	canvas.Size = UDim2.fromOffset(CANVAS_WIDTH, CANVAS_HEIGHT)
	canvas.BackgroundTransparency = 1
	canvas.ZIndex = 2
	canvas.Parent = card
	local canvasScale = Instance.new("UIScale")
	canvasScale.Parent = canvas
	local function refit()
		local size = gui.AbsoluteSize
		if size.X > 0 and size.Y > 0 then
			canvasScale.Scale = math.min(size.X / CANVAS_WIDTH, size.Y / CANVAS_HEIGHT)
		end
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(refit)

	-- The sun: a holder that shrinks back, the sharp art and the blurred copy.
	local sunHolder = Instance.new("Frame")
	sunHolder.Name = "Sun"
	sunHolder.AnchorPoint = Vector2.new(0.5, 0.5)
	sunHolder.Position = UDim2.fromScale(0.5, 0.5)
	sunHolder.Size = UDim2.fromOffset(config.sun.size, config.sun.size)
	sunHolder.BackgroundTransparency = 1
	sunHolder.ZIndex = 3
	sunHolder.Parent = canvas
	local sunScale = Instance.new("UIScale")
	sunScale.Parent = sunHolder

	local function sunImage(name: string, id: string, size: number, resample: Enum.ResamplerMode): ImageLabel
		local image = Instance.new("ImageLabel")
		image.Name = name
		image.AnchorPoint = Vector2.new(0.5, 0.5)
		image.Position = UDim2.fromScale(0.5, 0.5)
		image.Size = UDim2.fromScale(size, size)
		image.BackgroundTransparency = 1
		image.Image = id
		image.ImageTransparency = 1
		image.ResampleMode = resample
		image.ZIndex = 3
		image.Parent = sunHolder
		return image
	end
	local sharp = sunImage("Sharp", config.images.sun, 1, Enum.ResamplerMode.Pixelated)
	-- The blurred art has padding around it for the glow: 160 px for 96 px of sun.
	local blur = sunImage("Blur", config.images.sunBlur, 160 / 96, Enum.ResamplerMode.Default)
	-- Without art, a plain white disc stands in so the screen still shows life.
	if not isSet(config.images.sun) then
		sharp.BackgroundColor3 = WHITE
		sharp.BackgroundTransparency = 1
		sharp.Size = UDim2.fromScale(0.6, 0.6)
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0.5, 0)
		corner.Parent = sharp
	end

	local presents = Instance.new("TextLabel")
	presents.Name = "Presents"
	presents.AnchorPoint = Vector2.new(0.5, 0.5)
	presents.Position = UDim2.fromScale(0.5, 0.5)
	presents.Size = UDim2.fromOffset(CANVAS_WIDTH, 48)
	presents.BackgroundTransparency = 1
	presents.FontFace = FONT
	presents.Text = config.presents.text
	presents.TextSize = config.presents.textSize
	presents.TextColor3 = WHITE
	presents.TextTransparency = 1
	presents.ZIndex = 5
	presents.Parent = canvas
	local presentsScale = Instance.new("UIScale")
	presentsScale.Parent = presents

	local audio = Instance.new("Folder")
	audio.Name = "PBA_OpeningAudio"
	audio.Parent = SoundService

	gui.Parent = parentGui
	refit()

	local state = {
		covering = true,
		finished = false,
		cancelled = false,
		skipped = false,
		transitioning = false,
		preloadIds = nil :: { string }?,
	}
	local finishedEvent = Instance.new("BindableEvent")
	local connections: { RBXScriptConnection } = {}
	local theme: Sound? = nil
	local quote: Sound? = nil

	local spinning = 0
	table.insert(
		connections,
		RunService.RenderStepped:Connect(function(dt: number)
			spinning = (spinning + dt * config.sun.degreesPerSecond) % 360
			sharp.Rotation = spinning
			blur.Rotation = spinning
		end)
	)

	local function startTheme()
		if theme or state.cancelled then
			return
		end
		local sound = newSound("Theme", entry.theme, config.themeVolume, audio)
		if sound then
			sound.Looped = true
			if entry.themeStart > 0 then
				sound.TimePosition = entry.themeStart
				-- Loop back to the start time, not the top of the track.
				pcall(function()
					sound.PlaybackRegionsEnabled = true
					sound.LoopRegion = NumberRange.new(entry.themeStart, 60 * 60)
				end)
			end
			sound:Play()
			theme = sound
		end
	end

	local function finish()
		if state.finished then
			return
		end
		state.finished = true
		state.covering = false
		for _, connection in connections do
			connection:Disconnect()
		end
		if quote then
			quote:Stop()
		end
		gui:Destroy()
		finishedEvent:Fire()
	end

	local function sfx(id: SfxId)
		local sound = newSound(`Sfx_{id}`, config.sfx[id], config.sfxVolume, audio)
		if sound then
			sound.PlayOnRemove = false
			sound:Play()
			sound.Ended:Once(function()
				sound:Destroy()
			end)
		end
	end

	local function impact()
		state.covering = false
		startTheme()
	end

	-- Waits up to `seconds` for `ready()`, checking every frame. Returns early
	-- once the opening is cancelled or skipped.
	local function waitFor(seconds: number, ready: (() -> boolean)?)
		local started = os.clock()
		while os.clock() - started < seconds do
			if state.cancelled or state.skipped or (ready and ready()) then
				return
			end
			task.wait()
		end
	end

	local function skip()
		if state.skipped or state.finished or state.transitioning then
			return
		end
		state.skipped = true
		if quote then
			quote:Stop()
		end
		impact()
		tween(card, config.skipFadeSeconds, { BackgroundTransparency = 1 }, Enum.EasingStyle.Linear)
		tween(sharp, config.skipFadeSeconds, { ImageTransparency = 1 }, Enum.EasingStyle.Linear)
		tween(blur, config.skipFadeSeconds, { ImageTransparency = 1 }, Enum.EasingStyle.Linear)
		tween(presents, config.skipFadeSeconds, { TextTransparency = 1 }, Enum.EasingStyle.Linear)
		task.delay(config.skipFadeSeconds, finish)
	end

	local loaded = false

	local function run()
		local started = os.clock()
		-- Load our own art and sounds first, the title art once it is handed over.
		task.spawn(function()
			pcall(function()
				ContentProvider:PreloadAsync(Opening.ownAssets(chosen))
			end)
			if not game:IsLoaded() then
				game.Loaded:Wait()
			end
			while state.preloadIds == nil and not state.cancelled do
				task.wait()
			end
			local ids = state.preloadIds
			if ids and #ids > 0 then
				pcall(function()
					ContentProvider:PreloadAsync(ids)
				end)
			end
			loaded = true
		end)

		waitFor(config.sun.appearDelay)
		if state.cancelled then
			return
		end
		if isSet(config.images.sun) then
			tween(sharp, config.sun.fadeSeconds, { ImageTransparency = 0 }, Enum.EasingStyle.Linear)
		else
			tween(sharp, config.sun.fadeSeconds, { BackgroundTransparency = 0 }, Enum.EasingStyle.Linear)
		end
		local sunShown = os.clock()
		waitFor(config.sun.maxSeconds - (sunShown - started), function()
			return loaded and os.clock() - sunShown >= config.sun.minSeconds
		end)
		if state.cancelled then
			return
		end

		-- Loaded: from here a click or key skips to the title.
		if config.skippable then
			table.insert(
				connections,
				UserInputService.InputBegan:Connect(function(input: InputObject)
					local kind = input.UserInputType
					if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch or SKIP_KEYS[input.KeyCode] then
						skip()
					end
				end)
			)
		end

		-- The sun moves into the background.
		local recede = config.recede
		tween(sunScale, recede.seconds, { Scale = recede.scale }, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
		local hasBlur = isSet(config.images.sunBlur)
		local sharpGoal = if hasBlur then 1 else recede.transparency
		tween(sharp, recede.seconds, {
			ImageColor3 = recede.tint,
			ImageTransparency = sharpGoal,
			BackgroundColor3 = recede.tint,
			BackgroundTransparency = if isSet(config.images.sun) then 1 else sharpGoal,
		}, Enum.EasingStyle.Sine)
		if hasBlur then
			blur.ImageColor3 = WHITE
			tween(blur, recede.seconds, { ImageColor3 = recede.tint, ImageTransparency = recede.transparency }, Enum.EasingStyle.Sine)
		end

		waitFor(config.presents.delay)
		if state.cancelled or state.skipped then
			return
		end

		-- "THE GOLDEN SUN PRESENTS" fades in and grows; the quote plays with it.
		local p = config.presents
		tween(presents, p.fadeSeconds, { TextTransparency = 0 }, Enum.EasingStyle.Sine)
		tween(presentsScale, p.growSeconds, { Scale = p.growTo }, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		quote = newSound("Quote", entry.quote, config.voiceVolume, audio)
		local voice = quote
		if voice then
			local ended = false
			voice.Ended:Once(function()
				ended = true
			end)
			voice:Play()
			-- Wait for the line to finish; TimeLength stays 0 if it never loaded.
			waitFor(0.5, function()
				return voice.TimeLength > 0
			end)
			local length = if voice.TimeLength > 0 then voice.TimeLength + 0.5 else p.holdSeconds
			waitFor(length, function()
				return ended
			end)
			waitFor(p.afterQuote)
		else
			waitFor(p.holdSeconds)
		end
		if state.cancelled or state.skipped then
			return
		end

		state.transitioning = true
		local transition = Transitions[entry.effect]
		local ok, err = pcall(transition, {
			gui = gui,
			card = card,
			sfx = sfx,
			impact = impact,
			size = gui.AbsoluteSize,
			random = random,
		})
		if not ok then
			warn("[Opening] transition failed:", err)
		end
		impact()
	end

	local handle: Handle
	handle = {
		villain = chosen,
		preload = function(ids: { string })
			if state.preloadIds == nil then
				state.preloadIds = ids
			end
		end,
		covering = function(): boolean
			return state.covering
		end,
		wait = function()
			if not state.finished then
				finishedEvent.Event:Wait()
			end
		end,
		cancel = function()
			state.cancelled = true
			finish()
		end,
		stopTheme = function(seconds: number?)
			local sound = theme
			theme = nil
			if sound then
				local fade = seconds or 0
				if fade > 0 then
					tween(sound, fade, { Volume = 0 }, Enum.EasingStyle.Linear).Completed:Once(function()
						sound:Destroy()
					end)
				else
					sound:Destroy()
				end
			end
		end,
	}
	current = handle

	task.spawn(function()
		local ok, err = pcall(run)
		if not ok then
			warn("[Opening] failed:", err)
		end
		-- Skips finish themselves after their fade.
		if not state.skipped then
			finish()
		end
	end)

	return handle
end

return Opening
