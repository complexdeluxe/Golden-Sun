--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Layout = require(ReplicatedStorage.Shared.Data.PublicHubLayout)

local JUMPING = Enum.HumanoidStateType.Jumping
local SCALE = Layout.StudsPerPixel
local MAP_HALF_WIDTH, MAP_HALF_HEIGHT = Layout.Width * SCALE / 2, Layout.Height * SCALE / 2

local function start(screens: Frame)
	local gui = screens:FindFirstAncestorWhichIsA("ScreenGui")
	local viewport = screens.Parent
	local letterbox = if viewport then viewport.Parent else nil
	local backdrop = if gui then gui:FindFirstChild("Backdrop") else nil
	local surfaces: { GuiObject } = {}
	for _, item in { viewport, letterbox, backdrop } do
		if item and item:IsA("GuiObject") then table.insert(surfaces, item) end
	end
	local function showTown(visible: boolean)
		for _, item in surfaces do item.BackgroundTransparency = if visible then 1 else 0 end
	end

	local activeCamera: Camera? = nil
	local previousType: Enum.CameraType? = nil
	local previousFrame: CFrame? = nil
	local previousFocus: CFrame? = nil
	local humanoid: Humanoid? = nil
	local previousJumpEnabled = true
	local focus: Vector3? = nil
	local target = Vector3.new(
		Layout.WorldX + (Layout.Spawn.x - Layout.Width / 2) * SCALE,
		Layout.WorldY,
		Layout.WorldZ + (Layout.Spawn.y - Layout.Height / 2) * SCALE
	)
	local function trackHumanoid(current: Humanoid?)
		if current == humanoid then return end
		if humanoid and humanoid.Parent then humanoid:SetStateEnabled(JUMPING, previousJumpEnabled) end
		humanoid = current
		if current then
			previousJumpEnabled = current:GetStateEnabled(JUMPING)
			current.Jump = false
			current:SetStateEnabled(JUMPING, false)
		end
	end

	local function frameTown(dt: number)
		local camera = workspace.CurrentCamera
		if not camera then return end
		if camera ~= activeCamera then
			activeCamera = camera
			previousType, previousFrame = camera.CameraType, camera.CFrame
			previousFocus = camera.Focus
		end
		if camera.CameraType ~= Enum.CameraType.Scriptable then
			camera.CameraType = Enum.CameraType.Scriptable
		end
		local viewportSize = camera.ViewportSize
		local aspect = math.max(0.1, viewportSize.X / math.max(viewportSize.Y, 1))
		local halfHeight = math.min(128, 188 / aspect, math.max(98, 62 / aspect)) * SCALE
		local halfWidth = halfHeight * aspect
		local character = Players.LocalPlayer.Character
		trackHumanoid(if character then character:FindFirstChildOfClass("Humanoid") else nil)
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if root and root:IsA("BasePart") then
			local position = root.Position
			if math.abs(position.X - Layout.WorldX) < MAP_HALF_WIDTH and math.abs(position.Z - Layout.WorldZ) < MAP_HALF_HEIGHT then
				target = Vector3.new(position.X, Layout.WorldY, position.Z)
			end
		end
		local center = Vector3.new(
			math.clamp(target.X, Layout.WorldX - MAP_HALF_WIDTH + halfWidth, Layout.WorldX + MAP_HALF_WIDTH - halfWidth),
			Layout.WorldY,
			math.clamp(target.Z, Layout.WorldZ - MAP_HALF_HEIGHT + halfHeight, Layout.WorldZ + MAP_HALF_HEIGHT - halfHeight)
		)
		local previous = focus
		local current = if previous and (previous - center).Magnitude < 28
			then previous:Lerp(center, 1 - math.exp(-dt * 13))
			else center
		focus = current
		local altitude = halfHeight / math.tan(math.rad(camera.FieldOfView) / 2)
		camera.CFrame = CFrame.lookAt(current + Vector3.new(0, altitude, 0), current, Vector3.new(0, 0, -1))
		camera.Focus = CFrame.new(current)
	end
	frameTown(0)
	local render = RunService.RenderStepped:Connect(frameTown)

	local function close()
		render:Disconnect()
		trackHumanoid(nil)
		showTown(false)
		local camera = activeCamera
		if camera and camera == workspace.CurrentCamera and previousType and previousFrame then
			camera.CFrame = previousFrame
			if previousFocus then camera.Focus = previousFocus end
			camera.CameraType = previousType
		end
	end

	return { showTown = showTown, close = close }
end

return table.freeze({ start = start })
