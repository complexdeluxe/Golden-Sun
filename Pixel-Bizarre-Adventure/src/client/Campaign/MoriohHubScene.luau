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

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local HubTypes = require(ReplicatedStorage.Shared.Contracts.HubTypes)
local Appearance = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)
local Art = require(ReplicatedStorage.Shared.Data.MoriohHubArt)
local Layout = require(ReplicatedStorage.Shared.Data.PublicHubLayout)
local FighterSprite = require(script.Parent.Parent.Battle.FighterSprite)
local PixelUi = require(script.Parent.Parent.Battle.PixelUi)
local Audio = require(script.Parent.Parent.Audio.Audio)
local Looks = require(script.Parent.Parent.Title.Looks)
local HubAvatar = require(script.Parent.HubAvatar)
local PresetAvatar = require(script.Parent.Parent.Title.PresetAvatar)

-- One full day takes CYCLE seconds; each change of light fades over FADE.
local CYCLE = 600
local FADE = 45
-- The train crosses every TRAIN_EVERY seconds and takes TRAIN_TIME to cross.
local TRAIN_EVERY = 120
-- About 200 map pixels a second, well ahead of the cars.
local TRAIN_TIME = 4
local CAR_SPEED = 110 -- map pixels per second
-- Players are drawn at this size on the FighterSprite 96 x 96 canvas.
local PLAYER_SCALE = 0.5
local STEP_LIFT = table.freeze({ 0, 1, 2, 1, 0, 1, 2, 1 })
local HOVER_GROW = 1.08
local HOVER_LIFT = 2
local HOVER_YELLOW = Color3.fromRGB(255, 214, 64)
local HOVER_TWEEN = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
-- "COMING SOON": shown, held, faded out; at most once per SOON_COOLDOWN.
local SOON_HOLD = 0.8
local SOON_FADE = 0.7
local SOON_COOLDOWN = 4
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
-- Set by playDayTrackNext(): the next scene opens on Morioh Cho Radio
-- (the first day track) whatever the time of day, then carries on as usual.
local dayTrackNext = false

-- The tutorial calls this just before the first hub visit.
local function playDayTrackNext()
	dayTrackNext = true
