--!strict

local Players = game:GetService("Players")
local Assets = require("@game/ReplicatedStorage/Shared/Contracts/AssetManifest")
local Layout = require("@game/ReplicatedStorage/Shared/Data/PublicHubLayout")

local SCALE = Layout.StudsPerPixel
local JUMPING = Enum.HumanoidStateType.Jumping
local STAGING = CFrame.new(Layout.WorldX + 250, Layout.WorldY + 4, Layout.WorldZ)

local function point(x: number, y: number, height: number): Vector3
	return Vector3.new(Layout.WorldX + (x - Layout.Width / 2) * SCALE, Layout.WorldY + height, Layout.WorldZ + (y - Layout.Height / 2) * SCALE)
end

local function part(parent: Instance, name: string, at: Vector3, size: Vector3, color: Color3): Part
	local plate = Instance.new("Part")
	plate.Name = name
	plate.Anchored = true
	plate.Size = size
	plate.Position = at
	plate.Color = color
	plate.Material = Enum.Material.SmoothPlastic
	plate.TopSurface = Enum.SurfaceType.Smooth
	plate.BottomSurface = Enum.SurfaceType.Smooth
	plate.Parent = parent
	return plate
end

local function addMapImage(floor: Part)
	local surface = Instance.new("SurfaceGui")
	surface.Name = "MoriohMap"
	surface.Face = Enum.NormalId.Top
	surface.SizingMode = Enum.SurfaceGuiSizingMode.FixedSize
	surface.CanvasSize = Vector2.new(Layout.Height, Layout.Width)
	surface.LightInfluence = 0
	surface.Parent = floor
	local image = Instance.new("ImageLabel")
	image.Name = "Art"
	image.AnchorPoint = Vector2.new(0.5, 0.5)
	image.Position = UDim2.fromScale(0.5, 0.5)
	image.Size = UDim2.fromOffset(Layout.Width, Layout.Height)
	image.Rotation = 90 -- Align the top face's canvas with the town camera.
	image.BackgroundTransparency = 1
	image.Image = Assets.MoriohHubMap
	image.ResampleMode = Enum.ResamplerMode.Pixelated
	image.Parent = surface
end

