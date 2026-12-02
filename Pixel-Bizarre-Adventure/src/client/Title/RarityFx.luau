--!strict
-- How a bloodline rarity looks wherever it is shown.
--
-- Most tiers are a flat colour. Bizarre (Joestar) is the special one:
--   * text fills with a pink and purple gradient that slowly drifts,
--   * a dark purple stroke goes around the letters,
--   * its colour swatch uses the same drifting gradient and stroke,
--   * menacing ゴ glyphs come off the word itself (anywhere along it) and
--     drift a short way: the ゴ shape with a dark purple outline and pink /
--     purple streaks inside that drift, fading as they go.
-- Glyphs follow the player's Menacing FX setting.
--
-- One RenderStepped connection drives every gradient on screen; entries
-- drop out when their instance is destroyed.

local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Bloodlines = require(script.Parent.Bloodlines)
local ClientSettings = require(script.Parent.Parent.Settings.ClientSettings)

local RarityFx = {}

local PINK = Color3.fromHex("#ff6fd8")
local PURPLE = Color3.fromHex("#9b4dff")
local DEEP = Color3.fromHex("#5a1fb0")
local STROKE = Color3.fromHex("#2a0b45")

-- Seconds for one full drift of the Bizarre gradient.
RarityFx.DRIFT_SECONDS = 4
-- Seconds between menacing glyphs from one word, how long each lives, and
-- how many one word shows at once.
RarityFx.GLYPH_EVERY = 1.1
RarityFx.GLYPH_SECONDS = 1.8
RarityFx.GLYPH_MAX = 3
-- Glyph height as a share of the word's line height (15% smaller than the
-- last build's 0.65), and how far one drifts over its life in canvas pixels
-- (a quarter of the last build's travel, over the same time, so it is slower).
RarityFx.GLYPH_HEIGHT = 0.55
RarityFx.GLYPH_DRIFT_X = { 2, 4 }
RarityFx.GLYPH_DRIFT_Y = { 3, 6 }
-- The dark outline around Bizarre text, in screen pixels.
RarityFx.TEXT_STROKE = 2.5

type Driven = { gradient: UIGradient, kind: "Drift" | "Streak", phase: number }
local driven: { Driven } = {}
local driver: RBXScriptConnection? = nil
local clock = 0

local function drive(gradient: UIGradient, kind: "Drift" | "Streak")
	table.insert(driven, { gradient = gradient, kind = kind, phase = math.random() * math.pi * 2 })
	if driver then
		return
	end
	driver = RunService.RenderStepped:Connect(function(dt: number)
		clock += dt
		local i = 1
		while i <= #driven do
			local entry = driven[i]
			if entry.gradient.Parent == nil then
				table.remove(driven, i)
			else
				local t = clock * 2 * math.pi / RarityFx.DRIFT_SECONDS + entry.phase
				if entry.kind == "Drift" then
					entry.gradient.Offset = Vector2.new(0.35 * math.sin(t), 0)
				else
					entry.gradient.Offset = Vector2.new(0.12 * math.sin(t * 1.6), 0)
				end
				i += 1
			end
		end
		if #driven == 0 and driver then
			driver:Disconnect()
			driver = nil
		end
	end)
end

local function driftSequence(): ColorSequence
	return ColorSequence.new({
		ColorSequenceKeypoint.new(0, PINK),
		ColorSequenceKeypoint.new(0.25, PURPLE),
		ColorSequenceKeypoint.new(0.5, PINK),
		ColorSequenceKeypoint.new(0.75, PURPLE),
		ColorSequenceKeypoint.new(1, PINK),
	})
end

-- Streaks for the inside of a glyph: alternating pink and purple bands.
local function streakSequence(): ColorSequence
	local points = {}
	local bands = 9
	for i = 0, bands do
		local color = if i % 3 == 0 then PINK elseif i % 3 == 1 then PURPLE else DEEP
		table.insert(points, ColorSequenceKeypoint.new(i / bands, color))
	end
	return ColorSequence.new(points)
end

local function clear(object: GuiObject)
	for _, child in object:GetChildren() do
		if child:IsA("UIGradient") or (child:IsA("UIStroke") and child.Name == "RarityStroke") then
			child:Destroy()
		end
	end
end

local function addStroke(object: GuiObject, color: Color3, thickness: number, border: boolean)
	local stroke = Instance.new("UIStroke")
	stroke.Name = "RarityStroke"
	stroke.Color = color
	stroke.Thickness = thickness
	stroke.LineJoinMode = Enum.LineJoinMode.Miter
	if border then
		stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	else
		-- Its own solid gradient, so the text's pink and purple drift never
		-- paints over the outline.
		local solid = Instance.new("UIGradient")
		solid.Color = ColorSequence.new(color)
		solid.Parent = stroke
		stroke.Color = Color3.new(1, 1, 1)
	end
	stroke.Parent = object
end

-- Colours a text label for a rarity (nil = plain `fallback` colour).
function RarityFx.paintText(label: TextLabel, rarity: Bloodlines.Rarity?, fallback: Color3?)
	clear(label)
	local existing = label:FindFirstChildOfClass("UIStroke")
	if rarity == "Bizarre" then
		if existing then
			existing.Enabled = false
		end
		label.TextColor3 = Color3.new(1, 1, 1)
		local gradient = Instance.new("UIGradient")
		gradient.Color = driftSequence()
		gradient.Parent = label
		drive(gradient, "Drift")
		addStroke(label, STROKE, RarityFx.TEXT_STROKE, false)
		return
	end
	if existing then
		existing.Enabled = true
	end
	label.TextColor3 = if rarity then Bloodlines.RARITY[rarity].color else (fallback or Color3.new(1, 1, 1))
end

-- Colours a swatch (a small square) for a rarity.
function RarityFx.paintChip(chip: Frame, rarity: Bloodlines.Rarity)
	clear(chip)
	if rarity == "Bizarre" then
		chip.BackgroundColor3 = Color3.new(1, 1, 1)
		local gradient = Instance.new("UIGradient")
		gradient.Color = driftSequence()
		gradient.Rotation = 45
		gradient.Parent = chip
		drive(gradient, "Drift")
		addStroke(chip, STROKE, 1, true)
	else
		chip.BackgroundColor3 = Bloodlines.RARITY[rarity].color
	end
end

-- One menacing ゴ glyph, `size` canvas pixels tall.
function RarityFx.glyph(parent: Instance, size: number): TextLabel
	local glyph = Instance.new("TextLabel")
	glyph.Name = "Menacing"
	glyph.BackgroundTransparency = 1
	glyph.Size = UDim2.fromOffset(size, size)
	glyph.AnchorPoint = Vector2.new(0.5, 0.5)
	glyph.FontFace = Font.fromEnum(Enum.Font.GothamBlack)
	glyph.Text = "ゴ"
	glyph.TextScaled = true
	glyph.TextColor3 = Color3.new(1, 1, 1)
	glyph.ZIndex = 20
	local gradient = Instance.new("UIGradient")
	gradient.Color = streakSequence()
	gradient.Rotation = 80
	gradient.Parent = glyph
	drive(gradient, "Streak")
	local stroke = Instance.new("UIStroke")
	stroke.Color = STROKE
	stroke.Thickness = math.max(1.5, size / 8)
	stroke.LineJoinMode = Enum.LineJoinMode.Miter
	stroke.Parent = glyph
	glyph.Parent = parent
	return glyph
end

-- Where `object`'s top-right corner sits in `layer`'s own (unscaled)
-- coordinates, or nil when it isn't on screen or is outside `clip`.
local function anchorIn(layer: GuiObject, object: GuiObject, clip: GuiObject?): Vector2?
	if not object.Visible or object.AbsoluteSize.X <= 0 then
		return nil
	end
	local scale = layer.AbsoluteSize.X / math.max(1, layer.Size.X.Offset)
	if scale <= 0 then
		return nil
	end
	local pos = object.AbsolutePosition
	local size = object.AbsoluteSize
	if clip then
		local cp, cs = clip.AbsolutePosition, clip.AbsoluteSize
		local mid = pos.Y + size.Y / 2
		if mid < cp.Y or mid > cp.Y + cs.Y then
			return nil
		end
	end
	local rel = (pos - layer.AbsolutePosition) / scale
	return Vector2.new(rel.X + size.X / scale, rel.Y)
end

-- Makes `label` give off menacing glyphs while it shows Bizarre text. Glyphs
-- are drawn on `layer` (an unclipped frame on the same canvas) so they can
-- rise past panel edges. `textWidth` returns how wide the word is, so the
-- glyphs start at its end rather than the label's. Returns a stop function;
-- the emitter also stops when the label is destroyed.
function RarityFx.emit(label: TextLabel, layer: GuiObject, isBizarre: () -> boolean, clip: GuiObject?): () -> ()
	local alive = true
	local count = 0
	local enabled = ClientSettings.get().menacingFx
	local unwatch = ClientSettings.watch(function(settings)
		enabled = settings.menacingFx
	end)
	task.spawn(function()
		while alive and label.Parent ~= nil and layer.Parent ~= nil do
			task.wait(RarityFx.GLYPH_EVERY * (0.8 + math.random() * 0.4))
			if not alive or label.Parent == nil then
				break
			end
			if enabled and isBizarre() and count < RarityFx.GLYPH_MAX then
				local at = anchorIn(layer, label, clip)
				if at then
					-- The word itself gives them off: anywhere along it, from just
					-- under its top to just below it.
					local textWidth = math.min(label.TextBounds.X / math.max(0.001, layer.AbsoluteSize.X / math.max(1, layer.Size.X.Offset)), label.Size.X.Offset)
					local textLeft = at.X - label.Size.X.Offset
					if label.TextXAlignment == Enum.TextXAlignment.Center then
						textLeft += (label.Size.X.Offset - textWidth) / 2
					elseif label.TextXAlignment == Enum.TextXAlignment.Right then
						textLeft = at.X - textWidth
					end
					count += 1
					local height = label.Size.Y.Offset
					local size = math.clamp(math.round(height * RarityFx.GLYPH_HEIGHT), 7, 14)
					local glyph = RarityFx.glyph(layer, size)
					local x = textLeft + math.random() * math.max(1, textWidth)
					local y = at.Y + height * (0.2 + math.random() * 0.8)
					glyph.Position = UDim2.fromOffset(x, y)
					glyph.Rotation = math.random(-14, 4)
					glyph.TextTransparency = 1
					local stroke = glyph:FindFirstChildOfClass("UIStroke") :: UIStroke
					stroke.Transparency = 1
					local life = RarityFx.GLYPH_SECONDS
					local rise = TweenInfo.new(life, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
					TweenService:Create(glyph, rise, {
						Position = UDim2.fromOffset(
							x + math.random(RarityFx.GLYPH_DRIFT_X[1], RarityFx.GLYPH_DRIFT_X[2]),
							y - math.random(RarityFx.GLYPH_DRIFT_Y[1], RarityFx.GLYPH_DRIFT_Y[2])
						),
						Rotation = glyph.Rotation + math.random(-6, 6),
					}):Play()
					local appear = TweenInfo.new(life * 0.25)
					TweenService:Create(glyph, appear, { TextTransparency = 0 }):Play()
					TweenService:Create(stroke, appear, { Transparency = 0 }):Play()
					task.delay(life * 0.55, function()
						local fade = TweenInfo.new(life * 0.45)
						if glyph.Parent then
							TweenService:Create(glyph, fade, { TextTransparency = 1 }):Play()
							TweenService:Create(stroke, fade, { Transparency = 1 }):Play()
						end
					end)
					task.delay(life, function()
						count -= 1
						glyph:Destroy()
					end)
				end
			end
		end
		unwatch()
	end)
	return function()
		alive = false
	end
end

return RarityFx
