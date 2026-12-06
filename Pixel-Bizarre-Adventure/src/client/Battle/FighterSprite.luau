--!strict
-- Draws one fighter on a 96 x 96 canvas with the feet on row 88.
-- Enemies remain 2D PNGs (with breathing bob, hop-walk, lunge/tilt, and
-- optional AssetManifest *Attack / *Pose PNG overrides).

local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")
local AssetManifest = require(ReplicatedStorage.Shared.Contracts.AssetManifest)
local AppearanceTypes = require(ReplicatedStorage.Shared.Contracts.CharacterAppearanceTypes)
local PixelUi = require(script.Parent.PixelUi)
local AppearanceArt = require(script.Parent.AppearanceArt)
local SpriteSheet = require(script.Parent.SpriteSheet)

export type Palette = { skin: Color3, top: Color3, legs: Color3, hair: Color3 }
export type OverrideKind = "Idle" | "Attack" | "Pose"

local CANVAS = 96
local FEET_ROW = 88
local DEFAULT_HAIR_HEX = "#242633"

local PALETTES: { [string]: Palette } = {
	PlayerIdle = {
		skin = Color3.fromHex("#d9a066"),
		top = Color3.fromHex("#3d6fb0"),
		legs = Color3.fromHex("#2a2f4a"),
		hair = Color3.fromHex("#2b1d14"),
	},
	DarioIdle = {
		skin = Color3.fromHex("#e0b48a"),
		top = Color3.fromHex("#6b4a2b"),
		legs = Color3.fromHex("#3a2c22"),
		hair = Color3.fromHex("#5a5048"),
	},
	DarioWifeIdle = {
		skin = Color3.fromHex("#e8c09a"),
		top = Color3.fromHex("#7a3d6b"),
		legs = Color3.fromHex("#5b2d50"),
		hair = Color3.fromHex("#8a5a2b"),
	},
	CompanionIdle = {
		skin = Color3.fromHex("#c98b5a"),
		top = Color3.fromHex("#3f8a5c"),
		legs = Color3.fromHex("#2d3b33"),
		hair = Color3.fromHex("#d9c35a"),
	},
	DannyIdle = {
		skin = Color3.fromHex("#d9a458"),
		top = Color3.fromHex("#b87b35"),
		legs = Color3.fromHex("#8f5c24"),
		hair = Color3.fromHex("#c73848"),
	},
	BlackSabbathIdle = {
		skin = Color3.fromHex("#2a2438"),
		top = Color3.fromHex("#14111f"),
		legs = Color3.fromHex("#14111f"),
		hair = Color3.fromHex("#7a4fd6"),
	},
}

local FALLBACK: Palette = {
	skin = Color3.fromHex("#c8a07a"),
	top = Color3.fromHex("#6d6f80"),
	legs = Color3.fromHex("#3c3e4f"),
	hair = Color3.fromHex("#2b2b2b"),
}

type StaticSpriteState = {
	image: ImageLabel,
	idleId: string,
	attackId: string?,
	poseId: string?,
	token: number,
}

local FighterSprite = {}

local players: { [Frame]: SpriteSheet.Player } = setmetatable({}, { __mode = "k" }) :: any
local staticStates: { [Frame]: StaticSpriteState } = setmetatable({}, { __mode = "k" }) :: any
local motionTokens: { [Frame]: number } = setmetatable({}, { __mode = "k" }) :: any

local function assetFor(key: string?): string?
	if key == nil then
		return nil
	end
	local id = (AssetManifest :: any)[key]
	if type(id) == "string" and id ~= PixelUi.UNSET_ASSET then
		return id
	end
	return nil
end

local function layer(canvas: Frame, name: string, assetId: string, facingLeft: boolean, zIndex: number): ImageLabel
	local image = PixelUi.image(canvas, name, 0, 0, CANVAS, CANVAS, assetId)
	image.ZIndex = zIndex
	if facingLeft then
		image.ImageRectOffset = Vector2.new(CANVAS, 0)
		image.ImageRectSize = Vector2.new(-CANVAS, CANVAS)
	end
	return image
