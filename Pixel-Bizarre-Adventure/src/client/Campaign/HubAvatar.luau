--!strict

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")

local FRAME_TIME = 0.10
local FRAME_COUNT = 8
local ANGLE_STEP = math.pi / 4
local DEFAULT_FRAMING = table.freeze({ distance = 32, targetY = -0.4, elevation = 1.5 })
local SWING = table.freeze({ 0, 0.32, 0.48, 0.32, 0, -0.32, -0.48, -0.32 })

export type Framing = { read distance: number, read targetY: number, read elevation: number }
export type Pose = "Idle" | "Walk" | "Guard" | "Strike" | "Hit"
export type Avatar = { update: (number, Vector3) -> (), pose: (Pose, number, boolean?) -> () }
type Joint = { motor: Motor6D, neutral: CFrame, direction: number, scale: number }

local function mountRig(parent: Frame, build: () -> Model, ready: (Model) -> (), framing: Framing?): Avatar
	local cameraFraming = framing or DEFAULT_FRAMING
	local target = Vector3.new(0, cameraFraming.targetY, 0)
	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "RobloxAvatarR6"
	viewport.Size = UDim2.fromScale(1, 1)
	viewport.BackgroundTransparency = 1
	viewport.Ambient = Color3.fromRGB(228, 222, 242)
	viewport.LightColor = Color3.fromRGB(248, 241, 255)
	viewport.LightDirection = Vector3.new(-0.5, -1, -0.8)
	viewport.Parent = parent

	local world = Instance.new("WorldModel")
	world.Parent = viewport
	local camera = Instance.new("Camera")
	camera.FieldOfView = 11
	camera.Parent = viewport
	viewport.CurrentCamera = camera

	local joints: { Joint } = {}
	local modelReady = false
	local angle, lastAngle = 4, -1
	local frame, lastFrame, elapsed = 0, -1, 0
	local currentPose: Pose = "Idle"
	local function draw()
		if angle == lastAngle and frame == lastFrame then return end
		lastAngle, lastFrame = angle, frame
		local yaw = angle * ANGLE_STEP
		local offset = Vector3.new(math.sin(yaw) * cameraFraming.distance, cameraFraming.elevation, math.cos(yaw) * cameraFraming.distance)
		camera.CFrame = CFrame.lookAt(target + offset, target)
		for _, joint in joints do
			local isArm = joint.scale < 1
			local swing = if currentPose == "Guard" then (if isArm then -0.9 else 0)
				elseif currentPose == "Strike" then (if isArm and joint.direction < 0 then -1.3 else 0.25)
				elseif currentPose == "Hit" then (if isArm then 0.45 else -0.18)
				else SWING[frame + 1] * joint.direction * joint.scale
			joint.motor.C0 = CFrame.new(joint.neutral.Position) * CFrame.Angles(swing, 0, 0) * joint.neutral.Rotation
		end
	end

	task.spawn(function()
		local ok, rig = pcall(build)
		if not ok then return end
		local root = rig:FindFirstChild("HumanoidRootPart")
		if not viewport.Parent or not root or not root:IsA("BasePart") then
			rig:Destroy()
			return
		end
		root.Anchored = true
		rig.PrimaryPart = root
		rig:PivotTo(CFrame.new())
		local torso = rig:FindFirstChild("Torso")
		if torso then
			for _, child in torso:GetChildren() do
				if not child:IsA("Motor6D") then continue end
				local leg = string.find(child.Name, "Hip", 1, true) ~= nil
				local arm = string.find(child.Name, "Shoulder", 1, true) ~= nil
				if not leg and not arm then continue end
				local side = if string.find(child.Name, "Left", 1, true) then -1 else 1
				table.insert(joints, { motor = child, neutral = child.C0, direction = side * (if leg then 1 else -1), scale = if leg then 1 else 0.75 })
			end
		end
		rig.Parent = world
		lastAngle, lastFrame = -1, -1
		modelReady = true
		draw()
		ready(rig)
	end)

	local function advance(dt: number, walking: boolean)
		if walking and not GuiService.ReducedMotionEnabled then
			elapsed += dt
			local steps = math.floor(elapsed / FRAME_TIME)
			if steps > 0 then
				elapsed -= steps * FRAME_TIME
				frame = (frame + steps) % FRAME_COUNT
			end
		else
			frame, elapsed = 0, 0
		end
		if modelReady then draw() end
	end

	return {
		update = function(dt, velocity)
			local walking = Vector2.new(velocity.X, velocity.Z).Magnitude > 0.5
			if walking then angle = math.round(math.atan2(velocity.X, -velocity.Z) / ANGLE_STEP) % 8 end
			advance(dt, walking)
		end,
		pose = function(pose, dt, facingLeft)
			angle = if facingLeft then 5 else 3
			if pose ~= currentPose then
				currentPose = pose
				lastFrame = -1
			end
			advance(dt, pose == "Walk")
		end,
	}
end

local function buildR6(description: HumanoidDescription): Model
	local succeeded, model = pcall(Players.CreateHumanoidModelFromDescriptionAsync, Players, description, Enum.HumanoidRigType.R6)
	description:Destroy()
	if not succeeded then error(model) end
	return model
end

local function mount(parent: Frame, player: Player, ready: () -> ()): Avatar
	return mountRig(parent, function()
		return buildR6(Players:GetHumanoidDescriptionFromUserIdAsync(player.UserId))
	end, function() ready() end)
end

return table.freeze({ mount = mount, mountRig = mountRig, buildR6 = buildR6 })
