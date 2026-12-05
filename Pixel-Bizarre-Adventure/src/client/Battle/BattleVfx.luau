--!strict

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Assets = require(ReplicatedStorage.Shared.Contracts.AssetManifest)
local Combat = require(ReplicatedStorage.Shared.Contracts.CombatTypes)
local PixelUi = require(script.Parent.PixelUi)

local EMERALD = Color3.fromHex("#31C976")
local GLINT = Color3.fromHex("#B6FFBF")

-- Kakyoin's projectile is AIR action 1510, sprite group 500 index 31.
-- Action 1506 is the separate Hierophant Green helper, not the projectile.
local function emeraldSplash(parent: Frame, origin: Vector2, target: Vector2, hit: boolean, travelSeconds: number)
	local reducedMotion = GuiService.ReducedMotionEnabled
	local direction = if target.X >= origin.X then 1 else -1
	local start = if reducedMotion then (if hit then target else origin) else origin
	local volley = PixelUi.frame(parent, "EmeraldSplash", math.round(start.X), math.round(start.Y), 1, 1)
	volley.ZIndex = 3
	local fallback = PixelUi.frame(volley, "Fallback", 0, 0, 1, 1)
	for index = -1, 1 do
		local x, y = -direction * math.abs(index) * 6, index * 5
		local shard = PixelUi.frame(fallback, "Shard", x - 4, y - 1, 8, 3, EMERALD)
		shard.ZIndex = 3
		PixelUi.frame(shard, "Glint", 2, 1, 4, 1, GLINT).ZIndex = 4
	end
	local imageId = Assets.EmeraldSplashEffect
	if imageId ~= "rbxassetid://0" then
		local image = Instance.new("ImageLabel")
		image.Name = "ProjectileCell"
		image.BackgroundTransparency = 1
		image.Size = UDim2.fromOffset(32, 32)
		image.Position = UDim2.fromOffset(-16, -16)
		image.ResampleMode = Enum.ResamplerMode.Pixelated
		image.ZIndex = 4
		image.Image = imageId
		image.Visible = false
		local function showLoaded()
			image.Visible = image.IsLoaded
			fallback.Visible = not image.IsLoaded
		end
		image:GetPropertyChangedSignal("IsLoaded"):Connect(showLoaded)
		image.Parent = volley
		showLoaded()
	end
	if not reducedMotion then
		local endX = target.X + (if hit then 0 else direction * 18)
		local endY = target.Y - (if hit then 0 else 14)
		TweenService:Create(volley, TweenInfo.new(travelSeconds, Enum.EasingStyle.Linear), {
			Position = UDim2.fromOffset(math.round(endX), math.round(endY)),
		}):Play()
	end
	task.delay(travelSeconds, function() volley:Destroy() end)
end

local function play(key: Combat.BattleVfxKey, parent: Frame, origin: Vector2, target: Vector2, hit: boolean, travelSeconds: number)
	if key == "EmeraldSplash" then
		emeraldSplash(parent, origin, target, hit, travelSeconds)
		return
	end
	local hamon = key == "HamonSpark" or key == "HamonZoomArc"
	local count = if key == "ChariotBarrage" then 4 elseif hamon then 3 else 2
	local tint = if hamon then Color3.fromHex("#FFCE48") else Color3.fromHex("#C5DBFF")
	local reduced = GuiService.ReducedMotionEnabled
	local start = if reduced and hit then target else origin
	local effect = PixelUi.frame(parent, key, math.round(start.X), math.round(start.Y), 1, 1)
	effect.ZIndex = 3
	local direction = if target.X >= origin.X then 1 else -1
	for i = 1, count do
		local trace = PixelUi.frame(effect, "Trace", -i * 4 * direction, i * 3 - 8, 8 + i * 2, 2, tint)
		trace.ZIndex = 4
	end
	if not reduced then
		local finish = target + (if hit then Vector2.zero else Vector2.new(direction * 12, -12))
		TweenService:Create(effect, TweenInfo.new(travelSeconds, Enum.EasingStyle.Linear), {
			Position = UDim2.fromOffset(math.round(finish.X), math.round(finish.Y)),
		}):Play()
	end
	task.delay(travelSeconds, function() effect:Destroy() end)
end

return table.freeze({ play = play })
