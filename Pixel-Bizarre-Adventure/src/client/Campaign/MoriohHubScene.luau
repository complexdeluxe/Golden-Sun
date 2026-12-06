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
local MapTypes = require(ReplicatedStorage.Shared.Contracts.MapTypes)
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
-- The train crosses every TRAIN_EVERY seconds and takes TRAIN_TIME to cross (tricky to click!).
local TRAIN_EVERY = 55
-- Fast express train crossing across the top rail (~260 map pixels/sec).
local TRAIN_TIME = 3.1
local CAR_SPEED_MIN = 82 -- randomized per-car speed range (map px/sec)
local CAR_SPEED_MAX = 168
local DIAMOND_CAR_CHANCE = 0.03
local GOLDEN_CAR_CHANCE = 0.12
local DIAMOND_TRAIN_CHANCE = 0.06
local GOLDEN_TRAIN_CHANCE = 0.20
local DIAMOND_ICE = Color3.fromRGB(122, 244, 255)
local SFX_TRAIN_PASS = "rbxassetid://9114221580"
local SFX_BOOM = "rbxassetid://9114221735"
-- Players are drawn at this size on the FighterSprite 96 x 96 canvas.
local PLAYER_SCALE = 0.5
local STEP_LIFT = table.freeze({ 0, 1, 2, 1, 0, 1, 2, 1 })
local HOVER_GROW = 1.07
local HOVER_LIFT = 2
local HOVER_YELLOW = Color3.fromRGB(255, 214, 64)
local HOVER_TWEEN = TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
-- "COMING SOON": shown, held, faded out; at most once per SOON_COOLDOWN.
local SOON_HOLD = 0.8
local SOON_FADE = 0.7
local SOON_COOLDOWN = 4
local NAME_HEIGHT = 13
local MUSIC_VOLUME = 0.5
local MUSIC_FADE = 2.5
local NAME_TEXT = 9
local NAME_Z = 2000
local NAME_FILL = Color3.fromRGB(28, 20, 44)
local NAME_EDGE = Color3.fromRGB(140, 96, 210)

-- Distinct textured sign board themes per Morioh building (wood, neon marquee, clinic plate, corkboard, etc.)
local SIGN_STYLES: { [string]: { fill: Color3, edge: Color3, trim: Color3, text: Color3 } } = {
	hall = { fill = Color3.fromRGB(54, 34, 24), edge = Color3.fromRGB(162, 114, 68), trim = Color3.fromRGB(218, 174, 96), text = Color3.fromRGB(255, 240, 210) },
	blacksmith = { fill = Color3.fromRGB(46, 30, 24), edge = Color3.fromRGB(186, 98, 52), trim = Color3.fromRGB(240, 146, 72), text = Color3.fromRGB(255, 232, 200) },
	darby = { fill = Color3.fromRGB(58, 14, 32), edge = Color3.fromRGB(246, 198, 72), trim = Color3.fromRGB(230, 62, 92), text = Color3.fromRGB(255, 236, 152) },
	clinic = { fill = Color3.fromRGB(18, 44, 58), edge = Color3.fromRGB(84, 224, 216), trim = Color3.fromRGB(180, 252, 248), text = Color3.fromRGB(224, 255, 252) },
	bazaar = { fill = Color3.fromRGB(48, 24, 62), edge = Color3.fromRGB(238, 168, 66), trim = Color3.fromRGB(224, 82, 74), text = Color3.fromRGB(255, 242, 204) },
	expeditions = { fill = Color3.fromRGB(64, 44, 26), edge = Color3.fromRGB(178, 134, 82), trim = Color3.fromRGB(228, 192, 118), text = Color3.fromRGB(255, 246, 218) },
	station = { fill = Color3.fromRGB(24, 34, 64), edge = Color3.fromRGB(234, 196, 86), trim = Color3.fromRGB(122, 168, 242), text = Color3.fromRGB(255, 244, 196) },
}

