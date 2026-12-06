--!strict

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local Assets = require(ReplicatedStorage.Shared.Contracts.AssetManifest)
local Combat = require(ReplicatedStorage.Shared.Contracts.CombatTypes)
local PixelUi = require(script.Parent.PixelUi)

export type PopupKind = "Damage" | "Crit" | "Perfect" | "Guarded" | "Dodge" | "Heal" | "Status"

local EMERALD = Color3.fromHex("#31C976")
local GLINT = Color3.fromHex("#B6FFBF")

local POPUP_COLORS: { [PopupKind]: Color3 } = {
	Damage = Color3.fromHex("#fff1e0"),
	Crit = Color3.fromHex("#ffd640"),
	Perfect = Color3.fromHex("#ffdf4d"),
	Guarded = Color3.fromHex("#7ec8ff"),
	Dodge = Color3.fromHex("#7fe08a"),
	Heal = Color3.fromHex("#66f28a"),
	Status = Color3.fromHex("#e08aff"),
}

local function impactBurst(parent: Frame, pos: Vector2, tint: Color3, ringSize: number)
	if not parent.Parent then return end
	local burst = PixelUi.frame(parent, "ImpactBurst", math.round(pos.X - ringSize / 2), math.round(pos.Y - ringSize / 2), ringSize, ringSize, tint)
	burst.ZIndex = 5
	burst.BackgroundTransparency = 0.25
	local coreSize = math.max(4, math.floor(ringSize * 0.5))
	local core = PixelUi.frame(burst, "Core", (ringSize - coreSize) // 2, (ringSize - coreSize) // 2, coreSize, coreSize, Color3.new(1, 1, 1))
	core.ZIndex = 6
	TweenService:Create(burst, TweenInfo.new(0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = UDim2.fromOffset(ringSize + 10, ringSize + 10),
		Position = UDim2.fromOffset(math.round(pos.X - (ringSize + 10) / 2), math.round(pos.Y - (ringSize + 10) / 2)),
		BackgroundTransparency = 1,
	}):Play()
	TweenService:Create(core, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		BackgroundTransparency = 1,
	}):Play()
	task.delay(0.20, function()
		if burst.Parent then burst:Destroy() end
	end)
end

local function emeraldSplash(parent: Frame, origin: Vector2, target: Vector2, hit: boolean, travelSeconds: number)
	local reducedMotion = GuiService.ReducedMotionEnabled
	local direction = if target.X >= origin.X then 1 else -1
	local start = if reducedMotion then (if hit then target else origin) else origin
	local finish = Vector2.new(target.X + (if hit then 0 else direction * 18), target.Y - (if hit then 0 else 14))
	local volley = PixelUi.frame(parent, "EmeraldSplash", math.round(start.X), math.round(start.Y), 1, 1)
	volley.ZIndex = 3
	local fallback = PixelUi.frame(volley, "Fallback", 0, 0, 1, 1)
	for index = -2, 2 do
		local x, y = -direction * math.abs(index) * 5, index * 4
		local shard = PixelUi.frame(fallback, "Shard", x - 4, y - 1, 9, 3, EMERALD)
		shard.ZIndex = 3
		PixelUi.frame(shard, "Glint", 2, 1, 5, 1, GLINT).ZIndex = 4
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
		TweenService:Create(volley, TweenInfo.new(travelSeconds, Enum.EasingStyle.Linear), {
			Position = UDim2.fromOffset(math.round(finish.X), math.round(finish.Y)),
		}):Play()
	end
	task.delay(travelSeconds, function()
		if volley.Parent then volley:Destroy() end
		if hit then impactBurst(parent, finish, EMERALD, 16) end
	end)
end

