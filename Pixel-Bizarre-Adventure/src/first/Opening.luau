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
--      in, with English subtitles centred under it; when it ends their transition breaks the black card apart and
--      reveals the title screen underneath. Each theme starts with its
--      villain's effect sound and fades in over the villain's `fadeIn`.
--
-- Villains and their transitions (Transitions below; what plays during the
-- quote is under Preludes):
--   DioPart1  Freeze: the screen ices over and cracks to its edges (the
--             cracks over the text), then shatters 1.4 s into the freeze sound
--   Kars      Slice: his theme starts on "...is always alone", then in the
--             quiet before its beat drop 12 angled pixel slashes cut the
--             screen in rapid fire, and it breaks apart on the drop
--   DioPart3  TimeStop: Za Warudo; spheres of five colours spread out one
--             after another while the colours fade to inverted; when time
--             resumes the screen fades away, the spheres close back into the
--             middle and the theme starts
--   Diavolo   TimeErase: from "...Diavolo!" the screen goes red with
--             afterimages and small magenta flashes play through the end of
--             the line; then streaks flood the screen, a white flash erases
--             the moment and they rush off, showing the title
--   Kira      Explosion: the detonator clicks before his quote and the
--             screen trembles; on "It activated!!" the letters bubble and turn
--             orange and the shaking builds, then a pixel fireball goes off
--             behind the screen, which burns away, leaving drifting ash
-- Everything drawn in a transition sits on a pixel grid (Pixels below): one
-- block is one native pixel of the 320 x 180 game screen. Screens that break
-- (Part 1 Dio, Kars, Kira) fly apart in tilted pieces that turn, shrink and
-- fade (CONFIG.shards).
--
-- Themes start partway into the song the first time (startAt), then the
-- whole song loops with a crossfade. Their volume eases from full to 80%
-- over 3 s and to 50% by 10 s, then holds (CONFIG.themeEnvelope).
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

-- One track in a theme's loop: a sound and where in it to start. `join`
-- marks a track that continues straight on from the one before it (one song
-- uploaded in pieces), so it hands over without a crossfade.
export type LoopPart = { id: string, from: number, join: boolean? }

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
	-- What plays after the first pass, in order, forever. Defaults to the
	-- theme itself from loopFrom.
	loop: { LoopPart }?,
	effect: Effect,
	-- English subtitles for the quote: { seconds into the clip, line }. Each
	-- line replaces the one before at a pause in the speech.
	subtitles: { { any } },
	-- Seconds into the quote to start the transition, when the clip has a
	-- quiet tail after the last word (nil: when the clip ends).
	cutAt: number?,
}

local UNSET = "rbxassetid://0"

local Opening = {}

Opening.CONFIG = {
	-- Image ids owned by the PBA group 245426840.
	images = {
		sun = "rbxassetid://81755325295270", -- opening_sun_v3.png 96 x 96, white on transparent
		sunBlur = "rbxassetid://110151723497701", -- opening_sun_blur_v2.png 160 x 160, pre-blurred copy
		-- "THE GOLDEN SUN PRESENTS" in the Arcade font as an image, so it can grow
		-- smoothly (text snaps to whole font sizes as it scales). Text is used
		-- while this is unset.
		presents = "rbxassetid://100905783692505", -- opening_presents.png 920 x 45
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
		-- The subtitle line under the text, on the 640 x 360 canvas.
		subtitleSize = 14,
		subtitleY = 318,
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
	-- Per effect: seconds of silence to skip at the start of the file, and a
	-- loudness multiplier. The erase sound opens with 0.24 s of silence.
	sfxTrim = { TimeErase = 0.24 } :: { [string]: number },
	sfxBoost = { TimeErase = 1.8 } :: { [string]: number },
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
			startAt = 221, -- 3:41, fading in over half a second
			loopFrom = 0.5,
			fadeIn = 0.5,
			effect = "Freeze",
			subtitles = {
				{ 0, "I reject my humanity, JoJo!!" },
				{ 3.2, "I transcend humanity!!" },
			},
		},
		Kars = {
			quote = "rbxassetid://95409587566702",
			theme = "rbxassetid://137575360991650", -- theme_kars.mp3: Awaken, ends at 3:17
			startAt = 0, -- from the top, under the slashes
			loopFrom = 0.7,
			fadeIn = 0,
			effect = "Slice",
			subtitles = {
				{ 0.15, "The one who stands at the pinnacle..." },
				{ 1.95, "...is always alone." },
			},
		},
		DioPart3 = {
			-- dio_part3_stand_power_full.mp3: the full line. The first upload
			-- (125317518049723) was missing its opening words.
			quote = "rbxassetid://114383595677518",
			theme = "rbxassetid://101201903280423", -- theme_dio_full.mp3
			startAt = 221,
			loopFrom = 0.5,
			fadeIn = 1,
			effect = "TimeStop",
			subtitles = {
				{ 0, "Invincible!" },
				{ 1.2, "Eternal youth and immortality! Hahaha!" },
				{ 4.4, "Stand power!!" },
			},
		},
		Diavolo = {
			quote = "rbxassetid://73379723649169",
			theme = "rbxassetid://139086474066800", -- theme_diavolo_full.mp3: ends at 1:49
			startAt = 83, -- 1:23
			loopFrom = 0.5,
			fadeIn = 1,
			effect = "TimeErase",
			subtitles = {
				{ 0, "I am the Emperor!" },
				{ 1.55, "The Emperor is me, Diavolo!" },
				{ 3.7, "Unchanged as ever!" },
			},
		},
		Kira = {
			-- kira_yattazo_clean.mp3: the line without the background audio of
			-- the first upload (107568123014613).
			quote = "rbxassetid://118100706049151",
			beforeQuote = "Detonate",
			-- theme_kira.mp3: Killer cut to 2:12 - 2:58, looped on its own. The full
			-- song (97719476479267) and its 0:00 - 2:12 part (88593196965316) were
			-- both rejected by moderation. If a 0:00 - 2:12 upload is approved, add
			-- loop = { { id = <it>, from = 0 }, { id = <this cut>, from = 0, join = true } }
			-- to play the cut once and then loop the whole song.
			theme = "rbxassetid://135680814429923",
			startAt = 0,
			loopFrom = 0,
			fadeIn = 0.5,
			effect = "Explosion",
			-- The last word ends about 3.9 s in; the clip runs to 4.4 s.
			cutAt = 3.75,
			subtitles = {
				{ 0.25, "I- I did it!" },
				{ 2.35, "It activated!!" },
			},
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
		-- "THE GOLDEN SUN PRESENTS" turns this ice blue as the screen freezes.
		textColor = Color3.fromRGB(120, 190, 255),
	},

	slice = {
		slashes = 16,
		-- Seconds into Kars' quote when his theme starts ("...is always alone").
		themeAt = 1.95,
		-- Seconds into Kars' theme of the beat drop, when the screen breaks.
		beatDrop = 3.35,
		-- The slashes fire rapidly over this many seconds just before the drop,
		-- in the quiet after the singing.
		burstSeconds = 0.5,
		-- Every cut is at least this many degrees off level and off upright,
		-- and stays this fraction of the screen height clear of the middle.
		minAngle = 18,
		clearMiddle = 0.1,
		-- Seconds each slash takes to cross the screen.
		drawSeconds = 0.05,
		-- From halfway to the drop the white trails fade to this, showing the
		-- title through the cuts. The black stays solid.
		trailTransparency = 0.6,
	},

	timeStop = {
		-- Seconds into the Za Warudo sound that time resumes.
		resumeAt = 1.6,
		-- The sound fades out over this long once time resumes.
		fadeOut = 0.5,
		-- The spheres that spread from the middle when time stops, first to
		-- last. Each starts `ringGap` seconds after the one before and takes
		-- `spreadSeconds` to cover the screen, so they show as moving bands.
		-- When time resumes they close back into the middle, last first.
		rings = {
			Color3.fromRGB(235, 245, 200),
			Color3.fromRGB(230, 90, 210),
			Color3.fromRGB(90, 215, 255),
			Color3.fromRGB(150, 245, 120),
			Color3.fromRGB(150, 90, 235),
		},
		ringGap = 0.09,
		spreadSeconds = 0.5,
		closeGap = 0.05,
		closeSeconds = 0.3,
	},

	-- Kira, during his quote: the screen trembles faintly from `trembleAt`
	-- ("I did it!"); from `bubbleAt` ("It activated!!") the letters bubble
	-- (random case and size, re-picked every `bubbleEvery`) and turn orange
	-- over `orangeSeconds`, and the shake builds from `trembleCanvas` to
	-- `shakeCanvas` canvas pixels over `buildSeconds`.
	kira = {
		trembleAt = 0.25,
		bubbleAt = 2.35,
		bubbleEvery = 0.09,
		orangeSeconds = 1.2,
		orange = Color3.fromRGB(255, 170, 90),
		trembleCanvas = 1,
		shakeCanvas = 4,
		buildSeconds = 1.5,
	},

	-- Ash left hanging over the title after Kira's explosion.
	ash = {
		specks = 85,
		seconds = 3.5,
	},

	timeErase = {
		-- King Crimson's flashes are broken magenta streaks that shoot across
		-- the screen sideways. `flashes` quick bursts come first (each one of
		-- the patterns in ERASE_PATTERNS, random, no repeats); then a last
		-- burst floods the screen, the moment is erased under it, and its
		-- streaks rush off the far edge over `revealSeconds`, showing the title.
		flashes = 3,
		-- The whole thing fits inside the short erase sound: the flood covers
		-- the screen about 0.65 s in and the title is clear by about 0.9 s.
		-- How long a streak takes to shoot across, and how long it hangs.
		shootSeconds = 0.06,
		holdSeconds = 0.03,
		gapSeconds = 0.02,
		revealSeconds = 0.12,
		-- Scales the patterns' stagger between streaks (1 = as written).
		spread = 0.5,
		-- The white flash as the moment is erased fades over this long.
		whiteSeconds = 0.06,
		-- During the quote: seconds in when the screen starts going red with
		-- trailing afterimages ("...Diavolo!"), how long the red takes to come
		-- in, and when the small flashes start ("Unchanged as ever!").
		redAt = 3.2,
		redSeconds = 0.6,
		trailEvery = 0.12,
		flashAt = 3.7,
	},

	-- How the pieces of a broken screen fly: each starts at a random tilt
	-- and keeps turning slowly, shrinks to `shrinkTo` and fades out.
	shards = {
		tiltDegrees = 18,
		spinDegrees = 50,
		shrinkTo = 0.45,
	},

	-- Click, tap or a confirm key after loading skips to the title.
	skippable = true,
	skipFadeSeconds = 0.3,
}

