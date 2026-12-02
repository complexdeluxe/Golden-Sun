--!strict
-- The Morioh hub drawn as one 640 x 360 pixel-art screen.
--
-- The 3D town (PublicHubWorld) still carries movement and replication, but
-- nobody sees it: this scene covers the screen and draws each character as a
-- small sprite at its position on the map. Open buildings (and their name
-- boxes) are buttons that call onStation with their action and label.
--
-- Day and night crossfade on server time, so every player in a server sees
-- the same sky. The train also runs on server time; cars are local and random.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local HubTypes = require(ReplicatedStorage.Shared.Contracts.HubTypes)
local Art = require(ReplicatedStorage.Shared.Data.MoriohHubArt)
local Layout = require(ReplicatedStorage.Shared.Data.PublicHubLayout)
local FighterSprite = require(script.Parent.Parent.Battle.FighterSprite)
local PixelUi = require(script.Parent.Parent.Battle.PixelUi)

-- One full day takes CYCLE seconds; each change of light fades over FADE.
local CYCLE = 600
local FADE = 45
-- The train crosses every TRAIN_EVERY seconds and takes TRAIN_TIME to cross.
local TRAIN_EVERY = 120
local TRAIN_TIME = 9
local CAR_SPEED = 120 -- map pixels per second
-- Players are drawn at this size on the FighterSprite 96 x 96 canvas.
local PLAYER_SCALE = 0.5
local FEET_ROW = 88
local HOVER_GROW = 1.08
local HOVER_LIFT = 2
local HOVER_YELLOW = Color3.fromRGB(255, 214, 64)
local NAME_HEIGHT = 16
local MUSIC_VOLUME = 0.5
local MUSIC_FADE = 2.5
local NAME_TEXT = 12
local NAME_Z = 2000
local NAME_FILL = Color3.fromRGB(28, 20, 44)
local NAME_EDGE = Color3.fromRGB(140, 96, 210)

type Sprite = Art.Sprite
export type Scene = {
	setVisible: (visible: boolean) -> (),
	setWorldBoss: (active: boolean) -> (),
	destroy: () -> (),
}

-- 0 in full day, 1 in full night.
local function nightness(now: number): number
	local t = now % CYCLE
	local half = CYCLE / 2
	if t < half - FADE then return 0 end
	if t < half then return (t - (half - FADE)) / FADE end
	if t < CYCLE - FADE then return 1 end
	return 1 - (t - (CYCLE - FADE)) / FADE
end

