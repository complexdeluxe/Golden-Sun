--!strict

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Appearance = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)
local HubAvatar = require(script.Parent.Parent.Campaign.HubAvatar)
local Looks = require(script.Parent.Looks)

type Block = { size: Vector3, at: Vector3, angle: number?, accent: Color3? }
export type View = {
	set: (Appearance.Appearance) -> (),
	pose: (HubAvatar.Pose, number, boolean?) -> (),
	update: (number, Vector3) -> (),
}
-- Classic R6 projects to rows 32–88 on a 96px canvas at the fixed battle angle.
local BattleFraming: HubAvatar.Framing = table.freeze({ distance = 44.743, targetY = 0.598, elevation = 0 })
local hair: { [string]: { Block } } = {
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
		{ size = Vector3.new(0.24, 0.34, 0.6), at = Vector3.new(0.27, 0.65, 0), angle = 0.15 },
	},
	cap = {
		{ size = Vector3.new(1.16, 0.29, 1.12), at = Vector3.new(0, 0.49, 0) },
		{ size = Vector3.new(1.10, 0.10, 0.57), at = Vector3.new(0, 0.39, -0.55) },
		{ size = Vector3.new(0.24, 0.13, 0.08), at = Vector3.new(0, 0.48, -0.58), accent = Color3.fromHex("#D7A747") },
	},
}

local function apply(rig: Model, look: Appearance.Appearance)
	local head = rig:FindFirstChild("Head")
	if not head or not head:IsA("BasePart") then return end
	local tone = Color3.fromHex(Looks.swatchHex(look.skinToneId) or "#C58C5B")
	for _, name in { "Head", "Left Arm", "Right Arm" } do
		local part = rig:FindFirstChild(name)
		if part and part:IsA("BasePart") then part.Color = tone end
	end
	local oldHair = head:FindFirstChild("PresetHair")
	if oldHair then oldHair:Destroy() end
	local root = Instance.new("Folder")
	root.Name = "PresetHair"
	root.Parent = head
	local color = Color3.fromHex(look.hairColorHex or "#242633")
	for _, block in hair[look.hairStyleId] or {} do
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

local function mount(parent: Frame, initial: Appearance.Appearance, ready: (() -> ())?, framing: HubAvatar.Framing?): View
	local rig: Model? = nil
	local look = initial
	local useRobloxAvatar = (initial :: any).model == "RobloxAvatar"
	local usedRoblox = false
	local viewport = HubAvatar.mountRig(parent, function()
		if useRobloxAvatar and Players.LocalPlayer then
			local ok, desc = pcall(function()
				return Players:GetHumanoidDescriptionFromUserIdAsync(Players.LocalPlayer.UserId)
			end)
			if ok and typeof(desc) == "Instance" and desc:IsA("HumanoidDescription") then
				usedRoblox = true
				return HubAvatar.buildR6(desc)
			end
		end
		local description = Instance.new("HumanoidDescription")
		description.TorsoColor = Color3.fromHex("#37334D")
		description.LeftLegColor = Color3.fromHex("#27253A")
		description.RightLegColor = description.LeftLegColor
		return HubAvatar.buildR6(description)
	end, function(model)
		rig = model
		if not usedRoblox then apply(model, look) end
		if ready then ready() end
	end, framing)
	return {
		set = function(updated: Appearance.Appearance)
			if usedRoblox then return end
			local changed = updated.skinToneId ~= look.skinToneId or updated.hairStyleId ~= look.hairStyleId
				or updated.hairColorHex ~= look.hairColorHex
			look = table.clone(updated)
			if changed and rig then apply(rig, look) end
		end,
		pose = viewport.pose,
		update = viewport.update,
	}
end

return table.freeze({ mount = mount, BattleFraming = BattleFraming })
