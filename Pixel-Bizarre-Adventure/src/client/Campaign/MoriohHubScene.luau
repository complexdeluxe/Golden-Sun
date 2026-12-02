--!strict
-- The Morioh hub drawn as one 640 x 360 pixel-art screen.
--
-- The 3D town (PublicHubWorld) still carries movement and replication, but
-- nobody sees it: this scene covers the screen and draws each character as a
-- small sprite at its position on the map. Buildings are buttons that call
-- onStation with their action and label.
--
-- Day and night crossfade on server time, so every player in a server sees
-- the same sky. The train also runs on server time; cars are local and random.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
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

local function new(parent: GuiObject, onStation: (HubTypes.PublicHubStation, string) -> ()): Scene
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
	local train = piece("train", 2)
	train.Visible = false

	local function building(key: string, z: number)
		local sprite = Art.Sprites[key]
		local label = piece(key, z)
		local action, name = sprite.action, sprite.label
		if not action or not name then return end
		local button = Instance.new("TextButton")
		button.Name = "Click"
		button.Text = ""
		button.BackgroundTransparency = 1
		button.Size = UDim2.fromScale(1, 1)
		button.ZIndex = z
		button.Parent = label
		local tag = PixelUi.label(label, "Name", 0, -14, sprite.w, 12, string.upper(name), Color3.new(1, 1, 1), Enum.TextXAlignment.Center)
		tag.TextStrokeTransparency = 0
		tag.ZIndex = 400
		tag.Visible = false
		local function lift(on: boolean)
			label.Position = UDim2.fromOffset(sprite.x, sprite.y - (if on then 2 else 0))
			tag.Visible = on
		end
		button.MouseEnter:Connect(function() lift(true) end)
		button.MouseLeave:Connect(function() lift(false) end)
		button.Activated:Connect(function()
			lift(false)
			onStation(action, name)
		end)
	end
	for _, key in Art.BackRow do building(key, 3) end
	for _, key in Art.Plaza do
		local sprite = Art.Sprites[key]
		building(key, 10 + sprite.y + sprite.h)
	end
	local statue = Art.Sprites.statue
	local aura = piece("statue_aura", 10 + statue.y + statue.h - 1)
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
		local label = piece(key, 4, x, sprite.y + (if leftward then -4 else 0))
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
			walker.holder.ZIndex = 10 + math.round(y)
		end
		for player in walkers do
			if not seen[player] then dropWalker(player) end
		end
	end

	local function frame(dt: number)
		if not root.Visible then return end
		local now = workspace:GetServerTimeNow()
		local night = nightness(now)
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
			root:Destroy()
		end,
	})
end

return table.freeze({ new = new })
