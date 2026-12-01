--!strict
-- The opening: what a player sees from the moment they join until the title
-- screen is revealed.
--
--   1. Black screen. CONFIG.sun.appearDelay later a white pixel sun fades in
--      and spins while the game and the title art load.
--   2. Loaded: the sun greys out, blurs (crossfade to a pre-blurred copy) and
--      sinks back. "THE GOLDEN SUN PRESENTS" fades in on top and slowly grows
--      to CONFIG.presents.growTo while the sun behind it keeps shrinking and
--      slows its spin.
--   3. One villain is picked at random. Their quote plays as the text fades
--      in; when it ends their transition breaks the black card apart and
--      reveals the title screen underneath, and their theme starts.
--
-- Villains and their transitions (Transitions below):
--   DioPart1  Freeze: the screen ices over, then shatters 1.4 s into the
--             freeze sound
--   Kars      Slice: his theme starts, 12 pixel slashes cut the screen in one
--             of five patterns, the screen dims halfway, and it breaks apart
--             on the theme's beat drop
--   DioPart3  TimeStop: Za Warudo; a pale ring spreads, colours invert, and
--             when time resumes the screen is gone
--   Diavolo   TimeErase: crimson pixel haze, afterimages, erased in strips
--   Kira      Explosion: the detonator clicks before his quote, then a pixel
--             fireball blows the screen apart
-- Everything drawn in a transition sits on a pixel grid (Pixels below): one
-- block is one native pixel of the 320 x 180 game screen.
--
-- Themes start partway into the song the first time (startAt), then the
-- whole song loops with a crossfade. Their volume eases from full to 80% over 3 s and to 50% by 10 s,
-- then holds (CONFIG.themeEnvelope).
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
export type SfxId =
	"Freeze"
	| "Shatter"
	| "Slash1"
	| "Slash2"
	| "Slash3"
	| "Slash4"
	| "Slash5"
	| "Detonate"
	| "Explosion"
	| "TimeStop"
	| "TimeErase"