end

local function hairColor(hex: string?): Color3
	if hex then
		local ok, color = pcall(Color3.fromHex, hex)
		if ok then
			return color
		end
	end
	return Color3.fromHex(DEFAULT_HAIR_HEX)
end

local function drawDog(canvas: Frame, facingLeft: boolean)
	local furMain = Color3.fromHex("#d9a458")
	local furLight = Color3.fromHex("#ebd098")
	local furShade = Color3.fromHex("#9c6728")
	local collar = Color3.fromHex("#d93848")
	local snoutDark = Color3.fromHex("#2b1e16")
	local baseY = FEET_ROW - 30
	local parts: { { any } } = {
		{ 22, baseY + 6, 8, 6, furShade },
		{ 17, baseY + 2, 7, 6, furMain },
		{ 28, baseY + 18, 6, 12, furShade },
		{ 56, baseY + 18, 6, 12, furShade },
		{ 28, baseY + 8, 36, 14, furMain },
		{ 56, baseY + 10, 10, 11, furLight },
		{ 32, baseY + 19, 6, 11, furMain },
		{ 52, baseY + 19, 6, 11, furMain },
		{ 56, baseY + 6, 10, 4, collar },
		{ 62, baseY + 9, 3, 3, Color3.fromHex("#f2cf66") },
		{ 54, baseY - 6, 16, 14, furMain },
		{ 52, baseY - 2, 5, 9, furShade },
		{ 68, baseY + 1, 9, 7, furLight },
		{ 74, baseY + 1, 4, 3, snoutDark },
		{ 64, baseY - 2, 3, 3, snoutDark },
	}
	for i, part in parts do
		local x, y, w, h, color = part[1] :: number, part[2] :: number, part[3] :: number, part[4] :: number, part[5] :: Color3
		local drawX = if facingLeft then CANVAS - x - w else x
		local rect = PixelUi.box(canvas, "Dog" .. tostring(i), drawX, y, w, h, color)
		rect.ZIndex = i
	end
end

local function silhouette(canvas: Frame, palette: Palette, facingLeft: boolean, hair: { { number } }?)
	local top = FEET_ROW - 60
	local parts: { { any } } = {
		{ 38, top + 12, 20, 26, palette.top },
		{ 39, top + 38, 8, 22, palette.legs },
		{ 49, top + 38, 8, 22, palette.legs },
		{ 34, top + 14, 5, 18, palette.top },
		{ 57, top + 14, 5, 18, palette.top },
		{ 41, top, 14, 13, palette.skin },
	}
	if hair == nil then
		table.insert(parts, { 41, top, 14, 4, palette.hair })
	end
	for index, part in parts do
		local x = part[1] :: number
		local w = part[3] :: number
		if facingLeft then
			x = CANVAS - x - w
		end
		PixelUi.box(canvas, `Part{index}`, x, part[2] :: number, w, part[4] :: number, part[5] :: Color3)
	end
	for index, shape in hair or {} do
		local x = shape[1]
		if facingLeft then
			x = CANVAS - x - shape[3]
		end
		PixelUi.frame(canvas, `Hair{index}`, x, shape[2], shape[3], shape[4], palette.hair)
	end
	local eyeX = if facingLeft then CANVAS - 52 - 2 else 52
	PixelUi.frame(canvas, "Eye", eyeX, top + 6, 2, 2, PixelUi.Colors.Ink)
end

local SILHOUETTE_COLOR = Color3.fromHex("#0c0818")
local SILHOUETTE_PALETTE: Palette = {
	skin = Color3.fromHex("#130e24"),
	top = Color3.fromHex("#0c0818"),
	legs = Color3.fromHex("#0a0714"),
	hair = Color3.fromHex("#18112b"),
}