local function new(openStation: RemoteEvent, isSafeHub: (number) -> boolean)
	local world = Instance.new("Folder")
	world.Name = "PublicHub"
	local turf = Color3.fromRGB(108, 136, 94)
	local stone = Color3.fromRGB(197, 187, 163)
	local floor = part(world, "Ground", point(320, 180, -1), Vector3.new(Layout.Width * SCALE, 2, Layout.Height * SCALE), turf)
	local hasArt = Assets.MoriohHubMap ~= "rbxassetid://0"
	if hasArt then
		addMapImage(floor)
	else
		local function road(name: string, x: number, y: number, width: number, depth: number, height: number)
			local tile = part(world, name, point(x, y, height), Vector3.new(width * SCALE, 0.1, depth * SCALE), stone)
			tile.CanCollide = false
		end
		road("WestEastRoad", 320, 154, 640, 50, 0.05)
		road("NorthSouthRoad", 411, 180, 55, 360, 0.07)
		road("TownSquare", 411, 160, 110, 112, 0.09)
	end

	local invisible = Color3.new()
	local width, depth = Layout.Width * SCALE, Layout.Height * SCALE
	for _, i in { -1, 1 } do
		part(world, "SideBoundary", floor.Position + Vector3.new(i * width / 2, 7, 0), Vector3.new(1, 16, depth), invisible).Transparency = 1
		part(world, "EndBoundary", floor.Position + Vector3.new(0, 7, i * depth / 2), Vector3.new(width, 16, 1), invisible).Transparency = 1
	end
	local obstructions = Instance.new("Folder")
	obstructions.Name = "Obstructions"
	obstructions.Parent = world
	for index, footprint in Layout.Footprints do
		local centerX = (footprint.left + footprint.right) / 2
		local centerY = (footprint.top + footprint.bottom) / 2
		local size = Vector3.new((footprint.right - footprint.left) * SCALE, 7, (footprint.bottom - footprint.top) * SCALE)
		local building = part(obstructions, "Building" .. index, point(centerX, centerY, size.Y / 2), size, stone)
		building.Transparency = if hasArt then 1 else 0
		building.CanTouch = false
	end
	local fountain = part(obstructions, "Fountain", point(412, 160, 0.9), Vector3.new(9, 1.8, 9), Color3.fromRGB(70, 171, 177))
	fountain.Transparency = if hasArt then 1 else 0
	local promptRay = RaycastParams.new()
	promptRay.FilterType = Enum.RaycastFilterType.Include
	promptRay.FilterDescendantsInstances = { obstructions }
	local waitingSpawn = Instance.new("SpawnLocation")
	waitingSpawn.Name = "CampaignWaitingSpawn"
	waitingSpawn.Anchored = true
	waitingSpawn.Neutral = true
	waitingSpawn.Duration = 0
	waitingSpawn.Transparency = 1
	waitingSpawn.Size = Vector3.new(24, 2, 24)
	waitingSpawn.Position = STAGING.Position - Vector3.new(0, 5, 0)
	waitingSpawn.Parent = world

	local presence: { [Player]: boolean } = {}
	local triggers: { [Player]: number } = {}
	local jumpEnabled: { [Humanoid]: boolean } = setmetatable({}, { __mode = "k" })
	local spawnAt = CFrame.new(point(Layout.Spawn.x, Layout.Spawn.y, 4))
	for _, station in Layout.Stations do
		local markerColor = if station.action == "SetOut" then Color3.fromRGB(224, 170, 66)
			elseif station.action == "Closed" then Color3.fromRGB(98, 94, 108)
			else Color3.fromRGB(110, 81, 155)
		local marker = part(world, station.id, point(station.entrance.x, station.entrance.y, 0.09), Vector3.new(3, 0.16, 3), markerColor)
		marker.CanCollide = false
		marker.CanTouch = false
		local prompt = Instance.new("ProximityPrompt")
		prompt.ActionText = if station.action == "SetOut" then "Set Out" elseif station.action == "Closed" then "Check" else "Open"
		prompt.ObjectText = station.label
		prompt.MaxActivationDistance = if station.action == "Closed" then 5 else 7
		prompt.RequiresLineOfSight = false
		prompt.Parent = marker
		prompt.Triggered:Connect(function(player)
			if not presence[player] or not isSafeHub(player.UserId) then return end
			local character = player.Character
			local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
			if not root or not root:IsA("BasePart") or (root.Position - marker.Position).Magnitude > prompt.MaxActivationDistance + 2 then return end
			local now = os.clock()
			if now - (triggers[player] or -math.huge) < 0.35 then return end
			if workspace:Raycast(root.Position, marker.Position - root.Position, promptRay) then return end
			triggers[player] = now
			openStation:FireClient(player, station.action, station.label)
		end)
	end
	world.Parent = workspace

	local function setJumping(character: Model, atHub: boolean)
		local humanoid = character:FindFirstChildOfClass("Humanoid")
		if not humanoid then return end
		local previous = jumpEnabled[humanoid]
		if atHub and previous == nil then
			jumpEnabled[humanoid] = humanoid:GetStateEnabled(JUMPING)
			humanoid.Jump = false
			humanoid:SetStateEnabled(JUMPING, false)
		elseif not atHub and previous ~= nil then
			humanoid:SetStateEnabled(JUMPING, previous)
			jumpEnabled[humanoid] = nil
		end
	end

	local function placeCharacter(player: Player, character: Model, atHub: boolean)
		local function move(root: Instance?)
			if not root or not root:IsA("BasePart") or player.Character ~= character or presence[player] ~= atHub then return end
			setJumping(character, atHub)
			root.Anchored = not atHub
			character:PivotTo(if atHub then spawnAt else STAGING)
			root.AssemblyLinearVelocity = Vector3.zero
			root.AssemblyAngularVelocity = Vector3.zero
		end
		local root = character:FindFirstChild("HumanoidRootPart")
		if root then
			move(root)
		else
			task.spawn(function()
				move(character:WaitForChild("HumanoidRootPart", 10))
			end)
		end
	end

	local function isInTown(character: Model): boolean
		local position = character:GetPivot().Position
		return math.abs(position.X - Layout.WorldX) <= width / 2
			and math.abs(position.Z - Layout.WorldZ) <= depth / 2 and position.Y > Layout.WorldY - 5
	end

	local characterConnections: { [Player]: { RBXScriptConnection } } = {}
	local function watch(player: Player)
		if characterConnections[player] then return end
		player.RespawnLocation = waitingSpawn
		local function placeAfterSpawn(character: Model)
			local atHub = presence[player]
			if atHub == nil or player.Character ~= character then return end
			if atHub and isInTown(character) then
				setJumping(character, true)
				return
			end
			placeCharacter(player, character, atHub)
		end
		characterConnections[player] = {
			player.CharacterAdded:Connect(function(character)
				task.defer(placeAfterSpawn, character)
			end),
			player.CharacterAppearanceLoaded:Connect(placeAfterSpawn),
		}
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do watch(player) end
	Players.PlayerRemoving:Connect(function(player)
		presence[player], triggers[player] = nil, nil
		for _, connection in characterConnections[player] or {} do connection:Disconnect() end
		characterConnections[player] = nil
	end)

	local function sync(player: Player)
		if player.Parent ~= Players then return end
		local atHub = isSafeHub(player.UserId)
		local character = player.Character
		if presence[player] == atHub and (not atHub or not character or isInTown(character)) then return end
		presence[player] = atHub
		if character then placeCharacter(player, character, atHub) end
	end
	return table.freeze({ sync = sync })
end

return table.freeze({ new = new })