-- claimFirstDay asks the server whether this is the player's first daytime
-- ever (and records it); it may yield.
local function new(
	parent: GuiObject,
	onStation: (HubTypes.PublicHubStation, string) -> (),
	claimFirstDay: (() -> boolean)?
): Scene
	local root = PixelUi.frame(parent, "MoriohHub", 0, 0, Art.Width, Art.Height)
	root.ClipsDescendants = true
	root.ZIndex = 0
	local scale = Instance.new("UIScale")
	scale.Scale = 0.5
	scale.Parent = root

	local nightImages: { ImageLabel } = {}
	local function image(name: string, x: number, y: number, w: number, h: number, z: number, day: string, night: string, sheet: Sprite?): ImageLabel
		local label = Instance.new("ImageLabel")
		label.Name = name
		label.BackgroundTransparency = 1
		label.BorderSizePixel = 0
		label.Position = UDim2.fromOffset(x, y)
		label.Size = UDim2.fromOffset(w, h)
		label.ZIndex = z
		label.Image = day
		label.ResampleMode = Enum.ResamplerMode.Pixelated
		if sheet then
			label.ImageRectOffset = Vector2.new(sheet.sheetX, sheet.sheetY)
			label.ImageRectSize = Vector2.new(sheet.w, sheet.h)
		end
		label.Parent = root
		local dark = label:Clone()
		dark.Name = "Night"
		dark.Position = UDim2.fromScale(0, 0)
		dark.Size = UDim2.fromScale(1, 1)
		dark.Image = night
		dark.ImageTransparency = 1
		dark.Parent = label
		table.insert(nightImages, dark)
		return label
	end
	local function piece(key: string, z: number, x: number?, y: number?): ImageLabel
		local sprite = Art.Sprites[key]
		return image(key, x or sprite.x, y or sprite.y, sprite.w, sprite.h, z, Art.Images.SheetDay, Art.Images.SheetNight, sprite)
	end

	-- Layers, back to front: sky and street, the train, the back row, cars,
	-- then the plaza where buildings and players sort by where they stand.
	image("Background", 0, 0, Art.Width, Art.Height, 1, Art.Images.BackgroundDay, Art.Images.BackgroundNight)
	local train = piece("train", 3)
	train.Visible = false

	-- Hovering an open building lifts it, grows it from its base and rings
	-- it in yellow. Under-construction places are washed out in the sheets
	-- and never react. Open places keep a name box on screen.
	local function building(key: string, z: number)
		local sprite = Art.Sprites[key]
		local label = piece(key, z)
		local action, name = sprite.action, sprite.label
		if not action or not name or Art.Construction[key] or Art.Inactive[key] then return end
		local pad = Art.OutlinePad
		local ring: ImageLabel? = nil
		local outline = Art.Outlines[key]
		if outline then
			local edge = Instance.new("ImageLabel")
			edge.Name = key .. "Outline"
			edge.BackgroundTransparency = 1
			edge.Image = Art.Images.Outline
			edge.ImageRectOffset = Vector2.new(outline.x, outline.y)
			edge.ImageRectSize = Vector2.new(sprite.w + pad * 2, sprite.h + pad * 2)
			edge.ResampleMode = Enum.ResamplerMode.Pixelated
			edge.ZIndex = z - 1
			edge.Visible = false
			edge.Parent = root
			ring = edge
		end
		local function place(grow: number, lift: number)
			local w, h = math.round(sprite.w * grow), math.round(sprite.h * grow)
			local x = sprite.x - math.round((w - sprite.w) / 2)
			local y = sprite.y + sprite.h - h - lift
			label.Position = UDim2.fromOffset(x, y)
			label.Size = UDim2.fromOffset(w, h)
			local edge = ring
			if edge then
				local p = math.round(pad * grow)
				edge.Position = UDim2.fromOffset(x - p, y - p)
				edge.Size = UDim2.fromOffset(w + p * 2, h + p * 2)
			end
		end
		place(1, 0)
		local function hover(on: boolean)
			if on then place(HOVER_GROW, HOVER_LIFT) else place(1, 0) end
			local edge = ring
			if edge then edge.Visible = on end
		end
		local function open()
			hover(false)
			onStation(action, name)
		end
		local button = Instance.new("TextButton")
		button.Name = "Click"
		button.Text = ""
		button.BackgroundTransparency = 1
		button.Size = UDim2.fromScale(1, 1)
		button.ZIndex = z
		button.Parent = label
		button.MouseEnter:Connect(function() hover(true) end)
		button.MouseLeave:Connect(function() hover(false) end)
		button.Activated:Connect(open)

		local spot = Art.NameBoxes[key]
		if spot then
			local box = PixelUi.button(root, key .. "Name", spot.x, spot.y, 0, NAME_HEIGHT, string.upper(name))
			box.AnchorPoint = Vector2.new(0.5, 0.5)
			box.AutomaticSize = Enum.AutomaticSize.X
			box.BackgroundColor3 = NAME_FILL
			box.BackgroundTransparency = 0.1
			box.BorderSizePixel = 0
			box.TextSize = NAME_TEXT
			box.TextColor3 = Color3.new(1, 1, 1)
			box.ZIndex = NAME_Z
			local padding = Instance.new("UIPadding")
			padding.PaddingLeft = UDim.new(0, 5)
			padding.PaddingRight = UDim.new(0, 5)
			padding.Parent = box
			local stroke = Instance.new("UIStroke")
			stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			stroke.LineJoinMode = Enum.LineJoinMode.Miter
			stroke.Color = NAME_EDGE
			stroke.Thickness = 1
			stroke.Parent = box
			box.MouseEnter:Connect(function()
				hover(true)
				stroke.Color = HOVER_YELLOW
			end)
			box.MouseLeave:Connect(function()
				hover(false)
				stroke.Color = NAME_EDGE
			end)
			box.Activated:Connect(open)
		end
	end
	-- Depth: each plaza piece takes an even ZIndex from its base so its
	-- outline (one below) never covers a neighbour.
	for _, key in Art.BackRow do building(key, 6) end
	for _, key in Art.Plaza do
		local sprite = Art.Sprites[key]
		building(key, 2 * (10 + sprite.y + sprite.h))
	end
	local statue = Art.Sprites.statue
	local aura = piece("statue_aura", 2 * (10 + statue.y + statue.h) - 1)
	aura.Visible = false

	-- Cars ------------------------------------------------------------------
	local cars: { { label: ImageLabel, x: number, step: number } } = {}
	local nextCar = os.clock() + math.random(4, 12)
	local function spawnCar()
		local color = Art.CarColors[math.random(1, #Art.CarColors)]
		local leftward = math.random() < 0.5
		local key = if leftward then `car_{color}_left` else `car_{color}`
		local sprite = Art.Sprites[key]
		local x = if leftward then Art.Width else -sprite.w
		local label = piece(key, 8, x, sprite.y + (if leftward then -4 else 0))
		table.insert(cars, { label = label, x = x, step = if leftward then -CAR_SPEED else CAR_SPEED })
	end

	-- Players ---------------------------------------------------------------
	type Walker = { holder: Frame, sprite: Frame, x: number, facingLeft: boolean }
	local walkers: { [Player]: Walker } = {}
	local function walkerFor(player: Player): Walker
		local found = walkers[player]
		if found then return found end
		local holder = PixelUi.frame(root, player.Name, 0, 0, 96, 96)
		local size = Instance.new("UIScale")
		size.Scale = PLAYER_SCALE
		size.Parent = holder
		local walker = { holder = holder, sprite = FighterSprite.create(holder, "PlayerIdle", false), x = 0, facingLeft = false }
		walkers[player] = walker
		return walker
	end
	local function dropWalker(player: Player)
		local walker = walkers[player]
		if walker then walker.holder:Destroy() end
		walkers[player] = nil
	end
	local leaving = Players.PlayerRemoving:Connect(dropWalker)

	local function placePlayers()
		local seen: { [Player]: boolean } = {}
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local hrp = if character then character:FindFirstChild("HumanoidRootPart") else nil
			if not hrp or not hrp:IsA("BasePart") then continue end
			local position = hrp.Position
			local x = (position.X - Layout.WorldX) / Layout.StudsPerPixel + Art.Width / 2
			local y = (position.Z - Layout.WorldZ) / Layout.StudsPerPixel + Art.Height / 2
			if x < 0 or x > Art.Width or y < 0 or y > Art.Height or math.abs(position.Y - Layout.WorldY) > 20 then continue end
			seen[player] = true
			local walker = walkerFor(player)
			if math.abs(x - walker.x) > 0.05 then
				local facingLeft = x < walker.x
				if facingLeft ~= walker.facingLeft then
					walker.facingLeft = facingLeft
					walker.sprite:Destroy()
					walker.sprite = FighterSprite.create(walker.holder, "PlayerIdle", facingLeft)
				end
			end
			walker.x = x
			-- The UIScale shrinks the 96 px canvas from its top-left corner.
			walker.holder.Position = UDim2.fromOffset(math.round(x - 48 * PLAYER_SCALE), math.round(y - FEET_ROW * PLAYER_SCALE))
			walker.holder.ZIndex = 2 * (10 + math.round(y))
		end
		for player in walkers do
			if not seen[player] then dropWalker(player) end
		end
	end

	-- Music -----------------------------------------------------------------
	-- Day and night each loop their own tracks in turn, starting from a random
	-- one. Changing between them fades the old track out. The first daytime a
	-- player ever sees always opens with Morioh Cho Radio.
	type Phase = "Day" | "Night"
	local phase: Phase? = nil
	local current: Sound? = nil
	local turn: { [Phase]: number } = { Day = math.random(1, #Art.Music.Day), Night = math.random(1, #Art.Music.Night) }
	local askedFirstDay = false
	local closed = false
	local function fadeOut(sound: Sound)
		local tween = TweenService:Create(sound, TweenInfo.new(MUSIC_FADE), { Volume = 0 })
		tween.Completed:Connect(function() sound:Destroy() end)
		tween:Play()
	end
	local playNext: (Phase, string?) -> ()
	function playNext(which: Phase, forced: string?)
		local old = current
		current = nil
		if old then fadeOut(old) end
		if closed then return end
		local list = Art.Music[which]
		local id = forced
		if not id then
			turn[which] = turn[which] % #list + 1
			id = list[turn[which]]
		end
		local sound = Instance.new("Sound")
		sound.Name = "HubMusic"
		sound.SoundId = id :: string
		sound.Volume = if old then 0 else MUSIC_VOLUME
		sound.Parent = SoundService
		sound.Ended:Connect(function()
			if current == sound and phase == which then playNext(which) end
		end)
		current = sound
		sound:Play()
		if old then TweenService:Create(sound, TweenInfo.new(MUSIC_FADE), { Volume = MUSIC_VOLUME }):Play() end
	end
	local function updateMusic(night: number)
		local which: Phase = if night >= 0.5 then "Night" else "Day"
		if which == phase then return end
		phase = which
		if which == "Day" and not askedFirstDay and claimFirstDay then
			askedFirstDay = true
			local claim = claimFirstDay
			task.spawn(function()
				local ok, first = pcall(claim)
				if closed or phase ~= "Day" then return end
				if ok and first == true then
					-- Morioh Cho Radio, then the rotation carries on after it.
					turn.Day = 1
					playNext("Day", Art.Music.Day[1])
				else
					playNext("Day")
				end
			end)
			return
		end
		playNext(which)
	end

	local function frame(dt: number)
		local now = workspace:GetServerTimeNow()
		local night = nightness(now)
		updateMusic(night)
		if not root.Visible then return end
		for index = #nightImages, 1, -1 do
			local dark = nightImages[index]
			if dark.Parent then
				dark.ImageTransparency = 1 - night
			else
				table.remove(nightImages, index)
			end
		end
		-- The train: one pass every TRAIN_EVERY seconds, the same for everyone.
		local into = now % TRAIN_EVERY
		local trainSprite = Art.Sprites.train
		train.Visible = into < TRAIN_TIME
		if train.Visible then
			local x = -trainSprite.w + (Art.Width + trainSprite.w) * (into / TRAIN_TIME)
			train.Position = UDim2.fromOffset(math.round(x), trainSprite.y)
		end
		if os.clock() >= nextCar then
			nextCar = os.clock() + math.random(14, 32)
			spawnCar()
		end
		for index = #cars, 1, -1 do
			local car = cars[index]
			car.x += car.step * dt
			car.label.Position = UDim2.fromOffset(math.round(car.x), car.label.Position.Y.Offset)
			if car.x < -80 or car.x > Art.Width + 80 then
				car.label:Destroy()
				table.remove(cars, index)
			end
		end
		placePlayers()
	end
	frame(0)
	local render = RunService.RenderStepped:Connect(frame)

	return table.freeze({
		setVisible = function(visible: boolean)
			root.Visible = visible
		end,
		setWorldBoss = function(active: boolean)
			aura.Visible = active
		end,
		destroy = function()
			render:Disconnect()
			leaving:Disconnect()
			closed = true
			local sound = current
			current = nil
			if sound then fadeOut(sound) end
			root:Destroy()
		end,
	})
end

return table.freeze({ new = new })