function FighterSprite.create(
	parent: Instance,
	spriteKey: AssetManifest.AssetKey?,
	facingLeft: boolean,
	appearance: AppearanceTypes.Appearance?,
	sprites: AppearanceTypes.AppearanceSprites?,
	hidden: boolean?
): Frame
	local canvas = PixelUi.frame(parent, "Sprite", 0, 0, CANVAS, CANVAS)
	local bodyId = if sprites then assetFor(sprites.bodySpriteKey) else nil
	local assetId = assetFor(spriteKey)
	local sheet = if bodyId then nil else SpriteSheet.forKey(spriteKey)
	if sprites and bodyId then
		local body = layer(canvas, "Body", bodyId, facingLeft, 1)
		if hidden then body.ImageColor3 = SILHOUETTE_COLOR end
		local hairId = assetFor(sprites.overlaySpriteKey)
		if hairId then
			local hair = layer(canvas, "Hair", hairId, facingLeft, 2)
			hair.ImageColor3 = if hidden then SILHOUETTE_COLOR else hairColor(if appearance then appearance.hairColorHex else nil)
		end
		local accentId = assetFor(sprites.accentSpriteKey)
		if accentId then
			local accent = layer(canvas, "Accent", accentId, facingLeft, 3)
			if hidden then accent.ImageColor3 = SILHOUETTE_COLOR end
		end
	elseif sheet then
		local image = PixelUi.image(canvas, "Sheet", 0, 0, CANVAS, CANVAS, sheet.assetId)
		image.ZIndex = 1
		if hidden then image.ImageColor3 = SILHOUETTE_COLOR end
		players[canvas] = SpriteSheet.player(image, sheet, facingLeft)
		canvas.Destroying:Once(function()
			players[canvas] = nil
		end)
	elseif assetId then
		local img = layer(canvas, "Image", assetId, facingLeft, 1)
		if hidden then img.ImageColor3 = SILHOUETTE_COLOR end
		local stem = if spriteKey and string.sub(spriteKey, -4) == "Idle"
			then string.sub(spriteKey, 1, #spriteKey - 4)
			else nil
		staticStates[canvas] = {
			image = img,
			idleId = assetId,
			attackId = if stem then assetFor(stem .. "Attack") else nil,
			poseId = if stem then assetFor(stem .. "Pose") else nil,
			token = 0,
		}
		canvas.Destroying:Once(function()
			staticStates[canvas] = nil
			motionTokens[canvas] = nil
		end)
	elseif spriteKey == "DannyIdle" and not hidden then
		drawDog(canvas, facingLeft)
	else
		local palette = if hidden then SILHOUETTE_PALETTE
			elseif spriteKey then PALETTES[spriteKey] or FALLBACK
			else FALLBACK
		if appearance and not hidden then
			palette = {
				skin = AppearanceArt.skinColor(appearance, nil),
				top = palette.top,
				legs = palette.legs,
				hair = AppearanceArt.HAIR_COLOR,
			}
			silhouette(canvas, palette, facingLeft, AppearanceArt.hairShapes(appearance))
		else
			silhouette(canvas, palette, facingLeft, nil)
			if hidden then
				local eye = canvas:FindFirstChild("Eye")
				if eye and eye:IsA("Frame") then
					eye.BackgroundColor3 = Color3.fromHex("#e03854")
				end
			end
		end
	end
	return canvas
end

function FighterSprite.setOverride(canvas: Frame, kind: OverrideKind, holdSeconds: number?)
	local st = staticStates[canvas]
	if not st or not st.image.Parent then
		return
	end
	local targetId = st.idleId
	if kind == "Attack" and st.attackId then
		targetId = st.attackId
	elseif kind == "Pose" and st.poseId then
		targetId = st.poseId
	end
	st.token += 1
	local tok = st.token
	st.image.Image = targetId
	if kind ~= "Idle" and holdSeconds and holdSeconds > 0 and targetId ~= st.idleId then
		task.delay(holdSeconds, function()
			if st.token == tok and st.image.Parent then
				st.image.Image = st.idleId
			end
		end)
	end
end

function FighterSprite.play(canvas: Frame, clip: SpriteSheet.Clip, finished: (() -> ())?)
	local player = players[canvas]
	if player then
		player:play(clip, finished)
		return
	end
	local st = staticStates[canvas]
	if st then
		if clip == "guard" and st.poseId then
			FighterSprite.setOverride(canvas, "Pose", 0.30)
		elseif (clip == "basic" or clip == "skill" or clip == "heavy" or clip == "finisher") and st.attackId then
			FighterSprite.setOverride(canvas, "Attack", 0.30)
		end
	end
	if finished then
		task.delay(0.3, finished)
	end
end

function FighterSprite.current(canvas: Frame): (SpriteSheet.Clip?, number?)
	local player = players[canvas]
	if player then
		return player:current()
	end
	return nil, nil
end

-- Natural staggered breathing bob for living 2D sprites (skips when mid-lunge/hop or KO'd).
function FighterSprite.applyBreathing(canvas: Frame, clockNow: number, phaseOffset: number, down: boolean)
	if not canvas.Parent or down or GuiService.ReducedMotionEnabled then
		return
	end
	if motionTokens[canvas] ~= nil then
		return
	end
	local bobY = math.round(math.sin(clockNow * 2.5 + phaseOffset) * 1.4)
	canvas.Position = UDim2.fromOffset(0, bobY)
end

-- Tutorial / entry hop-bounce walk for 2D fighters.
function FighterSprite.playHopWalk(canvas: Frame, duration: number?)
	if not canvas.Parent or GuiService.ReducedMotionEnabled then
		return
	end
	local token = (motionTokens[canvas] or 0) + 1
	motionTokens[canvas] = token
	local total = duration or 0.42
	local hops = 3
	local hopTime = total / (hops * 2)
	task.spawn(function()
		for _ = 1, hops do
			if not canvas.Parent or motionTokens[canvas] ~= token then
				return
			end
			TweenService:Create(canvas, TweenInfo.new(hopTime, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
				Position = UDim2.fromOffset(0, -5),
			}):Play()
			task.wait(hopTime)
			if not canvas.Parent or motionTokens[canvas] ~= token then
				return
			end
			TweenService:Create(canvas, TweenInfo.new(hopTime, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Position = UDim2.fromOffset(0, 0),
			}):Play()
			task.wait(hopTime)
		end
		if canvas.Parent and motionTokens[canvas] == token then
			canvas.Position = UDim2.fromOffset(0, 0)
			canvas.Rotation = 0
			motionTokens[canvas] = nil
		end
	end)
end

-- Windup tilt-back -> forward lunge/tilt -> recover for 2D enemies & allies.
function FighterSprite.playLungeTilt(canvas: Frame, direction: number, isHeavy: boolean, speedMult: number?)
	if not canvas.Parent or GuiService.ReducedMotionEnabled then
		return
	end
	local token = (motionTokens[canvas] or 0) + 1
	motionTokens[canvas] = token
	local spd = math.max(1, speedMult or 1)
	local windupT = (if isHeavy then 0.14 else 0.08) / spd
	local strikeT = 0.09 / spd
	local recoverT = 0.14 / spd
	local reach = if isHeavy then 16 else 11
	task.spawn(function()
		TweenService:Create(canvas, TweenInfo.new(windupT, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(-direction * 4, -2),
			Rotation = -direction * 6,
		}):Play()
		task.wait(windupT)
		if not canvas.Parent or motionTokens[canvas] ~= token then
			return
		end
		TweenService:Create(canvas, TweenInfo.new(strikeT, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(direction * reach, -1),
			Rotation = direction * 7,
		}):Play()
		task.wait(strikeT)
		if not canvas.Parent or motionTokens[canvas] ~= token then
			return
		end
		TweenService:Create(canvas, TweenInfo.new(recoverT, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Position = UDim2.fromOffset(0, 0),
			Rotation = 0,
		}):Play()
		task.wait(recoverT)
		if canvas.Parent and motionTokens[canvas] == token then
			canvas.Position = UDim2.fromOffset(0, 0)
			canvas.Rotation = 0
			motionTokens[canvas] = nil
		end
	end)
end

FighterSprite.CANVAS = CANVAS
FighterSprite.FEET_ROW = FEET_ROW

return FighterSprite
