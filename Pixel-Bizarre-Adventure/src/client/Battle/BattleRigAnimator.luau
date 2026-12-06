--!strict
-- Player R6 8-pose procedural Motor6D animator for BattleViewport / CombatHudV2.
-- Used ONLY for the player avatar (enemies stay 2D sprites).

local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Appearance = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)
local HubAvatar = require(script.Parent.Parent.Campaign.HubAvatar)
local Looks = require(script.Parent.Parent.Title.Looks)

export type Pose =
	"Idle"
	| "Windup"
	| "Strike"
	| "Barrage"
	| "StandPose"
	| "Guard"
	| "Flinch"
	| "Winded"
	| "KO"
	| "Victory"
	| "JoestarSprint"

export type View = {
	set: (Appearance.Appearance) -> (),
	setPose: (Pose, number?) -> (),
	setFacing: (boolean) -> (),
	step: (number, number?) -> (),
	pose: (Pose | "Walk" | "Hit", number?, boolean?) -> (),
	destroy: () -> (),
}

type JointSlot = {
	motor: Motor6D,
	neutral: CFrame,
	curPos: Vector3,
	curAng: Vector3,
}

type Block = { size: Vector3, at: Vector3, angle: number?, accent: Color3? }

local ANGLE_STEP = math.pi / 4
local BATTLE_DISTANCE = 44.743
local BATTLE_TARGET_Y = 0.598
local BATTLE_ELEVATION = 0
local WINDED_HP_THRESHOLD = 0.30

local HAIR_BLOCKS: { [string]: { Block } } = {
	buzz = { { size = Vector3.new(1.1, 0.17, 1.1), at = Vector3.new(0, 0.45, 0) } },
	pompadour = {
		{ size = Vector3.new(1.1, 0.25, 1.15), at = Vector3.new(0, 0.50, -0.05) },
		{ size = Vector3.new(0.98, 0.32, 0.68), at = Vector3.new(0, 0.63, -0.32), angle = -0.15 },
	},
	long = {
		{ size = Vector3.new(1.17, 0.22, 1.12), at = Vector3.new(0, 0.46, 0) },
		{ size = Vector3.new(1.1, 0.90, 0.28), at = Vector3.new(0, 0.01, 0.46) },
	},
	spiky = {
		{ size = Vector3.new(1.08, 0.21, 1.06), at = Vector3.new(0, 0.47, 0) },
		{ size = Vector3.new(0.24, 0.35, 0.60), at = Vector3.new(-0.27, 0.66, 0), angle = 0.2 },
		{ size = Vector3.new(0.24, 0.44, 0.67), at = Vector3.new(0, 0.71, -0.06), angle = 0.3 },
		{ size = Vector3.new(0.24, 0.34, 0.60), at = Vector3.new(0.27, 0.65, 0), angle = 0.15 },
	},
	cap = {
		{ size = Vector3.new(1.16, 0.29, 1.12), at = Vector3.new(0, 0.49, 0) },
		{ size = Vector3.new(1.10, 0.10, 0.57), at = Vector3.new(0, 0.39, -0.55) },
		{ size = Vector3.new(0.24, 0.13, 0.08), at = Vector3.new(0, 0.48, -0.58), accent = Color3.fromHex("#D7A747") },
	},
}

local function applyLook(rig: Model, look: Appearance.Appearance)
	local head = rig:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then
		return
	end
	local tone = Color3.fromHex(Looks.swatchHex(look.skinToneId) or "#C58C5B")
	for _, name in { "Head", "Left Arm", "Right Arm" } do
		local part = rig:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			part.Color = tone
		end
	end
	local oldHair = head:FindFirstChild("PresetHair")
	if oldHair then
		oldHair:Destroy()
	end
	local root = Instance.new("Folder")
	root.Name = "PresetHair"
	root.Parent = head
	local color = Color3.fromHex(look.hairColorHex or "#242633")
	for _, block in HAIR_BLOCKS[look.hairStyleId] or {} do
		local part = Instance.new("Part")
		part.Size = block.size
		part.Color = block.accent or color
		part.Material = Enum.Material.SmoothPlastic
		part.CanCollide = false
		part.Massless = true
		part.CFrame = head.CFrame * CFrame.new(block.at) * CFrame.Angles(block.angle or 0, 0, 0)
		part.Parent = root
		local weld = Instance.new("WeldConstraint")
		weld.Part0, weld.Part1 = head, part
		weld.Parent = part
	end