local function spawnProjectile(
	parent: Frame,
	key: string,
	origin: Vector2,
	finish: Vector2,
	tint: Color3,
	accent: Color3,
	w: number,
	h: number,
	travelSeconds: number,
	hit: boolean
)
	local reduced = GuiService.ReducedMotionEnabled
	local start = if reduced and hit then finish else origin
	local node = PixelUi.frame(parent, key, math.round(start.X - w / 2), math.round(start.Y - h / 2), w, h, tint)
	node.ZIndex = 4
	local core = PixelUi.frame(node, "Core", 1, 1, math.max(2, w - 2), math.max(1, h - 2), accent)
	core.ZIndex = 5
	if not reduced then
		TweenService:Create(node, TweenInfo.new(travelSeconds, Enum.EasingStyle.Linear), {
			Position = UDim2.fromOffset(math.round(finish.X - w / 2), math.round(finish.Y - h / 2)),
		}):Play()
	end
	task.delay(travelSeconds, function()
		if node.Parent then node:Destroy() end
		if hit then impactBurst(parent, finish, tint, math.max(10, w + 2)) end
	end)
end

local function play(key: Combat.BattleVfxKey, parent: Frame, origin: Vector2, target: Vector2, hit: boolean, travelSeconds: number)
	local keyName: string = key :: any
	if keyName == "EmeraldSplash" then
		emeraldSplash(parent, origin, target, hit, travelSeconds)
		return
	end
	local lower = string.lower(keyName)
	local hamon = keyName == "HamonSpark" or keyName == "HamonZoomArc" or string.find(lower, "hamon", 1, true) ~= nil
	local flame = string.find(lower, "fire", 1, true) ~= nil or string.find(lower, "flame", 1, true) ~= nil or string.find(lower, "magician", 1, true) ~= nil
	local shadow = string.find(lower, "shadow", 1, true) ~= nil or string.find(lower, "dark", 1, true) ~= nil or string.find(lower, "void", 1, true) ~= nil
	local knife = string.find(lower, "knife", 1, true) ~= nil or string.find(lower, "knives", 1, true) ~= nil or string.find(lower, "slash", 1, true) ~= nil
	local barrage = keyName == "ChariotBarrage" or knife or string.find(lower, "barrage", 1, true) ~= nil
	local count = if barrage then 5 elseif flame or hamon then 3 else 2
	local tint = if flame then Color3.fromHex("#FF7A1F")
		elseif shadow then Color3.fromHex("#7A4FD6")
		elseif hamon then Color3.fromHex("#FFCE48")
		elseif knife then Color3.fromHex("#D8E2EE")
		else Color3.fromHex("#A5CBFF")
	local accent = if flame then Color3.fromHex("#FFE594")
		elseif shadow then Color3.fromHex("#E3C8FF")
		elseif hamon then Color3.fromHex("#FFF6C4")
		else Color3.fromHex("#FFFFFF")
	local direction = if target.X >= origin.X then 1 else -1
	local finishBase = target + (if hit then Vector2.zero else Vector2.new(direction * 14, -12))
	local stepTravel = math.max(0.14, travelSeconds)
	for i = 1, count do
		local stagger = (i - 1) * (if barrage then 0.045 else 0.035)
		local dy = (i - (count + 1) / 2) * (if barrage then 5 else 4)
		local o = origin + Vector2.new(direction * 6, dy - 6)
		local f = finishBase + Vector2.new(0, dy - 4)
		local w = if keyName == "HamonZoomArc" or knife then 14 elseif flame then 10 elseif barrage then 10 else 11
		local h = if flame then 6 elseif hamon then 4 elseif shadow then 5 elseif knife then 2 else 3
		task.delay(stagger, function()
			if not parent.Parent then return end
			spawnProjectile(parent, keyName, o, f, tint, accent, w, h, stepTravel, hit and i == count)
		end)
	end
end