Opening.VILLAINS = { "DioPart1", "Kars", "DioPart3", "Diavolo", "Kira" } :: { VillainId }

local SLASH_SFX: { SfxId } = { "Slash1", "Slash2", "Slash3", "Slash4", "Slash5" }

-- Kars' slashes: `count` cuts at random angles, as screen points { a, b }
-- that run past the edges. None is flat or upright (every cut is at least
-- CONFIG.slice.minAngle off level and off vertical) and none passes near the
-- middle of the screen (CONFIG.slice.clearMiddle, a fraction of the height).
-- Each cut lands on the other side of the middle from the one before, so
-- they cover the whole screen.
function Opening.slashes(size: Vector2, count: number, rng: Random): { { Vector2 } }
	local config = Opening.CONFIG.slice
	local centre = size / 2
	local reach = size.Magnitude
	local cuts: { { Vector2 } } = {}
	local side = if rng:NextNumber() < 0.5 then 1 else -1
	for _ = 1, count do
		local angle = math.rad(rng:NextNumber(config.minAngle, 90 - config.minAngle) + (if rng:NextNumber() < 0.5 then 0 else 90))
		local along = Vector2.new(math.cos(angle), math.sin(angle))
		local normal = Vector2.new(-along.Y, along.X)
		local offset = size.Y * rng:NextNumber(config.clearMiddle, 0.48) * side
		side = -side
		local through = centre + normal * offset + along * rng:NextNumber(-0.2, 0.2) * size.Y
		table.insert(cuts, { through - along * reach, through + along * reach })
	end
	return cuts
end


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
	add(config.images.presents)
	if villain then
		local entry = config.villains[villain]
		add(entry.quote)
		add(entry.theme)
		for _, part in entry.loop or {} do
			add(part.id)
		end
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

local function soundGroupFor(isMusic: boolean): SoundGroup
	local groupName = if isMusic then "PBA_Music" else "PBA_Sfx"
	local existing = SoundService:FindFirstChild(groupName)
	if existing and existing:IsA("SoundGroup") then
		return existing
	end
	local made = Instance.new("SoundGroup")
	made.Name = groupName
	-- Match default 50% Master x 70% Music / 90% SFX until saved settings load.
	made.Volume = if isMusic then 0.35 else 0.45
	made.Parent = SoundService
	return made
end

local function newSound(name: string, id: string, volume: number, parent: Instance): Sound?
	if not isSet(id) then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = id
	sound.Volume = volume
	local isMusic = string.find(string.lower(name), "theme") ~= nil
	sound.SoundGroup = soundGroupFor(isMusic)
	sound.Parent = parent
	return sound
end

-- Fades `root` and everything drawn in it out over `seconds`, then hides it.
local function fadeAway(root: GuiObject, seconds: number)
	local items: { Instance } = root:GetDescendants()
	table.insert(items, root)
	for _, item in items do
		if item:IsA("GuiObject") and item.BackgroundTransparency < 1 then
			tween(item, seconds, { BackgroundTransparency = 1 }, Enum.EasingStyle.Linear)
		end
		if item:IsA("TextLabel") or item:IsA("TextButton") then
			tween(item, seconds, { TextTransparency = 1 }, Enum.EasingStyle.Linear)
		elseif item:IsA("ImageLabel") then
			tween(item, seconds, { ImageTransparency = 1 }, Enum.EasingStyle.Linear)
		end
	end
	task.delay(seconds, function()
		root.Visible = false
	end)
end

local function cleanup(items: { Instance })
	for _, item in items do
		item:Destroy()
	end
end

-- How many instances destroySoon removes per frame.
local DESTROY_PER_FRAME = 300

-- Hides `roots` at once and destroys them and everything in them a slice
-- per frame. The Kars slice alone leaves thousands of frames behind, and
-- destroying them in one go stalled the title's first second.
local function destroySoon(roots: { Instance })
	local items: { Instance } = {}
	for _, root in roots do
		if root:IsA("LayerCollector") then
			root.Enabled = false
		elseif root:IsA("GuiObject") then
			root.Visible = false
		end
		for _, item in root:GetDescendants() do
			table.insert(items, item)
		end
	end
	if #items <= DESTROY_PER_FRAME then
		cleanup(roots)
		return
	end
	task.spawn(function()
		-- Deepest first, so each Destroy removes a single instance.
		for i = #items, 1, -1 do
			items[i]:Destroy()
			if i % DESTROY_PER_FRAME == 0 then
				RunService.Heartbeat:Wait()
			end
		end
		cleanup(roots)
	end)
end

------------------------------------------------------------------------------
-- Pixels: everything a transition draws snaps to a grid of square blocks.

-- A run of blocks in one row or one column, in block units.
export type Run = { x: number, y: number, w: number, h: number }

export type Pixels = {
	-- Screen pixels per block.
	size: number,
	columns: number,
	rows: number,
	snap: (v: number) -> number,
	-- The blocks of a straight line from a to b (screen pixels), merged into
	-- runs along its main axis, in drawing order.
	runs: (a: Vector2, b: Vector2) -> { Run },
	-- The same line drawn as frames, one per run.
	line: (parent: Instance, a: Vector2, b: Vector2, color: Color3, transparency: number, z: number) -> { Frame },
}

local function newPixels(screen: Vector2, blockSize: number?): Pixels
	local size = blockSize or math.max(2, math.floor(screen.Y / NATIVE_HEIGHT))
	local function snap(v: number): number
		return math.floor(v / size + 0.5) * size
	end
	local pixels = {} :: Pixels
	pixels.size = size
	pixels.columns = math.ceil(screen.X / size)
	pixels.rows = math.ceil(screen.Y / size)
	pixels.snap = snap

	-- Clips the line a-b to the screen plus a block of margin (Liang-Barsky):
	-- slashes and cracks run far past the edges, and blocks off screen only
	-- cost frames. Nil when the line misses the screen.
	local function clip(a: Vector2, b: Vector2): (Vector2?, Vector2?)
		local d = b - a
		local t0, t1 = 0, 1
		local function edge(p: number, q: number): boolean
			if p == 0 then
				return q >= 0
			end
			local ratio = q / p
			if p < 0 then
				if ratio > t1 then
					return false
				end
				t0 = math.max(t0, ratio)
			else
				if ratio < t0 then
					return false
				end
				t1 = math.min(t1, ratio)
			end
			return true
		end
		local lo, hiX, hiY = -size, screen.X + size, screen.Y + size
		if edge(-d.X, a.X - lo) and edge(d.X, hiX - a.X) and edge(-d.Y, a.Y - lo) and edge(d.Y, hiY - a.Y) then
			return a + d * t0, a + d * t1
		end
		return nil, nil
	end

	pixels.runs = function(fullA, fullB)
		local runs: { Run } = {}
		local a, b = clip(fullA, fullB)
		if not a or not b then
			return runs
		end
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
			if steep then
				local top = if sy > 0 then runY else runY - runLength + 1
				table.insert(runs, { x = runX, y = top, w = 1, h = runLength })
			else
				local left = if sx > 0 then runX else runX - runLength + 1
				table.insert(runs, { x = left, y = runY, w = runLength, h = 1 })
			end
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
		return runs
	end

	pixels.line = function(parent, a, b, color, transparency, z)
		local frames: { Frame } = {}
		for _, run in pixels.runs(a, b) do
			table.insert(frames, block(parent, "Px", run.x * size, run.y * size, run.w * size, run.h * size, color, transparency, z))
		end
		return frames
	end

	return pixels
end

-- A filled pixel disc that can be resized cheaply: one frame per row, made
-- once and reused, so growing it every frame creates nothing new.
type Disc = {
	set: (radius: number) -> (),
	transparency: (value: number) -> (),
	-- Moves the disc's rows to another layer at another ZIndex.
	move: (parent: Instance, z: number) -> (),
	destroy: () -> (),
}

