--!strict

local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local Layout = require("@game/ReplicatedStorage/Shared/Data/PublicHubLayout")
local Attributes = require("@game/ReplicatedStorage/Shared/Contracts/PlayerAttributes")
local Appearance = require("@game/ReplicatedStorage/Shared/Contracts/CharacterAppearanceTypes")

local PLAYER_GROUP = "PBA_Players"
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

-- The town is drawn on the client (MoriohHubScene); this world only carries
-- movement. Buildings open from clicks, so the station remote is not fired here.
local function new(_openStation: RemoteEvent, isSafeHub: (number) -> boolean,
	appearanceFor: (number) -> Appearance.Appearance?)
	if not PhysicsService:IsCollisionGroupRegistered(PLAYER_GROUP) then
		PhysicsService:RegisterCollisionGroup(PLAYER_GROUP)
	end
	PhysicsService:CollisionGroupSetCollidable(PLAYER_GROUP, PLAYER_GROUP, false)
	local world = Instance.new("Folder")
	world.Name = "PublicHub"
	local turf = Color3.fromRGB(108, 136, 94)
	local stone = Color3.fromRGB(197, 187, 163)
	local floor = part(world, "Ground", point(320, 180, -1), Vector3.new(Layout.Width * SCALE, 2, Layout.Height * SCALE), turf)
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
		building.Transparency = 1
		building.CanTouch = false
	end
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
	local jumpEnabled: { [Humanoid]: boolean } = setmetatable({}, { __mode = "k" })
	local spawnAt = CFrame.new(point(Layout.Spawn.x, Layout.Spawn.y, 4))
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
	local partConnections: { [Player]: RBXScriptConnection } = {}
	local function trackCollisionParts(player: Player, character: Model)
		local previous = partConnections[player]
		if previous then previous:Disconnect() end
		local function setGroup(instance: Instance)
			if instance:IsA("BasePart") then instance.CollisionGroup = PLAYER_GROUP end
		end
		partConnections[player] = character.DescendantAdded:Connect(setGroup)
		for _, part in character:GetDescendants() do setGroup(part) end
	end
	local function watch(player: Player)
		if characterConnections[player] then return end
		player.RespawnLocation = waitingSpawn
		if player.Character then trackCollisionParts(player, player.Character) end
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
				trackCollisionParts(player, character)
				task.defer(placeAfterSpawn, character)
			end),
			player.CharacterAppearanceLoaded:Connect(placeAfterSpawn),
		}
	end
	Players.PlayerAdded:Connect(watch)
	for _, player in Players:GetPlayers() do watch(player) end
	Players.PlayerRemoving:Connect(function(player)
		presence[player] = nil
		local parts = partConnections[player]
		if parts then parts:Disconnect() end
		partConnections[player] = nil
		for _, connection in characterConnections[player] or {} do connection:Disconnect() end
		characterConnections[player] = nil
	end)

	local function sync(player: Player)
		if player.Parent ~= Players then return end
		local atHub = isSafeHub(player.UserId)
		local look = if atHub then appearanceFor(player.UserId) else nil
		-- The Hub renderer loads the account's R6 viewport when there is no custom look.
		local encoded = Appearance.hubLook(look, player:GetAttribute(Attributes.AvatarModel))
		if player:GetAttribute("PBA_HubLook") ~= encoded then player:SetAttribute("PBA_HubLook", encoded) end
		local character = player.Character
		if presence[player] == atHub and (not atHub or not character or isInTown(character)) then return end
		presence[player] = atHub
		if character then placeCharacter(player, character, atHub) end
	end
	return table.freeze({ sync = sync })
end

return table.freeze({ new = new })