end

local BattleRigAnimator = {}

function BattleRigAnimator.mount(parent: Frame, initial: Appearance.Appearance, ready: (() -> ())?): View
	local target = Vector3.new(0, BATTLE_TARGET_Y, 0)
	local viewport = Instance.new("ViewportFrame")
	viewport.Name = "PlayerBattleR6"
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

	local rig: Model? = nil
	local look = initial
	local useRobloxAvatar = (initial :: any).model == "RobloxAvatar"
	local usedRoblox = false

	local slots: {
		root: JointSlot?,
		neck: JointSlot?,
		lArm: JointSlot?,
		rArm: JointSlot?,
		lLeg: JointSlot?,
		rLeg: JointSlot?,
	} = {}

	local modelReady = false
	local facingAngle = 3
	local lastAngle = -1
	local currentPose: Pose = "Idle"
	local holdUntil = 0
	local elapsed = 0
	local sprintYaw = false

	local function updateCamera()
		local angle = if sprintYaw then 6 else facingAngle
		if angle == lastAngle then
			return
		end
		lastAngle = angle
		local yaw = angle * ANGLE_STEP
		local offset = Vector3.new(math.sin(yaw) * BATTLE_DISTANCE, BATTLE_ELEVATION, math.cos(yaw) * BATTLE_DISTANCE)
		camera.CFrame = CFrame.lookAt(target + offset, target)
	end

	local function driveJoint(slot: JointSlot?, posOffset: Vector3, angTarget: Vector3, alpha: number)
		if not slot then
			return
		end
		slot.curPos = slot.curPos:Lerp(posOffset, alpha)
		slot.curAng = slot.curAng:Lerp(angTarget, alpha)
		slot.motor.C0 = CFrame.new(slot.neutral.Position + slot.curPos)
			* CFrame.Angles(slot.curAng.X, slot.curAng.Y, slot.curAng.Z)
			* slot.neutral.Rotation
	end

	local function evalTargets(pose: Pose, t: number): (Vector3, Vector3, Vector3, Vector3, Vector3, Vector3, Vector3)
		-- Returns: rootPos, rootAng, neckAng, lArmAng, rArmAng, lLegAng, rLegAng
		local zero = Vector3.zero
		if pose == "Idle" then
			local b = math.sin(t * 2.8)
			return Vector3.new(0, b * 0.04, 0),
				Vector3.new(-0.06, -0.18, 0),
				Vector3.new(0.05 + b * 0.03, 0.16, 0),
				Vector3.new(0.95 + b * 0.05, 0.15, 0.22),
				Vector3.new(1.15 - b * 0.05, -0.15, -0.22),
				Vector3.new(0.22, 0, -0.05),
				Vector3.new(-0.24, 0, 0.05)
		elseif pose == "Windup" then
			return Vector3.new(0, -0.06, 0.08),
				Vector3.new(0.14, 0.42, -0.06),
				Vector3.new(-0.08, -0.35, 0),
				Vector3.new(0.55, 0.25, 0.25),
				Vector3.new(-0.85, -0.35, -0.25),
				Vector3.new(0.32, 0, -0.06),
				Vector3.new(-0.28, 0, 0.06)
		elseif pose == "Strike" then
			return Vector3.new(0, -0.04, -0.18),
				Vector3.new(-0.22, -0.52, 0.06),
				Vector3.new(0.12, 0.42, 0),
				Vector3.new(-0.45, 0.18, 0.20),
				Vector3.new(1.62, -0.10, -0.08),
				Vector3.new(-0.34, 0, -0.06),
				Vector3.new(0.38, 0, 0.06)
		elseif pose == "Barrage" then
			local lWave = math.sin(t * 36)
			local rWave = math.cos(t * 36)
			return Vector3.new(0, -0.05, -0.12),
				Vector3.new(-0.18, lWave * 0.22, 0),
				Vector3.new(0.10, -lWave * 0.14, 0),
				Vector3.new(1.45 + lWave * 0.45, 0.12, 0.18),
				Vector3.new(1.45 + rWave * 0.45, -0.12, -0.18),
				Vector3.new(0.28, 0, -0.08),
				Vector3.new(-0.28, 0, 0.08)
		elseif pose == "StandPose" then
			local p = math.sin(t * 2.2) * 0.03
			return Vector3.new(0, p, 0),
				Vector3.new(0.24, -0.28, -0.16),
				Vector3.new(-0.18, 0.24, 0.12),
				Vector3.new(0.15, 0.15, 0.65),
				Vector3.new(1.65, -0.15, -0.12),
				Vector3.new(0.18, 0, -0.12),
				Vector3.new(-0.22, 0, 0.10)
		elseif pose == "Guard" then
			return Vector3.new(0, -0.10, 0.04),
				Vector3.new(-0.14, -0.12, 0),
				Vector3.new(0.16, 0.10, 0),
				Vector3.new(1.25, 0.45, -0.45),
				Vector3.new(1.30, -0.45, 0.45),
				Vector3.new(0.24, 0, -0.10),
				Vector3.new(-0.24, 0, 0.10)
		elseif pose == "Flinch" then
			return Vector3.new(0, -0.05, 0.16),
				Vector3.new(0.32, 0.18, -0.12),
				Vector3.new(0.24, -0.12, 0),
				Vector3.new(0.55, 0.20, 0.48),
				Vector3.new(0.45, -0.20, -0.42),
				Vector3.new(-0.22, 0, -0.08),
				Vector3.new(0.18, 0, 0.08)
		elseif pose == "Winded" then
			local pant = math.sin(t * 5.2)
			return Vector3.new(0, -0.12 + pant * 0.04, 0),
				Vector3.new(-0.30 + pant * 0.05, -0.08, 0),
				Vector3.new(0.28 - pant * 0.04, 0.08, 0),
				Vector3.new(0.55, 0.10, 0.18),
				Vector3.new(0.48, -0.10, -0.18),
				Vector3.new(0.28, 0, -0.08),
				Vector3.new(-0.26, 0, 0.08)
		elseif pose == "KO" then
			return Vector3.new(0, -1.65, 0.2),
				Vector3.new(1.38, 0.12, 0.22),
				Vector3.new(0.25, 0, 0),
				Vector3.new(0.35, 0.2, 0.55),
				Vector3.new(-0.25, -0.2, -0.65),
				Vector3.new(0.15, 0, -0.14),
				Vector3.new(-0.18, 0, 0.18)
		elseif pose == "Victory" then
			local cheer = math.sin(t * 3.4) * 0.04
			return Vector3.new(0, cheer, 0),
				Vector3.new(0.10, -0.20, 0),
				Vector3.new(-0.14, 0.18, 0),
				Vector3.new(0.20, 0, 0.35),
				Vector3.new(2.75 + cheer, 0.12, -0.22),
				Vector3.new(0.12, 0, -0.08),
				Vector3.new(-0.12, 0, 0.08)
		elseif pose == "JoestarSprint" then
			local stride = math.sin(t * 22)
			return Vector3.new(0, math.abs(stride) * 0.12, 0),
				Vector3.new(-0.28, stride * 0.15, 0),
				Vector3.new(0.15, -stride * 0.10, 0),
				Vector3.new(0.55 + stride * 1.15, 0.1, 0.16),
				Vector3.new(0.55 - stride * 1.15, -0.1, -0.16),
				Vector3.new(-stride * 1.05, 0, -0.04),
				Vector3.new(stride * 1.05, 0, 0.04)
		end
		return zero, zero, zero, zero, zero, zero, zero
	end

	local function stepPose(dt: number, hpRatio: number?, snap: boolean?)
		if not modelReady then
			return
		end
		elapsed += dt
		updateCamera()
		local activePose = currentPose
		if activePose ~= "Idle" and activePose ~= "KO" and activePose ~= "Victory" and activePose ~= "Winded" and activePose ~= "JoestarSprint" then
			if holdUntil > 0 and os.clock() >= holdUntil then
				currentPose = "Idle"
				holdUntil = 0
				activePose = "Idle"
			end
		end
		if activePose == "Idle" and hpRatio ~= nil and hpRatio > 0 and hpRatio <= WINDED_HP_THRESHOLD then
			activePose = "Winded"
		end
		if GuiService.ReducedMotionEnabled and activePose ~= "KO" then
			activePose = "Idle"
		end
		local rate = if snap then 1 else math.clamp(1 - math.exp(-18 * math.max(0.008, dt)), 0.15, 1)
		local rPos, rAng, nAng, laAng, raAng, llAng, rlAng = evalTargets(activePose, elapsed)
		driveJoint(slots.root, rPos, rAng, rate)
		driveJoint(slots.neck, Vector3.zero, nAng, rate)
		driveJoint(slots.lArm, Vector3.zero, laAng, rate)
		driveJoint(slots.rArm, Vector3.zero, raAng, rate)
		driveJoint(slots.lLeg, Vector3.zero, llAng, rate)
		driveJoint(slots.rLeg, Vector3.zero, rlAng, rate)
	end

	task.spawn(function()
		local ok, built = pcall(function()
			if useRobloxAvatar and Players.LocalPlayer then
				local okDesc, desc = pcall(function()
					return Players:GetHumanoidDescriptionFromUserIdAsync(Players.LocalPlayer.UserId)
				end)
				if okDesc and typeof(desc) == "Instance" and desc:IsA("HumanoidDescription") then
					usedRoblox = true
					return HubAvatar.buildR6(desc)
				end
			end
			local description = Instance.new("HumanoidDescription")
			description.TorsoColor = Color3.fromHex("#37334D")
			description.LeftLegColor = Color3.fromHex("#27253A")
			description.RightLegColor = description.LeftLegColor
			return HubAvatar.buildR6(description)
		end)
		if not ok or not built then
			return
		end
		local hrp = built:FindFirstChild("HumanoidRootPart")
		if not viewport.Parent or not hrp or not hrp:IsA("BasePart") then
			built:Destroy()
			return
		end
		hrp.Anchored = true
		built.PrimaryPart = hrp
		built:PivotTo(CFrame.new())
		if not usedRoblox then
			applyLook(built, look)
		end

		local function slot(motor: Instance?): JointSlot?
			if motor and motor:IsA("Motor6D") then
				return { motor = motor, neutral = motor.C0, curPos = Vector3.zero, curAng = Vector3.zero }
			end
			return nil
		end

		slots.root = slot(hrp:FindFirstChild("RootJoint"))
		local torso = built:FindFirstChild("Torso")
		if torso then
			slots.neck = slot(torso:FindFirstChild("Neck"))
			slots.lArm = slot(torso:FindFirstChild("Left Shoulder"))
			slots.rArm = slot(torso:FindFirstChild("Right Shoulder"))
			slots.lLeg = slot(torso:FindFirstChild("Left Hip"))
			slots.rLeg = slot(torso:FindFirstChild("Right Hip"))
		end

		built.Parent = world
		rig = built
		modelReady = true
		lastAngle = -1
		stepPose(0.016, 1, true)
		if ready then
			ready()
		end
	end)

	return {
		set = function(updated: Appearance.Appearance)
			if usedRoblox then
				return
			end
			local changed = updated.skinToneId ~= look.skinToneId
				or updated.hairStyleId ~= look.hairStyleId
				or updated.hairColorHex ~= look.hairColorHex
			look = table.clone(updated)
			if changed and rig then
				applyLook(rig, look)
			end
		end,
		setFacing = function(facingLeft: boolean)
			facingAngle = if facingLeft then 5 else 3
			lastAngle = -1
			if modelReady then
				updateCamera()
			end
		end,
		setPose = function(pose: Pose, duration: number?)
			currentPose = pose
			sprintYaw = pose == "JoestarSprint"
			lastAngle = -1
			holdUntil = if duration and duration > 0 then os.clock() + duration else 0
			stepPose(0.016, 1, false)
		end,
		step = function(dt: number, hpRatio: number?)
			stepPose(dt, hpRatio, false)
		end,
		pose = function(poseName, _dt, facingLeft)
			if facingLeft ~= nil then
				facingAngle = if facingLeft then 5 else 3
			end
			local mapped: Pose = if poseName == "Walk" then "JoestarSprint"
				elseif poseName == "Hit" then "Flinch"
				else poseName :: Pose
			currentPose = mapped
			sprintYaw = mapped == "JoestarSprint"
			holdUntil = 0
			stepPose(0.016, 1, false)
		end,
		destroy = function()
			if rig then
				rig:Destroy()
				rig = nil
			end
			viewport:Destroy()
		end,
	}
end

return table.freeze(BattleRigAnimator)