local function newDisc(parent: Instance, pixels: Pixels, centre: Vector2, color: Color3, transparency: number, z: number): Disc
	local size = pixels.size
	local cx, cy = math.floor(centre.X / size), math.floor(centre.Y / size)
	local rows: { Frame } = {}
	local disc = {} :: Disc
	disc.set = function(radius: number)
		local r = math.max(1, math.floor(radius / size))
		for i = #rows + 1, 2 * r + 1 do
			rows[i] = block(parent, "Disc", 0, 0, 0, 0, color, transparency, z)
		end
		for i, frame in rows do
			local row = i - 1 - r
			if row > r then
				frame.Visible = false
			else
				local half = math.floor(math.sqrt((r + 0.5) ^ 2 - row * row))
				frame.Visible = true
				frame.Position = UDim2.fromOffset((cx - half) * size, (cy + row) * size)
				frame.Size = UDim2.fromOffset((2 * half + 1) * size, size)
			end
		end
	end
	disc.transparency = function(value: number)
		transparency = value
		for _, frame in rows do
			frame.BackgroundTransparency = value
		end
	end
	disc.move = function(newParent: Instance, newZ: number)
		parent, z = newParent, newZ
		for _, frame in rows do
			frame.ZIndex = newZ
			frame.Parent = newParent
		end
	end
	disc.destroy = function()
		cleanup(rows)
	end
	return disc
end