export type Villain = {
	-- Voice line, played as the title text fades in.
	quote: string,
	-- Played just before the quote (Kira's detonator), or nil.
	beforeQuote: SfxId?,
	-- Title music: the whole song with its silent ending trimmed off.
	theme: string,
	-- Seconds into the song where it starts the first time.
	startAt: number,
	-- Seconds into the song each loop after that starts from (skips silence
	-- at the very top). Loops crossfade into each other.
	loopFrom: number,
	-- Seconds the theme fades in over the first time it starts.
	fadeIn: number,
	effect: Effect,
}

local UNSET = "rbxassetid://0"

local Opening = {}

Opening.CONFIG = {
	-- Image ids owned by the PBA group 245426840.
	images = {
		sun = "rbxassetid://81755325295270", -- opening_sun_v3.png 96 x 96, white on transparent
		sunBlur = "rbxassetid://110151723497701", -- opening_sun_blur_v2.png 160 x 160, pre-blurred copy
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
		-- While the title text shows, the sun keeps shrinking to this scale
		-- and its spin slows to this fraction of full speed.
		backScale = 0.55,
		backSpin = 0.3,
	},

	presents = {
		text = "THE GOLDEN SUN PRESENTS",
		textSize = 24,
		-- Starts this long after the sun begins to recede.
		delay = 0.4,
		fadeSeconds = 1.0,
		-- Grows slowly from 1 to growTo, like a title card coming toward you.
		growTo = 1.25,
		growSeconds = 6,
		-- Wait before the transition when there is no quote to play.
		holdSeconds = 3,
		-- Pause between the end of the quote and the transition.
		afterQuote = 0.15,
		-- Pause between Kira's detonator click and his quote.
		afterBeforeQuote = 0.35,
	},

	-- Volume of quotes and effects, and of the theme at its loudest.
	voiceVolume = 0.9,
	sfxVolume = 0.7,
	themeVolume = 0.6,

	-- Theme loudness against seconds since it started: { seconds, fraction }.
	-- Eases linearly between points and holds the last one.
	themeEnvelope = { { 0, 1 }, { 3, 0.8 }, { 10, 0.5 } },
	-- Seconds the end of each loop overlaps the start of the next.
	themeCrossfade = 2,

	villains = {
		DioPart1 = {
			quote = "rbxassetid://107767120961295",
			theme = "rbxassetid://101201903280423", -- theme_dio_full.mp3: Dio's World, ends at 5:15
			startAt = 221, -- 3:41, fading in to full by 3:42
			loopFrom = 0.5,
			fadeIn = 1,
			effect = "Freeze",
		},
		Kars = {
			quote = "rbxassetid://95409587566702",
			theme = "rbxassetid://137575360991650", -- theme_kars.mp3: Awaken, ends at 3:17
			startAt = 0, -- from the top, under the slashes
			loopFrom = 0.7,
			fadeIn = 0,
			effect = "Slice",
		},
		DioPart3 = {
			quote = "rbxassetid://125317518049723",
			theme = "rbxassetid://101201903280423", -- theme_dio_full.mp3
			startAt = 221,
			loopFrom = 0.5,
			fadeIn = 1,
			effect = "TimeStop",
		},
		Diavolo = {
			quote = "rbxassetid://73379723649169",
			theme = "rbxassetid://139086474066800", -- theme_diavolo_full.mp3: ends at 1:49
			startAt = 83, -- 1:23
			loopFrom = 0.5,
			fadeIn = 0,
			effect = "TimeErase",
		},
		Kira = {
			quote = "rbxassetid://107568123014613",
			beforeQuote = "Detonate",
			theme = UNSET, -- theme_kira_full.mp3 (upload 97719476479267 was rejected by moderation): Killer, ends at 2:58
			startAt = 132, -- 2:12
			loopFrom = 0,
			fadeIn = 0,
			effect = "Explosion",
		},
	} :: { [VillainId]: Villain },

	-- Transition sound effects, cut from the clips in opening\Opening Sound Effects.
	sfx = {
		Freeze = "rbxassetid://97611014269727", -- opening_freeze.mp3, ice creeping over the screen
		Shatter = "rbxassetid://112065154358658", -- opening_shatter.mp3, the first of the two shatters
		Slash1 = "rbxassetid://97226676290964", -- opening_slash1-5.mp3, one picked per slash
		Slash2 = "rbxassetid://84346586189512",
		Slash3 = "rbxassetid://75462821715777",
		Slash4 = "rbxassetid://77764336767419",
		Slash5 = "rbxassetid://92586644296110",
		Detonate = "rbxassetid://104327847953622", -- opening_detonate.mp3, Killer Queen's button
		Explosion = "rbxassetid://117497005776360", -- opening_explosion.mp3
		TimeStop = "rbxassetid://77415787422107", -- opening_timestop.mp3, Za Warudo stop and resume
		TimeErase = "rbxassetid://107555130871676", -- opening_timeerase.mp3, faded out by 1.5 s
	} :: { [SfxId]: string },

	freeze = {
		-- Seconds into the freeze sound that the screen shatters.
		shatterAt = 1.4,
	},

	slice = {
		slashes = 12,
		-- Seconds into Kars' theme of the beat drop, when the screen breaks.
		beatDrop = 3.35,
		-- Seconds each slash takes to cross the screen.
		drawSeconds = 0.07,
		-- From halfway to the drop the trails and the black fade to these.
		trailTransparency = 0.45,
		cardTransparency = 0.45,
	},

	timeStop = {
		-- Seconds into the Za Warudo sound that time resumes.
		resumeAt = 2.1,
	},

	-- Click, tap or a confirm key after loading skips to the title.
	skippable = true,
	skipFadeSeconds = 0.3,
}

Opening.VILLAINS = { "DioPart1", "Kars", "DioPart3", "Diavolo", "Kira" } :: { VillainId }

local SLASH_SFX: { SfxId } = { "Slash1", "Slash2", "Slash3", "Slash4", "Slash5" }

-- Kars' five slash patterns: twelve cuts each, as screen fractions
-- { x1, y1, x2, y2 }. Every cut runs past the screen edges.
local SLASH_PATTERNS: { { { number } } } = {
	-- Star burst through the middle.
	{
		{ -0.1, 0.1, 1.1, 0.9 }, { -0.1, 0.9, 1.1, 0.1 }, { 0.5, -0.1, 0.5, 1.1 }, { -0.1, 0.5, 1.1, 0.5 },
		{ 0.2, -0.1, 0.8, 1.1 }, { 0.8, -0.1, 0.2, 1.1 }, { -0.1, 0.3, 1.1, 0.7 }, { -0.1, 0.7, 1.1, 0.3 },
		{ 0.05, -0.1, 0.65, 1.1 }, { 0.95, -0.1, 0.35, 1.1 }, { -0.1, 0.2, 1.1, 0.55 }, { -0.1, 0.8, 1.1, 0.45 },
	},
	-- Falling diagonals, left to right.
	{
		{ -0.1, 0.0, 0.4, 1.1 }, { 0.0, -0.1, 0.55, 1.1 }, { 0.15, -0.1, 0.7, 1.1 }, { 0.3, -0.1, 0.85, 1.1 },
		{ 0.45, -0.1, 1.0, 1.1 }, { 0.6, -0.1, 1.1, 0.95 }, { 1.1, 0.1, -0.1, 0.35 }, { 1.1, 0.35, -0.1, 0.6 },
		{ 1.1, 0.6, -0.1, 0.85 }, { -0.1, 0.45, 1.1, 0.15 }, { 0.75, -0.1, 1.1, 0.5 }, { -0.1, 0.65, 0.35, 1.1 },
	},
	-- An X, then a cage of crossing cuts.
	{
		{ -0.1, -0.1, 1.1, 1.1 }, { 1.1, -0.1, -0.1, 1.1 }, { -0.1, 0.25, 1.1, 0.25 }, { -0.1, 0.75, 1.1, 0.75 },
		{ 0.25, -0.1, 0.25, 1.1 }, { 0.75, -0.1, 0.75, 1.1 }, { -0.1, 0.5, 0.5, -0.1 }, { 0.5, 1.1, 1.1, 0.5 },
		{ 0.5, -0.1, 1.1, 0.5 }, { -0.1, 0.5, 0.5, 1.1 }, { 0.1, -0.1, 0.9, 1.1 }, { 0.9, -0.1, 0.1, 1.1 },
	},
	-- Wide horizontal sweeps with a few sharp verticals.
	{
		{ -0.1, 0.12, 1.1, 0.2 }, { 1.1, 0.3, -0.1, 0.24 }, { -0.1, 0.4, 1.1, 0.46 }, { 1.1, 0.58, -0.1, 0.52 },
		{ -0.1, 0.7, 1.1, 0.78 }, { 1.1, 0.9, -0.1, 0.84 }, { 0.3, -0.1, 0.38, 1.1 }, { 0.62, 1.1, 0.7, -0.1 },
		{ 0.15, -0.1, 0.85, 1.1 }, { 0.85, -0.1, 0.15, 1.1 }, { 0.48, -0.1, 0.52, 1.1 }, { -0.1, 0.5, 1.1, 0.5 },
	},
	-- Scattered, every angle.
	{
		{ -0.1, 0.62, 0.72, -0.1 }, { 0.28, 1.1, 1.1, 0.18 }, { 0.12, -0.1, 0.92, 1.1 }, { -0.1, 0.38, 1.1, 0.68 },
		{ 0.55, -0.1, 0.25, 1.1 }, { 1.1, 0.42, -0.1, 0.92 }, { 0.82, -0.1, 0.62, 1.1 }, { -0.1, 0.08, 0.6, 1.1 },
		{ 1.1, 0.05, 0.05, 0.55 }, { 0.38, -0.1, 1.1, 0.88 }, { -0.1, 0.82, 1.1, 0.32 }, { 0.68, 1.1, -0.1, 0.25 },
	},
}
Opening.SLASH_PATTERNS = SLASH_PATTERNS

local CANVAS_WIDTH, CANVAS_HEIGHT = 640, 360
-- The game's native screen is 180 pixels tall: one block is one of those.
local NATIVE_HEIGHT = 180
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
	local seen: { [string]: boolean } = {}
	local function add(id: string?)
		if isSet(id) and not seen[id :: string] then
			seen[id :: string] = true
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

-- Theme loudness (0..1 of themeVolume) `seconds` after the theme started.
function Opening.themeLevel(seconds: number): number
	local points = Opening.CONFIG.themeEnvelope
	if seconds <= points[1][1] then
		return points[1][2]
	end
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		if seconds <= b[1] then
			local t = (seconds - a[1]) / (b[1] - a[1])
			return a[2] + (b[2] - a[2]) * t
		end
	end
	return points[#points][2]
end

------------------------------------------------------------------------------
-- Small helpers

local function tween(instance: Instance, seconds: number, goal: { [string]: any }, style: Enum.EasingStyle?, direction: Enum.EasingDirection?): Tween
	local made = TweenService:Create(instance, TweenInfo.new(seconds, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out), goal)
	made:Play()
	return made
end

local function block(parent: Instance, name: string, x: number, y: number, w: number, h: number, color: Color3, transparency: number, z: number): Frame
	local frame = Instance.new("Frame")
	frame.Name = name
	frame.BackgroundColor3 = color
	frame.BackgroundTransparency = transparency
	frame.BorderSizePixel = 0
	frame.Position = UDim2.fromOffset(x, y)
	frame.Size = UDim2.fromOffset(w, h)
	frame.ZIndex = z
	frame.Parent = parent
	return frame
end

local function fill(parent: Instance, name: string, color: Color3, transparency: number, z: number): Frame
	local frame = block(parent, name, 0, 0, 0, 0, color, transparency, z)
	frame.Size = UDim2.fromScale(1, 1)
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

local function cleanup(items: { Instance })
	for _, item in items do
		item:Destroy()
	end
end

------------------------------------------------------------------------------
-- Pixels: everything a transition draws snaps to a grid of square blocks.

export type Pixels = {
	-- Screen pixels per block.
	size: number,
	columns: number,
	rows: number,
	snap: (v: number) -> number,
	-- A straight line of blocks from a to b (screen pixels). Runs of blocks in
	-- the same row or column merge into one frame. Returned in drawing order.
	line: (parent: Instance, a: Vector2, b: Vector2, color: Color3, transparency: number, z: number) -> { Frame },
	-- A filled circle of blocks centred on `centre`, one frame per row.
	disc: (parent: Instance, centre: Vector2, radius: number, color: Color3, transparency: number, z: number) -> { Frame },
}

local function newPixels(screen: Vector2): Pixels
	local size = math.max(2, math.floor(screen.Y / NATIVE_HEIGHT))
	local function snap(v: number): number
		return math.floor(v / size + 0.5) * size
	end
	local pixels = {} :: Pixels
	pixels.size = size
	pixels.columns = math.ceil(screen.X / size)
	pixels.rows = math.ceil(screen.Y / size)
	pixels.snap = snap

	pixels.line = function(parent, a, b, color, transparency, z)
		local frames: { Frame } = {}
		local x0, y0 = math.floor(a.X / size), math.floor(a.Y / size)
		local x1, y1 = math.floor(b.X / size), math.floor(b.Y / size)
		local dx, dy = math.abs(x1 - x0), math.abs(y1 - y0)
		local sx = if x0 < x1 then 1 else -1
		local sy = if y0 < y1 then 1 else -1
		local steep = dy > dx
		-- Bresenham, collecting runs along the main axis.
		local err = dx - dy
		local x, y = x0, y0
		local runX, runY, runLength = x, y, 1
		local function flush()
			local rx, ry, rw, rh
			if steep then
				rx, rw = runX, 1
				ry = if sy > 0 then runY else runY - runLength + 1
				rh = runLength
			else
				ry, rh = runY, 1
				rx = if sx > 0 then runX else runX - runLength + 1
				rw = runLength
			end
			table.insert(frames, block(parent, "Px", rx * size, ry * size, rw * size, rh * size, color, transparency, z))
		end
		while x ~= x1 or y ~= y1 do
			local e2 = 2 * err
			local nx, ny = x, y
			if e2 > -dy then
				err -= dy
				nx += sx
			end
			if e2 < dx then
				err += dx
				ny += sy
			end
			local sameRun = if steep then nx == x else ny == y
			x, y = nx, ny
			if sameRun then
				runLength += 1
			else
				flush()
				runX, runY, runLength = x, y, 1
			end
		end
		flush()
		return frames
	end

	pixels.disc = function(parent, centre, radius, color, transparency, z)
		local frames: { Frame } = {}
		local r = math.max(1, math.floor(radius / size))
		local cx, cy = math.floor(centre.X / size), math.floor(centre.Y / size)
		for row = -r, r do
			local half = math.floor(math.sqrt(r * r - row * row) + 0.5)
			table.insert(frames, block(parent, "Px", (cx - half) * size, (cy + row) * size, (2 * half + 1) * size, size, color, transparency, z))
		end
		return frames
	end

	return pixels
end

------------------------------------------------------------------------------
-- Transitions
--
-- Each one gets the card (a full-screen black button holding the sun and the
-- text, drawn above the title), the gui it sits in, and a context to play
-- sounds, start the theme and say when the title shows through. It yields
-- until it has finished; the card is destroyed afterwards either way.

export type Context = {
	gui: ScreenGui,
	card: TextButton,
	-- Plays a transition sound effect (no-op when unset).
	sfx: (id: SfxId) -> (),
	-- Starts the villain's theme now (no-op if it already started).
	theme: () -> (),
	-- Seconds the theme has been playing, or nil when it has none.
	themeTime: () -> number?,
	-- The moment the title shows through: ends `covering`, starts the theme.
	impact: () -> (),
	size: Vector2,
	random: Random,
	pixels: Pixels,
}

-- Copies of the card cut into rectangles of whole blocks. Each piece is a
-- CanvasGroup so it clips its copy and can still fade.
local function cutCard(ctx: Context, columns: number, rows: number, z: number): { CanvasGroup }
	local px = ctx.pixels
	local pieces: { CanvasGroup } = {}
	local snapshot = ctx.card:Clone()
	snapshot.Position = UDim2.fromOffset(0, 0)
	local w = math.ceil(px.columns / columns) * px.size
	local h = math.ceil(px.rows / rows) * px.size
	for row = 0, rows - 1 do
		for column = 0, columns - 1 do
			local x, y = column * w, row * h
			local group = Instance.new("CanvasGroup")
			group.Name = "Piece"
			group.BackgroundTransparency = 1
			group.BorderSizePixel = 0
			group.Position = UDim2.fromOffset(x, y)
			group.Size = UDim2.fromOffset(w, h)
			group.ZIndex = z
			local copy = snapshot:Clone()
			copy.Size = UDim2.fromOffset(ctx.size.X, ctx.size.Y)
			copy.Position = UDim2.fromOffset(-x, -y)
			copy.Parent = group
			group.Parent = ctx.gui
			table.insert(pieces, group)
		end
	end
	snapshot:Destroy()
	return pieces
end

-- Sends each piece flying from `origin` with gravity and a fade. Positions
-- stay on the block grid and pieces never rotate, so it reads as pixel art.
local function scatter(ctx: Context, pieces: { CanvasGroup }, origin: Vector2, speed: number, seconds: number)
	local rng = ctx.random
	local snap = ctx.pixels.snap
	local motion = {}
	for _, piece in pieces do
		local at = Vector2.new(piece.Position.X.Offset, piece.Position.Y.Offset) + piece.AbsoluteSize / 2
		local away = at - origin
		local direction = if away.Magnitude > 1 then away.Unit else Vector2.new(rng:NextNumber(-1, 1), -1).Unit
		table.insert(motion, {
			piece = piece,
			at = Vector2.new(piece.Position.X.Offset, piece.Position.Y.Offset),
			velocity = direction * speed * rng:NextNumber(0.6, 1.3) + Vector2.new(rng:NextNumber(-60, 60), rng:NextNumber(-220, -40)),
		})
	end
	local gravity = ctx.size.Y * 2.4
	local elapsed = 0
	while elapsed < seconds do
		local dt = RunService.RenderStepped:Wait()
		elapsed += dt
		-- Fades in steps of a quarter, like a palette fade.
		local fade = math.clamp((elapsed / seconds - 0.4) / 0.6, 0, 1)
		fade = math.floor(fade * 4) / 4
		for _, m in motion do
			m.velocity += Vector2.new(0, gravity * dt)
			m.at += m.velocity * dt
			m.piece.Position = UDim2.fromOffset(snap(m.at.X), snap(m.at.Y))
			m.piece.GroupTransparency = fade
		end
	end
end

-- Grows a pixel disc from `from` to `to` radius in block steps.
local function growDisc(ctx: Context, parent: Instance, centre: Vector2, from: number, to: number, seconds: number, color: Color3, transparency: number, z: number): { Frame }
	local frames: { Frame } = {}
	local started = os.clock()
	while true do
		local t = math.clamp((os.clock() - started) / seconds, 0, 1)
		local eased = TweenService:GetValue(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		cleanup(frames)
		frames = ctx.pixels.disc(parent, centre, from + (to - from) * eased, color, transparency, z)
		if t >= 1 then
			return frames
		end
		task.wait(0.03)
	end
end

local Transitions: { [Effect]: (ctx: Context) -> () } = {}

-- Part 1 Dio: the screen freezes over in blue pixel frost and cracks, then
-- shatters exactly CONFIG.freeze.shatterAt into the freeze sound.
Transitions.Freeze = function(ctx: Context)
	local card = ctx.card
	local px = ctx.pixels
	local rng = ctx.random
	local started = os.clock()
	ctx.sfx("Freeze")
	local shatterAt = Opening.CONFIG.freeze.shatterAt

	local ice = fill(card, "Ice", Color3.fromRGB(70, 140, 230), 1, 40)
	tween(ice, shatterAt, { BackgroundTransparency = 0.5 }, Enum.EasingStyle.Sine)

	-- Frost: coarse blocks creep in from the edges toward the middle.
	local cell = px.size * 6
	local columns, rows = math.ceil(ctx.size.X / cell), math.ceil(ctx.size.Y / cell)
	local frost: { { at: number, x: number, y: number } } = {}
	for row = 0, rows - 1 do
		for column = 0, columns - 1 do
			local edge = math.min(column, columns - 1 - column, row, rows - 1 - row) / math.max(1, math.min(columns, rows) / 2)
			table.insert(frost, { at = edge * 0.9 + rng:NextNumber(0, 0.25), x = column * cell, y = row * cell })
		end
	end
	table.sort(frost, function(a, b)
		return a.at < b.at
	end)
	local shades = { Color3.fromRGB(200, 235, 255), Color3.fromRGB(150, 205, 255), Color3.fromRGB(235, 250, 255) }
	local nextFrost = 1
	local cracksStarted = false
	local centre = ctx.size / 2
	while os.clock() - started < shatterAt do
		local progress = (os.clock() - started) / shatterAt
		while nextFrost <= #frost and frost[nextFrost].at <= progress do
			local f = frost[nextFrost]
			block(card, "Frost", f.x, f.y, cell, cell, shades[rng:NextInteger(1, #shades)], rng:NextNumber(0.45, 0.8), 41)
			nextFrost += 1
		end
		if not cracksStarted and progress >= 0.45 then
			cracksStarted = true
			-- Cracks: jagged pixel lines spreading from the middle.
			for i = 1, 12 do
				local heading = math.rad((i / 12) * 360 + rng:NextNumber(-12, 12))
				task.spawn(function()
					local from = centre
					for _ = 1, 3 do
						heading += math.rad(rng:NextNumber(-25, 25))
						local to = from + Vector2.new(math.cos(heading), math.sin(heading)) * ctx.size.Magnitude * rng:NextNumber(0.08, 0.18)
						px.line(card, from, to, WHITE, 0, 42)
						from = to
						task.wait(0.06)
					end
				end)
			end
		end
		task.wait()
	end
	ctx.sfx("Shatter")
	local pieces = cutCard(ctx, 8, 5, 60)
	card.Visible = false
	ctx.impact()
	scatter(ctx, pieces, centre, ctx.size.Y * 0.9, 1.3)
	cleanup(pieces)
end

-- Kars: his theme starts and twelve pixel slashes cut the screen, each with
-- one of the slash sounds, leaving white trails. Halfway to the beat drop the
-- trails and the black start to fade; on the drop the screen breaks apart.
Transitions.Slice = function(ctx: Context)
	local card = ctx.card
	local px = ctx.pixels
	local rng = ctx.random
	local config = Opening.CONFIG.slice
	ctx.theme()
	local started = os.clock()
	-- Timed to the theme so the break lands on its beat drop; the clock takes
	-- over if the theme is missing or slow to start.
	local function now(): number
		return math.max(ctx.themeTime() or 0, os.clock() - started - 0.5)
	end

	local pattern = SLASH_PATTERNS[rng:NextInteger(1, #SLASH_PATTERNS)]
	local order = table.clone(pattern)
	for i = #order, 2, -1 do
		local j = rng:NextInteger(1, i)
		order[i], order[j] = order[j], order[i]
	end
	local count = math.min(config.slashes, #order)
	-- Slashes spread from 0.25 s to just before the drop.
	local first, last = 0.25, config.beatDrop - 0.35
	local trails: { Frame } = {}
	local lastSfx = 0
	local fading = false
	for i = 1, count do
		local at = first + (last - first) * (i - 1) / math.max(1, count - 1)
		while now() < at do
			task.wait()
		end
		local cut = order[i]
		local a = Vector2.new(cut[1] * ctx.size.X, cut[2] * ctx.size.Y)
		local b = Vector2.new(cut[3] * ctx.size.X, cut[4] * ctx.size.Y)
		local pick = rng:NextInteger(1, #SLASH_SFX)
		if pick == lastSfx then
			pick = pick % #SLASH_SFX + 1
		end
		lastSfx = pick
		ctx.sfx(SLASH_SFX[pick])
		-- Draw the slash quickly along its length, then leave it as a trail.
		local frames = px.line(card, a, b, WHITE, 0, 45)
		for _, frame in frames do
			frame.Visible = false
			table.insert(trails, frame)
		end
		task.spawn(function()
			local per = config.drawSeconds / math.max(1, #frames)
			local shown = 0
			local drawStart = os.clock()
			while shown < #frames do
				local due = math.min(#frames, math.floor((os.clock() - drawStart) / per) + 1)
				for k = shown + 1, due do
					frames[k].Visible = true
				end
				shown = due
				task.wait()
			end
		end)
		if not fading and now() >= config.beatDrop / 2 then
			fading = true
			local remaining = math.max(0.2, config.beatDrop - now())
			tween(card, remaining, { BackgroundTransparency = config.cardTransparency }, Enum.EasingStyle.Linear)
			for _, trail in trails do
				tween(trail, remaining, { BackgroundTransparency = config.trailTransparency }, Enum.EasingStyle.Linear)
			end
		end
	end
	if not fading then
		tween(card, 0.3, { BackgroundTransparency = config.cardTransparency }, Enum.EasingStyle.Linear)
	end
	-- Trails drawn after the fade began catch up with it.
	for _, trail in trails do
		if trail.BackgroundTransparency == 0 then
			tween(trail, 0.25, { BackgroundTransparency = config.trailTransparency }, Enum.EasingStyle.Linear)
		end
	end
	while now() < config.beatDrop do
		task.wait()
	end
	local pieces = cutCard(ctx, 6, 4, 60)
	card.Visible = false
	ctx.impact()
	scatter(ctx, pieces, ctx.size / 2, ctx.size.Y * 1.2, 1.1)
	cleanup(pieces)
end

-- Part 3 Dio: Za Warudo. A pale pixel ring spreads from the middle and the
-- colours invert while time is stopped; when time resumes in the sound, the
-- screen is gone.
Transitions.TimeStop = function(ctx: Context)
	local card = ctx.card
	local started = os.clock()
	ctx.sfx("TimeStop")
	local centre = ctx.size / 2
	local ring = growDisc(ctx, card, centre, ctx.pixels.size, ctx.size.Magnitude * 0.55, 0.6, Color3.fromRGB(230, 240, 200), 0, 50)
	cleanup(ring)
	-- Inverted: the card goes pale and the text and sun go dark.
	card.BackgroundColor3 = Color3.fromRGB(220, 230, 190)
	for _, item in card:GetDescendants() do
		if item:IsA("TextLabel") then
			item.TextColor3 = Color3.fromRGB(40, 10, 60)
		elseif item:IsA("ImageLabel") then
			item.ImageColor3 = Color3.fromRGB(70, 30, 90)
		end
	end
	local tint = fill(card, "Tint", Color3.fromRGB(90, 40, 140), 0.55, 1)
	tint.ZIndex = 1
	-- Stopped: hold still until the sound resumes time.
	while os.clock() - started < Opening.CONFIG.timeStop.resumeAt do
		task.wait()
	end
	-- Resumed: the stopped moment is gone, closing as a pale flash.
	card.Visible = false
	ctx.impact()
	local flash = growDisc(ctx, ctx.gui, centre, ctx.size.Magnitude * 0.55, ctx.pixels.size, 0.25, WHITE, 0.2, 80)
	cleanup(flash)
end

-- Diavolo: the screen floods with a flickering crimson pixel haze and smears
-- into afterimages, then time is erased in strips and the title is there.
Transitions.TimeErase = function(ctx: Context)
	local card = ctx.card
	local px = ctx.pixels
	local rng = ctx.random
	ctx.sfx("TimeErase")
	local cell = px.size * 6
	local columns, rows = math.ceil(ctx.size.X / cell), math.ceil(ctx.size.Y / cell)
	local haze: { Frame } = {}
	local reds = { Color3.fromRGB(150, 0, 30), Color3.fromRGB(200, 20, 50), Color3.fromRGB(90, 0, 20), Color3.fromRGB(230, 60, 90) }
	for row = 0, rows - 1 do
		for column = 0, columns - 1 do
			table.insert(haze, block(card, "Haze", column * cell, row * cell, cell, cell, reds[rng:NextInteger(1, #reds)], 1, 40))
		end
	end
	-- Afterimages: copies of the card drifting off in block steps.
	local ghosts: { CanvasGroup } = {}
	for i = 1, 3 do
		local ghost = cutCard(ctx, 1, 1, 45 + i)[1]
		ghost.GroupTransparency = 0.55 + i * 0.1
		ghost.GroupColor3 = Color3.fromRGB(255, 80, 110)
		table.insert(ghosts, ghost)
	end
	local started = os.clock()
	while os.clock() - started < 0.9 do
		local t = (os.clock() - started) / 0.9
		for _, h in haze do
			h.BackgroundTransparency = math.clamp(1 - t * 0.8 + rng:NextNumber(-0.25, 0.25), 0.15, 1)
		end
		for i, ghost in ghosts do
			ghost.Position = UDim2.fromOffset(px.snap(i * 18 * t), px.snap(-i * 6 * t))
		end
		task.wait(0.07)
	end
	cleanup(ghosts)
	local pieces = cutCard(ctx, 12, 1, 60)
	card.Visible = false
	ctx.impact()
	-- Erased in a random order, each strip blinking out.
	for i = #pieces, 2, -1 do
		local j = rng:NextInteger(1, i)
		pieces[i], pieces[j] = pieces[j], pieces[i]
	end
	for _, piece in pieces do
		piece.GroupTransparency = 0.5
		task.delay(0.05, function()
			piece.Visible = false
		end)
		task.wait(0.04)
	end
	task.wait(0.1)
	cleanup(pieces)
end

-- Kira: the screen shakes, then a pixel fireball and the explosion sound blow
-- it apart.
Transitions.Explosion = function(ctx: Context)
	local card = ctx.card
	local px = ctx.pixels
	local centre = ctx.size / 2
	for i = 1, 6 do
		card.Position = UDim2.fromOffset(ctx.random:NextInteger(-1, 1) * px.size * math.ceil(i / 2), ctx.random:NextInteger(-1, 1) * px.size * math.ceil(i / 2))
		task.wait(0.04)
	end
	card.Position = UDim2.fromOffset(0, 0)
	ctx.sfx("Explosion")
	local pieces = cutCard(ctx, 8, 5, 60)
	card.Visible = false
	ctx.impact()
	local big = ctx.size.Magnitude * 0.5
	task.spawn(function()
		local outer = growDisc(ctx, ctx.gui, centre, px.size * 3, big, 0.35, Color3.fromRGB(255, 150, 30), 0, 75)
		local inner = growDisc(ctx, ctx.gui, centre, px.size * 2, big * 0.6, 0.2, Color3.fromRGB(255, 240, 190), 0, 76)
		for step = 1, 4 do
			for _, f in outer do
				f.BackgroundTransparency = step / 4
			end
			for _, f in inner do
				f.BackgroundTransparency = math.min(1, step / 3)
			end
			task.wait(0.06)
		end
		cleanup(outer)
		cleanup(inner)
	end)
	scatter(ctx, pieces, centre, ctx.size.Y * 1.6, 1.1)
	cleanup(pieces)
end

Opening.Transitions = Transitions

------------------------------------------------------------------------------
-- Theme player: plays a cut theme with a fade-in, the loudness envelope, and
-- a crossfade into the next loop.

type ThemePlayer = {
	elapsed: () -> number,
	stop: (seconds: number) -> (),
}

local function playTheme(entry: Villain, parent: Instance): ThemePlayer?
	local config = Opening.CONFIG
	if not isSet(entry.theme) then
		return nil
	end
	local sounds: { Sound } = {}
	for i = 1, 2 do
		local sound = newSound(`Theme{i}`, entry.theme, 0, parent) :: Sound
		sound.Looped = false
		table.insert(sounds, sound)
	end
	local active = 1
	-- Seconds into the crossfade, or nil when not crossing.
	local crossing: number? = nil
	local started = os.clock()
	local stopping: { at: number, seconds: number }? = nil

	sounds[1].TimePosition = entry.startAt
	sounds[1]:Play()

	local function level(): number
		local t = os.clock() - started
		local fadeIn = if entry.fadeIn > 0 then math.clamp(t / entry.fadeIn, 0, 1) else 1
		local out = 1
		local s = stopping
		if s then
			out = if s.seconds > 0 then math.clamp(1 - (os.clock() - s.at) / s.seconds, 0, 1) else 0
		end
		return config.themeVolume * Opening.themeLevel(t) * fadeIn * out
	end

	local connection: RBXScriptConnection
	connection = RunService.Heartbeat:Connect(function(dt: number)
		local current = sounds[active]
		local other = sounds[3 - active]
		local gain = level()
		local length = current.TimeLength
		local crossfade = math.min(config.themeCrossfade, length / 4)
		if crossing == nil and length > 0 and current.TimePosition >= length - crossfade then
			crossing = 0
			other.TimePosition = entry.loopFrom
			other:Play()
		end
		local x = crossing
		if x then
			x += dt
			crossing = x
			local mix = math.clamp(x / math.max(crossfade, 0.01), 0, 1)
			current.Volume = gain * (1 - mix)
			other.Volume = gain * mix
			if mix >= 1 then
				current:Stop()
				active = 3 - active
				crossing = nil
			end
		else
			current.Volume = gain
		end
		local s = stopping
		if s and os.clock() - s.at >= s.seconds then
			connection:Disconnect()
			cleanup(sounds)
		end
	end)

	return {
		-- Seconds since the theme started (Kars' slashes keep time with it).
		elapsed = function(): number
			local first = sounds[1]
			if active == 1 and crossing == nil and first.IsPlaying then
				return first.TimePosition - entry.startAt
			end
			return os.clock() - started
		end,
		stop = function(seconds: number)
			if stopping == nil then
				stopping = { at = os.clock(), seconds = seconds }
			end
		end,
	}
end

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
	local theme: ThemePlayer? = nil
	local quote: Sound? = nil

	-- Spin speed as a fraction of full; eased down while the title text shows.
	local spin = Instance.new("NumberValue")
	spin.Value = 1
	local spinning = 0
	table.insert(
		connections,
		RunService.RenderStepped:Connect(function(dt: number)
			spinning = (spinning + dt * config.sun.degreesPerSecond * spin.Value) % 360
			sharp.Rotation = spinning
			blur.Rotation = spinning
		end)
	)

	local function startTheme()
		if theme or state.cancelled then
			return
		end
		theme = playTheme(entry, audio)
	end

	local function themeTime(): number?
		local playing = theme
		return if playing then playing.elapsed() else nil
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
		spin:Destroy()
		gui:Destroy()
		finishedEvent:Fire()
	end

	local function sfx(id: SfxId)
		local sound = newSound(`Sfx_{id}`, config.sfx[id], config.sfxVolume, audio)
		if sound then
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
			-- Images preload by id; sounds only preload as Sound instances
			-- (a bare id is fetched as an image and fails).
			local own: { any } = {}
			for _, id in Opening.ownAssets(chosen) do
				if id == config.images.sun or id == config.images.sunBlur then
					table.insert(own, id)
				else
					local holder = newSound("Preload", id, 0, audio)
					if holder then
						table.insert(own, holder)
					end
				end
			end
			pcall(function()
				ContentProvider:PreloadAsync(own)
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

		-- "THE GOLDEN SUN PRESENTS" fades in and grows; behind it the sun keeps
		-- shrinking and slows its spin.
		local p = config.presents
		tween(presents, p.fadeSeconds, { TextTransparency = 0 }, Enum.EasingStyle.Sine)
		tween(presentsScale, p.growSeconds, { Scale = p.growTo }, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
		task.delay(math.max(0, recede.seconds - p.delay), function()
			if not state.finished then
				tween(sunScale, p.growSeconds, { Scale = recede.backScale }, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
			end
		end)
		tween(spin, p.fadeSeconds * 2, { Value = recede.backSpin }, Enum.EasingStyle.Sine)

		-- Kira's detonator click comes just before his line.
		local before = entry.beforeQuote
		if before then
			sfx(before)
			waitFor(p.afterBeforeQuote)
		end
		quote = newSound("Quote", entry.quote, config.voiceVolume, audio)
		local voice = quote
		if voice then
			local ended = false
			voice.Ended:Once(function()
				ended = true
			end)
			voice:Play()
			-- Wait for the line to finish; TimeLength stays 0 if it never loaded.
			waitFor(2, function()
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
		local size = gui.AbsoluteSize
		local ok, err = pcall(Transitions[entry.effect], {
			gui = gui,
			card = card,
			sfx = sfx,
			theme = startTheme,
			themeTime = themeTime,
			impact = impact,
			size = size,
			random = random,
			pixels = newPixels(size),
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
			local playing = theme
			if playing then
				playing.stop(seconds or 0)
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