-- Soft ground-level Stand aura ellipse at the fighter's feet (no vertical bars overlapping the body).
local function mountAura(parent: Frame, color: Color3): Frame
	local aura = PixelUi.frame(parent, "StandAura", 22, 82, 52, 7)
	aura.ZIndex = 0
	local baseGlow = PixelUi.frame(aura, "BaseGlow", 4, 2, 44, 4, color)
	baseGlow.BackgroundTransparency = 0.65
	baseGlow.ZIndex = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = baseGlow
	return aura
end

-- Chunky comic outlined popup in overlay-grid coordinates.
local function floatingText(parent: Frame, pos: Vector2, text: string, kind: PopupKind, delaySeconds: number?)
	local function spawn()
		if not parent.Parent then return end
		local col = POPUP_COLORS[kind] or PixelUi.Colors.Text
		local big = kind == "Crit" or kind == "Perfect"
		local w, h = 110, 22
		local holder = PixelUi.frame(parent, "PopupText", math.round(pos.X - w / 2), math.round(pos.Y - h / 2), w, h)
		holder.ZIndex = 12
		local shadow = PixelUi.label(holder, "Shadow", 2, 2, w, h, text, PixelUi.Colors.Ink, Enum.TextXAlignment.Center)
		shadow.TextSize = if big then 18 else 15
		shadow.ZIndex = 12
		local label = PixelUi.label(holder, "Label", 0, 0, w, h, text, col, Enum.TextXAlignment.Center)
		label.TextSize = if big then 18 else 15
		label.ZIndex = 13
		local sc = Instance.new("UIScale")
		sc.Scale = if big then 1.35 else 1.2
		sc.Parent = holder
		TweenService:Create(sc, TweenInfo.new(0.14, Enum.EasingStyle.Back, Enum.EasingDirection.Out), { Scale = 1 }):Play()
		local floatY = if GuiService.ReducedMotionEnabled then 0 else -18
		TweenService:Create(holder, TweenInfo.new(0.65, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(math.round(pos.X - w / 2), math.round(pos.Y - h / 2 + floatY)),
		}):Play()
		task.delay(0.45, function()
			if not holder.Parent then return end
			TweenService:Create(label, TweenInfo.new(0.22), { TextTransparency = 1 }):Play()
			TweenService:Create(shadow, TweenInfo.new(0.22), { TextTransparency = 1 }):Play()
		end)
		task.delay(0.70, function()
			if holder.Parent then holder:Destroy() end
		end)
	end
	if delaySeconds and delaySeconds > 0 then
		task.delay(delaySeconds, spawn)
	else
		spawn()
	end
end

local activeShakes: { [GuiObject]: { origin: UDim2, token: number } } = setmetatable({}, { __mode = "k" }) :: any

local function screenShake(target: GuiObject, intensityPx: number, duration: number)
	if not target.Parent or GuiService.ReducedMotionEnabled or intensityPx <= 0 or duration <= 0 then
		return
	end
	local state = activeShakes[target]
	if not state then
		state = { origin = target.Position, token = 0 }
		activeShakes[target] = state
	end
	state.token += 1
	local token = state.token
	local origin = state.origin
	task.spawn(function()
		local elapsed = 0
		local step = 0.03
		while elapsed < duration do
			if not target.Parent or state.token ~= token then return end
			local decay = 1 - (elapsed / duration)
			local dx = math.round((math.random() * 2 - 1) * intensityPx * decay)
			local dy = math.round((math.random() * 2 - 1) * intensityPx * decay)
			target.Position = origin + UDim2.fromOffset(dx, dy)
			task.wait(step)
			elapsed += step
		end
		if target.Parent and state.token == token then
			target.Position = origin
		end
	end)
end

-- Crisp 3-5 frame hitstop pause helper for heavy/crit impacts.
local function hitstop(frames: number)
	if GuiService.ReducedMotionEnabled or frames <= 0 then
		return
	end
	task.wait(math.clamp(frames, 1, 6) / 60)
end

return table.freeze({
	play = play,
	mountAura = mountAura,
	floatingText = floatingText,
	screenShake = screenShake,
	hitstop = hitstop,
})