-- Grows (or shrinks) a disc from `from` to `to` radius over `seconds`.
local function growDisc(disc: Disc, from: number, to: number, seconds: number)
	local started = os.clock()
	while true do
		local t = math.clamp((os.clock() - started) / seconds, 0, 1)
		local eased = TweenService:GetValue(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
		disc.set(from + (to - from) * eased)
		if t >= 1 then
			return
		end
		RunService.RenderStepped:Wait()
	end
end

------------------------------------------------------------------------------
-- Transitions
--
-- Each one gets the card (a full-screen black button holding the sun and the
-- text, drawn above the title), the gui it sits in, and a context to play
-- sounds, start the theme and say when the title shows through. It yields
-- until it has finished; the card is destroyed afterwards either way.
--
-- Effects draw into the card's "Fx" layer. When the card breaks apart, the
-- pieces copy only the card's colour and its canvas (sun and text), never the
-- effect frames, so breaking stays cheap however much was drawn.

export type Context = {
	gui: ScreenGui,
	card: TextButton,
	-- The card's effect layer, above the black and below the sun and text.
	fx: Frame,
	-- Plays a transition sound effect (nil when unset).
	sfx: (id: SfxId) -> Sound?,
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

-- A light copy of the canvas (sun and text) for a piece or an afterimage.
local function copyCanvas(ctx: Context): Instance?
	local canvas = ctx.card:FindFirstChild("Canvas")
	if not canvas then
		return nil
	end
	local copy = canvas:Clone()
	-- The subtitle has said its line by now.
	local subtitle = copy:FindFirstChild("Subtitle")
	if subtitle then
		subtitle:Destroy()
	end
	return copy
end

-- A piece of the card: a CanvasGroup the size of `w` x `h` at x, y holding the
-- card's colour and a copy of its canvas, offset so it lines up with the screen.
local function newPiece(ctx: Context, x: number, y: number, w: number, h: number, z: number): CanvasGroup
	local group = Instance.new("CanvasGroup")
	group.Name = "Piece"
	group.BackgroundTransparency = 1
	group.BorderSizePixel = 0
	group.Position = UDim2.fromOffset(x, y)
	group.Size = UDim2.fromOffset(w, h)
	group.ZIndex = z
	local base = block(group, "Base", -x, -y, ctx.size.X, ctx.size.Y, ctx.card.BackgroundColor3, ctx.card.BackgroundTransparency, 1)
	local canvas = copyCanvas(ctx)
	if canvas then
		canvas.Parent = base
	end
	group.Parent = ctx.gui
	return group
end

-- The card cut into rectangles of whole blocks. `dress` can add a cheap
-- overlay to each piece (an ice tint, a crimson wash).
local function cutCard(ctx: Context, columns: number, rows: number, z: number, dress: ((piece: CanvasGroup) -> ())?): { CanvasGroup }
	local px = ctx.pixels
	local pieces: { CanvasGroup } = {}
	local w = math.ceil(px.columns / columns) * px.size
	local h = math.ceil(px.rows / rows) * px.size
	for row = 0, rows - 1 do
		for column = 0, columns - 1 do
			local piece = newPiece(ctx, column * w, row * h, w, h, z)
			if dress then
				dress(piece)
			end
			table.insert(pieces, piece)
		end
	end
	return pieces
end

-- Sends each piece flying from `origin` with gravity, like bricks breaking
-- off: every piece starts at its own random tilt and keeps turning slowly,
-- shrinks and fades out (CONFIG.shards). Positions stay on the block grid.
-- The shrink moves in sixteenths so each piece redraws its picture only a
-- few times. A long frame is capped so a hitch never skips the break.
local function scatter(ctx: Context, pieces: { CanvasGroup }, origin: Vector2, speed: number, seconds: number, gravityScale: number?)
	local rng = ctx.random
	local snap = ctx.pixels.snap
	local shards = Opening.CONFIG.shards
	local motion = {}
	for _, piece in pieces do
		local size = Vector2.new(piece.Size.X.Offset, piece.Size.Y.Offset)
		local centre = Vector2.new(piece.Position.X.Offset, piece.Position.Y.Offset) + size / 2
		-- Turn about the middle of the piece.
		piece.AnchorPoint = Vector2.new(0.5, 0.5)
		piece.Position = UDim2.fromOffset(centre.X, centre.Y)
		local scale = Instance.new("UIScale")
		scale.Parent = piece
		local away = centre - origin
		local direction = if away.Magnitude > 1 then away.Unit else Vector2.new(rng:NextNumber(-1, 1), -1).Unit
		local tilt = rng:NextNumber(-shards.tiltDegrees, shards.tiltDegrees)
		piece.Rotation = tilt
		table.insert(motion, {
			piece = piece,
			scale = scale,
			at = centre,
			tilt = tilt,
			spin = rng:NextNumber(-shards.spinDegrees, shards.spinDegrees),
			shrinkTo = shards.shrinkTo * rng:NextNumber(0.8, 1.2),
			velocity = direction * speed * rng:NextNumber(0.6, 1.3) + Vector2.new(rng:NextNumber(-60, 60), rng:NextNumber(-220, -40)),
		})
	end
	local gravity = ctx.size.Y * 2.4 * (gravityScale or 1)
	local elapsed = 0
	while elapsed < seconds do
		local dt = math.min(RunService.RenderStepped:Wait(), 1 / 30)
		elapsed += dt
		local t = math.clamp(elapsed / seconds, 0, 1)
		local fade = math.clamp((t - 0.35) / 0.65, 0, 1)
		local shrink = TweenService:GetValue(t, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		for _, m in motion do
			m.velocity += Vector2.new(0, gravity * dt)
			m.at += m.velocity * dt
			m.piece.Position = UDim2.fromOffset(snap(m.at.X), snap(m.at.Y))
			m.piece.Rotation = m.tilt + m.spin * elapsed
			local target = 1 - (1 - m.shrinkTo) * shrink
			local stepped = math.floor(target * 16 + 0.5) / 16
			if m.scale.Scale ~= stepped then
				m.scale.Scale = stepped
			end
			m.piece.GroupTransparency = fade
		end
	end
end

local Transitions: { [Effect]: (ctx: Context) -> () } = {}

-- Part 1 Dio: the screen freezes over in blue pixel frost while big cracks
-- race out past every edge, then it shatters exactly CONFIG.freeze.shatterAt
-- into the freeze sound.
Transitions.Freeze = function(ctx: Context)
	local fx = ctx.fx
	local px = ctx.pixels
	local rng = ctx.random
	local started = os.clock()
	ctx.sfx("Freeze")
	local shatterAt = Opening.CONFIG.freeze.shatterAt
	local iceColor = Color3.fromRGB(70, 140, 230)

	local ice = fill(fx, "Ice", iceColor, 1, 1)
	-- Frost and cracks sit over the sun and "THE GOLDEN SUN PRESENTS": it
	-- is the screen itself that cracks. The ice tint stays under them.
	local over = Instance.new("Frame")
	over.Name = "Over"
	over.BackgroundTransparency = 1
	over.Size = UDim2.fromScale(1, 1)
	over.ZIndex = 3
	over.Parent = ctx.card
	tween(ice, shatterAt, { BackgroundTransparency = 0.5 }, Enum.EasingStyle.Sine)
	-- "THE GOLDEN SUN PRESENTS" freezes blue with the screen.
	local frozen = Opening.CONFIG.freeze.textColor
	local function freezeText(root: Instance, seconds: number)
		local presents = root:FindFirstChild("Presents", true)
		if not presents then
			return
		end
		local art = presents:FindFirstChild("Art")
		if art and art:IsA("ImageLabel") then
			if seconds > 0 then
				tween(art, seconds, { ImageColor3 = frozen }, Enum.EasingStyle.Sine)
			else
				art.ImageColor3 = frozen
			end
		elseif presents:IsA("TextLabel") then
			if seconds > 0 then
				tween(presents, seconds, { TextColor3 = frozen }, Enum.EasingStyle.Sine)
			else
				presents.TextColor3 = frozen
			end
		end
	end
	freezeText(ctx.card, shatterAt * 0.6)

	-- The shards the ice breaks into, made now and kept hidden. Every frost
	-- block and crack is copied into the shards it lies over as it is drawn,
	-- so the work is spread across the freeze and the break itself is instant.
	local shardColumns, shardRows = 8, 5
	local pieces = cutCard(ctx, shardColumns, shardRows, 60)
	local shardW = math.ceil(px.columns / shardColumns) * px.size
	local shardH = math.ceil(px.rows / shardRows) * px.size
	local layers: { Frame } = {}
	for i, piece in pieces do
		piece.Visible = false
		local layer = Instance.new("Frame")
		layer.Name = "Over"
		layer.BackgroundTransparency = 1
		layer.Size = UDim2.fromScale(1, 1)
		layer.ZIndex = 3
		layer.Parent = piece:FindFirstChild("Base")
		layers[i] = layer
	end
	local function mirror(item: Frame)
		local x, y = item.Position.X.Offset, item.Position.Y.Offset
		local w, h = item.Size.X.Offset, item.Size.Y.Offset
		local c0, c1 = math.max(0, x // shardW), math.min(shardColumns - 1, (x + w - 1) // shardW)
		local r0, r1 = math.max(0, y // shardH), math.min(shardRows - 1, (y + h - 1) // shardH)
		for row = r0, r1 do
			for column = c0, c1 do
				item:Clone().Parent = layers[row * shardColumns + column + 1]
			end
		end
	end

	-- Frost: coarse blocks creep in from the edges toward the middle.
	local cell = px.size * 10
	local columns, rows = math.ceil(ctx.size.X / cell), math.ceil(ctx.size.Y / cell)
	local frost: { { at: number, x: number, y: number } } = {}
	for row = 0, rows - 1 do
		for column = 0, columns - 1 do
			local edge = math.min(column, columns - 1 - column, row, rows - 1 - row) / math.max(1, math.min(columns, rows) / 2)
			table.insert(frost, { at = edge * 0.85 + rng:NextNumber(0, 0.2), x = column * cell, y = row * cell })
		end
	end
	table.sort(frost, function(a, b)
		return a.at < b.at
	end)
	local shades = { Color3.fromRGB(200, 235, 255), Color3.fromRGB(150, 205, 255), Color3.fromRGB(235, 250, 255) }

	-- Cracks: chunky lines (two blocks thick) that zigzag from near the middle
	-- until they leave the screen, throwing off short branches.
	local chunky = newPixels(ctx.size, px.size * 2)
	local margin = ctx.size.Magnitude * 0.05
	local function offScreen(p: Vector2): boolean
		return p.X < -margin or p.Y < -margin or p.X > ctx.size.X + margin or p.Y > ctx.size.Y + margin
	end
	type Crack = { at: Vector2, heading: number, left: number }
	local cracks: { Crack } = {}
	local centre = ctx.size / 2
	local count = 14
	for i = 1, count do
		local heading = math.rad((i / count) * 360 + rng:NextNumber(-10, 10))
		local start = centre + Vector2.new(rng:NextNumber(-1, 1), rng:NextNumber(-1, 1)) * px.size * 4
		table.insert(cracks, { at = start, heading = heading, left = math.huge })
	end
	local diagonal = ctx.size.Magnitude
	local crackFrom, crackStep = 0.3, 0.045

	local nextFrost = 1
	local nextCrack = shatterAt * crackFrom
	while os.clock() - started < shatterAt do
		local elapsed = os.clock() - started
		local progress = elapsed / shatterAt
		while nextFrost <= #frost and frost[nextFrost].at <= progress do
			local f = frost[nextFrost]
			mirror(block(over, "Frost", f.x, f.y, cell, cell, shades[rng:NextInteger(1, #shades)], rng:NextNumber(0.5, 0.8), 2))
			nextFrost += 1
		end
		if elapsed >= nextCrack then
			nextCrack += crackStep
			local born: { Crack } = {}
			for _, crack in cracks do
				if crack.left > 0 and not offScreen(crack.at) then
					crack.heading += math.rad(rng:NextNumber(-22, 22))
					local length = diagonal * rng:NextNumber(0.05, 0.09)
					local to = crack.at + Vector2.new(math.cos(crack.heading), math.sin(crack.heading)) * length
					for _, frame in chunky.line(over, crack.at, to, WHITE, 0, 3) do
						mirror(frame)
					end
					crack.at = to
					crack.left -= 1
					-- Main cracks branch now and then; branches die out.
					if crack.left > 100 and rng:NextNumber() < 0.22 then
						local turn = math.rad(rng:NextNumber(35, 60) * (if rng:NextNumber() < 0.5 then -1 else 1))
						table.insert(born, { at = to, heading = crack.heading + turn, left = rng:NextInteger(2, 4) })
					end
				end
			end
			for _, crack in born do
				table.insert(cracks, crack)
			end
		end
		RunService.RenderStepped:Wait()
	end
	ctx.sfx("Shatter")
	ctx.theme()
	-- The shards already hold their ice: show them in place of the card.
	for _, layer in layers do
		local under = ice:Clone()
		under.ZIndex = 1
		under.Parent = layer.Parent
	end
	for _, piece in pieces do
		freezeText(piece, 0)
	end
	for _, piece in pieces do
		piece.Visible = true
	end
	ctx.card.Visible = false
	ctx.impact()
	scatter(ctx, pieces, centre, ctx.size.Y * 0.9, 1.3)
	destroySoon(pieces :: { any })
end

-- Kars: his theme starts on "...is always alone" (CONFIG.slice.themeAt, see
-- Preludes), and in the quiet just before its beat drop twelve angled pixel
-- slashes cut the screen in rapid fire, each with one of the slash sounds.
-- Every slash is a real cut: the black is built from row strips split
-- around it, and its white trail sits in the gap. Halfway through the burst
-- the trails fade so the title shows through the cuts while the black stays
-- solid; on the drop the screen breaks apart.
Transitions.Slice = function(ctx: Context)
	local card = ctx.card
	-- Two-block pixels: a quarter of the frames for the strips and trails,
	-- which kept this transition from dropping frames.
	local px = newPixels(ctx.size, ctx.pixels.size * 2)
	local rng = ctx.random
	local config = Opening.CONFIG.slice
	ctx.theme()
	local started = os.clock()
	-- Timed to the theme so the break lands on its beat drop; the clock takes
	-- over if the theme is missing or slow to start.
	local function now(): number
		return math.max(ctx.themeTime() or 0, os.clock() - started - 0.5)
	end

	-- The black, as strips one block tall. Strips never cross the borders of
	-- the pieces the screen breaks into, so on the drop each strip simply
	-- moves into its piece.
	local pieceColumns, pieceRows = 6, 4
	local columnsPer = math.ceil(px.columns / pieceColumns)
	local rowsPer = math.ceil(px.rows / pieceRows)
	local size = px.size
	local black = Instance.new("Frame")
	black.Name = "Black"
	black.BackgroundTransparency = 1
	black.Size = UDim2.fromScale(1, 1)
	black.ZIndex = 0
	black.Parent = card
	-- The strips of each piece share a frame, so on the drop the whole piece
	-- moves in one step instead of thousands of strips one by one.
	local cells: { [number]: Frame } = {}
	for i = 0, pieceColumns * pieceRows - 1 do
		local cell = Instance.new("Frame")
		cell.Name = "Cell"
		cell.BackgroundTransparency = 1
		cell.Size = UDim2.fromScale(1, 1)
		cell.ZIndex = 0
		cell.Parent = black
		cells[i] = cell
	end
	type Strip = { a: number, b: number, frame: Frame }
	local strips: { [number]: { Strip } } = {}
	local function place(row: number, strip: Strip)
		strip.frame.Position = UDim2.fromOffset(strip.a * size, row * size)
		strip.frame.Size = UDim2.fromOffset((strip.b - strip.a + 1) * size, size)
	end
	for row = 0, px.rows - 1 do
		local list: { Strip } = {}
		for g = 0, pieceColumns - 1 do
			local a = g * columnsPer
			local b = math.min(px.columns, (g + 1) * columnsPer) - 1
			if b >= a then
				local strip = { a = a, b = b, frame = block(cells[(row // rowsPer) * pieceColumns + g], "Row", 0, 0, 0, 0, BLACK, 0, 1) }
				place(row, strip)
				table.insert(list, strip)
			end
		end
		strips[row] = list
	end
	card.BackgroundTransparency = 1

	-- Cuts columns a..b out of a row's strips.
	local function punch(row: number, a: number, b: number)
		local list = strips[row]
		if not list then
			return
		end
		for i = #list, 1, -1 do
			local strip = list[i]
			if strip.b >= a and strip.a <= b then
				local hasLeft, hasRight = strip.a < a, strip.b > b
				if hasLeft and hasRight then
					local right = { a = b + 1, b = strip.b, frame = block(strip.frame.Parent :: Frame, "Row", 0, 0, 0, 0, BLACK, 0, 1) }
					strip.b = a - 1
					place(row, strip)
					place(row, right)
					table.insert(list, right)
				elseif hasLeft then
					strip.b = a - 1
					place(row, strip)
				elseif hasRight then
					strip.a = b + 1
					place(row, strip)
				else
					strip.frame:Destroy()
					table.remove(list, i)
				end
			end
		end
	end

	local order = Opening.slashes(ctx.size, config.slashes, rng)
	local count = #order
	-- Rapid fire in the quiet just before the drop.
	local last = config.beatDrop - 0.4
	local first = last - config.burstSeconds
	local trails: { Frame } = {}
	local lastSfx = 0
	local fading = false
	-- Wait for the burst on the theme's clock, then fire every slash on the
	-- frame clock at an even pace (the theme's clock moves in steps, which
	-- bunched the slashes up with gaps). Starting late squeezes the burst so
	-- it still ends before the drop.
	while now() < first do
		task.wait()
	end
	local burst = math.clamp(last - now(), 0.2, config.burstSeconds)
	local burstStart = os.clock()
	for i = 1, count do
		local at = burst * (i - 1) / math.max(1, count - 1)
		while os.clock() - burstStart < at do
			task.wait()
		end
		local a, b = order[i][1], order[i][2]
		local pick = rng:NextInteger(1, #SLASH_SFX)
		if pick == lastSfx then
			pick = pick % #SLASH_SFX + 1
		end
		lastSfx = pick
		ctx.sfx(SLASH_SFX[pick])
		-- The trail draws quickly along the slash, cutting the black as it goes.
		local runs = px.runs(a, b)
		local trailTransparency = if fading then config.trailTransparency else 0
		local frames: { Frame } = {}
		for _, run in runs do
			local frame = block(ctx.fx, "Trail", run.x * size, run.y * size, run.w * size, run.h * size, WHITE, trailTransparency, 4)
			frame.Visible = false
			table.insert(frames, frame)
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
					local run = runs[k]
					for row = run.y, run.y + run.h - 1 do
						punch(row, run.x, run.x + run.w - 1)
					end
				end
				shown = due
				RunService.RenderStepped:Wait()
			end
		end)
		if not fading and i >= count / 2 then
			fading = true
			local remaining = math.max(0.2, config.beatDrop - now())
			for _, trail in trails do
				tween(trail, remaining, { BackgroundTransparency = config.trailTransparency }, Enum.EasingStyle.Linear)
			end
		end
	end
	while now() < config.beatDrop do
		task.wait()
	end
	-- Let the last trail finish cutting before the break.
	task.wait()

	-- The drop: each strip moves into its piece, and the pieces fly apart.
	local pieceW, pieceH = columnsPer * size, rowsPer * size
	local pieces: { CanvasGroup } = {}
	local grid: { [number]: CanvasGroup } = {}
	for row = 0, pieceRows - 1 do
		for column = 0, pieceColumns - 1 do
			local piece = newPiece(ctx, column * pieceW, row * pieceH, pieceW, pieceH, 60)
			local base = piece:FindFirstChild("Base") :: Frame
			base.BackgroundTransparency = 1
			grid[row * pieceColumns + column] = piece
			table.insert(pieces, piece)
		end
	end
	for i, cell in cells do
		local piece = grid[i]
		if piece then
			cell.Parent = piece:FindFirstChild("Base")
		end
	end
	card.Visible = false
	ctx.impact()
	-- The cut-up card goes now, a slice per frame, while the pieces fly.
	destroySoon({ black, ctx.fx })
	scatter(ctx, pieces, ctx.size / 2, ctx.size.Y * 1.2, 1.1)
	destroySoon(pieces :: { any })
end

-- Part 3 Dio: Za Warudo. Spheres of different colours spread from the
-- middle one after another, so bands of colour sweep out over the screen,
-- and the colours invert while time is stopped. When time resumes in the
-- sound, the screen is gone and the spheres close back into the middle point,
-- the last one first, uncovering the title (CONFIG.timeStop).
Transitions.TimeStop = function(ctx: Context)
	local card = ctx.card
	local config = Opening.CONFIG.timeStop
	local started = os.clock()
	local sound = ctx.sfx("TimeStop")
	local centre = ctx.size / 2
	local big = ctx.size.Magnitude * 0.55
	-- Chunkier blocks than the rest of the opening: five full-screen discs.
	local chunky = newPixels(ctx.size, ctx.pixels.size * 2)
	local colors = config.rings
	local count = #colors

	-- Runs `each(i, t)` every frame with each ring's progress (0..1) until
	-- the last ring finishes. Ring i starts (order(i) - 1) * gap seconds in.
	local function sweep(gap: number, seconds: number, order: (i: number) -> number, each: (i: number, t: number) -> ())
		local from = os.clock()
		while true do
			local elapsed = os.clock() - from
			local finished = true
			for i = 1, count do
				local t = math.clamp((elapsed - (order(i) - 1) * gap) / seconds, 0, 1)
				if t < 1 then
					finished = false
				end
				each(i, t)
			end
			if finished then
				return
			end
			RunService.RenderStepped:Wait()
		end
	end

	-- Time stops: each sphere spreads over the one before it, and while they
	-- spread the colours fade over to inverted: the card goes pale and the
	-- text and sun go dark purple.
	local inverting = config.ringGap * (count - 1) + config.spreadSeconds
	tween(card, inverting, { BackgroundColor3 = Color3.fromRGB(220, 230, 190) }, Enum.EasingStyle.Sine)
	for _, item in card:GetDescendants() do
		if item:IsA("TextLabel") then
			tween(item, inverting, { TextColor3 = Color3.fromRGB(40, 10, 60) }, Enum.EasingStyle.Sine)
		elseif item:IsA("ImageLabel") then
			tween(item, inverting, { ImageColor3 = Color3.fromRGB(70, 30, 90) }, Enum.EasingStyle.Sine)
		end
	end
	local tint = fill(ctx.fx, "Tint", Color3.fromRGB(90, 40, 140), 1, 1)
	tween(tint, inverting, { BackgroundTransparency = 0.55 }, Enum.EasingStyle.Sine)
	local spreading: { Disc } = {}
	for i, color in colors do
		spreading[i] = newDisc(ctx.fx, chunky, centre, color, 0, 4 + i)
	end
	sweep(config.ringGap, config.spreadSeconds, function(i)
		return i
	end, function(i, t)
		if t > 0 then
			local eased = TweenService:GetValue(t, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
			spreading[i].set(chunky.size + (big - chunky.size) * eased)
		end
	end)
	-- Hidden while time is stopped; they come back to close.
	for _, disc in spreading do
		disc.transparency(1)
	end

	-- Stopped: hold still until the sound resumes time.
	while os.clock() - started < config.resumeAt do
		task.wait()
	end

	-- Resumed: the stopped moment fades away and the theme starts. The
	-- spheres close back into the middle over the title, the last to spread
	-- closing first.
	local closing = spreading
	for i, disc in closing do
		disc.move(ctx.gui, 70 + i)
		disc.transparency(0.15)
	end
	local closeTotal = config.closeGap * (count - 1) + config.closeSeconds
	fadeAway(card, closeTotal)
	ctx.impact()
	if sound then
		tween(sound, config.fadeOut, { Volume = 0 }, Enum.EasingStyle.Linear)
		task.delay(config.fadeOut, function()
			sound:Destroy()
		end)
	end
	sweep(config.closeGap, config.closeSeconds, function(i)
		return count - i + 1
	end, function(i, t)
		local eased = TweenService:GetValue(t, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
		local radius = big * (1 - eased)
		if radius < chunky.size then
			closing[i].transparency(1)
		else
			closing[i].set(radius)
		end
	end)
	for _, disc in closing do
		disc.destroy()
	end
end

-- Diavolo: King Crimson erases time. Broken streaks of magenta, hot pink
-- and purple shoot sideways across the screen in a few quick bursts, each a
-- different pattern (ERASE_PATTERNS, random order, no repeats). A last burst
-- floods the screen, the moment is erased under it, and its streaks rush off
-- the far edge to show the title (CONFIG.timeErase).
local ERASE_COLORS = {
	Color3.fromRGB(255, 60, 220), -- magenta
	Color3.fromRGB(255, 130, 235), -- hot pink
	Color3.fromRGB(190, 40, 200), -- deep magenta
	Color3.fromRGB(110, 30, 170), -- purple
}
local ERASE_CORE = Color3.fromRGB(255, 230, 250)

-- One streak: a band `h` blocks tall at row `y` (blocks), running in from
-- the left (dir 1) or the right (dir -1). `from`/`to` are fractions of the
-- screen width it spans; `delay` is when it starts within the burst; `core`
-- gives it a bright line through the middle.
type Streak = { y: number, h: number, dir: number, from: number, to: number, delay: number, color: number, core: boolean }

-- Each pattern returns the streaks of one burst. Rows are in blocks.
local ERASE_PATTERNS: { (rows: number, rng: Random) -> { Streak } } = {
	-- Thin scattered streaks, all from the left.
	function(rows, rng)
		local list: { Streak } = {}
		for _ = 1, rng:NextInteger(9, 14) do
			table.insert(list, {
				y = rng:NextInteger(0, rows - 1), h = rng:NextInteger(1, 3), dir = 1,
				from = rng:NextNumber(-0.2, 0.3), to = rng:NextNumber(0.6, 1.2),
				delay = rng:NextNumber(0, 0.08), color = rng:NextInteger(1, 3), core = rng:NextNumber() < 0.3,
			})
		end
		return list
	end,
	-- A few thick smears with bright cores, from the right.
	function(rows, rng)
		local list: { Streak } = {}
		for _ = 1, rng:NextInteger(4, 6) do
			table.insert(list, {
				y = rng:NextInteger(0, rows - 1), h = rng:NextInteger(5, 14), dir = -1,
				from = rng:NextNumber(-0.2, 0.2), to = rng:NextNumber(0.7, 1.2),
				delay = rng:NextNumber(0, 0.06), color = rng:NextInteger(1, 4), core = true,
			})
		end
		return list
	end,
	-- Torn: each row of streak broken into two or three pieces with gaps.
	function(rows, rng)
		local list: { Streak } = {}
		for _ = 1, rng:NextInteger(5, 8) do
			local y, h = rng:NextInteger(0, rows - 1), rng:NextInteger(2, 6)
			local x = rng:NextNumber(-0.2, 0.1)
			local delay = rng:NextNumber(0, 0.05)
			while x < 1 do
				local length = rng:NextNumber(0.15, 0.45)
				table.insert(list, { y = y, h = h, dir = 1, from = x, to = x + length, delay = delay, color = rng:NextInteger(1, 4), core = rng:NextNumber() < 0.4 })
				x += length + rng:NextNumber(0.05, 0.2)
				delay += 0.02
			end
		end
		return list
	end,
	-- Crossing: streaks from both sides, alternating.
	function(rows, rng)
		local list: { Streak } = {}
		for i = 1, rng:NextInteger(8, 12) do
			table.insert(list, {
				y = rng:NextInteger(0, rows - 1), h = rng:NextInteger(1, 6), dir = if i % 2 == 0 then 1 else -1,
				from = rng:NextNumber(-0.2, 0.2), to = rng:NextNumber(0.5, 1.2),
				delay = rng:NextNumber(0, 0.08), color = rng:NextInteger(1, 4), core = rng:NextNumber() < 0.35,
			})
		end
		return list
	end,
}
Opening.ERASE_PATTERNS = ERASE_PATTERNS

-- The flood that ends it: bands down the whole screen, thick and thin, so
-- almost nothing shows through.
local function eraseFlood(rows: number, rng: Random): { Streak }
	local list: { Streak } = {}
	local y = 0
	while y < rows do
		local h = rng:NextInteger(2, 12)
		table.insert(list, {
			y = y, h = h, dir = 1,
			from = rng:NextNumber(-0.3, 0), to = rng:NextNumber(1, 1.3),
			delay = rng:NextNumber(0, 0.1), color = rng:NextInteger(1, 4), core = rng:NextNumber() < 0.35,
		})
		y += h + (if rng:NextNumber() < 0.25 then 1 else 0)
	end
	return list
end

-- Draws a burst into `parent` and shoots every streak across. Returns the
-- frames and how long the burst takes to finish drawing.
local function eraseBurst(ctx: Context, parent: Instance, z: number, streaks: { Streak }): ({ Frame }, number)
	local config = Opening.CONFIG.timeErase
	local size = ctx.pixels.size
	local width = ctx.size.X
	local frames: { Frame } = {}
	local longest = 0
	for _, streak in streaks do
		local left = streak.from * width
		local length = (streak.to - streak.from) * width
		local band = block(parent, "Streak", 0, streak.y * size, 0, streak.h * size, ERASE_COLORS[streak.color], ctx.random:NextNumber(0, 0.25), z)
		-- Anchored on the side it comes from, so it grows across the screen.
		if streak.dir > 0 then
			band.Position = UDim2.fromOffset(left, streak.y * size)
		else
			band.AnchorPoint = Vector2.new(1, 0)
			band.Position = UDim2.fromOffset(width - left, streak.y * size)
		end
		if streak.core and streak.h >= 3 then
			local core = block(band, "Core", 0, 0, 0, size, ERASE_CORE, 0, z + 1)
			core.Size = UDim2.new(0.8, 0, 0, size)
			core.Position = UDim2.new(if streak.dir > 0 then 0.15 else 0.05, 0, 0, math.floor(streak.h / 2) * size)
		end
		local seconds = config.shootSeconds * ctx.random:NextNumber(0.7, 1.3)
		local delay = streak.delay * config.spread
		task.delay(delay, function()
			if band.Parent then
				tween(band, seconds, { Size = UDim2.fromOffset(length, streak.h * size) }, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
			end
		end)
		longest = math.max(longest, delay + seconds)
		table.insert(frames, band)
	end
	return frames, longest
end

-- Sends a burst's streaks off the far edge they were heading for, fading.
local function eraseExit(ctx: Context, frames: { Frame }, seconds: number)
	for _, band in frames do
		local goingRight = band.AnchorPoint.X == 0
		local shift = ctx.size.X * (if goingRight then 1.2 else -1.2)
		local delay = ctx.random:NextNumber(0, seconds * 0.3)
		task.delay(delay, function()
			if band.Parent then
				tween(band, seconds - delay, { Position = band.Position + UDim2.fromOffset(shift, 0), BackgroundTransparency = 1 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			end
		end)
	end
end

-- One quick burst over the card in a random pattern (never the same twice
-- running): it shoots in, hangs and rushes out.
local function eraseFlash(ctx: Context)
	local config = Opening.CONFIG.timeErase
	local rng = ctx.random
	local last = (ctx.card:GetAttribute("ErasePattern") :: number?) or 0
	local pick = rng:NextInteger(1, #ERASE_PATTERNS)
	if pick == last then
		pick = pick % #ERASE_PATTERNS + 1
	end
	ctx.card:SetAttribute("ErasePattern", pick)
	local frames, drawing = eraseBurst(ctx, ctx.fx, 3, ERASE_PATTERNS[pick](ctx.pixels.rows, rng))
	task.wait(drawing + config.holdSeconds)
	eraseExit(ctx, frames, config.shootSeconds * 1.5)
	task.wait(config.gapSeconds)
end

Transitions.TimeErase = function(ctx: Context)
	local rng = ctx.random
	local config = Opening.CONFIG.timeErase
	local rows = ctx.pixels.rows
	ctx.sfx("TimeErase")
	ctx.theme()
	-- The small flashes play during the quote (Preludes); without a quote
	-- they play here first.
	if not ctx.card:GetAttribute("EraseFlashed") then
		for _ = 1, config.flashes do
			eraseFlash(ctx)
		end
	end
	-- The flood: over everything, so the title can appear under it.
	local frames, drawing = eraseBurst(ctx, ctx.gui, 80, eraseFlood(rows, rng))
	task.wait(drawing + config.holdSeconds)
	-- Erased: a white flash, the moment is skipped and the title is simply there.
	local flash = fill(ctx.gui, "EraseFlash", WHITE, 0.2, 90)
	tween(flash, config.whiteSeconds, { BackgroundTransparency = 1 }, Enum.EasingStyle.Quad)
	task.delay(config.whiteSeconds, function()
		flash:Destroy()
	end)
	ctx.card.Visible = false
	ctx.impact()
	eraseExit(ctx, frames, config.revealSeconds)
	task.wait(config.revealSeconds)
	cleanup(frames :: { any })
end

-- Kira: the screen shakes hard (it has been trembling since "I did it!",
-- see Preludes), then the explosion goes off behind it: a pixel fireball of
-- four rings (deep orange edge, orange, amber, white core) under the black,
-- which bursts apart. Ash from the screen hangs in the air over the title for
-- CONFIG.ash.seconds after. The shake starts the moment his line ends
-- (cutAt), with no pause.
local BLAST_RINGS = {
	-- Colour, final radius as a fraction of the blast, seconds to grow.
	{ color = Color3.fromRGB(200, 70, 10), reach = 1, seconds = 0.38 },
	{ color = Color3.fromRGB(255, 150, 30), reach = 0.82, seconds = 0.34 },
	{ color = Color3.fromRGB(255, 196, 70), reach = 0.6, seconds = 0.28 },
	{ color = Color3.fromRGB(255, 244, 210), reach = 0.38, seconds = 0.2 },
}

-- Specks of ash drifting up over the title and fading, in their own gui so
-- they outlive the opening (which is gone the moment the transition ends).
local function ashFall(ctx: Context, seconds: number)
	local config = Opening.CONFIG.ash
	local rng = ctx.random
	local size = ctx.pixels.size
	local holder = Instance.new("ScreenGui")
	holder.Name = "PBA_OpeningAsh"
	holder.DisplayOrder = ctx.gui.DisplayOrder - 1
	holder.IgnoreGuiInset = true
	holder.ScreenInsets = Enum.ScreenInsets.None
	holder.ResetOnSpawn = false
	holder.Parent = ctx.gui.Parent
	local shades = { Color3.fromRGB(40, 36, 36), Color3.fromRGB(70, 64, 62), Color3.fromRGB(110, 100, 96), Color3.fromRGB(150, 80, 40) }
	type Speck = { frame: Frame, at: Vector2, velocity: Vector2, life: number, wobble: number }
	local specks: { Speck } = {}
	for _ = 1, config.specks do
		local at = Vector2.new(rng:NextNumber(0, ctx.size.X), rng:NextNumber(0, ctx.size.Y))
		local side = size * rng:NextInteger(2, 4)
		local frame = block(holder, "Ash", at.X, at.Y, side, side, shades[rng:NextInteger(1, #shades)], 0, 1)
		table.insert(specks, {
			frame = frame,
			at = at,
			velocity = Vector2.new(rng:NextNumber(-12, 12), -rng:NextNumber(6, 22)) * size / 2,
			life = seconds * rng:NextNumber(0.5, 1),
			wobble = rng:NextNumber(0, math.pi * 2),
		})
	end
	local elapsed = 0
	local connection: RBXScriptConnection
	connection = RunService.RenderStepped:Connect(function(dt: number)
		elapsed += math.min(dt, 1 / 30)
		for _, speck in specks do
			speck.at += (speck.velocity + Vector2.new(math.sin(elapsed * 2 + speck.wobble) * size * 3, 0)) * dt
			speck.frame.Position = UDim2.fromOffset(ctx.pixels.snap(speck.at.X), ctx.pixels.snap(speck.at.Y))
			-- Solid for most of its life, then fading.
			speck.frame.BackgroundTransparency = math.clamp((elapsed / speck.life - 0.65) / 0.35, 0, 1)
		end
		if elapsed >= seconds then
			connection:Disconnect()
			holder:Destroy()
		end
	end)
end

Transitions.Explosion = function(ctx: Context)
	local card = ctx.card
	local px = ctx.pixels
	local centre = ctx.size / 2
	for i = 1, 3 do
		card.Position = UDim2.fromOffset(ctx.random:NextInteger(-1, 1) * px.size * math.ceil(i / 2), ctx.random:NextInteger(-1, 1) * px.size * math.ceil(i / 2))
		task.wait(0.04)
	end
	card.Position = UDim2.fromOffset(0, 0)
	ctx.sfx("Explosion")
	ctx.theme()
	local pieces = cutCard(ctx, 8, 5, 60)
	card.Visible = false
	ctx.impact()
	-- The fireball sits under the pieces (z 60): it goes off behind the screen.
	local big = ctx.size.Magnitude * 0.5
	task.spawn(function()
		local discs: { Disc } = {}
		for i, ring in BLAST_RINGS do
			local disc = newDisc(ctx.gui, px, centre, ring.color, 0, 50 + i)
			discs[i] = disc
			task.spawn(function()
				growDisc(disc, px.size * 2, big * ring.reach, ring.seconds)
			end)
		end
		task.wait(0.38)
		for step = 1, 5 do
			for i, disc in discs do
				disc.transparency(math.min(1, step / (6 - i * 0.5)))
			end
			task.wait(0.05)
		end
		for _, disc in discs do
			disc.destroy()
		end
	end)
	ashFall(ctx, Opening.CONFIG.ash.seconds)
	-- The pieces fly apart and fade as the other screens' do.
	scatter(ctx, pieces, centre, ctx.size.Y * 1.6, 1.1)
	cleanup(pieces)
end

Opening.Transitions = Transitions

------------------------------------------------------------------------------
-- Preludes: what a villain's effect does while their quote is still playing,
-- before the transition. Each runs alongside the quote with the context, the
-- quote sound and whether it has ended, and stops once the card is gone.
--   Kars      his theme starts on "...is always alone"
--   Kira      the screen trembles from "I did it!"; from "It activated!!"
--             the letters bubble (random case and size) and turn orange and
--             the shaking builds until the explosion
--   Diavolo   from "...Diavolo!" the screen goes red with trailing
--             afterimages; from "Unchanged as ever!" the small King Crimson
--             flashes play, so the flood comes right after the line

type Prelude = (ctx: Context, voice: Sound, ended: () -> boolean) -> ()

-- Waits until the quote reaches `seconds`. False if it ended first or the
-- opening went away.
local function waitQuote(ctx: Context, voice: Sound, ended: () -> boolean, seconds: number): boolean
	while not ended() and voice.TimePosition < seconds do
		if not ctx.card.Parent then
			return false
		end
		RunService.RenderStepped:Wait()
	end
	return not ended() and ctx.card.Parent ~= nil
end

local function cardShowing(ctx: Context): boolean
	return ctx.card.Parent ~= nil and ctx.card.Visible
end

local function preludeSlice(ctx: Context, voice: Sound, ended: () -> boolean)
	waitQuote(ctx, voice, ended, Opening.CONFIG.slice.themeAt)
	if ctx.card.Parent then
		ctx.theme()
	end
end

-- "THE GOLDEN SUN PRESENTS" or a subtitle with each letter randomly
-- swapped in case and grown, `amount` (0..1) of the letters at a time.
local function bubbleText(text: string, size: number, amount: number, rng: Random): string
	local out = table.create(#text)
	for i = 1, #text do
		local c = string.sub(text, i, i)
		if c ~= " " and rng:NextNumber() < amount then
			local flipped = if string.upper(c) == c then string.lower(c) else string.upper(c)
			local grown = math.floor(size * rng:NextNumber(1.05, 1.3) + 0.5)
			c = `<font size="{grown}">{flipped}</font>`
		elseif c == "<" then
			c = "&lt;"
		elseif c == ">" then
			c = "&gt;"
		elseif c == "&" then
			c = "&amp;"
		end
		out[i] = c
	end
	return table.concat(out)
end

local function preludeExplosion(ctx: Context, voice: Sound, ended: () -> boolean)
	local config = Opening.CONFIG.kira
	local canvas = ctx.card:FindFirstChild("Canvas")
	if not canvas or not canvas:IsA("Frame") then
		return
	end
	local presents = canvas:FindFirstChild("Presents")
	local subtitle = canvas:FindFirstChild("Subtitle")
	local rng = ctx.random
	local home = canvas.Position
	if not waitQuote(ctx, voice, ended, config.trembleAt) then
		return
	end
	local trembleFrom = os.clock()
	local bubbling: number? = nil
	local subtitleBase = ""
	local written = ""
	local nextShake, nextBubble = 0, 0
	while cardShowing(ctx) do
		local now = os.clock()
		-- Bubbling starts at "It activated!!" (or when the line ends).
		if not bubbling and (ended() or voice.TimePosition >= config.bubbleAt) then
			bubbling = now
			if presents and presents:IsA("TextLabel") then
				-- The art can't bubble: swap it for the same words as text.
				local art = presents:FindFirstChild("Art")
				if art and art:IsA("ImageLabel") then
					presents.TextTransparency = art.ImageTransparency
					art.Visible = false
				end
				presents.RichText = true
				tween(presents, config.orangeSeconds, { TextColor3 = config.orange }, Enum.EasingStyle.Sine)
			end
			if subtitle and subtitle:IsA("TextLabel") then
				subtitle.RichText = true
				tween(subtitle, config.orangeSeconds, { TextColor3 = config.orange }, Enum.EasingStyle.Sine)
			end
		end
		-- Shake: a faint tremble that grows, then builds hard once bubbling.
		if now >= nextShake then
			local amount: number
			if bubbling then
				amount = config.trembleCanvas + (config.shakeCanvas - config.trembleCanvas) * math.clamp((now - bubbling) / config.buildSeconds, 0, 1)
			else
				amount = config.trembleCanvas * math.clamp((now - trembleFrom) / 2, 0, 1)
			end
			local step = 2 -- one native pixel on the 640 x 360 canvas
			-- Below one native pixel it only moves now and then, so it starts
			-- as a barely-there tremble and grows.
			local reach = math.floor(amount / step + 0.5)
			if reach < 1 and rng:NextNumber() < amount / step then
				reach = 1
			end
			canvas.Position = home + UDim2.fromOffset(rng:NextInteger(-reach, reach) * step, rng:NextInteger(-reach, reach) * step)
			nextShake = now + (if bubbling then 0.04 else 0.07)
		end
		if bubbling and now >= nextBubble then
			nextBubble = now + config.bubbleEvery
			local amount = math.clamp(0.15 + (now - bubbling) / config.buildSeconds * 0.5, 0, 0.6)
			if presents and presents:IsA("TextLabel") then
				presents.Text = bubbleText(Opening.CONFIG.presents.text, presents.TextSize, amount, rng)
			end
			if subtitle and subtitle:IsA("TextLabel") then
				if subtitle.Text ~= written then
					subtitleBase = subtitle.Text
				end
				written = bubbleText(subtitleBase, subtitle.TextSize, amount, rng)
				subtitle.Text = written
			end
		end
		RunService.RenderStepped:Wait()
	end
	canvas.Position = home
end

local function preludeTimeErase(ctx: Context, voice: Sound, ended: () -> boolean)
	local config = Opening.CONFIG.timeErase
	if not waitQuote(ctx, voice, ended, config.redAt) then
		return
	end
	-- The screen goes red, and the sun and text leave red afterimages.
	local red = fill(ctx.fx, "Crimson", Color3.fromRGB(150, 0, 40), 1, 1)
	tween(red, config.redSeconds, { BackgroundTransparency = 0.6 }, Enum.EasingStyle.Sine)
	task.spawn(function()
		while cardShowing(ctx) do
			local ghost = copyCanvas(ctx)
			if ghost and ghost:IsA("GuiObject") then
				for _, item in ghost:GetDescendants() do
					if item:IsA("TextLabel") then
						item.TextColor3 = Color3.fromRGB(255, 60, 90)
						item.TextTransparency = math.max(item.TextTransparency, 0.55)
						tween(item, 0.4, { TextTransparency = 1 }, Enum.EasingStyle.Linear)
					elseif item:IsA("ImageLabel") then
						item.ImageColor3 = Color3.fromRGB(255, 60, 90)
						item.ImageTransparency = math.max(item.ImageTransparency, 0.55)
						tween(item, 0.4, { ImageTransparency = 1 }, Enum.EasingStyle.Linear)
					end
				end
				ghost.Parent = ctx.fx
				local drift = ctx.random:NextInteger(3, 8) * (if ctx.random:NextNumber() < 0.5 then -2 else 2)
				tween(ghost, 0.4, { Position = ghost.Position + UDim2.fromOffset(drift, 0) }, Enum.EasingStyle.Quad)
				task.delay(0.4, function()
					ghost:Destroy()
				end)
			end
			task.wait(config.trailEvery)
		end
	end)
	-- The small flashes, until the line ends.
	if not waitQuote(ctx, voice, ended, config.flashAt) then
		return
	end
	ctx.card:SetAttribute("EraseFlashed", true)
	while not ended() and cardShowing(ctx) do
		eraseFlash(ctx)
	end
end

local Preludes: { [Effect]: Prelude? } = {
	Slice = preludeSlice,
	Explosion = preludeExplosion,
	TimeErase = preludeTimeErase,
}
Opening.Preludes = Preludes

------------------------------------------------------------------------------
-- Theme player: plays the villain's theme once from startAt with a fade-in,
-- then its loop parts in order forever, under the loudness envelope. Moving
-- back to the top of the loop crossfades; a part marked `join` follows the
-- part before it with only a click-free hand-over.

type ThemePlayer = {
	elapsed: () -> number,
	stop: (seconds: number) -> (),
}

-- Seconds a `join` part overlaps the part before it.
local JOIN_SECONDS = 0.05

local function playTheme(entry: Villain, parent: Instance): ThemePlayer?
	local config = Opening.CONFIG
	if not isSet(entry.theme) then
		return nil
	end
	local parts: { LoopPart } = entry.loop or { { id = entry.theme, from = entry.loopFrom } }
	-- Two sounds per loop part, so a part can crossfade into itself.
	local first = newSound("Theme", entry.theme, 0, parent) :: Sound
	first.Looped = false
	local pool: { { Sound } } = {}
	local all: { Sound } = { first }
	for i, part in parts do
		pool[i] = {}
		for k = 1, 2 do
			local sound = newSound(`Theme{i}_{k}`, part.id, 0, parent) :: Sound
			sound.Looped = false
			pool[i][k] = sound
			table.insert(all, sound)
		end
	end

	local current = first
	local nextIndex = 1
	local incoming: Sound? = nil
	local crossing = 0
	local crossLength = 0
	local started = os.clock()
	local stopping: { at: number, seconds: number }? = nil

	first.TimePosition = entry.startAt
	first:Play()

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
		local gain = level()
		local length = current.TimeLength
		local part = parts[nextIndex]
		local overlap = if part.join then JOIN_SECONDS else math.min(config.themeCrossfade, length / 4)
		if incoming == nil and length > 0 and current.TimePosition >= length - overlap then
			local pair = pool[nextIndex]
			local sound = if pair[1] == current then pair[2] else pair[1]
			sound.TimePosition = part.from
			sound:Play()
			incoming = sound
			crossing = 0
			crossLength = overlap
			nextIndex = nextIndex % #parts + 1
		end
		local sound = incoming
		if sound then
			crossing += dt
			local mix = math.clamp(crossing / math.max(crossLength, 0.01), 0, 1)
			current.Volume = gain * (1 - mix)
			sound.Volume = gain * mix
			if mix >= 1 then
				current:Stop()
				current = sound
				incoming = nil
			end
		else
			current.Volume = gain
		end
		local s = stopping
		if s and os.clock() - s.at >= s.seconds then
			connection:Disconnect()
			cleanup(all)
		end
	end)

	return {
		-- Seconds since the theme started (Kars' slashes keep time with it).
		elapsed = function(): number
			if current == first and incoming == nil and first.IsPlaying then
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

	-- Transition effects draw here: above the black, below the sun and text.
	local fx = Instance.new("Frame")
	fx.Name = "Fx"
	fx.BackgroundTransparency = 1
	fx.Size = UDim2.fromScale(1, 1)
	fx.ZIndex = 1
	fx.Parent = card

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
	-- The blurred art has padding around it for the glow: the 96 px sun fills
	-- 128 px of its 160, so drawn at 160 / 128 its sun matches the sharp one.
	local blur = sunImage("Blur", config.images.sunBlur, 160 / 128, Enum.ResamplerMode.Default)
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
	local presentsArt: ImageLabel? = nil
	if isSet(config.images.presents) then
		-- opening_presents.png is the text drawn in Press Start 2P (the Arcade
		-- font) at 5 px per font pixel, 920 x 45. These factors place it exactly
		-- where the text would be at the same TextSize.
		local textSize = config.presents.textSize
		local art = Instance.new("ImageLabel")
		art.Name = "Art"
		art.AnchorPoint = Vector2.new(0.5, 0.5)
		art.Position = UDim2.new(0.5, 0, 0.5, textSize * 0.0559)
		art.Size = UDim2.fromOffset(textSize * 12.848, textSize * 0.6284)
		art.ResampleMode = Enum.ResamplerMode.Default
		art.BackgroundTransparency = 1
		art.Image = config.images.presents
		art.ImageTransparency = 1
		art.ZIndex = 5
		art.Parent = presents
		presents.Text = ""
		presentsArt = art
	end
	local function fadePresents(seconds: number, to: number, style: Enum.EasingStyle)
		local art = presentsArt
		if art then
			tween(art, seconds, { ImageTransparency = to }, style)
		else
			tween(presents, seconds, { TextTransparency = to }, style)
		end
	end

	-- English subtitles for the quote, centred under the text.
	local subtitle = Instance.new("TextLabel")
	subtitle.Name = "Subtitle"
	subtitle.AnchorPoint = Vector2.new(0.5, 0.5)
	subtitle.Position = UDim2.fromOffset(CANVAS_WIDTH / 2, config.presents.subtitleY)
	subtitle.Size = UDim2.fromOffset(CANVAS_WIDTH - 80, 40)
	subtitle.BackgroundTransparency = 1
	subtitle.FontFace = FONT
	subtitle.Text = ""
	subtitle.TextSize = config.presents.subtitleSize
	subtitle.TextColor3 = WHITE
	subtitle.TextTransparency = 1
	subtitle.TextXAlignment = Enum.TextXAlignment.Center
	subtitle.TextYAlignment = Enum.TextYAlignment.Center
	subtitle.TextWrapped = true
	subtitle.ZIndex = 6
	subtitle.Parent = canvas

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
		destroySoon({ gui })
		finishedEvent:Fire()
	end

	local function sfx(id: SfxId): Sound?
		local sound = newSound(`Sfx_{id}`, config.sfx[id], config.sfxVolume * (config.sfxBoost[id] or 1), audio)
		if sound then
			sound.TimePosition = config.sfxTrim[id] or 0
			sound:Play()
			sound.Ended:Once(function()
				sound:Destroy()
			end)
		end
		return sound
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
		fadePresents(config.skipFadeSeconds, 1, Enum.EasingStyle.Linear)
		tween(subtitle, config.skipFadeSeconds, { TextTransparency = 1 }, Enum.EasingStyle.Linear)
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
				if id == config.images.sun or id == config.images.sunBlur or id == config.images.presents then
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
		fadePresents(p.fadeSeconds, 0, Enum.EasingStyle.Sine)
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
		local ctx: Context = {
			gui = gui,
			card = card,
			fx = fx,
			sfx = sfx,
			theme = startTheme,
			themeTime = themeTime,
			impact = impact,
			size = gui.AbsoluteSize,
			random = random,
			pixels = newPixels(gui.AbsoluteSize),
		}
		quote = newSound("Quote", entry.quote, config.voiceVolume, audio)
		local voice = quote
		if voice then
			local ended = false
			voice.Ended:Once(function()
				ended = true
			end)
			voice:Play()
			local prelude = Preludes[entry.effect]
			if prelude then
				task.spawn(function()
					local ok, err = pcall(prelude, ctx, voice, function()
						return ended or state.cancelled or state.skipped
					end)
					if not ok then
						warn("[Opening] prelude failed:", err)
					end
				end)
			end
			-- Subtitles follow the clip: each line shows from its time until the next.
			local lines = entry.subtitles or {}
			local shownLine = 0
			local function followSubtitles()
				local due = 0
				for i, cue in lines do
					if voice.TimePosition + 0.05 >= cue[1] then
						due = i
					end
				end
				if due ~= shownLine and voice.IsPlaying then
					shownLine = due
					subtitle.Text = `"{lines[due][2]}"`
					subtitle.TextTransparency = 1
					tween(subtitle, 0.15, { TextTransparency = 0 }, Enum.EasingStyle.Linear)
				end
			end
			local subtitles = RunService.RenderStepped:Connect(followSubtitles)
			table.insert(connections, subtitles)
			-- Wait for the line to finish; TimeLength stays 0 if it never loaded.
			waitFor(2, function()
				return voice.TimeLength > 0
			end)
			local length = if voice.TimeLength > 0 then voice.TimeLength + 0.5 else p.holdSeconds
			local cutAt = entry.cutAt
			local cut = false
			waitFor(length, function()
				cut = cutAt ~= nil and voice.TimePosition >= cutAt
				return ended or cut
			end)
			subtitles:Disconnect()
			if shownLine > 0 and not cut then
				tween(subtitle, 0.2, { TextTransparency = 1 }, Enum.EasingStyle.Linear)
			end
			-- A cut goes straight into the transition, with no pause.
			if not cut then
				waitFor(p.afterQuote)
			end
		else
			waitFor(p.holdSeconds)
		end
		if state.cancelled or state.skipped then
			return
		end

		state.transitioning = true
		local ok, err = pcall(Transitions[entry.effect], ctx)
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