end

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

	-- Hovering an open building tweens it bigger from its base, lifts it and
	-- grows a yellow outline in round it; its name box lights up with it. The
	-- name boxes themselves don't react to the mouse. Places that aren't open
	-- yet flash "COMING SOON" over the sprite instead, then fade it out.
	local function hitArea(label: ImageLabel, z: number): TextButton
		local button = Instance.new("TextButton")
		button.Name = "Click"
		button.Text = ""
		button.BackgroundTransparency = 1
		button.Size = UDim2.fromScale(1, 1)
		button.ZIndex = z
		button.Parent = label
		return button
	end
	local function comingSoon(key: string, label: ImageLabel, z: number, name: string)
		local sprite = Art.Sprites[key]
		local flash = PixelUi.label(root, key .. "Soon", sprite.x - 24, sprite.y + math.round(sprite.h / 2) - 8, sprite.w + 48, 16,
			"COMING SOON", Color3.fromRGB(16, 12, 24), Enum.TextXAlignment.Center)
		flash.TextSize = NAME_TEXT
		flash.TextStrokeColor3 = Color3.fromRGB(245, 240, 255)
		flash.ZIndex = NAME_Z
		flash.TextTransparency = 1
		flash.TextStrokeTransparency = 1
		local shownAt = -math.huge
		local function showFlash(ignoreCooldown: boolean)
			local now = os.clock()
			if not ignoreCooldown and now - shownAt < SOON_COOLDOWN then return end
			shownAt = now
			flash.TextTransparency, flash.TextStrokeTransparency = 0, 0.15
			flash.Position = UDim2.fromOffset(sprite.x - 24, sprite.y + math.round(sprite.h / 2) - 8)
			TweenService:Create(flash, TweenInfo.new(SOON_FADE, Enum.EasingStyle.Quad, Enum.EasingDirection.In, 0, false, SOON_HOLD), {
				TextTransparency = 1,
				TextStrokeTransparency = 1,
				Position = UDim2.fromOffset(sprite.x - 24, sprite.y + math.round(sprite.h / 2) - 16),
			}):Play()
		end
		local button = hitArea(label, z)
		button.MouseEnter:Connect(function() showFlash(false) end)
		button.Activated:Connect(function()
			showFlash(true)
			onStation("Closed", name)
		end)
	end
	local function building(key: string, z: number)
		local sprite = Art.Sprites[key]
		local label = piece(key, z)
		local action, name = sprite.action, sprite.label
		if not action or not name then return end
		if Art.Construction[key] or Art.Inactive[key] then
			comingSoon(key, label, z, name)
			return
		end
		local pad = Art.OutlinePad
		local ring: ImageLabel? = nil
		local outline = Art.Outlines[key]
		local outlineX, outlineY = if outline then outline.x else 0, if outline then outline.y else 0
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

		local box: TextLabel? = nil
		local stroke: UIStroke? = nil
		local spot = Art.NameBoxes[key]
		if spot then
			local tag = PixelUi.label(root, key .. "Name", spot.x, spot.y, 0, NAME_HEIGHT, string.upper(name), Color3.new(1, 1, 1),
				Enum.TextXAlignment.Center)
			tag.AnchorPoint = Vector2.new(0.5, 0.5)
			tag.AutomaticSize = Enum.AutomaticSize.X
			tag.BackgroundColor3 = NAME_FILL
			tag.BackgroundTransparency = 0.1
			tag.BorderSizePixel = 0
			tag.TextSize = NAME_TEXT
			tag.ZIndex = NAME_Z
			tag.Active = false
			local padding = Instance.new("UIPadding")
			padding.PaddingLeft = UDim.new(0, 5)
			padding.PaddingRight = UDim.new(0, 5)
			padding.Parent = tag
			local edge = Instance.new("UIStroke")
			edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			edge.LineJoinMode = Enum.LineJoinMode.Miter
			edge.Color = NAME_EDGE
			edge.Thickness = 1
			edge.Parent = tag
			box, stroke = tag, edge
		end

		-- 0 at rest, 1 fully hovered; tweened, and everything follows it.
		local amount = Instance.new("NumberValue")
		amount.Name = "Hover"
		amount.Parent = label
		local function place(t: number)
			local grow = 1 + (HOVER_GROW - 1) * t
			local w, h = math.round(sprite.w * grow), math.round(sprite.h * grow)
			local x = sprite.x - math.round((w - sprite.w) / 2)
			local y = sprite.y + sprite.h - h - math.round(HOVER_LIFT * t)
			label.Position = UDim2.fromOffset(x, y)
			label.Size = UDim2.fromOffset(w, h)
			local edge = ring
			if edge then
				-- The outline grows outwards from the sprite's own edge.
				local p = pad * t
				local sx, sy = w / sprite.w, h / sprite.h
				edge.Visible = t > 0.02
				edge.Position = UDim2.fromOffset(x - p * sx, y - p * sy)
				edge.Size = UDim2.fromOffset(w + p * sx * 2, h + p * sy * 2)
				edge.ImageRectOffset = Vector2.new(outlineX + pad - p, outlineY + pad - p)
				edge.ImageRectSize = Vector2.new(sprite.w + p * 2, sprite.h + p * 2)
			end
			local tag, line = box, stroke
			if tag and line then
				line.Color = NAME_EDGE:Lerp(HOVER_YELLOW, t)
				line.Thickness = 1 + t
				tag.TextColor3 = Color3.new(1, 1, 1):Lerp(HOVER_YELLOW, t)
			end
		end
		place(0)
		amount.Changed:Connect(place)
		local function hover(on: boolean)
			TweenService:Create(amount, HOVER_TWEEN, { Value = if on then 1 else 0 }):Play()
		end
		local button = hitArea(label, z)
		button.MouseEnter:Connect(function() hover(true) end)
		button.MouseLeave:Connect(function() hover(false) end)
		button.Activated:Connect(function()
			hover(false)
			onStation(action, name)
		end)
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
	type Walker = {
		holder: Frame, sprite: Frame?, x: number?, facingLeft: boolean, look: string?, stepDistance: number,
		avatar: (HubAvatar.Avatar | PresetAvatar.View)?, preset: PresetAvatar.View?, rigLayer: Frame?, avatarReady: boolean,
	}
	local walkers: { [Player]: Walker } = {}
	local function walkerFor(player: Player): Walker
		local found = walkers[player]
		if found then return found end
		local holder = PixelUi.frame(root, player.Name, 0, 0, 96, 96)
		local size = Instance.new("UIScale")
		size.Scale = PLAYER_SCALE
		size.Parent = holder
		local walker: Walker = { holder = holder, facingLeft = false, stepDistance = 0, avatarReady = false }
		walkers[player] = walker
		return walker
	end
	local function updateAppearance(walker: Walker, player: Player, appearance: Appearance.Appearance?)
		if appearance and walker.preset then
			walker.preset.set(appearance)
			return
		end
		if not appearance and walker.avatar and not walker.preset then return end
		if walker.rigLayer then walker.rigLayer:Destroy() end
		local layer = PixelUi.frame(walker.holder, "Avatar", 0, 0, 96, 96)
		layer.Visible = false
		walker.rigLayer, walker.avatarReady, walker.preset = layer, false, nil
		local function ready()
			if layer.Parent == nil or walker.rigLayer ~= layer then return end
			walker.avatarReady = true
			layer.Visible = true
			if walker.sprite then walker.sprite:Destroy(); walker.sprite = nil end
		end
		if appearance then
			local preset = PresetAvatar.mount(layer, appearance, ready, PresetAvatar.BattleFraming)
			walker.preset, walker.avatar = preset, preset
		else
			walker.avatar = HubAvatar.mount(layer, player, ready)
		end
	end

	local function dropWalker(player: Player)
		local walker = walkers[player]
		if walker then walker.holder:Destroy() end
		walkers[player] = nil
	end
	local leaving = Players.PlayerRemoving:Connect(dropWalker)

	local function placePlayers(deltaTime: number)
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
			local encoded = player:GetAttribute("PBA_HubLook")
			local look = if type(encoded) == "string" then encoded else nil
			local lastX = walker.x
			local facingLeft = if lastX and math.abs(x - lastX) > 0.05 then x < lastX else walker.facingLeft
			local sprite = walker.sprite
			local lookChanged = look ~= walker.look
			if not walker.avatar or lookChanged or (not walker.avatarReady and (not sprite or facingLeft ~= walker.facingLeft)) then
				local skin, hair, tint = string.match(look or "", "^([^/]+)/([^/]+)/(.*)$")
				local appearance: Appearance.Appearance? = if skin and hair then {
					skinToneId = skin :: Appearance.SkinToneId, hairStyleId = hair :: Appearance.HairStyleId,
					hairColorHex = if tint ~= "" then tint else nil,
				} else nil
				if not walker.avatar or lookChanged then updateAppearance(walker, player, appearance) end
				if not walker.avatarReady then
					if sprite then sprite:Destroy() end
					local sprites = if appearance then Looks.spritesFor(appearance) else nil
					sprite = FighterSprite.create(walker.holder, if appearance then nil else "PlayerIdle", facingLeft, appearance, sprites)
					walker.sprite = sprite
				else
					sprite = walker.sprite
				end
			end
			walker.look, walker.facingLeft = look, facingLeft
			walker.x = x
			local velocity = hrp.AssemblyLinearVelocity
			if walker.avatar then walker.avatar.update(deltaTime, velocity) end
			if sprite then
				local speed = Vector2.new(velocity.X, velocity.Z).Magnitude
				local walking = speed > 0.5
				if walking then
					walker.stepDistance = (walker.stepDistance + speed / Layout.StudsPerPixel * deltaTime) % (#STEP_LIFT * 2)
				else
					walker.stepDistance = 0
				end
				local lift = if walking and not GuiService.ReducedMotionEnabled
					then STEP_LIFT[math.floor(walker.stepDistance / 2) % #STEP_LIFT + 1] else 0
				sprite.Position = UDim2.fromOffset(0, -lift)
			end
			-- The UIScale shrinks the 96 px canvas from its top-left corner.
			walker.holder.Position = UDim2.fromOffset(math.round(x - 48 * PLAYER_SCALE), math.round(y - FighterSprite.FEET_ROW * PLAYER_SCALE))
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
		-- In the Music group, so the music volume setting applies.
		sound.SoundGroup = Audio.groupFor("Music")
		sound.Parent = SoundService
		sound.Ended:Connect(function()
			if current == sound and phase == which then playNext(which) end
		end)
		current = sound
		sound:Play()
		if old then TweenService:Create(sound, TweenInfo.new(MUSIC_FADE), { Volume = MUSIC_VOLUME }):Play() end
	end
	local openOnDayTrack = dayTrackNext
	dayTrackNext = false
	local function updateMusic(night: number)
		local which: Phase = if night >= 0.5 then "Night" else "Day"
		if which == phase then return end
		phase = which
		if openOnDayTrack and which == "Day" then
			-- Straight from the tutorial: Morioh Cho Radio, then the rotation
			-- for the real time of day.
			openOnDayTrack = false
			askedFirstDay = true
			turn.Day = 1
			playNext(which, Art.Music.Day[1])
			return
		end
		openOnDayTrack = false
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
		placePlayers(dt)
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

return table.freeze({ new = new, playDayTrackNext = playDayTrackNext })