type Sprite = Art.Sprite
export type Scene = {
	setVisible: (visible: boolean) -> (),
	setWorldBoss: (active: boolean) -> (),
	setTraffic: (offer: MapTypes.TrafficOffer?) -> (),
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
	claimFirstDay: (() -> boolean)?,
	callbacks: {
		onClickTraffic: ((offerId: string, source: MapTypes.TrafficSource, cx: number, cy: number) -> boolean)?,
		onInspectPlayer: ((player: Player) -> ())?,
	}?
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

	-- Layers, back to front: sky and street, the train + track rattle strip, the back row, cars,
	-- then the plaza where buildings and players sort by where they stand.
	image("Background", 0, 0, Art.Width, Art.Height, 1, Art.Images.BackgroundDay, Art.Images.BackgroundNight)
	-- Subtle rail shimmer strip under the train that rattles while the train passes.
	local railStrip = PixelUi.frame(root, "TrainRailVfx", 0, Art.Sprites.train.y + Art.Sprites.train.h - 2, Art.Width, 2, Color3.fromRGB(190, 184, 214))
	railStrip.BackgroundTransparency = 0.78
	railStrip.Visible = false
	railStrip.ZIndex = 2
	local train = piece("train", 3)
	train.Visible = false
	local trainTier: "Normal" | "Gold" | "Diamond" = "Normal"
	local trainDestroyedPass = -1
	local trainLastPass = -1
	local trainSparkTimer = 0
	local activeOffer: MapTypes.TrafficOffer? = nil
	local offerTrainActive = false
	local offerTrainStart = 0
	local claimedOfferId: string? = nil
	local lastTrafficClickAt = 0
	local function drawCrackLayer(target: GuiObject, w: number, h: number, hitsDone: number)
		local old = target:FindFirstChild("CrackLayer")
		if old then old:Destroy() end
		local layer = Instance.new("Frame")
		layer.Name = "CrackLayer"
		layer.BackgroundTransparency = 1
		layer.BorderSizePixel = 0
		layer.Size = UDim2.fromScale(1, 1)
		layer.ZIndex = (if target:IsA("GuiObject") then target.ZIndex else 8) + 2
		layer.Parent = target
		local segs = if hitsDone >= 2
			then { { 0.2, 0.25, 0.55, 0.72, 26 }, { 0.45, 0.18, 0.45, 0.8, -32 }, { 0.72, 0.2, 0.55, 0.75, 42 } }
			else { { 0.32, 0.3, 0.45, 0.65, 28 }, { 0.62, 0.22, 0.45, 0.58, -28 } }
		for _, seg in segs do
			local f = Instance.new("Frame")
			f.BorderSizePixel = 0
			f.BackgroundColor3 = Color3.fromHex("#092438")
			f.Position = UDim2.fromScale(seg[1], seg[2])
			f.Size = UDim2.fromOffset(math.max(4, math.round(w * seg[3])), 2)
			f.Rotation = seg[5]
			f.ZIndex = layer.ZIndex + 1
			f.Parent = layer
		end
	end
	local function playHubSfx(id: string, volume: number)
		local s = Instance.new("Sound")
		s.Name = "HubVfxSfx"
		s.SoundId = id
		s.Volume = volume
		s.SoundGroup = Audio.groupFor("Sfx")
		s.Parent = SoundService
		s.Ended:Once(function() s:Destroy() end)
		s:Play()
	end
	local function spawnExplosion(cx: number, cy: number, golden: boolean, rewardLabel: string?, diamond: boolean?)
		playHubSfx(SFX_BOOM, 0.55)
		local palette = if diamond
			then { Color3.new(1, 1, 1), DIAMOND_ICE, Color3.fromRGB(66, 198, 255) }
			elseif golden
			then { Color3.fromRGB(255, 244, 150), Color3.fromRGB(255, 206, 52), Color3.fromRGB(255, 162, 24) }
			else { Color3.fromRGB(255, 232, 128), Color3.fromRGB(255, 118, 28), Color3.fromRGB(218, 42, 28), Color3.fromRGB(96, 88, 108) }
		local count = if diamond or golden then 16 else 12
		for i = 1, count do
			local ang = (i / count) * math.pi * 2 + math.random() * 0.4
			local dist = math.random(10, if diamond or golden then 34 else 24)
			local sz = math.random(3, 6)
			local p = PixelUi.frame(root, "BoomPx", math.round(cx), math.round(cy), sz, sz, palette[(i % #palette) + 1])
			p.ZIndex = NAME_Z + 10
			local tw = TweenService:Create(p, TweenInfo.new(0.42 + math.random() * 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = UDim2.fromOffset(math.round(cx + math.cos(ang) * dist), math.round(cy + math.sin(ang) * dist - 6)),
				Size = UDim2.fromOffset(1, 1),
				BackgroundTransparency = 1,
			})
			tw.Completed:Once(function() if p.Parent then p:Destroy() end end)
			tw:Play()
		end
		if rewardLabel then
			local popColor = if diamond then DIAMOND_ICE else Color3.fromRGB(255, 228, 92)
			local pop = PixelUi.label(root, "GoldPop", math.round(cx), math.round(cy - 14), 0, 14, rewardLabel, popColor, Enum.TextXAlignment.Center)
			pop.AnchorPoint = Vector2.new(0.5, 0.5)
			pop.AutomaticSize = Enum.AutomaticSize.X
			pop.TextTruncate = Enum.TextTruncate.None
			pop.TextSize = 11
			pop.TextStrokeColor3 = Color3.fromRGB(24, 14, 4)
			pop.TextStrokeTransparency = 0
			pop.ZIndex = NAME_Z + 15
			local tw = TweenService:Create(pop, TweenInfo.new(1.0, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = UDim2.fromOffset(math.round(cx), math.round(cy - 38)),
				TextTransparency = 1,
				TextStrokeTransparency = 1,
			})
			tw.Completed:Once(function() if pop.Parent then pop:Destroy() end end)
			tw:Play()
		end
	end
	local function spawnSparkle(px: number, py: number, diamond: boolean?)
		local col = if diamond then (if math.random() < 0.45 then Color3.new(1, 1, 1) else DIAMOND_ICE) else Color3.fromRGB(255, 236, 118)
		local sp = PixelUi.frame(root, "GoldSpark", math.round(px), math.round(py), 3, 3, col)
		sp.ZIndex = 9
		local tw = TweenService:Create(sp, TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(math.round(px + math.random(-8, 8)), math.round(py - math.random(6, 14))),
			BackgroundTransparency = 1,
		})
		tw.Completed:Once(function() if sp.Parent then sp:Destroy() end end)
		tw:Play()
	end
	-- Train click hitbox (lowest ZIndex = 3 so buildings/players always take priority; small tricky window!).
	local trainBtn = Instance.new("TextButton")
	trainBtn.Name = "TrainClick"
	trainBtn.Text = ""
	trainBtn.BackgroundTransparency = 1
	trainBtn.Size = UDim2.fromScale(1, 1)
	trainBtn.ZIndex = 3
	trainBtn.Parent = train
	local function paintVehicle(target: ImageLabel, tier: "Normal" | "Gold" | "Diamond")
		local tint = if tier == "Diamond" then DIAMOND_ICE elseif tier == "Gold" then Color3.fromRGB(255, 224, 72) else Color3.new(1, 1, 1)
		target.ImageColor3 = tint
		local darkCopy = target:FindFirstChild("Night")
		if darkCopy and darkCopy:IsA("ImageLabel") then
			darkCopy.ImageColor3 = tint
		end
	end
	local function clearCrackLayer(target: GuiObject)
		local old = target:FindFirstChild("CrackLayer")
		if old then old:Destroy() end
	end
	local function applyTrainVisual(tier: "Normal" | "Gold" | "Diamond", clicksDone: number)
		trainTier = tier
		paintVehicle(train, tier)
		if clicksDone > 0 then
			drawCrackLayer(train, Art.Sprites.train.w, Art.Sprites.train.h, clicksDone)
		else
			clearCrackLayer(train)
		end
	end
	trainBtn.Activated:Connect(function()
		if not train.Visible then return end
		local cx = train.Position.X.Offset + train.Size.X.Offset // 2
		local cy = train.Position.Y.Offset + train.Size.Y.Offset // 2
		local offer = activeOffer
		if offerTrainActive and offer and (offer.source == "DiamondTrain" or offer.source == "GoldenTrain") then
			local nowClick = os.clock()
			if nowClick - lastTrafficClickAt < 0.14 then return end
			lastTrafficClickAt = nowClick
			if callbacks and callbacks.onClickTraffic then
				local ok = callbacks.onClickTraffic(offer.id, offer.source, cx, cy)
				if not ok then return end
			end
			if offer.clicks + 1 < offer.requiredClicks then
				playHubSfx(SFX_BOOM, 0.35)
				applyTrainVisual("Diamond", offer.clicks + 1)
				return
			end
			claimedOfferId = offer.id
			offerTrainActive = false
			train.Visible = false
			railStrip.Visible = false
			clearCrackLayer(train)
			if offer.source == "DiamondTrain" then
				spawnExplosion(cx, cy, true, "+180 YEN! DIAMOND TRAIN!", true)
			else
				spawnExplosion(cx, cy, true, "+100 YEN! GOLDEN TRAIN!", false)
			end
			return
		end
		local pass = math.floor(workspace:GetServerTimeNow() / TRAIN_EVERY)
		trainDestroyedPass = pass
		train.Visible = false
		railStrip.Visible = false
		spawnExplosion(cx, cy, false, "BOOM!", false)
	end)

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
		local signStyle = SIGN_STYLES[key]
		local signFill = if signStyle then signStyle.fill else NAME_FILL
		local signEdge = if signStyle then signStyle.edge else NAME_EDGE
		local signTrim = if signStyle then signStyle.trim else NAME_EDGE
		local signText = if signStyle then signStyle.text else Color3.new(1, 1, 1)
		local spot = Art.NameBoxes[key]
		if spot then
			local tag = PixelUi.label(root, key .. "Name", spot.x, spot.y, 0, NAME_HEIGHT, string.upper(name), signText,
				Enum.TextXAlignment.Center)
			tag.AnchorPoint = Vector2.new(0.5, 0.5)
			tag.AutomaticSize = Enum.AutomaticSize.X
			tag.BackgroundColor3 = signFill
			tag.BackgroundTransparency = 0.04
			tag.BorderSizePixel = 0
			tag.TextSize = NAME_TEXT
			tag.ZIndex = NAME_Z
			tag.Active = false
			-- Textured top trim bar + corner bolts/pins so every building has a crafted pixel sign.
			local topTrim = Instance.new("Frame")
			topTrim.Name = "SignTrim"
			topTrim.BorderSizePixel = 0
			topTrim.BackgroundColor3 = signTrim
			topTrim.Size = UDim2.new(1, 0, 0, 2)
			topTrim.ZIndex = NAME_Z + 1
			topTrim.Parent = tag
			for _, ax in { 0, 1 } do
				local nail = Instance.new("Frame")
				nail.BorderSizePixel = 0
				nail.BackgroundColor3 = signTrim
				nail.AnchorPoint = Vector2.new(ax, 0.5)
				nail.Position = UDim2.new(ax, if ax == 0 then 2 else -2, 0.5, 1)
				nail.Size = UDim2.fromOffset(2, 2)
				nail.ZIndex = NAME_Z + 1
				nail.Parent = tag
			end
			local padding = Instance.new("UIPadding")
			padding.PaddingLeft = UDim.new(0, 7)
			padding.PaddingRight = UDim.new(0, 7)
			padding.PaddingTop = UDim.new(0, 1)
			padding.Parent = tag
			local edge = Instance.new("UIStroke")
			edge.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			edge.LineJoinMode = Enum.LineJoinMode.Miter
			edge.Color = signEdge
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
				line.Color = signEdge:Lerp(HOVER_YELLOW, t)
				line.Thickness = 1 + t
				tag.TextColor3 = signText:Lerp(HOVER_YELLOW, t)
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

	-- Multi-direction ambient cars + server-driven Gold/Diamond offer cars
	type Car = {
		label: ImageLabel, x: number, step: number, puffTimer: number, sparkTimer: number,
		tier: "Normal" | "Gold" | "Diamond", offerId: string?, clicksDone: number, requiredClicks: number, alive: boolean,
	}
	local cars: { Car } = {}
	local nextCar = os.clock() + math.random(2, 6)
	local function spawnExhaust(px: number, py: number, leftward: boolean)
		local puff = PixelUi.frame(root, "Exhaust", math.round(px), math.round(py), 3, 3, Color3.fromRGB(204, 200, 218))
		puff.BackgroundTransparency = 0.35
		puff.ZIndex = 7
		local driftX = if leftward then 8 else -8
		local tween = TweenService:Create(puff, TweenInfo.new(0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(math.round(px + driftX), math.round(py - 8)),
			Size = UDim2.fromOffset(5, 5),
			BackgroundTransparency = 1,
		})
		tween.Completed:Once(function()
			if puff.Parent then puff:Destroy() end
		end)
		tween:Play()
	end
	local function makeCar(tier: "Normal" | "Gold" | "Diamond", offer: MapTypes.TrafficOffer?): Car
		local color = if tier == "Gold" then "yellow" elseif tier == "Diamond" then "blue" else Art.CarColors[math.random(1, #Art.CarColors)]
		local leftward = math.random() < 0.5
		local key = if leftward then `car_{color}_left` else `car_{color}`
		local sprite = Art.Sprites[key]
		local x = if leftward then Art.Width + 4 else -sprite.w - 4
		local speed = math.random(CAR_SPEED_MIN, CAR_SPEED_MAX) * (if tier ~= "Normal" then 1.15 else 1)
		local label = piece(key, 8, x, sprite.y + (if leftward then -4 else 2))
		paintVehicle(label, tier)
		local car: Car = {
			label = label,
			x = x,
			step = if leftward then -speed else speed,
			puffTimer = 0,
			sparkTimer = 0,
			tier = tier,
			offerId = if offer then offer.id else nil,
			clicksDone = if offer then offer.clicks else 0,
			requiredClicks = if offer then offer.requiredClicks else 1,
			alive = true,
		}
		if car.clicksDone > 0 then
			drawCrackLayer(label, sprite.w, sprite.h, car.clicksDone)
		end
		local hit = Instance.new("TextButton")
		hit.Name = "CarClick"
		hit.Text = ""
		hit.BackgroundTransparency = 1
		hit.Size = UDim2.fromScale(1, 1)
		hit.ZIndex = 8
		hit.Parent = label
		hit.Activated:Connect(function()
			if not car.alive then return end
			local cx = car.x + label.Size.X.Offset // 2
			local cy = label.Position.Y.Offset + label.Size.Y.Offset // 2
			if car.offerId and offer then
				local nowClick = os.clock()
				if nowClick - lastTrafficClickAt < 0.14 then return end
				lastTrafficClickAt = nowClick
				if callbacks and callbacks.onClickTraffic then
					local ok = callbacks.onClickTraffic(car.offerId, offer.source, cx, cy)
					if not ok then return end
				end
				car.clicksDone += 1
				if car.clicksDone < car.requiredClicks then
					playHubSfx(SFX_BOOM, 0.35)
					drawCrackLayer(label, sprite.w, sprite.h, car.clicksDone)
					return
				end
				claimedOfferId = car.offerId
				car.alive = false
				label:Destroy()
				if car.tier == "Diamond" then
					spawnExplosion(cx, cy, true, "+70 YEN! DIAMOND CAR!", true)
				else
					spawnExplosion(cx, cy, true, "+35 YEN! GOLDEN CAR!", false)
				end
			else
				car.alive = false
				label:Destroy()
				spawnExplosion(cx, cy, false, "BOOM!", false)
			end
		end)
		table.insert(cars, car)
		return car
	end
	local function spawnCar()
		if #cars >= 4 then return end
		makeCar("Normal", nil)
	end
	local function findOfferCar(offerId: string): Car?
		for _, car in cars do
			if car.alive and car.offerId == offerId then return car end
		end
		return nil
	end
	local function syncTrafficOffer(offer: MapTypes.TrafficOffer?)
		activeOffer = offer
		local isTrain = offer ~= nil and (offer.source == "GoldenTrain" or offer.source == "DiamondTrain")
		local isCar = offer ~= nil and (offer.source == "GoldenCar" or offer.source == "DiamondCar")
		for index = #cars, 1, -1 do
			local car = cars[index]
			if car.offerId and (not offer or offer.id ~= car.offerId or claimedOfferId == car.offerId) then
				car.alive = false
				if car.label.Parent then car.label:Destroy() end
				table.remove(cars, index)
			end
		end
		if isCar and offer and claimedOfferId ~= offer.id then
			local existing = findOfferCar(offer.id)
			if existing then
				if offer.clicks > existing.clicksDone then
					existing.clicksDone = offer.clicks
					drawCrackLayer(existing.label, existing.label.Size.X.Offset, existing.label.Size.Y.Offset, existing.clicksDone)
				end
			else
				makeCar(if offer.source == "DiamondCar" then "Diamond" else "Gold", offer)
			end
		end
		if isTrain and offer and claimedOfferId ~= offer.id then
			if not offerTrainActive then
				offerTrainActive = true
				offerTrainStart = os.clock()
			end
			applyTrainVisual(if offer.source == "DiamondTrain" then "Diamond" else "Gold", offer.clicks)
		else
			offerTrainActive = false
		end
	end

	-- Players ---------------------------------------------------------------
	type Walker = {
		holder: Frame, sprite: Frame?, x: number?, facingLeft: boolean, look: string?, stepDistance: number,
		avatar: (HubAvatar.Avatar | PresetAvatar.View)?, preset: PresetAvatar.View?, rigLayer: Frame?, avatarReady: boolean,
		nameTag: TextLabel, chatBubble: TextLabel?, chatToken: number,
	}
	local walkers: { [Player]: Walker } = {}
	local function showChatBubble(walker: Walker, rawText: string)
		local clean = string.sub(string.gsub(rawText, "%s+", " "), 1, 80)
		if clean == "" then return end
		walker.chatToken += 1
		local token = walker.chatToken
		if walker.chatBubble then
			walker.chatBubble:Destroy()
			walker.chatBubble = nil
		end
		local bubble = Instance.new("TextLabel")
		bubble.Name = "ChatBubble"
		bubble.AnchorPoint = Vector2.new(0.5, 1)
		bubble.Position = UDim2.fromOffset(48, -6)
		bubble.Size = UDim2.fromOffset(156, 0)
		bubble.AutomaticSize = Enum.AutomaticSize.Y
		bubble.BackgroundColor3 = Color3.fromRGB(22, 14, 38)
		bubble.BackgroundTransparency = 0.08
		bubble.BorderSizePixel = 0
		bubble.FontFace = PixelUi.FONT
		bubble.TextSize = 12
		bubble.TextColor3 = Color3.new(1, 1, 1)
		bubble.TextWrapped = true
		bubble.TextTruncate = Enum.TextTruncate.None
		bubble.Text = clean
		bubble.ZIndex = 24
		bubble.Parent = walker.holder
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft = UDim.new(0, 6)
		pad.PaddingRight = UDim.new(0, 6)
		pad.PaddingTop = UDim.new(0, 4)
		pad.PaddingBottom = UDim.new(0, 4)
		pad.Parent = bubble
		local stroke = Instance.new("UIStroke")
		stroke.Color = Color3.fromRGB(196, 152, 255)
		stroke.Thickness = 2
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
		stroke.Parent = bubble
		walker.chatBubble = bubble
		task.delay(5.5, function()
			if walker.chatToken == token and bubble.Parent then
				bubble:Destroy()
				if walker.chatBubble == bubble then
					walker.chatBubble = nil
				end
			end
		end)
	end
	local chatConn: RBXScriptConnection? = nil
	pcall(function()
		local tcs = game:GetService("TextChatService")
		chatConn = tcs.MessageReceived:Connect(function(message: any)
			local src = message.TextSource
			if not src then return end
			local plr = Players:GetPlayerByUserId(src.UserId)
			local walker = if plr then walkers[plr] else nil
			if walker and type(message.Text) == "string" then
				showChatBubble(walker, message.Text)
			end
		end)
	end)
	local function walkerFor(player: Player): Walker
		local found = walkers[player]
		if found then return found end
		local holder = PixelUi.frame(root, player.Name, 0, 0, 96, 96)
		holder.ClipsDescendants = false
		local size = Instance.new("UIScale")
		size.Scale = PLAYER_SCALE
		size.Parent = holder
		local nameTag = PixelUi.label(holder, "NameTag", 48, 8, 0, 14, string.upper(player.DisplayName),
			if player == Players.LocalPlayer then Color3.fromRGB(255, 224, 96) else Color3.new(1, 1, 1), Enum.TextXAlignment.Center)
		nameTag.AnchorPoint = Vector2.new(0.5, 1)
		nameTag.AutomaticSize = Enum.AutomaticSize.X
		nameTag.TextSize = 14
		nameTag.TextTruncate = Enum.TextTruncate.None
		nameTag.TextStrokeColor3 = Color3.fromRGB(14, 8, 24)
		nameTag.TextStrokeTransparency = 0
		nameTag.ZIndex = 20
		local walker: Walker = {
			holder = holder, facingLeft = false, stepDistance = 0, avatarReady = false,
			nameTag = nameTag, chatToken = 0,
		}
		-- Players take click priority over NPCs/buildings/cars in the hub.
		local clickPlr = Instance.new("TextButton")
		clickPlr.Name = "InspectPlayer"
		clickPlr.Text = ""
		clickPlr.BackgroundTransparency = 1
		clickPlr.Position = UDim2.fromOffset(22, 18)
		clickPlr.Size = UDim2.fromOffset(52, 72)
		clickPlr.ZIndex = 12
		clickPlr.Parent = holder
		clickPlr.Activated:Connect(function()
			if callbacks and callbacks.onInspectPlayer then
				callbacks.onInspectPlayer(player)
			end
		end)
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
			-- Use the same Hub DEFAULT_FRAMING as RobloxAvatar so player scales match uniformly.
			local preset = PresetAvatar.mount(layer, appearance, ready)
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
		-- Train pass: server offer train when active, otherwise steady ambient train without rattle shake.
		local trainSprite = Art.Sprites.train
		local activeTrain = false
		local trainFraction = 0
		if offerTrainActive and activeOffer then
			activeTrain = true
			trainFraction = ((os.clock() - offerTrainStart) % TRAIN_TIME) / TRAIN_TIME
		else
			local pass = math.floor(now / TRAIN_EVERY)
			local into = now % TRAIN_EVERY
			activeTrain = into < TRAIN_TIME and pass ~= trainDestroyedPass
			if activeTrain then
				trainFraction = into / TRAIN_TIME
				if pass ~= trainLastPass then
					trainLastPass = pass
					applyTrainVisual("Normal", 0)
					playHubSfx(SFX_TRAIN_PASS, 0.42)
				end
			end
		end
		train.Visible = activeTrain
		railStrip.Visible = activeTrain
		if activeTrain then
			local x = -trainSprite.w + (Art.Width + trainSprite.w) * trainFraction
			train.Position = UDim2.fromOffset(math.round(x), trainSprite.y)
			railStrip.Position = UDim2.fromOffset(0, trainSprite.y + trainSprite.h - 2)
			if trainTier ~= "Normal" then
				trainSparkTimer += dt
				if trainSparkTimer >= 0.08 then
					trainSparkTimer = 0
					spawnSparkle(x + math.random(8, trainSprite.w - 8), trainSprite.y + math.random(2, trainSprite.h - 4), trainTier == "Diamond")
				end
			end
		end
		if os.clock() >= nextCar then
			nextCar = os.clock() + math.random(4, 11)
			spawnCar()
		end
		for index = #cars, 1, -1 do
			local car = cars[index]
			if not car.alive or not car.label.Parent then
				table.remove(cars, index)
				continue
			end
			car.x += car.step * dt
			car.label.Position = UDim2.fromOffset(math.round(car.x), car.label.Position.Y.Offset)
			car.puffTimer += dt
			if car.puffTimer >= 0.20 then
				car.puffTimer = 0
				local leftward = car.step < 0
				local tailX = if leftward then car.x + car.label.Size.X.Offset - 2 else car.x + 2
				local tailY = car.label.Position.Y.Offset + car.label.Size.Y.Offset - 5
				spawnExhaust(tailX, tailY, leftward)
			end
			if car.tier ~= "Normal" then
				car.sparkTimer += dt
				if car.sparkTimer >= 0.14 then
					car.sparkTimer = 0
					spawnSparkle(car.x + math.random(6, 40), car.label.Position.Y.Offset + math.random(2, 20), car.tier == "Diamond")
				end
			end
			if car.x < -80 or car.x > Art.Width + 80 then
				if car.offerId and activeOffer and car.offerId == activeOffer.id and claimedOfferId ~= car.offerId then
					-- Loop the unclaimed offer car back onto the road until it expires or gets claimed.
					car.x = if car.step < 0 then Art.Width + 4 else -car.label.Size.X.Offset - 4
					car.label.Position = UDim2.fromOffset(math.round(car.x), car.label.Position.Y.Offset)
				else
					car.label:Destroy()
					table.remove(cars, index)
				end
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
		setTraffic = syncTrafficOffer,
		destroy = function()
			render:Disconnect()
			leaving:Disconnect()
			if chatConn then chatConn:Disconnect() end
			closed = true
			local sound = current
			current = nil
			if sound then fadeOut(sound) end
			root:Destroy()
		end,
	})
end

return table.freeze({ new = new, playDayTrackNext = playDayTrackNext })
